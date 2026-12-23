// acc-scout-go: زر «جولة هلق» بشاشة الكشّاف، لصاحب الشركة بس.
// - المتاجر وسوق ييوو: بينادي acc-scout-ar بمفتاح السيرفر (بلا صرف).
// - المنافسين بسوريا: مهمة مجدولة بـ Claude، إلها مفتاح تشغيل خاص. المفتاح بينحفظ بـ acc_vault المقفول، وما بيقدر يعمل شي غير تشغيل هالمهمة.
// - الحماية من الكبس المتكرر بالسيرفر (acc_scout_claim): جولة منافسين وحدة بالساعة، و3 باليوم.
const SB = Deno.env.get('SUPABASE_URL')!;
const SK = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
const AK = Deno.env.get('SUPABASE_ANON_KEY') || 'sb_publishable_UpaManLT8I-L0lcQi53BaQ_Y52DzNpt'; // مفتاح عام مو سر
const NAME = 'scout-fire', FIRE = 'https://api.anthropic.com/v1/claude_code/routines/trig_01LjZjhoGLz4X4i13jxThVtn/fire';
const CORS = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'authorization, apikey, content-type', 'Access-Control-Allow-Methods': 'POST, OPTIONS' };
const out = (b: unknown, s = 200) => new Response(JSON.stringify(b), { status: s, headers: { ...CORS, 'Content-Type': 'application/json' } });
const H = { apikey: SK, Authorization: 'Bearer ' + SK, 'Content-Type': 'application/json' };
const rpc = async (f: string, b: unknown) => { const r = await fetch(`${SB}/rest/v1/rpc/${f}`, { method: 'POST', headers: H, body: JSON.stringify(b) }); if (!r.ok) throw new Error(f + ' ' + r.status); return r.status === 204 ? null : r.json() };

async function isOwner(jwt: string) {
  const r = await fetch(`${SB}/rest/v1/rpc/acc_is_owner`, { method: 'POST', headers: { apikey: AK, Authorization: 'Bearer ' + jwt, 'Content-Type': 'application/json' }, body: '{}' });
  return r.ok && (await r.json()) === true;
}
async function key(): Promise<string> {
  const r = await fetch(`${SB}/rest/v1/acc_vault?name=eq.${NAME}&select=v`, { headers: H });
  if (!r.ok) throw new Error('vault ' + r.status);
  return (await r.json())[0]?.v?.token || '';
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS });
  if (req.method !== 'POST') return out({ error: 'method' }, 405);
  const jwt = (req.headers.get('Authorization') || '').replace(/^Bearer\s+/i, '');
  if (!jwt || !(await isOwner(jwt))) return out({ error: 'owner' }, 403);
  let b: { op?: string; token?: string; all?: boolean }; try { b = await req.json() } catch { return out({ error: 'body' }, 400) }
  try {
    if (b.op === 'status') return out({ ok: true, key: !!(await key()) });
    if (b.op === 'key') {
      const token = String(b.token || '').trim();
      if (!/^sk-ant-oat01-[\w-]{20,300}$/.test(token)) return out({ error: 'bad' }, 400);
      const r = await fetch(`${SB}/rest/v1/acc_vault?on_conflict=name`, { method: 'POST', headers: { ...H, Prefer: 'resolution=merge-duplicates,return=minimal' }, body: JSON.stringify({ name: NAME, v: { token }, updated_at: new Date().toISOString() }) });
      return r.ok ? out({ ok: true }) : out({ error: 'server' }, 500);
    }
    if (b.op === 'go') {
      // المتاجر بتمشي لحالها بالخلفية، والبرنامج بيشوف النتيجة من الجدول
      // deno-lint-ignore no-explicit-any
      (globalThis as any).EdgeRuntime.waitUntil(fetch(`${SB}/functions/v1/acc-scout-ar`, { method: 'POST', headers: H, body: '{}' }).then((r) => r.text()).catch((e) => console.error('stores', e)));
      if (!b.all) return out({ ok: true });
      const token = await key(); if (!token) return out({ ok: true, comp: 'key' });
      const c = await rpc('acc_scout_claim', {}) as { id?: number; next?: string };
      if (!c.id) return out({ ok: true, comp: 'wait', next: c.next });
      let st = 0;
      try { st = (await fetch(FIRE, { method: 'POST', headers: { Authorization: 'Bearer ' + token, 'anthropic-version': '2026-10-21', 'Content-Type': 'application/json' }, body: '{}', signal: AbortSignal.timeout(30000) })).status } catch (e) { console.error('fire', e) }
      if (st === 200) return out({ ok: true, comp: 'ok' });
      // انقطع الاتصال = ممكن تكون اشتغلت، فمنخلّيها محسوبة. جواب رفض واضح = ما انحسبت
      if (st) await rpc('acc_scout_unclaim', { p_id: c.id, p_err: 'HTTP ' + st });
      return out({ ok: true, comp: st === 401 || st === 403 || st === 404 ? 'badkey' : st === 429 ? 'limit' : 'fail' });
    }
    return out({ error: 'op' }, 400);
  } catch (e) { console.error(e); return out({ error: 'server' }, 500) }
});
