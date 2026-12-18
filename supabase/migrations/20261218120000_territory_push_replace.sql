-- Cards replace themselves when the generator changes them (owner request, 2026-12-18: "a replacement ready whenever
-- there's a change in the workspace cards").
-- 1. tm_push_territory: a card whose outline changes loses its "right" tick, so the owner (or the congregation's
--    reviewer) looks at it again. Comments stay: the review page marks them "Changed since your comment".
--    After approval pushes still go through (the QR map links are added then).
-- 2. tm_push_remove: the generator removes cards it no longer has (a territory joined into another, as Yelahanka 32).
--    Only cards never assigned are removed, never in an approved workspace, and never more than half of the cards.
-- Down path: 20261218120000_territory_push_replace.down.sql.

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

create or replace function public.tm_push_remove(p_key text,p_numbers text[]) returns jsonb language plpgsql security definer set search_path='' as $$
declare ws uuid=ca_private.tm_push_ws(p_key);st text;total int;gone text[];kept text[];
begin
 if ws is null then raise exception 'This push key is no longer valid. Send the cards from the generator once more to link it again.' using errcode='42501'; end if;
 if p_numbers is null or cardinality(p_numbers)=0 then return jsonb_build_object('removed','[]'::jsonb,'kept','[]'::jsonb); end if;
 if cardinality(p_numbers)>200 then raise exception 'Remove at most 200 cards at a time.'; end if;
 select review_state into st from public.tm_workspaces where id=ws for update;
 if st='approved' then raise exception 'These cards are approved and final. Ask the congregation before changing them.' using errcode='42501'; end if;
 select count(*) into total from public.tm_territories where workspace_id=ws;
 select coalesce(array_agg(t.number order by t.number),'{}') into kept from public.tm_territories t
  where t.workspace_id=ws and t.number=any(p_numbers) and exists(select 1 from public.tm_assignments a where a.territory_id=t.id);
 if (select count(*) from public.tm_territories where workspace_id=ws and number=any(p_numbers))-cardinality(kept)>total/2 then
  raise exception 'That would remove more than half of the cards. Remove them in the workspace instead.';
 end if;
 with d as (delete from public.tm_territories t where t.workspace_id=ws and t.number=any(p_numbers) and not (t.number=any(kept)) returning t.number)
 select coalesce(array_agg(number order by number),'{}') into gone from d;
 update ca_private.tm_push_keys set used_at=now() where workspace_id=ws;
 return jsonb_build_object('removed',to_jsonb(gone),'kept',to_jsonb(kept));
end $$;
revoke all on function public.tm_push_remove(text,text[]) from public;
grant execute on function public.tm_push_remove(text,text[]) to anon,authenticated;
