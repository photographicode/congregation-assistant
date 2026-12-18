-- Undo 20261218130000_territory_push_remove_safe.sql: run the tm_push_points definition in
-- 20261203120000_territory_map_refresh.sql and the tm_push_remove definition in 20261218120000_territory_push_replace.sql again,
-- then drop the sync helper.
drop function if exists ca_private.tm_sync_review_naming(uuid);
