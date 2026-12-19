// Booking requests between customers and karigars: rate agreement, messages, reviews, complaints.
import { HttpError, bad, json, notFound, forbidden, readJson, str, text, int, rupeesToMinor, uuid, nowIso, audit, getSetting, page, feePlan, commissionFor } from './util.js';
import { requireUser } from './auth.js';

export const OPEN = ['requested', 'quoted', 'confirmed', 'in_progress'];
const FINAL = ['completed', 'cancelled', 'rejected', 'expired'];

/** Which action each side may take in each status, and the status it leads to. */
export const FLOW = {
  karigar: {
    quote: { from: ['requested', 'quoted'], to: 'quoted' },
    accept: { from: ['requested'], to: 'confirmed' }, // accepts the customer's offered rate
    reject: { from: ['requested', 'quoted'], to: 'rejected' },
    start: { from: ['confirmed'], to: 'in_progress' },
    complete: { from: ['confirmed', 'in_progress'], to: 'completed' },
    cancel: { from: ['confirmed', 'in_progress'], to: 'cancelled' },
  },
  customer: {
    accept_quote: { from: ['quoted'], to: 'confirmed' },
    counter: { from: ['requested', 'quoted'], to: 'requested' },
    cancel: { from: ['requested', 'quoted', 'confirmed', 'in_progress'], to: 'cancelled' },
  },
};

/** Requests nobody answered within the expiry window become 'expired'. */
export async function expireOld(env) {
  const hours = Number(await getSetting(env, 'request_expiry_hours', '72')) || 72;
  const cutoff = new Date(new Date(nowIso(env)).getTime() - hours * 3600_000).toISOString();
  await env.DB.prepare("UPDATE bookings SET status = 'expired', updated_at = ? WHERE status IN ('requested','quoted') AND updated_at < ?")
    .bind(nowIso(env), cutoff).run();
}

async function nextNo(env) {
  const r = await env.DB.prepare("UPDATE counters SET value = value + 1 WHERE name = 'booking' RETURNING value").first();
  return 'ZK-' + r.value;
}

export async function createBooking(env, request, user) {
  requireUser(user, 'customer');
  const b = await readJson(request);
  const karigarId = str(b.karigar_id, 'karigar_id', { max: 64 });
  const categoryId = str(b.category_id, 'category_id', { max: 64 });
  const areaId = str(b.area_id, 'area_id', { max: 64 });
  const address = text(b.address, 'address', { max: 300 });
  const problem = text(b.problem, 'problem', { max: 1000 });
  const preferred = str(b.preferred_time, 'preferred_time', { max: 80, optional: true });
  const offer = rupeesToMinor(b.offer, 'offer', { optional: true, max: 1_000_000 });

  const k = await env.DB.prepare(
    `SELECT u.id FROM users u JOIN karigar_profiles k ON k.user_id = u.id
      WHERE u.id = ? AND u.role = 'karigar' AND u.status = 'active' AND k.status = 'approved' AND k.available = 1`).bind(karigarId).first();
  if (!k) throw bad('karigar_unavailable', 'This karigar is not taking requests right now');
  const serves = await env.DB.prepare(
    `SELECT (SELECT count(*) FROM karigar_categories WHERE karigar_id = ?1 AND category_id = ?2) AS c,
            (SELECT count(*) FROM karigar_areas WHERE karigar_id = ?1 AND area_id = ?3) AS a`).bind(karigarId, categoryId, areaId).first();
  if (!serves.c) throw bad('wrong_category', 'This karigar does not offer that service');
  if (!serves.a) throw bad('wrong_area', 'This karigar does not work in that area');

  await expireOld(env);
  const max = Number(await getSetting(env, 'max_open_bookings', '5')) || 5;
  const open = await env.DB.prepare(`SELECT count(*) AS n FROM bookings WHERE customer_id = ? AND status IN ('requested','quoted','confirmed','in_progress')`).bind(user.id).first();
  if (open.n >= max) throw bad('too_many_open', `You already have ${max} open requests. Finish or cancel one first.`);
  const dup = await env.DB.prepare(`SELECT 1 FROM bookings WHERE customer_id = ? AND karigar_id = ? AND status IN ('requested','quoted')`).bind(user.id, karigarId).first();
  if (dup) throw bad('already_requested', 'You already have an open request with this karigar');

  const id = uuid();
  const now = nowIso(env);
  const no = await nextNo(env);
  await env.DB.batch([
    env.DB.prepare(
      `INSERT INTO bookings (id, booking_no, customer_id, karigar_id, category_id, area_id, address, problem, preferred_time,
        customer_offer_minor, status, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'requested', ?, ?)`)
      .bind(id, no, user.id, karigarId, categoryId, areaId, address, problem, preferred, offer, now, now),
    env.DB.prepare('INSERT INTO booking_events (booking_id, at, actor_id, action, to_status, amount_minor) VALUES (?, ?, ?, ?, ?, ?)')
      .bind(id, now, user.id, 'request', 'requested', offer),
  ]);
  return json({ booking: await loadBooking(env, id, user) }, 201);
}

