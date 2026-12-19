// Admin panel for Zahi Tech: approve karigars, handle complaints, commission, lists and settings.
import { h, t, nm, money, feeText, when, stars, store, makeApi, applyLang, langToggle, router, busy, toast, field, input, select,
  formData, statusBadge, STATUS, localPhone, waLink } from './common.js';

const api = makeApi('admin');
const root = document.getElementById('app');
let META = null;

const TABS = [
  ['overview', 'Overview'], ['karigars', 'Karigars'], ['bookings', 'Bookings'], ['complaints', 'Complaints'],
  ['customers', 'Customers'], ['dues', 'Commission'], ['lists', 'Services and areas'], ['area-requests', 'Area requests'], ['settings', 'Settings'], ['log', 'Activity log'],
];

function shell(active, ...content) {
  root.replaceChildren(
    h('header.top.admin', h('a.brand', { href: '#/' }, h('img', { src: '/icon.svg', alt: '' }), t('Zahi Karigar admin')),
      h('nav', langToggle(render), store.token('admin') ? h('button.link', { onclick: logout }, t('Log out')) : null)),
    store.token('admin') ? h('div.tabs.wrap', TABS.map(([id, l]) => h('a' + (id === active ? '.on' : ''), { href: '#/' + id }, t(l)))) : null,
    h('main.wide', content),
  );
}

async function logout() {
  await api('POST', '/auth/logout', {}).catch(() => {});
  store.setToken('admin', null);
  location.hash = '#/login';
}

function loginPage() {
  shell(null, h('form.card', { onsubmit: async (e) => {
    e.preventDefault();
    const d = formData(e.target);
    await busy(e.submitter, async () => {
      const r = await api('POST', '/auth/login', { role: 'admin', phone: d.phone, password: d.password });
      store.setToken('admin', r.token);
      location.hash = '#/overview';
    });
  } }, h('h1', t('Admin log in')),
  field(t('Mobile number'), input('phone', { required: true, type: 'tel' })),
  field(t('Password'), input('password', { required: true, type: 'password', autocomplete: 'current-password' })),
  h('button.primary', { type: 'submit' }, t('Log in')),
  h('details', h('summary', t('First time setup')), h('p.muted', t('Only works once, with the setup key from Cloudflare.')),
    h('form', { onsubmit: async (e) => {
      e.preventDefault();
      const d = formData(e.target);
      await busy(e.submitter, async () => {
        await api('POST', '/admin/bootstrap', { setup_key: d.setup_key, name: d.name, phone: d.phone, password: d.password });
        toast(t('Admin created. Please log in.'));
      });
    } },
    field(t('Setup key'), input('setup_key', { required: true, type: 'password' })),
    field(t('Your name'), input('name', { required: true })),
    field(t('Mobile number'), input('phone', { required: true, type: 'tel' })),
    field(t('Password (at least 10)'), input('password', { required: true, type: 'password', minlength: '10' })),
    h('button', { type: 'submit' }, t('Create admin'))))));
}

const stat = (label, v, href) => h('a.card.stat', { href }, h('b', String(v)), h('small', t(label)));

async function overview() {
  const s = await api('GET', '/admin/stats');
  shell('overview', h('div.stats',
    stat('Karigars waiting for approval', s.karigars_pending, '#/karigars?status=pending'),
    stat('Approved karigars', s.karigars_approved, '#/karigars?status=approved'),
    stat('Customers', s.customers, '#/customers'),
    stat('Open bookings', s.bookings_open, '#/bookings'),
    stat('Completed bookings', s.bookings_completed, '#/bookings?status=completed'),
    stat('Open complaints', s.complaints_open, '#/complaints'),
    stat('Areas asked for', s.area_requests_open, '#/area-requests'),
    stat('Commission due', money(s.commission_due_minor), '#/dues'),
  ));
}

const catNames = (ids) => ids.map((id) => META.categories.find((c) => c.id === id)).filter(Boolean).map((c) => nm(c)).join('، ');
const areaNames = (ids) => ids.map((id) => META.areas.find((a) => a.id === id)).filter(Boolean).map((a) => nm(a)).join('، ');
const KSTATUS = { pending: 'Waiting', approved: 'Approved', rejected: 'Rejected', suspended: 'Suspended' };

