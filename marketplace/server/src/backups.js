// Encrypted cloud backups for app accounts. The app encrypts each backup on the device
// (.zkbak, AES-GCM with the user's recovery key) before upload, so the server only
// ever stores ciphertext. Files are sent in parts so each request stays small.
//
// Everything here is sized for Cloudflare's free plan: a D1 database holds at most
// 500 MB and a row at most 2 MB, and a free Worker gets very little CPU time per
// request. So backups are small (5 MB), only the newest 2 are kept per account, all
// backups together stay under a cap, and the server never decodes or hashes a whole
// file: the app checks the file's SHA-256 itself after download, and AES-GCM inside
// the file refuses any changed byte anyway.
import { HttpError, bad, json, readJson, str, uuid, nowIso, audit, notFound } from './util.js';
import { requireUser } from './auth.js';
import { checkWrapped } from './accounts.js';

export const PART_BYTES = 512 * 1024;      // raw bytes per part (base64 in JSON)
export const MAX_BACKUP_BYTES = 5 * 1024 * 1024;
export const KEEP = 2;                     // finished backups kept per account
// All cloud backups together, in MB, so the free 500 MB database never fills up.
const totalCapBytes = (env) => (Number(env.BACKUP_TOTAL_MB) > 0 ? Number(env.BACKUP_TOTAL_MB) : 250) * 1024 * 1024;
const PART_BODY_LIMIT = 800 * 1024;        // base64 of 512 KB plus JSON

/** Bytes held by a base64 string, without decoding it. */
const b64Bytes = (s) => (s.length / 4) * 3 - (s.endsWith('==') ? 2 : s.endsWith('=') ? 1 : 0);

async function own(env, id, user) {
  const r = await env.DB.prepare('SELECT * FROM cloud_backups WHERE id = ? AND user_id = ?').bind(id, user.id).first();
  if (!r) throw notFound('backup_not_found');
  return r;
}

const view = (r) => ({ id: r.id, file_name: r.file_name, size_bytes: r.size_bytes, sha256: r.sha256, parts: r.parts, device: r.device, created_at: r.created_at });

/** POST /api/me/backups: start an upload. */
export async function startBackup(env, request, user) {
  requireUser(user, 'customer', 'karigar');
  const b = await readJson(request);
  const fileName = str(b.file_name, 'file_name', { min: 3, max: 120 });
  if (!/^[A-Za-z0-9._ -]+\.zkbak$/.test(fileName)) throw bad('bad_file', 'Only Zahi Karigar backup files (.zkbak) can be uploaded');
  const size = Number(b.size_bytes);
  if (!Number.isInteger(size) || size < 1) throw bad('bad_size', 'File size is missing');
  if (size > MAX_BACKUP_BYTES) throw new HttpError(413, 'too_large', 'Backup is larger than 5 MB');
  const sha = String(b.sha256 || '').toLowerCase();
  if (!/^[0-9a-f]{64}$/.test(sha)) throw bad('bad_hash', 'File check value is missing');
  const parts = Math.ceil(size / PART_BYTES);
  const device = str(b.device, 'device', { max: 60, optional: true });
  // Drop unfinished uploads older than a day.
  const dayAgo = new Date(new Date(nowIso(env)).getTime() - 86400_000).toISOString();
  await env.DB.prepare('DELETE FROM cloud_backups WHERE user_id = ? AND complete = 0 AND created_at < ?').bind(user.id, dayAgo).run();
  const open = await env.DB.prepare('SELECT count(*) AS n FROM cloud_backups WHERE user_id = ? AND complete = 0').bind(user.id).first();
  if (open.n >= 3) throw new HttpError(429, 'busy', 'Another backup upload is still running. Try again later.');
  // Space for this file, counting what this account will free when it finishes.
  const used = await env.DB.prepare('SELECT coalesce(sum(size_bytes), 0) AS n FROM cloud_backups').first();
  const mine = await env.DB.prepare('SELECT size_bytes FROM cloud_backups WHERE user_id = ? AND complete = 1 ORDER BY created_at DESC, rowid DESC LIMIT -1 OFFSET ?').bind(user.id, KEEP - 1).all();
  const freed = mine.results.reduce((a, x) => a + x.size_bytes, 0);
  if (used.n - freed + size > totalCapBytes(env)) {
    throw new HttpError(507, 'storage_full', 'Online backup space is full right now. Your data is safe on this device. Please tell Zahi Tech.');
  }
  const id = uuid();
  await env.DB.prepare('INSERT INTO cloud_backups (id, user_id, file_name, size_bytes, sha256, parts, device, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?)')
    .bind(id, user.id, fileName, size, sha, parts, device, nowIso(env)).run();
  return json({ id, parts, part_bytes: PART_BYTES }, 201);
}

