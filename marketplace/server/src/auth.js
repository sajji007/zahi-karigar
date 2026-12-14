// Passwords, sessions and the logged-in user.
import { HttpError, bad, nowIso } from './util.js';

const enc = new TextEncoder();
const ITER = 100_000; // Cloudflare Workers allow at most 100k PBKDF2 iterations.

const b64u = (bytes) => btoa(String.fromCharCode(...new Uint8Array(bytes))).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
const fromB64u = (s) => Uint8Array.from(atob(s.replace(/-/g, '+').replace(/_/g, '/')), (c) => c.charCodeAt(0));

async function pbkdf2(password, salt, iter) {
  const key = await crypto.subtle.importKey('raw', enc.encode(password), 'PBKDF2', false, ['deriveBits']);
  return new Uint8Array(await crypto.subtle.deriveBits({ name: 'PBKDF2', hash: 'SHA-256', salt, iterations: iter }, key, 256));
}

export function checkPasswordRules(pw) {
  if (typeof pw !== 'string' || pw.length < 8 || pw.length > 128) throw bad('weak_password', 'Password must be at least 8 characters');
}

export async function hashPassword(pw) {
  const salt = crypto.getRandomValues(new Uint8Array(16));
  return `pbkdf2$${ITER}$${b64u(salt)}$${b64u(await pbkdf2(pw, salt, ITER))}`;
}

export function safeEqual(a, b) {
  if (typeof a !== 'string' || typeof b !== 'string') return false;
  let diff = a.length ^ b.length;
  for (let i = 0; i < Math.max(a.length, b.length); i++) diff |= (a.charCodeAt(i) || 0) ^ (b.charCodeAt(i) || 0);
  return diff === 0;
}

export async function verifyPassword(pw, stored) {
  const [kind, iter, salt, hash] = String(stored).split('$');
  if (kind !== 'pbkdf2') return false;
  const got = b64u(await pbkdf2(String(pw), fromB64u(salt), Number(iter)));
  return safeEqual(got, hash);
}

export async function sha256(s) {
  return b64u(await crypto.subtle.digest('SHA-256', enc.encode(s)));
}

const SESSION_DAYS = { customer: 60, karigar: 60, admin: 0.5 };

export async function createSession(env, user) {
  const token = b64u(crypto.getRandomValues(new Uint8Array(32)));
  const now = new Date(nowIso(env));
  const exp = new Date(now.getTime() + SESSION_DAYS[user.role] * 86400_000);
  await env.DB.prepare('INSERT INTO sessions (token_hash, user_id, created_at, expires_at) VALUES (?, ?, ?, ?)')
    .bind(await sha256(token), user.id, now.toISOString(), exp.toISOString()).run();
  return { token, expires_at: exp.toISOString() };
}

/** Returns the user for the request's Bearer token, or null. */
export async function currentUser(env, request) {
  const h = request.headers.get('authorization') || '';
  const m = /^Bearer ([A-Za-z0-9_-]{20,100})$/.exec(h);
  if (!m) return null;
  const th = await sha256(m[1]);
  const row = await env.DB.prepare(
    `SELECT u.id, u.role, u.name, u.phone, u.email, u.status, s.expires_at, s.token_hash
       FROM sessions s JOIN users u ON u.id = s.user_id WHERE s.token_hash = ?`).bind(th).first();
  if (!row) return null;
  if (row.expires_at <= nowIso(env) || row.status !== 'active') {
    await env.DB.prepare('DELETE FROM sessions WHERE token_hash = ?').bind(th).run();
    return null;
  }
  return row;
}

export function requireUser(user, ...roles) {
  if (!user) throw new HttpError(401, 'login_required', 'Please log in');
  if (roles.length && !roles.includes(user.role)) throw new HttpError(403, 'wrong_account', 'This needs a different account type');
  return user;
}

export const MAX_FAILS = 5;
export const LOCK_MINUTES = 15;
