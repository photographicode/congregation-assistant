-- The admin's "Check name and landmarks" editor in the card review needs a naming row for the workspace.
-- Only the generator's "Save and check the cards" made one, so cards pushed another way reached review without it.
-- Now, whenever cards go to the congregation for review and none exists, one is built from the cards' outlines:
-- locality from the card name, no landmarks yet; the admin adds, moves, renames and removes them on the map.

create or replace function ca_private.tm_ensure_review_naming(p_ws uuid) returns void language plpgsql security definer set search_path='' as $$
declare terrs jsonb;w public.tm_workspaces;
begin
 if exists(select 1 from ca_private.territory_naming where workspace_id=p_ws) then return; end if;
 select * into w from public.tm_workspaces where id=p_ws;
 select jsonb_agg(jsonb_build_object('number',t.number,'geometry',t.boundary,
   'locality',case when t.name ~ ('^Territory '||t.number||'$') then '' else left(coalesce(t.name,''),150) end,'points','[]'::jsonb) order by t.number)
  into terrs from public.tm_territories t
  where t.workspace_id=p_ws and t.boundary->>'type' in('Polygon','MultiPolygon') and length(t.number) between 1 and 20;
 if terrs is null or w.id is null then return; end if;
 insert into ca_private.territory_naming(request_id,congregation,territories,landmarks_editable,workspace_id)
  values(w.request_id,left(w.name,150),terrs,true,p_ws);
end $$;
revoke all on function ca_private.tm_ensure_review_naming(uuid) from public,anon,authenticated;

create or replace function ca_private.tm_review_naming_on_send() returns trigger language plpgsql security definer set search_path='' as $$
begin
 perform ca_private.tm_ensure_review_naming(new.id);
 return null;
end $$;
revoke all on function ca_private.tm_review_naming_on_send() from public,anon,authenticated;
drop trigger if exists review_naming_on_send on public.tm_workspaces;
create trigger review_naming_on_send after update of review_state on public.tm_workspaces
 for each row when (new.review_state='review' and old.review_state is distinct from 'review')
 execute function ca_private.tm_review_naming_on_send();

-- Cards already with their congregation and no editor (Vadassery on 17 Dec 2026).
select ca_private.tm_ensure_review_naming(id) from public.tm_workspaces where review_state='review';