async function karigars(qs) {
  const status = qs.get('status') || '';
  const r = await api('GET', '/admin/karigars?size=50' + (status ? '&status=' + status : '') + (qs.get('q') ? '&q=' + encodeURIComponent(qs.get('q')) : ''));
  const act = (id, action, needNote) => async (e) => busy(e.currentTarget, async () => {
    let note;
    if (needNote) { note = prompt(t('Reason (the karigar will see it)')); if (!note) return; }
    await api('POST', `/admin/karigars/${id}`, { action, note });
    toast(t('Saved'));
    render();
  });
  const search = input('q', { type: 'search', value: qs.get('q') || '', placeholder: t('Name or phone') });
  shell('karigars',
    h('div.row', ...['', 'pending', 'approved', 'suspended', 'rejected'].map((s) => h('a.button' + (s === status ? '.primary' : ''), { href: '#/karigars' + (s ? '?status=' + s : '') }, s ? t(KSTATUS[s]) : t('All'))),
      h('form.row', { onsubmit: (e) => { e.preventDefault(); location.hash = '#/karigars?q=' + encodeURIComponent(search.value); } }, search, h('button', t('Search')))),
    r.karigars.length ? r.karigars.map((k) => h('div.card',
      h('div.between', h('b', k.name + (k.business_name ? ' · ' + k.business_name : '')), h('span.badge.k-' + k.status, t(KSTATUS[k.status]))),
      h('p', h('a', { href: 'tel:' + localPhone(k.phone) }, localPhone(k.phone)), ' · ', h('a', { href: waLink(k.whatsapp || k.phone), target: '_blank', rel: 'noopener' }, 'WhatsApp'),
        k.account_status === 'blocked' ? h('span.warn', ' · ' + t('Blocked')) : null),
      h('p', catNames(k.categories)), h('p.muted', areaNames(k.areas)),
      h('p', t('{n} years experience', { n: k.experience_years }), ' · ', t('Visit fee') + ' ' + money(k.visit_fee_minor), ' · ',
        stars(k.rating_count ? Math.round(k.rating_sum / k.rating_count * 10) / 10 : null), ' · ', t('{n} jobs', { n: k.jobs_done }), ' · ', t('Joined') + ' ' + when(k.created_at)),
      k.bio ? h('p', k.bio) : null,
      k.admin_note ? h('p.muted', t('Note') + ': ' + k.admin_note) : null,
      h('div.row',
        k.status === 'pending' || k.status === 'rejected' ? h('button.primary', { onclick: act(k.id, 'approve') }, t('Approve')) : null,
        k.status === 'pending' ? h('button.danger', { onclick: act(k.id, 'reject', true) }, t('Reject')) : null,
        k.status === 'approved' ? h('button.danger', { onclick: act(k.id, 'suspend', true) }, t('Pause')) : null,
        k.status === 'suspended' ? h('button', { onclick: act(k.id, 'reinstate') }, t('Show again')) : null,
        k.verified ? h('button', { onclick: act(k.id, 'unverify') }, t('Remove verified badge')) : h('button', { onclick: act(k.id, 'verify') }, t('Give verified badge')),
        h('button', { onclick: userAct(k.id, k.account_status === 'blocked' ? 'unblock' : 'block') }, k.account_status === 'blocked' ? t('Unblock') : t('Block account')),
      ))) : h('p.muted', t('Nothing here.')));
}

const userAct = (id, action) => async (e) => busy(e.currentTarget, async () => {
  if (action === 'block' && !confirm(t('Block this account? They will be logged out.'))) return;
  await api('POST', `/admin/users/${id}`, { action });
  toast(t('Saved'));
  render();
});

