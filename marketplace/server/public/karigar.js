// Karigar portal: register, get approved, answer requests, agree rates.
import { h, t, nm, money, feeText, stars, store, makeApi, applyLang, langToggle, router, busy, toast, field, input, textarea,
  formData, bookingView, bookingRow, registerSW, setTitle, startAlerts, alertsCard, areaRequestCard } from './common.js';

const api = makeApi('karigar');
const root = document.getElementById('app');
let META = null;
const loggedIn = () => !!store.token('karigar');
const meta = async () => (META ||= await api('GET', '/meta'));

function shell(...content) {
  root.replaceChildren(
    h('header.top.karigar',
      h('a.brand', { href: '#/' }, h('img', { src: '/icon.svg', alt: '' }), t('Zahi Karigar for karigars')),
      h('nav', loggedIn() ? h('a', { href: '#/profile' }, t('My profile')) : null, langToggle(render))),
    h('main', content),
    h('footer', h('a', { href: '/' }, t('Customer app')), ' · ', 'Zahi Tech'),
  );
  window.scrollTo(0, 0);
}

function checks(name, items, chosen, max) {
  const box = h('div.checks', items.map(([v, l]) => h('label.check', h('input', { type: 'checkbox', name, value: v, checked: chosen.includes(v) ? 'checked' : null }), l)));
  box.addEventListener('change', (e) => {
    const on = box.querySelectorAll('input:checked');
    if (on.length > max) { e.target.checked = false; toast(t('You can choose up to {n}', { n: max }), true); }
  });
  return box;
}
const checked = (form, name) => [...form.querySelectorAll(`input[name="${name}"]:checked`)].map((x) => x.value);

function profileFields(m, p = {}) {
  return [
    field(t('Shop or business name (optional)'), input('business_name', { maxlength: '80', value: p.business_name || '' })),
    field(t('Services you offer (up to 5)'), checks('cats', m.categories.map((c) => [c.id, nm(c)]), p.category_ids || [], 5)),
    field(t('Areas where you work'), checks('areas', m.areas.map((a) => [a.id, nm(a)]), p.area_ids || [], 20)),
    field(t('Years of experience'), input('experience_years', { type: 'number', min: '0', max: '70', value: p.experience_years ?? 0 })),
    field(t('Visit / checking fee in rupees'), input('visit_fee', { type: 'number', min: '0', step: '1', value: p.visit_fee_minor != null ? p.visit_fee_minor / 100 : '' })),
    field(t('About your work'), textarea('bio', { maxlength: '600', value: p.bio || '', placeholder: t('e.g. House wiring, UPS and solar fitting, 10 years in KPT') })),
    field(t('WhatsApp number (if different)'), input('whatsapp', { type: 'tel', placeholder: '03001234567', value: p.whatsapp ? '0' + p.whatsapp.slice(3) : '' })),
  ];
}
const profileBody = (form, d) => ({
  business_name: d.business_name, bio: d.bio, whatsapp: d.whatsapp || null, experience_years: d.experience_years || 0,
  visit_fee: d.visit_fee || 0, category_ids: checked(form, 'cats'), area_ids: checked(form, 'areas'),
});

async function registerPage() {
  const m = await meta();
  const form = h('form.card', { onsubmit: async (e) => {
    e.preventDefault();
    const d = formData(e.target);
    await busy(e.submitter, async () => {
      if (d.password !== d.password2) throw new Error(t('The two passwords are not the same'));
      const r = await api('POST', '/auth/register', { role: 'karigar', name: d.name, phone: d.phone, password: d.password, ...profileBody(e.target, d) });
      store.setToken('karigar', r.token);
      location.hash = '#/';
    });
  } },
  h('h1', t('Join Zahi Karigar')),
  h('p', t('Customers in your area will find you and send you work. Zahi Karigar checks every karigar before showing them to customers.')),
  field(t('Your name'), input('name', { required: true, maxlength: '60' })),
  field(t('Mobile number'), input('phone', { required: true, type: 'tel', placeholder: '03001234567' })),
  ...profileFields(m),
  field(t('Password'), input('password', { required: true, type: 'password', minlength: '8', autocomplete: 'new-password' }), t('At least 8 letters or numbers')),
  field(t('Password again'), input('password2', { required: true, type: 'password', minlength: '8', autocomplete: 'new-password' })),
  h('button.primary.big', { type: 'submit' }, t('Register')),
  h('p.center', h('a', { href: '#/login' }, t('I already have an account'))));
  shell(form);
}

