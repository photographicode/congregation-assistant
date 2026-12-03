-- Undoes 20261203120000_territory_map_refresh.sql. My Maps already rebuilt stay as they are.
drop function if exists public.tm_map_runner_sync(text);
drop function if exists public.tm_push_points(text,text,jsonb);
drop table if exists ca_private.tm_map_points;
