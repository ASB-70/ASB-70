// acc-store-pub: نشر المتجر من برنامج المحاسبة ومن صفحة الإدارة (admin.html). مفتاح GitHub ما بيطلع من السيرفر أبداً.
// - مفتاح GitHub بينحفظ هون بالسيرفر (جدول acc_vault المقفول، ما حدا بيقدر يقراه غير السيرفر نفسه).
// - تبديل المفتاح: صاحب الشركة بيكتبه مرة وحدة بصفحة الإدارة ← الإعدادات (op=enroll)، وما في طريقة لقراءته بعدها.
// - كل العمليات لصاحب الشركة بس (acc_is_owner، ومعها الخطوة الثانية إذا مفعّلة). الموظفين ما بيقدروا أبداً.
// - النشر محصور بـ site.json و imgs.json (op=pub) و price-list.pdf (op=pdf) بمستودع ASB-70/ASB-70.
// - get بيرجّع آخر نسخة من ملف المتجر مع رقمها (X-Sha)، و pub مع sha بيرفض إذا حدا نشر بعدها. stock = مخزون صفحة الإدارة.
const SB = Deno.env.get('SUPABASE_URL')!;
const SK = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
const AK = Deno.env.get('SUPABASE_ANON_KEY') || 'sb_publishable_UpaManLT8I-L0lcQi53BaQ_Y52DzNpt'; // مفتاح عام مو سر
const OWNER = 'ASB-70', REPO = 'ASB-70', FILES = new Set(['site.json', 'imgs.json']), NAME = 'store-gh', STOCK = 'admin-stock';
const CORS = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'authorization, apikey, content-type', 'Access-Control-Allow-Methods': 'POST, OPTIONS', 'Access-Control-Expose-Headers': 'X-Sha' };
const out = (b: unknown, s = 200) => new Response(JSON.stringify(b), { status: s, headers: { ...CORS, 'Content-Type': 'application/json' } });

