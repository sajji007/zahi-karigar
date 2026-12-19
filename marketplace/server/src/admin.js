// Admin panel API: approve karigars, categories and areas, bookings, complaints, commission.
import { HttpError, bad, json, notFound, readJson, str, text, int, rupeesToMinor, normalizePhone, uuid, nowIso, audit, page } from './util.js';
import { requireUser, hashPassword, checkPasswordRules, safeEqual } from './auth.js';
import { loadBooking, expireOld } from './bookings.js';
import { karigarDue } from './accounts.js';
import { adminListAreaRequests, adminAreaRequestAction } from './areas.js';

/** Creates the first admin. Needs the ADMIN_SETUP_KEY secret and works only while no admin exists. */
export async function bootstrap(env, request) {
  const b = await readJson(request);
  const key = env.ADMIN_SETUP_KEY;
  if (!key || key.length < 16) throw new HttpError(403, 'setup_disabled', 'Admin setup is not enabled');
  if (!safeEqual(String(b.setup_key || ''), key)) throw new HttpError(403, 'bad_setup_key', 'Setup key is wrong');
  const any = await env.DB.prepare("SELECT 1 FROM users WHERE role = 'admin'").first();
  if (any) throw new HttpError(409, 'admin_exists', 'An admin already exists. Log in instead.');
  return json({ admin: await createAdmin(env, b, null) }, 201);
}

async function createAdmin(env, b, byId) {
  const name = str(b.name, 'name', { min: 2, max: 60 });
  const phone = normalizePhone(b.phone);
  checkPasswordRules(b.password);
  if (b.password.length < 10) throw bad('weak_password', 'Admin passwords must be at least 10 characters');
  const dup = await env.DB.prepare("SELECT 1 FROM users WHERE role = 'admin' AND phone = ?").bind(phone).first();
  if (dup) throw new HttpError(409, 'phone_taken', 'An admin with this phone already exists');
  const id = uuid();
  const now = nowIso(env);
  await env.DB.prepare("INSERT INTO users (id, role, name, phone, password_hash, created_at, updated_at) VALUES (?, 'admin', ?, ?, ?, ?, ?)")
    .bind(id, name, phone, await hashPassword(b.password), now, now).run();
  await audit(env, byId ?? id, 'admin.create', 'user', id);
  return { id, name, phone };
}

export async function handleAdmin(env, request, url, user, parts) {
  requireUser(user, 'admin');
  const m = request.method;
  const [section, id, sub] = parts;

  if (section === 'stats' && m === 'GET') return stats(env);
  if (section === 'admins' && m === 'POST') return json({ admin: await createAdmin(env, await readJson(request), user.id) }, 201);
  if (section === 'karigars' && m === 'GET' && !id) return listKarigars(env, url);
  if (section === 'karigars' && m === 'POST' && id) return karigarAction(env, request, user, id);
  if (section === 'customers' && m === 'GET') return listCustomers(env, url);
  if (section === 'users' && m === 'POST' && id) return userAction(env, request, user, id);
  if (section === 'bookings' && m === 'GET' && !id) return listBookings(env, url);
  if (section === 'bookings' && m === 'GET' && id) return json({ booking: await loadBooking(env, id, user, true) });
  if (section === 'complaints' && m === 'GET') return listComplaints(env, url);
  if (section === 'complaints' && m === 'POST' && id) return complaintAction(env, request, user, id);
  if (section === 'reviews' && m === 'POST' && id) return reviewAction(env, request, user, id);
  if ((section === 'categories' || section === 'areas') && m === 'GET') return listRef(env, section);
  if ((section === 'categories' || section === 'areas') && m === 'POST') return saveRef(env, request, user, section, id);
  if (section === 'area-requests' && m === 'GET') return adminListAreaRequests(env, url);
  if (section === 'area-requests' && m === 'POST' && id) return adminAreaRequestAction(env, request, user, id);
  if (section === 'settings' && m === 'GET') return getSettings(env);
  if (section === 'settings' && m === 'PUT') return putSettings(env, request, user);
  if (section === 'dues' && m === 'GET') return dues(env);
  if (section === 'dues' && m === 'POST' && id && sub === 'payment') return recordPayment(env, request, user, id);
  if (section === 'audit' && m === 'GET') return auditList(env, url);
  throw notFound();
}