async function bookings(qs) {
  const status = qs.get('status') || '';
  const r = await api('GET', '/admin/bookings?size=50' + (status ? '&status=' + status : ''));
  shell('bookings',
    h('div.row', h('a.button' + (!status ? '.primary' : ''), { href: '#/bookings' }, t('All')),
      ...Object.keys(STATUS).map((s) => h('a.button' + (s === status ? '.primary' : ''), { href: '#/bookings?status=' + s }, t(STATUS[s])))),
    h('table', h('thead', h('tr', [t('Number'), t('Status'), t('Service'), t('Customer'), t('Karigar'), t('Amount'), t('Commission'), t('Updated')].map((x) => h('th', x)))),
      h('tbody', r.bookings.map((b) => h('tr', { class: 'click', onclick: () => { location.hash = '#/booking/' + b.id; } },
        h('td', b.booking_no), h('td', statusBadge(b.status)), h('td', nm(b, 'category_en', 'category_ur')), h('td', b.customer_name), h('td', b.karigar_name),
        h('td', money(b.final_minor ?? b.agreed_minor)), h('td', money(b.commission_minor)), h('td', when(b.updated_at)))))));
}

async function bookingDetail(qs, id) {
  const { booking: b } = await api('GET', '/admin/bookings/' + id);
  shell('bookings', h('a.back', { href: '#/bookings' }, '‹ ' + t('Bookings')),
    h('div.card', h('div.between', h('h2', b.booking_no), statusBadge(b.status)),
      h('p', nm(b.category), ' · ', nm(b.area)),
      h('p', t('Customer') + ': ' + b.customer.name + ' ' + localPhone(b.customer.phone)),
      h('p', t('Karigar') + ': ' + b.karigar.name + ' ' + localPhone(b.karigar.phone)),
      h('p', t('Work') + ': ' + b.problem), h('p', t('Address') + ': ' + b.address),
      h('p', t('Customer offer') + ' ' + money(b.customer_offer_minor) + ' · ' + t('Karigar rate') + ' ' + money(b.karigar_quote_minor) + ' · ' + t('Agreed') + ' ' + money(b.agreed_minor) + ' · ' + t('Final') + ' ' + money(b.final_minor)),
      b.cancel_reason ? h('p.warn', t('Reason') + ': ' + b.cancel_reason) : null,
      b.reviewed ? h('div.row', h('span', t('Rating') + ': ' + '★'.repeat(b.review_stars)),
        h('button', { onclick: async (e) => busy(e.currentTarget, async () => { await api('POST', `/admin/reviews/${b.id}`, { action: 'hide' }); toast(t('Rating hidden')); }) }, t('Hide rating')),
        h('button', { onclick: async (e) => busy(e.currentTarget, async () => { await api('POST', `/admin/reviews/${b.id}`, { action: 'show' }); toast(t('Rating shown')); }) }, t('Show rating'))) : null),
    h('div.card', h('h3', t('Messages')), b.messages.length ? b.messages.map((m) => h('div.msg', h('small', (m.sender_id === b.customer.id ? b.customer.name : b.karigar.name) + ' · ' + when(m.at)), h('div', m.body))) : h('p.muted', t('No messages yet.'))),
    h('div.card', h('h3', t('History')), b.events.map((e) => h('div.ev', h('small', when(e.at)), ' ', t(STATUS[e.to_status] || e.action), e.amount_minor != null ? ' · ' + money(e.amount_minor) : '', e.note ? ' · ' + e.note : ''))));
}

async function complaints(qs) {
  const status = qs.get('status') || 'open';
  const r = await api('GET', '/admin/complaints?status=' + status);
  shell('complaints',
    h('div.row', h('a.button' + (status === 'open' ? '.primary' : ''), { href: '#/complaints' }, t('Open')), h('a.button' + (status === 'resolved' ? '.primary' : ''), { href: '#/complaints?status=resolved' }, t('Resolved'))),
    r.complaints.length ? r.complaints.map((c) => {
      const note = h('input', { placeholder: t('What did you do? (the person will see this)') });
      return h('div.card',
        h('div.between', h('a', { href: '#/booking/' + c.booking_id }, c.booking_no), h('small', when(c.created_at))),
        h('p', h('b', c.by_name), ' (' + t(c.by_role === 'customer' ? 'Customer' : 'Karigar') + ', ' + localPhone(c.by_phone) + ') → ', c.against_name),
        h('p', c.body),
        c.status === 'open' ? h('div.row', note, h('button.primary', { onclick: async (e) => busy(e.currentTarget, async () => {
          await api('POST', `/admin/complaints/${c.id}`, { action: 'resolve', note: note.value });
          toast(t('Saved')); render();
        }) }, t('Mark resolved'))) : h('p.muted', t('Resolved') + ': ' + c.admin_note));
    }) : h('p.muted', t('No complaints.')));
}

