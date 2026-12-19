import { test, describe, beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import worker from '../src/index.js';
import { makeEnv } from './d1-shim.js';

let env;
let clock;

async function call(method, path, body, token, headers = {}) {
  const h = { ...headers };
  if (body !== undefined) h['content-type'] = 'application/json';
  if (token) h.authorization = 'Bearer ' + token;
  const res = await worker.fetch(new Request('https://karigar.zahi.pk' + path, {
    method, headers: h, body: body === undefined ? undefined : JSON.stringify(body),
  }), env);
  const ct = res.headers.get('content-type') || '';
  return { status: res.status, body: ct.includes('json') ? await res.json() : await res.text(), headers: res.headers };
}

const KPT = 'area-kpt-city';
const ELEC = 'cat-electrician';
const PLUMB = 'cat-plumber';

async function admin() {
  const r = await call('POST', '/api/admin/bootstrap', { setup_key: 'test-setup-key-123456', name: 'Sajjad', phone: '03000000001', password: 'admin-pass-123' });
  assert.equal(r.status, 201, JSON.stringify(r.body));
  const l = await call('POST', '/api/auth/login', { role: 'admin', phone: '03000000001', password: 'admin-pass-123' });
  assert.equal(l.status, 200);
  return l.body.token;
}

async function karigar(phone = '03011111111', extra = {}) {
  const r = await call('POST', '/api/auth/register', {
    role: 'karigar', name: 'Ali Electrician', phone, password: 'karigar-pass-1', business_name: 'Ali Electric Works',
    category_ids: [ELEC], area_ids: [KPT], experience_years: 8, visit_fee: '300', bio: 'Wiring, UPS, fans', ...extra,
  });
  assert.equal(r.status, 201, JSON.stringify(r.body));
  return r.body;
}

async function customer(phone = '03022222222') {
  const r = await call('POST', '/api/auth/register', { role: 'customer', name: 'Ahmed Khan', phone, password: 'customer-pass-1' });
  assert.equal(r.status, 201, JSON.stringify(r.body));
  return r.body;
}

async function approved(adm, phone, extra) {
  const k = await karigar(phone, extra);
  const a = await call('POST', `/api/admin/karigars/${k.user.id}`, { action: 'approve' }, adm);
  assert.equal(a.status, 200);
  return k;
}

beforeEach(() => {
  let t = new Date('2026-12-13T10:00:00Z').getTime();
  clock = { advance: (h) => { t += h * 3600_000; } };
  env = makeEnv({ __now: () => new Date(t) });
});

describe('public data', () => {
  test('meta lists the 23 categories and Khairpur Tamewali', async () => {
    const r = await call('GET', '/api/meta');
    assert.equal(r.status, 200);
    assert.equal(r.body.categories.length, 23);
    assert.ok(r.body.categories.some((c) => c.name_ur === 'الیکٹریشن'));
    assert.ok(r.body.areas.some((a) => a.city === 'Khairpur Tamewali'));
  });

  test('pages are served with security headers', async () => {
    for (const p of ['/', '/karigar', '/admin']) {
      const r = await call('GET', p);
      assert.equal(r.status, 200, p);
      assert.match(r.headers.get('content-security-policy'), /default-src 'self'/);
      assert.match(r.body, /<html/);
    }
  });

  test('unknown routes and bad bodies give clear errors', async () => {
    assert.equal((await call('GET', '/api/nothing')).status, 404);
    const r = await worker.fetch(new Request('https://x/api/auth/login', { method: 'POST', headers: { 'content-type': 'application/json' }, body: '[1' }), env);
    assert.equal(r.status, 400);
    const t = await worker.fetch(new Request('https://x/api/auth/login', { method: 'POST', headers: { 'content-type': 'text/plain' }, body: '{}' }), env);
    assert.equal(t.status, 415);
  });

  test('other websites cannot call the API from a browser', async () => {
    const r = await call('GET', '/api/meta', undefined, null, { origin: 'https://evil.example' });
    assert.equal(r.status, 403);
    const own = await call('POST', '/api/auth/login', { role: 'customer', phone: '03009999999', password: 'x' }, null, { origin: 'https://karigar.zahi.pk' });
    assert.equal(own.status, 401, 'this site\'s own pages may call the API');
  });
});

describe('accounts', () => {
  test('phone numbers are normalised and duplicates refused', async () => {
    const c = await customer('0302-2222222');
    assert.equal(c.user.phone, '+923022222222');
    const again = await call('POST', '/api/auth/register', { role: 'customer', name: 'X Y', phone: '+923022222222', password: 'another-pass' });
    assert.equal(again.status, 409);
    // The same phone can have a karigar account too.
    await karigar('03022222222');
  });

  test('bad input is refused', async () => {
    assert.equal((await call('POST', '/api/auth/register', { role: 'customer', name: 'A B', phone: '12345', password: 'longenough' })).body.error, 'bad_phone');
    assert.equal((await call('POST', '/api/auth/register', { role: 'customer', name: 'A B', phone: '03001112222', password: 'short' })).body.error, 'weak_password');
    assert.equal((await call('POST', '/api/auth/register', { role: 'admin', name: 'A B', phone: '03001112222', password: 'longenough' })).body.error, 'bad_role');
    const k = await call('POST', '/api/auth/register', { role: 'karigar', name: 'A B', phone: '03001112222', password: 'longenough', category_ids: ['cat-nope'], area_ids: [KPT] });
    assert.equal(k.body.error, 'bad_categories');
  });

  test('login, wrong password lock-out, logout', async () => {
    await customer();
    for (let i = 0; i < 4; i++) {
      assert.equal((await call('POST', '/api/auth/login', { role: 'customer', phone: '03022222222', password: 'wrong-wrong' })).status, 401);
    }
    assert.equal((await call('POST', '/api/auth/login', { role: 'customer', phone: '03022222222', password: 'wrong-wrong' })).status, 401);
    // Fifth wrong try locks the account for 15 minutes, even with the right password.
    assert.equal((await call('POST', '/api/auth/login', { role: 'customer', phone: '03022222222', password: 'customer-pass-1' })).status, 429);
    clock.advance(0.3);
    const ok = await call('POST', '/api/auth/login', { role: 'customer', phone: '03022222222', password: 'customer-pass-1' });
    assert.equal(ok.status, 200);
    assert.equal((await call('GET', '/api/me', undefined, ok.body.token)).status, 200);
    assert.equal((await call('POST', '/api/auth/logout', {}, ok.body.token)).status, 200);
    assert.equal((await call('GET', '/api/me', undefined, ok.body.token)).status, 401);
    // Unknown phone gives the same answer as a wrong password.
    assert.equal((await call('POST', '/api/auth/login', { role: 'customer', phone: '03099999999', password: 'x' })).body.error, 'wrong_login');
  });

  test('password change logs out other devices', async () => {
    const c = await customer();
    const second = (await call('POST', '/api/auth/login', { role: 'customer', phone: '03022222222', password: 'customer-pass-1' })).body.token;
    assert.equal((await call('POST', '/api/me/password', { old_password: 'nope', new_password: 'new-pass-123' }, c.token)).status, 401);
    assert.equal((await call('POST', '/api/me/password', { old_password: 'customer-pass-1', new_password: 'new-pass-123' }, c.token)).status, 200);
    assert.equal((await call('GET', '/api/me', undefined, second)).status, 401);
    assert.equal((await call('GET', '/api/me', undefined, c.token)).status, 200);
  });

  test('admin sessions expire after 12 hours', async () => {
    const t = await admin();
    clock.advance(13);
    assert.equal((await call('GET', '/api/admin/stats', undefined, t)).status, 401);
  });

  test('admin setup works once, with the right key only', async () => {
    assert.equal((await call('POST', '/api/admin/bootstrap', { setup_key: 'wrong', name: 'A B', phone: '03000000001', password: 'admin-pass-123' })).status, 403);
    await admin();
    assert.equal((await call('POST', '/api/admin/bootstrap', { setup_key: 'test-setup-key-123456', name: 'A B', phone: '03000000002', password: 'admin-pass-123' })).status, 409);
    env.ADMIN_SETUP_KEY = undefined;
    assert.equal((await call('POST', '/api/admin/bootstrap', { setup_key: '', name: 'A B', phone: '03000000002', password: 'admin-pass-123' })).body.error, 'setup_disabled');
  });

  test('customers and karigars cannot use the admin API', async () => {
    const c = await customer();
    assert.equal((await call('GET', '/api/admin/stats', undefined, c.token)).status, 403);
    assert.equal((await call('GET', '/api/admin/stats')).status, 401);
  });
});

describe('karigar profiles and search', () => {
  test('new karigars wait for approval before they show in search', async () => {
    const adm = await admin();
    const k = await karigar();
    assert.equal(k.user.profile.status, 'pending');
    assert.equal((await call('GET', `/api/karigars?category=${ELEC}&area=${KPT}`)).body.karigars.length, 0);
    assert.equal((await call('GET', `/api/karigars/${k.user.id}`)).status, 404);
    const st = await call('GET', '/api/admin/stats', undefined, adm);
    assert.equal(st.body.karigars_pending, 1);
    await call('POST', `/api/admin/karigars/${k.user.id}`, { action: 'approve' }, adm);
    const s = await call('GET', `/api/karigars?category=${ELEC}&area=${KPT}`);
    assert.equal(s.body.karigars.length, 1);
    assert.equal(s.body.karigars[0].visit_fee_minor, 30000);
    assert.equal(s.body.karigars[0].phone, undefined, 'phone is never in search');
    assert.equal((await call('GET', `/api/karigars?category=${PLUMB}&area=${KPT}`)).body.karigars.length, 0);
    assert.equal((await call('GET', `/api/karigars?q=UPS`)).body.karigars.length, 1);
    assert.equal((await call('GET', `/api/karigars?q=%25`)).body.karigars.length, 0, 'wildcards are literal');
  });

  test('verified and better-rated karigars come first; unavailable ones are hidden', async () => {
    const adm = await admin();
    const a = await approved(adm, '03011111111');
    const b = await approved(adm, '03011111112', { name: 'Bilal Electric' });
    await call('POST', `/api/admin/karigars/${b.user.id}`, { action: 'verify' }, adm);
    let s = await call('GET', `/api/karigars?category=${ELEC}`);
    assert.deepEqual(s.body.karigars.map((x) => x.id), [b.user.id, a.user.id]);
    assert.equal(s.body.karigars[0].verified, true);
    await call('PATCH', '/api/me', { available: false }, b.token);
    s = await call('GET', `/api/karigars?category=${ELEC}`);
    assert.deepEqual(s.body.karigars.map((x) => x.id), [a.user.id]);
  });

  test('reject and suspend need a reason the karigar can see', async () => {
    const adm = await admin();
    const k = await approved(adm, '03011111111');
    assert.equal((await call('POST', `/api/admin/karigars/${k.user.id}`, { action: 'suspend' }, adm)).body.error, 'missing_note');
    await call('POST', `/api/admin/karigars/${k.user.id}`, { action: 'suspend', note: 'Customer complaints' }, adm);
    const me = await call('GET', '/api/me', undefined, k.token);
    assert.equal(me.body.user.profile.status, 'suspended');
    assert.equal(me.body.user.profile.admin_note, 'Customer complaints');
    assert.equal((await call('GET', `/api/karigars?category=${ELEC}`)).body.karigars.length, 0);
    await call('POST', `/api/admin/karigars/${k.user.id}`, { action: 'reinstate' }, adm);
    assert.equal((await call('GET', `/api/karigars?category=${ELEC}`)).body.karigars.length, 1);
  });

  test('karigar edits services and areas', async () => {
    const k = await karigar();
    const r = await call('PATCH', '/api/me', { category_ids: [ELEC, PLUMB], area_ids: [KPT, 'area-kpt-nearby'], visit_fee: '250.50', bio: 'New bio' }, k.token);
    assert.equal(r.status, 200);
    assert.deepEqual(r.body.user.profile.category_ids.sort(), [ELEC, PLUMB].sort());
    assert.equal(r.body.user.profile.visit_fee_minor, 25050);
    assert.equal((await call('PATCH', '/api/me', { category_ids: [] }, k.token)).body.error, 'bad_categories');
  });
});

describe('bookings', () => {
  async function setup() {
    const adm = await admin();
    const k = await approved(adm, '03011111111');
    const c = await customer();
    return { adm, k, c };
  }
  const req = (k, extra = {}) => ({ karigar_id: k.user.id, category_id: ELEC, area_id: KPT, address: 'House 12, Main Bazar', problem: 'Fan not working', preferred_time: 'Today evening', ...extra });

  test('full flow: request, quote, counter, accept, start, complete, review', async () => {
    const { adm, k, c } = await setup();
    const r = await call('POST', '/api/bookings', req(k, { offer: '500' }), c.token);
    assert.equal(r.status, 201, JSON.stringify(r.body));
    const b = r.body.booking;
    assert.equal(b.status, 'requested');
    assert.match(b.booking_no, /^ZK-\d+$/);
    assert.equal(b.karigar.phone, null, 'no phone before a rate is agreed');
    assert.deepEqual(b.can.sort(), ['cancel', 'counter']);

    const kl = await call('GET', '/api/bookings?filter=new', undefined, k.token);
    assert.equal(kl.body.bookings.length, 1);
    assert.equal(kl.body.bookings[0].customer.phone, null);
    assert.ok(kl.body.bookings[0].can.includes('accept'));

    assert.equal((await call('POST', `/api/bookings/${b.id}/action`, { action: 'quote', amount: '800' }, k.token)).body.booking.status, 'quoted');
    await call('POST', `/api/bookings/${b.id}/messages`, { text: '800 is too much, wire is mine' }, c.token);
    assert.equal((await call('POST', `/api/bookings/${b.id}/action`, { action: 'counter', amount: '650' }, c.token)).body.booking.status, 'requested');
    const acc = await call('POST', `/api/bookings/${b.id}/action`, { action: 'accept' }, k.token);
    assert.equal(acc.body.booking.status, 'confirmed');
    assert.equal(acc.body.booking.agreed_minor, 65000);
    assert.equal(acc.body.booking.customer.phone, '+923022222222', 'phones shared after agreement');

    const cv = await call('GET', `/api/bookings/${b.id}`, undefined, c.token);
    assert.equal(cv.body.booking.karigar.phone, '+923011111111');
    assert.equal(cv.body.booking.messages.length, 1);
    assert.equal(cv.body.booking.events.length, 4);

    // Customer cannot do karigar steps.
    assert.equal((await call('POST', `/api/bookings/${b.id}/action`, { action: 'complete' }, c.token)).body.error, 'bad_action');
    assert.equal((await call('POST', `/api/bookings/${b.id}/review`, { stars: 5 }, c.token)).body.error, 'not_completed');

    // Commission is taken from the setting at completion time.
    await call('PUT', '/api/admin/settings', { commission_bp: 500 }, adm);
    await call('POST', `/api/bookings/${b.id}/action`, { action: 'start' }, k.token);
    const done = await call('POST', `/api/bookings/${b.id}/action`, { action: 'complete', amount: '700' }, k.token);
    assert.equal(done.body.booking.status, 'completed');
    assert.equal(done.body.booking.final_minor, 70000);
    assert.equal(done.body.booking.commission_minor, 3500);

    const rv = await call('POST', `/api/bookings/${b.id}/review`, { stars: 4, comment: 'Kaam acha tha' }, c.token);
    assert.equal(rv.status, 201);
    assert.equal((await call('POST', `/api/bookings/${b.id}/review`, { stars: 1 }, c.token)).body.error, 'already_reviewed');
    const pub = await call('GET', `/api/karigars/${k.user.id}`);
    assert.equal(pub.body.karigar.rating, 4);
    assert.equal(pub.body.karigar.jobs_done, 1);
    assert.equal(pub.body.reviews[0].customer_name, 'Ahmed', 'only first name shown');

    // Admin hides an unfair review and the rating follows.
    await call('POST', `/api/admin/reviews/${b.id}`, { action: 'hide' }, adm);
    assert.equal((await call('GET', `/api/karigars/${k.user.id}`)).body.karigar.rating, null);

    // Commission dues and payment.
    const me = await call('GET', '/api/me', undefined, k.token);
    assert.equal(me.body.user.profile.commission_due_minor, 3500);
    assert.equal((await call('POST', `/api/admin/dues/${k.user.id}/payment`, { amount: '50' }, adm)).body.error, 'more_than_due');
    const pay = await call('POST', `/api/admin/dues/${k.user.id}/payment`, { amount: '35', note: 'cash' }, adm);
    assert.equal(pay.body.due.due_minor, 0);
    const d = await call('GET', '/api/admin/dues', undefined, adm);
    assert.equal(d.body.dues[0].due_minor, 0);
  });

  test('karigar can accept only when the customer offered a rate; customer accepts a quote', async () => {
    const { k, c } = await setup();
    const b = (await call('POST', '/api/bookings', req(k), c.token)).body.booking;
    assert.equal((await call('POST', `/api/bookings/${b.id}/action`, { action: 'accept' }, k.token)).body.error, 'no_offer');
    await call('POST', `/api/bookings/${b.id}/action`, { action: 'quote', amount: '1,200' }, k.token);
    const a = await call('POST', `/api/bookings/${b.id}/action`, { action: 'accept_quote' }, c.token);
    assert.equal(a.body.booking.agreed_minor, 120000);
    assert.equal((await call('POST', `/api/bookings/${b.id}/action`, { action: 'accept_quote' }, c.token)).status, 409);
  });

  test('cancelling after agreement needs a reason; complaints reach the admin', async () => {
    const { adm, k, c } = await setup();
    const b = (await call('POST', '/api/bookings', req(k, { offer: 400 }), c.token)).body.booking;
    await call('POST', `/api/bookings/${b.id}/action`, { action: 'accept' }, k.token);
    assert.equal((await call('POST', `/api/bookings/${b.id}/action`, { action: 'cancel' }, k.token)).body.error, 'missing_note');
    const x = await call('POST', `/api/bookings/${b.id}/action`, { action: 'cancel', note: 'Bike puncture' }, k.token);
    assert.equal(x.body.booking.status, 'cancelled');
    assert.equal((await call('POST', `/api/bookings/${b.id}/messages`, { text: 'hello?' }, c.token)).status, 409);
    const cp = await call('POST', `/api/bookings/${b.id}/complaint`, { text: 'He cancelled at the last minute' }, c.token);
    assert.equal(cp.status, 201);
    assert.equal((await call('POST', `/api/bookings/${b.id}/complaint`, { text: 'again' }, c.token)).body.error, 'complaint_open');
    const list = await call('GET', '/api/admin/complaints', undefined, adm);
    assert.equal(list.body.complaints.length, 1);
    assert.equal(list.body.complaints[0].against_name, 'Ali Electrician');
    await call('POST', `/api/admin/complaints/${cp.body.complaint.id}`, { action: 'resolve', note: 'Warned the karigar' }, adm);
    const mine = await call('GET', '/api/me/complaints', undefined, c.token);
    assert.equal(mine.body.complaints[0].status, 'resolved');
    assert.equal(mine.body.complaints[0].admin_note, 'Warned the karigar');
  });

  test('others cannot see or change a booking', async () => {
    const { adm, k, c } = await setup();
    const other = await customer('03033333333');
    const k2 = await approved(adm, '03011111119');
    const b = (await call('POST', '/api/bookings', req(k), c.token)).body.booking;
    assert.equal((await call('GET', `/api/bookings/${b.id}`, undefined, other.token)).status, 404);
    assert.equal((await call('GET', `/api/bookings/${b.id}`, undefined, k2.token)).status, 404);
    assert.equal((await call('POST', `/api/bookings/${b.id}/action`, { action: 'quote', amount: 1 }, k2.token)).status, 404);
    assert.equal((await call('POST', `/api/bookings/${b.id}/messages`, { text: 'hi' }, other.token)).status, 404);
    assert.equal((await call('POST', '/api/bookings', req(k), k2.token)).status, 403, 'karigar accounts cannot book');
  });

  test('requests check category, area, limits and duplicates', async () => {
    const { adm, k, c } = await setup();
    assert.equal((await call('POST', '/api/bookings', req(k, { category_id: PLUMB }), c.token)).body.error, 'wrong_category');
    assert.equal((await call('POST', '/api/bookings', req(k, { area_id: 'area-kpt-nearby' }), c.token)).body.error, 'wrong_area');
    await call('POST', '/api/bookings', req(k), c.token);
    assert.equal((await call('POST', '/api/bookings', req(k), c.token)).body.error, 'already_requested');
    await call('PUT', '/api/admin/settings', { max_open_bookings: 2 }, adm);
    const k2 = await approved(adm, '03011111113');
    const k3 = await approved(adm, '03011111114');
    assert.equal((await call('POST', '/api/bookings', req(k2), c.token)).status, 201);
    assert.equal((await call('POST', '/api/bookings', req(k3), c.token)).body.error, 'too_many_open');
    await call('PATCH', '/api/me', { available: false }, k3.token);
    await call('PUT', '/api/admin/settings', { max_open_bookings: 5 }, adm);
    assert.equal((await call('POST', '/api/bookings', req(k3), c.token)).body.error, 'karigar_unavailable');
  });

  test('unanswered requests expire after 72 hours', async () => {
    const { k, c } = await setup();
    const b = (await call('POST', '/api/bookings', req(k), c.token)).body.booking;
    clock.advance(73);
    const g = await call('GET', `/api/bookings/${b.id}`, undefined, k.token);
    assert.equal(g.body.booking.status, 'expired');
    assert.equal((await call('POST', `/api/bookings/${b.id}/action`, { action: 'quote', amount: 100 }, k.token)).status, 409);
  });

  test('blocked users are logged out and cannot log in', async () => {
    const { adm, c } = await setup();
    await call('POST', `/api/admin/users/${c.user.id}`, { action: 'block' }, adm);
    assert.equal((await call('GET', '/api/me', undefined, c.token)).status, 401);
    assert.equal((await call('POST', '/api/auth/login', { role: 'customer', phone: '03022222222', password: 'customer-pass-1' })).status, 403);
    await call('POST', `/api/admin/users/${c.user.id}`, { action: 'unblock' }, adm);
    assert.equal((await call('POST', '/api/auth/login', { role: 'customer', phone: '03022222222', password: 'customer-pass-1' })).status, 200);
  });

  test('karigar app can link a booking to its local job card', async () => {
    const { k, c } = await setup();
    const b = (await call('POST', '/api/bookings', req(k, { offer: 300 }), c.token)).body.booking;
    const l = await call('POST', `/api/bookings/${b.id}/link`, { local_job_ref: 'JOB-0007' }, k.token);
    assert.equal(l.body.booking.local_job_ref, 'JOB-0007');
    assert.equal((await call('POST', `/api/bookings/${b.id}/link`, { local_job_ref: 'x' }, c.token)).status, 403);
  });
});

describe('admin lists', () => {
  test('categories and areas can be added and switched off', async () => {
    const adm = await admin();
    const a = await call('POST', '/api/admin/areas', { city: 'Khairpur Tamewali', name_en: 'Mohalla Islamabad', name_ur: 'محلہ اسلام آباد' }, adm);
    assert.equal(a.status, 200);
    assert.ok((await call('GET', '/api/meta')).body.areas.some((x) => x.id === a.body.id));
    assert.equal((await call('POST', '/api/admin/areas', { city: 'Khairpur Tamewali', name_en: 'Mohalla Islamabad' }, adm)).status, 409);
    await call('POST', `/api/admin/areas/${a.body.id}`, { city: 'Khairpur Tamewali', name_en: 'Mohalla Islamabad', active: false }, adm);
    assert.ok(!(await call('GET', '/api/meta')).body.areas.some((x) => x.id === a.body.id));
    const c = await call('POST', '/api/admin/categories', { name_en: 'Gas Technician', name_ur: 'گیس ٹیکنیشن' }, adm);
    assert.equal(c.status, 200);
    assert.equal((await call('GET', '/api/meta')).body.categories.length, 24);
  });

  test('settings are checked', async () => {
    const adm = await admin();
    assert.equal((await call('PUT', '/api/admin/settings', { commission_bp: 5000 }, adm)).status, 400);
    const ok = await call('PUT', '/api/admin/settings', { commission_bp: 1000, support_whatsapp: '03005556677' }, adm);
    assert.equal(ok.body.settings.support_whatsapp, '+923005556677');
    assert.equal((await call('GET', '/api/meta')).body.support_whatsapp, '+923005556677');
    assert.ok((await call('GET', '/api/admin/audit', undefined, adm)).body.audit.length > 0);
  });

  test('a second admin can be added', async () => {
    const adm = await admin();
    assert.equal((await call('POST', '/api/admin/admins', { name: 'Helper', phone: '03000000009', password: 'short-pw1' }, adm)).body.error, 'weak_password');
    assert.equal((await call('POST', '/api/admin/admins', { name: 'Helper', phone: '03000000009', password: 'helper-pass-123' }, adm)).status, 201);
    assert.equal((await call('POST', '/api/auth/login', { role: 'admin', phone: '03000000009', password: 'helper-pass-123' })).status, 200);
  });
});

describe('alerts', () => {
  test('karigar and customer see the other side\'s new steps and messages since they last looked', async () => {
    const adm = await admin();
    const k = await approved(adm, '03011111111');
    const c = await customer();
    const first = await call('GET', '/api/me/updates', undefined, k.token);
    assert.equal(first.status, 200);
    assert.deepEqual(first.body.items, [], 'the first look only sets the starting point');
    assert.equal(first.body.waiting, 0);
    const since = first.body.now;

    clock.advance(0.01);
    const b = (await call('POST', '/api/bookings', { karigar_id: k.user.id, category_id: ELEC, area_id: KPT, address: 'House 1', problem: 'Fan', offer: '400' }, c.token)).body.booking;
    clock.advance(0.01);
    await call('POST', `/api/bookings/${b.id}/messages`, { text: 'Please come soon' }, c.token);

    const u = await call('GET', '/api/me/updates?since=' + encodeURIComponent(since), undefined, k.token);
    assert.equal(u.body.waiting, 1);
    assert.deepEqual(u.body.items.map((x) => [x.kind, x.booking_no]), [['message', b.booking_no], ['step', b.booking_no]]);
    assert.equal(u.body.items[1].action, 'request');

    // The karigar's own steps are not news to the karigar, but they are to the customer.
    const cBase = (await call('GET', '/api/me/updates', undefined, c.token)).body.now;
    clock.advance(0.01);
    await call('POST', `/api/bookings/${b.id}/action`, { action: 'quote', amount: '600' }, k.token);
    const again = await call('GET', '/api/me/updates?since=' + encodeURIComponent(u.body.now), undefined, k.token);
    assert.deepEqual(again.body.items, []);
    assert.equal(again.body.waiting, 0);
    const cu = await call('GET', '/api/me/updates?since=' + encodeURIComponent(cBase), undefined, c.token);
    assert.equal(cu.body.waiting, 1);
    assert.deepEqual(cu.body.items.map((x) => [x.action, x.to_status, x.amount_minor]), [['quote', 'quoted', 60000]]);

    // Others' bookings never show.
    const k2 = await approved(adm, '03011111112');
    assert.deepEqual((await call('GET', '/api/me/updates?since=2026-01-01T00:00:00Z', undefined, k2.token)).body.items, []);
    assert.equal((await call('GET', '/api/me/updates?since=yesterday', undefined, k.token)).body.error, 'bad_since');
    assert.equal((await call('GET', '/api/me/updates')).status, 401);
    assert.equal((await call('GET', '/api/me/updates', undefined, adm)).status, 403);
  });
});

describe('share link and QR', () => {
  test('an approved karigar has a share page and a QR code; others do not', async () => {
    const adm = await admin();
    const k = await karigar('03011111111');
    assert.equal((await call('GET', `/k/${k.user.id}`)).status, 404, 'not before approval');
    await call('POST', `/api/admin/karigars/${k.user.id}`, { action: 'approve' }, adm);
    const p = await call('GET', `/k/${k.user.id}`);
    assert.equal(p.status, 200);
    assert.match(p.headers.get('content-type'), /text\/html/);
    assert.ok(p.headers.get('content-security-policy'));
    assert.match(p.body, /<meta property="og:title" content="Ali Electric Works · Zahi Karigar">/);
    assert.match(p.body, /Electrician/);
    assert.ok(p.body.includes(`href="/#/k/${k.user.id}"`));
    assert.doesNotMatch(p.body, /<script/);
    assert.doesNotMatch(p.body, /3011111111/, 'no phone number on the share page');
    const q = await call('GET', `/k/${k.user.id}/qr.svg`);
    assert.equal(q.status, 200);
    assert.equal(q.headers.get('content-type'), 'image/svg+xml');
    assert.match(q.body, /^<svg [^>]*viewBox="0 0 \d+ \d+"/);
    assert.match((await call('GET', `/k/${k.user.id}/qr.svg?download=1`)).headers.get('content-disposition'), /attachment/);
    assert.equal((await call('GET', '/k/%E0%A4%A')).status, 404);
    assert.equal((await call('GET', '/k/nobody')).status, 404);
  });

  test('names are escaped on the share page', async () => {
    const adm = await admin();
    const k = await approved(adm, '03011111111', { business_name: '<b>"Ali" & Sons</b>' });
    const p = await call('GET', `/k/${k.user.id}`);
    assert.ok(p.body.includes('&lt;b&gt;&quot;Ali&quot; &amp; Sons&lt;/b&gt;'));
    assert.ok(!p.body.includes('<b>"Ali"'));
  });

  test('the QR code holds the share link', async () => {
    const { qrSvg } = await import('../src/share.js');
    const a = qrSvg('https://karigar.zahi.pk/k/abc');
    const b = qrSvg('https://karigar.zahi.pk/k/abd');
    assert.notEqual(a, b);
    assert.equal(a, qrSvg('https://karigar.zahi.pk/k/abc'));
  });
});

describe('new areas', () => {
  test('a karigar asks for an area; the admin adds it and the karigar is put in it', async () => {
    const adm = await admin();
    const k = await approved(adm, '03011111111');
    const r = await call('POST', '/api/me/area-requests', { city: 'Khairpur Tamewali', name: 'Basti Nau', note: 'Many customers there' }, k.token);
    assert.equal(r.status, 201, JSON.stringify(r.body));
    assert.equal((await call('POST', '/api/me/area-requests', { city: 'Khairpur Tamewali', name: 'basti nau' }, k.token)).body.error, 'already_requested_area');
    assert.equal((await call('GET', '/api/admin/stats', undefined, adm)).body.area_requests_open, 1);
    const list = await call('GET', '/api/admin/area-requests', undefined, adm);
    assert.equal(list.body.area_requests.length, 1);
    assert.equal(list.body.area_requests[0].user_role, 'karigar');
    const add = await call('POST', `/api/admin/area-requests/${r.body.area_request.id}`, { action: 'add', name_ur: 'بستی نو' }, adm);
    assert.equal(add.status, 200, JSON.stringify(add.body));
    assert.ok((await call('GET', '/api/meta')).body.areas.some((a) => a.id === add.body.area_id && a.name_en === 'Basti Nau' && a.name_ur === 'بستی نو'));
    assert.ok((await call('GET', '/api/me', undefined, k.token)).body.user.profile.area_ids.includes(add.body.area_id));
    const mine = await call('GET', '/api/me/area-requests', undefined, k.token);
    assert.equal(mine.body.area_requests[0].status, 'added');
    assert.equal((await call('POST', `/api/admin/area-requests/${r.body.area_request.id}`, { action: 'dismiss' }, adm)).status, 409);
  });

  test('customers can ask too; limits, link and dismiss work', async () => {
    const adm = await admin();
    const c = await customer();
    const ids = [];
    for (const n of ['Area One', 'Area Two', 'Area Three']) ids.push((await call('POST', '/api/me/area-requests', { city: 'Khairpur Tamewali', name: n }, c.token)).body.area_request.id);
    assert.equal((await call('POST', '/api/me/area-requests', { city: 'Khairpur Tamewali', name: 'Area Four' }, c.token)).body.error, 'too_many_area_requests');
    assert.equal((await call('POST', '/api/me/area-requests', { city: 'K', name: 'x' }, c.token)).status, 400);
    assert.equal((await call('POST', `/api/admin/area-requests/${ids[0]}`, { action: 'add', name_en: 'Khairpur Tamewali (city)', city: 'Khairpur Tamewali' }, adm)).body.error, 'duplicate');
    assert.equal((await call('POST', `/api/admin/area-requests/${ids[0]}`, { action: 'link', area_id: KPT }, adm)).body.area_id, KPT);
    assert.equal((await call('POST', `/api/admin/area-requests/${ids[1]}`, { action: 'dismiss', note: 'Not yet' }, adm)).status, 200);
    assert.equal((await call('POST', `/api/admin/area-requests/${ids[2]}`, { action: 'fly' }, adm)).body.error, 'bad_action');
    const mine = (await call('GET', '/api/me/area-requests', undefined, c.token)).body.area_requests;
    assert.deepEqual(mine.map((x) => x.status).sort(), ['added', 'dismissed', 'open']);
    assert.equal((await call('GET', '/api/admin/area-requests?status=all', undefined, adm)).body.area_requests.length, 3);
    assert.equal((await call('POST', '/api/me/area-requests', { city: 'Khairpur Tamewali', name: 'Area Four' }, c.token)).status, 201, 'room again after two were handled');
    assert.equal((await call('GET', '/api/admin/area-requests', undefined, c.token)).status, 403);
  });
});

describe('fee plan and smart search', () => {
  const req = (k) => ({ karigar_id: k.user.id, category_id: ELEC, area_id: KPT, address: 'House 1', problem: 'Wiring', offer: '1000' });
  async function finishJob(k, c, amount) {
    const b = (await call('POST', '/api/bookings', req(k), c.token)).body.booking;
    await call('POST', `/api/bookings/${b.id}/action`, { action: 'accept' }, k.token);
    await call('POST', `/api/bookings/${b.id}/action`, { action: 'start' }, k.token);
    return (await call('POST', `/api/bookings/${b.id}/action`, { action: 'complete', amount }, k.token)).body.booking;
  }

  test('free first jobs, then a fixed amount per job; meta shows the plan', async () => {
    const adm = await admin();
    const k = await approved(adm, '03011111111');
    const c = await customer();
    assert.deepEqual((await call('GET', '/api/meta')).body.fees,
      { commission_mode: 'percent', commission_bp: 0, commission_fixed_minor: 0, free_jobs: 0 }, 'free until the owner chooses');
    assert.equal((await call('PUT', '/api/admin/settings', { commission_mode: 'monthly' }, adm)).body.error, 'bad_commission_mode');
    const s = await call('PUT', '/api/admin/settings', { commission_mode: 'fixed', commission_fixed: '100', free_jobs: 1 }, adm);
    assert.equal(s.status, 200, JSON.stringify(s.body));
    assert.equal(s.body.settings.commission_fixed_minor, '10000');
    assert.deepEqual((await call('GET', '/api/meta')).body.fees,
      { commission_mode: 'fixed', commission_bp: 0, commission_fixed_minor: 10000, free_jobs: 1 });
    assert.equal((await finishJob(k, c, '1000')).commission_minor, 0, 'first job is free');
    assert.equal((await finishJob(k, c, '1000')).commission_minor, 10000, 'then Rs 100');
    assert.equal((await finishJob(k, c, '50')).commission_minor, 5000, 'never more than the bill');
    await call('PUT', '/api/admin/settings', { commission_mode: 'percent', commission_bp: 1000 }, adm);
    assert.equal((await finishJob(k, c, '1000')).commission_minor, 10000, '10% of Rs 1,000');
  });

  test('search finds karigars by the name of their service, in English or Urdu', async () => {
    const adm = await admin();
    const k = await approved(adm, '03011111111', { bio: 'Kaam acha' });
    const en = await call('GET', '/api/karigars?q=electric');
    assert.ok(en.body.karigars.some((x) => x.id === k.user.id));
    const cat = (await call('GET', '/api/meta')).body.categories.find((x) => x.id === ELEC);
    const ur = await call('GET', '/api/karigars?q=' + encodeURIComponent(cat.name_ur));
    assert.ok(ur.body.karigars.some((x) => x.id === k.user.id));
    assert.equal((await call('GET', '/api/karigars?q=plumber')).body.karigars.length, 0);
  });
});
