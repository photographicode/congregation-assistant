-- Auto-push from the generator, 2026-12-03 (owner request): after one save from the generator into a workspace, the
-- generator keeps that workspace's cards up to date by itself (it pushes the cards that changed a few minutes after an
-- edit). The territory manager hands the generator a push key for that workspace; the key can only add or update its
-- territory cards (number, locality name, map link, card image, outline): never notes, history, people or settings.
-- Only a hash of the key is stored; making a new key for a workspace replaces the old one.
-- Safe to run more than once. Down: 20261203090000_territory_generator_push.down.sql.

create table if not exists ca_private.tm_push_keys(
 workspace_id uuid primary key references public.tm_workspaces(id) on delete cascade,
 key_hash text not null unique,
 created_at timestamptz not null default now(),
 used_at timestamptz
);
alter table ca_private.tm_push_keys enable row level security;
revoke all on ca_private.tm_push_keys from public,anon,authenticated;

create or replace function ca_private.tm_push_hash(p_key text) returns text language sql immutable set search_path='' as $$
 select encode(sha256(convert_to(coalesce(p_key,''),'UTF8')),'hex')
$$;
revoke all on function ca_private.tm_push_hash(text) from public,anon,authenticated;

-- Owner (or the workspace's admin): a new push key for the workspace, shown once.
create or replace function public.tm_push_link(p_ws uuid) returns text language plpgsql security definer set search_path='' as $$
declare k text=replace(gen_random_uuid()::text,'-','')||replace(gen_random_uuid()::text,'-','');
begin
 if not ca_private.is_territory_owner() then perform ca_private.tm_need(p_ws,true); end if;
 if not exists(select 1 from public.tm_workspaces where id=p_ws) then raise exception 'Workspace not found. Refresh the list.'; end if;
 insert into ca_private.tm_push_keys(workspace_id,key_hash) values(p_ws,ca_private.tm_push_hash(k))
  on conflict(workspace_id) do update set key_hash=excluded.key_hash,created_at=now(),used_at=null;
 return k;
end $$;

create or replace function ca_private.tm_push_ws(p_key text) returns uuid language sql stable security definer set search_path='' as $$
 select workspace_id from ca_private.tm_push_keys where length(coalesce(p_key,''))=64 and key_hash=ca_private.tm_push_hash(p_key)
$$;
revoke all on function ca_private.tm_push_ws(text) from public,anon,authenticated;

-- Generator: the workspace name its key saves into (to show it), or an error when the key is no longer valid.
create or replace function public.tm_push_workspace(p_key text) returns text language plpgsql stable security definer set search_path='' as $$
declare ws uuid=ca_private.tm_push_ws(p_key);
begin
 if ws is null then raise exception 'This push key is no longer valid. Send the cards from the generator once more to link it again.' using errcode='42501'; end if;
 return (select name from public.tm_workspaces where id=ws);
end $$;

-- Generator: add or update one territory card by number. Notes and history stay; a null image or outline keeps the saved one.
create or replace function public.tm_push_territory(p_key text,p_number text,p_name text,p_map_url text,p_image text,p_thumb text,p_boundary jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare ws uuid=ca_private.tm_push_ws(p_key);n text=trim(coalesce(p_number,''));t uuid;created boolean=false;
begin
 if ws is null then raise exception 'This push key is no longer valid. Send the cards from the generator once more to link it again.' using errcode='42501'; end if;
 if length(n) not between 1 and 20 or length(trim(coalesce(p_name,''))) not between 1 and 150 then raise exception 'Territory % needs a number and a name',n; end if;
 if p_boundary is not null and (p_boundary->>'type' not in('Polygon','MultiPolygon') or length(p_boundary::text)>300000) then raise exception 'The outline for territory % is not a polygon or is too detailed',n; end if;
 perform 1 from public.tm_workspaces where id=ws for update;
 select id into t from public.tm_territories where workspace_id=ws and number=n;
 if t is null then
  if (select count(*) from public.tm_territories where workspace_id=ws)>=1000 then raise exception 'This workspace has reached 1,000 territories.'; end if;
  insert into public.tm_territories(workspace_id,number,name,image,thumb,map_url,boundary)
   values(ws,n,trim(p_name),nullif(p_image,''),nullif(p_thumb,''),nullif(trim(coalesce(p_map_url,'')),''),p_boundary) returning id into t;
  created=true;
 else
  update public.tm_territories set name=trim(p_name),map_url=nullif(trim(coalesce(p_map_url,'')),''),
   image=coalesce(nullif(p_image,''),image),thumb=case when nullif(p_image,'') is null then thumb else nullif(p_thumb,'') end,
   boundary=coalesce(p_boundary,boundary),updated_at=now() where id=t;
 end if;
 if (select coalesce(sum(length(coalesce(image,''))+length(coalesce(thumb,''))),0) from public.tm_territories where workspace_id=ws)>150000000 then
  raise exception 'Image storage for this workspace is full (150 MB).';
 end if;
 update ca_private.tm_push_keys set used_at=now() where workspace_id=ws;
 return jsonb_build_object('created',created);
end $$;

revoke all on function public.tm_push_link(uuid),public.tm_push_workspace(text),public.tm_push_territory(text,text,text,text,text,text,jsonb) from public,anon,authenticated;
grant execute on function public.tm_push_link(uuid) to authenticated;
grant execute on function public.tm_push_workspace(text),public.tm_push_territory(text,text,text,text,text,text,jsonb) to anon,authenticated;
