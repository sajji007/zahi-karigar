// Customer app: find a karigar by service and area, agree a rate, book.
import { h, t, nm, money, stars, store, makeApi, applyLang, langToggle, router, busy, toast, field, input, textarea, select,
  formData, bookingView, bookingRow, registerSW, setTitle, startAlerts, alertsCard, areaRequestCard } from './common.js';

const api = makeApi('customer');
const root = document.getElementById('app');
let META = null;
const loggedIn = () => !!store.token('customer');

async function meta() {
  if (!META) META = await api('GET', '/meta');
  return META;
}

function shell(...content) {
  root.replaceChildren(
    h('header.top',
      h('a.brand', { href: '#/' }, h('img', { src: '/icon.svg', alt: '' }), t('Zahi Karigar')),
      h('nav',
        loggedIn() ? h('a', { href: '#/my' }, t('My requests')) : h('a', { href: '#/login' }, t('Log in')),
        loggedIn() ? h('a', { href: '#/account' }, t('Account')) : null,
        langToggle(render)),
    ),
    h('main', content),
    h('footer', h('a', { href: '/karigar' }, t('Are you a karigar? Join here')), ' · ', 'Zahi Tech'),
  );
  window.scrollTo(0, 0);
}

const loading = () => shell(h('p.muted.center', t('Loading...')));
const failed = (e) => shell(h('div.card', h('p.warn', e.message), h('button', { onclick: render }, t('Try again'))));

function areaSelect(m, value) {
  return select('area', [['', t('All areas')], ...m.areas.map((a) => [a.id, nm(a) + (a.city && !nm(a).includes(a.city) ? ' (' + a.city + ')' : '')])], value || localStorage.getItem('zk_area') || '');
}

async function home() {
  const m = await meta();
  const area = areaSelect(m);
  const q = input('q', { type: 'search', placeholder: t('Search by name or work, e.g. UPS') });
  const go = (cat) => {
    localStorage.setItem('zk_area', area.value);
    const p = new URLSearchParams();
    if (cat) p.set('cat', cat);
    if (area.value) p.set('area', area.value);
    if (q.value.trim()) p.set('q', q.value.trim());
    location.hash = '#/list?' + p;
  };
  shell(
    h('section.hero', h('h1', t('Find a trusted karigar near you')), h('p', t('Electrician, plumber, AC, solar and more. Agree the rate first, then book.'))),
    h('div.card', field(t('Your area'), area, h('a', { href: '#/area' }, t('My area is not in the list'))), h('form.row', { onsubmit: (e) => { e.preventDefault(); go(''); } }, q, h('button.primary', t('Search')))),
    h('h2', t('Choose a service')),
    h('div.grid', m.categories.map((c) => h('button.tile', { onclick: () => go(c.id) }, nm(c)))),
  );
}

function karigarCard(k, m) {
  const cats = k.categories.map((id) => m.categories.find((c) => c.id === id)).filter(Boolean).map((c) => nm(c)).join('، ');
  return h('a.card.item', { href: '#/k/' + k.id },
    h('div.between', h('b', k.business_name || k.name), k.verified ? h('span.badge.ok', '✓ ' + t('Verified')) : null),
    k.business_name ? h('div.muted', k.name) : null,
    h('div', cats),
    h('div.between', h('span', stars(k.rating), k.rating_count ? ` (${k.rating_count})` : ''),
      h('span', t('{n} jobs', { n: k.jobs_done }))),
    h('small', t('Visit fee') + ': ' + (k.visit_fee_minor ? money(k.visit_fee_minor) : t('Ask'))),
  );
}

async function list(qs) {
  const m = await meta();
  const p = new URLSearchParams();
  if (qs.get('cat')) p.set('category', qs.get('cat'));
  if (qs.get('area')) p.set('area', qs.get('area'));
  if (qs.get('q')) p.set('q', qs.get('q'));
  p.set('page', qs.get('page') || '1');
  const r = await api('GET', '/karigars?' + p);
  const cat = m.categories.find((c) => c.id === qs.get('cat'));
  const area = m.areas.find((a) => a.id === qs.get('area'));
  const next = new URLSearchParams(qs); next.set('page', String(r.page + 1));
  shell(
    h('a.back', { href: '#/' }, '‹ ' + t('Back')),
    h('h1', cat ? nm(cat) : t('Karigars')), area ? h('p.muted', nm(area)) : null,
    r.karigars.length ? r.karigars.map((k) => karigarCard(k, m))
      : h('div.card', h('p', t('No karigar found yet for this service and area.')),
        m.support_whatsapp ? h('a.button', { href: 'https://wa.me/' + m.support_whatsapp.replace('+', ''), target: '_blank', rel: 'noopener' }, t('Ask Zahi Karigar on WhatsApp')) : null),
    r.more ? h('a.button', { href: '#/list?' + next }, t('More')) : null,
  );
}

