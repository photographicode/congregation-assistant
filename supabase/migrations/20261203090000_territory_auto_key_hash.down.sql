-- Undoes 20261203090000_territory_auto_key_hash.sql: only the Vault secret is accepted again.
create or replace function ca_private.tm_auto_ok(p_secret text) returns boolean language sql stable security definer set search_path='' as $$
 select coalesce(length(p_secret)>=32 and p_secret=(select decrypted_secret from vault.decrypted_secrets where name='tm_auto_secret'),false)
$$;
revoke all on function ca_private.tm_auto_ok(text) from public,anon,authenticated;
