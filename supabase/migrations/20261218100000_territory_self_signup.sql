-- Self-serve territory workspaces and automatic acceptance, 2026-12-17 (owner request):
-- 1. tm_sign_up: a person signed in with Google makes a workspace at once. The signed-in Google account and the
--    congregation's email are its admins; the phone number is required. It is recorded as an approved application,
--    so the owner still sees it (and gets the usual alert).
-- 2. Territory map requests are accepted the moment they arrive: the existing triggers then email the congregation,
--    make the workspace and start the automatic draft. The owner's check before the congregation's review stays.
-- 3. tm_send_feedback: a workspace member sends feedback; it is kept and emailed to support.
-- Down path: 20261218100000_territory_self_signup.down.sql.

-- 1. Self-serve sign-up -------------------------------------------------------------------------------------------
create or replace function public.tm_sign_up(p_congregation text,p_name text,p_congregation_email text,p_phone text) returns uuid
language plpgsql security definer set search_path='' as $$
declare me text=lower(coalesce(auth.jwt()->>'email',''));cong text=lower(trim(coalesce(p_congregation_email,'')));
 phone text=trim(coalesce(p_phone,''));ws uuid;
begin
 -- The creator is whoever is signed in, never an address typed into the form.
 if auth.uid() is null or not ca_private.tm_valid_email(me) then raise exception 'Sign in with Google first.' using errcode='42501'; end if;
 if p_congregation is null or length(trim(p_congregation)) not between 2 and 150 then raise exception 'Enter the congregation name (2 to 150 characters).'; end if;
 if p_name is null or length(trim(p_name)) not between 2 and 100 then raise exception 'Enter your name (2 to 100 characters).'; end if;
 if not ca_private.tm_valid_email(cong) then raise exception 'Enter the congregation''s email address.'; end if;
 if length(phone)>30 or length(regexp_replace(phone,'\D','','g')) not between 10 and 15 then raise exception 'Enter a phone number with 10 to 15 digits.'; end if;
 if ca_private.rate_hit('tm_sign_up:user',auth.uid()::text,86400)>3 or ca_private.rate_hit('tm_sign_up:ip',ca_private.client_ip(),3600)>5 then
  raise exception 'Too many new workspaces. Please wait and try again tomorrow.' using errcode='PT429';
 end if;
 perform pg_advisory_xact_lock(hashtextextended('tm-sign-up',0));
 if (select count(*) from ca_private.tm_applications where contact_email=me and status='approved')>=5 then
  raise exception 'This account has made 5 workspaces already. Write to support@congregationassistant.com for more.';
 end if;
 if (select count(*) from ca_private.tm_applications where created_at>now()-interval '1 hour')>=50 then
  raise exception 'Sign-ups are busy. Please try again later.';
 end if;
 insert into public.tm_workspaces(name) values(trim(p_congregation)) returning id into ws;
 insert into public.tm_members(workspace_id,email,role) values(ws,me,'admin'),(ws,cong,'admin') on conflict do nothing;
 insert into ca_private.tm_applications(contact_name,contact_email,admin_email,congregation_name,phone,status,workspace_id)
 values(trim(p_name),me,cong,trim(p_congregation),phone,'approved',ws);
 perform ca_private.tm_welcome(ws,me,trim(p_congregation));
 if cong<>me then perform ca_private.tm_welcome(ws,cong,trim(p_congregation)); end if;
 return ws;
end $$;
revoke all on function public.tm_sign_up(text,text,text,text) from public,anon;
grant execute on function public.tm_sign_up(text,text,text,text) to authenticated;

-- 2. Accept every territory map request on arrival ----------------------------------------------------------------
-- Moving to milestone 1 sets status in_progress (sync_stage), which emails the congregation (mail_contact) and
-- makes the workspace (make_workspace); the auto-draft runner then picks it up.
create or replace function ca_private.territory_request_auto_accept() returns trigger language plpgsql security definer set search_path='' as $$
begin
 -- status must be in the SET list: the mail and workspace triggers are 'after update of status'.
 update ca_private.territory_requests set stage=1,status='in_progress',updated_at=now() where id=new.id and status='new';
 return null;
end $$;
revoke all on function ca_private.territory_request_auto_accept() from public,anon,authenticated;
drop trigger if exists auto_accept on ca_private.territory_requests;
create trigger auto_accept after insert on ca_private.territory_requests for each row execute function ca_private.territory_request_auto_accept();

-- 3. Feedback ------------------------------------------------------------------------------------------------------
create table if not exists ca_private.tm_feedback(
 id uuid primary key default gen_random_uuid(),
 workspace_id uuid references public.tm_workspaces(id) on delete set null,
 email text not null,
 message text not null check(length(message) between 3 and 4000),
 created_at timestamptz not null default now()
);
alter table ca_private.tm_feedback enable row level security;
revoke all on ca_private.tm_feedback from public,anon,authenticated;
create or replace function public.tm_send_feedback(p_ws uuid,p_message text) returns void language plpgsql security definer set search_path='' as $$
declare me text=lower(coalesce(auth.jwt()->>'email',''));m text=trim(coalesce(p_message,''));fid uuid;w text;
begin
 perform ca_private.tm_need(p_ws);
 if length(m) not between 3 and 4000 then raise exception 'Write your feedback in 3 to 4000 characters.'; end if;
 if ca_private.rate_hit('tm_send_feedback:user',auth.uid()::text,3600)>5 then
  raise exception 'Thank you. Please wait an hour before sending more.' using errcode='PT429';
 end if;
 select name into w from public.tm_workspaces where id=p_ws;
 insert into ca_private.tm_feedback(workspace_id,email,message) values(p_ws,me,m) returning id into fid;
 insert into ca_private.mail_outbox(dedupe,email,subject,body) values('tm-feedback:'||fid,'support@congregationassistant.com',
  'Territory feedback · '||coalesce(w,'workspace'),'From: '||me||chr(10)||'Workspace: '||coalesce(w,'')||chr(10)||chr(10)||m)
 on conflict(dedupe) do nothing;
end $$;
revoke all on function public.tm_send_feedback(uuid,text) from public,anon;
grant execute on function public.tm_send_feedback(uuid,text) to authenticated;
