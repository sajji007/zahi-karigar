// Shared code for the customer app, karigar portal and admin panel.
// No framework: small helpers that build the page with DOM calls (user text is always added as plain text, never as HTML).
import { UR } from './urdu.js';

export const store = {
  get lang() { return localStorage.getItem('zk_lang') || 'ur'; },
  set lang(v) { localStorage.setItem('zk_lang', v); },
  token(scope) { return localStorage.getItem('zk_token_' + scope); },
  setToken(scope, t) { if (t) localStorage.setItem('zk_token_' + scope, t); else localStorage.removeItem('zk_token_' + scope); },
};

/** Translate. English text is the key; Urdu comes from urdu.js. {name} placeholders are filled from vars. */
export function t(en, vars) {
  let s = store.lang === 'ur' ? (UR[en] ?? en) : en;
  if (vars) for (const [k, v] of Object.entries(vars)) s = s.split('{' + k + '}').join(String(v));
  return s;
}
export const nm = (row, en = 'name_en', ur = 'name_ur') => (store.lang === 'ur' && row[ur]) ? row[ur] : row[en];

export function applyLang() {
  document.documentElement.lang = store.lang;
  document.documentElement.dir = store.lang === 'ur' ? 'rtl' : 'ltr';
}

/** h('div.card', {onclick}, child, 'text') */
export function h(sel, attrs, ...kids) {
  const [tag, ...cls] = sel.split('.');
  const el = document.createElement(tag || 'div');
  if (cls.length) el.className = cls.join(' ');
  if (attrs && (typeof attrs !== 'object' || attrs instanceof Node || Array.isArray(attrs))) { kids.unshift(attrs); attrs = null; }
  for (const [k, v] of Object.entries(attrs || {})) {
    if (v === undefined || v === null || v === false) continue;
    if (k.startsWith('on')) el.addEventListener(k.slice(2), v);
    else if (k === 'class') el.className += ' ' + v;
    else if (k === 'value') el.value = v;
    else el.setAttribute(k, v === true ? '' : v);
  }
  const add = (c) => {
    if (c === null || c === undefined || c === false) return;
    if (Array.isArray(c)) c.forEach(add);
    else el.append(c instanceof Node ? c : document.createTextNode(String(c)));
  };
  kids.forEach(add);
  return el;
}

/** The fee plan in plain words, e.g. "First 10 jobs are free · Commission: 5% of each completed bill". */
export function feeText(f) {
  if (!f) return '';
  const free = f.free_jobs > 0 ? t('First {n} jobs are free', { n: f.free_jobs }) + ' · ' : '';
  if (f.commission_mode === 'fixed' && f.commission_fixed_minor > 0) return free + t('Commission: {x} per completed job', { x: money(f.commission_fixed_minor) });
  if (f.commission_mode !== 'fixed' && f.commission_bp > 0) return free + t('Commission: {x}% of each completed bill', { x: f.commission_bp / 100 });
  return t('No commission. Zahi Karigar is free for now.');
}

export const money = (minor) => minor == null ? '—' : 'Rs ' + (minor / 100).toLocaleString('en-PK', { maximumFractionDigits: 2 });
export const when = (iso) => iso ? new Date(iso).toLocaleString(store.lang === 'ur' ? 'ur-PK' : 'en-PK', { dateStyle: 'medium', timeStyle: 'short', timeZone: 'Asia/Karachi' }) : '';
export const stars = (n) => n == null ? t('New') : '★'.repeat(Math.round(n)) + '☆'.repeat(5 - Math.round(n)) + ' ' + n;
/** +923001234567 → 03001234567 for showing and dialling. */
export const localPhone = (p) => p && p.startsWith('+92') ? '0' + p.slice(3) : p;
export const waLink = (p) => 'https://wa.me/' + String(p).replace(/^\+/, '');

export class ApiError extends Error { constructor(status, code, msg) { super(msg); this.status = status; this.code = code; } }

