-- Undoes 20261218100000_territory_self_signup.sql. Workspaces already made by sign-up stay; requests go back to
-- waiting for the owner's Accept.
drop trigger if exists auto_accept on ca_private.territory_requests;
drop function if exists ca_private.territory_request_auto_accept();
drop function if exists public.tm_sign_up(text,text,text,text);
drop function if exists public.tm_send_feedback(uuid,text);
drop table if exists ca_private.tm_feedback;
