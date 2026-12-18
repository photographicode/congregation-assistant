-- Opening a workspace in the generator, and safe pushes from it.
-- 1. tm_generator_open: the owner (or a workspace admin) opens a workspace's cards in the generator in one step: outlines,
--    names, map links, landmarks, the owner's and admin's comments, and a fresh push key, sent window to window (never in
--    a link). Cards made by the draft job exist only in the workspace, so this is how they are edited.
-- 2. Pushes now respect the review: none while the congregation is checking the cards, and after approval a push may only
--    redraw a card (its picture and map link), never change its name or outline. tm_push_remove already did this.

create or replace function public.tm_generator_open(p_ws uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare w public.tm_workspaces;k text=replace(gen_random_uuid()::text,'-','')||replace(gen_random_uuid()::text,'-','');terrs jsonb;
begin
 if not ca_private.is_territory_owner() then perform ca_private.tm_need(p_ws,true); end if;
 select * into w from public.tm_workspaces where id=p_ws;
 if w.id is null then raise exception 'Workspace not found. Refresh the list.'; end if;
 select coalesce(jsonb_agg(jsonb_build_object('number',t.number,'name',t.name,'mapUrl',coalesce(t.map_url,''),'boundary',t.boundary,
   'points',coalesce(mp.points,'[]'::jsonb),'comment',coalesce(t.review_comment,''),'ok',t.review_ok_at is not null) order by t.number),'[]'::jsonb)
  into terrs from public.tm_territories t
  left join ca_private.tm_map_points mp on mp.workspace_id=p_ws and mp.number=t.number
  where t.workspace_id=p_ws and t.boundary->>'type' in('Polygon','MultiPolygon');
 if length(terrs::text)>40000000 then raise exception 'This workspace is too large to open in the generator.'; end if;
 -- The same key the generator gets after "Save and check the cards"; any older key stops working.
 insert into ca_private.tm_push_keys(workspace_id,key_hash) values(p_ws,ca_private.tm_push_hash(k))
  on conflict(workspace_id) do update set key_hash=excluded.key_hash,created_at=now(),used_at=null;
 return jsonb_build_object('workspace',w.id,'name',w.name,'request',w.request_id,'state',w.review_state,'key',k,'territories',terrs);
end $$;
revoke all on function public.tm_generator_open(uuid) from public,anon,authenticated;
grant execute on function public.tm_generator_open(uuid) to authenticated;

create or replace function public.tm_push_territory(p_key text,p_number text,p_name text,p_map_url text,p_image text,p_thumb text,p_boundary jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare ws uuid=ca_private.tm_push_ws(p_key);n text=trim(coalesce(p_number,''));t uuid;created boolean=false;st text;
begin
 if ws is null then raise exception 'This push key is no longer valid. Send the cards from the generator once more to link it again.' using errcode='42501'; end if;
 if length(n) not between 1 and 20 or length(trim(coalesce(p_name,''))) not between 1 and 150 then raise exception 'Territory % needs a number and a name',n; end if;
 if p_boundary is not null and (p_boundary->>'type' not in('Polygon','MultiPolygon') or length(p_boundary::text)>300000) then raise exception 'The outline for territory % is not a polygon or is too detailed',n; end if;
 select review_state into st from public.tm_workspaces where id=ws for update;
 if st='review' then raise exception 'The congregation is checking these cards now. Push your changes after their answer.' using errcode='42501'; end if;
 select id into t from public.tm_territories where workspace_id=ws and number=n;
 -- Approved cards are final: only the card picture and its map link (the QR code) may still change.
 if st='approved' and (t is null or exists(select 1 from public.tm_territories where id=t
   and (name is distinct from trim(p_name) or (p_boundary is not null and boundary is distinct from p_boundary)))) then
  raise exception 'These cards are approved and final, so territory % cannot change its name or outline. Ask the congregation first.',n using errcode='42501';
 end if;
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
 if (select review_state from public.tm_workspaces where id=ws)='review' then raise exception 'The congregation is checking these cards now. Push your changes after their answer.' using errcode='42501'; end if;
 if coalesce(jsonb_typeof(p_points),'')<>'array' or jsonb_array_length(p_points)>30 or length(p_points::text)>20000
  or exists(select 1 from jsonb_array_elements(p_points) x where coalesce(jsonb_typeof(x->'lat'),'')<>'number' or coalesce(jsonb_typeof(x->'lng'),'')<>'number'
   or length(trim(coalesce(x->>'name',''))) not between 1 and 80) then
  raise exception 'The landmarks for territory % are not valid',n;
 end if;
 insert into ca_private.tm_map_points(workspace_id,number,points) values(ws,n,p_points)
  on conflict(workspace_id,number) do update set points=excluded.points,updated_at=now();
 perform ca_private.tm_sync_review_naming(ws);
end $$;
