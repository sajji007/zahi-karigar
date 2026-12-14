import { test, describe, beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { createHash, randomBytes } from 'node:crypto';
import worker from '../src/index.js';
import { makeEnv } from './d1-shim.js';
import { PART_BYTES, KEEP } from '../src/backups.js';

let env;
async function call(method, path, body, token) {
  const h = {};
  if (body !== undefined) h['content-type'] = 'application/json';
  if (token) h.authorization = 'Bearer ' + token;
  const res = await worker.fetch(new Request('https://karigar.zahi.pk' + path, { method, headers: h, body: body === undefined ? undefined : JSON.stringify(body) }), env);
  return { status: res.status, body: await res.json() };
}

let t;
beforeEach(() => { t = new Date('2026-12-14T10:00:00Z').getTime(); env = makeEnv({ __now: () => new Date(t += 1000) }); });

async function customer(email = 'ahmed@example.com', phone = '03022222222') {
  const r = await call('POST', '/api/auth/register', { role: 'customer', name: 'Ahmed Khan', phone, email, password: 'customer-pass-1' });
  assert.equal(r.status, 201, JSON.stringify(r.body));
  return r.body;
}

async function upload(token, bytes, name = 'zk-backup.zkbak') {
  const sha = createHash('sha256').update(bytes).digest('hex');
  const s = await call('POST', '/api/me/backups', { file_name: name, size_bytes: bytes.length, sha256: sha, device: 'Test PC' }, token);
  assert.equal(s.status, 201, JSON.stringify(s.body));
  for (let i = 0; i < s.body.parts; i++) {
    const part = bytes.subarray(i * PART_BYTES, (i + 1) * PART_BYTES);
    const p = await call('PUT', `/api/me/backups/${s.body.id}/parts/${i}`, { data: Buffer.from(part).toString('base64') }, token);
    assert.equal(p.status, 200, JSON.stringify(p.body));
  }
  return { id: s.body.id, sha, fin: await call('POST', `/api/me/backups/${s.body.id}/finish`, {}, token) };
}

describe('email accounts', () => {
  test('register with email, log in with email or phone', async () => {
    const c = await customer('Ahmed@Example.com');
    assert.equal(c.user.email, 'ahmed@example.com');
    const e = await call('POST', '/api/auth/login', { role: 'customer', email: 'AHMED@example.com', password: 'customer-pass-1' });
    assert.equal(e.status, 200);
    assert.equal(e.body.user.email, 'ahmed@example.com');
    const p = await call('POST', '/api/auth/login', { role: 'customer', phone: '03022222222', password: 'customer-pass-1' });
    assert.equal(p.status, 200);
    const w = await call('POST', '/api/auth/login', { role: 'customer', email: 'ahmed@example.com', password: 'nope-nope-1' });
    assert.equal(w.status, 401);
    assert.match(w.body.message, /Email/);
  });

  test('same email cannot be used twice for one account type, bad email refused', async () => {
    await customer();
    const r = await call('POST', '/api/auth/register', { role: 'customer', name: 'Other', phone: '03033333333', email: 'ahmed@example.com', password: 'customer-pass-1' });
    assert.equal(r.status, 409);
    assert.equal(r.body.error, 'email_taken');
    const b = await call('POST', '/api/auth/register', { role: 'customer', name: 'Other', phone: '03033333333', email: 'not-an-email', password: 'customer-pass-1' });
    assert.equal(b.body.error, 'bad_email');
    // The same email can have a karigar account too.
    const k = await call('POST', '/api/auth/register', { role: 'karigar', name: 'Ahmed Fixes', phone: '03044444444', email: 'ahmed@example.com', password: 'karigar-pass-1', category_ids: ['cat-electrician'], area_ids: ['area-kpt-city'] });
    assert.equal(k.status, 201, JSON.stringify(k.body));
  });

  test('older phone-only account can add an email', async () => {
    const r = await call('POST', '/api/auth/register', { role: 'customer', name: 'Old User', phone: '03055555555', password: 'customer-pass-1' });
    assert.equal(r.body.user.email, null);
    const u = await call('PATCH', '/api/me', { email: 'old@example.com' }, r.body.token);
    assert.equal(u.status, 200);
    assert.equal(u.body.user.email, 'old@example.com');
  });
});

describe('cloud backup', () => {
  test('upload in parts, list, download, check', async () => {
    const c = await customer();
    const bytes = randomBytes(PART_BYTES * 2 + 1234);
    const { id, fin } = await upload(c.token, bytes);
    assert.equal(fin.status, 200, JSON.stringify(fin.body));
    const l = await call('GET', '/api/me/backups', undefined, c.token);
    assert.equal(l.body.backups.length, 1);
    assert.equal(l.body.backups[0].parts, 3);
    const got = [];
    for (let i = 0; i < 3; i++) {
      const p = await call('GET', `/api/me/backups/${id}/parts/${i}`, undefined, c.token);
      got.push(Buffer.from(p.body.data, 'base64'));
    }
    assert.ok(Buffer.concat(got).equals(Buffer.from(bytes)));
  });

  test('missing parts, wrong size, bad files and other users are refused', async () => {
    const c = await customer();
    const other = await customer('zara@example.com', '03066666666');
    const bytes = randomBytes(1000);
    const s = await call('POST', '/api/me/backups', { file_name: 'a.zkbak', size_bytes: 1000, sha256: 'a'.repeat(64) }, c.token);
    const f0 = await call('POST', `/api/me/backups/${s.body.id}/finish`, {}, c.token);
    assert.equal(f0.body.error, 'missing_parts');
    const small = await call('PUT', `/api/me/backups/${s.body.id}/parts/0`, { data: Buffer.from(bytes.subarray(0, 10)).toString('base64') }, c.token);
    assert.equal(small.body.error, 'bad_part_size');
    const x = await call('PUT', `/api/me/backups/${s.body.id}/parts/0`, { data: Buffer.from(bytes).toString('base64') }, other.token);
    assert.equal(x.status, 404);
    const junk = await call('PUT', `/api/me/backups/${s.body.id}/parts/0`, { data: 'abc' }, c.token);
    assert.equal(junk.body.error, 'bad_data');
    const exe = await call('POST', '/api/me/backups', { file_name: 'virus.exe', size_bytes: 10, sha256: 'a'.repeat(64) }, c.token);
    assert.equal(exe.body.error, 'bad_file');
    const big = await call('POST', '/api/me/backups', { file_name: 'a.zkbak', size_bytes: 6 * 1024 * 1024, sha256: 'a'.repeat(64) }, c.token);
    assert.equal(big.status, 413);
    const anon = await call('GET', '/api/me/backups');
    assert.equal(anon.status, 401);
  });

  test(`keeps only the newest ${KEEP}`, async () => {
    const c = await customer();
    const ids = [];
    for (let i = 0; i < KEEP + 2; i++) ids.push((await upload(c.token, randomBytes(100 + i))).id);
    const l = await call('GET', '/api/me/backups', undefined, c.token);
    assert.deepEqual(l.body.backups.map((b) => b.id), ids.slice(-KEEP).reverse());
  });

  test('all backups together stay under the free-plan cap', async () => {
    env.BACKUP_TOTAL_MB = 1;
    const a = await customer();
    const b = await customer('zara@example.com', '03066666666');
    await upload(a.token, randomBytes(700 * 1024));
    const full = await call('POST', '/api/me/backups', { file_name: 'b.zkbak', size_bytes: 400 * 1024, sha256: 'a'.repeat(64) }, b.token);
    assert.equal(full.status, 507);
    assert.equal(full.body.error, 'storage_full');
    // The same account can still replace its own old backups.
    await upload(a.token, randomBytes(200 * 1024));
    await upload(a.token, randomBytes(700 * 1024));
  });

  test('wrapped recovery key: save, read, re-wrap on password change', async () => {
    const c = await customer();
    const k0 = await call('GET', '/api/me/backup-key', undefined, c.token);
    assert.equal(k0.body.wrapped, null);
    const w = 'zkw1.' + 'A'.repeat(40);
    assert.equal((await call('PUT', '/api/me/backup-key', { wrapped: w }, c.token)).status, 200);
    assert.equal((await call('GET', '/api/me/backup-key', undefined, c.token)).body.wrapped, w);
    const bad = await call('PUT', '/api/me/backup-key', { wrapped: '<script>' }, c.token);
    assert.equal(bad.status, 400);
    const w2 = 'zkw1.' + 'B'.repeat(40);
    const pw = await call('POST', '/api/me/password', { old_password: 'customer-pass-1', new_password: 'customer-pass-2', backup_key_wrapped: w2 }, c.token);
    assert.equal(pw.status, 200);
    assert.equal((await call('GET', '/api/me/backup-key', undefined, c.token)).body.wrapped, w2);
  });
});
