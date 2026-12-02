-- Automatic draft, part 2: the job reads the request's wishes, and drafts no longer wait for a GitHub token.
-- 1. tm_auto_request also returns the request details, so the job sees "[Territories: 60+]" (how many to make) and
--    "[Now: Done up to step 2 ...]" (the file holds the congregation's own territories, kept as drawn).
-- 2. Every new boundary file queues a draft, token or not. The territory-manager workflow also runs every 15 minutes
--    and asks tm_auto_queue for drafts still queued, so the github_dispatch_token vault secret is now optional: with it
--    a draft starts at once, without it within about 15 minutes.
-- Needs 20261118100000_territory_auto_draft.sql. Safe to run more than once.
-- Down: 20261202110000_territory_auto_draft_wishes.down.sql.

create or replace function ca_private.tm_auto_dispatch() returns trigger language plpgsql security definer set search_path='' as $$
declare token text=(select decrypted_secret from vault.decrypted_secrets where name='github_dispatch_token');
begin
 if new.file_name like 'auto-draft%' then return new; end if;
 insert into ca_private.tm_auto_drafts(request_id) values(new.request_id) on conflict do nothing;
 if not found or token is null then return new; end if;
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
 select jsonb_build_object('congregation',q.congregation_name,'name',f.file_name,'data',encode(f.content,'base64'),'details',q.details) into r
  from ca_private.territory_request_files f join ca_private.territory_requests q on q.id=f.request_id
  where f.request_id=p_request and f.file_name not like 'auto-draft%' order by f.created_at,f.id limit 1;
 return r;
end $$;
revoke all on function public.tm_auto_request(text,uuid) from public,anon,authenticated;
grant execute on function public.tm_auto_request(text,uuid) to anon;

-- For the scheduled job: drafts queued more than 2 minutes ago (a dispatched job has started on them by then) and less
-- than 2 days ago (an older one failed without reporting; the owner makes it by hand), oldest first.
create or replace function public.tm_auto_queue(p_secret text) returns uuid[] language plpgsql security definer set search_path='' as $$
begin
 if not ca_private.tm_auto_ok(p_secret) then raise exception 'Not allowed' using errcode='42501'; end if;
 return coalesce((select array_agg(request_id order by created_at) from (select request_id,created_at from ca_private.tm_auto_drafts
  where state='queued' and created_at between now()-interval '2 days' and now()-interval '2 minutes' order by created_at limit 5) d),'{}');
end $$;
revoke all on function public.tm_auto_queue(text) from public,anon,authenticated;
grant execute on function public.tm_auto_queue(text) to anon;

-- Requests that came in while there was no token were never queued: queue those of the last 2 days.
insert into ca_private.tm_auto_drafts(request_id)
 select distinct f.request_id from ca_private.territory_request_files f
 where f.file_name not like 'auto-draft%' and f.created_at > now()-interval '2 days'
on conflict do nothing;
