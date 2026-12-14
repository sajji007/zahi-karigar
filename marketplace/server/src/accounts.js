// Registration, login and the user's own profile.
import { HttpError, bad, json, readJson, str, text, int, rupeesToMinor, normalizePhone, normalizeEmail, idList, uuid, nowIso, audit, forbidden } from './util.js';
import { hashPassword, verifyPassword, checkPasswordRules, createSession, requireUser, sha256, MAX_FAILS, LOCK_MINUTES } from './auth.js';

async function checkIds(env, table, ids, field) {
  const marks = ids.map(() => '?').join(',');
  const r = await env.DB.prepare(`SELECT count(*) AS n FROM ${table} WHERE active = 1 AND id IN (${marks})`).bind(...ids).first();
  if (r.n !== ids.length) throw bad('bad_' + field, `Unknown ${field}`);
}

function karigarFields(body, partial) {
  const f = {};
  const has = (k) => body[k] !== undefined;
  if (!partial || has('business_name')) f.business_name = str(body.business_name, 'business_name', { max: 80, optional: true });
  if (!partial || has('bio')) f.bio = text(body.bio, 'bio', { max: 600, optional: true });
  if (!partial || has('whatsapp')) f.whatsapp = body.whatsapp ? normalizePhone(body.whatsapp) : null;
  if (!partial || has('experience_years')) f.experience_years = int(body.experience_years ?? 0, 'experience_years', { max: 70 });
  if (!partial || has('visit_fee')) f.visit_fee_minor = rupeesToMinor(body.visit_fee ?? 0, 'visit_fee', { max: 100000 });
  if (!partial || has('available')) f.available = body.available === undefined ? 1 : body.available ? 1 : 0;
  return f;
}

async function setLinks(env, userId, catIds, areaIds) {
  const stmts = [];
  if (catIds) {
    stmts.push(env.DB.prepare('DELETE FROM karigar_categories WHERE karigar_id = ?').bind(userId));
    for (const c of catIds) stmts.push(env.DB.prepare('INSERT INTO karigar_categories (karigar_id, category_id) VALUES (?, ?)').bind(userId, c));
  }
  if (areaIds) {
    stmts.push(env.DB.prepare('DELETE FROM karigar_areas WHERE karigar_id = ?').bind(userId));
    for (const a of areaIds) stmts.push(env.DB.prepare('INSERT INTO karigar_areas (karigar_id, area_id) VALUES (?, ?)').bind(userId, a));
  }
  if (stmts.length) await env.DB.batch(stmts);
}

export async function register(env, request) {
  const b = await readJson(request);
  const role = b.role;
  if (role !== 'customer' && role !== 'karigar') throw bad('bad_role', 'Choose customer or karigar');
  const name = str(b.name, 'name', { min: 2, max: 60 });
  const phone = normalizePhone(b.phone);
  const email = normalizeEmail(b.email, { optional: true });
  checkPasswordRules(b.password);
  const exists = await env.DB.prepare('SELECT 1 FROM users WHERE role = ? AND phone = ?').bind(role, phone).first();
  if (exists) throw new HttpError(409, 'phone_taken', 'An account with this phone number already exists. Please log in.');
  if (email && await env.DB.prepare('SELECT 1 FROM users WHERE role = ? AND email = ?').bind(role, email).first()) {
    throw new HttpError(409, 'email_taken', 'An account with this email already exists. Please log in.');
  }

  let kf, cats, areas;
  if (role === 'karigar') {
    kf = karigarFields(b, false);
    cats = idList(b.category_ids, 'categories', { max: 5 });
    areas = idList(b.area_ids, 'areas', { max: 20 });
    await checkIds(env, 'categories', cats, 'categories');
    await checkIds(env, 'areas', areas, 'areas');
  }
  const id = uuid();
  const now = nowIso(env);
  const stmts = [env.DB.prepare(
    'INSERT INTO users (id, role, name, phone, email, password_hash, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?)')
    .bind(id, role, name, phone, email, await hashPassword(b.password), now, now)];
  if (role === 'karigar') {
    stmts.push(env.DB.prepare(
      `INSERT INTO karigar_profiles (user_id, business_name, bio, whatsapp, home_area_id, experience_years, visit_fee_minor, available, created_at, updated_at)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`)
      .bind(id, kf.business_name, kf.bio, kf.whatsapp, areas[0], kf.experience_years, kf.visit_fee_minor, kf.available, now, now));
  }
  await env.DB.batch(stmts);
  if (role === 'karigar') await setLinks(env, id, cats, areas);
  await audit(env, id, 'user.register', 'user', id, { role });
  const user = { id, role, name, phone, email };
  const session = await createSession(env, user);
  return json({ ...session, user: await meProfile(env, user) }, 201);
}

