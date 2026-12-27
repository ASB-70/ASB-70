// acc-cont: تتبع الحاويات بالبحر. بيكتب المدير رقم الحاوية، والسيرفر بيجيب الخط والباخرة والمكان وموعد الوصول.
// - مفتاح المزوّد (Traqo) ما بيطلع من السيرفر: سر TRAQO_KEY، أو سطر traqo بجدول acc_vault المقفول (بيلصقه المدير مرة وحدة من التطبيق).
// - كل العمليات لصاحب الشركة بس، ما عدا tick (الموعد التلقائي): ما بترجّع بيانات، وما بتشتغل لنفس الحاوية أكتر من مرة كل 3 ساعات.
// - الحاوية المضافة من قبل بتنقرا ببلاش من /shipments. /container بتنطلب بس لحاوية جديدة، لأنها بتصرف خانة من الاشتراك.
// - لتبديل المزوّد: بيتغيّر قسم «المزوّد» تحت بس، والباقي بيشتغل على الشكل الموحّد Track.
const SB = Deno.env.get('SUPABASE_URL')!;
const SK = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
const AK = Deno.env.get('SUPABASE_ANON_KEY') || 'sb_publishable_UpaManLT8I-L0lcQi53BaQ_Y52DzNpt'; // مفتاح عام مو سر
const CORS = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'authorization, apikey, content-type', 'Access-Control-Allow-Methods': 'POST, OPTIONS' };
const out = (b: unknown, s = 200) => new Response(JSON.stringify(b), { status: s, headers: { ...CORS, 'Content-Type': 'application/json' } });
const H = { apikey: SK, Authorization: 'Bearer ' + SK, 'Content-Type': 'application/json' };
// deno-lint-ignore no-explicit-any
type Any = any;
async function db(q: string, o: RequestInit = {}): Promise<Any> {
  const r = await fetch(`${SB}/rest/v1/${q}`, { ...o, headers: { ...H, ...(o.headers || {}) } });
  if (!r.ok) throw new Error(q.split('?')[0] + ' ' + r.status + ' ' + (await r.text()).slice(0, 200));
  const t = await r.text(); return t ? JSON.parse(t) : null;
}
const rpc = (f: string, b: unknown) => db('rpc/' + f, { method: 'POST', body: JSON.stringify(b) });
const save = (no: string, line: string, t: Track | null, err: string | null) => rpc('acc_cont_save', { p_no: no, p_line: line, p_t: t, p_err: err });

async function isOwner(jwt: string) {
  const r = await fetch(`${SB}/rest/v1/rpc/acc_is_owner`, { method: 'POST', headers: { apikey: AK, Authorization: 'Bearer ' + jwt, 'Content-Type': 'application/json' }, body: '{}' });
  return r.ok && (await r.json()) === true;
}
async function key(): Promise<string> {
  const e = (Deno.env.get('TRAQO_KEY') || '').trim(); if (e) return e;
  return (await db('acc_vault?name=eq.traqo&select=v'))[0]?.v?.token || '';
}

/* رقم الحاوية: 4 أحرف + 7 أرقام، والأخير رقم تحقق (ISO 6346) */
export function noOk(n: string) {
  if (!/^[A-Z]{4}\d{7}$/.test(n)) return false;
  let s = 0;
  for (let i = 0; i < 10; i++) { const c = n.charCodeAt(i); let v = c - 48; if (c > 64) { v = c - 55; v += Math.floor((v - 1) / 10) } s += v * 2 ** i }
  return s % 11 % 10 === +n[10];
}

/* ===== المزوّد: Traqo ===== */
type Ev = { d: string; act: boolean; code: string; txt: string; loc: string; cc: string; lat: number | null; lng: number | null; ship: string };
type Track = { line: string; lineName: string; st: string; from: string; to: string; eta: string | null; ata: string | null; upd: string | null; size: string; ship: string; atSea: boolean; dep: string | null; pos: { lat: number; lng: number; at: string | null; kind: 'ship' | 'port' | 'last'; sp: number | null; port: string } | null; route: number[][]; ev: Ev[] };
class Bad extends Error { constructor(public code: string, public extra: Record<string, unknown> = {}) { super(code) } }
const API = 'https://traqocontainer.com/api/v1';

