-- الأجهزة المعتمدة + إيقاف الموظف (2026-12-25).
-- الفكرة: كل دخول (session) لازم يكون مربوط بجهاز معتمد. الفحص هون بالسيرفر، فما بينلف عليه من التطبيق.
-- كل الصلاحيات بتمر من acc_my_email(): إذا الجهاز مو معتمد بترجع فاضية، فما بيقرا ولا بيكتب شي.
-- المدير: كلمة السر + رمز Google بيكفوا (جهازه بيتسجّل لحاله)، فما بينقفل برّا أبداً.
-- طوارئ: لتوقيف المنع من Supabase ← SQL Editor:  update public.acc_dev_cfg set enforce = false;

create table if not exists public.acc_dev_cfg(id int primary key default 1 check (id = 1), enforce boolean not null default false, set_at timestamptz not null default now());
insert into public.acc_dev_cfg(id) values (1) on conflict do nothing;
create table if not exists public.acc_devices(
  id uuid primary key default gen_random_uuid(),
  email text not null,
  khash text,                       -- بصمة مفتاح سرّي محفوظ على الجهاز نفسه (المفتاح ما بينحفظ عنا)
  name text, ua text, ip text,
  st text not null default 'wait' check (st in ('wait','ok','no','out')),
  created_at timestamptz not null default now(),
  seen_at timestamptz not null default now(),
  dec_at timestamptz
);
create unique index if not exists acc_devices_key on public.acc_devices(email, khash) where khash is not null;
create table if not exists public.acc_dev_sess(
  sid uuid primary key,
  dev uuid not null references public.acc_devices(id),
  dead boolean not null default false,
  at timestamptz not null default now()
);
create index if not exists acc_dev_sess_dev on public.acc_dev_sess(dev);
alter table public.acc_dev_cfg enable row level security;
alter table public.acc_devices enable row level security;
alter table public.acc_dev_sess enable row level security;
revoke all on public.acc_dev_cfg, public.acc_devices, public.acc_dev_sess from public, anon, authenticated;

create or replace function public.acc_dev_sid() returns uuid
language sql stable set search_path to '' as $$ select nullif(auth.jwt()->>'session_id', '')::uuid $$;

-- هل هالدخول من جهاز مسموح؟ (دخول مطرود = ممنوع دايماً، حتى لو المنع مطفي)
create or replace function public.acc_dev_ok() returns boolean
language sql stable security definer set search_path to '' as $$
  select case
    when exists (select 1 from public.acc_dev_sess s where s.sid = public.acc_dev_sid() and s.dead) then false
    when auth.uid() = '7f945daa-6f7b-49c5-aa68-65801dae51c0'::uuid then true
    when not coalesce((select c.enforce from public.acc_dev_cfg c where c.id = 1), false) then true
    else exists (select 1 from public.acc_dev_sess s join public.acc_devices d on d.id = s.dev
                 where s.sid = public.acc_dev_sid() and d.st = 'ok' and d.email = lower(coalesce(auth.jwt()->>'email', ''))) end
$$;
revoke all on function public.acc_dev_ok() from public;
grant execute on function public.acc_dev_ok(), public.acc_dev_sid() to anon, authenticated, service_role;

create or replace function public.acc_my_email() returns text
language sql stable set search_path to '' as $$
  select case when coalesce(auth.jwt()->>'email', '') = '' then '' when public.acc_dev_ok() then lower(auth.jwt()->>'email') else '' end $$;

create or replace function public.acc_is_owner() returns boolean
language sql stable security definer set search_path to '' as $$
  select auth.uid() = '7f945daa-6f7b-49c5-aa68-65801dae51c0'::uuid and public.acc_mfa_ok() and public.acc_dev_ok()
$$;
create or replace function public.acc_is_seller() returns boolean
language sql stable security definer set search_path to '' as $$
  select exists(select 1 from public.acc_docs d where d.path = 'roles/' || nullif(public.acc_my_email(), '') and d.data->>'role' = 'sales') $$;
create or replace function public.acc_is_viewer() returns boolean
language sql stable security definer set search_path to '' as $$
  select exists(select 1 from public.acc_docs d where d.path = 'roles/' || nullif(public.acc_my_email(), '') and d.data->>'role' = 'view') $$;

-- سرعة: فحص الصلاحية مرة لكل طلب بدل مرة لكل سطر (نفس الصلاحية بالضبط)
alter policy acc_viewer_select on public.acc_docs using ((select public.acc_is_viewer()));
alter policy acc_seller_select on public.acc_docs using ((select public.acc_is_seller()) and (
  col in ('settings','pimg','sx')
  or (col = 'pend' and lower(coalesce(data->>'by', '')) = lower(coalesce((select auth.jwt()->>'email'), '')))
  or path in ('meta/products','meta/orders')
  or path = 'roles/' || lower(coalesce((select auth.jwt()->>'email'), ''))));