export async function login(env, request) {
  const b = await readJson(request);
  const role = b.role;
  if (!['customer', 'karigar', 'admin'].includes(role)) throw bad('bad_role', 'Choose an account type');
  // Log in with email or phone number.
  const byEmail = typeof b.email === 'string' && b.email.trim() !== '';
  const u = byEmail
    ? await env.DB.prepare('SELECT * FROM users WHERE role = ? AND email = ?').bind(role, normalizeEmail(b.email)).first()
    : await env.DB.prepare('SELECT * FROM users WHERE role = ? AND phone = ?').bind(role, normalizePhone(b.phone)).first();
  const now = nowIso(env);
  const wrong = () => new HttpError(401, 'wrong_login', byEmail ? 'Email or password is wrong' : 'Phone number or password is wrong');
  if (!u) {
    await verifyPassword(String(b.password || ''), 'pbkdf2$1000$AAAAAAAAAAAAAAAAAAAAAA$x'); // similar timing
    throw wrong();
  }
  if (u.locked_until && u.locked_until > now) throw new HttpError(429, 'locked', `Too many wrong tries. Try again after ${LOCK_MINUTES} minutes.`);
  if (u.status !== 'active') throw forbidden('blocked');
  if (!(await verifyPassword(String(b.password || ''), u.password_hash))) {
    const fails = u.failed_attempts + 1;
    const lock = fails >= MAX_FAILS ? new Date(new Date(now).getTime() + LOCK_MINUTES * 60000).toISOString() : null;
    await env.DB.prepare('UPDATE users SET failed_attempts = ?, locked_until = ? WHERE id = ?').bind(lock ? 0 : fails, lock, u.id).run();
    if (lock) await audit(env, u.id, 'user.locked', 'user', u.id);
    throw wrong();
  }
  await env.DB.prepare('UPDATE users SET failed_attempts = 0, locked_until = NULL, last_login_at = ? WHERE id = ?').bind(now, u.id).run();
  const session = await createSession(env, u);
  return json({ ...session, user: await meProfile(env, u) });
}

export async function logout(env, request, user) {
  requireUser(user);
  await env.DB.prepare('DELETE FROM sessions WHERE token_hash = ?').bind(user.token_hash).run();
  return json({ ok: true });
}

export async function meProfile(env, user) {
  const base = { id: user.id, role: user.role, name: user.name, phone: user.phone, email: user.email ?? null };
  if (user.role !== 'karigar') return base;
  const k = await env.DB.prepare('SELECT * FROM karigar_profiles WHERE user_id = ?').bind(user.id).first();
  const cats = await env.DB.prepare('SELECT category_id FROM karigar_categories WHERE karigar_id = ?').bind(user.id).all();
  const areas = await env.DB.prepare('SELECT area_id FROM karigar_areas WHERE karigar_id = ?').bind(user.id).all();
  const due = await karigarDue(env, user.id);
  return {
    ...base,
    profile: {
      business_name: k.business_name, bio: k.bio, whatsapp: k.whatsapp, experience_years: k.experience_years,
      visit_fee_minor: k.visit_fee_minor, status: k.status, verified: !!k.verified, available: !!k.available,
      rating: k.rating_count ? Math.round((k.rating_sum / k.rating_count) * 10) / 10 : null, rating_count: k.rating_count,
      jobs_done: k.jobs_done, admin_note: k.admin_note,
      category_ids: cats.results.map((r) => r.category_id), area_ids: areas.results.map((r) => r.area_id),
      commission_due_minor: due.due_minor,
    },
  };
}

