// acc-fx-rate: يجيب سعر الدولار (سعر المبيع، بالليرة الجديدة) من مصدرين ويحفظه بـ acc_docs/settings/fxauto.
// البرنامج بيطبّق سعر LiraScope تلقائي دايماً (قرار سام 2026-12-20)، فالإشعار للعلم بس.
// - LiraScope (سعر المبيع للحساب + الشراء للعرض): منسأله كل دقيقة (24 ساعة).
//   من 30/12/2026 صار يطلب مفتاح (401). لما يرفضنا منجرّب مرة كل ساعة بس.
// - سعر المركزي (cbs): جاي بنفس جواب LiraScope، للعرض بس بشاشة الصندوق (سام 2026-12-29). ما بيدخل بأي حساب.
// - الليرة اليوم (sp-today): 100 طلب بالشهر بس، وبحد أقصى 3 مرات باليوم. LiraScope شغّال: منسأله إذا السعر تغيّر.
//   LiraScope واقف: هو المصدر، منسأله الساعة 10 و14 و18 بتوقيت دمشق (قرار سام 2027-01-02)، و out.src = 'sp'.
// - إذا وقفوا التنين: kind = 'err' والسعر الأخير (rate + rateAt) بيضل متل ما هو. التنبيه من قاعدة البيانات: acc_fx_watch (fx-last.sql).
const SB = Deno.env.get('SUPABASE_URL')!;
const SK = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
const SPK = Deno.env.get('SPTODAY_API_KEY') || '';
const PATH = 'settings/fxauto';
const SP_MAX_DAY = 3, AGREE = 0.02, SP_FRESH_H = 6, SP_HOURS = [10, 14, 18];
const hrs = (t: any) => t && Number.isFinite(Date.parse(t)) ? (Date.now() - Date.parse(t)) / 3600e3 : 1e9; // كم ساعة مرق
// بداية آخر موعد سؤال لـ «الليرة اليوم» (دمشق = UTC+3)
const lastSlot = () => { const n = Date.now() + 3 * 3600e3, d0 = Math.floor(n / 864e5) * 864e5, a = SP_HOURS.map(h => d0 + h * 3600e3).filter(t => t <= n); return (a.length ? a[a.length - 1] : d0 - 864e5 + SP_HOURS[SP_HOURS.length - 1] * 3600e3) - 3 * 3600e3 };

const r2 = (n: number) => Math.round(n * 100) / 100;
const dDay = () => new Date(Date.now() + 3 * 3600e3).toISOString().slice(0, 10); // تاريخ دمشق

// سعر المركزي بالليرة الجديدة. إذا ناقص أو غير منطقي أو بلا تاريخ منرجّع null (بيضل آخر سعر محفوظ بتاريخه)
function cbs(j: any) {
  const c = (Array.isArray(j.cbsRates) ? j.cbsRates : []).find((x: any) => x && x.currency === 'USD');
  const v = Number(c && c.sell), b = Number(c && c.buy);
  if (!(v > 50 && v < 5000) || !Number.isFinite(Date.parse(c.timestampUtc))) return null;
  return { v: r2(v), b: b > 50 && b <= v ? r2(b) : null, at: c.timestampUtc };
}

async function lira() {
  const r = await fetch('https://lirascope.syria-cloud.sy/api/v1/rates/latest?currencies=USD&lang=en', { signal: AbortSignal.timeout(15000) });
  if (!r.ok) throw new Error('LiraScope HTTP ' + r.status);
  const j = await r.json(), m = (j.marketRates || []).find((x: any) => x.currency === 'USD');
  const v = Number(m && m.sell), b = Number(m && m.buy);
  if (!(v > 50 && v < 5000)) throw new Error('LiraScope: سعر غير منطقي');
  return { L: { v: r2(v), b: b > 50 && b <= v ? r2(b) : null, at: m.timestampUtc || new Date().toISOString() }, C: cbs(j) };
}