export function makeApi(scope) {
  return async function api(method, path, body) {
    const headers = {};
    const tok = store.token(scope);
    if (tok) headers.authorization = 'Bearer ' + tok;
    if (body !== undefined) headers['content-type'] = 'application/json';
    let res;
    try {
      res = await fetch('/api' + path, { method, headers, body: body === undefined ? undefined : JSON.stringify(body) });
    } catch {
      throw new ApiError(0, 'offline', t('No internet connection. Please try again.'));
    }
    const data = await res.json().catch(() => ({}));
    if (res.status === 401 && tok) store.setToken(scope, null);
    if (!res.ok) {
      const byCode = store.lang === 'ur' && data.error ? UR['code:' + data.error] || (String(data.error).startsWith('missing_') ? UR['code:missing'] : null) : null;
      throw new ApiError(res.status, data.error, byCode || t(data.message || 'Something went wrong. Please try again.'));
    }
    return data;
  };
}

export function toast(msg, bad = false) {
  const el = h('div.toast' + (bad ? '.bad' : ''), msg);
  document.body.append(el);
  setTimeout(() => el.remove(), 3500);
}

/** Runs an async action from a button: disables it, shows errors. */
export async function busy(btn, fn) {
  if (btn) btn.disabled = true;
  try { return await fn(); }
  catch (e) { toast(e.message || String(e), true); }
  finally { if (btn) btn.disabled = false; }
}

export function field(label, input, hint) {
  return h('label.field', h('span.lbl', label), input, hint ? h('small.hint', hint) : null);
}
export const input = (name, attrs = {}) => h('input', { name, ...attrs });
export const textarea = (name, attrs = {}) => h('textarea', { name, rows: 3, ...attrs });
export function select(name, options, value, attrs = {}) {
  return h('select', { name, ...attrs }, options.map(([v, l]) => h('option', { value: v, selected: v === value ? 'selected' : null }, l)));
}
export const formData = (form) => Object.fromEntries(new FormData(form).entries());

export function langToggle(rerender) {
  return h('button.link.lang', { type: 'button', onclick: () => { store.lang = store.lang === 'ur' ? 'en' : 'ur'; applyLang(); rerender(); } },
    store.lang === 'ur' ? 'English' : 'اردو');
}

/** Simple hash router: routes = [[/^#\/b\/(.+)$/, fn], ...] */
export function router(routes, fallback) {
  const run = () => {
    const hash = location.hash || '#/';
    const [path, qs] = hash.split('?');
    const q = new URLSearchParams(qs || '');
    for (const [re, fn] of routes) {
      const m = re.exec(path);
      if (m) return fn(q, ...m.slice(1).map(decodeURIComponent));
    }
    return fallback(q);
  };
  return run;
}

export const STATUS = {
  requested: 'Waiting for karigar', quoted: 'Rate sent', confirmed: 'Rate agreed', in_progress: 'Work started',
  completed: 'Completed', cancelled: 'Cancelled', rejected: 'Declined', expired: 'Expired',
};
export const statusBadge = (s) => h('span.badge.s-' + s, t(STATUS[s] || s));

/**
 * The booking page, shared by the customer app and the karigar portal.
 * role: 'customer' | 'karigar'. reload() fetches and redraws.
 */
