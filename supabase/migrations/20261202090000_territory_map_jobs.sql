-- My Maps jobs, 2026-12-02 (owner request): an owner presses "Make missing maps" on a workspace (from any device,
-- e.g. a phone). A runner on the owner's own computer (territory-links/map_runner.py) picks the job up, makes one
-- public Google My Maps map per territory that has no map link yet, reports progress, and saves each link into the
-- workspace. The runner can only read this one job's territories and write map links: it holds a vault secret,
-- not an owner sign-in. Needs 20261117120000_territory_review_naming.sql (naming lists for landmarks).
-- Safe to run more than once. Down: 20261202090000_territory_map_jobs.down.sql.
--
-- Setup, once, by the owner: put the value of
--   select decrypted_secret from vault.decrypted_secrets where name='tm_map_runner_secret';
-- into territory-links\runner-secret.txt on the computer that runs map_runner.py.

do $$
begin
 if not exists(select 1 from vault.secrets where name='tm_map_runner_secret') then
  perform vault.create_secret(encode(extensions.gen_random_bytes(32),'hex'),'tm_map_runner_secret','territory My Maps runner (territory-links\runner-secret.txt)');
 end if;
end $$;

create table if not exists ca_private.tm_map_jobs(
 id uuid primary key default gen_random_uuid(),
 workspace_id uuid not null references public.tm_workspaces(id) on delete cascade,
 state text not null default 'queued' check(state in('queued','running','done','failed')),
 progress text not null default '' check(length(progress)<=500),
 made integer not null default 0,
 total integer not null default 0,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now()
);
-- At most one open job per workspace: pressing the button twice cannot queue the work twice.
create unique index if not exists tm_map_jobs_open_idx on ca_private.tm_map_jobs(workspace_id) where state in('queued','running');
alter table ca_private.tm_map_jobs enable row level security;
revoke all on ca_private.tm_map_jobs from public,anon,authenticated;

create or replace function ca_private.tm_map_runner_ok(p_secret text) returns boolean language sql stable security definer set search_path='' as $$
 select coalesce(length(p_secret)>=32 and p_secret=(select decrypted_secret from vault.decrypted_secrets where name='tm_map_runner_secret'),false)
$$;
revoke all on function ca_private.tm_map_runner_ok(text) from public,anon,authenticated;

create or replace function ca_private.tm_map_job_json(j ca_private.tm_map_jobs) returns jsonb language sql stable set search_path='' as $$
 select case when j.id is null then null else jsonb_build_object('id',j.id,'state',j.state,'progress',j.progress,'made',j.made,'total',j.total,
  'created_at',j.created_at,'updated_at',j.updated_at,
  -- A runner that stopped reporting (computer asleep or off) shows as stale after 10 minutes.
  'stale',j.state in('queued','running') and j.updated_at<now()-interval '10 minutes') end
$$;
revoke all on function ca_private.tm_map_job_json(ca_private.tm_map_jobs) from public,anon,authenticated;

