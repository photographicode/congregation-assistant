-- Undoes 20261202110000_territory_auto_draft_wishes.sql: back to the 20261118100000 dispatch trigger and request reader.
drop function if exists public.tm_auto_queue(text);
create or replace function ca_private.tm_auto_dispatch() returns trigger language plpgsql security definer set search_path='' as $$
declare token text=(select decrypted_secret from vault.decrypted_secrets where name='github_dispatch_token');
begin
 if new.file_name like 'auto-draft%' or token is null then return new; end if;
 insert into ca_private.tm_auto_drafts(request_id) values(new.request_id) on conflict do nothing;
 if not found then return new; end if;
 perform net.http_post(
  url:='https://api.github.com/repos/photographicode/territory-manager/dispatches',
  headers:=jsonb_build_object('Authorization','Bearer '||token,'Accept','application/vnd.github+json',
   'X-GitHub-Api-Version','2022-11-28','User-Agent','congregation-assistant','Content-Type','application/json'),
  body:=jsonb_build_object('event_type','territory-request','client_payload',jsonb_build_object('request_id',new.request_id)),
  timeout_milliseconds:=10000);
 return new;
end $$;
revoke all on function ca_private.tm_auto_dispatch() from public,anon,authenticated;
create or replace function public.tm_auto_request(p_secret text,p_request uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare r jsonb;
begin
 if not ca_private.tm_auto_ok(p_secret) then raise exception 'Not allowed' using errcode='42501'; end if;
 if not exists(select 1 from ca_private.tm_auto_drafts where request_id=p_request and state='queued') then return null; end if;
 select jsonb_build_object('congregation',q.congregation_name,'name',f.file_name,'data',encode(f.content,'base64')) into r
  from ca_private.territory_request_files f join ca_private.territory_requests q on q.id=f.request_id
  where f.request_id=p_request and f.file_name not like 'auto-draft%' order by f.created_at,f.id limit 1;
 return r;
end $$;
