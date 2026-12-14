// Zahi Karigar marketplace: one Cloudflare Worker serves the API (/api/...) and
// the web pages (customer app, karigar portal, admin panel) from ./public.
import { HttpError, json, notFound, withSecurityHeaders } from './util.js';
import { currentUser } from './auth.js';
import { meta, searchKarigars, karigarDetail } from './public.js';
import { register, login, logout, getMe, updateMe, changePassword } from './accounts.js';
import { createBooking, listBookings, getBooking, bookingAction, addMessage, addReview, addComplaint, linkLocalJob, myComplaints } from './bookings.js';
import { bootstrap, handleAdmin } from './admin.js';
import { getUpdates } from './updates.js';
import { requestArea, myAreaRequests } from './areas.js';
import { sharePage } from './share.js';
import { startBackup, putPart, finishBackup, listBackups, getPart, getBackupKey, putBackupKey } from './backups.js';

const CORS_OK = (origin, env, url) => {
  // The Zahi Karigar app on Android/Windows sends no Origin. This site's own
  // pages are always allowed; other sites only when listed in ALLOWED_ORIGINS.
  if (!origin || origin === url.origin) return true;
  const allowed = (env.ALLOWED_ORIGINS || '').split(',').map((s) => s.trim()).filter(Boolean);
  return allowed.includes(origin);
};

async function api(env, request, url) {
  const parts = url.pathname.replace(/^\/api\/?/, '').split('/').filter(Boolean);
  const m = request.method;
  const [a, b, c, d, e] = parts;
  const user = await currentUser(env, request);

  if (a === 'health') return json({ ok: true });
  if (a === 'meta' && m === 'GET') return meta(env);
  if (a === 'karigars' && m === 'GET' && !b) return searchKarigars(env, url);
  if (a === 'karigars' && m === 'GET' && b) return karigarDetail(env, b);
  if (a === 'auth' && b === 'register' && m === 'POST') return register(env, request);
  if (a === 'auth' && b === 'login' && m === 'POST') return login(env, request);
  if (a === 'auth' && b === 'logout' && m === 'POST') return logout(env, request, user);
  if (a === 'me' && !b && m === 'GET') return getMe(env, user);
  if (a === 'me' && !b && m === 'PATCH') return updateMe(env, request, user);
  if (a === 'me' && b === 'password' && m === 'POST') return changePassword(env, request, user);
  if (a === 'me' && b === 'complaints' && m === 'GET') return myComplaints(env, user);
  if (a === 'me' && b === 'updates' && m === 'GET') return getUpdates(env, url, user);
  if (a === 'me' && b === 'area-requests' && m === 'GET') return myAreaRequests(env, user);
  if (a === 'me' && b === 'area-requests' && m === 'POST') return requestArea(env, request, user);
  if (a === 'me' && b === 'backups' && !c && m === 'GET') return listBackups(env, user);
  if (a === 'me' && b === 'backups' && !c && m === 'POST') return startBackup(env, request, user);
  if (a === 'me' && b === 'backups' && c && d === 'parts' && e !== undefined && m === 'PUT') return putPart(env, request, c, e, user);
  if (a === 'me' && b === 'backups' && c && d === 'parts' && e !== undefined && m === 'GET') return getPart(env, c, e, user);
  if (a === 'me' && b === 'backups' && c && d === 'finish' && m === 'POST') return finishBackup(env, c, user);
  if (a === 'me' && b === 'backup-key' && m === 'GET') return getBackupKey(env, user);
  if (a === 'me' && b === 'backup-key' && m === 'PUT') return putBackupKey(env, request, user);
  if (a === 'bookings' && !b && m === 'POST') return createBooking(env, request, user);
  if (a === 'bookings' && !b && m === 'GET') return listBookings(env, url, user);
  if (a === 'bookings' && b && !c && m === 'GET') return getBooking(env, b, user);
  if (a === 'bookings' && b && c === 'action' && m === 'POST') return bookingAction(env, request, b, user);
  if (a === 'bookings' && b && c === 'messages' && m === 'POST') return addMessage(env, request, b, user);
  if (a === 'bookings' && b && c === 'review' && m === 'POST') return addReview(env, request, b, user);
  if (a === 'bookings' && b && c === 'complaint' && m === 'POST') return addComplaint(env, request, b, user);
  if (a === 'bookings' && b && c === 'link' && m === 'POST') return linkLocalJob(env, request, b, user);
  if (a === 'admin' && b === 'bootstrap' && m === 'POST') return bootstrap(env, request);
  if (a === 'admin') return handleAdmin(env, request, url, user, parts.slice(1));
  throw notFound();
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    if (url.pathname.startsWith('/api/') || url.pathname === '/api') {
      const origin = request.headers.get('origin');
      if (!CORS_OK(origin, env, url)) return json({ error: 'origin_not_allowed' }, 403);
      if (request.method === 'OPTIONS') return new Response(null, { status: 204 });
      if (!['GET', 'POST', 'PATCH', 'PUT'].includes(request.method)) return json({ error: 'method_not_allowed' }, 405);
      if (request.method !== 'GET') {
        const ct = request.headers.get('content-type') || '';
        if (!ct.startsWith('application/json')) return json({ error: 'json_required', message: 'Send JSON' }, 415);
      }
      try {
        return await api(env, request, url);
      } catch (e) {
        if (e instanceof HttpError) return json({ error: e.code, message: e.message }, e.status);
        console.error('api error', e && e.stack ? e.stack : e);
        return json({ error: 'server_error', message: 'Something went wrong. Please try again.' }, 500);
      }
    }
    // Share link for a karigar's profile, and its QR code.
    const share = /^\/k\/([^/]+)(?:\/(qr\.svg))?\/?$/.exec(url.pathname);
    if (share && request.method === 'GET') {
      try { return await sharePage(env, url, decodeURIComponent(share[1]), share[2]); }
      catch (e) { console.error('share error', e && e.stack ? e.stack : e); return notFoundPage(); }
    }
    // Web pages. /admin and /karigar are single-page apps with their own HTML files.
    let path = url.pathname;
    if (path === '/admin' || path === '/admin/') path = '/admin.html';
    else if (path === '/karigar' || path === '/karigar/') path = '/karigar.html';
    if (!env.ASSETS) return notFoundPage();
    const res = await env.ASSETS.fetch(new Request(new URL(path, url.origin), request));
    return withSecurityHeaders(res);
  },
};

function notFoundPage() {
  return new Response('Not found', { status: 404 });
}
