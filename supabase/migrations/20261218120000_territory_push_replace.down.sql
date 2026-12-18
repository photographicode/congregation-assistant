-- Undo 20261218120000_territory_push_replace.sql: drop tm_push_remove and restore tm_push_territory from
-- 20261203090000_territory_generator_push.sql (run that file's tm_push_territory definition again).
drop function if exists public.tm_push_remove(text,text[]);
