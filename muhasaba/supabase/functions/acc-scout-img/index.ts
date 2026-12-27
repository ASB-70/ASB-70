// acc-scout-img: صورة صنف من الكشّاف بأكبر مقاس موجود عند المصدر، للتكبير والتحميل (المصغّرة بالقائمة من acc-scout-ar).
// GET ?k=<مفتاح>: المفتاح عشوائي لكل صنف، والرابط بيجي من جداولنا بس، فما حدا بيقدر يجيب من هون موقع تاني.
const SB = Deno.env.get('SUPABASE_URL')!, SK = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
const H = { apikey: SK, Authorization: 'Bearer ' + SK };
const no = (status: number) => new Response('', { status, headers: { 'Access-Control-Allow-Origin': '*', 'Cache-Control': 'no-store' } });

// الأكبر أول، والمصغّرة المجرّبة آخر شي. Shopify بالعرض، ووردبريس بلا المقاس بآخر الاسم، ييوو بلا التصغير، Home Istanbul الأصل بلا cache
function urls(u: string): string[] {
  const L = /cdn\.shopify\.com/.test(u) ? [u.replace(/([?&])width=\d+/, '$1width=2048')]
    : /\/wp-content\/uploads\//.test(u) ? [u.replace(/-\d+x\d+(\.\w+)(\?.*)?$/, '$1')]
    : /yiwugo\.com/.test(u) ? [u.replace(/\?x-oss-process=.*$/, '?x-oss-process=image/resize,m_lfit,h_2000,w_2000'), u.replace(/\?.*$/, '')]
    : /\/image\/cache\//.test(u) ? [u.replace('/image/cache/', '/image/').replace(/-\d+x\d+(\.\w+)$/, '$1')] : [];
  return [...L.filter((x) => x !== u), u];
}

Deno.serve(async (req) => {
  if (req.method !== 'GET') return no(405);
  const k = new URL(req.url).searchParams.get('k') || '';
  if (!/^[0-9a-f-]{36}$/.test(k)) return no(404);
  let url = '';
  for (const t of ['acc_scout_ar', 'acc_scout_yw', 'acc_scout_fac']) { if (url) break; const q = await fetch(`${SB}/rest/v1/${t}?select=img&k=eq.${k}`, { headers: H }); url = q.ok ? ((await q.json())[0] || {}).img || '' : '' }
  if (!/^https:\/\//.test(url)) return no(404);
  const L = urls(url);
  for (const u of L) try {
    const r = await fetch(u, { headers: { Accept: 'image/webp,image/jpeg,image/png' }, signal: AbortSignal.timeout(15000) });
    const t = (r.headers.get('content-type') || '').split(';')[0];
    if (!r.ok || !/^image\/(webp|jpeg|png|gif|avif)$/.test(t)) continue;
    const b = await r.arrayBuffer(); if (b.byteLength > 12e6) continue;
    // إذا الكبيرة ما ردّت هالمرة، المصغّرة بتنحفظ 10 دقايق بس
    const full = u !== url || L.length === 1;
    return new Response(b, { headers: { 'Content-Type': t, 'Cache-Control': full ? 'public, max-age=31536000, immutable' : 'public, max-age=600', 'Access-Control-Allow-Origin': '*', 'X-Content-Type-Options': 'nosniff' } });
  } catch (_) { /* منجرّب اللي بعدها */ }
  return no(502);
});
