// acc-prayer-check: مرة بالأسبوع منقارن مواقيت الصلاة اللي بيحسبها البرنامج مع جدول «الأوائل» الرسمي لحلب.
// إذا طلع فرق أكتر من دقيقتين بأي صلاة، بيوصل تنبيه لسام عالجوال (ntfy). البرنامج نفسه بيضل يحسب لحالو بلا نت.
const SB = Deno.env.get('SUPABASE_URL')!;
const SK = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
const URL_AW = 'https://www.al-awail.com/prayers/2325190_sy_aleppo-(%D8%AD%D9%84%D8%A8-).html';
const LAT = 36.2021, LNG = 37.1343, TOL = 2;
const NAMES = ['الفجر', 'الشروق', 'الظهر', 'العصر', 'المغرب', 'العشاء'];

/* نفس حساب البرنامج (muhasaba/index.html prCalc)، بدون الـ 5 دقايق تبع العشاء لأن موقع الأوائل ما بيزيدها */
function prCalc(y: number, m: number, d: number, lat: number, lng: number): number[] {
  const R = Math.PI / 180, sn = (x: number) => Math.sin(x * R), cs = (x: number) => Math.cos(x * R), fx = (a: number, b: number) => { a -= b * Math.floor(a / b); return a < 0 ? a + b : a };
  const jd0 = 367 * y - Math.floor(7 * (y + Math.floor((m + 9) / 12)) / 4) + Math.floor(275 * m / 9) + d + 1721013.5 - lng / 360;
  const sun = (t: number) => { const D = jd0 + t - 2451545, g = fx(357.529 + .98560028 * D, 360), q = fx(280.459 + .98564736 * D, 360), L = fx(q + 1.915 * sn(g) + .02 * sn(2 * g), 360), e = 23.439 - .00000036 * D,
    ra = fx(Math.atan2(cs(e) * sn(L), cs(L)) / R / 15, 24); return { dc: Math.asin(sn(e) * sn(L)) / R, eq: q / 15 - ra } };
  const noon = (t: number) => fx(12 - sun(t).eq, 24);
  const at = (a: number, t: number, ccw?: boolean) => { const s = sun(t), T = Math.acos((-sn(a) - sn(s.dc) * sn(lat)) / (cs(s.dc) * cs(lat))) / R / 15, n = noon(t); return n + (ccw ? -T : T) };
  const asr = (t: number) => { const s = sun(t), a = -Math.atan(1 / (1 + Math.tan(Math.abs(lat - s.dc) * R))) / R; return at(a, t) };
  let h = [5, 6, 12, 13, 18, 18];
  for (let i = 0; i < 2; i++) { const t = h.map(x => x / 24); h = [at(18, t[0], true), at(.833, t[1], true), noon(t[2]), asr(t[3]), at(.833, t[4]), at(17, t[5])] }
  h[2] += 1 / 60; h[4] += 2 / 60;
  const base = Date.UTC(y, m - 1, d);
  return h.map(x => Math.round((base + (x - lng / 15) * 36e5) / 6e4) * 6e4);
}

/* جدول الأسبوع من صفحة الأوائل: تاريخ + 6 أوقات */
function parse(html: string) {
  const txt = html.replace(/<[^>]+>/g, ' ').replace(/&nbsp;/g, ' ');
  const re = /(\d{4})-(\d{2})-(\d{2})\D{1,80}?(\d{1,2}):(\d{2})\D{1,40}?(\d{1,2}):(\d{2})\D{1,40}?(\d{1,2}):(\d{2})\D{1,40}?(\d{1,2}):(\d{2})\D{1,40}?(\d{1,2}):(\d{2})\D{1,40}?(\d{1,2}):(\d{2})/g;
  const rows: { y: number, m: number, d: number, t: number[] }[] = [];
  const seen = new Set<string>();
  for (const x of txt.matchAll(re)) {
    const k = x[1] + x[2] + x[3]; if (seen.has(k)) continue; seen.add(k);
    const t: number[] = []; for (let i = 0; i < 6; i++) t.push(+x[4 + i * 2] * 60 + +x[5 + i * 2]);
    rows.push({ y: +x[1], m: +x[2], d: +x[3], t });
  }
  return rows;
}