export function bookingView(b, role, api, reload) {
  const me = role;
  const other = me === 'customer' ? b.karigar : b.customer;
  const otherName = me === 'customer' ? (b.karigar.business_name || b.karigar.name) : b.customer.name;
  const act = (action, extra = {}) => async (ev) => {
    await busy(ev.currentTarget, async () => {
      await api('POST', `/bookings/${b.id}/action`, { action, ...extra() });
      toast(t('Saved'));
      reload();
    });
  };
  const amountBox = h('input', { type: 'number', min: '1', step: '1', inputmode: 'numeric', placeholder: t('Rate in rupees') });
  const noteBox = h('input', { type: 'text', maxlength: '300', placeholder: t('Reason') });
  const can = new Set(b.can);
  const actions = [];
  if (can.has('accept')) actions.push(h('button.primary', { onclick: act('accept', () => ({})) }, t('Accept {amount}', { amount: money(b.customer_offer_minor) })));
  if (can.has('accept_quote')) actions.push(h('button.primary', { onclick: act('accept_quote', () => ({})) }, t('Accept {amount}', { amount: money(b.karigar_quote_minor) })));
  if (can.has('start')) actions.push(h('button.primary', { onclick: act('start', () => ({})) }, t('Start work')));
  const needsAmount = can.has('quote') || can.has('counter') || can.has('complete');
  const amountRow = needsAmount ? h('div.row', amountBox,
    can.has('quote') ? h('button', { onclick: act('quote', () => ({ amount: amountBox.value })) }, t('Send my rate')) : null,
    can.has('counter') ? h('button', { onclick: act('counter', () => ({ amount: amountBox.value })) }, t('Offer this rate')) : null,
    can.has('complete') ? h('button.primary', { onclick: act('complete', () => ({ amount: amountBox.value || undefined })) }, t('Mark work completed')) : null,
  ) : null;
  if (can.has('complete') && b.agreed_minor != null) amountBox.placeholder = t('Final amount (agreed {amount})', { amount: money(b.agreed_minor) });
  const stopRow = (can.has('cancel') || can.has('reject')) ? h('div.row', noteBox,
    can.has('reject') ? h('button.danger', { onclick: act('reject', () => ({ note: noteBox.value })) }, t('Decline')) : null,
    can.has('cancel') ? h('button.danger', { onclick: act('cancel', () => ({ note: noteBox.value })) }, t('Cancel request')) : null,
  ) : null;

  const msgBox = h('textarea', { rows: 2, maxlength: '1000', placeholder: t('Write a message') });
  const closed = ['cancelled', 'rejected', 'expired'].includes(b.status);
  const msgs = h('div.card',
    h('h3', t('Messages')),
    b.messages && b.messages.length ? b.messages.map((m) => h('div.msg' + (m.sender_id === (me === 'customer' ? b.customer.id : b.karigar.id) ? '.mine' : ''),
      h('div', m.body), h('small', when(m.at)))) : h('p.muted', t('No messages yet. Ask about the work or the rate here.')),
    closed ? null : h('div.row', msgBox, h('button', { onclick: async (ev) => busy(ev.currentTarget, async () => {
      if (!msgBox.value.trim()) return;
      await api('POST', `/bookings/${b.id}/messages`, { text: msgBox.value });
      reload();
    }) }, t('Send'))),
  );

  let review = null;
  if (me === 'customer' && b.status === 'completed') {
    if (b.reviewed) review = h('div.card', h('h3', t('Your rating')), h('p', stars(b.review_stars)));
    else {
      const sel = select('stars', [['5', '★★★★★'], ['4', '★★★★'], ['3', '★★★'], ['2', '★★'], ['1', '★']], '5');
      const cm = h('textarea', { rows: 2, maxlength: '500', placeholder: t('How was the work? (optional)') });
      review = h('div.card', h('h3', t('Rate this karigar')), sel, cm, h('button.primary', { onclick: async (ev) => busy(ev.currentTarget, async () => {
        await api('POST', `/bookings/${b.id}/review`, { stars: Number(sel.value), comment: cm.value });
        toast(t('Thank you for your rating'));
        reload();
      }) }, t('Submit rating')));
    }
  }

  const cBox = h('textarea', { rows: 2, maxlength: '1000', placeholder: t('What went wrong?') });
  const complaint = h('details.card', h('summary', t('Report a problem to Zahi Karigar')), cBox,
    h('button', { onclick: async (ev) => busy(ev.currentTarget, async () => {
      await api('POST', `/bookings/${b.id}/complaint`, { text: cBox.value });
      toast(t('Your complaint was sent. The Zahi Karigar team will look into it.'));
      cBox.value = '';
    }) }, t('Send complaint')));

  return h('div',
    h('div.card',
      h('div.between', h('h2', b.booking_no), statusBadge(b.status)),
      h('p', h('b', nm(b.category)), ' · ', nm(b.area)),
      h('p', h('span.muted', t(me === 'customer' ? 'Karigar' : 'Customer') + ': '), otherName),
      h('p', h('span.muted', t('Work') + ': '), b.problem),
      h('p', h('span.muted', t('Address') + ': '), b.address),
      b.preferred_time ? h('p', h('span.muted', t('Preferred time') + ': '), b.preferred_time) : null,
      h('div.amounts',
        h('div', h('small', t('Customer offer')), h('b', money(b.customer_offer_minor))),
        h('div', h('small', t('Karigar rate')), h('b', money(b.karigar_quote_minor))),
        h('div', h('small', t('Agreed')), h('b', money(b.agreed_minor))),
        b.final_minor != null ? h('div', h('small', t('Final')), h('b', money(b.final_minor))) : null,
      ),
      b.cancel_reason ? h('p.warn', t('Reason') + ': ' + b.cancel_reason) : null,
      other.phone ? h('div.row.contact',
        h('a.button.primary', { href: 'tel:' + localPhone(other.phone) }, t('Call') + ' ' + localPhone(other.phone)),
        h('a.button', { href: waLink(other.whatsapp || other.phone), target: '_blank', rel: 'noopener' }, t('WhatsApp')),
      ) : (closed ? null : h('p.muted', t('Phone numbers are shared after you both agree on the rate.'))),
      me === 'karigar' && b.commission_minor ? h('p.muted', t('Zahi Karigar commission') + ': ' + money(b.commission_minor)) : null,
    ),
    actions.length || amountRow || stopRow ? h('div.card', h('h3', t('Next step')), h('div.row', actions), amountRow, stopRow) : null,
    msgs,
    review,
    complaint,
    h('details.card', h('summary', t('History')), (b.events || []).map((e) => h('div.ev', h('small', when(e.at)), ' ',
      t(STATUS[e.to_status] || e.action), e.amount_minor != null ? ' · ' + money(e.amount_minor) : '', e.note ? ' · ' + e.note : ''))),
  );
}