async function call(k: string, path: string, ms = 25000): Promise<{ s: number; j: Any }> {
  let r: Response;
  try { r = await fetch(API + path, { headers: { Authorization: 'Bearer ' + k, Accept: 'application/json' }, signal: AbortSignal.timeout(ms) }) } catch (_) { throw new Bad('up') }
  const j: Any = await r.json().catch(() => null);
  if (r.ok) { if (!j) throw new Bad('up'); return { s: r.status, j } }
  if (r.status === 404) return { s: 404, j };
  if (r.status === 402) throw new Bad(/overdue/.test(JSON.stringify(j || '')) ? 'pay' : 'limit');
  throw new Bad(r.status === 401 ? 'badkey' : r.status === 403 ? 'dev' : r.status === 429 ? 'rate' : r.status === 400 ? 'badno' : 'up', { status: r.status });
}
async function usage(k: string) {
  const u = (await call(k, '/account/usage')).j?.data, s = u?.shipments || {};
  return { limit: s.effective_limit ?? s.limit ?? null, left: s.remaining ?? null, end: u?.cycle?.end || null };
}
const num = (v: unknown) => { if (v === null || v === undefined || v === '') return null; const n = Number(v); return isFinite(n) ? n : null };
const ll = (a: unknown, b: unknown) => { const x = num(a), y = num(b); return x === null || y === null || Math.abs(x) > 90 || Math.abs(y) > 180 || (!x && !y) ? null : [x, y] };
const str = (v: unknown, n = 80) => String(v ?? '').slice(0, n);
const utc = (v: unknown) => { const s = String(v || ''); if (!s) return null; const d = new Date(/Z|[+-]\d\d:?\d\d$/.test(s) ? s : s.replace(' ', 'T') + 'Z'); return isNaN(+d) ? null : d.toISOString() };
const day = (v: unknown) => /^\d{4}-\d{2}-\d{2}/.test(String(v || '')) ? String(v).slice(0, 16) : null;

async function norm(k: string, d: Any): Promise<Track> {
  const ev: Ev[] = (d.events_table || []).slice(0, 150).map((e: Any) => { const p = ll(e.latitude, e.longitude); return { d: day(e.date) || '', act: !!+e.is_actual, code: str(e.status, 8), txt: str(e.description || e.status_description), loc: str(e.location), cc: str(e.country), lat: p && p[0], lng: p && p[1], ship: str(e.vessel) } }).filter((e: Ev) => e.d).sort((a: Ev, b: Ev) => a.d < b.d ? -1 : a.d > b.d ? 1 : 0);
  const ata = day(d.ata), vs = d.vessels_table || [], acts = ev.filter((e) => e.act), lastEv = acts[acts.length - 1], next = ev.find((e) => !e.act && e.ship);
  // على ظهر باخرة بس إذا آخر حركة صارت فعلاً هي مشي باخرة. إذا نزلت بمرفأ تبديل، الباخرة القديمة بتكمّل بلاها، فمكانها مو مكان الحاوية.
  const sail = [...acts].reverse().find((e) => ['VDL', 'VDT'].includes(e.code)), atSea = !!lastEv && !!sail && lastEv === sail && !ata;
  const ship = (atSea ? sail!.ship || next?.ship : next?.ship || lastEv?.ship) || (atSea ? vs.find((x: Any) => +x.is_current)?.vessel : '') || '';
  const v = vs.find((x: Any) => ship && x.vessel === ship);
  let route: number[][] = [];
  try { route = (JSON.parse(d.route_json || '[]') as Any[]).map((p) => ll(p[0], p[1])).filter(Boolean).slice(0, 400) as number[][] } catch (_) { /* بلا خط */ }
  if (route.length < 2) route = (d.locations_table || []).map((l: Any) => ll(l.latitude ?? l.lat, l.longitude ?? l.lng)).filter(Boolean);
  let pos: Track['pos'] = null;
  if (atSea && v && /^\d{7}$/.test(v.imo || '') && /^\d{9}$/.test(v.mmsi || '')) {
    try { const t = (await call(k, `/vessel/track?imo=${v.imo}&mmsi=${v.mmsi}`, 15000)).j?.data, p = t && ll(t.lat, t.lon); if (p) pos = { lat: p[0], lng: p[1], at: utc(t.timestamp), kind: 'ship', sp: num(t.speed), port: '' } } catch (_) { /* منكمّل بآخر مكان */ }
  }
  if (!pos && !atSea && lastEv && lastEv.lat !== null && lastEv.lng !== null) pos = { lat: lastEv.lat, lng: lastEv.lng, at: null, kind: 'port', sp: null, port: lastEv.loc };
  if (!pos) { const p = ll(d.latitude, d.longitude); if (p) pos = { lat: p[0], lng: p[1], at: null, kind: 'last', sp: null, port: '' } }
  return { line: str(d.sealine, 8), lineName: str(d.sealine_name, 60), st: str(d.status, 30), from: str(d.origin), to: str(d.destination), eta: day(d.eta), ata, upd: utc(d.last_synced_at || d.last_updated_at), size: str(d.containers_table?.[0]?.size_type || '', 12), ship: str(ship), atSea, dep: !atSea && next && /^VD/.test(next.code) ? next.d : null, pos, route, ev };
}
/* قراءة ببلاش لحاوية موجودة بالحساب. null = مو موجودة */
async function stored(k: string, no: string): Promise<Track | 'wait' | null> {
  const r = await call(k, `/shipments/${no}?include=full`);
  if (r.s === 404) return r.j?.discovery === 'queued' || r.j?.data?.discovery === 'queued' ? 'wait' : null;
  const d = { ...(r.j.document || {}), ...(r.j.data || {}) };
  return d.eta || d.ata || d.events_table?.length ? await norm(k, d) : 'wait';
}
/* حاوية جديدة: بتصرف خانة وحدة */
async function fresh(k: string, no: string, line: string): Promise<Track | 'wait' | null> {
  const r = await call(k, `/container/${no}` + (line ? '?sealine=' + line : ''), 75000);
  if (r.s === 404) return r.j?.discovery === 'queued' || r.j?.data?.discovery === 'queued' ? 'wait' : null;
  if (r.s === 202 || !r.j.data?.reference_number) return 'wait';
  if (r.j.data.journey_stale) return null; // رحلة قديمة لنفس الحاوية، مو شحنتنا
  return await norm(k, r.j.data);
}
/* الحاويات اللي بالحساب وما عنا ياها */
async function listed(k: string): Promise<{ no: string; line: string }[]> {
  const r = await call(k, '/shipments?pageSize=100');
  return (r.j?.data || []).filter((x: Any) => x.is_active && !x.demo && noOk(String(x.reference_number || ''))).map((x: Any) => ({ no: x.reference_number, line: str(x.sealine, 8) }));
}
/* ===== نهاية المزوّد ===== */

