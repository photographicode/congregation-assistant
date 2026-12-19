-- Cards the admin fixed are redrawn (2026-12-19, found while testing a guest request end to end).
-- After the admin's names and landmarks are applied (20261219130000), a card's name matched the generator's, so the
-- generator thought its picture was already in the workspace. tm_generator_open now says which cards are stale: the
-- admin submitted a name or landmarks after the card was last pushed (tm_territories.updated_at, which pushes set and the
-- naming trigger no longer touches). Down: 20261219140000_territory_generator_stale.down.sql.

create or replace function ca_private.tm_apply_review_naming() returns trigger language plpgsql security definer set search_path='' as $$
declare nid uuid;
begin
 if old.review_state<>'review' or new.review_state not in('changes','approved') then return new; end if;
 select id into nid from ca_private.territory_naming where workspace_id=new.id order by created_at desc limit 1;
 if nid is null then return new; end if;
 -- updated_at stays: it is when the picture was last pushed, so tm_generator_open sees the card as stale.
 update public.tm_territories t set name=left(trim(e.locality),150)
  from ca_private.territory_naming_entries e
  where e.naming_id=nid and e.number=t.number and t.workspace_id=new.id and e.submitted_at is not null
   and trim(e.locality)<>'' and t.name is distinct from left(trim(e.locality),150);
 insert into ca_private.tm_map_points(workspace_id,number,points)
  select new.id,e.number,e.points from ca_private.territory_naming_entries e
  where e.naming_id=nid and e.submitted_at is not null and jsonb_array_length(e.points)>0
   and exists(select 1 from public.tm_territories t where t.workspace_id=new.id and t.number=e.number)
  on conflict(workspace_id,number) do update set points=excluded.points,updated_at=now()
   where ca_private.tm_map_points.points is distinct from excluded.points;
 return new;
end $$;

create or replace function public.tm_generator_open(p_ws uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare w public.tm_workspaces;k text=replace(gen_random_uuid()::text,'-','')||replace(gen_random_uuid()::text,'-','');terrs jsonb;
begin
 if not ca_private.is_territory_owner() then perform ca_private.tm_need(p_ws,true); end if;
 select * into w from public.tm_workspaces where id=p_ws;
 if w.id is null then raise exception 'Workspace not found. Refresh the list.'; end if;
 select coalesce(jsonb_agg(jsonb_build_object('number',t.number,'name',t.name,'mapUrl',coalesce(t.map_url,''),'boundary',t.boundary,
   'points',coalesce(mp.points,'[]'::jsonb),'comment',coalesce(t.review_comment,''),'ok',t.review_ok_at is not null,
   -- The admin fixed its name or landmarks after its picture was made: the generator redraws it.
   'stale',exists(select 1 from ca_private.territory_naming_entries e where e.naming_id=nm.id and e.number=t.number and e.submitted_at is not null and e.updated_at>t.updated_at)) order by t.number),'[]'::jsonb)
  into terrs from public.tm_territories t
  left join ca_private.tm_map_points mp on mp.workspace_id=p_ws and mp.number=t.number
  left join lateral (select n.id from ca_private.territory_naming n where n.workspace_id=p_ws order by n.created_at desc limit 1) nm on true
  where t.workspace_id=p_ws and t.boundary->>'type' in('Polygon','MultiPolygon');
 if length(terrs::text)>40000000 then raise exception 'This workspace is too large to open in the generator.'; end if;
 -- The same key the generator gets after "Save and check the cards"; any older key stops working.
 insert into ca_private.tm_push_keys(workspace_id,key_hash) values(p_ws,ca_private.tm_push_hash(k))
  on conflict(workspace_id) do update set key_hash=excluded.key_hash,created_at=now(),used_at=null;
 return jsonb_build_object('workspace',w.id,'name',w.name,'request',w.request_id,'state',w.review_state,'key',k,'territories',terrs);
end $$;