export function bookingRow(b, href, role) {
  const who = role === 'customer' ? (b.karigar.business_name || b.karigar.name) : b.customer.name;
  return h('a.card.item', { href },
    h('div.between', h('b', b.booking_no + ' · ' + nm(b.category)), statusBadge(b.status)),
    h('div', who),
    h('small.muted', when(b.updated_at)),
  );
}

export function registerSW() {
  if ('serviceWorker' in navigator) navigator.serviceWorker.register('/sw.js').catch(() => {});
}

// ---- Alerts: the page asks the server every minute what changed, while it is open. ----
let WAITING = 0;
let BASE_TITLE = '';
/** Sets the page title, with the number of requests that wait for an answer in front. */
export function setTitle(text) {
  BASE_TITLE = text;
  document.title = (WAITING ? '(' + WAITING + ') ' : '') + text;
}

export const ALERT_MS = 60_000;

/** What one change means, in words: "New request ZK-1001", "New message on ZK-1001". */
export function alertText(item) {
  if (item.kind === 'message') return t('New message on {no}', { no: item.booking_no });
  if (item.action === 'request') return t('New request {no}', { no: item.booking_no });
  return item.booking_no + ': ' + t(STATUS[item.to_status] || item.to_status || '');
}

export const alertsSupported = () => typeof Notification !== 'undefined';
export const alertsOn = () => alertsSupported() && Notification.permission === 'granted' && localStorage.getItem('zk_alerts') !== 'off';

async function notify(items, link) {
  if (!alertsOn() || !items.length) return;
  const title = items.length === 1 ? alertText(items[0]) : t('{n} updates on your requests', { n: items.length });
  const body = items.length === 1 ? t('Zahi Karigar') : items.slice(0, 3).map(alertText).join('\n');
  const opts = { body, icon: '/icon.svg', tag: 'zk-updates', data: { url: link(items[0]) } };
  try {
    const reg = 'serviceWorker' in navigator ? await navigator.serviceWorker.getRegistration() : null;
    if (reg && reg.showNotification) await reg.showNotification(title, opts);
    else new Notification(title, opts);
  } catch { /* alerts are a convenience */ }
}

