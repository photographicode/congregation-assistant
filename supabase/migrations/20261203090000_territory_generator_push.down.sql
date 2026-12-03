-- Undoes 20261203090000_territory_generator_push.sql. Cards already pushed stay.
drop function if exists public.tm_push_territory(text,text,text,text,text,text,jsonb);
drop function if exists public.tm_push_workspace(text);
drop function if exists public.tm_push_link(uuid);
drop function if exists ca_private.tm_push_ws(text);
drop function if exists ca_private.tm_push_hash(text);
drop table if exists ca_private.tm_push_keys;
