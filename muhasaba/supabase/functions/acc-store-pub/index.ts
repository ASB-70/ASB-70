// acc-store-pub: نشر تحديث المتجر الإلكتروني من برنامج المحاسبة بلا كلمة سر كل مرة.
// - مفتاح GitHub بينحفظ هون بالسيرفر (جدول acc_vault المقفول، ما حدا بيقدر يقراه غير السيرفر نفسه).
// - أول مرة بس: صاحب الشركة بيكتب كلمة السر، البرنامج بيفك المفتاح عنده وبيبعته لهون (op=enroll).
// - بعدها: البصمة عالجوال + جلسة صاحب الشركة = نشر (op=pub). الموظفين ما بيقدروا أبداً.
// - النشر محصور بملفين بس: site.json و imgs.json بمستودع ASB-70/ASB-70.
const SB = Deno.env.get('SUPABASE_URL')!;
const SK = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
const AK = Deno.env.get('SUPABASE_ANON_KEY') || 'sb_publishable_UpaManLT8I-L0lcQi53BaQ_Y52DzNpt'; // مفتاح عام مو سر
const OWNER = 'ASB-70', REPO = 'ASB-70', FILES = new Set(['site.json', 'imgs.json']), NAME = 'store-gh';
const CORS = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'authorization, apikey, content-type', 'Access-Control-Allow-Methods': 'POST, OPTIONS' };
const out = (b: unknown, s = 200) => new Response(JSON.stringify(b), { status: s, headers: { ...CORS, 'Content-Type': 'application/json' } });

async function isOwner(jwt: string) {
  const r = await fetch(`${SB}/rest/v1/rpc/acc_is_owner`, { method: 'POST', headers: { apikey: AK, Authorization: 'Bearer ' + jwt, 'Content-Type': 'application/json' }, body: '{}' });
  return r.ok && (await r.json()) === true;
}
const vh = { apikey: SK, Authorization: 'Bearer ' + SK, 'Content-Type': 'application/json' };
async function vaultGet() {
  const r = await fetch(`${SB}/rest/v1/acc_vault?name=eq.${NAME}&select=v`, { headers: vh });
  if (!r.ok) throw new Error('vault ' + r.status);
  const a = await r.json(); return a[0]?.v as { token: string, branch: string } | undefined;
}
async function vaultSet(v: unknown) {
  const r = await fetch(`${SB}/rest/v1/acc_vault?on_conflict=name`, { method: 'POST', headers: { ...vh, Prefer: 'resolution=merge-duplicates,return=minimal' }, body: JSON.stringify({ name: NAME, v, updated_at: new Date().toISOString() }) });
  if (!r.ok) throw new Error('vault ' + r.status);
}
const gh = (token: string) => ({ Authorization: 'Bearer ' + token, Accept: 'application/vnd.github+json', 'X-GitHub-Api-Version': '2022-11-28', 'User-Agent': 'thiqa-acc' });
const U = (p: string) => `https://api.github.com/repos/${OWNER}/${REPO}/contents/${p}`;
function b64(s: string) { const u = new TextEncoder().encode(s); let o = ''; for (let i = 0; i < u.length; i += 32768) o += String.fromCharCode(...u.subarray(i, i + 32768)); return btoa(o); }

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS });
  if (req.method !== 'POST') return out({ error: 'method' }, 405);
  const jwt = (req.headers.get('Authorization') || '').replace(/^Bearer\s+/i, '');
  if (!jwt || !(await isOwner(jwt))) return out({ error: 'owner' }, 403);
  let b: any; try { b = await req.json() } catch { return out({ error: 'body' }, 400) }
  try {
    if (b.op === 'status') { const v = await vaultGet(); return out({ ok: true, enrolled: !!v }) }
    if (b.op === 'enroll') {
      const token = String(b.token || ''), branch = String(b.branch || 'main');
      if (b.owner !== OWNER || b.repo !== REPO || !/^[\w./-]{1,60}$/.test(branch) || token.length < 20 || token.length > 300) return out({ error: 'bad' }, 400);
      const r = await fetch(`https://api.github.com/repos/${OWNER}/${REPO}`, { headers: gh(token) });
      if (!r.ok) return out({ error: 'github', status: r.status }, 400);
      const j = await r.json(); if (!j.permissions?.push) return out({ error: 'nopush' }, 400);
      await vaultSet({ token, branch }); return out({ ok: true });
    }
    if (b.op === 'pub') {
      const v = await vaultGet(); if (!v) return out({ error: 'enroll' }, 409);
      const files = Array.isArray(b.files) ? b.files : [];
      if (!files.length || files.some((f: any) => !FILES.has(f?.p) || typeof f.text !== 'string')) return out({ error: 'bad' }, 400);
      for (const f of files) JSON.parse(f.text); // لازم يكون JSON سليم قبل ما ينكتب عالمتجر
      const msg = String(b.msg || 'تحديث المتجر من برنامج المحاسبة').slice(0, 200), H = gh(v.token);
      for (const f of files) {
        const s = await fetch(U(f.p) + '?ref=' + encodeURIComponent(v.branch), { headers: H });
        if (s.status === 401) return out({ error: 'token' }, 409);
        if (!s.ok && s.status !== 404) return out({ error: 'github', status: s.status }, 502);
        const body: Record<string, string> = { message: msg, content: b64(f.text), branch: v.branch };
        if (s.ok) body.sha = (await s.json()).sha;
        const w = await fetch(U(f.p), { method: 'PUT', headers: { ...H, 'Content-Type': 'application/json' }, body: JSON.stringify(body) });
        if (w.status === 401) return out({ error: 'token' }, 409);
        if (!w.ok) return out({ error: 'github', status: w.status, p: f.p }, 502);
      }
      return out({ ok: true });
    }
    return out({ error: 'op' }, 400);
  } catch (e) { console.error(e); return out({ error: 'server' }, 500) }
});