async function customers(qs) {
  const r = await api('GET', '/admin/customers?size=50' + (qs.get('q') ? '&q=' + encodeURIComponent(qs.get('q')) : ''));
  const search = input('q', { type: 'search', value: qs.get('q') || '', placeholder: t('Name or phone') });
  shell('customers',
    h('form.row', { onsubmit: (e) => { e.preventDefault(); location.hash = '#/customers?q=' + encodeURIComponent(search.value); } }, search, h('button', t('Search'))),
    h('table', h('thead', h('tr', [t('Name'), t('Phone'), t('Bookings'), t('Joined'), ''].map((x) => h('th', x)))),
      h('tbody', r.customers.map((c) => h('tr', h('td', c.name), h('td', localPhone(c.phone)), h('td', String(c.bookings)), h('td', when(c.created_at)),
        h('td', h('button', { onclick: userAct(c.id, c.status === 'blocked' ? 'unblock' : 'block') }, c.status === 'blocked' ? t('Unblock') : t('Block account'))))))));
}

async function dues() {
  const r = await api('GET', '/admin/dues');
  const s = (await api('GET', '/admin/settings')).settings;
  shell('dues',
    h('p', feeText({ commission_mode: s.commission_mode, commission_bp: Number(s.commission_bp) || 0, commission_fixed_minor: Number(s.commission_fixed_minor) || 0, free_jobs: Number(s.free_jobs) || 0 }) + ' · ', h('a', { href: '#/settings' }, t('Change'))),
    h('p.muted', t('Customers pay the karigar in cash. The karigar owes Zahi Karigar the commission. Record it here when they pay you.')),
    r.dues.length ? h('table', h('thead', h('tr', [t('Karigar'), t('Jobs'), t('Commission'), t('Paid'), t('Due'), ''].map((x) => h('th', x)))),
      h('tbody', r.dues.map((d) => {
        const amt = h('input', { type: 'number', min: '1', step: '1', placeholder: t('Amount') });
        return h('tr', h('td', d.name + ' ' + localPhone(d.phone)), h('td', String(d.jobs)), h('td', money(d.commission_minor)), h('td', money(d.paid_minor)), h('td', h('b', money(d.due_minor))),
          h('td', d.due_minor > 0 ? h('div.row', amt, h('button', { onclick: async (e) => busy(e.currentTarget, async () => {
            await api('POST', `/admin/dues/${d.id}/payment`, { amount: amt.value, note: 'cash' });
            toast(t('Payment recorded')); render();
          }) }, t('Record payment'))) : null));
      }))) : h('p.muted', t('No commission yet.')));
}

async function lists() {
  const cats = (await api('GET', '/admin/categories')).categories;
  const areas = (await api('GET', '/admin/areas')).areas;
  const row = (kind, x) => {
    const en = input('name_en', { value: x.name_en }), ur = input('name_ur', { value: x.name_ur || '' }), sort = input('sort_order', { type: 'number', value: x.sort_order });
    const city = kind === 'areas' ? input('city', { value: x.city }) : null;
    const act = h('input', { type: 'checkbox', checked: x.active ? 'checked' : null });
    return h('tr', city ? h('td', city) : null, h('td', en), h('td', ur), h('td', sort), h('td', act),
      h('td', h('button', { onclick: async (e) => busy(e.currentTarget, async () => {
        await api('POST', `/admin/${kind}/${x.id}`, { name_en: en.value, name_ur: ur.value, sort_order: sort.value || 0, active: act.checked, city: city?.value });
        META = null; toast(t('Saved'));
      }) }, t('Save'))));
  };
  const addForm = (kind) => h('form.row', { onsubmit: async (e) => {
    e.preventDefault();
    const d = formData(e.target);
    await busy(e.submitter, async () => { await api('POST', `/admin/${kind}`, { ...d, sort_order: d.sort_order || 0 }); META = null; toast(t('Added')); render(); });
  } }, kind === 'areas' ? input('city', { required: true, placeholder: t('City'), value: 'Khairpur Tamewali' }) : null,
  input('name_en', { required: true, placeholder: t('Name in English') }), input('name_ur', { placeholder: t('Name in Urdu') }),
  input('sort_order', { type: 'number', placeholder: t('Order') }), h('button.primary', { type: 'submit' }, t('Add')));
  shell('lists',
    h('h2', t('Areas')), h('p.muted', t('Add the mohallas and villages of Khairpur Tamewali here. Later you can add other cities.')), addForm('areas'),
    h('table', h('thead', h('tr', [t('City'), t('English'), t('Urdu'), t('Order'), t('On'), ''].map((x) => h('th', x)))), h('tbody', areas.map((a) => row('areas', a)))),
    h('h2', t('Services')), addForm('categories'),
    h('table', h('thead', h('tr', [t('English'), t('Urdu'), t('Order'), t('On'), ''].map((x) => h('th', x)))), h('tbody', cats.map((c) => row('categories', c)))));
}

