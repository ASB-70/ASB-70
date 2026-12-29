-- 💬 «اسأل الكشّاف» (2026-12-29). القراءة لصاحب الشركة لحاله. لا الموظف ولا حساب المشاهدة بيشوفوه.
-- acc_scout_px = الأسعار المعلنة (مفرق) من مواقع المنافسين. بتتعبّى من السيرفر، والقوائم نفسها ما بتنحط بالمستودع لأنه علني.
create table if not exists public.acc_scout_px(
  shop text not null,
  ref text not null,                          -- رقم الصنف بموقعهم
  cat text not null default '',
  name text not null check (length(name) between 1 and 300),
  tags text not null default '',              -- المادة والشكل من الصورة، لأنو أسماءهم ما بتقولها
  px numeric not null check (px >= 0),
  cur text not null check (cur in ('SYP','USD')),
  usd numeric not null check (usd >= 0),
  url text not null check (url ~ '^https://'),
  img text check (img is null or img ~ '^https://'),
  at date not null,                           -- يوم ما انقرا السعر
  primary key (shop, ref)
);
-- الأسئلة اللي ما إلها جواب: الكشّاف بيدوّر عليها بجولة المسا
create table if not exists public.acc_scout_q(
  id bigserial primary key,
  at timestamptz not null default now(),
  q text not null check (length(q) between 2 and 300),
  done timestamptz,
  res text,
  items jsonb not null default '[]'::jsonb    -- [{title,shop,price,usd,url,day}]
);
alter table public.acc_scout_px enable row level security;
alter table public.acc_scout_q enable row level security;
revoke all on public.acc_scout_px, public.acc_scout_q from anon, authenticated;
revoke all on sequence public.acc_scout_q_id_seq from anon, authenticated;
create policy acc_scout_px_r on public.acc_scout_px for select to authenticated using ((select public.acc_is_owner()));
create policy acc_scout_q_r on public.acc_scout_q for select to authenticated using ((select public.acc_is_owner()));
grant select on public.acc_scout_px, public.acc_scout_q to authenticated;
-- طلب «دوّرلي عليها»: 3 باليوم (بتوقيت دمشق) حتى ما نصرف نقاط البحث. نفس السؤال الناطر ما بينعاد
create or replace function public.acc_scout_q_add(p_q text) returns jsonb
language plpgsql security definer set search_path to '' as $$
declare v text := btrim(regexp_replace(coalesce(p_q, ''), '\s+', ' ', 'g')); n int; r bigint;
begin
  if not public.acc_is_owner() then raise exception 'not allowed' using errcode = '42501'; end if;
  if length(v) not between 2 and 300 then return jsonb_build_object('ok', false, 'why', 'len'); end if;
  perform pg_advisory_xact_lock(hashtext('acc_scout_q'));
  select id into r from public.acc_scout_q where done is null and q = v limit 1;
  if r is not null then return jsonb_build_object('ok', true, 'id', r, 'dup', true); end if;
  select count(*) into n from public.acc_scout_q
    where (at at time zone 'Asia/Damascus')::date = (now() at time zone 'Asia/Damascus')::date;
  if n >= 3 then return jsonb_build_object('ok', false, 'why', 'day'); end if;
  insert into public.acc_scout_q(q) values (v) returning id into r;
  return jsonb_build_object('ok', true, 'id', r);
end $$;
revoke all on function public.acc_scout_q_add(text) from public, anon;
grant execute on function public.acc_scout_q_add(text) to authenticated;
-- جواب الجولة: [{id, res, items}]. كل جواب إلو إشعار بيفتح الشات
create or replace function public.acc_scout_q_done(p jsonb) returns int
language plpgsql security definer set search_path to '' as $$
declare x jsonb; r record; n int := 0;
begin
  for x in select * from jsonb_array_elements(coalesce(p, '[]'::jsonb)) loop
    if exists (select 1 from jsonb_array_elements(coalesce(x->'items', '[]'::jsonb)) i where coalesce(i->>'url', '') !~ '^https://') then
      raise exception 'item without source'; end if;
    update public.acc_scout_q set done = now(), res = left(x->>'res', 500), items = coalesce(x->'items', '[]'::jsonb)
      where id = (x->>'id')::bigint and done is null returning * into r;
    if found then
      n := n + 1;
      perform public.acc_notify_push('scout', case when jsonb_array_length(r.items) > 0 then '💬 لقيت جواب لسؤالك' else '💬 دوّرت وما لقيت' end,
        left(r.q, 100) || coalesce(': ' || nullif(r.res, ''), ''), 'scout:ask', 'scoutq:' || r.id);
    end if;
  end loop;
  return n;
end $$;
revoke all on function public.acc_scout_q_done(jsonb) from public, anon, authenticated;
