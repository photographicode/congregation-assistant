-- Rows already built stay: they are the admin's names and landmarks.
drop trigger if exists review_naming_on_send on public.tm_workspaces;
drop function if exists ca_private.tm_review_naming_on_send();
drop function if exists ca_private.tm_ensure_review_naming(uuid);