async function rawBooking(env, id) {
  return env.DB.prepare(
    `SELECT b.*, c.name AS customer_name, c.phone AS customer_phone, k.name AS karigar_name, k.phone AS karigar_phone,
            kp.business_name AS karigar_business, kp.whatsapp AS karigar_whatsapp,
            cat.name_en AS category_en, cat.name_ur AS category_ur, ar.name_en AS area_en, ar.name_ur AS area_ur,
            (SELECT stars FROM reviews WHERE booking_id = b.id) AS review_stars
       FROM bookings b JOIN users c ON c.id = b.customer_id JOIN users k ON k.id = b.karigar_id
       JOIN karigar_profiles kp ON kp.user_id = b.karigar_id
       JOIN categories cat ON cat.id = b.category_id JOIN areas ar ON ar.id = b.area_id
      WHERE b.id = ?`).bind(id).first();
}

/** Booking as one side sees it. Phone numbers are shared only once a rate is agreed. */
export function shape(r, viewer) {
  const contact = ['confirmed', 'in_progress', 'completed'].includes(r.status);
  const out = {
    id: r.id, booking_no: r.booking_no, status: r.status,
    category: { id: r.category_id, name_en: r.category_en, name_ur: r.category_ur },
    area: { id: r.area_id, name_en: r.area_en, name_ur: r.area_ur },
    address: r.address, problem: r.problem, preferred_time: r.preferred_time,
    customer_offer_minor: r.customer_offer_minor, karigar_quote_minor: r.karigar_quote_minor,
    agreed_minor: r.agreed_minor, final_minor: r.final_minor,
    cancel_reason: r.cancel_reason, cancelled_by: r.cancelled_by,
    created_at: r.created_at, updated_at: r.updated_at, confirmed_at: r.confirmed_at, completed_at: r.completed_at,
    customer: { id: r.customer_id, name: r.customer_name, phone: null },
    karigar: { id: r.karigar_id, name: r.karigar_name, business_name: r.karigar_business, phone: null, whatsapp: null },
    reviewed: r.review_stars != null, review_stars: r.review_stars,
  };
  if (viewer.role === 'admin' || contact) {
    out.customer.phone = r.customer_phone;
    out.karigar.phone = r.karigar_phone;
    out.karigar.whatsapp = r.karigar_whatsapp || r.karigar_phone;
  }
  if (viewer.role === 'karigar' || viewer.role === 'admin') {
    out.commission_minor = r.commission_minor;
    out.local_job_ref = r.local_job_ref;
  }
  if (viewer.role === 'admin') out.commission_bp = r.commission_bp;
  out.can = viewer.role === 'admin' ? [] : Object.entries(FLOW[viewer.role] || {}).filter(([a, f]) => f.from.includes(r.status)
    && !(a === 'accept' && r.customer_offer_minor == null)).map(([a]) => a);
  return out;
}

function assertParty(r, user) {
  if (!r) throw notFound('booking_not_found');
  if (user.role === 'admin') return;
  if ((user.role === 'customer' && r.customer_id !== user.id) || (user.role === 'karigar' && r.karigar_id !== user.id)) throw notFound('booking_not_found');
}

export async function loadBooking(env, id, user, withDetails = false) {
  const r = await rawBooking(env, id);
  assertParty(r, user);
  const out = shape(r, user);
  if (withDetails) {
    const ev = await env.DB.prepare('SELECT at, actor_id, action, from_status, to_status, amount_minor, note FROM booking_events WHERE booking_id = ? ORDER BY id').bind(id).all();
    const msgs = await env.DB.prepare('SELECT id, sender_id, body, at FROM booking_messages WHERE booking_id = ? ORDER BY id').bind(id).all();
    out.events = ev.results;
    out.messages = msgs.results;
  }
  return out;
}