-- صور المواد: كانت الكتابة مسموحة لأي حساب داخل. صارت للمدير بس (الموظف أصلاً ما بيرفع من التطبيق)
alter policy prodimg_insert on storage.objects with check (bucket_id = 'prodimg' and (select public.acc_is_owner()));
alter policy prodimg_update on storage.objects using (bucket_id = 'prodimg' and (select public.acc_is_owner())) with check (bucket_id = 'prodimg' and (select public.acc_is_owner()));

create or replace function public.acc_dev_log(p_act text, p_what text, p_info jsonb) returns void
language plpgsql security definer set search_path to '' as $$
declare i text := 'dv' || replace(gen_random_uuid()::text, '-', '');
begin
  insert into public.acc_docs(path, col, data) values ('audit/' || i, 'audit', jsonb_build_object(
    't', to_char(now() at time zone 'utc', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'), 'act', p_act, 'what', p_what,
    'info', coalesce(p_info, '{}'::jsonb), 'dev', '', 'who', lower(coalesce(auth.jwt()->>'email', ''))));
end $$;
revoke all on function public.acc_dev_log(text, text, jsonb) from public, anon, authenticated;

-- الجهاز بيعرّف عن حاله: عند الفتح وكل دقيقة. بيرجع وضعه.
create or replace function public.acc_dev_hello(p_key text, p_name text default null) returns jsonb
language plpgsql security definer set search_path to '' as $$
declare
  em text := lower(coalesce(auth.jwt()->>'email', '')); v_sid uuid := public.acc_dev_sid(); kh text; own boolean; rl text; v_on boolean;
  s public.acc_dev_sess; d public.acc_devices; o public.acc_devices; hd jsonb := coalesce(nullif(current_setting('request.headers', true), ''), '{}')::jsonb;
  v_ip text; v_ua text; nm text := left(nullif(btrim(coalesce(p_name, '')), ''), 60); fresh boolean := false; n int; w int := 0;
begin
  if em = '' or v_sid is null then raise exception 'not allowed'; end if;
  if length(coalesce(p_key, '')) not between 32 and 200 then raise exception 'bad key'; end if;
  own := auth.uid() = '7f945daa-6f7b-49c5-aa68-65801dae51c0'::uuid;
  if own and not public.acc_mfa_ok() then raise exception 'not allowed'; end if;
  kh := encode(sha256(convert_to(p_key, 'UTF8')), 'hex');
  v_ip := left(coalesce(hd->>'cf-connecting-ip', btrim(split_part(coalesce(hd->>'x-forwarded-for', ''), ',', 1))), 60);
  v_ua := left(hd->>'user-agent', 300);
  select c.enforce into v_on from public.acc_dev_cfg c where c.id = 1;
  if own then rl := 'owner'; else select x.data->>'role' into rl from public.acc_docs x where x.path = 'roles/' || em; end if;
  if rl = 'off' then return jsonb_build_object('st', 'off', 'on', v_on, 'role', 'off'); end if;
  if rl is null then return jsonb_build_object('st', 'none', 'on', v_on, 'role', ''); end if;

  perform pg_advisory_xact_lock(hashtext('acc_dev:' || em));
  select * into s from public.acc_dev_sess x where x.sid = v_sid;
  if found and s.dead then return jsonb_build_object('st', 'out', 'on', v_on, 'role', rl); end if;
  if s.sid is not null then select * into d from public.acc_devices x where x.id = s.dev; end if;
  select * into o from public.acc_devices x where x.email = em and x.khash = kh;

  if d.id is not null and d.khash is null then
    -- جهاز سجّلناه من قبل من دخوله الموجود: هلق منربطه بمفتاحه
    if o.id is null then update public.acc_devices set khash = kh where id = d.id;
    else update public.acc_devices set st = case when d.st = 'ok' then 'ok' else st end where id = o.id; update public.acc_dev_sess set dev = o.id where sid = v_sid; d := o; end if;
  elsif d.id is null or d.khash <> kh then
    if o.id is not null then
      d := o;
      if d.st = 'out' then update public.acc_devices set st = case when own then 'ok' else 'wait' end, dec_at = null where id = d.id; fresh := true; end if;
    else
      select count(*) into n from public.acc_devices x where x.email = em and x.st = 'wait' and x.created_at > now() - interval '1 day';
      if n >= 20 then raise exception 'too many'; end if;
      insert into public.acc_devices(email, khash, name, ua, ip, st) values (em, kh, nm, v_ua, v_ip, case when own then 'ok' else 'wait' end) returning * into d;
      fresh := n < 5;
    end if;
    insert into public.acc_dev_sess(sid, dev) values (v_sid, d.id) on conflict (sid) do update set dev = excluded.dev;
  end if;
  update public.acc_devices set seen_at = now(), ip = coalesce(v_ip, ip), ua = coalesce(v_ua, ua), name = coalesce(nm, name) where id = d.id returning * into d;

  if fresh then
    begin
      perform public.acc_notify_push('dev',
        case when own then '📱 دخول جديد على حسابك' else '📱 جهاز جديد بدو يدخل بحساب ' || public.acc_notify_name(em) end,
        concat_ws(' · ', d.name, 'IP ' || d.ip, case when own then 'إذا مو إنت، افتح «الأجهزة» وطلّعه فوراً' else 'اكبس لتوافق أو ترفض' end),
        'dev', 'dev:' || d.id || ':' || extract(epoch from now())::bigint);
    exception when others then null; end;
  end if;
  if own then select count(*) into w from public.acc_devices x where x.st = 'wait'; end if;
  return jsonb_build_object('st', d.st, 'on', v_on, 'role', rl, 'id', d.id, 'w', w);
end $$;
revoke all on function public.acc_dev_hello(text, text) from public, anon;
grant execute on function public.acc_dev_hello(text, text) to authenticated;

-- بعد ما ينسكّر الدخول ما عاد في حساب نسأل فيه: الجهاز بيسأل بمفتاحه السرّي إذا انطرد، ليمسح المحفوظ عليه
create or replace function public.acc_dev_state(p_email text, p_key text) returns text
language sql stable security definer set search_path to '' as $$
  select coalesce((select case when (select x.data->>'role' from public.acc_docs x where x.path = 'roles/' || d.email) = 'off' then 'off' else d.st end
    from public.acc_devices d where d.email = lower(coalesce(p_email, '')) and length(coalesce(p_key, '')) >= 32
      and d.khash = encode(sha256(convert_to(p_key, 'UTF8')), 'hex')), '')
$$;
revoke all on function public.acc_dev_state(text, text) from public;
grant execute on function public.acc_dev_state(text, text) to anon, authenticated;

-- شاشة «الأجهزة» (المدير بس)
create or replace function public.acc_dev_list() returns jsonb
language plpgsql stable security definer set search_path to '' as $$
declare me uuid;
begin
  if not public.acc_is_owner() then raise exception 'not allowed'; end if;
  select s.dev into me from public.acc_dev_sess s where s.sid = public.acc_dev_sid();
  return jsonb_build_object('on', (select c.enforce from public.acc_dev_cfg c where c.id = 1),
    'devs', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'email', d.email, 'own', d.email = public.acc_my_email(), 'who', public.acc_notify_name(d.email),
        'name', d.name, 'ua', d.ua, 'ip', d.ip, 'st', d.st, 'at', d.created_at, 'seen', d.seen_at, 'me', d.id is not distinct from me) order by d.seen_at desc)
      from public.acc_devices d), '[]'::jsonb),
    -- دخلات بلا جهاز مسجّل (مثلاً المكتب أو لوحة المتجر، أو تطبيق قديم)
    'loose', coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'email', lower(u.email), 'own', u.id = auth.uid(), 'who', public.acc_notify_name(u.email), 'ua', a.user_agent, 'ip', host(a.ip),
        'at', a.created_at, 'seen', coalesce(a.refreshed_at at time zone 'utc', a.updated_at)) order by a.updated_at desc)
      from auth.sessions a join auth.users u on u.id = a.user_id where (a.not_after is null or a.not_after > now()) and not exists (select 1 from public.acc_dev_sess s where s.sid = a.id)), '[]'::jsonb));
