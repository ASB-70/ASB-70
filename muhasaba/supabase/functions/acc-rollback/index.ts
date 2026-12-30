// acc-rollback: زر «رجوع لنسخة سابقة» (سام 2026-12-30). لصاحب الشركة بس (acc_is_owner ومعها الخطوة الثانية).
// - op=list: آخر النسخ اللي نزلت على main (دمج طلب أو رجوع سابق).
// - op=go {sha, v}: بيحط ملفات البرنامج القديمة (index.html و sw.js) على main برقم نسخة جديد أعلى من الحالي، لأنه الأجهزة ما بتقبل إلا رقم أعلى.
//   بيانات البرنامج بقاعدة البيانات ما بتنلمس أبداً، بس شكل البرنامج وكوده.
// - مفتاح GitHub هو نفسه تبع نشر المتجر (acc_vault / store-gh) وما بيطلع من السيرفر.
const SB = Deno.env.get('SUPABASE_URL')!;
const SK = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
const AK = Deno.env.get('SUPABASE_ANON_KEY') || 'sb_publishable_UpaManLT8I-L0lcQi53BaQ_Y52DzNpt'; // مفتاح عام مو سر
const API = 'https://api.github.com/repos/ASB-70/ASB-70', D = 'muhasaba/', VR = /^\d{8}-\d{4}$/, BR = /const BUILD='(\d{8}-\d{4})'/;
const CORS = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'authorization, apikey, content-type', 'Access-Control-Allow-Methods': 'POST, OPTIONS' };
const out = (b: unknown, s = 200) => new Response(JSON.stringify(b), { status: s, headers: { ...CORS, 'Content-Type': 'application/json' } });
class Bad extends Error { c: string; s: number; constructor(c: string, s = 502) { super(c); this.c = c; this.s = s } }

