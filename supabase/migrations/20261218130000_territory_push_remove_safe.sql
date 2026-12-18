-- Follow-up to 20261218120000_territory_push_replace.sql (2026-12-18).
-- 1. tm_push_remove is refused while the congregation's admin is checking the cards (review) and after approval.
--    The generator now removes cards only when the owner presses Remove and confirms.
-- 2. The review's map (territory_naming) follows the cards: after a card is pushed, its landmarks set or a card removed,
--    the outlines, locality names and landmarks of that workspace's naming set are rebuilt from the cards.
--    A reviewer's own answers (territory_naming_entries) stay, except for cards that are gone.
-- Down path: 20261218130000_territory_push_remove_safe.down.sql.

create or replace function ca_private.tm_sync_review_naming(p_ws uuid) returns void language plpgsql security definer set search_path='' as $$
declare nid uuid;old jsonb;fresh jsonb;
begin
 select id,territories into nid,old from ca_private.territory_naming where workspace_id=p_ws order by created_at desc limit 1;
 if nid is null then return; end if;
 select jsonb_agg(jsonb_build_object('number',t.number,'geometry',t.boundary,
   'locality',coalesce(o.x->>'locality',case when t.name ~ ('^Territory '||t.number||'$') then '' else left(coalesce(t.name,''),150) end),
   'points',coalesce(mp.points,o.x->'points','[]'::jsonb)) order by t.number)
  into fresh from public.tm_territories t
  left join lateral (select x from jsonb_array_elements(old) x where x->>'number'=t.number limit 1) o on true
  left join ca_private.tm_map_points mp on mp.workspace_id=p_ws and mp.number=t.number
  where t.workspace_id=p_ws and t.boundary->>'type' in('Polygon','MultiPolygon') and length(t.number) between 1 and 20;
 if fresh is null or length(fresh::text)>8000000 then return; end if;
 update ca_private.territory_naming set territories=fresh where id=nid;
 delete from ca_private.territory_naming_entries e where e.naming_id=nid
  and not exists(select 1 from public.tm_territories t where t.workspace_id=p_ws and t.number=e.number);
end $$;
revoke all on function ca_private.tm_sync_review_naming(uuid) from public,anon,authenticated;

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

create or replace function public.tm_push_remove(p_key text,p_numbers text[]) returns jsonb language plpgsql security definer set search_path='' as $$
declare ws uuid=ca_private.tm_push_ws(p_key);st text;total int;gone text[];kept text[];
begin
 if ws is null then raise exception 'This push key is no longer valid. Send the cards from the generator once more to link it again.' using errcode='42501'; end if;
 if p_numbers is null or cardinality(p_numbers)=0 then return jsonb_build_object('removed','[]'::jsonb,'kept','[]'::jsonb); end if;
 if cardinality(p_numbers)>200 then raise exception 'Remove at most 200 cards at a time.'; end if;
 select review_state into st from public.tm_workspaces where id=ws for update;
 if st='approved' then raise exception 'These cards are approved and final. Ask the congregation before changing them.' using errcode='42501'; end if;
 if st='review' then raise exception 'The congregation is checking these cards now. Remove cards after their answer.' using errcode='42501'; end if;
 select count(*) into total from public.tm_territories where workspace_id=ws;
 select coalesce(array_agg(t.number order by t.number),'{}') into kept from public.tm_territories t
  where t.workspace_id=ws and t.number=any(p_numbers) and exists(select 1 from public.tm_assignments a where a.territory_id=t.id);
 if (select count(*) from public.tm_territories where workspace_id=ws and number=any(p_numbers))-cardinality(kept)>total/2 then
  raise exception 'That would remove more than half of the cards. Remove them in the workspace instead.';
 end if;
 with d as (delete from public.tm_territories t where t.workspace_id=ws and t.number=any(p_numbers) and not (t.number=any(kept)) returning t.number)
 select coalesce(array_agg(number order by number),'{}') into gone from d;
 delete from ca_private.tm_map_points where workspace_id=ws and number=any(gone);
 perform ca_private.tm_sync_review_naming(ws);
 update ca_private.tm_push_keys set used_at=now() where workspace_id=ws;
 return jsonb_build_object('removed',to_jsonb(gone),'kept',to_jsonb(kept));
end $$;