async function sptoday() {
  const r = await fetch('https://api-v2.sp-today.com/api/v1/currencies?city=damascus', { headers: { Accept: 'application/json', 'X-API-Key': SPK }, signal: AbortSignal.timeout(15000) });
  if (!r.ok) throw new Error('sp-today HTTP ' + r.status);
  const j = await r.json(), u = ((j.data || {}).currencies || []).find((x: any) => x.code === 'USD');
  const c = u && u.cities && u.cities.damascus;
  let v = Number(c && c.sell), b = Number(c && c.buy);
  if (v > 2000) { v = v / 100; b = b / 100 } // الموقع بيعطي بالليرة القديمة
  if (!(v > 50 && v < 5000)) throw new Error('sp-today: سعر غير منطقي');
  return { v: r2(v), b: b > 50 && b <= v ? r2(b) : null, at: (u && u.updated_at) || new Date().toISOString() };
}

async function getDoc() {
  const r = await fetch(`${SB}/rest/v1/acc_docs?path=eq.${encodeURIComponent(PATH)}&select=data`, { headers: { apikey: SK, Authorization: 'Bearer ' + SK } });
  const a = r.ok ? await r.json() : [];
  return (a[0] && a[0].data) || {};
}

async function putDoc(data: any) {
  const r = await fetch(`${SB}/rest/v1/acc_docs?on_conflict=path`, {
    method: 'POST',
    headers: { apikey: SK, Authorization: 'Bearer ' + SK, 'Content-Type': 'application/json', Prefer: 'resolution=merge-duplicates,return=minimal' },
    body: JSON.stringify({ path: PATH, col: 'settings', data, updated_at: new Date().toISOString() }),
  });
  if (!r.ok) throw new Error('save HTTP ' + r.status + ' ' + (await r.text()).slice(0, 200));
}

async function rpc(fn: string, args: any) {
  const r = await fetch(`${SB}/rest/v1/rpc/${fn}`, { method: 'POST', headers: { apikey: SK, Authorization: 'Bearer ' + SK, 'Content-Type': 'application/json' }, body: JSON.stringify(args) });
  if (!r.ok) throw new Error(fn + ' HTTP ' + r.status);
}