end $$;
revoke all on function public.acc_dev_list() from public, anon;
grant execute on function public.acc_dev_list() to authenticated;

-- موافقة / رفض / طرد جهاز. الطرد: dead بتوقف البيانات فوراً، وnot_after بتمنع تجديد الدخول (بلا حذف)
create or replace function public.acc_dev_set(p_id uuid, p_st text) returns void
language plpgsql security definer set search_path to '' as $$
declare d public.acc_devices; a record;
begin
  if not public.acc_is_owner() then raise exception 'not allowed'; end if;
  if p_st not in ('ok','no','out') then raise exception 'bad st'; end if;
  select * into d from public.acc_devices where id = p_id for update;
  if not found then
    -- دخول بلا جهاز: بس طرد
    select s.id, lower(u.email) email, s.user_agent, host(s.ip) ip into a from auth.sessions s join auth.users u on u.id = s.user_id where s.id = p_id;
    if a.id is null or p_st <> 'out' then raise exception 'not found'; end if;
    insert into public.acc_devices(email, ua, ip, st, dec_at) values (a.email, a.user_agent, a.ip, 'out', now()) returning * into d;
    insert into public.acc_dev_sess(sid, dev, dead) values (a.id, d.id, true) on conflict (sid) do update set dead = true;
    update auth.sessions set not_after = now() where id = a.id;
  else
    if p_st = 'ok' and d.st not in ('wait','no') then raise exception 'bad st'; end if;
    -- المدير ما بيوافق على جهاز لحساب موقوف
    if p_st = 'ok' and exists (select 1 from public.acc_docs x where x.path = 'roles/' || d.email and x.data->>'role' = 'off') then raise exception 'off'; end if;
    update public.acc_devices set st = p_st, dec_at = now() where id = d.id;
    if p_st <> 'ok' then
      update public.acc_dev_sess set dead = true where dev = d.id;
      update auth.sessions set not_after = now() where id in (select s.sid from public.acc_dev_sess s where s.dev = d.id);
    end if;
  end if;
  perform public.acc_dev_log('dev', case p_st when 'ok' then 'موافقة على جهاز' when 'no' then 'رفض جهاز' else 'تطليع جهاز' end,
    jsonb_strip_nulls(jsonb_build_object('email', d.email, 'name', d.name, 'ip', d.ip)));