export async function listBookings(env, url, user) {
  requireUser(user, 'customer', 'karigar');
  await expireOld(env);
  const col = user.role === 'customer' ? 'customer_id' : 'karigar_id';
  const filter = url.searchParams.get('filter') || 'all';
  let st = '';
  if (filter === 'open') st = ` AND b.status IN ('requested','quoted','confirmed','in_progress')`;
  else if (filter === 'new') st = ` AND b.status = 'requested'`;
  else if (filter === 'closed') st = ` AND b.status IN ('completed','cancelled','rejected','expired')`;
  const { limit, offset, page: p } = page(url);
  const ids = await env.DB.prepare(`SELECT b.id FROM bookings b WHERE b.${col} = ?${st} ORDER BY b.updated_at DESC LIMIT ? OFFSET ?`)
    .bind(user.id, limit + 1, offset).all();
  const out = [];
  for (const r of ids.results.slice(0, limit)) out.push(shape(await rawBooking(env, r.id), user));
  return json({ bookings: out, page: p, more: ids.results.length > limit });
}

export async function getBooking(env, id, user) {
  requireUser(user);
  await expireOld(env);
  return json({ booking: await loadBooking(env, id, user, true) });
}

export async function bookingAction(env, request, id, user) {
  requireUser(user, 'customer', 'karigar');
  const b = await readJson(request);
  const action = String(b.action || '');
  const flow = FLOW[user.role][action];
  if (!flow) throw bad('bad_action', 'Unknown action');
  await expireOld(env);
  const r = await rawBooking(env, id);
  assertParty(r, user);
  if (!flow.from.includes(r.status)) throw new HttpError(409, 'wrong_status', `This request is ${r.status.replace('_', ' ')}; that step is not possible now`);

  const now = nowIso(env);
  const set = { status: flow.to, updated_at: now };
  let amount = null;
  const note = text(b.note, 'note', { max: 300, optional: true });
  switch (action) {
    case 'quote':
      amount = rupeesToMinor(b.amount, 'amount', { max: 1_000_000 });
      if (amount <= 0) throw bad('bad_amount', 'Rate must be more than zero');
      set.karigar_quote_minor = amount;
      break;
    case 'accept':
      if (r.customer_offer_minor == null) throw bad('no_offer', 'The customer did not offer a rate. Send your rate instead.');
      amount = r.customer_offer_minor;
      set.agreed_minor = amount;
      set.confirmed_at = now;
      break;
    case 'accept_quote':
      amount = r.karigar_quote_minor;
      set.agreed_minor = amount;
      set.confirmed_at = now;
      break;
    case 'counter':
      amount = rupeesToMinor(b.amount, 'amount', { max: 1_000_000 });
      if (amount <= 0) throw bad('bad_amount', 'Rate must be more than zero');
      set.customer_offer_minor = amount;
      break;
    case 'complete': {
      amount = b.amount === undefined || b.amount === null || b.amount === '' ? r.agreed_minor : rupeesToMinor(b.amount, 'amount', { max: 1_000_000 });
      const plan = await feePlan(env);
      const kp = await env.DB.prepare('SELECT jobs_done FROM karigar_profiles WHERE user_id = ?').bind(r.karigar_id).first();
      const fee = commissionFor(plan, amount, kp ? kp.jobs_done : 0);
      set.final_minor = amount;
      set.commission_bp = fee.bp;
      set.commission_minor = fee.minor;
      set.completed_at = now;
      break;
    }
    case 'cancel':
    case 'reject':
      if (action === 'cancel' && ['confirmed', 'in_progress'].includes(r.status) && !note) throw bad('missing_note', 'Please give a reason');
      set.cancel_reason = note;
      set.cancelled_by = user.id;
      break;
  }
  const keys = Object.keys(set);
  const res = await env.DB.prepare(`UPDATE bookings SET ${keys.map((k) => k + ' = ?').join(', ')} WHERE id = ? AND status = ?`)
    .bind(...keys.map((k) => set[k]), id, r.status).run();
  if (!res.meta.changes) throw new HttpError(409, 'changed', 'This request changed just now. Please refresh.');
  const stmts = [env.DB.prepare('INSERT INTO booking_events (booking_id, at, actor_id, action, from_status, to_status, amount_minor, note) VALUES (?, ?, ?, ?, ?, ?, ?, ?)')
    .bind(id, now, user.id, action, r.status, flow.to, amount, note)];
  if (action === 'complete') stmts.push(env.DB.prepare('UPDATE karigar_profiles SET jobs_done = jobs_done + 1 WHERE user_id = ?').bind(r.karigar_id));
  await env.DB.batch(stmts);
  return json({ booking: await loadBooking(env, id, user, true) });
}