async function stats(env) {
  await expireOld(env);
  const one = async (sql) => (await env.DB.prepare(sql).first()).n;
  return json({
    karigars_pending: await one("SELECT count(*) AS n FROM karigar_profiles WHERE status = 'pending'"),
    karigars_approved: await one("SELECT count(*) AS n FROM karigar_profiles WHERE status = 'approved'"),
    customers: await one("SELECT count(*) AS n FROM users WHERE role = 'customer'"),
    bookings_open: await one("SELECT count(*) AS n FROM bookings WHERE status IN ('requested','quoted','confirmed','in_progress')"),
    bookings_completed: await one("SELECT count(*) AS n FROM bookings WHERE status = 'completed'"),
    complaints_open: await one("SELECT count(*) AS n FROM complaints WHERE status = 'open'"),
    area_requests_open: await one("SELECT count(*) AS n FROM area_requests WHERE status = 'open'"),
    commission_due_minor: (await one("SELECT coalesce(sum(commission_minor), 0) AS n FROM bookings WHERE status = 'completed'"))
      - (await one('SELECT coalesce(sum(amount_minor), 0) AS n FROM commission_payments')),
  });
}

async function listKarigars(env, url) {
  const status = url.searchParams.get('status');
  const q = url.searchParams.get('q');
  const where = ["u.role = 'karigar'"];
  const args = [];
  if (status) { where.push('k.status = ?'); args.push(status); }
  if (q) { where.push('(u.name LIKE ? OR u.phone LIKE ? OR k.business_name LIKE ?)'); const s = '%' + str(q, 'q', { max: 60 }) + '%'; args.push(s, s, s); }
  const { limit, offset } = page(url);
  const r = await env.DB.prepare(
    `SELECT u.id, u.name, u.phone, u.status AS account_status, u.created_at, k.business_name, k.bio, k.whatsapp, k.experience_years,
            k.visit_fee_minor, k.status, k.verified, k.available, k.rating_sum, k.rating_count, k.jobs_done, k.admin_note,
            (SELECT group_concat(category_id) FROM karigar_categories WHERE karigar_id = u.id) AS cat_ids,
            (SELECT group_concat(area_id) FROM karigar_areas WHERE karigar_id = u.id) AS area_ids
       FROM users u JOIN karigar_profiles k ON k.user_id = u.id WHERE ${where.join(' AND ')}
      ORDER BY CASE k.status WHEN 'pending' THEN 0 ELSE 1 END, u.created_at DESC LIMIT ? OFFSET ?`).bind(...args, limit, offset).all();
  return json({ karigars: r.results.map((x) => ({ ...x, verified: !!x.verified, available: !!x.available,
    categories: x.cat_ids ? x.cat_ids.split(',') : [], areas: x.area_ids ? x.area_ids.split(',') : [] })) });
}

async function karigarAction(env, request, user, id) {
  const b = await readJson(request);
  const note = text(b.note, 'note', { max: 300, optional: true });
  const k = await env.DB.prepare('SELECT status FROM karigar_profiles WHERE user_id = ?').bind(id).first();
  if (!k) throw notFound('karigar_not_found');
  const now = nowIso(env);
  const sets = {
    approve: ["status = 'approved', approved_at = ?, approved_by = ?", [now, user.id]],
    reject: ["status = 'rejected'", []],
    suspend: ["status = 'suspended'", []],
    reinstate: ["status = 'approved'", []],
    verify: ['verified = 1', []],
    unverify: ['verified = 0', []],
  }[b.action];
  if (!sets) throw bad('bad_action', 'Unknown action');
  if (b.action === 'reinstate' && k.status !== 'suspended') throw bad('not_suspended', 'Only a suspended karigar can be reinstated');
  if (['reject', 'suspend'].includes(b.action) && !note) throw bad('missing_note', 'Please write the reason (the karigar will see it)');
  await env.DB.prepare(`UPDATE karigar_profiles SET ${sets[0]}, admin_note = coalesce(?, admin_note), updated_at = ? WHERE user_id = ?`)
    .bind(...sets[1], note, now, id).run();
  await audit(env, user.id, 'karigar.' + b.action, 'user', id, note ? { note } : null);
  return json({ ok: true });
}

