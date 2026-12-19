-- Undo 20261219110000: the separate "We have your territory request" email, the earlier accepted email and owner alert.

create or replace function ca_private.territory_request_ack() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.contact_email is null or new.contact_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then return new; end if;
 insert into ca_private.mail_outbox(dedupe,email,subject,body) values('territory-request-received:'||new.id,new.contact_email,
  'We have your territory request · '||new.congregation_name,
  'Dear '||new.contact_name||','||chr(10)||chr(10)||
  'Thank you for your territory request for '||new.congregation_name||'. It has reached us safely.'||chr(10)||chr(10)||
  'What happens next:'||chr(10)||
  '1. We look at your boundary file and reply within a few days.'||chr(10)||
  '2. We draw the territories, and you can give each one its local name on one private link.'||chr(10)||
  '3. We make the Territory Map Cards. You check them on one private link and approve them or ask for changes.'||chr(10)||
  '4. We make the full map and email you when everything is ready for use.'||chr(10)||chr(10)||
  'Follow your request here: https://territory.congregationassistant.com/?territory-track#token='||new.track_token||chr(10)||chr(10)||
  'There is no fee. We accept only voluntary donations. If you have a question, reply to this email.'||chr(10)||chr(10)||
  'Warm regards,'||chr(10)||'Congregation Assistant · Territories'||chr(10)||'support@congregationassistant.com')
 on conflict(dedupe) do nothing;
 return new;
end $$;
drop trigger if exists mail_ack on ca_private.territory_requests;
create trigger mail_ack after insert on ca_private.territory_requests for each row execute function ca_private.territory_request_ack();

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
  body=hello||'Thank you for your request for '||new.congregation_name||'. We have accepted it and started the work.'||chr(10)||chr(10)||
   'What happens next:'||chr(10)||'1. We draw the territories from your boundary, and you can name them on one private link.'||chr(10)||
   '2. We make the Territory Map Cards. We email you a private link to check them: approve them, or ask for changes. No sign-in is needed.'||chr(10)||
   '3. We make the full map and email you when everything is ready for use.'||chr(10)||chr(10)||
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
 review text=case tg_table_name when 'tm_applications' then 'https://territory.congregationassistant.com/ (Owner panel)' else 'https://congregationassistant.com/app/' end;
 j jsonb=to_jsonb(new);
begin
 insert into ca_private.mail_outbox(dedupe,email,subject,body)
 values('owner-alert:'||tg_table_name||':'||new.id,ca_private.owner_alert_email(),
  'New request: '||kind||' · '||coalesce(j->>'congregation_name','unknown congregation'),
  'A new '||lower(kind)||' request arrived.'||chr(10)||chr(10)||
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
