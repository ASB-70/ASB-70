-- 👆 تسجيل الدوام بالبصمة (2026-12-13، مطبّق على السيرفر بعد نسخة احتياطية #65)
-- الموظف بيبصم حضور وانصراف، والوقت بياخده السيرفر. الموظف بيسجّل حالو بس (عن طريق الدوال)، ما بيعدّل ولا بيمحي، وصاحب الشركة بس بيشوف الكل.
create table if not exists public.acc_att(
  email text not null, day date not null, kind text not null check (kind in ('in','out')),
  at timestamptz not null default now(), lat double precision, lng double precision, acc real,
  claim text, note text, ok text, dec_at timestamptz, off_at timestamptz, trust boolean,
  primary key (email, day, kind));
alter table public.acc_att enable row level security;
revoke all on public.acc_att from anon;
revoke insert, update, delete, truncate on public.acc_att from authenticated;
grant select on public.acc_att to authenticated;
drop policy if exists acc_att_select on public.acc_att;
create policy acc_att_select on public.acc_att for select to authenticated
  using (public.acc_is_owner() or email = public.acc_my_email());
-- الدوال المطبّقة: acc_now() وقت السيرفر، acc_att_mark3(kind, lat, lng, acc, claim, note, off, trust) تسجيل بصمة
-- (claim = وقت كتبه الموظف بإيدو بيستنى موافقة، off = وقت بصمة بلا نت من عدّاد الجوال، trust = العدّاد مزبوط فبينقبل لحالو)،
-- acc_att_decide(email, day, kind, ok) لصاحب الشركة بس. acc_att_mark و acc_att_mark2 القدام مسكّرين (revoke).
-- الحساب لازم يكون عليه roles/<email>.att = true (من البرنامج: الإعدادات ← المستخدمين).

-- 2026-12-13 مساءً (بعد نسخة #66): الموقع صار إجباري. acc_att_mark4(kind, lat, lng, acc, claim, note, off, trust, mock):
-- من دون lat/lng بيرفض ('no loc'). عمود mock = الجوال كشف برنامج موقع مزيّف (بيطلع للمدير 🚨). acc_att_mark3 بيتسكّر بعد الدمج.
alter table public.acc_att add column if not exists mock boolean;

-- 2026-12-21: البصمة بتنمنع إذا الموظف أبعد من 10 متر عن أقرب محل + دقة الجوال لحد 25 متر (أبعد شي 35 م).
-- المواقع من acc_docs 'meta/att'.places. إذا ما في ولا محل متسجّل ما في منع. الرفض: errcode PT409 = HTTP 409، الرسالة 'far:<متر>'.
create or replace function public.acc_att_far(p_lat double precision, p_lng double precision, p_acc real)
returns integer language sql stable security definer set search_path to '' as $$
  with p as (
    select (e->>'lat')::double precision la, (e->>'lng')::double precision ln
    from public.acc_docs x, jsonb_array_elements(coalesce(x.data->'places','[]'::jsonb)) e
    where x.path = 'meta/att' and e ? 'lat' and e ? 'lng'),
  d as (select min(2*6371000*asin(sqrt(power(sin(radians(p.la-p_lat)/2),2)+cos(radians(p_lat))*cos(radians(p.la))*power(sin(radians(p.ln-p_lng)/2),2)))) m from p)
  select case when d.m is null then null when d.m <= 10 + least(greatest(coalesce(p_acc,0),0),25) then null else round(d.m)::int end from d
$$;
revoke all on function public.acc_att_far(double precision, double precision, real) from public, anon, authenticated;

-- المواقع للموظف يلي عليه بصمة (لحتى الجوال يفحص المسافة قبل، وحتى بلا نت)
create or replace function public.acc_att_places()
returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare me text := public.acc_my_email();
begin
  if me = '' then raise exception 'not allowed'; end if;
  if not public.acc_is_owner() and not exists(select 1 from public.acc_docs x where x.path = 'roles/' || me and coalesce(x.data->>'att','') = 'true') then raise exception 'att off'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('n', e->>'n', 'lat', (e->>'lat')::double precision, 'lng', (e->>'lng')::double precision))
    from public.acc_docs x, jsonb_array_elements(coalesce(x.data->'places','[]'::jsonb)) e where x.path = 'meta/att' and e ? 'lat'), '[]'::jsonb);