async function listCustomers(env, url) {
  const q = url.searchParams.get('q');
  const { limit, offset } = page(url);
  const args = [];
  let w = "u.role = 'customer'";
  if (q) { w += ' AND (u.name LIKE ? OR u.phone LIKE ?)'; const s = '%' + str(q, 'q', { max: 60 }) + '%'; args.push(s, s); }
  const r = await env.DB.prepare(
    `SELECT u.id, u.name, u.phone, u.status, u.created_at,
            (SELECT count(*) FROM bookings WHERE customer_id = u.id) AS bookings
       FROM users u WHERE ${w} ORDER BY u.created_at DESC LIMIT ? OFFSET ?`).bind(...args, limit, offset).all();
  return json({ customers: r.results });
}

async function userAction(env, request, user, id) {
  const b = await readJson(request);
  if (!['block', 'unblock'].includes(b.action)) throw bad('bad_action', 'Unknown action');
  if (id === user.id) throw bad('self', 'You cannot block yourself');
  const u = await env.DB.prepare('SELECT role FROM users WHERE id = ?').bind(id).first();
  if (!u) throw notFound('user_not_found');
  const status = b.action === 'block' ? 'blocked' : 'active';
  const stmts = [env.DB.prepare('UPDATE users SET status = ?, updated_at = ? WHERE id = ?').bind(status, nowIso(env), id)];
  if (status === 'blocked') stmts.push(env.DB.prepare('DELETE FROM sessions WHERE user_id = ?').bind(id));
  await env.DB.batch(stmts);
  await audit(env, user.id, 'user.' + b.action, 'user', id);
  return json({ ok: true });
}

async function listBookings(env, url) {
  await expireOld(env);
  const status = url.searchParams.get('status');
  const { limit, offset } = page(url);
  const args = [];
  let w = '1 = 1';
  if (status) { w = 'b.status = ?'; args.push(status); }
  const r = await env.DB.prepare(
    `SELECT b.id, b.booking_no, b.status, b.agreed_minor, b.final_minor, b.commission_minor, b.created_at, b.updated_at,
            c.name AS customer_name, k.name AS karigar_name, cat.name_en AS category_en, cat.name_ur AS category_ur
       FROM bookings b JOIN users c ON c.id = b.customer_id JOIN users k ON k.id = b.karigar_id JOIN categories cat ON cat.id = b.category_id
      WHERE ${w} ORDER BY b.updated_at DESC LIMIT ? OFFSET ?`).bind(...args, limit, offset).all();
  return json({ bookings: r.results });
}

async function listComplaints(env, url) {
  const status = url.searchParams.get('status') || 'open';
  const r = await env.DB.prepare(
    `SELECT c.id, c.body, c.status, c.admin_note, c.created_at, c.resolved_at, b.booking_no, b.id AS booking_id,
            bu.name AS by_name, bu.role AS by_role, bu.phone AS by_phone, au.name AS against_name, au.role AS against_role, au.id AS against_id
       FROM complaints c JOIN bookings b ON b.id = c.booking_id JOIN users bu ON bu.id = c.by_user_id JOIN users au ON au.id = c.against_user_id
      WHERE c.status = ? ORDER BY c.created_at DESC LIMIT 100`).bind(status).all();
  return json({ complaints: r.results });
}

