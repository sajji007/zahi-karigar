// Drives the three web pages in a simulated browser (jsdom) against the real Worker code.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { JSDOM } from 'jsdom';
import worker from '../src/index.js';
import { makeEnv, ROOT } from './d1-shim.js';

const env = makeEnv();
const BASE = 'https://karigar.zahi.pk';
let n = 0;

async function api(method, path, body, token) {
  const headers = { 'content-type': 'application/json' };
  if (token) headers.authorization = 'Bearer ' + token;
  const r = await worker.fetch(new Request(BASE + '/api' + path, { method, headers, body: body ? JSON.stringify(body) : undefined }), env);
  return r.json();
}

/** Opens a page module in a fresh simulated browser window. */
async function open(page, hash, { lang = 'en', tokens = {} } = {}) {
  const html = readFileSync(join(ROOT, 'public', page + '.html'), 'utf8').replace(/<script[^>]*><\/script>/, '');
  const dom = new JSDOM(html, { url: BASE + '/' + (page === 'index' ? '' : page) + hash });
  const w = dom.window;
  w.localStorage.setItem('zk_lang', lang);
  for (const [k, v] of Object.entries(tokens)) w.localStorage.setItem('zk_token_' + k, v);
  w.scrollTo = () => {};
  w.confirm = () => true;
  w.prompt = () => 'Test reason';
  Object.assign(globalThis, {
    window: w, document: w.document, location: w.location, history: w.history, localStorage: w.localStorage,
    Node: w.Node, FormData: w.FormData, prompt: w.prompt, confirm: w.confirm,
    fetch: (url, opts = {}) => worker.fetch(new Request(BASE + url, opts), env),
  });
  const js = { index: 'app', karigar: 'karigar', admin: 'admin' }[page];
  await import(`../public/${js}.js?run=${++n}`);
  return w;
}

async function waitFor(w, text, ms = 4000) {
  const end = Date.now() + ms;
  while (Date.now() < end) {
    if (w.document.body.textContent.includes(text)) return;
    await new Promise((r) => setTimeout(r, 20));
  }
  assert.fail(`"${text}" did not appear. Page shows: ${w.document.body.textContent.slice(0, 400)}`);
}

const byText = (w, sel, text) => {
  const el = [...w.document.querySelectorAll(sel)].find((e) => e.textContent.includes(text));
  assert.ok(el, `no ${sel} with "${text}"`);
  return el;
};
const go = async (w, hash) => { w.location.hash = hash; await new Promise((r) => setTimeout(r, 30)); };
const fill = (form, values) => { for (const [k, v] of Object.entries(values)) form.querySelector(`[name="${k}"]`).value = v; };
const submit = async (form) => { form.requestSubmit(form.querySelector('button[type=submit]')); await new Promise((r) => setTimeout(r, 50)); };

