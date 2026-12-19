-- Undo 20261219120000: every tick cleared on each owner check, email from fixing too.

create or replace function public.tm_owner_check_start(p_ws uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare w public.tm_workspaces;n integer;was text;
begin
 if not ca_private.is_territory_owner() then raise exception 'SuperAdmin access required' using errcode='42501'; end if;
 select count(*) into n from public.tm_territories where workspace_id=p_ws and image is not null;
 if n=0 then raise exception 'Save the cards into this workspace first (generator: Print, then Send all to the territory manager)'; end if;
 select review_state into was from public.tm_workspaces where id=p_ws;
 update public.tm_workspaces set review_state='owner' where id=p_ws and review_state in('none','owner','fixing','changes') returning * into w;
 if w.id is null then raise exception 'These cards are with the congregation or already approved'; end if;
 -- Fresh ticks for this check; edit notes stay, so the admin's requested changes show here too.
 update public.tm_territories set review_ok_at=null where workspace_id=p_ws;
 -- Tell the owners the cards wait for their check (not again while a check is already open).
 if was<>'owner' then
  perform ca_private.tm_owner_mail('tm-owner-check:'||p_ws||':'||extract(epoch from now())::bigint,'Cards ready for your check · '||w.name,
   n||' cards for '||w.name||' are ready for your check. Open the workspace, look at each card and its landmarks, and write an edit under any card that needs one.'||chr(10)||
   'Then press "Apply my edits", or "Send to the congregation" when every card is right.'||chr(10)||ca_private.tm_ws_link(p_ws));
 end if;
 return jsonb_build_object('review_state',w.review_state,'cards',n);
end $$;