async function profile(qs, id) {
  const m = await meta();
  const { karigar: k, reviews } = await api('GET', '/karigars/' + id);
  shell(
    h('a.back', { href: '#/', onclick: (e) => { if (history.length > 1) { e.preventDefault(); history.back(); } } }, '‹ ' + t('Back')),
    h('div.card',
      h('div.between', h('h1', k.business_name || k.name), k.verified ? h('span.badge.ok', '✓ ' + t('Verified')) : null),
      k.business_name ? h('p', k.name) : null,
      h('p', stars(k.rating), k.rating_count ? ` (${k.rating_count} ${t('ratings')})` : ''),
      h('p', t('{n} jobs done on Zahi Karigar', { n: k.jobs_done }), ' · ', t('{n} years experience', { n: k.experience_years })),
      h('p', t('Visit fee') + ': ' + (k.visit_fee_minor ? money(k.visit_fee_minor) : t('Ask'))),
      k.bio ? h('p', k.bio) : null,
      h('p', h('span.muted', t('Services') + ': '), k.categories.map((cid) => m.categories.find((c) => c.id === cid)).filter(Boolean).map((c) => nm(c)).join('، ')),
      h('p', h('span.muted', t('Areas') + ': '), k.areas.map((aid) => m.areas.find((a) => a.id === aid)).filter(Boolean).map((a) => nm(a)).join('، ')),
      h('a.button.primary.big', { href: '#/book/' + k.id }, t('Request this karigar')),
    ),
    h('h2', t('Reviews')),
    reviews.length ? reviews.map((r) => h('div.card', h('div.between', h('b', r.customer_name), h('span', '★'.repeat(r.stars))), r.comment ? h('p', r.comment) : null))
      : h('p.muted', t('No reviews yet.')),
  );
}

async function book(qs, id) {
  if (!loggedIn()) { location.hash = '#/login?next=' + encodeURIComponent('#/book/' + id); return; }
  const m = await meta();
  const { karigar: k } = await api('GET', '/karigars/' + id);
  const cats = m.categories.filter((c) => k.categories.includes(c.id));
  const areas = m.areas.filter((a) => k.areas.includes(a.id));
  const savedArea = localStorage.getItem('zk_area');
  const form = h('form.card',
    { onsubmit: async (e) => {
      e.preventDefault();
      const d = formData(e.target);
      await busy(e.submitter, async () => {
        const r = await api('POST', '/bookings', { karigar_id: k.id, category_id: d.category, area_id: d.area, address: d.address, problem: d.problem, preferred_time: d.preferred_time, offer: d.offer || undefined });
        toast(t('Request sent. The karigar will reply with a rate.'));
        location.hash = '#/b/' + r.booking.id;
      });
    } },
    h('h1', t('Request {name}', { name: k.business_name || k.name })),
    field(t('Service'), select('category', cats.map((c) => [c.id, nm(c)]), cats[0]?.id)),
    field(t('Area'), select('area', areas.map((a) => [a.id, nm(a)]), areas.some((a) => a.id === savedArea) ? savedArea : areas[0]?.id)),
    field(t('What is the problem?'), textarea('problem', { required: true, maxlength: '1000', placeholder: t('e.g. Ceiling fan not working, makes noise') })),
    field(t('Full address'), textarea('address', { required: true, maxlength: '300', placeholder: t('House, street, mohalla, nearby landmark') })),
    field(t('When should the karigar come?'), input('preferred_time', { maxlength: '80', placeholder: t('e.g. Today after Asr') })),
    field(t('Your offer in rupees (optional)'), input('offer', { type: 'number', min: '1', step: '1', inputmode: 'numeric' }),
      t('The karigar can accept your offer or send his own rate. Nothing is final until you both agree.')),
    h('button.primary.big', { type: 'submit' }, t('Send request')),
  );
  shell(h('a.back', { href: '#/k/' + k.id }, '‹ ' + t('Back')), form);
}

