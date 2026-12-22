// acc-push-send: بيبعت إشعارات acc_notify الجديدة عن طريق جوجل (Firebase FCM)، كل إشعار لموبايلات صاحبه بس:
// acc_push_targets(id) بترجّع أجهزة المدير إذا to_email فاضي، أو أجهزة هالموظف وحده.
// مفتاح جوجل سرّي: سام حطّه بإيده بأسرار Supabase باسم FCM_SA (ملف service account كامل). ما بينكتب بالمستودع.
// بيبعت بس الإشعارات اللي لسا ما انبعتت (fcm فاضي)، فما حدا بيقدر يبعت نص من عنده.
const SB = Deno.env.get('SUPABASE_URL')!;
const SK = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
const SA = Deno.env.get('FCM_SA') || '';
const H = { apikey: SK, Authorization: `Bearer ${SK}`, 'Content-Type': 'application/json' };

let tok = { t: '', exp: 0 };
const b64u = (b: ArrayBuffer | Uint8Array | string) => {
  const u = typeof b === 'string' ? new TextEncoder().encode(b) : new Uint8Array(b);
  let s = ''; for (const x of u) s += String.fromCharCode(x);
  return btoa(s).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
};
async function gToken(sa: any): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  if (tok.t && tok.exp > now + 120) return tok.t;
  const pem = String(sa.private_key).replace(/-----[^-]+-----/g, '').replace(/\s+/g, '');
  const der = Uint8Array.from(atob(pem), c => c.charCodeAt(0));
  const key = await crypto.subtle.importKey('pkcs8', der, { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' }, false, ['sign']);
  const head = b64u(JSON.stringify({ alg: 'RS256', typ: 'JWT' }));
  const body = b64u(JSON.stringify({ iss: sa.client_email, scope: 'https://www.googleapis.com/auth/firebase.messaging', aud: 'https://oauth2.googleapis.com/token', iat: now, exp: now + 3600 }));
  const sig = b64u(await crypto.subtle.sign('RSASSA-PKCS1-v1_5', key, new TextEncoder().encode(`${head}.${body}`)));
  const r = await fetch('https://oauth2.googleapis.com/token', { method: 'POST', headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({ grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion: `${head}.${body}.${sig}` }) });
  const j = await r.json();
  if (!r.ok || !j.access_token) throw new Error('oauth ' + r.status + ' ' + JSON.stringify(j).slice(0, 200));
  tok = { t: j.access_token, exp: now + (j.expires_in || 3600) };
  return tok.t;
}
const rest = (p: string, o: RequestInit = {}) => fetch(`${SB}/rest/v1/${p}`, { ...o, headers: { ...H, ...(o.headers || {}) } });

Deno.serve(async (req) => {
  try {
    let id = 0; try { id = +((await req.json()).id || 0) } catch (_) { /* بلا رقم: كل الجديد */ }
    const since = new Date(Date.now() - 3600e3).toISOString();
    const q = `acc_notify?fcm=is.null&kind=neq.due_m&at=gte.${encodeURIComponent(since)}${id ? `&id=eq.${id}` : ''}&select=id,title,body,link&order=id.asc&limit=20`;
    const L: any[] = await (await rest(q)).json();
    if (!Array.isArray(L) || !L.length) return Response.json({ sent: 0 });
    const mark = (nid: number, v: string, only = false) => rest(`acc_notify?id=eq.${nid}${only ? '&fcm=is.null' : ''}`, { method: 'PATCH', headers: { Prefer: 'return=representation' }, body: JSON.stringify({ fcm: v }) });
    if (!SA) { for (const n of L) await mark(n.id, 'nosa', true); return Response.json({ sent: 0, why: 'no FCM_SA' }); }
    const sa = JSON.parse(SA);
    let at = ''; const out: any[] = [];
    for (const n of L) {
      const c = await (await mark(n.id, 'sending', true)).json();
      if (!Array.isArray(c) || !c.length) continue; // حدا تاني بعته
      const T: any[] = await (await rest('rpc/acc_push_targets', { method: 'POST', body: JSON.stringify({ p_id: n.id }) })).json();
      if (!Array.isArray(T)) { await mark(n.id, 'notargets'); continue; }
      if (!T.length) { await mark(n.id, 'notoken'); continue; }
      if (!at) at = await gToken(sa);
      let ok = 0; const errs: string[] = [];
      for (const t of T) {
        const r = await fetch(`https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`, { method: 'POST', headers: { Authorization: `Bearer ${at}`, 'Content-Type': 'application/json' },
          body: JSON.stringify({ message: { token: t.token,
            // notification: جوجل نفسه بيعرض الإشعار حتى لو التطبيق مسكّر أو الموبايل (متل Honor) موقّفه بالخلفية
            notification: { title: n.title || 'شركة الثقة', body: n.body || '' },
            data: { id: String(n.id), title: n.title || '', body: n.body || '', link: n.link || 'list', nlink: n.link || 'list' },
            android: { priority: 'high', ttl: '86400s', notification: { icon: 'ic_ntf', color: '#1C3FA0', channel_id: 'thiqa_notify', sound: 'default', tag: 'n' + n.id, notification_priority: 'PRIORITY_HIGH' } } } }) });
        if (r.ok) { ok++; continue }
        const e = (await r.text()).slice(0, 300); errs.push(r.status + '');
        if (r.status === 404 || /UNREGISTERED|not a valid FCM registration token/.test(e)) await rest(`acc_push?token=eq.${encodeURIComponent(t.token)}`, { method: 'PATCH', body: JSON.stringify({ ok: false, last_err: e }) });
      }
      await mark(n.id, `ok:${ok}/${T.length}` + (errs.length ? ' err:' + errs.join(',') : ''));
      out.push({ id: n.id, ok });
    }
    return Response.json({ sent: out });
  } catch (e) {
    return Response.json({ error: String(e).slice(0, 300) }, { status: 500 });
  }
});
