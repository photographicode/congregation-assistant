-- Down path for 20261216090000_territory_owner_check.sql: back to sending cards straight to the admin.
drop function if exists public.tm_owner_check_start(uuid);
drop function if exists public.tm_owner_check_finish(uuid);
update public.tm_workspaces set review_state='none' where review_state in('owner','fixing');
alter table public.tm_workspaces drop constraint if exists tm_workspaces_review_state_check;
alter table public.tm_workspaces add constraint tm_workspaces_review_state_check check(review_state in('none','review','changes','approved'));

create or replace function ca_private.tm_review_open(p_ws uuid) returns void language plpgsql stable security definer set search_path='' as $$
begin
 if (select review_state from public.tm_workspaces where id=p_ws) is distinct from 'review' then raise exception 'These cards are not open for review right now'; end if;
end $$;

create or replace function public.tm_review_send(p_ws uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare w public.tm_workspaces;n integer;link text;
begin
 if not ca_private.is_territory_owner() then raise exception 'SuperAdmin access required' using errcode='42501'; end if;
 select count(*) into n from public.tm_territories where workspace_id=p_ws and image is not null;
 if n=0 then raise exception 'Save the cards into this workspace first (generator: Print, then Send all to the territory manager)'; end if;
 update public.tm_workspaces set review_state='review',review_round=review_round+1,review_sent_at=now() where id=p_ws returning * into w;
 if w.id is null then raise exception 'Workspace not found. Refresh the list.'; end if;
 link=ca_private.tm_review_url(ca_private.tm_review_token(p_ws));
 perform ca_private.tm_admin_mail(p_ws,'tm-review:'||p_ws||':'||w.review_round,
  case when w.review_round=1 then 'Your territory cards are ready to check · ' else 'Your corrected territory cards are ready · ' end||w.name,
  'Dear brother,'||chr(10)||chr(10)||
  case when w.review_round=1 then 'The '||n||' Territory Map Cards for '||w.name||' are ready for you to check.'
   else 'We have made the changes you asked for. The cards for '||w.name||' are ready to check again.' end||chr(10)||chr(10)||
  '1. Open your review link (no sign-in needed):'||chr(10)||link||chr(10)||
  '2. Look at each card. Press "Mark as right", or write what should change.'||chr(10)||
  '3. Press "Send changes", or "Approve all cards" when everything is right.'||chr(10)||chr(10)||
  'Please keep this link to yourself: anyone with it can approve the cards.'||chr(10)||chr(10)||
  'Warm regards,'||chr(10)||'Congregation Assistant · Territories'||chr(10)||'support@congregationassistant.com');
 if w.request_id is not null then update ca_private.territory_requests set stage=greatest(stage,2),status=status,updated_at=now() where id=w.request_id and status<>'declined'; end if;
 return jsonb_build_object('review_state',w.review_state,'review_round',w.review_round,'cards',n,'link',link);
end $$;
