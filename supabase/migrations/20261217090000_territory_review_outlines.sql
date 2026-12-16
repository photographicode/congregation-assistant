-- Territory outlines for the card review's "merge with" picker (owner, 2026-12-17): the browser works out from
-- them which territories touch, so a reviewer can only suggest joining a card with a neighbour. Read-only.
create or replace function public.tm_review_outlines(p_ws uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 perform ca_private.tm_need(p_ws);
 return (select coalesce(jsonb_agg(jsonb_build_object('number',number,'boundary',boundary)),'[]'::jsonb)
  from public.tm_territories where workspace_id=p_ws and boundary is not null);
end $$;

create or replace function public.tm_review_link_outlines(p_token text) returns jsonb language plpgsql security definer set search_path='' as $$
declare ws uuid;
begin
 perform ca_private.rate_guard('tm_review_link_outlines',p_token,60,120,60);
 ws=ca_private.tm_review_link_ws(p_token);
 return (select coalesce(jsonb_agg(jsonb_build_object('number',number,'boundary',boundary)),'[]'::jsonb)
  from public.tm_territories where workspace_id=ws and boundary is not null);
end $$;

revoke all on function public.tm_review_outlines(uuid),public.tm_review_link_outlines(text) from public,anon,authenticated;
grant execute on function public.tm_review_outlines(uuid) to authenticated;
grant execute on function public.tm_review_link_outlines(text) to anon,authenticated;
