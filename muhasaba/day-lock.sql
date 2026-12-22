-- قفل الأيام السابقة بالصندوق اليومي (2026-12-22)
-- أي كتابة على صندوق يوم قبل اليوم (توقيت دمشق) بترفضها قاعدة البيانات، إلا إذا انفتح هاليوم بكلمة سر الصندوق (10 دقايق).
-- القفل بيبلّش لحظة ما ينحط أول كلمة سر من الإعدادات. كلمة السر بتنحفظ مشفّرة (bcrypt) وما حدا بيقدر يقراها.
-- الأعمال الداخلية بالسيرفر (بلا مستخدم) ما بتتأثر.

create table if not exists public.acc_daylock_cfg (
  id int primary key default 1 check (id = 1),
  hash text not null,
  fails int not null default 0,
  until timestamptz,
  set_at timestamptz not null default now()
);
create table if not exists public.acc_daylock_open (
  day text primary key,               -- YYYY-MM-DD أو '*' لكل الأيام (استرجاع نسخة احتياطية)
  until timestamptz not null
);
alter table public.acc_daylock_cfg enable row level security;
alter table public.acc_daylock_open enable row level security;
revoke all on public.acc_daylock_cfg, public.acc_daylock_open from anon, authenticated;

create or replace function public.acc_daylock_log(p_act text, p_what text, p_day text, p_dev text) returns void
language plpgsql security definer set search_path = ''
as $$
declare i text := 'dl' || replace(gen_random_uuid()::text, '-', '');
begin
  insert into public.acc_docs(path, col, data) values ('audit/' || i, 'audit', jsonb_build_object(
    't', to_char(now() at time zone 'utc', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'), 'act', p_act, 'what', p_what,
    'info', case when p_day is null then '{}'::jsonb else jsonb_build_object('day', p_day) end,
    'dev', left(coalesce(p_dev, ''), 20), 'who', public.acc_my_email()));
end $$;

create or replace function public.acc_daylock_state() returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not coalesce(public.acc_is_owner(), false) then return jsonb_build_object('set', false, 'open', '{}'::jsonb); end if;
  return jsonb_build_object(
    'set', exists(select 1 from public.acc_daylock_cfg),
    'open', coalesce((select jsonb_object_agg(day, floor(extract(epoch from until - now()))::int)
                      from public.acc_daylock_open where until > now()), '{}'::jsonb));
end $$;

-- فحص كلمة السر مع عدّاد: 5 غلطات بتوقّف ربع ساعة
create or replace function public.acc_daylock_try(p_pw text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare c public.acc_daylock_cfg;
begin
  select * into c from public.acc_daylock_cfg where id = 1 for update;
  if not found then return jsonb_build_object('ok', false, 'why', 'unset'); end if;
  if c.until is not null and c.until > now() then
    return jsonb_build_object('ok', false, 'why', 'wait', 'min', ceil(extract(epoch from c.until - now()) / 60)::int);
  end if;
  if extensions.crypt(coalesce(p_pw, ''), c.hash) = c.hash then
    update public.acc_daylock_cfg set fails = 0, until = null where id = 1;
    return jsonb_build_object('ok', true);
  end if;
  if c.fails + 1 >= 5 then
    update public.acc_daylock_cfg set fails = 0, until = now() + interval '15 minutes' where id = 1;
    return jsonb_build_object('ok', false, 'why', 'wait', 'min', 15);
  end if;
  update public.acc_daylock_cfg set fails = c.fails + 1 where id = 1;
  return jsonb_build_object('ok', false, 'why', 'bad', 'left', 5 - c.fails - 1);
end $$;

create or replace function public.acc_daylock_unlock(p_days text[], p_pw text, p_dev text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare r jsonb; d text;
begin
  if not coalesce(public.acc_is_owner(), false) then raise exception 'forbidden' using errcode = '42501'; end if;
  if p_days is null or cardinality(p_days) = 0 or cardinality(p_days) > 400
     or exists(select 1 from unnest(p_days) x where x is null or (x <> '*' and x !~ '^\d{4}-\d{2}-\d{2}$')) then
    raise exception 'bad day' using errcode = '22023';
  end if;
  r := public.acc_daylock_try(p_pw);
  if not (r->>'ok')::boolean then
    perform public.acc_daylock_log('daylock-bad', 'محاولة فتح يوم مقفل بكلمة سر غلط', array_to_string(p_days[1:3], '، '), p_dev);
    return r;
  end if;
  foreach d in array p_days loop
    insert into public.acc_daylock_open(day, until) values (d, now() + interval '10 minutes')
    on conflict (day) do update set until = excluded.until;
  end loop;
  perform public.acc_daylock_log('daylock-open', 'فتح يوم مقفل بالصندوق', case when p_days[1] = '*' then 'كل الأيام'
    when cardinality(p_days) > 3 then array_to_string(p_days[1:3], '، ') || ' و' || (cardinality(p_days) - 3) || ' غيرهم'
    else array_to_string(p_days, '، ') end, p_dev);
  return r || jsonb_build_object('sec', 600);
end $$;

create or replace function public.acc_daylock_close() returns void
language plpgsql security definer set search_path = ''
as $$
begin
  if not coalesce(public.acc_is_owner(), false) then raise exception 'forbidden' using errcode = '42501'; end if;
  update public.acc_daylock_open set until = now() where until > now();
end $$;

-- أول مرة: بينحط مباشرة. تغيير: بدها القديمة. نسيها: لازم يكون سجّل دخول بكلمة سر الحساب من أقل من 5 دقايق.
create or replace function public.acc_daylock_set(p_old text, p_new text, p_dev text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare r jsonb; fresh boolean; had boolean;
begin
  if not coalesce(public.acc_is_owner(), false) then raise exception 'forbidden' using errcode = '42501'; end if;
  if length(coalesce(p_new, '')) < 6 or octet_length(p_new) > 72 then return jsonb_build_object('ok', false, 'why', 'short'); end if;
  select exists(select 1 from public.acc_daylock_cfg) into had;
  if had then
    if p_old is not null then
      r := public.acc_daylock_try(p_old);
      if not (r->>'ok')::boolean then return r; end if;
    else
      select coalesce(bool_or(a->>'method' = 'password' and (a->>'timestamp')::bigint > extract(epoch from now()) - 300), false)
        into fresh from jsonb_array_elements(case when jsonb_typeof(auth.jwt()->'amr') = 'array' then auth.jwt()->'amr' else '[]'::jsonb end) a
        where jsonb_typeof(a) = 'object';
      if not fresh then return jsonb_build_object('ok', false, 'why', 'login'); end if;
    end if;
  end if;
  insert into public.acc_daylock_cfg(id, hash) values (1, extensions.crypt(p_new, extensions.gen_salt('bf', 10)))
  on conflict (id) do update set hash = excluded.hash, fails = 0, until = null, set_at = now();
  perform public.acc_daylock_log('daylock-pw', case when had then 'تغيير كلمة سر الصندوق' else 'تفعيل قفل الأيام السابقة وكلمة سر الصندوق' end, null, p_dev);
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.acc_daylock_free(p_path text) returns boolean
language plpgsql stable security definer set search_path = ''
as $$
declare d text;
begin
  if p_path not like 'cash/%' then return true; end if;
  d := substr(p_path, 6);
  -- أول ربع ساعة بعد نص الليل اليوم اللي قبله بيضل مقبول، لأن ساعة الجوال ممكن تكون متأخرة شوي
  if d >= to_char((now() at time zone 'Asia/Damascus') - interval '15 minutes', 'YYYY-MM-DD') then return true; end if;
  if not exists(select 1 from public.acc_daylock_cfg) then return true; end if;
  return exists(select 1 from public.acc_daylock_open o where o.day in (d, '*') and o.until > now());
end $$;

create or replace function public.acc_daylock_trg() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare p text;
begin
  if auth.uid() is not null then
    if tg_op <> 'INSERT' and not public.acc_daylock_free(old.path) then p := old.path; end if;
    if tg_op <> 'DELETE' and not public.acc_daylock_free(new.path) then p := new.path; end if;
    if p is not null and not (tg_op = 'UPDATE' and new.data = old.data and new.path = old.path) then
      raise exception 'daylock:%', substr(p, 6) using errcode = 'PT423';
    end if;
  end if;
  return case when tg_op = 'DELETE' then old else new end;
end $$;

create or replace trigger acc_daylock before insert or update or delete on public.acc_docs
  for each row execute function public.acc_daylock_trg();

revoke all on function public.acc_daylock_log(text,text,text,text), public.acc_daylock_try(text), public.acc_daylock_free(text), public.acc_daylock_trg(),
  public.acc_daylock_state(), public.acc_daylock_unlock(text[],text,text), public.acc_daylock_close(), public.acc_daylock_set(text,text,text) from public, anon, authenticated;
grant execute on function public.acc_daylock_state(), public.acc_daylock_unlock(text[],text,text), public.acc_daylock_close(), public.acc_daylock_set(text,text,text) to authenticated;