async function isOwner(jwt: string) {
  const r = await fetch(`${SB}/rest/v1/rpc/acc_is_owner`, { method: 'POST', headers: { apikey: AK, Authorization: 'Bearer ' + jwt, 'Content-Type': 'application/json' }, body: '{}' });
  return r.ok && (await r.json()) === true;
}
async function key() {
  const r = await fetch(`${SB}/rest/v1/acc_vault?name=eq.store-gh&select=v`, { headers: { apikey: SK, Authorization: 'Bearer ' + SK } });
  const v = r.ok ? (await r.json())[0]?.v : null; if (!v?.token) throw new Bad('enroll', 409); return v.token as string;
}
const mk = (token: string) => {
  const h = { Authorization: 'Bearer ' + token, Accept: 'application/vnd.github+json', 'X-GitHub-Api-Version': '2022-11-28', 'User-Agent': 'thiqa-acc' };
  const chk = (r: Response) => { if (r.status === 401) throw new Bad('token', 409); if (!r.ok) throw new Bad('github ' + r.status); return r };
  return {
    get: async (p: string) => chk(await fetch(API + p, { headers: h })).json(),
    raw: async (f: string, ref: string) => chk(await fetch(`${API}/contents/${D}${f}?ref=${ref}`, { headers: { ...h, Accept: 'application/vnd.github.raw+json' } })).text(),
    send: async (m: string, p: string, b: unknown) => chk(await fetch(API + p, { method: m, headers: { ...h, 'Content-Type': 'application/json' }, body: JSON.stringify(b) })).json(),
  };
};
// رقم أعلى من الحالي دايماً: وقت دمشق هلق، أو الرقم الحالي + دقيقة إذا كان سابق الوقت
function nextVer(cur: string) {
  const f = (d: Date) => d.toISOString().slice(0, 16).replace(/[-:]/g, '').replace('T', '-');
  const now = f(new Date(Date.now() + 3 * 3600e3)); if (now > cur) return now;
  const [, y, m, d, h, i] = /^(\d{4})(\d\d)(\d\d)-(\d\d)(\d\d)$/.exec(cur)!.map(Number);
  return f(new Date(Date.UTC(y, m - 1, d, h, i) + 60e3));
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS });
  if (req.method !== 'POST') return out({ error: 'method' }, 405);
  const jwt = (req.headers.get('Authorization') || '').replace(/^Bearer\s+/i, '');
  if (!jwt || !(await isOwner(jwt))) return out({ error: 'owner' }, 403);
  let b: any; try { b = await req.json() } catch { return out({ error: 'body' }, 400) }
  try {
    const g = mk(await key());
    const cur = (await g.raw('version.txt', 'main')).trim(); if (!VR.test(cur)) throw new Bad('version');
    if (b.op === 'list') {
      const C = (await g.get('/commits?sha=main&per_page=100')).filter((c: any) => c.parents?.length > 1 && /^Merge pull request /.test(c.commit.message) || /^رجوع لنسخة /.test(c.commit.message)).slice(0, 14);
      const V = await Promise.all(C.map((c: any) => g.raw('version.txt', c.sha).then((t) => t.trim()).catch(() => '')));
      const what: Record<string, string> = {};
      for (const l of (await g.raw('whatsnew.txt', 'main')).split('\n')) { const m = /^(\d{8}-\d{4}) \| (.+)$/.exec(l); if (m) what[m[1]] = m[2] }
      const seen = new Set([cur]), L: unknown[] = [];
      C.forEach((c: any, i: number) => { const v = V[i]; if (VR.test(v) && v < cur && !seen.has(v)) { seen.add(v); L.push({ v, sha: c.sha, at: c.commit.committer.date, what: (what[v] || '').slice(0, 200) }) } });
      return out({ ok: true, cur, list: L.slice(0, 6) });
    }
    if (b.op === 'go') {
      const sha = String(b.sha || ''); if (!/^[0-9a-f]{40}$/.test(sha)) return out({ error: 'bad' }, 400);
      // لازم تكون نسخة نزلت فعلاً على main
      const cmp = await g.get(`/compare/${sha}...main?per_page=1`); if (cmp.status !== 'ahead') return out({ error: 'bad' }, 400);
      const [html, sw, news] = await Promise.all([g.raw('index.html', sha), g.raw('sw.js', sha), g.raw('whatsnew.txt', 'main')]);
      const old = BR.exec(html)?.[1]; if (!old || html.length < 500000 || !html.trimEnd().endsWith('</html>') || old !== b.v) return out({ error: 'bad' }, 400);
      const v = nextVer(cur), i = news.search(/^\d{8}-\d{4} \|/m), line = `${v} | ↩️ رجع البرنامج لنسخة ${old} لأنه الجديدة كان فيها مشكلة. حساباتك ما تغيّر عليها شي\n`;
      const head = (await g.get('/git/ref/heads/main')).object.sha, base = (await g.get('/git/commits/' + head)).tree.sha;
      const F: Record<string, string> = { 'index.html': html.replace(BR, `const BUILD='${v}'`), 'sw.js': sw, 'version.txt': v + '\n', 'whatsnew.txt': i < 0 ? news + line : news.slice(0, i) + line + news.slice(i) };
      const tree = await Promise.all(Object.entries(F).map(async ([p, content]) => ({ path: D + p, mode: '100644', type: 'blob', sha: (await g.send('POST', '/git/blobs', { content, encoding: 'utf-8' })).sha })));
      const t = await g.send('POST', '/git/trees', { base_tree: base, tree });
      if (b.dry) return out({ ok: true, dry: true, v, old, tree: t.sha });
      const c = await g.send('POST', '/git/commits', { message: `رجوع لنسخة ${old} من زر البرنامج (BUILD ${v})`, tree: t.sha, parents: [head] });
      await g.send('PATCH', '/git/refs/heads/main', { sha: c.sha, force: false }); // إذا حدا نشر بنفس اللحظة بيرفض وما بيكتب فوقه
      return out({ ok: true, v, old });
    }
    return out({ error: 'op' }, 400);
  } catch (e) { if (e instanceof Bad) return out({ error: e.c }, e.s); console.error(e); return out({ error: 'server' }, 500) }
});