end $$;
revoke all on function public.acc_dev_set(uuid, text) from public, anon;
grant execute on function public.acc_dev_set(uuid, text) to authenticated;

-- تشغيل/إيقاف المنع
create or replace function public.acc_dev_enforce(p_on boolean) returns void
language plpgsql security definer set search_path to '' as $$
begin
  if not public.acc_is_owner() then raise exception 'not allowed'; end if;
  update public.acc_dev_cfg set enforce = coalesce(p_on, true), set_at = now() where id = 1;
  perform public.acc_dev_log('dev', case when coalesce(p_on, true) then 'تشغيل منع الأجهزة الغريبة' else 'إيقاف منع الأجهزة الغريبة' end, null);
end $$;
revoke all on function public.acc_dev_enforce(boolean) from public, anon;
grant execute on function public.acc_dev_enforce(boolean) to authenticated;

-- موظف ترك الشغل: بيطلع من كل أجهزته، وحسابه بيتسكّر، وسجلاته بتضل. p_on = false بيرجّعه (وجهازه بدو موافقة من جديد)
create or replace function public.acc_staff_stop(p_email text, p_on boolean default true) returns void
language plpgsql security definer set search_path to '' as $$
declare em text := lower(btrim(coalesce(p_email, ''))); r jsonb; uid uuid;
begin
  if not public.acc_is_owner() then raise exception 'not allowed'; end if;
  select x.data into r from public.acc_docs x where x.path = 'roles/' || em for update;
  if r is null then raise exception 'not found'; end if;
  select u.id into uid from auth.users u where lower(u.email) = em;
  if uid = '7f945daa-6f7b-49c5-aa68-65801dae51c0'::uuid then raise exception 'owner'; end if;
  if p_on then
    if r->>'role' = 'off' then return; end if;
    update public.acc_docs set data = r || jsonb_build_object('role', 'off', 'was', r->>'role', 'att', false, 'wasAtt', coalesce((r->>'att')::boolean, false), 'offAt', to_char(now() at time zone 'utc', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')) where path = 'roles/' || em;
    update public.acc_dev_sess s set dead = true from public.acc_devices d where d.id = s.dev and d.email = em;
    update public.acc_devices set st = 'out', dec_at = now() where email = em and st <> 'no';
    update public.acc_push set ok = false where lower(email) = em;
    if uid is not null then
      update auth.sessions set not_after = now() where user_id = uid;
      update auth.users set banned_until = now() + interval '50 years' where id = uid;
    end if;
  else
    if r->>'role' <> 'off' then return; end if;
    update public.acc_docs set data = (r - 'was' - 'wasAtt' - 'offAt') || jsonb_build_object('role', coalesce(r->>'was', 'sales'), 'att', coalesce((r->>'wasAtt')::boolean, false)) where path = 'roles/' || em;
    if uid is not null then update auth.users set banned_until = null where id = uid; end if;
  end if;
  perform public.acc_dev_log('role', case when p_on then 'إيقاف موظف' else 'رجوع موظف للشغل' end, jsonb_build_object('email', em, 'name', coalesce(r->>'name', '')));
end $$;
revoke all on function public.acc_staff_stop(text, boolean) from public, anon;
grant execute on function public.acc_staff_stop(text, boolean) to authenticated;