async function isOwner(jwt: string) {
  const r = await fetch(`${SB}/rest/v1/rpc/acc_is_owner`, { method: 'POST', headers: { apikey: AK, Authorization: 'Bearer ' + jwt, 'Content-Type': 'application/json' }, body: '{}' });
  return r.ok && (await r.json()) === true;
}
const vh = { apikey: SK, Authorization: 'Bearer ' + SK, 'Content-Type': 'application/json' };
async function vaultGet(name = NAME) {
  const r = await fetch(`${SB}/rest/v1/acc_vault?name=eq.${name}&select=v`, { headers: vh });
  if (!r.ok) throw new Error('vault ' + r.status);
  const a = await r.json(); return a[0]?.v;
}
async function vaultSet(v: unknown, name = NAME) {
  const r = await fetch(`${SB}/rest/v1/acc_vault?on_conflict=name`, { method: 'POST', headers: { ...vh, Prefer: 'resolution=merge-duplicates,return=minimal' }, body: JSON.stringify({ name, v, updated_at: new Date().toISOString() }) });
  if (!r.ok) throw new Error('vault ' + r.status);
}
const gh = (token: string) => ({ Authorization: 'Bearer ' + token, Accept: 'application/vnd.github+json', 'X-GitHub-Api-Version': '2022-11-28', 'User-Agent': 'thiqa-acc' });
const API = `https://api.github.com/repos/${OWNER}/${REPO}`, U = (p: string) => `${API}/contents/${p}`;
function b64(s: string) { const u = new TextEncoder().encode(s); let o = ''; for (let i = 0; i < u.length; i += 32768) o += String.fromCharCode(...u.subarray(i, i + 32768)); return btoa(o); }
class Bad extends Error { constructor(public b: Record<string, unknown>, public s: number) { super(String(b.error)) } }
async function shaOf(v: any, p: string): Promise<string | null> {
  const s = await fetch(U(p) + '?ref=' + encodeURIComponent(v.branch), { headers: gh(v.token) });
  if (s.status === 401) throw new Bad({ error: 'token' }, 409);
  if (s.status === 404) return null;
  if (!s.ok) throw new Bad({ error: 'github', status: s.status }, 502);
  return (await s.json()).sha;
}
// want: رقم النسخة اللي فتحها صاحب الشركة. إذا تغيّرت من بعدها ما منكتب فوقها
async function put(v: any, p: string, content: string, msg: string, want?: string) {
  const cur = await shaOf(v, p); if (want && cur && cur !== want) throw new Bad({ error: 'changed', p }, 409);
  const body: Record<string, string> = { message: msg, content, branch: v.branch }; if (cur) body.sha = cur;
  const w = await fetch(U(p), { method: 'PUT', headers: { ...gh(v.token), 'Content-Type': 'application/json' }, body: JSON.stringify(body) });
  if (w.status === 401) throw new Bad({ error: 'token' }, 409);
  if (w.status === 409) throw new Bad({ error: 'changed', p }, 409);
  if (!w.ok) throw new Bad({ error: 'github', status: w.status, p }, 502);
  return (await w.json()).content.sha as string;
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS });
  if (req.method !== 'POST') return out({ error: 'method' }, 405);
  const jwt = (req.headers.get('Authorization') || '').replace(/^Bearer\s+/i, '');
  if (!jwt || !(await isOwner(jwt))) return out({ error: 'owner' }, 403);
  let b: any; try { b = await req.json() } catch { return out({ error: 'body' }, 400) }
  try {
    if (b.op === 'status') { const v = await vaultGet(); return out({ ok: true, enrolled: !!v, exp: v?.exp || null, at: v?.at || null }) }
    if (b.op === 'enroll') {
      const token = String(b.token || ''), branch = String(b.branch || 'main');
      if (b.owner !== OWNER || b.repo !== REPO || !/^[\w./-]{1,60}$/.test(branch) || token.length < 20 || token.length > 300) return out({ error: 'bad' }, 400);
      const r = await fetch(API, { headers: gh(token) });
      if (!r.ok) return out({ error: 'github', status: r.status }, 400);
      const j = await r.json(); if (!j.permissions?.push) return out({ error: 'nopush' }, 400);
      // تجربة كتابة حقيقية ما بتغيّر شي بالموقع: قطعة صغيرة مو مربوطة بأي ملف
      const t = await fetch(API + '/git/blobs', { method: 'POST', headers: { ...gh(token), 'Content-Type': 'application/json' }, body: JSON.stringify({ content: 'ok', encoding: 'utf-8' }) });
      if (!t.ok) return out({ error: 'nopush' }, 400);
      const e = Date.parse((r.headers.get('github-authentication-token-expiration') || '').replace(' UTC', 'Z').replace(' ', 'T')), exp = isNaN(e) ? null : new Date(e).toISOString();
      await vaultSet({ token, branch, exp, at: new Date().toISOString() }); return out({ ok: true, exp });
    }
    if (b.op === 'stock-get') return out({ ok: true, stock: (await vaultGet(STOCK)) || {} });
    if (b.op === 'stock-set') {
      const o = b.stock; if (!o || typeof o !== 'object' || Array.isArray(o)) return out({ error: 'bad' }, 400);
      const k = Object.keys(o); if (k.length > 20000 || k.some((x) => x.length > 60 || typeof o[x] !== 'number' || !(o[x] >= 0))) return out({ error: 'bad' }, 400);
      await vaultSet(o, STOCK); return out({ ok: true });
    }
    if (b.op === 'get' || b.op === 'pub' || b.op === 'pdf') {
      const v = await vaultGet(); if (!v) return out({ error: 'enroll' }, 409);
      const msg = String(b.msg || 'تحديث المتجر من برنامج المحاسبة').slice(0, 200);
      if (b.op === 'get') {
        if (!FILES.has(b.p)) return out({ error: 'bad' }, 400);
        const sha = await shaOf(v, b.p); if (!sha) return out({ error: 'missing', p: b.p }, 404);
        const f = await fetch(`${API}/git/blobs/${sha}`, { headers: { ...gh(v.token), Accept: 'application/vnd.github.raw+json' } });
        if (!f.ok) return out({ error: 'github', status: f.status, p: b.p }, 502);
        return new Response(f.body, { headers: { ...CORS, 'Content-Type': 'application/json; charset=utf-8', 'X-Sha': sha } });
      }
      if (b.op === 'pdf') {
        if (typeof b.b64 !== 'string' || !b.b64.startsWith('JVBERi') || b.b64.length > 30e6) return out({ error: 'bad' }, 400);
        await put(v, 'price-list.pdf', b.b64, msg); return out({ ok: true });
      }
      const files = Array.isArray(b.files) ? b.files : [];
      if (!files.length || files.some((f: any) => !FILES.has(f?.p) || typeof f.text !== 'string')) return out({ error: 'bad' }, 400);
      for (const f of files) JSON.parse(f.text); // لازم يكون JSON سليم قبل ما ينكتب عالمتجر
      const sha: Record<string, string> = {};
      for (const f of files) sha[f.p] = await put(v, f.p, b64(f.text), msg, typeof f.sha === 'string' ? f.sha : undefined);
      return out({ ok: true, sha });
    }
    return out({ error: 'op' }, 400);
  } catch (e) { if (e instanceof Bad) return out(e.b, e.s); console.error(e); return out({ error: 'server' }, 500) }
});
