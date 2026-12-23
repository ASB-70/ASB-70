// acc-scout-ar: خانة «دول عربية» بالكشّاف. مرتين باليوم بيقرا قائمة الأصناف العلنية لكل متجر (acc_scout_ar_src)
// وبيحفظ الجديد بـ acc_scout_ar. بلا ذكاء اصطناعي وبلا خدمات مدفوعة: طلب واحد لكل متجر بكل جولة.
// GET ?k=<مفتاح>: صورة الصنف مصغّرة (المتاجر ممكن تكون محجوبة من سوريا، والتطبيق ما بيسمح بصور من برّا السيرفر).
const SB = Deno.env.get('SUPABASE_URL')!;
const SK = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
const H = { apikey: SK, Authorization: 'Bearer ' + SK, 'Content-Type': 'application/json' };
const DAY = 864e5, FIRST = 45, FRESH = 10, CAP = 20, GAP = 8 * 36e5;

// مو أدوات منزلية: موبايلات، تجميل، ألعاب، ملابس، سيارات، حيوانات، أثاث كبير وأجهزة كبيرة
const SKIP = new RegExp([
  '\\b(phone|iphone|charg(er|ing)|power ?bank|earphones?|earbuds?|headphones?|cables?|laptop|tablet|smart ?watch|camera|gaming|speaker|makeup|make-up|blackhead|perfume|serum|face cream|shampoo|hair (?:dry|straight|curl|styl)\\w*|hot air|styler|hair|beard|shaver|trimmer|massag\\w*|toys?|puzzle|squishy|baby|kids|games?|gel pens?|pens|stationery|jacket|bodysuit|cardigan|shirt|dress|shoes?|scooter|car|motor|pets?|cats?|dogs?|yoga|gym|sofa|quilt|pillow\\w*|cushion|mattress|desk|vanity|curtains?|refrigerator|freezer|washing machine|television|tv|air conditioner|flash drive|extension|socket|humidifier|backpack|luggage|sticky notes|suit pins|tape set|olive tree|bag essentials)\\b',
  'موبايل|هاتف|جوال|شاحن|قاعدة شحن|محطة شحن|باور بانك|سماع|ايربودز|كيبل|تابلت|لابتوب|كامير|داش كام|مكياج|عطر|سيروم|شعر|لحية|حلاقة|مساج|تدليك|العاب|ألعاب|لعبة|اطفال|أطفال|للاطفال|قميص|حذاء|سيارة|للسيار|كلاب|قطط|يوغا|يوجا|الجيم|كنب|لحاف|وسادة|مرتبة|مكتبي|^(?:ثلاج[ةه]|براد|غسال[ةه]|ديب فريزر|فريزر)|تلفزيون|(?<!غطاء |غطا |كفر )مكيف|مجمدة|طباخ غاز|فلاش|وصلة كهرب|مقبس|مولد|روب حمام|كربوريتر|جروح|تصوير|صوف الغنم|الجلد الميت|القرآن|صلاة|(?<!غطاء |غطا )مروحة|حزام|مفكات|الأعشاب|تمارين|مشترك كهرب|بطاريات|حقيبة|رقبة',
].join('|'), 'i');
const SZ = 'أسود|أبيض|رمادي|كريمي|بيج|أخضر|أزرق|أحمر|زهري|وردي|بني|ذهبي|فضي|زيتي|برتقالي|بترولي|بينك|مينت جرين|أوف وايت|غامق|فاتح|لون|black|white|gr[ae]y|cream|beige|green|blue|red|pink|brown|gold|silver';
// الاسم مكتوب عربي وإنكليزي سوا: منخلي العربي
const ar = (t: string) => { if (!/[ء-ي]/.test(t)) return t === t.toUpperCase() ? t.charAt(0) + t.slice(1).toLowerCase() : t;
  return t.split('|').filter((x) => /[ء-ي]/.test(x) || !/[a-z]{4}/i.test(x)).map((x) => x.trim()).join(' | ') };