Deno.serve(async () => {
  const now = new Date().toISOString(), day = dDay();
  const prev: any = await getDoc();
  const out: any = { ...prev, at: now };
  let L: any = null, err = '';
  // رفضنا بسبب المفتاح قبل أقل من ساعة: ما منضل ندق عليه كل دقيقة
  const denied = /HTTP 40[13]/.test(prev.liraErr || '') && hrs(prev.liraErrAt) < 1;
  if (denied) err = prev.liraErr;
  else try {
    const g = await lira(); L = g.L; out.lira = L; if (g.C) out.cbs = g.C;
    // إذا LiraScope وقف عن التحديث أكتر من 3 أيام منعتبره عطلان
    if ((Date.now() - Date.parse(L.at)) / 3600e3 > 72) { err = 'LiraScope ما تحدّث من أكتر من 3 أيام'; L = null }
  } catch (e) { err = String((e as Error).message || e) }
  if (L) { out.liraErr = ''; out.liraErrAt = null } else if (!denied) { out.liraErr = err; out.liraErrAt = /HTTP 40[13]/.test(err) ? now : null }

  // الليرة اليوم: بس إذا سعر LiraScope تغيّر عن المرة الماضية، أو آخر جواب أقدم من 6 ساعات
  const calls = prev.spDay === day ? Number(prev.spN || 0) : 0;
  const spAge = prev.sp && prev.sp.got ? (Date.now() - Date.parse(prev.sp.got)) / 3600e3 : 1e9;
  const needSp = SPK && calls < SP_MAX_DAY && (L ? (!prev.sp || !prev.lira || prev.lira.v !== L.v || spAge > SP_FRESH_H)
    : !(Date.parse(prev.spTry) >= lastSlot())); // المحاولة بتنحسب حتى لو فشلت، عشان ما نخلّص حصة الشهر
  if (needSp) {
    out.spDay = day; out.spN = calls + 1; out.spTry = now;
    try { const s = await sptoday(); out.sp = { ...s, got: now }; out.spErr = '' } catch (e) { out.spErr = String((e as Error).message || e); out.spErrAt = now }
  } else if (prev.spDay !== day) { out.spDay = day; out.spN = 0 }

  const spFresh = out.sp && out.sp.got && (Date.now() - Date.parse(out.sp.got)) / 3600e3 <= SP_FRESH_H;
  // «الليرة اليوم» بيسد محل LiraScope إذا آخر محاولة نجحت، ومرق عليها أقل من 20 ساعة (بين 18 و10 تاني يوم)، وسعره نفسه محدّث آخر 3 أيام
  const SP = out.sp && !out.spErr && hrs(out.sp.got) < 20 && hrs(out.sp.at) <= 72 ? out.sp : null;
  out.src = L ? 'lira' : SP ? 'sp' : (prev.src || 'lira');
  if (!L && SP) {
    out.ok = true; out.kind = 'ok'; out.agreed = false; out.rate = SP.v; out.buy = SP.b ?? null; out.rateAt = SP.got;
    out.note = 'من الليرة اليوم، لأن LiraScope واقف: ' + err;
  } else if (!L) {
    out.ok = false; out.kind = 'err'; out.note = 'ما قدرنا نجيب السعر: ' + err;
  } else if (spFresh && Math.abs(L.v - out.sp.v) / out.sp.v > AGREE) {
    out.ok = false; out.kind = 'diff'; out.agreed = false; out.rate = L.v; out.buy = L.b; out.rateAt = now;
    out.note = `المصدرين مختلفين: LiraScope ${L.v} والليرة اليوم ${out.sp.v}`;
  } else {
    out.ok = true; out.kind = 'ok'; out.rate = L.v; out.buy = L.b; out.rateAt = now; out.agreed = !!spFresh;
    out.note = spFresh ? 'LiraScope والليرة اليوم متطابقين' : 'من LiraScope لحاله';
  }
  // إشعار ntfy لسام لما سعر LiraScope يتغيّر فعلاً (مو كل دقيقة)
  const lastN = prev.ntfV ?? (prev.lira && prev.lira.v);
  const N = L || (out.src === 'sp' && out.ok ? SP : null);
  if (N && lastN != null && N.v !== lastN) {
    const ask = false; // من 2026-12-20 ما في تأكيد: البرنامج بياخد LiraScope لحالو
    try { await rpc('acc_fx_notify2', { p_old: lastN, p_new: N.v, p_ask: ask, p_note: ask ? out.note : '', p_buy: N.b ?? null }) } catch (_) { /* الإشعار مو أهم من السعر */ }
  }
  if (N) out.ntfV = N.v;
  // منكتب بالقاعدة بس إذا شي تغيّر، أو كل 30 دقيقة كإشارة إنو الدالة عايشة (الجدولة صارت كل دقيقة)
  const sig = (o: any) => JSON.stringify([o.kind, o.rate, o.lira && o.lira.v, o.lira && o.lira.b, o.lira && o.lira.at, o.cbs && o.cbs.v, o.cbs && o.cbs.b, o.cbs && o.cbs.at, o.sp && o.sp.got, o.spErrAt, o.spTry, o.src, o.liraErr, o.liraErrAt, o.note, o.spN, o.ntfV]);
  const stale = !prev.at || Date.now() - Date.parse(prev.at) > 30 * 60e3;
  const changed = sig(out) !== sig(prev);
  if (changed || stale) await putDoc(out);
  return new Response(JSON.stringify({ ok: out.ok, rate: out.rate, note: out.note, spN: out.spN, wrote: changed || stale }), { headers: { 'Content-Type': 'application/json' } });
});