export async function addMessage(env, request, id, user) {
  requireUser(user, 'customer', 'karigar');
  const b = await readJson(request);
  const body = text(b.text, 'text', { max: 1000 });
  const r = await rawBooking(env, id);
  assertParty(r, user);
  if (FINAL.includes(r.status) && r.status !== 'completed') throw new HttpError(409, 'closed', 'This request is closed');
  const n = await env.DB.prepare('SELECT count(*) AS n FROM booking_messages WHERE booking_id = ?').bind(id).first();
  if (n.n >= 200) throw bad('too_many_messages', 'Message limit reached for this request');
  await env.DB.prepare('INSERT INTO booking_messages (booking_id, sender_id, body, at) VALUES (?, ?, ?, ?)').bind(id, user.id, body, nowIso(env)).run();
  return json({ booking: await loadBooking(env, id, user, true) }, 201);
}

export async function addReview(env, request, id, user) {
  requireUser(user, 'customer');
  const b = await readJson(request);
  const stars = int(b.stars, 'stars', { min: 1, max: 5 });
  const comment = text(b.comment, 'comment', { max: 500, optional: true });
  const r = await rawBooking(env, id);
  assertParty(r, user);
  if (r.status !== 'completed') throw new HttpError(409, 'not_completed', 'You can rate only after the work is completed');
  if (r.review_stars != null) throw new HttpError(409, 'already_reviewed', 'You already rated this work');
  await env.DB.batch([
    env.DB.prepare('INSERT INTO reviews (booking_id, customer_id, karigar_id, stars, comment, created_at) VALUES (?, ?, ?, ?, ?, ?)')
      .bind(id, user.id, r.karigar_id, stars, comment, nowIso(env)),
    env.DB.prepare('UPDATE karigar_profiles SET rating_sum = rating_sum + ?, rating_count = rating_count + 1 WHERE user_id = ?').bind(stars, r.karigar_id),
  ]);
  return json({ booking: await loadBooking(env, id, user, true) }, 201);
}

export async function addComplaint(env, request, id, user) {
  requireUser(user, 'customer', 'karigar');
  const b = await readJson(request);
  const body = text(b.text, 'text', { max: 1000 });
  const r = await rawBooking(env, id);
  assertParty(r, user);
  const open = await env.DB.prepare("SELECT count(*) AS n FROM complaints WHERE booking_id = ? AND by_user_id = ? AND status = 'open'").bind(id, user.id).first();
  if (open.n >= 1) throw bad('complaint_open', 'You already have an open complaint on this request');
  const cid = uuid();
  const against = user.role === 'customer' ? r.karigar_id : r.customer_id;
  await env.DB.prepare('INSERT INTO complaints (id, booking_id, by_user_id, against_user_id, body, created_at) VALUES (?, ?, ?, ?, ?, ?)')
    .bind(cid, id, user.id, against, body, nowIso(env)).run();
  await audit(env, user.id, 'complaint.create', 'complaint', cid, { booking: r.booking_no });
  return json({ complaint: { id: cid, status: 'open' } }, 201);
}

export async function linkLocalJob(env, request, id, user) {
  requireUser(user, 'karigar');
  const b = await readJson(request);
  const ref = str(b.local_job_ref, 'local_job_ref', { max: 80 });
  const r = await rawBooking(env, id);
  assertParty(r, user);
  await env.DB.prepare('UPDATE bookings SET local_job_ref = ? WHERE id = ?').bind(ref, id).run();
  return json({ booking: await loadBooking(env, id, user) });
}

export async function myComplaints(env, user) {
  requireUser(user, 'customer', 'karigar');
  const r = await env.DB.prepare(
    `SELECT c.id, c.body, c.status, c.admin_note, c.created_at, c.resolved_at, b.booking_no, b.id AS booking_id
       FROM complaints c JOIN bookings b ON b.id = c.booking_id WHERE c.by_user_id = ? ORDER BY c.created_at DESC LIMIT 50`).bind(user.id).all();
  return json({ complaints: r.results });
}
