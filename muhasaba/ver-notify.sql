-- إشعار «نزلت نسخة جديدة» للمدير (2026-12-16).
-- خدمة acc-ver-check (supabase/functions) بتشتغل كل 5 دقايق (cron acc-ver-check) وبتقرا:
--   muhasaba/version.txt (نسخة التطبيق) + apk/muhasaba.txt (نسخة الأندرويد، بيكتبها apk.yml بعد ما ينجح البناء)
--   + muhasaba/whatsnew.txt (شو تغيّر). إذا تغيّر الرقم بتنادي هالدالة، وهي بتبعت عن طريق acc_notify_push (نوع upd).
-- أول مرة بتحفظ الرقم بس، بلا إشعار. الإشعار بيوصل للمدير بس (جرس + ntfy + جوجل).
create table if not exists public.acc_ver(k text primary key, v text not null, at timestamptz not null default now());
alter table public.acc_ver enable row level security;
revoke all on public.acc_ver from anon, authenticated;

create or replace function public.acc_ver_check(p_k text, p_v text, p_title text, p_body text, p_link text)
returns text language plpgsql security definer set search_path to '' as $$
declare old text;
begin
  p_v := btrim(coalesce(p_v, ''));
  if p_k not in ('web', 'apk') or p_v = '' or length(p_v) > 40 then return 'skip'; end if;
  select v into old from public.acc_ver where k = p_k;
  if old is null then insert into public.acc_ver(k, v) values (p_k, p_v); return 'seed'; end if;
  if old = p_v then return 'same'; end if;
  update public.acc_ver set v = p_v, at = now() where k = p_k;
  perform public.acc_notify_push('upd', left(p_title, 120), left(p_body, 400),
    case when p_link = 'apk' then 'apk' else 'upd' end, 'ver:' || p_k || ':' || p_v);
  return 'sent';
end $$;
revoke all on function public.acc_ver_check(text,text,text,text,text) from public, anon, authenticated;
grant execute on function public.acc_ver_check(text,text,text,text,text) to service_role;

-- select cron.schedule('acc-ver-check', '*/5 * * * *', $c$select net.http_post(url:='https://<project>.supabase.co/functions/v1/acc-ver-check', headers:='{...publishable key...}'::jsonb, body:='{}'::jsonb, timeout_milliseconds:=30000)$c$);
