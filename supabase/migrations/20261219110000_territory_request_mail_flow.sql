-- Request emails for the automatic flow (2026-12-19, found while testing a guest request end to end).
-- 1. Every territory request is accepted the moment it arrives (20261218100000), so the congregation got two emails at
--    once: "We have your territory request" and "Your territory request is accepted". Now only the second is sent, and it
--    describes what really happens: cards drawn and checked, one private link to check them with the territory overseer,
--    final once approved.
-- 2. The owner's alert for a territory request linked to the main app; it now links to the territory site's Requests and
--    says the request was accepted and is being drafted by itself.
-- Down: 20261219110000_territory_request_mail_flow.down.sql.

drop trigger if exists mail_ack on ca_private.territory_requests;

create or replace function ca_private.territory_request_mail() returns trigger language plpgsql security definer set search_path='' as $$
declare
 track text='https://territory.congregationassistant.com/?territory-track#token='||new.track_token;
 hello text='Dear '||new.contact_name||','||chr(10)||chr(10);
 bye text=chr(10)||chr(10)||'Follow your request here: '||track||chr(10)||chr(10)||'Warm regards,'||chr(10)||'Congregation Assistant · Territories'||chr(10)||'support@congregationassistant.com';
 kind text;subject text;body text;
begin
 if new.status is not distinct from old.status then return new; end if;
 if new.status='in_progress' then
  kind='accepted';subject='Your territory request is accepted · '||new.congregation_name;
  body=hello||'Thank you for your request for '||new.congregation_name||'. It has reached us safely, and the work has started.'||chr(10)||chr(10)||
   'What happens next:'||chr(10)||
   '1. Your territories are drawn from the boundary file and made into Territory Map Cards. We check every card ourselves.'||chr(10)||
   '2. We email you a private link to check the cards with your territory overseer. Approve them, or write under a card what to change. No sign-in is needed.'||chr(10)||
   '3. Once you approve, the cards are final. We email you when the cards and the full map are ready to use.'||chr(10)||chr(10)||
   'You can see each step on the link below. If we need anything from you, we will write to this address.'||chr(10)||chr(10)||
   'There is no fee. We accept only voluntary donations.';
 elsif new.status='declined' then
  kind='declined';subject='About your territory request · '||new.congregation_name;
  body=hello||'Thank you for your request for '||new.congregation_name||'. We are sorry, but we cannot take it on at this time.'||chr(10)||chr(10)||
   'If something was missing, such as the boundary KML file, you are welcome to send a new request with it:'||chr(10)||
   'https://territory.congregationassistant.com/?request=territory'||chr(10)||chr(10)||
   'For questions, reply to this email.';
 elsif new.status='done' then
  kind='ready';subject='Your territories are ready for use · '||new.congregation_name;
  body=hello||'Good news: the territories for '||new.congregation_name||' are ready for use.'||chr(10)||chr(10)||
   'How to start:'||chr(10)||
   '1. Open https://territory.congregationassistant.com/ and choose Sign in.'||chr(10)||
   '2. Use the Google account '||new.contact_email||'. It is the first admin and can add other admins and viewers.'||chr(10)||
   '3. On the dashboard, download every card (one PDF, or images in a ZIP file) and the full map.'||chr(10)||
   '4. Open a territory to assign it, share its card by link, and keep the S-13 record.'||chr(10)||chr(10)||
   'The guide shows every step (PDF):'||chr(10)||'https://territory.congregationassistant.com/app/assets/territory-guide.pdf'||chr(10)||chr(10)||
   'There is no fee. We accept only voluntary donations.';
 else
  return new;
 end if;
 insert into ca_private.mail_outbox(dedupe,email,subject,body) values('territory-request-'||kind||':'||new.id,new.contact_email,subject,body||bye)
 on conflict(dedupe) do nothing;
 return new;
end $$;

create or replace function ca_private.alert_owner_of_request() returns trigger language plpgsql security definer set search_path='' as $$
declare kind text=case tg_table_name when 'territory_requests' then 'Territory maps' when 'tm_applications' then 'Territory workspace' else 'Workspace' end;
 review text=case tg_table_name when 'tm_applications' then 'https://territory.congregationassistant.com/ (Owner panel)' when 'territory_requests' then 'https://territory.congregationassistant.com/?territory (Requests)' else 'https://congregationassistant.com/app/' end;
 j jsonb=to_jsonb(new);
begin
 insert into ca_private.mail_outbox(dedupe,email,subject,body)
 values('owner-alert:'||tg_table_name||':'||new.id,ca_private.owner_alert_email(),
  'New request: '||kind||' · '||coalesce(j->>'congregation_name','unknown congregation'),
  'A new '||lower(kind)||' request arrived.'||case when tg_table_name='territory_requests' then ' It was accepted automatically: the draft and the cards are made by themselves, and you are emailed when they wait for your check.' else '' end||chr(10)||chr(10)||
  'Congregation: '||coalesce(j->>'congregation_name','')||chr(10)||
  'Name: '||coalesce(j->>'contact_name','')||chr(10)||
  'Email: '||coalesce(j->>'contact_email','')||chr(10)||
  case when j ? 'admin_email' then 'Administrator Gmail: '||coalesce(j->>'admin_email','')||chr(10) else '' end||
  case when coalesce(j->>'phone','')<>'' then 'Phone: '||(j->>'phone')||chr(10) else '' end||
  case when coalesce(j->>'details','')<>'' then chr(10)||'Details:'||chr(10)||(j->>'details')||chr(10) else '' end||
  chr(10)||'Review it here: '||review||chr(10)||'Reference: '||new.id)
 on conflict(dedupe) do nothing;
 return new;
end $$;