test('customer finds a karigar, registers, books; karigar accepts; admin sees it', async () => {
  await api('POST', '/admin/bootstrap', { setup_key: 'test-setup-key-123456', name: 'Sajjad', phone: '03000000001', password: 'admin-pass-123' });
  const adminTok = (await api('POST', '/auth/login', { role: 'admin', phone: '03000000001', password: 'admin-pass-123' })).token;
  const k = await api('POST', '/auth/register', { role: 'karigar', name: 'Ali', phone: '03011111111', password: 'karigar-pass-1', business_name: 'Ali Electric Works',
    category_ids: ['cat-electrician'], area_ids: ['area-kpt-city'], experience_years: 8, visit_fee: 300 });

  // Admin approves the karigar from the panel.
  let w = await open('admin', '#/karigars?status=pending', { tokens: { admin: adminTok } });
  await waitFor(w, 'Ali Electric Works');
  byText(w, 'button', 'Approve').click();
  await waitFor(w, 'Nothing here.');

  // Customer: home → Electrician → karigar profile.
  w = await open('index', '#/');
  await waitFor(w, 'Choose a service');
  byText(w, 'button.tile', 'Electrician').click();
  await waitFor(w, 'Ali Electric Works');
  assert.match(w.location.hash, /cat=cat-electrician/);
  await go(w, byText(w, 'a.card', 'Ali Electric Works').getAttribute('href'));
  await waitFor(w, 'Request this karigar');
  assert.ok(w.document.body.textContent.includes('Rs 300'));

  // Booking needs an account: register on the way.
  await go(w, byText(w, 'a', 'Request this karigar').getAttribute('href'));
  await waitFor(w, 'New here? Create an account');
  await go(w, byText(w, 'a', 'New here? Create an account').getAttribute('href'));
  await waitFor(w, 'Create your account');
  const reg = w.document.querySelector('form');
  fill(reg, { name: 'Ahmed Khan', phone: '03022222222', password: 'customer-pass-1', password2: 'customer-pass-1' });
  await submit(reg);
  await waitFor(w, 'What is the problem?');
  const bf = w.document.querySelector('form');
  fill(bf, { problem: 'Fan not working', address: 'House 12, Main Bazar', preferred_time: 'Today after Asr', offer: '500' });
  await submit(bf);
  await waitFor(w, 'Waiting for karigar');
  await waitFor(w, 'Phone numbers are shared after you both agree on the rate.');
  const bookingId = w.location.hash.split('/').pop();

  // Karigar: sees the request and accepts the offer.
  const ktok = (await api('POST', '/auth/login', { role: 'karigar', phone: '03011111111', password: 'karigar-pass-1' })).token;
  w = await open('karigar', '#/', { tokens: { karigar: ktok } });
  await waitFor(w, 'Ahmed Khan');
  await go(w, '#/b/' + bookingId);
  await waitFor(w, 'Accept Rs 500');
  byText(w, 'button', 'Accept Rs 500').click();
  await waitFor(w, 'Rate agreed');
  await waitFor(w, 'Call 03022222222');

  // Customer now sees the karigar's number and can message.
  const ctok = (await api('POST', '/auth/login', { role: 'customer', phone: '03022222222', password: 'customer-pass-1' })).token;
  w = await open('index', '#/b/' + bookingId, { tokens: { customer: ctok } });
  await waitFor(w, 'Call 03011111111');
  w.document.querySelector('textarea[placeholder="Write a message"]').value = 'Please bring a capacitor';
  byText(w, 'button', 'Send').click();
  await waitFor(w, 'Please bring a capacitor');

  // Karigar completes; customer rates.
  await api('POST', `/bookings/${bookingId}/action`, { action: 'complete' }, ktok);
  w = await open('index', '#/b/' + bookingId, { tokens: { customer: ctok } });
  await waitFor(w, 'Rate this karigar');
  byText(w, 'button', 'Submit rating').click();
  await waitFor(w, 'Your rating');

  // Admin overview counts the completed booking.
  w = await open('admin', '#/overview', { tokens: { admin: adminTok } });
  await waitFor(w, 'Completed bookings');
  await go(w, '#/bookings');
  await waitFor(w, 'ZK-');
  await go(w, '#/booking/' + bookingId);
  await waitFor(w, 'Please bring a capacitor');
});

test('pages show in Urdu, right to left, by default', async () => {
  const w = await open('index', '#/', { lang: 'ur' });
  await waitFor(w, 'خدمت چنیں');
  assert.equal(w.document.documentElement.dir, 'rtl');
  await waitFor(w, 'الیکٹریشن');
  const kw = await open('karigar', '#/register', { lang: 'ur' });
  await waitFor(kw, 'زاہی کاریگر میں شامل ہوں');
});