/** PUT /api/me/backups/:id/parts/:n  body { data: base64 } */
export async function putPart(env, request, id, n, user) {
  requireUser(user, 'customer', 'karigar');
  const r = await own(env, id, user);
  if (r.complete) throw new HttpError(409, 'finished', 'This backup is already finished');
  const idx = Number(n);
  if (!Number.isInteger(idx) || idx < 0 || idx >= r.parts) throw bad('bad_part', 'Wrong part number');
  const b = await readJson(request, PART_BODY_LIMIT);
  if (typeof b.data !== 'string' || b.data.length % 4 !== 0 || !/^[A-Za-z0-9+/]*={0,2}$/.test(b.data)) throw bad('bad_data', 'Part data must be base64');
  const expect = idx < r.parts - 1 ? PART_BYTES : r.size_bytes - PART_BYTES * (r.parts - 1);
  if (b64Bytes(b.data) !== expect) throw bad('bad_part_size', `Part ${idx} should be ${expect} bytes`);
  await env.DB.prepare('INSERT OR REPLACE INTO cloud_backup_parts (backup_id, idx, data) VALUES (?, ?, ?)').bind(id, idx, b.data).run();
  return json({ ok: true });
}

/** POST /api/me/backups/:id/finish: check every part arrived, then keep the newest few. */
export async function finishBackup(env, id, user) {
  requireUser(user, 'customer', 'karigar');
  const r = await own(env, id, user);
  if (r.complete) return json({ backup: view(r) });
  const have = await env.DB.prepare('SELECT count(*) AS n FROM cloud_backup_parts WHERE backup_id = ?').bind(id).first();
  if (have.n !== r.parts) throw bad('missing_parts', `Only ${have.n} of ${r.parts} parts arrived`);
  await env.DB.prepare('UPDATE cloud_backups SET complete = 1 WHERE id = ?').bind(id).run();
  const old = await env.DB.prepare('SELECT id FROM cloud_backups WHERE user_id = ? AND complete = 1 ORDER BY created_at DESC, rowid DESC LIMIT -1 OFFSET ?').bind(user.id, KEEP).all();
  for (const o of old.results) await env.DB.prepare('DELETE FROM cloud_backups WHERE id = ?').bind(o.id).run();
  await audit(env, user.id, 'backup.upload', 'cloud_backup', id, { size: r.size_bytes });
  return json({ backup: view({ ...r, complete: 1 }) });
}

/** GET /api/me/backups */
export async function listBackups(env, user) {
  requireUser(user, 'customer', 'karigar');
  const rows = await env.DB.prepare('SELECT * FROM cloud_backups WHERE user_id = ? AND complete = 1 ORDER BY created_at DESC, rowid DESC').bind(user.id).all();
  const k = await env.DB.prepare('SELECT backup_key_wrapped FROM users WHERE id = ?').bind(user.id).first();
  return json({ backups: rows.results.map(view), keep: KEEP, max_bytes: MAX_BACKUP_BYTES, has_key: !!k.backup_key_wrapped });
}

/** GET /api/me/backups/:id/parts/:n */
export async function getPart(env, id, n, user) {
  requireUser(user, 'customer', 'karigar');
  const r = await own(env, id, user);
  if (!r.complete) throw notFound('backup_not_found');
  const p = await env.DB.prepare('SELECT data FROM cloud_backup_parts WHERE backup_id = ? AND idx = ?').bind(id, Number(n)).first();
  if (!p) throw notFound('part_not_found');
  return json({ data: p.data });
}

/** GET /api/me/backup-key and PUT /api/me/backup-key { wrapped } */
export async function getBackupKey(env, user) {
  requireUser(user, 'customer', 'karigar');
  const k = await env.DB.prepare('SELECT backup_key_wrapped FROM users WHERE id = ?').bind(user.id).first();
  return json({ wrapped: k.backup_key_wrapped || null });
}

export async function putBackupKey(env, request, user) {
  requireUser(user, 'customer', 'karigar');
  const b = await readJson(request);
  const w = checkWrapped(b.wrapped ?? null);
  await env.DB.prepare('UPDATE users SET backup_key_wrapped = ?, updated_at = ? WHERE id = ?').bind(w, nowIso(env), user.id).run();
  return json({ ok: true });
}
