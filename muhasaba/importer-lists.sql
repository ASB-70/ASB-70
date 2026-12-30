-- 📦 «حاويات المستوردين» جوّا الكشّاف ← المنافسين (سام 2026-12-30). تشغيله مرة تانية ما بيضر.
-- هي قوائم انبعتت لسام على الخاص: القراءة لصاحب الشركة لحاله (acc_is_owner)، والصور بمخزن خاص (imp). ممنوع تنحط بالمستودع لأنه علني.
-- التعبئة: سطر بـ acc_imp_key (بصمة رمز مؤقت)، وبعده السكربت بيرفع الصور للمخزن والأصناف بـ acc_imp_load. بلا أي تعديل على القاعدة.
create table if not exists public.acc_imp(
  id text primary key check (id ~ '^[a-z0-9-]{2,40}$'),
  imp text not null,                          -- المستورد
  title text not null,                        -- اسم القائمة أو رقم الحاوية متل ما هو بالملف
  day date not null,                          -- يوم ما وصلت لسام
  tier text not null default '',              -- نوع السعر إذا معروف (جملة)، وإلا فاضي = مو معروف
  note text not null default '',
  hid boolean not null default false,
  at timestamptz not null default now()       -- إيمت نزلت أو تحدّثت بالبرنامج
);
create table if not exists public.acc_imp_items(
  list text not null references public.acc_imp(id),
  ref text not null,                          -- رقم المادة عندهم
  n int not null default 0,                   -- ترتيبها بالقائمة
  name text not null check (length(name) between 1 and 300),
  unit text not null default '',
  pack text not null default '',              -- تعبئة الطرد
  usd numeric check (usd is null or usd > 0), -- فاضي = السعر مو مكتوب
  was numeric,                                -- سعرها بالنسخة اللي قبل، إذا تغيّر
  fresh boolean not null default false,       -- ما كانت بالنسخة اللي قبل
  pics text[] not null default '{}',          -- مسارات بمخزن imp. b- = كبيرة وإلها مصغّرة s-
  ours text[] not null default '{}',          -- كود القطعة نفسها عنا، بس إذا تأكدت بالصورة
  star boolean not null default false,
  hid boolean not null default false,         -- انشالت من آخر نسخة
  primary key (list, ref)
);
-- رموز التعبئة: بصمة الرمز بس، وبتخلص لحالها. ولا حساب بيقدر يقراها
create table if not exists public.acc_imp_key(h text primary key, exp timestamptz not null);
alter table public.acc_imp enable row level security;
alter table public.acc_imp_items enable row level security;
alter table public.acc_imp_key enable row level security;
revoke all on public.acc_imp, public.acc_imp_items, public.acc_imp_key from public, anon, authenticated;
grant select on public.acc_imp, public.acc_imp_items to authenticated;
grant update (star) on public.acc_imp_items to authenticated;

create or replace function public.acc_imp_ok(p_tok text) returns boolean
language sql stable security definer set search_path to '' as $$
  select length(coalesce(p_tok, '')) >= 32 and exists (select 1 from public.acc_imp_key k
    where k.h = encode(sha256(convert_to(p_tok, 'UTF8')), 'hex') and k.exp > now()) $$;
revoke all on function public.acc_imp_ok(text) from public, anon, authenticated;
-- للرفع: الرمز بترويسة x-imp-key
create or replace function public.acc_imp_up() returns boolean
language sql stable security definer set search_path to '' as $$
  select public.acc_imp_ok(nullif(current_setting('request.headers', true), '')::jsonb ->> 'x-imp-key') $$;
revoke all on function public.acc_imp_up() from public;
grant execute on function public.acc_imp_up() to anon, authenticated;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('imp', 'imp', false, 1048576, array['image/jpeg'])
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

do $$ begin
  if not exists (select 1 from pg_policies where schemaname = 'public' and policyname = 'acc_imp_r') then
    create policy acc_imp_r on public.acc_imp for select to authenticated using ((select public.acc_is_owner())); end if;
  if not exists (select 1 from pg_policies where schemaname = 'public' and policyname = 'acc_imp_items_r') then
    create policy acc_imp_items_r on public.acc_imp_items for select to authenticated using ((select public.acc_is_owner())); end if;
  if not exists (select 1 from pg_policies where schemaname = 'public' and policyname = 'acc_imp_items_u') then
    create policy acc_imp_items_u on public.acc_imp_items for update to authenticated using ((select public.acc_is_owner())) with check ((select public.acc_is_owner())); end if;
  if not exists (select 1 from pg_policies where schemaname = 'storage' and policyname = 'imp_read') then
    create policy imp_read on storage.objects for select to authenticated using (bucket_id = 'imp' and (select public.acc_is_owner())); end if;
  if not exists (select 1 from pg_policies where schemaname = 'storage' and policyname = 'imp_load') then
    create policy imp_load on storage.objects for insert to anon
      with check (bucket_id = 'imp' and name ~ '^[a-z0-9-]{2,40}/[bps]-[0-9a-f]{20}\.jpg$' and (select public.acc_imp_up())); end if;
end $$;

-- p = {id, imp, title, day, tier, note, items:[{ref,name,unit,pack,usd,was,fresh,pics,ours}]}. القائمة كاملة كل مرة:
-- نسخة جديدة من نفس القائمة = نفس id، واللي ما عاد موجود بينخفى، والنجمة ⭐ بتضل
create or replace function public.acc_imp_load(p_tok text, p jsonb) returns int
language plpgsql security definer set search_path to '' as $$
declare v text := p->>'id'; c int;
begin
  if not public.acc_imp_ok(p_tok) then raise exception 'not allowed' using errcode = '42501'; end if;
  if jsonb_array_length(coalesce(p->'items', '[]'::jsonb)) = 0 then raise exception 'empty list'; end if;
  insert into public.acc_imp(id, imp, title, day, tier, note)
    values (v, p->>'imp', p->>'title', (p->>'day')::date, coalesce(p->>'tier', ''), coalesce(p->>'note', ''))
    on conflict (id) do update set imp = excluded.imp, title = excluded.title, day = excluded.day, tier = excluded.tier, note = excluded.note, hid = false, at = now();
  update public.acc_imp_items set hid = true where list = v;
  insert into public.acc_imp_items as t (list, ref, n, name, unit, pack, usd, was, fresh, pics, ours)
    select v, x->>'ref', o, x->>'name', coalesce(x->>'unit', ''), coalesce(x->>'pack', ''), (x->>'usd')::numeric, (x->>'was')::numeric, coalesce((x->>'fresh')::boolean, false),
      array(select jsonb_array_elements_text(coalesce(x->'pics', '[]'::jsonb))), array(select jsonb_array_elements_text(coalesce(x->'ours', '[]'::jsonb)))
    from jsonb_array_elements(p->'items') with ordinality a(x, o)
    on conflict (list, ref) do update set n = excluded.n, name = excluded.name, unit = excluded.unit, pack = excluded.pack, usd = excluded.usd, was = excluded.was,
      fresh = excluded.fresh, pics = excluded.pics, ours = excluded.ours, hid = false;
  get diagnostics c = row_count;
  return c;
end $$;
revoke all on function public.acc_imp_load(text, jsonb) from public;
grant execute on function public.acc_imp_load(text, jsonb) to anon;