const clean = (s: string) => String(s || '').replace(/<[^>]*>/g, ' ').replace(/&#(\d+);/g, (_, n) => String.fromCodePoint(+n))
  .replace(/&amp;/g, '&').replace(/&quot;/g, '"').replace(/&[a-z]+;/g, ' ').replace(/[\u200b-\u200f\u202a-\u202e]/g, '').replace(/\s+/g, ' ').trim();
// نفس الصنف بألوان مختلفة = صنف واحد
const same = (t: string) => t.toLowerCase().replace(new RegExp(SZ, 'gi'), '').replace(/[^\p{L}\p{N}]+/gu, ' ').trim();

type Src = { id: number; cc: string; shop: string; kind: string; base: string; path: string; cur: string; max_id: number; ok_at: string | null };
type Item = Record<string, unknown> & { title: string };

async function read(s: Src): Promise<{ items: Item[]; max_id: number }> {
  const u = s.kind === 'woo' ? `${s.base}/wp-json/wc/store/v1/products?orderby=date&order=desc&per_page=40${s.path}` : `${s.base}${encodeURI(s.path)}?limit=100`;
  const r = await fetch(u, { headers: { Accept: 'application/json' }, signal: AbortSignal.timeout(25000) });
  if (!r.ok) throw new Error('HTTP ' + r.status);
  const j = await r.json(), first = !s.ok_at, rows: Item[] = [];
  let max = 0;
  if (s.kind === 'woo') {
    for (const p of j) {
      max = Math.max(max, p.id);
      // المتجر ما بيكتب تاريخ: أول مرة أحدث ما عنده بلا تاريخ، وبعدها أي رقم أكبر من آخر رقم شفناه = جديد اليوم
      if (!first && p.id <= s.max_id) continue;
      const m = p.prices || {}, im = (p.images || [])[0];
      rows.push({ title: ar(clean(p.name)), extra: (p.categories || []).map((c: { name: string }) => c.name).join(' '), url: p.permalink, img: im ? im.thumbnail || im.src : '',
        price: +m.price ? +m.price / 10 ** (m.currency_minor_unit || 0) : null, day: first ? null : new Date().toISOString().slice(0, 10) });
    }
  } else {
    const since = Date.now() - (first ? FIRST : FRESH) * DAY, L = (j.products || []).filter((p: { published_at: string }) => Date.parse(p.published_at) > since)
      .sort((a: { published_at: string }, b: { published_at: string }) => Date.parse(b.published_at) - Date.parse(a.published_at));
    const lang = (s.path.match(/^\/ar\b/) || [''])[0];
    for (const p of L) {
      // انعمل من زمان وانعاد نشره = مو جديد
      if (Date.parse(p.published_at) - Date.parse(p.created_at) > 90 * DAY) continue;
      const im = (p.images || [])[0], pr = (p.variants || []).map((v: { price: string }) => +v.price).filter((v: number) => v > 0);
      rows.push({ title: ar(clean(p.title)), extra: p.product_type || '', url: `${s.base}${lang}/products/${encodeURIComponent(p.handle)}`,
        img: im ? im.src + (im.src.includes('?') ? '&' : '?') + 'width=400' : '', price: pr.length ? Math.min(...pr) : null, day: String(p.published_at).slice(0, 10) });
    }
  }
  const seen = new Set<string>(), items: Item[] = [];
  for (const x of rows) {
    if (!x.title || SKIP.test(x.title + ' ' + x.extra) || !/^https:\/\//.test(String(x.url))) continue;
    const k = same(x.title), im = String(x.img || k); if (k.length < 6 || seen.has(k) || seen.has(im)) continue; seen.add(k); seen.add(im);
    delete x.extra; if (!/^https:\/\//.test(String(x.img))) x.img = '';
    items.push({ ...x, cc: s.cc, shop: s.shop, cur: s.cur });
    if (items.length >= CAP) break;
  }
  return { items, max_id: max };
}

async function image(k: string): Promise<Response> {
  if (!/^[0-9a-f-]{36}$/.test(k)) return new Response('', { status: 404 });
  const q = await fetch(`${SB}/rest/v1/acc_scout_ar?select=img&k=eq.${k}`, { headers: H }), url = q.ok ? ((await q.json())[0] || {}).img : '';
  if (!url) return new Response('', { status: 404 });
  try {
    const r = await fetch(url, { headers: { Accept: 'image/webp,image/jpeg,image/png' }, signal: AbortSignal.timeout(15000) });
    const t = (r.headers.get('content-type') || '').split(';')[0];
    if (!r.ok || !/^image\/(webp|jpeg|png|gif|avif)$/.test(t)) return new Response('', { status: 404 });
    const b = await r.arrayBuffer(); if (b.byteLength > 4e6) return new Response('', { status: 404 });
    return new Response(b, { headers: { 'Content-Type': t, 'Cache-Control': 'public, max-age=31536000, immutable', 'X-Content-Type-Options': 'nosniff' } });
  } catch (_) { return new Response('', { status: 502 }) }
}

Deno.serve(async (req) => {
  if (req.method === 'GET') return image(new URL(req.url).searchParams.get('k') || '');
  if (req.method !== 'POST') return new Response('', { status: 405 });
  const q = await fetch(`${SB}/rest/v1/acc_scout_ar_src?live=is.true&select=*&order=id`, { headers: H });
  // متجر انقرا من أقل من 8 ساعات ما بينقرا مرة تانية، مين ما كان نادى الدالة
  const all: Src[] = q.ok ? await q.json() : [], due = all.filter((s) => !s.ok_at || Date.now() - Date.parse(s.ok_at) > GAP);
  if (!due.length) return Response.json({ due: 0 });
  let rate: Record<string, number> = {};
  try { rate = (await (await fetch('https://open.er-api.com/v6/latest/USD', { signal: AbortSignal.timeout(10000) })).json()).rates || {} } catch (_) { /* بلا تقدير بالدولار */ }
  const items: Item[] = [], src: Record<string, unknown>[] = [];
  for (const s of due) {
    try {
      const r = await read(s);
      for (const x of r.items) { const c = s.cur === 'USD' ? 1 : rate[s.cur]; x.usd = x.price != null && c ? Math.round(+x.price / c * 100) / 100 : null; items.push(x) }
      src.push({ id: s.id, err: null, max_id: r.max_id, n: r.items.length });
    } catch (e) { src.push({ id: s.id, err: String((e as Error).message || e).slice(0, 200) }) }
    await new Promise((ok) => setTimeout(ok, 1500));
  }
  // أول جولة على الإطلاق بلا إشعار
  const r = await fetch(`${SB}/rest/v1/rpc/acc_scout_ar_save`, { method: 'POST', headers: H, body: JSON.stringify({ p: { items, src, quiet: due.every((s) => !s.ok_at) } }) });
  return Response.json({ saved: r.ok ? await r.json() : 'err ' + r.status, src });
});
