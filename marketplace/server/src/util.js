// Small helpers shared by all routes.

export class HttpError extends Error {
  constructor(status, code, message) {
    super(message || code);
    this.status = status;
    this.code = code;
  }
}

export const bad = (code, message) => new HttpError(400, code, message);
export const notFound = (what = 'not_found') => new HttpError(404, what);
export const forbidden = (code = 'forbidden') => new HttpError(403, code);

const SECURITY_HEADERS = {
  'x-content-type-options': 'nosniff',
  'referrer-policy': 'no-referrer',
  'x-frame-options': 'DENY',
};

export function json(data, status = 200, extra = {}) {
  return new Response(JSON.stringify(data), {
    status,
    headers: { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store', ...SECURITY_HEADERS, ...extra },
  });
}

export function withSecurityHeaders(res) {
  const r = new Response(res.body, res);
  for (const [k, v] of Object.entries(SECURITY_HEADERS)) r.headers.set(k, v);
  r.headers.set('content-security-policy',
    "default-src 'self'; img-src 'self' data:; style-src 'self'; script-src 'self'; connect-src 'self'; font-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'self'");
  return r;
}

export const nowIso = (env) => (env && env.__now ? env.__now() : new Date()).toISOString();

export const uuid = () => crypto.randomUUID();

export async function readJson(request, maxBytes = 64 * 1024) {
  const len = Number(request.headers.get('content-length') || 0);
  if (len > maxBytes) throw bad('too_large', 'Request too large');
  const text = await request.text();
  if (text.length > maxBytes) throw bad('too_large', 'Request too large');
  if (!text) return {};
  try {
    const v = JSON.parse(text);
    if (v === null || typeof v !== 'object' || Array.isArray(v)) throw new Error();
    return v;
  } catch {
    throw bad('bad_json', 'Request body must be a JSON object');
  }
}

/** Trimmed text with a length limit. Returns null for empty when optional. */
export function str(v, field, { min = 0, max = 200, optional = false } = {}) {
  if (v === undefined || v === null || (typeof v === 'string' && v.trim() === '')) {
    if (optional) return null;
    throw bad('missing_' + field, `${field} is required`);
  }
  if (typeof v !== 'string' && typeof v !== 'number') throw bad('bad_' + field, `${field} must be text`);
  const s = String(v).trim().replace(/\s+/g, ' ');
  if (s.length < min || s.length > max) throw bad('bad_' + field, `${field} must be ${min}-${max} characters`);
  return s;
}

/** Longer text where line breaks are kept. */
export function text(v, field, { max = 1000, optional = false } = {}) {
  if (v === undefined || v === null || (typeof v === 'string' && v.trim() === '')) {
    if (optional) return null;
    throw bad('missing_' + field, `${field} is required`);
  }
  if (typeof v !== 'string') throw bad('bad_' + field, `${field} must be text`);
  const s = v.replace(/\r\n/g, '\n').trim();
  if (s.length > max) throw bad('bad_' + field, `${field} is too long (max ${max})`);
  return s;
}

/** Rupees (number or text, up to 2 decimals) to integer paisa. */
export function rupeesToMinor(v, field, { optional = false, max = 10_000_000 } = {}) {
  if (v === undefined || v === null || v === '') {
    if (optional) return null;
    throw bad('missing_' + field, `${field} is required`);
  }
  const s = String(v).trim().replace(/,/g, '');
  if (!/^\d+(\.\d{1,2})?$/.test(s)) throw bad('bad_' + field, `${field} must be an amount in rupees`);
  const [r, p = ''] = s.split('.');
  const minor = Number(r) * 100 + Number((p + '00').slice(0, 2));
  if (minor > max * 100) throw bad('bad_' + field, `${field} is too large`);
  return minor;
}

export function int(v, field, { min = 0, max = 1_000_000, optional = false } = {}) {
  if (v === undefined || v === null || v === '') {
    if (optional) return null;
    throw bad('missing_' + field, `${field} is required`);
  }
  const n = Number(v);
  if (!Number.isInteger(n) || n < min || n > max) throw bad('bad_' + field, `${field} must be a whole number ${min}-${max}`);
  return n;
}

/**
 * Pakistani mobile numbers to one form: 03001234567 / +923001234567 / 923001234567
 * all become +923001234567. Other countries: '+' and 8-15 digits are kept.
 */
export function normalizePhone(v) {
  if (typeof v !== 'string' && typeof v !== 'number') throw bad('bad_phone', 'Phone number is required');
  let s = String(v).replace(/[\s\-()]/g, '');
  if (/^03\d{9}$/.test(s)) return '+92' + s.slice(1);
  if (/^923\d{9}$/.test(s)) return '+' + s;
  if (/^\+923\d{9}$/.test(s)) return s;
  if (/^00\d{8,15}$/.test(s)) s = '+' + s.slice(2);
  if (/^\+\d{8,15}$/.test(s) && !s.startsWith('+92')) return s;
  throw bad('bad_phone', 'Enter a mobile number like 03001234567');
}

export function idList(v, field, { max = 30, min = 1 } = {}) {
  if (!Array.isArray(v)) throw bad('bad_' + field, `${field} must be a list`);
  const ids = [...new Set(v.filter((x) => typeof x === 'string' && x.length <= 64))];
  if (ids.length < min || ids.length > max) throw bad('bad_' + field, `Choose ${min}-${max} ${field}`);
  return ids;
}

export async function audit(env, userId, action, entity, entityId, details) {
  await env.DB.prepare('INSERT INTO audit_log (at, user_id, action, entity, entity_id, details) VALUES (?, ?, ?, ?, ?, ?)')
    .bind(nowIso(env), userId ?? null, action, entity ?? null, entityId ?? null, details ? JSON.stringify(details) : null)
    .run();
}

export async function getSetting(env, key, fallback) {
  const r = await env.DB.prepare('SELECT value FROM settings WHERE key = ?').bind(key).first();
  return r ? r.value : fallback;
}

/** The marketplace's fee plan, as the admin set it. Everything is 0 (free) until the owner chooses. */
export async function feePlan(env) {
  const r = await env.DB.prepare(
    "SELECT key, value FROM settings WHERE key IN ('commission_mode', 'commission_bp', 'commission_fixed_minor', 'free_jobs')").all();
  const s = Object.fromEntries(r.results.map((x) => [x.key, x.value]));
  return {
    commission_mode: s.commission_mode === 'fixed' ? 'fixed' : 'percent',
    commission_bp: Number(s.commission_bp) || 0,
    commission_fixed_minor: Number(s.commission_fixed_minor) || 0,
    free_jobs: Number(s.free_jobs) || 0,
  };
}

/** Commission on one completed job. [jobsBefore] is how many jobs the karigar finished before this one. */
export function commissionFor(plan, amountMinor, jobsBefore) {
  if (jobsBefore < plan.free_jobs) return { bp: 0, minor: 0 };
  if (plan.commission_mode === 'fixed') return { bp: 0, minor: Math.min(plan.commission_fixed_minor, Math.max(0, amountMinor)) };
  return { bp: plan.commission_bp, minor: Math.round((amountMinor * plan.commission_bp) / 10000) };
}

export const page = (url) => {
  const p = Math.max(1, Math.min(1000, Number(url.searchParams.get('page')) || 1));
  const size = Math.max(1, Math.min(50, Number(url.searchParams.get('size')) || 20));
  return { limit: size, offset: (p - 1) * size, page: p, size };
};

/** Lower-case email address, or null when empty and optional. */
export function normalizeEmail(v, { optional = false } = {}) {
  const e = String(v ?? '').trim().toLowerCase();
  if (!e) {
    if (optional) return null;
    throw bad('bad_email', 'Please enter your email address');
  }
  if (e.length > 120 || !/^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(e)) throw bad('bad_email', 'Email address does not look right');
  return e;
}
