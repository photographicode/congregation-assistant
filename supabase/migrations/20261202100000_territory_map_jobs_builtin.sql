-- My Maps jobs fix, 2026-12-02: territories sent from the generator carry a link to its built-in map page
-- (generator.congregationassistant.com/view.html) when they have no Google My Maps map. Those count as missing, and a
-- new My Maps link replaces them; an existing My Maps link is still never overwritten.
-- Needs 20261202090000_territory_map_jobs.sql. Safe to run more than once.
-- Down: 20261202100000_territory_map_jobs_builtin.down.sql (back to the first version of these functions).

create or replace function public.tm_map_job_start(p_ws uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare j ca_private.tm_map_jobs;missing integer;
begin
 if not ca_private.is_territory_owner() then raise exception 'SuperAdmin access required' using errcode='42501'; end if;
 if not exists(select 1 from public.tm_workspaces where id=p_ws) then raise exception 'Workspace not found. Refresh the list.'; end if;
 select count(*) into missing from public.tm_territories where workspace_id=p_ws and (map_url is null or map_url !~ '^https://www\.google\.com/maps/d/') and boundary is not null;
 if missing=0 then raise exception 'Every territory with an outline already has a Google My Maps link.'; end if;
 select * into j from ca_private.tm_map_jobs where workspace_id=p_ws and state in('queued','running');
 if j.id is not null and j.updated_at>=now()-interval '10 minutes' then return ca_private.tm_map_job_json(j); end if;
 -- A stale open job (runner gone) is closed so a new one can start.
 update ca_private.tm_map_jobs set state='failed',progress='Stopped: the computer did not report for 10 minutes.',updated_at=now() where id=j.id;
 insert into ca_private.tm_map_jobs(workspace_id,total,progress) values(p_ws,missing,'Waiting for the computer to pick this up…') returning * into j;
 return ca_private.tm_map_job_json(j);
end $$;

create or replace function public.tm_map_links(p_ws uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not ca_private.is_territory_owner() then raise exception 'SuperAdmin access required' using errcode='42501'; end if;
 return jsonb_build_object('congregation',(select name from public.tm_workspaces where id=p_ws),
  'links',(select coalesce(jsonb_agg(jsonb_build_object('number',number,'mapUrl',map_url) order by number),'[]'::jsonb)
   from public.tm_territories where workspace_id=p_ws and map_url ~ '^https://www\.google\.com/maps/d/'));
end $$;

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
  from public.tm_territories t where t.workspace_id=j.workspace_id and (t.map_url is null or t.map_url !~ '^https://www\.google\.com/maps/d/') and t.boundary is not null;
 update ca_private.tm_map_jobs set state='running',progress='Starting on the computer…',total=jsonb_array_length(terrs),updated_at=now() where id=j.id;
 return jsonb_build_object('job',j.id,'workspace',j.workspace_id,'congregation',(select name from public.tm_workspaces where id=j.workspace_id),'territories',terrs);
end $$;

create or replace function public.tm_map_runner_report(p_secret text,p_job uuid,p_state text,p_progress text,p_links jsonb default '[]') returns void language plpgsql security definer set search_path='' as $$
declare j ca_private.tm_map_jobs;l jsonb;u text;
begin
 if not ca_private.tm_map_runner_ok(p_secret) then raise exception 'Not allowed' using errcode='42501'; end if;
 if p_state not in('running','done','failed') then raise exception 'Unknown state'; end if;
 select * into j from ca_private.tm_map_jobs where id=p_job and state='running' for update;
 if j.id is null then raise exception 'This job is not running'; end if;
 for l in select * from jsonb_array_elements(coalesce(p_links,'[]'::jsonb)) loop
  u=l->>'mapUrl';
  -- Only Google My Maps viewer links, and only for territories that have none yet (a built-in map page link is replaced).
  if u is null or u !~ '^https://www\.google\.com/maps/d/viewer\?mid=[A-Za-z0-9_-]{10,100}$' then raise exception 'Not a My Maps viewer link: %',left(coalesce(u,''),80); end if;
  update public.tm_territories set map_url=u,updated_at=now() where workspace_id=j.workspace_id and number=l->>'number' and (map_url is null or map_url !~ '^https://www\.google\.com/maps/d/');
 end loop;
 update ca_private.tm_map_jobs set state=p_state,progress=left(coalesce(p_progress,''),500),updated_at=now(),
  made=(select count(*) from public.tm_territories where workspace_id=j.workspace_id and map_url ~ '^https://www\.google\.com/maps/d/') where id=p_job;
end $$;