end $$;
revoke all on function public.acc_att_places() from public, anon;
grant execute on function public.acc_att_places() to authenticated;

-- acc_att_mark4 مع المنع (بيرفض برّا المحل)
CREATE OR REPLACE FUNCTION public.acc_att_mark4(p_kind text, p_lat double precision, p_lng double precision, p_acc real DEFAULT NULL::real, p_claim text DEFAULT NULL::text, p_note text DEFAULT NULL::text, p_off timestamp with time zone DEFAULT NULL::timestamp with time zone, p_trust boolean DEFAULT false, p_mock boolean DEFAULT NULL::boolean)
 RETURNS timestamp with time zone
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare me text := public.acc_my_email(); t timestamptz := coalesce(p_off, now()); loc timestamp; d date; r timestamptz;
  c text := nullif(trim(coalesce(p_claim,'')),''); n text := left(nullif(trim(coalesce(p_note,'')),''),200); okv text; far int;
begin
  if me = '' or public.acc_is_owner() then raise exception 'not allowed'; end if;
  if not exists(select 1 from public.acc_docs x where x.path = 'roles/' || me and coalesce(x.data->>'att','') = 'true') then raise exception 'att off'; end if;
  if p_lat is null or p_lng is null or p_lat not between -90 and 90 or p_lng not between -180 and 180 then raise exception 'no loc'; end if;
  far := public.acc_att_far(p_lat, p_lng, p_acc);
  if far is not null then raise exception 'far:%', far using errcode = 'PT409'; end if;
  if p_off is not null and (p_off > now() + interval '2 minutes' or p_off < now() - interval '48 hours') then raise exception 'bad off'; end if;
  loc := t at time zone 'Asia/Damascus'; d := loc::date;
  if p_off is not null then
    c := to_char(loc, 'HH24:MI'); n := coalesce(n, 'بصمة بلا نت'); okv := case when p_trust then 'y' else 'w' end;
  else
    if c is not null and (c !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' or c::time > loc::time) then raise exception 'bad claim'; end if;
    okv := case when c is not null then 'w' end;
  end if;
  if p_kind = 'in' then
    insert into public.acc_att(email, day, kind, lat, lng, acc, claim, note, ok, off_at, trust, mock) values (me, d, 'in', p_lat, p_lng, p_acc, c, n, okv, p_off, p_trust, p_mock) on conflict do nothing;
  elsif p_kind = 'out' then
    if extract(hour from loc) < 6 and not exists(select 1 from public.acc_att a where a.email = me and a.day = d and a.kind = 'in')
       and exists(select 1 from public.acc_att a where a.email = me and a.day = d - 1 and a.kind = 'in') then d := d - 1; if p_off is null then c := null; okv := null; end if; end if;
    insert into public.acc_att(email, day, kind, lat, lng, acc, claim, note, ok, off_at, trust, mock) values (me, d, 'out', p_lat, p_lng, p_acc, c, n, okv, p_off, p_trust, p_mock)
      on conflict (email, day, kind) do update set at = now(), lat = excluded.lat, lng = excluded.lng, acc = excluded.acc, claim = excluded.claim, note = excluded.note, ok = excluded.ok, dec_at = null, off_at = excluded.off_at, trust = excluded.trust, mock = excluded.mock;
  else raise exception 'bad kind'; end if;
  select a.at into r from public.acc_att a where a.email = me and a.day = d and a.kind = p_kind;
  return r;
end $function$
;

-- 2026-12-23: المدير كمان بيقدر يبصم دوامه (اختياري، بدون شاشة إجبارية)، بنفس قاعدة الـ 35 متر.
-- acc_att_mark4: المدير ما عاد ممنوع ولا بيحتاج roles/<email>.att. acc_att_me(from): بصماتي أنا بس + إيميلي.
create or replace function public.acc_att_me(p_from date)
returns jsonb language sql stable security definer set search_path to '' as $$
  select jsonb_build_object('email', public.acc_my_email(), 'rows', coalesce((select jsonb_agg(jsonb_build_object('kind', a.kind, 'day', a.day, 'at', a.at, 'claim', a.claim, 'ok', a.ok, 'off_at', a.off_at) order by a.at)
    from public.acc_att a where a.email = public.acc_my_email() and public.acc_my_email() <> '' and a.day >= p_from), '[]'::jsonb))
$$;
revoke all on function public.acc_att_me(date) from public, anon;
grant execute on function public.acc_att_me(date) to authenticated;

-- acc_att_mark4 (2026-12-23): المدير مسموح
CREATE OR REPLACE FUNCTION public.acc_att_mark4(p_kind text, p_lat double precision, p_lng double precision, p_acc real DEFAULT NULL::real, p_claim text DEFAULT NULL::text, p_note text DEFAULT NULL::text, p_off timestamp with time zone DEFAULT NULL::timestamp with time zone, p_trust boolean DEFAULT false, p_mock boolean DEFAULT NULL::boolean)
 RETURNS timestamp with time zone
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare me text := public.acc_my_email(); t timestamptz := coalesce(p_off, now()); loc timestamp; d date; r timestamptz;
  c text := nullif(trim(coalesce(p_claim,'')),''); n text := left(nullif(trim(coalesce(p_note,'')),''),200); okv text; far int;
begin
  if me = '' then raise exception 'not allowed'; end if;
  if not public.acc_is_owner() and not exists(select 1 from public.acc_docs x where x.path = 'roles/' || me and coalesce(x.data->>'att','') = 'true') then raise exception 'att off'; end if;
  if p_lat is null or p_lng is null or p_lat not between -90 and 90 or p_lng not between -180 and 180 then raise exception 'no loc'; end if;
  far := public.acc_att_far(p_lat, p_lng, p_acc);
  if far is not null then raise exception 'far:%', far using errcode = 'PT409'; end if;
  if p_off is not null and (p_off > now() + interval '2 minutes' or p_off < now() - interval '48 hours') then raise exception 'bad off'; end if;
  loc := t at time zone 'Asia/Damascus'; d := loc::date;
  if p_off is not null then
    c := to_char(loc, 'HH24:MI'); n := coalesce(n, 'بصمة بلا نت'); okv := case when p_trust then 'y' else 'w' end;
  else
    if c is not null and (c !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' or c::time > loc::time) then raise exception 'bad claim'; end if;
    okv := case when c is not null then 'w' end;
  end if;
  if p_kind = 'in' then
    insert into public.acc_att(email, day, kind, lat, lng, acc, claim, note, ok, off_at, trust, mock) values (me, d, 'in', p_lat, p_lng, p_acc, c, n, okv, p_off, p_trust, p_mock) on conflict do nothing;
  elsif p_kind = 'out' then
    if extract(hour from loc) < 6 and not exists(select 1 from public.acc_att a where a.email = me and a.day = d and a.kind = 'in')
       and exists(select 1 from public.acc_att a where a.email = me and a.day = d - 1 and a.kind = 'in') then d := d - 1; if p_off is null then c := null; okv := null; end if; end if;
    insert into public.acc_att(email, day, kind, lat, lng, acc, claim, note, ok, off_at, trust, mock) values (me, d, 'out', p_lat, p_lng, p_acc, c, n, okv, p_off, p_trust, p_mock)
      on conflict (email, day, kind) do update set at = now(), lat = excluded.lat, lng = excluded.lng, acc = excluded.acc, claim = excluded.claim, note = excluded.note, ok = excluded.ok, dec_at = null, off_at = excluded.off_at, trust = excluded.trust, mock = excluded.mock;
  else raise exception 'bad kind'; end if;
  select a.at into r from public.acc_att a where a.email = me and a.day = d and a.kind = p_kind;
  return r;
end $function$
;

-- 2026-12-23: المدير بيسجّل دوام موظف ما عنده جوال (متل حسن ورد) من جواله: بصمة المدير + وقت السيرفر + موقع المدير (قاعدة الـ 35 متر).
-- بينحفظ بـ acc_att على email = 'emp:<رقم الموظف>' والملاحظة «سجّلها المدير». بس المدير بيقدر.
create or replace function public.acc_att_mark_for(p_emp text, p_kind text, p_lat double precision, p_lng double precision, p_acc real default null, p_mock boolean default null)
returns timestamptz language plpgsql security definer set search_path to '' as $$
declare k text; d date; r timestamptz; far int; s jsonb;
begin
  if not public.acc_is_owner() then raise exception 'not allowed'; end if;
  select x.data into s from public.acc_docs x where x.path = 'staff/' || coalesce(p_emp,'');
  if s is null or coalesce(s->>'role','') in ('head','mgr') or (coalesce(s->>'end','') <> '' and s->>'end' < to_char(now() at time zone 'Asia/Damascus', 'YYYY-MM-DD')) then raise exception 'bad emp'; end if;
  if p_kind not in ('in','out') then raise exception 'bad kind'; end if;
  if p_lat is null or p_lng is null or p_lat not between -90 and 90 or p_lng not between -180 and 180 then raise exception 'no loc'; end if;
  far := public.acc_att_far(p_lat, p_lng, p_acc);
  if far is not null then raise exception 'far:%', far using errcode = 'PT409'; end if;
  k := 'emp:' || p_emp; d := (now() at time zone 'Asia/Damascus')::date;
  if p_kind = 'in' then
    insert into public.acc_att(email, day, kind, lat, lng, acc, note, trust, mock) values (k, d, 'in', p_lat, p_lng, p_acc, 'سجّلها المدير', true, p_mock) on conflict do nothing;
  else
    insert into public.acc_att(email, day, kind, lat, lng, acc, note, trust, mock) values (k, d, 'out', p_lat, p_lng, p_acc, 'سجّلها المدير', true, p_mock)
      on conflict (email, day, kind) do update set at = now(), lat = excluded.lat, lng = excluded.lng, acc = excluded.acc, note = excluded.note, claim = null, ok = null, dec_at = null, off_at = null, trust = true, mock = excluded.mock;
  end if;
  select a.at into r from public.acc_att a where a.email = k and a.day = d and a.kind = p_kind;
  return r;
end $$;
revoke all on function public.acc_att_mark_for(text, text, double precision, double precision, real, boolean) from public, anon;
grant execute on function public.acc_att_mark_for(text, text, double precision, double precision, real, boolean) to authenticated;

-- 2026-12-23 مساءً: acc_att_mark_for ما كانت انحفظت (انلغت مع تجربة rollback). رجعت انعملت، وصارت لكل موظف: اللي إله حساب على إيميله.
create or replace function public.acc_att_mark_for(p_emp text, p_kind text, p_lat double precision, p_lng double precision, p_acc real default null, p_mock boolean default null)
returns timestamptz language plpgsql security definer set search_path to '' as $$
declare k text; d date; r timestamptz; far int; s jsonb;
begin
  if not public.acc_is_owner() then raise exception 'not allowed'; end if;
  select x.data into s from public.acc_docs x where x.path = 'staff/' || coalesce(p_emp,'');
  if s is null or coalesce(s->>'role','') in ('head','mgr') or (coalesce(s->>'end','') <> '' and s->>'end' < to_char(now() at time zone 'Asia/Damascus', 'YYYY-MM-DD')) then raise exception 'bad emp'; end if;
  if p_kind not in ('in','out') then raise exception 'bad kind'; end if;
  if p_lat is null or p_lng is null or p_lat not between -90 and 90 or p_lng not between -180 and 180 then raise exception 'no loc'; end if;
  far := public.acc_att_far(p_lat, p_lng, p_acc);
  if far is not null then raise exception 'far:%', far using errcode = 'PT409'; end if;
  -- موظف إله حساب (سيف، عبيدة): بتنحفظ على إيميله نفسه، فما بتتكرر مع بصمته هو
  k := coalesce((select lower(substr(x.path, 7)) from public.acc_docs x where x.path like 'roles/%' and x.data->>'emp' = p_emp limit 1), 'emp:' || p_emp); d := (now() at time zone 'Asia/Damascus')::date;
  if p_kind = 'in' then
    insert into public.acc_att(email, day, kind, lat, lng, acc, note, trust, mock) values (k, d, 'in', p_lat, p_lng, p_acc, 'سجّلها المدير', true, p_mock) on conflict do nothing;
  else
    insert into public.acc_att(email, day, kind, lat, lng, acc, note, trust, mock) values (k, d, 'out', p_lat, p_lng, p_acc, 'سجّلها المدير', true, p_mock)
      on conflict (email, day, kind) do update set at = now(), lat = excluded.lat, lng = excluded.lng, acc = excluded.acc, note = excluded.note, claim = null, ok = null, dec_at = null, off_at = null, trust = true, mock = excluded.mock;
  end if;
  select a.at into r from public.acc_att a where a.email = k and a.day = d and a.kind = p_kind;
  return r;
end $$;
revoke all on function public.acc_att_mark_for(text, text, double precision, double precision, real, boolean) from public, anon;
grant execute on function public.acc_att_mark_for(text, text, double precision, double precision, real, boolean) to authenticated;


-- 2026-12-29 (سام: «عدّل»): هامش دقة الجوال صار لحد 60 متر بدل 25 (أبعد شي 70 م، بس لما الموقع ضعيف). بصمات حقيقية جوّا المحل كانت 34–35 م بدقة 63–69 م. نسخة احتياطية #131.
create or replace function public.acc_att_far(p_lat double precision, p_lng double precision, p_acc real)
returns integer language sql stable security definer set search_path to '' as $$
  with p as (
    select (e->>'lat')::double precision la, (e->>'lng')::double precision ln
    from public.acc_docs x, jsonb_array_elements(coalesce(x.data->'places','[]'::jsonb)) e
    where x.path = 'meta/att' and e ? 'lat' and e ? 'lng'),
  d as (select min(2*6371000*asin(sqrt(power(sin(radians(p.la-p_lat)/2),2)+cos(radians(p_lat))*cos(radians(p.la))*power(sin(radians(p.ln-p_lng)/2),2)))) m from p)
  select case when d.m is null then null when d.m <= 10 + least(greatest(coalesce(p_acc,0),0),60) then null else round(d.m)::int end from d
$$;
revoke all on function public.acc_att_far(double precision, double precision, real) from public, anon, authenticated;

-- 2026-12-29: بصمة الدخول مسكّرة من 21:00 لـ 06:00 (بتوقيت دمشق)، حتى البصمة بلا نت وتسجيل المدير. الرفض: errcode PT423 = HTTP 423.
CREATE OR REPLACE FUNCTION public.acc_att_mark4(p_kind text, p_lat double precision, p_lng double precision, p_acc real DEFAULT NULL::real, p_claim text DEFAULT NULL::text, p_note text DEFAULT NULL::text, p_off timestamp with time zone DEFAULT NULL::timestamp with time zone, p_trust boolean DEFAULT false, p_mock boolean DEFAULT NULL::boolean)
 RETURNS timestamp with time zone
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare me text := public.acc_my_email(); t timestamptz := coalesce(p_off, now()); loc timestamp; d date; r timestamptz;
  c text := nullif(trim(coalesce(p_claim,'')),''); n text := left(nullif(trim(coalesce(p_note,'')),''),200); okv text; far int;
begin
  if me = '' then raise exception 'not allowed'; end if;
  if not public.acc_is_owner() and not exists(select 1 from public.acc_docs x where x.path = 'roles/' || me and coalesce(x.data->>'att','') = 'true') then raise exception 'att off'; end if;
  if p_lat is null or p_lng is null or p_lat not between -90 and 90 or p_lng not between -180 and 180 then raise exception 'no loc'; end if;
  far := public.acc_att_far(p_lat, p_lng, p_acc);
  if far is not null then raise exception 'far:%', far using errcode = 'PT409'; end if;
  if p_off is not null and (p_off > now() + interval '2 minutes' or p_off < now() - interval '48 hours') then raise exception 'bad off'; end if;
  loc := t at time zone 'Asia/Damascus'; d := loc::date;
  if p_kind = 'in' and (loc::time >= time '21:00' or loc::time < time '06:00') then raise exception 'in closed' using errcode = 'PT423'; end if;
  if p_off is not null then
    c := to_char(loc, 'HH24:MI'); n := coalesce(n, 'بصمة بلا نت'); okv := case when p_trust then 'y' else 'w' end;
  else
    if c is not null and (c !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' or c::time > loc::time) then raise exception 'bad claim'; end if;
    okv := case when c is not null then 'w' end;
  end if;
  if p_kind = 'in' then
    insert into public.acc_att(email, day, kind, lat, lng, acc, claim, note, ok, off_at, trust, mock) values (me, d, 'in', p_lat, p_lng, p_acc, c, n, okv, p_off, p_trust, p_mock) on conflict do nothing;
  elsif p_kind = 'out' then
    if extract(hour from loc) < 6 and not exists(select 1 from public.acc_att a where a.email = me and a.day = d and a.kind = 'in')
       and exists(select 1 from public.acc_att a where a.email = me and a.day = d - 1 and a.kind = 'in') then d := d - 1; if p_off is null then c := null; okv := null; end if; end if;
    insert into public.acc_att(email, day, kind, lat, lng, acc, claim, note, ok, off_at, trust, mock) values (me, d, 'out', p_lat, p_lng, p_acc, c, n, okv, p_off, p_trust, p_mock)
      on conflict (email, day, kind) do update set at = now(), lat = excluded.lat, lng = excluded.lng, acc = excluded.acc, claim = excluded.claim, note = excluded.note, ok = excluded.ok, dec_at = null, off_at = excluded.off_at, trust = excluded.trust, mock = excluded.mock;
  else raise exception 'bad kind'; end if;
  select a.at into r from public.acc_att a where a.email = me and a.day = d and a.kind = p_kind;
  return r;
end $function$
;
create or replace function public.acc_att_mark_for(p_emp text, p_kind text, p_lat double precision, p_lng double precision, p_acc real default null, p_mock boolean default null)
returns timestamptz language plpgsql security definer set search_path to '' as $$
declare k text; d date; r timestamptz; far int; s jsonb;
begin
  if not public.acc_is_owner() then raise exception 'not allowed'; end if;
  select x.data into s from public.acc_docs x where x.path = 'staff/' || coalesce(p_emp,'');
  if s is null or coalesce(s->>'role','') in ('head','mgr') or (coalesce(s->>'end','') <> '' and s->>'end' < to_char(now() at time zone 'Asia/Damascus', 'YYYY-MM-DD')) then raise exception 'bad emp'; end if;
  if p_kind not in ('in','out') then raise exception 'bad kind'; end if;
  if p_kind = 'in' and ((now() at time zone 'Asia/Damascus')::time >= time '21:00' or (now() at time zone 'Asia/Damascus')::time < time '06:00') then raise exception 'in closed' using errcode = 'PT423'; end if;
  if p_lat is null or p_lng is null or p_lat not between -90 and 90 or p_lng not between -180 and 180 then raise exception 'no loc'; end if;
  far := public.acc_att_far(p_lat, p_lng, p_acc);
  if far is not null then raise exception 'far:%', far using errcode = 'PT409'; end if;
  -- موظف إله حساب (سيف، عبيدة): بتنحفظ على إيميله نفسه، فما بتتكرر مع بصمته هو
  k := coalesce((select lower(substr(x.path, 7)) from public.acc_docs x where x.path like 'roles/%' and x.data->>'emp' = p_emp limit 1), 'emp:' || p_emp); d := (now() at time zone 'Asia/Damascus')::date;
  if p_kind = 'in' then
    insert into public.acc_att(email, day, kind, lat, lng, acc, note, trust, mock) values (k, d, 'in', p_lat, p_lng, p_acc, 'سجّلها المدير', true, p_mock) on conflict do nothing;
  else
    insert into public.acc_att(email, day, kind, lat, lng, acc, note, trust, mock) values (k, d, 'out', p_lat, p_lng, p_acc, 'سجّلها المدير', true, p_mock)
      on conflict (email, day, kind) do update set at = now(), lat = excluded.lat, lng = excluded.lng, acc = excluded.acc, note = excluded.note, claim = null, ok = null, dec_at = null, off_at = null, trust = true, mock = excluded.mock;
  end if;
  select a.at into r from public.acc_att a where a.email = k and a.day = d and a.kind = p_kind;
  return r;
end $$;;
