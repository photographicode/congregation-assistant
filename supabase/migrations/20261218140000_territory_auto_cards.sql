-- Automatic cards (owner, 2026-12-18: "the main job is to reduce the work load of the owner").
-- The draft job now also makes the cards. It asks for a push key for the request's workspace (only while that
-- workspace has no cards and nobody is checking it), pushes every card with that key, then opens the owner check,
-- which emails the owners "Cards ready for your check". The draft email says so when the cards are already made.
-- Both functions need the draft job's secret, like tm_auto_queue. Undo: 20261218140000_territory_auto_cards.down.sql.

create or replace function public.tm_auto_cards_key(p_secret text,p_request uuid) returns text language plpgsql security definer set search_path='' as $$
declare ws uuid;k text;
begin
 if not ca_private.tm_auto_ok(p_secret) then raise exception 'Not allowed' using errcode='42501'; end if;
 ws=ca_private.tm_request_workspace(p_request);
 -- Never over cards someone already made, or a workspace that is being checked.
 if ws is null or exists(select 1 from public.tm_territories where workspace_id=ws)
  or not exists(select 1 from public.tm_workspaces where id=ws and review_state='none') then return null; end if;
 k=replace(gen_random_uuid()::text,'-','')||replace(gen_random_uuid()::text,'-','');
 insert into ca_private.tm_push_keys(workspace_id,key_hash) values(ws,ca_private.tm_push_hash(k))
  on conflict(workspace_id) do update set key_hash=excluded.key_hash,created_at=now(),used_at=null;
 return k;
end $$;
revoke all on function public.tm_auto_cards_key(text,uuid) from public,anon,authenticated;
grant execute on function public.tm_auto_cards_key(text,uuid) to anon;

-- After the last card: open the owner check and tell the owners. Returns how many cards have a picture.
create or replace function public.tm_auto_cards_done(p_secret text,p_request uuid) returns integer language plpgsql security definer set search_path='' as $$
declare w public.tm_workspaces;n integer;
begin
 if not ca_private.tm_auto_ok(p_secret) then raise exception 'Not allowed' using errcode='42501'; end if;
 select * into w from public.tm_workspaces where request_id=p_request order by created_at limit 1;
 if w.id is null then return 0; end if;
 select count(*) into n from public.tm_territories where workspace_id=w.id and image is not null;
 if n=0 then return 0; end if;
 update public.tm_workspaces set review_state='owner' where id=w.id and review_state='none';
 if found then
  perform ca_private.tm_owner_mail('tm-owner-check:'||w.id||':'||extract(epoch from now())::bigint,'Cards ready for your check · '||w.name,
   n||' cards for '||w.name||' were made automatically from the request and are ready for your check. Open the workspace, look at each card and its landmarks, and write an edit under any card that needs one.'||chr(10)||
   'Then press "Apply my edits", or "Send to the congregation" when every card is right.'||chr(10)||ca_private.tm_ws_link(w.id));
 end if;
 return n;
end $$;
revoke all on function public.tm_auto_cards_done(text,uuid) from public,anon,authenticated;
grant execute on function public.tm_auto_cards_done(text,uuid) to anon;

-- The draft email: when the cards are already in the workspace, point there instead of to the generator import.
create or replace function public.tm_auto_draft_save(p_secret text,p_request uuid,p_kml text,p_summary text) returns void language plpgsql security definer set search_path='' as $$
declare cong text; bytes bytea=convert_to(coalesce(p_kml,''),'UTF8'); ok boolean=p_kml is not null; a text; ws uuid; cards integer=0;
begin
 if not ca_private.tm_auto_ok(p_secret) then raise exception 'Not allowed' using errcode='42501'; end if;
 select congregation_name into cong from ca_private.territory_requests where id=p_request;
 if cong is null or not exists(select 1 from ca_private.tm_auto_drafts where request_id=p_request and state='queued') then return; end if;
 if ok and octet_length(bytes) not between 1 and 5242880 then
  ok=false; p_summary='The automatic draft was too large to store ('||octet_length(bytes)||' bytes).'||chr(10)||chr(10)||coalesce(p_summary,'');
 end if;
 if ok then
  insert into ca_private.territory_request_files(request_id,file_name,kind,size_bytes,content) values(p_request,'auto-draft.kml','kml',octet_length(bytes),bytes);
 end if;
 update ca_private.tm_auto_drafts set state=case when ok then 'ready' else 'failed' end,updated_at=now() where request_id=p_request;
 select id into ws from public.tm_workspaces where request_id=p_request order by created_at limit 1;
 if ws is not null then select count(*) into cards from public.tm_territories where workspace_id=ws and image is not null; end if;
 for a in select email from ca_private.tm_superadmins loop
  insert into ca_private.mail_outbox(dedupe,email,subject,body) values('tm-auto-draft:'||p_request||':'||a,a,
   case when ok then 'Automatic territory draft ready · ' else 'Automatic territory draft failed · ' end||cong,
   left(coalesce(p_summary,''),60000)||chr(10)||chr(10)||
   case when ok and cards>0 then 'The '||cards||' cards are already in the workspace and wait for your check: '||ca_private.tm_ws_link(ws)||chr(10)||
    'To change the split itself: territory.congregationassistant.com → Requests → '||cong||' → auto-draft.kml → Open in generator.'
   when ok then 'To check it: territory.congregationassistant.com → Requests → '||cong||' → auto-draft.kml → Open in generator → Import as territories. '||
    'Merge or rename there, then send the cards to the admin for review as usual.'
   else 'Open the request in Requests and make the territories in the generator by hand.' end||chr(10)||'Reference: '||p_request)
  on conflict(dedupe) do nothing;
 end loop;
end $$;
revoke all on function public.tm_auto_draft_save(text,uuid,text,text) from public,anon,authenticated;
grant execute on function public.tm_auto_draft_save(text,uuid,text,text) to anon;