async function areaRequests(qs) {
  const status = qs.get('status') || 'open';
  const r = await api('GET', '/admin/area-requests?status=' + status);
  const areas = (await api('GET', '/admin/areas')).areas;
  const STATES = [['open', 'Waiting'], ['added', 'Added'], ['dismissed', 'Not added']];
  const done = async () => { META = null; toast(t('Saved')); render(); };
  shell('area-requests',
    h('p.muted', t('Karigars and customers ask here for mohallas and villages that are not in the list. Check the name, then add it. A karigar who asked is put in the new area.')),
    h('div.row', STATES.map(([v, l]) => h('a.button' + (v === status ? '.primary' : ''), { href: '#/area-requests?status=' + v }, t(l)))),
    r.area_requests.length ? r.area_requests.map((q) => {
      const en = input('name_en', { value: q.name, placeholder: t('Name in English') });
      const ur = input('name_ur', { placeholder: t('Name in Urdu') });
      const city = input('city', { value: q.city, placeholder: t('City') });
      const existing = select('area', [['', t('Choose an area that exists')], ...areas.map((a) => [a.id, a.city + ' · ' + a.name_en])], '');
      const note = input('note', { placeholder: t('Note for the person (optional)') });
      return h('div.card',
        h('div.between', h('b', q.name + ' · ' + q.city), h('small', when(q.created_at))),
        h('p', q.user_name, ' (' + t(q.user_role === 'customer' ? 'Customer' : 'Karigar') + ', ' + localPhone(q.user_phone) + ')'),
        q.note ? h('p', q.note) : null,
        q.status === 'open' ? [
          h('div.row', city, en, ur, h('button.primary', { onclick: async (e) => busy(e.currentTarget, async () => {
            await api('POST', `/admin/area-requests/${q.id}`, { action: 'add', city: city.value, name_en: en.value, name_ur: ur.value, note: note.value });
            await done();
          }) }, t('Add as new area'))),
          h('div.row', existing, h('button', { onclick: async (e) => busy(e.currentTarget, async () => {
            if (!existing.value) throw new Error(t('Choose an area that exists'));
            await api('POST', `/admin/area-requests/${q.id}`, { action: 'link', area_id: existing.value, note: note.value });
            await done();
          }) }, t('Same as this area'))),
          h('div.row', note, h('button.danger', { onclick: async (e) => busy(e.currentTarget, async () => {
            await api('POST', `/admin/area-requests/${q.id}`, { action: 'dismiss', note: note.value });
            await done();
          }) }, t('Do not add'))),
        ] : h('p.muted', t(q.status === 'added' ? 'Added' : 'Not added') + (q.area_en ? ': ' + q.area_en : '') + (q.admin_note ? ' · ' + q.admin_note : '')));
    }) : h('p.muted', t('No area requests.')));
}

