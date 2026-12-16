-- The owner checks every card before the congregation sees it (2026-12-16, owner request).
-- New review states:
--   owner   the owner is checking the cards: a tick or an edit note under each card (same columns as the admin's review).
--   fixing  the owner asked for edits; they are applied, then the cards come back to the owner to check again.
-- Flow: none/changes/fixing -> owner (tm_owner_check_start) -> fixing (tm_owner_check_finish, with edit notes)
--       or -> review (tm_review_send, only from owner, clears the owner's notes and ticks, emails the admin).
-- The congregation's review (review -> changes/approved) is unchanged.
-- Needs 20261118090000_territory_review_link.sql. Safe to re-run. Down path: 20261216090000_territory_owner_check.down.sql.

alter table public.tm_workspaces drop constraint if exists tm_workspaces_review_state_check;
alter table public.tm_workspaces add constraint tm_workspaces_review_state_check check(review_state in('none','owner','fixing','review','changes','approved'));

-- Ticks and notes are open to the admin while in review, and to an owner while the owner checks.
create or replace function ca_private.tm_review_open(p_ws uuid) returns void language plpgsql stable security definer set search_path='' as $$
declare s text=(select review_state from public.tm_workspaces where id=p_ws);
begin
 if s='review' then return; end if;
 if s='owner' and ca_private.is_territory_owner() then return; end if;
 raise exception 'These cards are not open for review right now';
end $$;

-- Owner: start checking the cards (after saving them, after the admin asked for changes, or after edits were applied).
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

-- Owner: finish the check with edit notes; the edits are applied and the cards come back for another check.
create or replace function public.tm_owner_check_finish(p_ws uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare w public.tm_workspaces;n integer;
begin
 if not ca_private.is_territory_owner() then raise exception 'SuperAdmin access required' using errcode='42501'; end if;
 select count(*) into n from public.tm_territories where workspace_id=p_ws and review_comment<>'';
 if n=0 then raise exception 'Write an edit under the cards that need one, or send the cards for review'; end if;
 update public.tm_workspaces set review_state='fixing' where id=p_ws and review_state='owner' returning * into w;
 if w.id is null then raise exception 'These cards are not being checked right now'; end if;
 return jsonb_build_object('review_state',w.review_state,'edits',n);
end $$;

-- Sending for review: only after the owner's check, with no edit left open; the admin starts with clean cards.
create or replace function public.tm_review_send(p_ws uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare w public.tm_workspaces;n integer;link text;
begin
 if not ca_private.is_territory_owner() then raise exception 'SuperAdmin access required' using errcode='42501'; end if;
 select count(*) into n from public.tm_territories where workspace_id=p_ws and image is not null;
 if n=0 then raise exception 'Save the cards into this workspace first (generator: Print, then Send all to the territory manager)'; end if;
 if (select review_state from public.tm_workspaces where id=p_ws) is distinct from 'owner' then
  raise exception 'Check the cards yourself first: open the workspace, then send them from there';
 end if;
 if exists(select 1 from public.tm_territories where workspace_id=p_ws and review_comment<>'') then
  raise exception 'Some cards still have an edit written under them. Apply the edits first, or clear those notes.';
 end if;
 update public.tm_territories set review_ok_at=null,review_comment='',review_comment_at=null where workspace_id=p_ws;
 update public.tm_workspaces set review_state='review',review_round=review_round+1,review_sent_at=now() where id=p_ws returning * into w;
 link=ca_private.tm_review_url(ca_private.tm_review_token(p_ws));
 perform ca_private.tm_admin_mail(p_ws,'tm-review:'||p_ws||':'||w.review_round,
  case when w.review_round=1 then 'Your territory cards are ready to check · ' else 'Your corrected territory cards are ready · ' end||w.name,
  'Dear brother,'||chr(10)||chr(10)||
  case when w.review_round=1 then 'The '||n||' Territory Map Cards for '||w.name||' are ready for you to check.'
   else 'We have made the changes you asked for. The cards for '||w.name||' are ready to check again.' end||chr(10)||chr(10)||
  '1. Open your review link (no sign-in needed):'||chr(10)||link||chr(10)||
  '2. Look at each card closely: its borders, its name and its landmarks. Press "Mark as right", or write what should change.'||chr(10)||
  '3. Go through the cards with the territory overseer.'||chr(10)||
  '4. Press "Send changes", or "Approve all cards" when everything is right.'||chr(10)||chr(10)||
  'Please check thoroughly. Once you approve, the cards are final and no further edits can be made.'||chr(10)||chr(10)||
  'Please keep this link to yourself: anyone with it can approve the cards.'||chr(10)||chr(10)||
  'Warm regards,'||chr(10)||'Congregation Assistant · Territories'||chr(10)||'support@congregationassistant.com');
 if w.request_id is not null then update ca_private.territory_requests set stage=greatest(stage,2),status=status,updated_at=now() where id=w.request_id and status<>'declined'; end if;
 return jsonb_build_object('review_state',w.review_state,'review_round',w.review_round,'cards',n,'link',link);
end $$;

revoke all on function public.tm_owner_check_start(uuid),public.tm_owner_check_finish(uuid) from public,anon,authenticated;
grant execute on function public.tm_owner_check_start(uuid),public.tm_owner_check_finish(uuid) to authenticated;
