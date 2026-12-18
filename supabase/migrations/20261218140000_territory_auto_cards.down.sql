-- Undo 20261218140000_territory_auto_cards.sql: the draft job stops making cards; the draft email goes back to the
-- generator-import wording of 20261118100000_territory_auto_draft.sql (restored below as it was).
drop function if exists public.tm_auto_cards_key(text,uuid);
drop function if exists public.tm_auto_cards_done(text,uuid);

create or replace function public.tm_auto_draft_save(p_secret text,p_request uuid,p_kml text,p_summary text) returns void language plpgsql security definer set search_path='' as $$
declare cong text; bytes bytea=convert_to(coalesce(p_kml,''),'UTF8'); ok boolean=p_kml is not null; a text;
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
 for a in select email from ca_private.tm_superadmins loop
  insert into ca_private.mail_outbox(dedupe,email,subject,body) values('tm-auto-draft:'||p_request||':'||a,a,
   case when ok then 'Automatic territory draft ready · ' else 'Automatic territory draft failed · ' end||cong,
   left(coalesce(p_summary,''),60000)||chr(10)||chr(10)||
   case when ok then 'To check it: territory.congregationassistant.com → Requests → '||cong||' → auto-draft.kml → Open in generator → Import as territories. '||
    'Merge or rename there, then send the cards to the admin for review as usual.'
   else 'Open the request in Requests and make the territories in the generator by hand.' end||chr(10)||'Reference: '||p_request)
  on conflict(dedupe) do nothing;
 end loop;
end $$;
revoke all on function public.tm_auto_draft_save(text,uuid,text,text) from public,anon,authenticated;
grant execute on function public.tm_auto_draft_save(text,uuid,text,text) to anon;