function loginPage() {
  shell(h('form.card', { onsubmit: async (e) => {
    e.preventDefault();
    const d = formData(e.target);
    await busy(e.submitter, async () => {
      const r = await api('POST', '/auth/login', { role: 'karigar', phone: d.phone, password: d.password });
      store.setToken('karigar', r.token);
      location.hash = '#/';
    });
  } },
  h('h1', t('Karigar log in')),
  field(t('Mobile number'), input('phone', { required: true, type: 'tel', placeholder: '03001234567' })),
  field(t('Password'), input('password', { required: true, type: 'password', autocomplete: 'current-password' })),
  h('button.primary.big', { type: 'submit' }, t('Log in')),
  h('p.center', h('a', { href: '#/register' }, t('New karigar? Register here')))));
}

const STATUS_TEXT = {
  pending: 'Your profile is waiting for approval. The Zahi Karigar team will call you to check your details.',
  rejected: 'Your profile was not approved.',
  suspended: 'Your profile is paused and customers cannot see it.',
};

async function dashboard(qs) {
  if (!loggedIn()) { location.hash = '#/login'; return; }
  const { user } = await api('GET', '/me');
  const p = user.profile;
  const filter = qs.get('f') || 'new';
  const r = await api('GET', '/bookings?filter=' + filter);
  const avail = h('input', { type: 'checkbox', checked: p.available ? 'checked' : null, onchange: async (e) => {
    await busy(null, async () => { await api('PATCH', '/me', { available: e.target.checked }); toast(e.target.checked ? t('Customers can send you requests') : t('You will not get new requests')); });
  } });
  shell(
    p.status !== 'approved' ? h('div.card.notice', h('p', t(STATUS_TEXT[p.status])), p.admin_note ? h('p', t('Note from Zahi Karigar') + ': ' + p.admin_note) : null) : null,
    h('div.card',
      h('div.between', h('h1', p.business_name || user.name), p.verified ? h('span.badge.ok', '✓ ' + t('Verified')) : null),
      h('p', stars(p.rating), ' · ', t('{n} jobs', { n: p.jobs_done })),
      h('label.switch', avail, ' ', t('Taking new work')),
      h('p.muted', feeText((await meta()).fees)),
      p.commission_due_minor > 0 ? h('p.warn', t('Commission due to Zahi Karigar') + ': ' + money(p.commission_due_minor)) : null,
      alertsCard('Turn on alerts for new requests'),
    ),
    p.status === 'approved' ? shareCard(user) : null,
    h('div.tabs', [['new', t('New')], ['open', t('Open')], ['closed', t('Finished')]].map(([f, l]) => h('a' + (f === filter ? '.on' : ''), { href: '#/?f=' + f }, l))),
    r.bookings.length ? r.bookings.map((b) => bookingRow(b, '#/b/' + b.id, 'karigar')) : h('p.muted', t('No requests here.')),
    h('button', { onclick: render }, t('Refresh')),
  );
}