async function settings() {
  const s = (await api('GET', '/admin/settings')).settings;
  const form = h('form.card', { onsubmit: async (e) => {
    e.preventDefault();
    const d = formData(e.target);
    await busy(e.submitter, async () => {
      await api('PUT', '/admin/settings', { commission_mode: d.commission_mode, commission_bp: Math.round(Number(d.commission_pct || 0) * 100), commission_fixed: d.commission_fixed || '0', free_jobs: d.free_jobs || '0', max_open_bookings: d.max_open_bookings, request_expiry_hours: d.request_expiry_hours, support_whatsapp: d.support_whatsapp });
      META = null; toast(t('Saved'));
    });
  } }, h('h2', t('Settings')),
  h('h3', t('Fee and commission')),
  field(t('How commission is counted'), select('commission_mode', [['percent', t('Percent of the bill')], ['fixed', t('Fixed rupees per job')]], s.commission_mode || 'percent')),
  field(t('Commission % on completed work'), input('commission_pct', { type: 'number', min: '0', max: '30', step: '0.5', value: Number(s.commission_bp) / 100 }), t('0 means free. Applies to work completed after you change it.')),
  field(t('Fixed commission per job (Rs)'), input('commission_fixed', { type: 'number', min: '0', max: '5000', step: '1', value: Number(s.commission_fixed_minor || 0) / 100 }), t('Used only when "Fixed rupees per job" is chosen. Never more than the bill.')),
  field(t('First jobs free for each karigar'), input('free_jobs', { type: 'number', min: '0', max: '1000', step: '1', value: s.free_jobs || '0' }), t('No commission on a karigar\'s first jobs, so new karigars can start for free.')),
  h('h3', t('Requests')),
  field(t('Most open requests per customer'), input('max_open_bookings', { type: 'number', min: '1', max: '50', value: s.max_open_bookings })),
  field(t('Unanswered requests close after (hours)'), input('request_expiry_hours', { type: 'number', min: '1', max: '720', value: s.request_expiry_hours })),
  field(t('Help WhatsApp number shown to customers'), input('support_whatsapp', { type: 'tel', value: s.support_whatsapp ? localPhone(s.support_whatsapp) : '' })),
  h('button.primary', { type: 'submit' }, t('Save')));
  const admin = h('form.card', { onsubmit: async (e) => {
    e.preventDefault();
    const d = formData(e.target);
    await busy(e.submitter, async () => { await api('POST', '/admin/admins', d); toast(t('Admin added')); e.target.reset(); });
  } }, h('h2', t('Add another admin')),
  field(t('Name'), input('name', { required: true })), field(t('Mobile number'), input('phone', { required: true, type: 'tel' })),
  field(t('Password (at least 10)'), input('password', { required: true, type: 'password', minlength: '10' })), h('button', { type: 'submit' }, t('Add')));
  shell('settings', form, admin);
}

async function log() {
  const r = await api('GET', '/admin/audit?size=50');
  shell('log', h('table', h('thead', h('tr', [t('Time'), t('Who'), t('What'), t('Details')].map((x) => h('th', x)))),
    h('tbody', r.audit.map((a) => h('tr', h('td', when(a.at)), h('td', a.user_name || ''), h('td', a.action), h('td', a.details || ''))))));
}

const run = router([
  [/^#\/login$/, loginPage],
  [/^#\/overview$/, overview],
  [/^#\/karigars$/, karigars],
  [/^#\/bookings$/, bookings],
  [/^#\/booking\/([\w-]+)$/, bookingDetail],
  [/^#\/complaints$/, complaints],
  [/^#\/customers$/, customers],
  [/^#\/dues$/, dues],
  [/^#\/lists$/, lists],
  [/^#\/area-requests$/, areaRequests],
  [/^#\/settings$/, settings],
  [/^#\/log$/, log],
], overview);

async function render() {
  applyLang();
  document.title = t('Zahi Karigar admin');
  if (!store.token('admin') && location.hash !== '#/login') { location.hash = '#/login'; return; }
  try {
    if (store.token('admin')) META ||= await api('GET', '/meta');
    await run();
  } catch (e) {
    if (e.status === 401) { location.hash = '#/login'; return; }
    shell(null, h('div.card', h('p.warn', e.message), h('button', { onclick: render }, t('Try again'))));
  }
}
window.onhashchange = render;
render();
