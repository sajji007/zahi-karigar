-- v4: email sign-in and encrypted cloud backups for app accounts.
-- Email is optional for older accounts (made with phone only). One email per account type.
ALTER TABLE users ADD COLUMN email TEXT;
CREATE UNIQUE INDEX idx_users_role_email ON users(role, email) WHERE email IS NOT NULL;

-- The app's backup recovery key, wrapped (encrypted) on the device with a key made from
-- the account password. The server never sees the recovery key itself.
ALTER TABLE users ADD COLUMN backup_key_wrapped TEXT;

-- A backup file (.zkbak, already encrypted on the device) stored in parts of up to 512 KB.
CREATE TABLE cloud_backups (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES users(id),
  file_name TEXT NOT NULL,
  size_bytes INTEGER NOT NULL,
  sha256 TEXT NOT NULL,
  parts INTEGER NOT NULL,
  device TEXT,
  complete INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL
);
CREATE INDEX idx_cloud_backups_user ON cloud_backups(user_id, created_at);

CREATE TABLE cloud_backup_parts (
  backup_id TEXT NOT NULL REFERENCES cloud_backups(id) ON DELETE CASCADE,
  idx INTEGER NOT NULL,
  data TEXT NOT NULL,
  PRIMARY KEY (backup_id, idx)
);