export async function karigarDue(env, id) {
  const c = await env.DB.prepare("SELECT coalesce(sum(commission_minor), 0) AS n FROM bookings WHERE karigar_id = ? AND status = 'completed'").bind(id).first();
  const p = await env.DB.prepare('SELECT coalesce(sum(amount_minor), 0) AS n FROM commission_payments WHERE karigar_id = ?').bind(id).first();
  return { commission_minor: c.n, paid_minor: p.n, due_minor: c.n - p.n };
}

export async function getMe(env, user) {
  requireUser(user);
  return json({ user: await meProfile(env, user) });
}

export async function updateMe(env, request, user) {
  requireUser(user);
  const b = await readJson(request);
  const now = nowIso(env);
  if (b.name !== undefined) {
    await env.DB.prepare('UPDATE users SET name = ?, updated_at = ? WHERE id = ?').bind(str(b.name, 'name', { min: 2, max: 60 }), now, user.id).run();
  }
  if (b.email !== undefined) {
    const email = normalizeEmail(b.email, { optional: true });
    if (email && await env.DB.prepare('SELECT 1 FROM users WHERE role = ? AND email = ? AND id <> ?').bind(user.role, email, user.id).first()) {
      throw new HttpError(409, 'email_taken', 'Another account already uses this email.');
    }
    await env.DB.prepare('UPDATE users SET email = ?, updated_at = ? WHERE id = ?').bind(email, now, user.id).run();
  }
  if (user.role === 'karigar') {
    const f = karigarFields(b, true);
    const keys = Object.keys(f);
    if (keys.length) {
      await env.DB.prepare(`UPDATE karigar_profiles SET ${keys.map((k) => k + ' = ?').join(', ')}, updated_at = ? WHERE user_id = ?`)
        .bind(...keys.map((k) => f[k]), now, user.id).run();
    }
    let cats = null, areas = null;
    if (b.category_ids !== undefined) { cats = idList(b.category_ids, 'categories', { max: 5 }); await checkIds(env, 'categories', cats, 'categories'); }
    if (b.area_ids !== undefined) { areas = idList(b.area_ids, 'areas', { max: 20 }); await checkIds(env, 'areas', areas, 'areas'); }
    await setLinks(env, user.id, cats, areas);
  }
  const fresh = await env.DB.prepare('SELECT id, role, name, phone, email FROM users WHERE id = ?').bind(user.id).first();
  return json({ user: await meProfile(env, fresh) });
}

export async function changePassword(env, request, user) {
  requireUser(user);
  const b = await readJson(request);
  const u = await env.DB.prepare('SELECT password_hash FROM users WHERE id = ?').bind(user.id).first();
  if (!(await verifyPassword(String(b.old_password || ''), u.password_hash))) throw new HttpError(401, 'wrong_password', 'Current password is wrong');
  checkPasswordRules(b.new_password);
  // The backup key is wrapped with the password, so the app sends it re-wrapped with the new one.
  const wrapped = b.backup_key_wrapped === undefined ? undefined : checkWrapped(b.backup_key_wrapped);
  await env.DB.batch([
    env.DB.prepare('UPDATE users SET password_hash = ?, updated_at = ? WHERE id = ?').bind(await hashPassword(b.new_password), nowIso(env), user.id),
    ...(wrapped === undefined ? [] : [env.DB.prepare('UPDATE users SET backup_key_wrapped = ? WHERE id = ?').bind(wrapped, user.id)]),
    env.DB.prepare('DELETE FROM sessions WHERE user_id = ? AND token_hash <> ?').bind(user.id, user.token_hash),
  ]);
  await audit(env, user.id, 'user.password', 'user', user.id);
  return json({ ok: true });
}

export function checkWrapped(v) {
  if (v === null) return null;
  if (typeof v !== 'string' || v.length < 20 || v.length > 2000 || !/^[A-Za-z0-9+/=_.:$-]+$/.test(v)) throw bad('bad_key', 'Backup key looks wrong');
  return v;
}

export { sha256 };
