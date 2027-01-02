// acc-fx-rate: يجيب سعر الدولار (سعر المبيع، بالليرة الجديدة) من مصدرين ويحفظه بـ acc_docs/settings/fxauto.
// المصدرين مجانيين، وكل واحد 100 طلب بالشهر (LiraScope صار يطلب مفتاح من 30/12/2026). فمنوزّع القراءات بالدور:
// - 7 مرات باليوم وقت السوق (SLOTS، توقيت دمشق)، والجمعة عطلة. LiraScope بالمواعيد 1 و3 و5، والليرة اليوم 2 و4 و6.
//   الموعد السابع: LiraScope سبت وأحد واثنين، والليرة اليوم باقي الأيام. هيك أكتر شي 96 طلب بالشهر لكل مصدر، وفوقها حد MAX_MON.
// - الفشل بينحسب طلب، وما منعيده: الموعد اللي بعده من المصدر التاني. وإذا واحد وقف، التاني بيكمّل لحاله بمواعيده.
// - السعر (سام: مبيع LiraScope أو الليرة اليوم) = اللي موقعه حدّثه أجدد، عشان ما يضل يرقص بين رقمين. out.src = 'lira' أو 'sp'.
// - إذا وقفوا التنين: kind = 'err' والسعر الأخير (rate + rateAt) بيضل. التنبيه من قاعدة البيانات: acc_fx_watch (fx-last.sql).
// - سعر المركزي (cbs): جاي بنفس جواب LiraScope، للعرض بس بشاشة الصندوق. ما بيدخل بأي حساب.
// الجدولة كل دقيقة، بس ما في طلب لبرا إلا إذا إجا موعد.
const SB = Deno.env.get('SUPABASE_URL')!;
const SK = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
const LK = Deno.env.get('LIRASCOPE_API_KEY') || '';
const SPK = Deno.env.get('SPTODAY_API_KEY') || '';
const PATH = 'settings/fxauto';
const AGREE = 0.02, MAX_MON = 98, SLOTS = [600, 675, 750, 840, 930, 1020, 1110]; // دقايق من نص الليل: 10:00 11:15 12:30 14:00 15:30 17:00 18:30
const hrs = (t: any) => t && Number.isFinite(Date.parse(t)) ? (Date.now() - Date.parse(t)) / 3600e3 : 1e9; // كم ساعة مرق
// آخر موعد مرق: وقته، ومين دوره (دمشق = UTC+3)
function slot() {
  const n = Date.now() + 3 * 3600e3;
  for (let d0 = Math.floor(n / 864e5) * 864e5; ; d0 -= 864e5) {
    const wd = new Date(d0).getUTCDay(); if (wd === 5) continue;
    for (let i = SLOTS.length - 1; i >= 0; i--) if (d0 + SLOTS[i] * 60e3 <= n)
      return { at: d0 + SLOTS[i] * 60e3 - 3 * 3600e3, src: (i === 6 ? wd === 6 || wd < 2 : i % 2 === 0) ? 'lira' : 'sp' };
  }
}

const r2 = (n: number) => Math.round(n * 100) / 100;
const dMon = () => new Date(Date.now() + 3 * 3600e3).toISOString().slice(0, 7); // شهر دمشق

// سعر المركزي بالليرة الجديدة. إذا ناقص أو غير منطقي أو بلا تاريخ منرجّع null (بيضل آخر سعر محفوظ بتاريخه)
function cbs(j: any) {
  const c = (Array.isArray(j.cbsRates) ? j.cbsRates : []).find((x: any) => x && x.currency === 'USD');
  const v = Number(c && c.sell), b = Number(c && c.buy);
  if (!(v > 50 && v < 5000) || !Number.isFinite(Date.parse(c.timestampUtc))) return null;
  return { v: r2(v), b: b > 50 && b <= v ? r2(b) : null, at: c.timestampUtc };
}

