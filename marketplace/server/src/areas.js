// Requests for areas that are not in the list yet. Karigars and customers ask;
// the admin adds the area (or links an existing one) or dismisses the request.
import { HttpError, bad, json, notFound, readJson, str, text, uuid, nowIso, audit } from './util.js';
import { requireUser } from './auth.js';

const MAX_OPEN = 3;

export async function requestArea(env, request, user) {
  requireUser(user, 'customer', 'karigar');
  const b = await readJson(request);
  const city = str(b.city, 'city', { min: 2, max: 60 });
  const name = str(b.name, 'name', { min: 2, max: 60 });
  const note = text(b.note, 'note', { max: 300, optional: true });
  const open = await env.DB.prepare("SELECT count(*) AS n FROM area_requests WHERE user_id = ? AND status = 'open'").bind(user.id).first();
  if (open.n >= MAX_OPEN) throw bad('too_many_area_requests', `You already asked for ${MAX_OPEN} areas. Please wait until the team adds them.`);
  const same = await env.DB.prepare("SELECT 1 FROM area_requests WHERE user_id = ? AND status = 'open' AND lower(city) = lower(?) AND lower(name) = lower(?)")
    .bind(user.id, city, name).first();
  if (same) throw bad('already_requested_area', 'You already asked for this area');
  const id = uuid();
  await env.DB.prepare('INSERT INTO area_requests (id, user_id, city, name, note, created_at) VALUES (?, ?, ?, ?, ?, ?)')
    .bind(id, user.id, city, name, note, nowIso(env)).run();
  await audit(env, user.id, 'area_request.create', 'area_request', id, { city, name });
  return json({ area_request: { id, city, name, note, status: 'open' } }, 201);
}

export async function myAreaRequests(env, user) {
  requireUser(user, 'customer', 'karigar');
  const r = await env.DB.prepare(
    `SELECT q.id, q.city, q.name, q.note, q.status, q.admin_note, q.created_at, q.resolved_at, q.area_id, a.name_en AS area_en, a.name_ur AS area_ur
       FROM area_requests q LEFT JOIN areas a ON a.id = q.area_id WHERE q.user_id = ? ORDER BY q.created_at DESC LIMIT 20`).bind(user.id).all();
  return json({ area_requests: r.results });
}

export async function adminListAreaRequests(env, url) {
  const status = url.searchParams.get('status') || 'open';
  if (!['open', 'added', 'dismissed', 'all'].includes(status)) throw bad('bad_status', 'Unknown status');
  const r = await env.DB.prepare(
    `SELECT q.*, u.name AS user_name, u.phone AS user_phone, u.role AS user_role, a.name_en AS area_en
       FROM area_requests q JOIN users u ON u.id = q.user_id LEFT JOIN areas a ON a.id = q.area_id
      ${status === 'all' ? '' : 'WHERE q.status = ?'} ORDER BY q.created_at DESC LIMIT 100`).bind(...(status === 'all' ? [] : [status])).all();
  return json({ area_requests: r.results });
}

/**
 * POST /api/admin/area-requests/:id  { action: 'add', city, name_en, name_ur }
 *   | { action: 'link', area_id } | { action: 'dismiss', note }
 * 'add' makes a new area; 'link' uses one that exists. Both put a karigar who asked into that area.
 */
export async function adminAreaRequestAction(env, request, user, id) {
  const b = await readJson(request);
  const q = await env.DB.prepare('SELECT q.*, u.role AS user_role FROM area_requests q JOIN users u ON u.id = q.user_id WHERE q.id = ?').bind(id).first();
  if (!q) throw notFound('area_request_not_found');
  if (q.status !== 'open') throw new HttpError(409, 'already_done', 'This request was already handled');
  const now = nowIso(env);
  const note = text(b.note, 'note', { max: 300, optional: true });
  let areaId = null;
  if (b.action === 'add') {
    const city = str(b.city ?? q.city, 'city', { min: 2, max: 60 });
    const nameEn = str(b.name_en ?? q.name, 'name_en', { min: 2, max: 60 });
    const nameUr = str(b.name_ur, 'name_ur', { max: 60, optional: true });
    const dup = await env.DB.prepare('SELECT id FROM areas WHERE lower(city) = lower(?) AND lower(name_en) = lower(?)').bind(city, nameEn).first();
    if (dup) throw new HttpError(409, 'duplicate', 'This area already exists. Link it instead.');
    areaId = 'area-' + uuid().slice(0, 8);
    await env.DB.prepare('INSERT INTO areas (id, city, name_en, name_ur, sort_order, active) VALUES (?, ?, ?, ?, 0, 1)').bind(areaId, city, nameEn, nameUr).run();
    await audit(env, user.id, 'areas.save', 'areas', areaId, { name_en: nameEn, from_request: id });
  } else if (b.action === 'link') {
    areaId = str(b.area_id, 'area_id', { max: 64 });
    const a = await env.DB.prepare('SELECT 1 FROM areas WHERE id = ?').bind(areaId).first();
    if (!a) throw bad('bad_area', 'Unknown area');
  } else if (b.action !== 'dismiss') {
    throw bad('bad_action', 'Unknown action');
  }
  const stmts = [env.DB.prepare('UPDATE area_requests SET status = ?, area_id = ?, admin_note = ?, resolved_at = ?, resolved_by = ? WHERE id = ?')
    .bind(areaId ? 'added' : 'dismissed', areaId, note, now, user.id, id)];
  if (areaId && q.user_role === 'karigar') {
    const n = await env.DB.prepare('SELECT count(*) AS n FROM karigar_areas WHERE karigar_id = ?').bind(q.user_id).first();
    if (n.n < 20) stmts.push(env.DB.prepare('INSERT OR IGNORE INTO karigar_areas (karigar_id, area_id) VALUES (?, ?)').bind(q.user_id, areaId));
  }
  await env.DB.batch(stmts);
  await audit(env, user.id, 'area_request.' + b.action, 'area_request', id, { area_id: areaId });
  return json({ ok: true, area_id: areaId });
}