async function pull(k: string) {
  const L = await listed(k); if (!L.length) return 0;
  const has = new Set((await db('acc_cont?select=no')).map((x: Any) => x.no)), add = L.filter((x) => !has.has(x.no));
  if (add.length) await db('acc_cont?on_conflict=no', { method: 'POST', headers: { Prefer: 'resolution=ignore-duplicates,return=minimal' }, body: JSON.stringify(add) });
  return add.length;
}
/* gap: أقل وقت بين تحديثين لنفس الحاوية (بالثواني) */
async function sync(k: string, gap: number, no: string | null = null) {
  const L: { no: string; line: string; fresh: boolean; age_h: number }[] = await rpc('acc_cont_claim', { p_no: no, p_gap: gap });
  let n = 0, err = '';
  for (const c of L) {
    try {
      let t = await stored(k, c.no);
      if (!t && c.fresh && c.age_h < 72) t = await fresh(k, c.no, c.line);
      if (t && t !== 'wait') { await save(c.no, t.line, t, null); n++ } else await save(c.no, '', null, t === 'wait' || c.age_h < 72 ? 'wait' : 'notfound');
    } catch (e) {
      const code = e instanceof Bad ? e.code : 'up'; if (!(e instanceof Bad)) console.error(c.no, e);
      err = code; await save(c.no, '', null, code);
      if (code === 'badkey' || code === 'dev' || code === 'rate') break;
    }
  }
  return { n, err };
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS });
  if (req.method !== 'POST') return out({ error: 'method' }, 405);
  let b: { op?: string; no?: string; line?: string; token?: string }; try { b = await req.json() } catch { return out({ error: 'body' }, 400) }
  try {
    if (b.op === 'tick') {
      const k = await key(); if (!k) return out({ ok: true });
      await sync(k, 3 * 3600); return out({ ok: true });
    }
    const jwt = (req.headers.get('Authorization') || '').replace(/^Bearer\s+/i, '');
    if (!jwt || !(await isOwner(jwt))) return out({ error: 'owner' }, 403);
    if (b.op === 'key') {
      const token = String(b.token || '').trim();
      if (!/^[\w.\-]{16,300}$/.test(token)) return out({ error: 'badkey' });
      const u = await usage(token);
      await db('acc_vault?on_conflict=name', { method: 'POST', headers: { Prefer: 'resolution=merge-duplicates,return=minimal' }, body: JSON.stringify({ name: 'traqo', v: { token }, updated_at: new Date().toISOString() }) });
      await pull(token); const r = await sync(token, 20); return out({ ok: true, ...r, usage: u });
    }
    const k = await key(); if (!k) return out({ ok: true, key: false });
    if (b.op === 'status') return out({ ok: true, key: true, usage: await usage(k) });
    if (b.op === 'sync') { const add = await pull(k); return out({ ok: true, key: true, add, ...(await sync(k, 60)) }) }
    if (b.op === 'add') {
      const no = String(b.no || '').toUpperCase().replace(/[^A-Z0-9]/g, ''), line = ['CMDU', 'MSCU'].includes(b.line || '') ? b.line! : '';
      if (!noOk(no)) return out({ error: 'badno' });
      const old = (await db(`acc_cont?no=eq.${no}&select=no,off,t`))[0];
      if (old && !old.off && old.t) return out({ error: 'dup' });
      const t = (await stored(k, no)) || (await fresh(k, no, line));
      if (!t) return out({ error: 'notfound' });
      await save(no, t === 'wait' ? line : t.line, t === 'wait' ? null : t, t === 'wait' ? 'wait' : null);
      if (old?.off) await db(`acc_cont?no=eq.${no}`, { method: 'PATCH', headers: { Prefer: 'return=minimal' }, body: '{"off":null}' });
      return out({ ok: true, no, wait: t === 'wait' });
    }
    return out({ error: 'op' }, 400);
  } catch (e) {
    if (e instanceof Bad) {
      if (e.code === 'limit') { try { return out({ error: 'limit', ...(await usage(await key())) }) } catch (_) { /* بلا تاريخ */ } }
      return out({ error: e.code, ...e.extra });
    }
    console.error(e); return out({ error: 'server' }, 500);
  }
});