/**
 * Starts asking for updates. scope: 'customer' | 'karigar'. link(item) gives the page to open.
 * onChange(items) runs when something changed, so the open page can redraw.
 * Returns a function that checks at once.
 */
export function startAlerts(scope, api, link, onChange) {
  const key = 'zk_since_' + scope;
  let running = false;
  const check = async () => {
    if (running || !store.token(scope)) return;
    running = true;
    try {
      const since = localStorage.getItem(key);
      const r = await api('GET', '/me/updates' + (since ? '?since=' + encodeURIComponent(since) : ''));
      localStorage.setItem(key, r.now);
      WAITING = r.waiting || 0;
      setTitle(BASE_TITLE || document.title);
      if (r.items && r.items.length) {
        await notify(r.items, link);
        if (onChange) onChange(r.items);
      }
    } catch { /* offline or logged out: try again next time */ }
    finally { running = false; }
  };
  const timer = setInterval(check, ALERT_MS);
  if (timer && timer.unref) timer.unref(); // in tests (Node), do not keep the process running
  document.addEventListener('visibilitychange', () => { if (document.visibilityState === 'visible') check(); });
  check();
  return check;
}

/** A small card to turn phone or computer alerts on or off. */
export function alertsCard(label = 'Turn on alerts') {
  if (!alertsSupported()) return h('p.muted', t('This browser cannot show alerts. Keep this page open and press Refresh.'));
  const p = Notification.permission;
  if (p === 'denied') return h('p.muted', t('Alerts are blocked for this site in your browser settings.'));
  if (alertsOn()) {
    return h('div.row', h('span', '🔔 ' + t('Alerts are on while this page is open')),
      h('button.link', { type: 'button', onclick: (e) => { localStorage.setItem('zk_alerts', 'off'); e.currentTarget.closest('div.row').replaceWith(alertsCard(label)); } }, t('Turn off')));
  }
  return h('button', { type: 'button', onclick: async (e) => {
    const btn = e.currentTarget;
    localStorage.removeItem('zk_alerts');
    const res = await Notification.requestPermission();
    if (res === 'granted') toast(t('Alerts turned on'));
    btn.replaceWith(alertsCard(label));
  } }, '🔔 ' + t(label));
}

// ---- Areas that are not in the list yet ----
const AREA_STATUS = { open: 'Waiting', added: 'Added', dismissed: 'Not added' };

/** Form to ask the Zahi Karigar team to add an area, and the list of my earlier asks. */
export async function areaRequestCard(api, city) {
  const { area_requests: mine } = await api('GET', '/me/area-requests');
  const list = h('div', mine.map((q) => h('div.ev', h('b', q.name), ' · ', q.city, ' · ', t(AREA_STATUS[q.status] || q.status),
    q.admin_note ? ' · ' + q.admin_note : '')));
  const form = h('form', { onsubmit: async (e) => {
    e.preventDefault();
    const d = formData(e.target);
    await busy(e.submitter, async () => {
      await api('POST', '/me/area-requests', { city: d.city, name: d.name, note: d.note });
      toast(t('Sent. The Zahi Karigar team will add the area and tell you.'));
      e.target.closest('div.card').replaceWith(await areaRequestCard(api, city));
    });
  } },
  h('h2', t('My area is not in the list')),
  h('p.muted', t('Tell us the name of your mohalla or village. The team checks it and adds it.')),
  field(t('City'), input('city', { required: true, minlength: '2', maxlength: '60', value: city || '' })),
  field(t('Area, mohalla or village'), input('name', { required: true, minlength: '2', maxlength: '60' })),
  field(t('Note (optional)'), input('note', { maxlength: '300' })),
  h('button', { type: 'submit' }, t('Ask to add this area')),
  mine.length ? h('h3', t('Areas I asked for')) : null, list);
  return h('div.card', form);
}