async function lira() {
  if (!LK) throw new Error('LiraScope: المفتاح مو محفوظ');
  const r = await fetch('https://lirascope.syria-cloud.sy/api/v1/rates/latest?currencies=USD&lang=en', { headers: { Accept: 'application/json', 'X-Api-Key': LK, 'User-Agent': 'Mozilla/5.0 (compatible; fx-reader)' }, signal: AbortSignal.timeout(15000) });
  if (!r.ok) throw new Error('LiraScope HTTP ' + r.status + ((/(api_key_required|invalid_credentials|legacy_key_retired|quota_exhausted|ip_not_allowed|domain_not_allowed)/.exec(await r.text()) || [''])[0].replace(/^/, ' ')).trimEnd());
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
  if (!r.ok) throw new Error('read HTTP ' + r.status); // بلا العدّاد المحفوظ ما منسأل حدا، عشان ما نخلّص الحصة
  const a = await r.json();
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
  const now = new Date().toISOString(), mon = dMon();
  const prev: any = await getDoc();
  const out: any = { ...prev, at: now };
  if (prev.mon !== mon) { out.mon = mon; out.liraN = 0; out.spN = 0 }

  const S = slot();
  if (!(Date.parse(prev.slotTry) >= S.at)) {
    out.slotTry = now;
    if (S.src === 'lira' && out.liraN < MAX_MON) {
      out.liraN++;
      try { const g = await lira(); out.lira = { ...g.L, got: now }; if (g.C) out.cbs = g.C; out.liraErr = '' } catch (e) { out.liraErr = String((e as Error).message || e) }
    } else if (S.src === 'sp' && out.spN < MAX_MON) {
      out.spN++;
      try { out.sp = { ...await sptoday(), got: now }; out.spErr = '' } catch (e) { out.spErr = String((e as Error).message || e) }
    }
  }

  // المصدر صالح إذا آخر سؤال نجح، ومرق عليه أقل من 44 ساعة (من مسا الخميس لصبح السبت)، والموقع حدّث سعره آخر 3 أيام
  const good = (o: any, e: any) => o && !e && hrs(o.got) < 44 && hrs(o.at) <= 72 ? o : null;
  const L = good(out.lira, out.liraErr), P = good(out.sp, out.spErr), t = (o: any) => Math.min(Date.parse(o.at), Date.parse(o.got));
  const N: any = L && P ? (t(P) > t(L) ? P : L) : L || P;
  const why = [out.liraErr, out.spErr].filter(Boolean).join(' · ');
  if (!N) {
    out.ok = false; out.kind = 'err'; out.note = 'ما قدرنا نجيب السعر: ' + (why || 'المصدرين ما حدّثوا سعرهم');
  } else {
    const df = !!(L && P && Math.abs(Date.parse(L.got) - Date.parse(P.got)) < 6 * 3600e3 && Math.abs(L.v - P.v) / P.v > AGREE);
    out.src = N === P ? 'sp' : 'lira'; out.ok = !df; out.kind = df ? 'diff' : 'ok'; out.agreed = !!(L && P) && !df;
    out.rate = N.v; out.buy = N.b ?? null; out.rateAt = L && P ? (Date.parse(L.got) > Date.parse(P.got) ? L.got : P.got) : N.got;
    out.note = df ? `المصدرين مختلفين: LiraScope ${L.v} والليرة اليوم ${P.v}` : L && P ? 'LiraScope والليرة اليوم شغّالين' : (N === P ? 'من الليرة اليوم لحاله' : 'من LiraScope لحاله') + (why ? ' · ' + why : '');
    // إشعار لسام لما السعر يتغيّر فعلاً
    const lastN = prev.ntfV ?? prev.rate;
    if (lastN != null && N.v !== lastN) {
      try { await rpc('acc_fx_notify2', { p_old: lastN, p_new: N.v, p_ask: false, p_note: '', p_buy: N.b ?? null }) } catch (_) { /* الإشعار مو أهم من السعر */ }
    }
    out.ntfV = N.v;
  }
  // منكتب بالقاعدة بس إذا شي تغيّر، أو كل 30 دقيقة كإشارة إنو الدالة عايشة
  const sig = (o: any) => JSON.stringify([o.mon, o.slotTry, o.kind, o.rate, o.src, o.note]);
  const wrote = sig(out) !== sig(prev) || !prev.at || Date.now() - Date.parse(prev.at) > 30 * 60e3;
  if (wrote) await putDoc(out);
  return new Response(JSON.stringify({ ok: out.ok, rate: out.rate, note: out.note, liraN: out.liraN, spN: out.spN, wrote }), { headers: { 'Content-Type': 'application/json' } });
});
