-- Automatic draft, part 3: the job's key is checked by its SHA-256 fingerprint, so no one has to copy a secret out
-- of Vault. The key itself lives only in territory-manager's GitHub secret TM_AUTO_SECRET; this file holds its
-- fingerprint, which is safe to publish. The old Vault secret tm_auto_secret still works too.
-- To change the key: put a new one in the GitHub secret and its fingerprint (sha256, hex) in a new migration.
-- Needs 20261118100000_territory_auto_draft.sql. Safe to run more than once.
-- Down: 20261203090000_territory_auto_key_hash.down.sql.
create or replace function ca_private.tm_auto_ok(p_secret text) returns boolean language sql stable security definer set search_path='' as $$
 select coalesce(length(p_secret)>=32 and (
  encode(pg_catalog.sha256(convert_to(p_secret,'UTF8')),'hex')='7cb95d1a853cfd82bec36d2db199c7f4259e4376764150b2ef0b7852c7dc2ad3'
  or p_secret=(select decrypted_secret from vault.decrypted_secrets where name='tm_auto_secret')),false)
$$;
revoke all on function ca_private.tm_auto_ok(text) from public,anon,authenticated;