/** Link and QR code that bring customers straight to this karigar's profile. */
function shareCard(user) {
  const link = location.origin + '/k/' + user.id;
  const name = user.profile.business_name || user.name;
  const msg = name + ' · ' + t('Find me on Zahi Karigar and send me work') + ': ' + link;
  const qr = '/k/' + encodeURIComponent(user.id) + '/qr.svg';
  return h('div.card.share-card',
    h('h2', t('Share my profile')),
    h('p.muted', t('Send this link to customers on WhatsApp, or print the QR code for your shop.')),
    h('p.link', h('a', { href: link, target: '_blank', rel: 'noopener' }, link)),
    h('div.row',
      h('button', { type: 'button', onclick: async () => {
        try { await navigator.clipboard.writeText(link); toast(t('Link copied')); } catch { toast(link); }
      } }, t('Copy link')),
      h('a.button.primary', { href: 'https://wa.me/?text=' + encodeURIComponent(msg), target: '_blank', rel: 'noopener' }, t('Share on WhatsApp')),
      h('a.button', { href: qr + '?download=1', download: 'zahi-karigar-qr.svg' }, t('Download QR code'))),
    h('img.qr', { src: qr, alt: t('QR code'), width: '200', height: '200' }));
}

async function bookingPage(qs, id) {
  if (!loggedIn()) { location.hash = '#/login'; return; }
  const { booking } = await api('GET', '/bookings/' + id);
  shell(h('a.back', { href: '#/' }, '‹ ' + t('Requests')), bookingView(booking, 'karigar', api, render));
}

async function profilePage() {
  if (!loggedIn()) { location.hash = '#/login'; return; }
  const m = await meta();
  const { user } = await api('GET', '/me');
  const form = h('form.card', { onsubmit: async (e) => {
    e.preventDefault();
    const d = formData(e.target);
    await busy(e.submitter, async () => {
      await api('PATCH', '/me', { name: d.name, ...profileBody(e.target, d) });
      toast(t('Saved'));
    });
  } },
  h('h1', t('My profile')), h('p', user.phone),
  field(t('Your name'), input('name', { required: true, maxlength: '60', value: user.name })),
  ...profileFields(m, user.profile),
  h('button.primary', { type: 'submit' }, t('Save')));
  const areaAsk = await areaRequestCard(api, 'Khairpur Tamewali');
  const pw = h('form.card', { onsubmit: async (e) => {
    e.preventDefault();
    const d = formData(e.target);
    await busy(e.submitter, async () => { await api('POST', '/me/password', { old_password: d.old, new_password: d.new }); toast(t('Password changed')); e.target.reset(); });
  } }, h('h2', t('Change password')),
  field(t('Current password'), input('old', { type: 'password', required: true })),
  field(t('New password'), input('new', { type: 'password', required: true, minlength: '8' })),
  h('button', { type: 'submit' }, t('Save')));
  shell(h('a.back', { href: '#/' }, '‹ ' + t('Requests')), form, areaAsk, pw,
    h('button.danger', { onclick: async (e) => busy(e.currentTarget, async () => {
      await api('POST', '/auth/logout', {}).catch(() => {});
      store.setToken('karigar', null);
      location.hash = '#/login';
    }) }, t('Log out')));
}

const run = router([
  [/^#\/register$/, registerPage],
  [/^#\/login$/, loginPage],
  [/^#\/b\/([\w-]+)$/, bookingPage],
  [/^#\/profile$/, profilePage],
], dashboard);

async function render() {
  applyLang();
  setTitle(t('Zahi Karigar for karigars'));
  shell(h('p.muted.center', t('Loading...')));
  try { await run(); } catch (e) {
    if (e.status === 401) { location.hash = '#/login'; return; }
    shell(h('div.card', h('p.warn', e.message), h('button', { onclick: render }, t('Try again'))));
  }
}
window.onhashchange = render;
render();
registerSW();
// New requests and messages: redraw the list, or tell the karigar on other pages.
startAlerts('karigar', api, (it) => '/karigar#/b/' + it.booking_id, () => {
  const hash = location.hash || '#/';
  if (hash === '#/' || hash.startsWith('#/?')) render();
  else toast(t('New update on your requests'));
});
