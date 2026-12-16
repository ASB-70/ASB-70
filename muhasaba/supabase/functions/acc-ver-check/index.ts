// acc-ver-check: كل 5 دقايق منطّل على رقم النسخة المنشورة (موقع التطبيق + الـAPK).
// إذا تغيّر الرقم، الدالة public.acc_ver_check بتبعت إشعار للمدير بس (جرس التطبيق + ntfy + جوجل).
// شو تغيّر: من ملف muhasaba/whatsnew.txt، كل سطر «الرقم | شو تغيّر».
const SB = Deno.env.get('SUPABASE_URL')!;
const SK = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
const SITE = 'https://asb-70.github.io/ASB-70/';

async function get(path: string): Promise<string> {
  try {
    const r = await fetch(SITE + path + '?t=' + Date.now(), { headers: { 'Cache-Control': 'no-cache' }, signal: AbortSignal.timeout(15000) });
    return r.ok ? (await r.text()) : '';
  } catch (_) { return '' }
}

/* السطر اللي بيبلّش بالرقم المطلوب: «20261216-1210 | نشرة الأسعار ...» */
function note(all: string, key: string): string {
  for (const l of all.split(/\r?\n/)) {
    const i = l.indexOf('|');
    if (i > 0 && l.slice(0, i).trim() === key) return l.slice(i + 1).trim();
  }
  return '';
}

async function check(k: string, v: string, title: string, body: string, link: string) {
  const r = await fetch(`${SB}/rest/v1/rpc/acc_ver_check`, {
    method: 'POST', headers: { apikey: SK, Authorization: 'Bearer ' + SK, 'Content-Type': 'application/json' },
    body: JSON.stringify({ p_k: k, p_v: v, p_title: title, p_body: body, p_link: link }),
  });
  return r.ok ? await r.json() : 'err ' + r.status;
}

Deno.serve(async () => {
  const [web, apk, news] = await Promise.all([get('muhasaba/version.txt'), get('apk/muhasaba.txt'), get('muhasaba/whatsnew.txt')]);
  const out: Record<string, unknown> = {};
  const w = web.trim();
  if (/^\d{8}-\d{4}$/.test(w)) {
    out.web = await check('web', w, '🆕 نزلت نسخة جديدة من التطبيق',
      (note(news, w) || 'تحسينات وتصليحات') + '\nاكبس هون ليتحدّث التطبيق.', 'upd');
  }
  const a = apk.trim().split(/\s+/)[0] || '';
  if (/^\d+(\.\d+)+$/.test(a)) {
    out.apk = await check('apk', a, '📱 نزل تطبيق أندرويد جديد ' + a,
      (note(news, 'apk ' + a) || 'نسخة أندرويد أحدث') + '\nاكبس هون لتنزّلها.', 'apk');
  }
  return new Response(JSON.stringify(out), { headers: { 'Content-Type': 'application/json' } });
});
