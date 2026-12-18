-- The review editor built when cards go to the congregation (20261218110000) started every territory with no landmarks.
-- Cards made by the draft job or pushed by the generator store their border landmarks (ca_private.tm_map_points), so the
-- editor now starts from those: the admin renames, moves or removes them instead of placing them all again.

create or replace function ca_private.tm_ensure_review_naming(p_ws uuid) returns void language plpgsql security definer set search_path='' as $$
declare terrs jsonb;w public.tm_workspaces;
begin
 if exists(select 1 from ca_private.territory_naming where workspace_id=p_ws) then return; end if;
 select * into w from public.tm_workspaces where id=p_ws;
 select jsonb_agg(jsonb_build_object('number',t.number,'geometry',t.boundary,
   'locality',case when t.name ~ ('^Territory '||t.number||'$') then '' else left(coalesce(t.name,''),150) end,
   'points',coalesce(mp.points,'[]'::jsonb)) order by t.number)
  into terrs from public.tm_territories t
  left join ca_private.tm_map_points mp on mp.workspace_id=p_ws and mp.number=t.number
  where t.workspace_id=p_ws and t.boundary->>'type' in('Polygon','MultiPolygon') and length(t.number) between 1 and 20;
 if terrs is null or w.id is null then return; end if;
 insert into ca_private.territory_naming(request_id,congregation,territories,landmarks_editable,workspace_id)
  values(w.request_id,left(w.name,150),terrs,true,p_ws);
end $$;
revoke all on function ca_private.tm_ensure_review_naming(uuid) from public,anon,authenticated;
