-- Undo 20261219100000: no opening of workspaces in the generator; pushes go back to ignoring the review state.

drop function if exists public.tm_generator_open(uuid);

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
   review_ok_at=case when p_boundary is not null and boundary is distinct from p_boundary then null else review_ok_at end,
   boundary=coalesce(p_boundary,boundary),updated_at=now() where id=t;
 end if;
 if (select coalesce(sum(length(coalesce(image,''))+length(coalesce(thumb,''))),0) from public.tm_territories where workspace_id=ws)>150000000 then
  raise exception 'Image storage for this workspace is full (150 MB).';
 end if;
 update ca_private.tm_push_keys set used_at=now() where workspace_id=ws;
 return jsonb_build_object('created',created);
end $$;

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
 perform ca_private.tm_sync_review_naming(ws);
end $$;
