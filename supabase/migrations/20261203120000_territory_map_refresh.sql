-- My Maps follow the generator, 2026-12-03 (owner request): when a card's outline, name or landmarks change in the
-- generator, its Google My Maps map changes too, with the same link (so printed QR codes keep working).
-- The generator's auto-push also sends each card's landmarks (tm_push_points, same push key). The map runner on the
-- owner's computer (territory-links/map_runner.py) reads every auto-pushed workspace's My Maps territories
-- (tm_map_runner_sync) and rebuilds only the maps whose content changed.
-- Needs 20261202100000_territory_map_jobs_builtin.sql and 20261203090000_territory_generator_push.sql.
-- Safe to run more than once. Down: 20261203120000_territory_map_refresh.down.sql.

create table if not exists ca_private.tm_map_points(
 workspace_id uuid not null references public.tm_workspaces(id) on delete cascade,
 number text not null,
 points jsonb not null default '[]',
 updated_at timestamptz not null default now(),
 primary key(workspace_id,number)
);
alter table ca_private.tm_map_points enable row level security;
revoke all on ca_private.tm_map_points from public,anon,authenticated;

-- Generator: the card's landmarks ([{name, lat, lng}]), after tm_push_territory has saved the card.
create or replace function public.tm_push_points(p_key text,p_number text,p_points jsonb) returns void language plpgsql security definer set search_path='' as $$
declare ws uuid=ca_private.tm_push_ws(p_key);n text=trim(coalesce(p_number,''));
begin
 if ws is null then raise exception 'This push key is no longer valid. Send the cards from the generator once more to link it again.' using errcode='42501'; end if;
 if not exists(select 1 from public.tm_territories where workspace_id=ws and number=n) then raise exception 'Territory % is not in the workspace yet',n; end if;
 if coalesce(jsonb_typeof(p_points),'')<>'array' or jsonb_array_length(p_points)>30 or length(p_points::text)>20000
  or exists(select 1 from jsonb_array_elements(p_points) x where coalesce(jsonb_typeof(x->'lat'),'')<>'number' or coalesce(jsonb_typeof(x->'lng'),'')<>'number'
   or length(trim(coalesce(x->>'name',''))) not between 1 and 80) then
  raise exception 'The landmarks for territory % are not valid',n;
 end if;
 insert into ca_private.tm_map_points(workspace_id,number,points) values(ws,n,p_points)
  on conflict(workspace_id,number) do update set points=excluded.points,updated_at=now();
end $$;

-- Runner: every auto-pushed workspace's territories that have a My Maps link, with what their map shows: outline,
-- locality name and landmarks (the generator's pushed ones, else the congregation's submitted ones, else the naming list's).
create or replace function public.tm_map_runner_sync(p_secret text) returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not ca_private.tm_map_runner_ok(p_secret) then raise exception 'Not allowed' using errcode='42501'; end if;
 return (select coalesce(jsonb_agg(jsonb_build_object('workspace',w.id,'congregation',w.name,'territories',(
   select coalesce(jsonb_agg(jsonb_build_object('number',t.number,'locality',t.name,'geometry',t.boundary,'mapUrl',t.map_url,
    'landmarks',coalesce(
     (select p.points from ca_private.tm_map_points p where p.workspace_id=w.id and p.number=t.number),
     (select e.points from ca_private.territory_naming_entries e where e.naming_id=nm.id and e.number=t.number and e.submitted_at is not null),
     (select x->'points' from jsonb_array_elements(nm.territories) x where x->>'number'=t.number),
     '[]'::jsonb)) order by t.number),'[]'::jsonb)
   from public.tm_territories t where t.workspace_id=w.id and t.boundary is not null and t.map_url ~ '^https://www\.google\.com/maps/d/'))
  order by w.name),'[]'::jsonb)
  from public.tm_workspaces w join ca_private.tm_push_keys k on k.workspace_id=w.id
  left join lateral (select n.id,n.territories from ca_private.territory_naming n where n.workspace_id=w.id order by n.created_at desc limit 1) nm on true);
end $$;

revoke all on function public.tm_push_points(text,text,jsonb),public.tm_map_runner_sync(text) from public,anon,authenticated;
grant execute on function public.tm_push_points(text,text,jsonb) to anon,authenticated;
grant execute on function public.tm_map_runner_sync(text) to anon;