async function complaintAction(env, request, user, id) {
  const b = await readJson(request);
  if (b.action !== 'resolve') throw bad('bad_action', 'Unknown action');
  const note = text(b.note, 'note', { max: 500 });
  const res = await env.DB.prepare("UPDATE complaints SET status = 'resolved', admin_note = ?, resolved_at = ?, resolved_by = ? WHERE id = ? AND status = 'open'")
    .bind(note, nowIso(env), user.id, id).run();
  if (!res.meta.changes) throw notFound('complaint_not_found');
  await audit(env, user.id, 'complaint.resolve', 'complaint', id);
  return json({ ok: true });
}

async function reviewAction(env, request, user, bookingId) {
  const b = await readJson(request);
  if (!['hide', 'show'].includes(b.action)) throw bad('bad_action', 'Unknown action');
  const r = await env.DB.prepare('SELECT karigar_id, stars, hidden FROM reviews WHERE booking_id = ?').bind(bookingId).first();
  if (!r) throw notFound('review_not_found');
  const hide = b.action === 'hide';
  if (!!r.hidden === hide) return json({ ok: true });
  const sign = hide ? -1 : 1;
  await env.DB.batch([
    env.DB.prepare('UPDATE reviews SET hidden = ? WHERE booking_id = ?').bind(hide ? 1 : 0, bookingId),
    env.DB.prepare('UPDATE karigar_profiles SET rating_sum = rating_sum + ?, rating_count = rating_count + ? WHERE user_id = ?')
      .bind(sign * r.stars, sign, r.karigar_id),
  ]);
  await audit(env, user.id, 'review.' + b.action, 'review', bookingId);
  return json({ ok: true });
}

async function listRef(env, table) {
  const r = await env.DB.prepare(`SELECT * FROM ${table} ORDER BY ${table === 'areas' ? 'city, ' : ''}sort_order, name_en`).all();
  return json({ [table]: r.results });
}

async function saveRef(env, request, user, table, id) {
  const b = await readJson(request);
  const nameEn = str(b.name_en, 'name_en', { min: 2, max: 60 });
  const nameUr = str(b.name_ur, 'name_ur', { max: 60, optional: true });
  const sort = int(b.sort_order ?? 0, 'sort_order', { max: 10000 });
  const active = b.active === undefined ? 1 : b.active ? 1 : 0;
  try {
    if (id) {
      const cols = table === 'areas' ? ', city = ?' : '';
      const extra = table === 'areas' ? [str(b.city, 'city', { min: 2, max: 60 })] : [];
      const res = await env.DB.prepare(`UPDATE ${table} SET name_en = ?, name_ur = ?, sort_order = ?, active = ?${cols} WHERE id = ?`)
        .bind(nameEn, nameUr, sort, active, ...extra, id).run();
      if (!res.meta.changes) throw notFound();
    } else {
      id = (table === 'areas' ? 'area-' : 'cat-') + uuid().slice(0, 8);
      if (table === 'areas') {
        await env.DB.prepare('INSERT INTO areas (id, city, name_en, name_ur, sort_order, active) VALUES (?, ?, ?, ?, ?, ?)')
          .bind(id, str(b.city, 'city', { min: 2, max: 60 }), nameEn, nameUr, sort, active).run();
      } else {
        await env.DB.prepare('INSERT INTO categories (id, name_en, name_ur, sort_order, active) VALUES (?, ?, ?, ?, ?)')
          .bind(id, nameEn, nameUr, sort, active).run();
      }
    }
  } catch (e) {
    if (e instanceof HttpError) throw e;
    if (String(e.message).includes('UNIQUE')) throw new HttpError(409, 'duplicate', 'This name already exists');
    throw e;
  }
  await audit(env, user.id, table + '.save', table, id, { name_en: nameEn, active });
  return json({ id });
}