-- Owner: queue a job for the workspace (or return the open one). Territories that already have a link are skipped.
create or replace function public.tm_map_job_start(p_ws uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare j ca_private.tm_map_jobs;missing integer;
begin
 if not ca_private.is_territory_owner() then raise exception 'SuperAdmin access required' using errcode='42501'; end if;
 if not exists(select 1 from public.tm_workspaces where id=p_ws) then raise exception 'Workspace not found. Refresh the list.'; end if;
 select count(*) into missing from public.tm_territories where workspace_id=p_ws and map_url is null and boundary is not null;
 if missing=0 then raise exception 'Every territory with an outline already has a map link.'; end if;
 select * into j from ca_private.tm_map_jobs where workspace_id=p_ws and state in('queued','running');
 if j.id is not null and j.updated_at>=now()-interval '10 minutes' then return ca_private.tm_map_job_json(j); end if;
 -- A stale open job (runner gone) is closed so a new one can start.
 update ca_private.tm_map_jobs set state='failed',progress='Stopped: the computer did not report for 10 minutes.',updated_at=now() where id=j.id;
 insert into ca_private.tm_map_jobs(workspace_id,total,progress) values(p_ws,missing,'Waiting for the computer to pick this up…') returning * into j;
 return ca_private.tm_map_job_json(j);
end $$;

-- Owner: the latest job of the workspace, or null.
create or replace function public.tm_map_job_status(p_ws uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare j ca_private.tm_map_jobs;
begin
 if not ca_private.is_territory_owner() then raise exception 'SuperAdmin access required' using errcode='42501'; end if;
 select * into j from ca_private.tm_map_jobs where workspace_id=p_ws order by created_at desc limit 1;
 return ca_private.tm_map_job_json(j);
end $$;

-- Owner: every territory's map link, for "Send map links to the generator".
create or replace function public.tm_map_links(p_ws uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not ca_private.is_territory_owner() then raise exception 'SuperAdmin access required' using errcode='42501'; end if;
 return jsonb_build_object('congregation',(select name from public.tm_workspaces where id=p_ws),
  'links',(select coalesce(jsonb_agg(jsonb_build_object('number',number,'mapUrl',map_url) order by number),'[]'::jsonb)
   from public.tm_territories where workspace_id=p_ws and map_url is not null));
end $$;

-- Runner: claim the oldest queued job and get what it needs: the territories without a link, with their outline,
-- locality name and landmarks (the congregation's submitted landmarks from the workspace naming list, else the card's).
create or replace function public.tm_map_runner_next(p_secret text) returns jsonb language plpgsql security definer set search_path='' as $$
declare j ca_private.tm_map_jobs;nm uuid;terrs jsonb;
begin
 if not ca_private.tm_map_runner_ok(p_secret) then raise exception 'Not allowed' using errcode='42501'; end if;
 select * into j from ca_private.tm_map_jobs where state='queued' order by created_at limit 1 for update skip locked;
 if j.id is null then return null; end if;
 select id into nm from ca_private.territory_naming where workspace_id=j.workspace_id order by created_at desc limit 1;
 select coalesce(jsonb_agg(jsonb_build_object('number',t.number,'locality',t.name,'geometry',t.boundary,
   'landmarks',coalesce(
     (select e.points from ca_private.territory_naming_entries e where e.naming_id=nm and e.number=t.number and e.submitted_at is not null),
     (select x->'points' from ca_private.territory_naming n,jsonb_array_elements(n.territories) x where n.id=nm and x->>'number'=t.number),
     '[]'::jsonb)) order by t.number),'[]'::jsonb) into terrs
  from public.tm_territories t where t.workspace_id=j.workspace_id and t.map_url is null and t.boundary is not null;
 update ca_private.tm_map_jobs set state='running',progress='Starting on the computer…',total=jsonb_array_length(terrs),updated_at=now() where id=j.id;
 return jsonb_build_object('job',j.id,'workspace',j.workspace_id,'congregation',(select name from public.tm_workspaces where id=j.workspace_id),'territories',terrs);
end $$;

-- Runner: report progress, save made links ([{number, mapUrl}]), and finish with state done or failed.
create or replace function public.tm_map_runner_report(p_secret text,p_job uuid,p_state text,p_progress text,p_links jsonb default '[]') returns void language plpgsql security definer set search_path='' as $$
declare j ca_private.tm_map_jobs;l jsonb;u text;
begin
 if not ca_private.tm_map_runner_ok(p_secret) then raise exception 'Not allowed' using errcode='42501'; end if;
 if p_state not in('running','done','failed') then raise exception 'Unknown state'; end if;
 select * into j from ca_private.tm_map_jobs where id=p_job and state='running' for update;
 if j.id is null then raise exception 'This job is not running'; end if;
 for l in select * from jsonb_array_elements(coalesce(p_links,'[]'::jsonb)) loop
  u=l->>'mapUrl';
  -- Only Google My Maps viewer links, and only for territories that still have none.
  if u is null or u !~ '^https://www\.google\.com/maps/d/viewer\?mid=[A-Za-z0-9_-]{10,100}$' then raise exception 'Not a My Maps viewer link: %',left(coalesce(u,''),80); end if;
  update public.tm_territories set map_url=u,updated_at=now() where workspace_id=j.workspace_id and number=l->>'number' and map_url is null;
 end loop;
 update ca_private.tm_map_jobs set state=p_state,progress=left(coalesce(p_progress,''),500),updated_at=now(),
  made=(select count(*) from public.tm_territories where workspace_id=j.workspace_id and map_url is not null) where id=p_job;
end $$;

revoke all on function public.tm_map_job_start(uuid),public.tm_map_job_status(uuid),public.tm_map_links(uuid),
 public.tm_map_runner_next(text),public.tm_map_runner_report(text,uuid,text,text,jsonb) from public,anon,authenticated;
grant execute on function public.tm_map_job_start(uuid),public.tm_map_job_status(uuid),public.tm_map_links(uuid) to authenticated;
grant execute on function public.tm_map_runner_next(text),public.tm_map_runner_report(text,uuid,text,text,jsonb) to anon;
