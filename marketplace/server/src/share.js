// Share link for a karigar: https://karigar.zahi.pk/k/<id> is a small page that opens well
// in WhatsApp (title and description), and /k/<id>/qr.svg is a QR code of that link to print.
import qrcode from 'qrcode-generator';
import { withSecurityHeaders } from './util.js';

const ID = /^[\w-]{1,64}$/;
const esc = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));

export const shareUrl = (origin, id) => `${origin}/k/${id}`;

async function load(env, id) {
  if (!ID.test(id)) return null;
  const k = await env.DB.prepare(
    `SELECT u.id, u.name, k.business_name, k.verified, k.rating_sum, k.rating_count, k.jobs_done, k.experience_years
       FROM users u JOIN karigar_profiles k ON k.user_id = u.id
      WHERE u.id = ? AND u.role = 'karigar' AND u.status = 'active' AND k.status = 'approved'`).bind(id).first();
  if (!k) return null;
  const cats = await env.DB.prepare(
    'SELECT c.name_en, c.name_ur FROM karigar_categories x JOIN categories c ON c.id = x.category_id WHERE x.karigar_id = ? ORDER BY c.sort_order, c.name_en').bind(id).all();
  const areas = await env.DB.prepare(
    'SELECT a.name_en, a.name_ur FROM karigar_areas x JOIN areas a ON a.id = x.area_id WHERE x.karigar_id = ? ORDER BY a.city, a.sort_order, a.name_en').bind(id).all();
  return { ...k, cats: cats.results, areas: areas.results };
}

/** The QR code as SVG: dark squares on white, with the usual quiet border. */
export function qrSvg(textValue) {
  const q = qrcode(0, 'M');
  q.addData(textValue);
  q.make();
  const n = q.getModuleCount();
  const pad = 4;
  const size = n + pad * 2;
  let d = '';
  for (let r = 0; r < n; r++) for (let c = 0; c < n; c++) if (q.isDark(r, c)) d += `M${c + pad} ${r + pad}h1v1h-1z`;
  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${size} ${size}" width="${size * 8}" height="${size * 8}" shape-rendering="crispEdges">`
    + `<rect width="${size}" height="${size}" fill="#fff"/><path d="${d}" fill="#000"/></svg>`;
}

const page = (status, title, desc, url, body) => withSecurityHeaders(new Response(
  `<!doctype html><html lang="ur" dir="rtl"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">`
  + `<title>${esc(title)}</title><meta name="description" content="${esc(desc)}">`
  + `<meta property="og:type" content="profile"><meta property="og:site_name" content="Zahi Karigar">`
  + `<meta property="og:title" content="${esc(title)}"><meta property="og:description" content="${esc(desc)}">`
  + (url ? `<meta property="og:url" content="${esc(url)}">` : '')
  + `<link rel="icon" href="/icon.svg"><link rel="stylesheet" href="/styles.css"></head>`
  + `<body><main class="share">${body}</main></body></html>`,
  { status, headers: { 'content-type': 'text/html; charset=utf-8', 'cache-control': 'public, max-age=300' } }));

/** GET /k/<id>, /k/<id>/qr.svg */
export async function sharePage(env, url, id, sub) {
  const k = await load(env, id);
  if (!k) {
    return page(404, 'Zahi Karigar', 'Zahi Karigar', null,
      `<div class="card"><h1>یہ کاریگر ابھی لسٹ میں نہیں</h1><p lang="en" dir="ltr">This karigar is not listed right now.</p>`
      + `<p><a class="button primary" href="/">کاریگر ڈھونڈیں · Find a karigar</a></p></div>`);
  }
  const link = shareUrl(url.origin, k.id);
  if (sub === 'qr.svg') {
    const headers = { 'content-type': 'image/svg+xml', 'cache-control': 'public, max-age=86400', 'x-content-type-options': 'nosniff' };
    if (url.searchParams.get('download')) headers['content-disposition'] = `attachment; filename="zahi-karigar-qr.svg"`;
    return new Response(qrSvg(link), { headers });
  }
  const title = (k.business_name || k.name) + ' · Zahi Karigar';
  const catsUr = k.cats.map((c) => c.name_ur || c.name_en).join('، ');
  const catsEn = k.cats.map((c) => c.name_en).join(', ');
  const areasUr = k.areas.map((a) => a.name_ur || a.name_en).join('، ');
  const areasEn = k.areas.map((a) => a.name_en).join(', ');
  const rating = k.rating_count ? Math.round((k.rating_sum / k.rating_count) * 10) / 10 : null;
  const desc = [catsEn, areasEn, rating ? `★ ${rating} (${k.rating_count})` : null, k.verified ? 'Verified' : null].filter(Boolean).join(' · ');
  const body = `<div class="card center">`
    + `<img class="logo" src="/icon.svg" alt="" width="56" height="56">`
    + `<h1>${esc(k.business_name || k.name)}</h1>`
    + (k.business_name ? `<p>${esc(k.name)}</p>` : '')
    + (k.verified ? `<p><span class="badge ok">✓ تصدیق شدہ · Verified</span></p>` : '')
    + `<p><b>${esc(catsUr)}</b></p><p class="muted" lang="en" dir="ltr">${esc(catsEn)}</p>`
    + `<p>${esc(areasUr)}</p>`
    + `<p>${rating ? `★ ${rating} (${k.rating_count})` : 'نیا کاریگر · New'} · ${k.jobs_done} کام</p>`
    + `<p><a class="button primary big" href="/#/k/${esc(k.id)}">پروفائل دیکھیں اور کام بھیجیں</a></p>`
    + `<p><a href="/#/k/${esc(k.id)}" lang="en" dir="ltr">View profile and send work</a></p>`
    + `<img class="qr" src="/k/${esc(k.id)}/qr.svg" alt="QR" width="200" height="200">`
    + `<p class="muted" lang="en" dir="ltr">${esc(link)}</p></div>`;
  return page(200, title, desc, link, body);
}