test('karigar registers from the portal and sees the waiting-for-approval note', async () => {
  const w = await open('karigar', '#/register');
  await waitFor(w, 'Join Zahi Karigar');
  const f = w.document.querySelector('form');
  fill(f, { name: 'Bilal Plumber', phone: '03044444444', password: 'plumber-pass-1', password2: 'plumber-pass-1', visit_fee: '200', experience_years: '5' });
  f.querySelector('input[name=cats][value="cat-plumber"]').checked = true;
  f.querySelector('input[name=areas][value="area-kpt-city"]').checked = true;
  await submit(f);
  await waitFor(w, 'Your profile is waiting for approval');
});

test('customer sees a clear message when nobody is found', async () => {
  const w = await open('index', '#/list?cat=cat-welder');
  await waitFor(w, 'No karigar found yet for this service and area.');
});

test('approved karigar shares a link and QR code, and asks for a new area; admin adds it', async () => {
  const adminTok = (await api('POST', '/auth/login', { role: 'admin', phone: '03000000001', password: 'admin-pass-123' })).token;
  const k = await api('POST', '/auth/register', { role: 'karigar', name: 'Zafar', phone: '03055555555', password: 'karigar-pass-5', business_name: 'Zafar AC Service',
    category_ids: ['cat-ac-technician'], area_ids: ['area-kpt-city'] });
  let w = await open('karigar', '#/', { tokens: { karigar: k.token } });
  await waitFor(w, 'Your profile is waiting for approval');
  assert.ok(!w.document.body.textContent.includes('Share my profile'), 'no share link before approval');
  assert.ok(w.document.body.textContent.includes('This browser cannot show alerts'));

  await api('POST', `/admin/karigars/${k.user.id}`, { action: 'approve' }, adminTok);
  w = await open('karigar', '#/', { tokens: { karigar: k.token } });
  await waitFor(w, 'Share my profile');
  const link = BASE + '/k/' + k.user.id;
  assert.ok(w.document.body.textContent.includes(link));
  const wa = byText(w, 'a', 'Share on WhatsApp').getAttribute('href');
  assert.ok(wa.startsWith('https://wa.me/?text='));
  assert.ok(decodeURIComponent(wa).includes(link) && decodeURIComponent(wa).includes('Zafar AC Service'));
  assert.equal(w.document.querySelector('img.qr').getAttribute('src'), '/k/' + k.user.id + '/qr.svg');
  const page = await worker.fetch(new Request(link), env);
  assert.equal(page.status, 200);
  assert.match(await page.text(), /Zafar AC Service/);

  await go(w, '#/profile');
  await waitFor(w, 'My area is not in the list');
  const f = [...w.document.querySelectorAll('form')].find((x) => x.querySelector('[name=city]'));
  fill(f, { name: 'Basti Malik', note: 'Near the canal' });
  await submit(f);
  await waitFor(w, 'Areas I asked for');
  await waitFor(w, 'Basti Malik');

  w = await open('admin', '#/area-requests', { tokens: { admin: adminTok } });
  await waitFor(w, 'Basti Malik · Khairpur Tamewali');
  byText(w, 'button', 'Add as new area').click();
  await waitFor(w, 'No area requests.');
  const me = await api('GET', '/me', undefined, k.token);
  const meta = await api('GET', '/meta');
  const added = meta.areas.find((a) => a.name_en === 'Basti Malik');
  assert.ok(added && me.user.profile.area_ids.includes(added.id));
});

test('customer can ask for an area from the home page', async () => {
  const c = await api('POST', '/auth/register', { role: 'customer', name: 'Rafiq', phone: '03066666666', password: 'customer-pass-6' });
  const w = await open('index', '#/', { tokens: { customer: c.token } });
  await waitFor(w, 'My area is not in the list');
  await go(w, '#/area');
  await waitFor(w, 'Tell us the name of your mohalla or village.');
  const f = w.document.querySelector('main form');
  fill(f, { name: 'Chak 12' });
  await submit(f);
  await waitFor(w, 'Chak 12');
  await go(w, '#/my');
  await waitFor(w, 'This browser cannot show alerts');
});
