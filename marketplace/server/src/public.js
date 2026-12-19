// Things anyone can see without logging in.
import { json, notFound, page, str, feePlan } from './util.js';

export async function meta(env) {
  const cats = await env.DB.prepare('SELECT id, name_en, name_ur FROM categories WHERE active = 1 ORDER BY sort_order, name_en').all();
  const areas = await env.DB.prepare('SELECT id, city, name_en, name_ur FROM areas WHERE active = 1 ORDER BY city, sort_order, name_en').all();
  const sw = await env.DB.prepare("SELECT value FROM settings WHERE key = 'support_whatsapp'").first();
  return json({ categories: cats.results, areas: areas.results, support_whatsapp: sw?.value || '', fees: await feePlan(env), api_version: 1 });
}

/** Public card for a karigar. Never includes the phone number. */
export function publicKarigar(r) {
  return {
    id: r.id,
    name: r.name,
    business_name: r.business_name,
    bio: r.bio,
    experience_years: r.experience_years,
    visit_fee_minor: r.visit_fee_minor,
    verified: !!r.verified,
    available: !!r.available,
    rating: r.rating_count ? Math.round((r.rating_sum / r.rating_count) * 10) / 10 : null,
    rating_count: r.rating_count,
    jobs_done: r.jobs_done,
    categories: r.cat_ids ? r.cat_ids.split(',') : [],
    areas: r.area_ids ? r.area_ids.split(',') : [],
  };
}

const KARIGAR_COLS = `u.id, u.name, k.business_name, k.bio, k.experience_years, k.visit_fee_minor, k.verified, k.available,
  k.rating_sum, k.rating_count, k.jobs_done,
  (SELECT group_concat(category_id) FROM karigar_categories WHERE karigar_id = u.id) AS cat_ids,
  (SELECT group_concat(area_id) FROM karigar_areas WHERE karigar_id = u.id) AS area_ids`;

export async function searchKarigars(env, url) {
  const where = ["u.role = 'karigar'", "u.status = 'active'", "k.status = 'approved'", 'k.available = 1'];
  const args = [];
  const cat = url.searchParams.get('category');
  const area = url.searchParams.get('area');
  const q = url.searchParams.get('q');
  if (cat) { where.push('EXISTS (SELECT 1 FROM karigar_categories c WHERE c.karigar_id = u.id AND c.category_id = ?)'); args.push(cat); }
  if (area) { where.push('EXISTS (SELECT 1 FROM karigar_areas a WHERE a.karigar_id = u.id AND a.area_id = ?)'); args.push(area); }
  if (q) {
    const s = '%' + str(q, 'q', { max: 60 }).replace(/[%_\\]/g, (m) => '\\' + m) + '%';
    // Also match the names of the services the karigar offers, so "AC" or "پلمبر" finds them.
    where.push(`(u.name LIKE ? ESCAPE '\\' OR k.business_name LIKE ? ESCAPE '\\' OR k.bio LIKE ? ESCAPE '\\'
      OR EXISTS (SELECT 1 FROM karigar_categories kc JOIN categories c ON c.id = kc.category_id
        WHERE kc.karigar_id = u.id AND (c.name_en LIKE ? ESCAPE '\\' OR c.name_ur LIKE ? ESCAPE '\\')))`);
    args.push(s, s, s, s, s);
  }
  const { limit, offset, page: p } = page(url);
  const rows = await env.DB.prepare(
    `SELECT ${KARIGAR_COLS} FROM users u JOIN karigar_profiles k ON k.user_id = u.id
      WHERE ${where.join(' AND ')}
      ORDER BY k.verified DESC,
        CASE WHEN k.rating_count = 0 THEN 0 ELSE (k.rating_sum * 1.0 / k.rating_count) END DESC,
        k.jobs_done DESC, u.created_at ASC
      LIMIT ? OFFSET ?`).bind(...args, limit + 1, offset).all();
  const list = rows.results.slice(0, limit).map(publicKarigar);
  return json({ karigars: list, page: p, more: rows.results.length > limit });
}

export async function karigarDetail(env, id) {
  const r = await env.DB.prepare(
    `SELECT ${KARIGAR_COLS} FROM users u JOIN karigar_profiles k ON k.user_id = u.id
      WHERE u.id = ? AND u.role = 'karigar' AND u.status = 'active' AND k.status = 'approved'`).bind(id).first();
  if (!r) throw notFound('karigar_not_found');
  const reviews = await env.DB.prepare(
    `SELECT r.stars, r.comment, r.created_at, u.name AS customer_name FROM reviews r JOIN users u ON u.id = r.customer_id
      WHERE r.karigar_id = ? AND r.hidden = 0 ORDER BY r.created_at DESC LIMIT 20`).bind(id).all();
  // Only the customer's first name is shown with a review.
  const rv = reviews.results.map((x) => ({ ...x, customer_name: String(x.customer_name).split(' ')[0] }));
  return json({ karigar: publicKarigar(r), reviews: rv });
}
