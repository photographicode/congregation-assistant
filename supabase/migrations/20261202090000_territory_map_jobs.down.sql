-- Undoes 20261202090000_territory_map_jobs.sql. Map links already saved on territories stay; the vault secret stays
-- (delete tm_map_runner_secret in Vault if wanted).
drop function if exists public.tm_map_runner_report(text,uuid,text,text,jsonb);
drop function if exists public.tm_map_runner_next(text);
drop function if exists public.tm_map_links(uuid);
drop function if exists public.tm_map_job_status(uuid);
drop function if exists public.tm_map_job_start(uuid);
drop function if exists ca_private.tm_map_job_json(ca_private.tm_map_jobs);
drop function if exists ca_private.tm_map_runner_ok(text);
drop table if exists ca_private.tm_map_jobs;
