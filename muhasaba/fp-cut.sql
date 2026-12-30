-- 👆 حسم البصمة (سام 2026-12-30): كل 3 بصمات ناقصة (دخول أو خروج) بنفس الأسبوع = 500 ليرة جديدة من راتب الخميس.
-- الحساب كله هون بمكان واحد، والبرنامج والتنبيهات بياخدوا منه.
--  * على كل موظف حسابه مربوط باسمه وعليه بصمة (roles.att = true). اللي المدير بيبصم عنه (بلا حساب) ما بينحسب.
--  * العدّ من 2027-01-02. الأسبوع: خروج الخميس اللي قبله + السبت لـ الأربعاء (دخول وخروج) + دخول الخميس.
--  * ما بينعد: الجمعة، الإجازة، يوم «غياب» (مخصوم أصلاً)، يوم ما بصم فيه حدا ولا انحفظ فيه دوام (المحل مسكّر)،
--    وأي بصمة موجودة حتى لو ناطرة موافقة. 3 غيابات ورا بعض = حسم 500 لحالها.
--  * دخول اليوم بينعد ناقص بعد الساعة 5 العصر، وخروج اليوم بينعد ناقص من 6 الصبح تاني يوم (لأنه بيقدر يبصم لوقتها).
create or replace function public.acc_fp_calc(p_ws date, p_now timestamptz default now())
returns table(emp text, email text, miss jsonb, n int, abs3 int, fines int, forgiven int, amount int)
language sql stable security definer set search_path to '' as $$
  with k as (select date '2027-01-02' start, 500 amt, p_now at time zone 'Asia/Damascus' l),
  u as (select distinct on (s.path) substr(s.path, 7) emp, lower(substr(r.path, 7)) email, s.data d,
               coalesce(nullif(s.data->>'start',''), '1900-01-01')::date st, coalesce(nullif(s.data->>'end',''), '2999-01-01')::date en
          from public.acc_docs r join public.acc_docs s on s.path = 'staff/' || (r.data->>'emp')
         where r.col = 'roles' and r.data->>'att' = 'true' and coalesce(s.data->>'role','emp') not in ('head','mgr')
         order by s.path, r.path),
  slot as (select p_ws - 2 as day, 'out' as kind
           union all select p_ws + i, x from generate_series(0, 4) i, unnest(array['in','out']) x
           union all select p_ws + 5, 'in'),
  due as (select s.day, s.kind from slot s, k
           where s.day >= k.start
             and case s.kind when 'in' then s.day + time '17:00' <= k.l else s.day + 1 + time '06:00' <= k.l end
             and (exists (select 1 from public.acc_att a where a.day = s.day)
                  or exists (select 1 from public.acc_docs d where d.col = 'staff'
                              and (coalesce(d.data->'att'->s.day::text->>'in','') <> '' or coalesce(d.data->'att'->s.day::text->>'out','') <> '')))),
  m as (select u.emp, due.day, due.kind from u join due on due.day between u.st and u.en
         where not exists (select 1 from public.acc_att a where a.email in (u.email, 'emp:' || u.emp) and a.day = due.day and a.kind = due.kind)
           and coalesce(u.d->'att'->due.day::text->>'abs','') <> 'true'
           and not exists (select 1 from jsonb_array_elements(case jsonb_typeof(u.d->'log') when 'array' then u.d->'log' else '[]'::jsonb end) g
                 where g->>'type' = 'leave' and (g->>'d')::date <= due.day
                   and (select count(*) from generate_series((g->>'d')::date, due.day, interval '1 day') z where extract(dow from z) <> 5)
                       <= ceil(coalesce(nullif(g->>'days','')::numeric, 1)))),
  wd as (select z::date as day, row_number() over (order by z) i from k, generate_series(k.start::timestamp, (p_ws + 5)::timestamp, interval '1 day') z where extract(dow from z) <> 5),
  ab as (select u.emp, wd.day, wd.i - row_number() over (partition by u.emp order by wd.i) g from u join wd on u.d->'att'->wd.day::text->>'abs' = 'true'),
  ar as (select ab.emp, ab.day, row_number() over (partition by ab.emp, ab.g order by ab.day) r from ab),
  t as (select u.emp, u.email,
          coalesce((select jsonb_agg(jsonb_build_object('d', m.day, 'k', m.kind) order by m.day, m.kind) from m where m.emp = u.emp), '[]'::jsonb) miss,
          (select count(*) from m where m.emp = u.emp)::int n,
          (select count(*) from ar where ar.emp = u.emp and ar.r % 3 = 0 and ar.day >= p_ws)::int abs3,
          coalesce(nullif(u.d->'fpf'->>p_ws::text, '')::int, 0) f from u)
  select t.emp, t.email, t.miss, t.n, t.abs3, greatest(t.n / 3 + t.abs3 - t.f, 0), t.f, k.amt from t, k
$$;
revoke all on function public.acc_fp_calc(date, timestamptz) from public, anon, authenticated;

-- للبرنامج: صاحب الشركة بس
create or replace function public.acc_fp_week(p_ws date)
returns table(emp text, miss jsonb, n int, abs3 int, fines int, forgiven int, amount int)
language plpgsql stable security definer set search_path to '' as $$
begin
  if not public.acc_is_owner() then raise exception 'not allowed'; end if;
  return query select c.emp, c.miss, c.n, c.abs3, c.fines, c.forgiven, c.amount from public.acc_fp_calc(p_ws) c;
end $$;
revoke all on function public.acc_fp_week(date) from public, anon;
grant execute on function public.acc_fp_week(date) to authenticated;

-- تنبيه الموظف: قبل التالتة، ولما ينزل الحسم. كل تنبيه مرة وحدة بس (المفتاح بالآخر)
create or replace function public.acc_fp_notify() returns void
language plpgsql security definer set search_path to '' as $$
declare l timestamp := now() at time zone 'Asia/Damascus'; ws date; r record;
begin
  if extract(dow from l) = 5 or l::time < '10:00' or l::time > '20:00' then return; end if;
  ws := l::date - ((extract(dow from l)::int + 1) % 7);
  for r in select * from public.acc_fp_calc(ws) loop
    if r.fines > 0 then
      perform public.acc_notify_to(r.email, 'attme', '👆 حسم بصمة', 'صار عندك 3 بصمات ناقصة هالأسبوع، ونزل حسم ' || r.amount || ' ليرة. إذا معك عذر احكي مع المدير.', 'attme', 'fpcut:' || ws || ':' || (r.fines + r.forgiven));
    end if;
    if r.n % 3 = 2 then
      perform public.acc_notify_to(r.email, 'attme', '⚠️ ناقصك بصمتين هالأسبوع', 'إذا نقصت بصمة تالتة، دخول أو خروج، بينحسم ' || r.amount || ' ليرة من راتبك. إذا معك عذر احكي مع المدير.', 'attme', 'fpwarn:' || ws || ':' || r.n);
    end if;
  end loop;
end $$;
revoke all on function public.acc_fp_notify() from public, anon, authenticated;
-- select cron.schedule('acc-fp-notify', '*/30 * * * *', 'select public.acc_fp_notify()');
-- لإيقاف التنبيهات: select cron.unschedule('acc-fp-notify');