function authForm(mode, qs) {
  const next = qs.get('next') || '#/my';
  const reg = mode === 'register';
  const form = h('form.card', { onsubmit: async (e) => {
    e.preventDefault();
    const d = formData(e.target);
    await busy(e.submitter, async () => {
      if (reg && d.password !== d.password2) throw new Error(t('The two passwords are not the same'));
      const r = await api('POST', reg ? '/auth/register' : '/auth/login', { role: 'customer', name: d.name, phone: d.phone, password: d.password });
      store.setToken('customer', r.token);
      location.hash = next;
    });
  } },
    h('h1', reg ? t('Create your account') : t('Log in')),
    reg ? field(t('Your name'), input('name', { required: true, maxlength: '60', autocomplete: 'name' })) : null,
    field(t('Mobile number'), input('phone', { required: true, type: 'tel', inputmode: 'tel', placeholder: '03001234567', autocomplete: 'tel' })),
    field(t('Password'), input('password', { required: true, type: 'password', minlength: '8', autocomplete: reg ? 'new-password' : 'current-password' }),
      reg ? t('At least 8 letters or numbers') : null),
    reg ? field(t('Password again'), input('password2', { required: true, type: 'password', minlength: '8', autocomplete: 'new-password' })) : null,
    h('button.primary.big', { type: 'submit' }, reg ? t('Create account') : t('Log in')),
    h('p.center', reg ? h('a', { href: '#/login?next=' + encodeURIComponent(next) }, t('I already have an account'))
      : h('a', { href: '#/register?next=' + encodeURIComponent(next) }, t('New here? Create an account'))),
  );
  shell(form);
}

async function my(qs) {
  if (!loggedIn()) { location.hash = '#/login?next=%23%2Fmy'; return; }
  const filter = qs.get('f') || 'open';
  const r = await api('GET', '/bookings?filter=' + filter);
  shell(
    h('h1', t('My requests')),
    alertsCard('Turn on alerts when a karigar answers'),
    h('div.tabs', [['open', t('Open')], ['closed', t('Finished')]].map(([f, l]) => h('a' + (f === filter ? '.on' : ''), { href: '#/my?f=' + f }, l))),
    r.bookings.length ? r.bookings.map((b) => bookingRow(b, '#/b/' + b.id, 'customer')) : h('p.muted', t('Nothing here yet.')),
    h('a.button', { href: '#/' }, t('Find a karigar')),
  );
}

async function bookingPage(qs, id) {
  if (!loggedIn()) { location.hash = '#/login?next=' + encodeURIComponent('#/b/' + id); return; }
  const { booking } = await api('GET', '/bookings/' + id);
  shell(h('a.back', { href: '#/my' }, '‹ ' + t('My requests')), bookingView(booking, 'customer', api, render));
}

async function areaAsk() {
  if (!loggedIn()) { location.hash = '#/login?next=' + encodeURIComponent('#/area'); return; }
  shell(h('a.back', { href: '#/' }, '‹ ' + t('Home')), await areaRequestCard(api, 'Khairpur Tamewali'));
}

async function account() {
  if (!loggedIn()) { location.hash = '#/login'; return; }
  const { user } = await api('GET', '/me');
  const pw = h('form.card', { onsubmit: async (e) => {
    e.preventDefault();
    const d = formData(e.target);
    await busy(e.submitter, async () => {
      await api('POST', '/me/password', { old_password: d.old, new_password: d.new });
      toast(t('Password changed'));
      e.target.reset();
    });
  } }, h('h2', t('Change password')),
  field(t('Current password'), input('old', { type: 'password', required: true, autocomplete: 'current-password' })),
  field(t('New password'), input('new', { type: 'password', required: true, minlength: '8', autocomplete: 'new-password' })),
  h('button', { type: 'submit' }, t('Save')));
  shell(
    h('div.card', h('h1', user.name), h('p', user.phone)),
    pw,
    h('button.danger', { onclick: async (e) => busy(e.currentTarget, async () => {
      await api('POST', '/auth/logout', {}).catch(() => {});
      store.setToken('customer', null);
      location.hash = '#/';
    }) }, t('Log out')),
  );
}

const run = router([
  [/^#\/list$/, list],
  [/^#\/k\/([\w-]+)$/, profile],
  [/^#\/book\/([\w-]+)$/, book],
  [/^#\/login$/, (q) => authForm('login', q)],
  [/^#\/register$/, (q) => authForm('register', q)],
  [/^#\/my$/, my],
  [/^#\/b\/([\w-]+)$/, bookingPage],
  [/^#\/account$/, account],
  [/^#\/area$/, areaAsk],
], home);

async function render() {
  applyLang();
  setTitle(t('Zahi Karigar'));
  loading();
  try { await run(); } catch (e) {
    if (e.status === 401) { location.hash = '#/login'; return; }
    failed(e);
  }
}
window.onhashchange = render;
render();
registerSW();
// A karigar answered or wrote: redraw My requests, or tell the customer on other pages.
startAlerts('customer', api, (it) => '/#/b/' + it.booking_id, () => {
  if ((location.hash || '').startsWith('#/my')) render();
  else if (loggedIn()) toast(t('New update on your requests'));
});