const SETTING_RULES = {
  commission_mode: (v) => { if (v !== 'percent' && v !== 'fixed') throw bad('bad_commission_mode', 'Choose percent or fixed'); return v; },
  commission_bp: (v) => String(int(v, 'commission_bp', { max: 3000 })), // up to 30%
  commission_fixed: (v) => String(rupeesToMinor(v, 'commission_fixed', { max: 5000 })), // rupees in, saved as paisa; up to Rs 5,000 a job
  free_jobs: (v) => String(int(v, 'free_jobs', { max: 1000 })),
  max_open_bookings: (v) => String(int(v, 'max_open_bookings', { min: 1, max: 50 })),
  request_expiry_hours: (v) => String(int(v, 'request_expiry_hours', { min: 1, max: 720 })),
  support_whatsapp: (v) => (v ? normalizePhone(v) : ''),
};

async function getSettings(env) {
  const r = await env.DB.prepare('SELECT key, value FROM settings').all();
  return json({ settings: Object.fromEntries(r.results.map((x) => [x.key, x.value])) });
}

async function putSettings(env, request, user) {
  const b = await readJson(request);
  const stmts = [];
  for (const [k, rule] of Object.entries(SETTING_RULES)) {
    if (b[k] === undefined) continue;
    const key = k === 'commission_fixed' ? 'commission_fixed_minor' : k;
    stmts.push(env.DB.prepare('INSERT OR REPLACE INTO settings (key, value) VALUES (?, ?)').bind(key, rule(b[k])));
  }
  if (!stmts.length) throw bad('nothing', 'Nothing to save');
  await env.DB.batch(stmts);
  await audit(env, user.id, 'settings.update', 'settings', null, b);
  return getSettings(env);
}

async function dues(env) {
  const r = await env.DB.prepare(
    `SELECT u.id, u.name, u.phone, k.business_name,
            (SELECT coalesce(sum(commission_minor), 0) FROM bookings WHERE karigar_id = u.id AND status = 'completed') AS commission_minor,
            (SELECT coalesce(sum(amount_minor), 0) FROM commission_payments WHERE karigar_id = u.id) AS paid_minor,
            (SELECT count(*) FROM bookings WHERE karigar_id = u.id AND status = 'completed') AS jobs
       FROM users u JOIN karigar_profiles k ON k.user_id = u.id WHERE u.role = 'karigar' ORDER BY u.name`).all();
  return json({ dues: r.results.map((x) => ({ ...x, due_minor: x.commission_minor - x.paid_minor })).filter((x) => x.jobs > 0 || x.paid_minor > 0) });
}

async function recordPayment(env, request, user, karigarId) {
  const b = await readJson(request);
  const amount = rupeesToMinor(b.amount, 'amount', { max: 10_000_000 });
  if (amount <= 0) throw bad('bad_amount', 'Amount must be more than zero');
  const note = str(b.note, 'note', { max: 200, optional: true });
  const k = await env.DB.prepare("SELECT 1 FROM users WHERE id = ? AND role = 'karigar'").bind(karigarId).first();
  if (!k) throw notFound('karigar_not_found');
  const due = await karigarDue(env, karigarId);
  if (amount > due.due_minor) throw bad('more_than_due', 'This is more than the amount due');
  const id = uuid();
  await env.DB.prepare('INSERT INTO commission_payments (id, karigar_id, amount_minor, note, recorded_by, at) VALUES (?, ?, ?, ?, ?, ?)')
    .bind(id, karigarId, amount, note, user.id, nowIso(env)).run();
  await audit(env, user.id, 'commission.payment', 'user', karigarId, { amount_minor: amount });
  return json({ id, due: await karigarDue(env, karigarId) }, 201);
}

async function auditList(env, url) {
  const { limit, offset } = page(url);
  const r = await env.DB.prepare(
    `SELECT a.at, a.action, a.entity, a.entity_id, a.details, u.name AS user_name FROM audit_log a LEFT JOIN users u ON u.id = a.user_id
      ORDER BY a.id DESC LIMIT ? OFFSET ?`).bind(limit, offset).all();
  return json({ audit: r.results });
}
