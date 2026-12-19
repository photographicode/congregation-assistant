-- Undo 20261219130000: the admin's naming edits stay in territory_naming_entries; the earlier owner emails.

drop trigger if exists apply_review_naming on public.tm_workspaces;
drop function if exists ca_private.tm_apply_review_naming();

create or replace function ca_private.tm_review_submit_do(p_ws uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare w public.tm_workspaces;n integer;list text;
begin
 select count(*),string_agg(number||': '||review_comment,chr(10) order by number) into n,list from public.tm_territories where workspace_id=p_ws and review_comment<>'';
 if n=0 then raise exception 'Write a comment on the cards that need a change, or approve all cards'; end if;
 update public.tm_workspaces set review_state='changes' where id=p_ws and review_state='review' returning * into w;
 if w.id is null then raise exception 'These cards are not open for review right now'; end if;
 perform ca_private.tm_owner_mail('tm-review-changes:'||p_ws||':'||w.review_round,'Card changes asked · '||w.name,
  w.name||' asked for changes on '||n||' card(s), round '||w.review_round||':'||chr(10)||chr(10)||left(list,6000)||chr(10)||chr(10)||
  'Fix them in the generator, then use "Save and send for review" again. The admin keeps the same review link.'||chr(10)||ca_private.tm_ws_link(p_ws));
 return jsonb_build_object('review_state',w.review_state,'comments',n);
end $$;

create or replace function ca_private.tm_review_approve_do(p_ws uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare w public.tm_workspaces;
begin
 if exists(select 1 from public.tm_territories where workspace_id=p_ws and review_comment<>'') then
  raise exception 'Some cards still have a change written on them. Send the changes, or clear those comments first.';
 end if;
 update public.tm_workspaces set review_state='approved',approved_at=now() where id=p_ws and review_state='review' returning * into w;
 if w.id is null then raise exception 'These cards are not open for review right now'; end if;
 if w.request_id is not null then update ca_private.territory_requests set stage=greatest(stage,3),status=status,updated_at=now() where id=w.request_id and status<>'declined'; end if;
 perform ca_private.tm_owner_mail('tm-review-approved:'||p_ws,'Cards approved · '||w.name,
  w.name||' approved all their territory cards. Next: the full map. Upload it in Requests when it is ready; that marks the request ready for use and emails them.'||chr(10)||ca_private.tm_ws_link(p_ws));
 return jsonb_build_object('review_state',w.review_state);
end $$;
