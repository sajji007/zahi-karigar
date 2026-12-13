// Alerts: what changed on my requests since I last looked. The app and the web pages
// ask every minute or two while they are open; nothing is sent by SMS or push.
import { bad, json, nowIso } from './util.js';
import { requireUser } from './auth.js';
import { expireOld } from './bookings.js';

const ISO = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d{1,3})?Z$/;

/**
 * GET /api/me/updates?since=<ISO time from the last answer>
 * Answers { now, waiting, items }. 'waiting' counts requests that need my answer
 * (karigar: new requests; customer: rates sent to me). 'items' lists the other side's
 * steps and messages after 'since', newest first (at most 20). Without 'since' the
 * list is empty, so the first look only sets the starting point.
 */
export async function getUpdates(env, url, user) {
  requireUser(user, 'customer', 'karigar');
  await expireOld(env);
  const now = nowIso(env);
  const col = user.role === 'karigar' ? 'karigar_id' : 'customer_id';
  const waitStatus = user.role === 'karigar' ? 'requested' : 'quoted';
  const w = await env.DB.prepare(`SELECT count(*) AS n FROM bookings WHERE ${col} = ? AND status = ?`).bind(user.id, waitStatus).first();
  const since = url.searchParams.get('since');
  let items = [];
  if (since) {
    if (!ISO.test(since)) throw bad('bad_since', 'since must be a time like 2026-12-13T10:00:00Z');
    const ev = await env.DB.prepare(
      `SELECT b.id AS booking_id, b.booking_no, b.status, e.action, e.to_status, e.amount_minor, e.at, 'step' AS kind
         FROM booking_events e JOIN bookings b ON b.id = e.booking_id
        WHERE b.${col} = ?1 AND e.at > ?2 AND e.at <= ?3 AND (e.actor_id IS NULL OR e.actor_id != ?1)
        ORDER BY e.at DESC LIMIT 20`).bind(user.id, since, now).all();
    const ms = await env.DB.prepare(
      `SELECT b.id AS booking_id, b.booking_no, b.status, NULL AS action, NULL AS to_status, NULL AS amount_minor, m.at, 'message' AS kind
         FROM booking_messages m JOIN bookings b ON b.id = m.booking_id
        WHERE b.${col} = ?1 AND m.at > ?2 AND m.at <= ?3 AND m.sender_id != ?1
        ORDER BY m.at DESC LIMIT 20`).bind(user.id, since, now).all();
    items = [...ev.results, ...ms.results].sort((a, b) => (a.at < b.at ? 1 : a.at > b.at ? -1 : 0)).slice(0, 20);
  }
  return json({ now, waiting: w.n, items });
}