async function notify(title: string, message: string) {
  // اسم قناة ntfy سرّي: منجيبه من السيرفر (public.acc_ntfy_topic) وما بينكتب هون لأن المستودع عام
  const h = { apikey: SK, Authorization: 'Bearer ' + SK, 'Content-Type': 'application/json' };
  const t = await fetch(`${SB}/rest/v1/rpc/acc_ntfy_topic`, { method: 'POST', headers: h, body: '{}' });
  const topic = t.ok ? await t.json() : '';
  if (!topic) throw new Error('topic HTTP ' + t.status);
  const r = await fetch(`${SB}/rest/v1/rpc/acc_ntfy_send`, {
    method: 'POST', headers: { apikey: SK, Authorization: 'Bearer ' + SK, 'Content-Type': 'application/json' },
    body: JSON.stringify({ b: { topic, title, message, click: 'https://asb-70.github.io/ASB-70/muhasaba/' } }),
  });
  if (!r.ok) throw new Error('ntfy HTTP ' + r.status);
}

async function save(data: unknown) {
  await fetch(`${SB}/rest/v1/acc_docs?on_conflict=path`, {
    method: 'POST',
    headers: { apikey: SK, Authorization: 'Bearer ' + SK, 'Content-Type': 'application/json', Prefer: 'resolution=merge-duplicates,return=minimal' },
    body: JSON.stringify({ path: 'settings/prayercheck', col: 'settings', data, updated_at: new Date().toISOString() }),
  });
}

const hm = (m: number) => { m = ((m % 1440) + 1440) % 1440; let h = Math.floor(m / 60); const mm = m % 60, pm = h >= 12; h = h % 12 || 12; return h + ':' + String(mm).padStart(2, '0') + (pm ? ' م' : ' ص') };

Deno.serve(async (req) => {
  const dry = new URL(req.url).searchParams.has('dry');
  const at = new Date().toISOString();
  let rows: ReturnType<typeof parse> = [], err = '';
  try {
    const r = await fetch(URL_AW, { headers: { 'User-Agent': 'Mozilla/5.0', 'Accept-Language': 'ar' }, signal: AbortSignal.timeout(20000) });
    if (!r.ok) throw new Error('HTTP ' + r.status);
    rows = parse(await r.text());
    if (rows.length < 3) throw new Error('ما لقينا جدول المواقيت بالصفحة');
  } catch (e) { err = String((e as Error).message || e) }

  if (err) {
    const out = { at, ok: false, err };
    await save(out);
    if (!dry) try { await notify('🕌 فحص أوقات الصلاة ما زبط', 'ما قدرنا نقرأ جدول الأوائل لحلب هالأسبوع (' + err + '). مواقيت البرنامج شغّالة عادي، بس ما تأكّدنا منها.') } catch (_) { }
    return new Response(JSON.stringify(out), { headers: { 'Content-Type': 'application/json' } });
  }

  // مواقيتنا بتوقيت سوريا (+3). صفحة الأوائل أحياناً بتعرض بتوقيت قديم (+2)، فمنكشف فرق الساعة لحالنا
  const ours = rows.map(r => prCalc(r.y, r.m, r.d, LAT, LNG).map(ms => { const x = new Date(ms + 3 * 3600e3); return x.getUTCHours() * 60 + x.getUTCMinutes() }));
  const raw = rows.flatMap((r, i) => r.t.map((t, k) => ours[i][k] - t)).sort((a, b) => a - b);
  const shift = Math.round(raw[Math.floor(raw.length / 2)] / 60) * 60;
  const bad: string[] = []; let max = 0;
  rows.forEach((r, i) => r.t.forEach((t, k) => {
    const site = t + shift, o = ours[i][k], d = Math.abs(o - site); if (d > max) max = d;
    if (d > TOL) bad.push(`${String(r.d).padStart(2, '0')}/${String(r.m).padStart(2, '0')} ${NAMES[k]}: الأوائل ${hm(site + (k === 5 ? 5 : 0))}، البرنامج ${hm(o + (k === 5 ? 5 : 0))}`); // العشاء منعرضها +5 متل ما بيشوفها سام
  }));
  const out = { at, ok: bad.length === 0, days: rows.length, from: `${rows[0].y}-${rows[0].m}-${rows[0].d}`, maxDiff: max, shift, bad };
  await save(out);
  if (bad.length && !dry) {
    try { await notify('🕌 فرق بأوقات الصلاة', 'جدول الأوائل لحلب مختلف عن البرنامج بأكتر من ' + TOL + ' دقايق:\n' + bad.slice(0, 8).join('\n') + '\nخبّر Claude ليصلّحها.') } catch (_) { }
  }
  return new Response(JSON.stringify(out), { headers: { 'Content-Type': 'application/json' } });
});
