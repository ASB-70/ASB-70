-- 🕵️ الكشّاف (2026-12-23): عروض المنافسين والأصناف الدارجة من المنشورات العلنية، بتبيّن للمدير بس.
-- الجولة (مهمة مجدولة برّا التطبيق) بتكتب عن طريق acc_scout_save، والتطبيق بيقرا وبيعلّم «مهم/مخفي» وبيضيف منافس أو صورة من واتساب.

create table if not exists public.acc_scout(
  id bigserial primary key,
  at timestamptz not null default now(),      -- إيمتى لقاه الكشّاف
  day date,                                   -- تاريخ المنشور
  title text not null,
  shop text not null default '',
  city text not null default '',
  src text not null default '',               -- إنستغرام / فيسبوك / تيك توك / واتساب
  url text,
  price text,                                 -- السعر متل ما انكتب أو انقال
  usd numeric,
  conf text not null default 'w' check (conf in ('w','h','g')),  -- مكتوب / مسموع / تقدير
  have text check (have in ('no','low','ok')),                    -- ناقصك / رصيدك خلص / عندك متلها
  code text,
  note text,
  star boolean not null default false,
  hid boolean not null default false
);
create unique index if not exists acc_scout_uq on public.acc_scout(coalesce(url,''), title);
create index if not exists acc_scout_at on public.acc_scout(at desc);

create table if not exists public.acc_scout_shops(
  id bigserial primary key,
  name text not null check (length(name) between 1 and 300),
  city text not null default '',
  net text not null default '',               -- ig / fb / tt، فاضي = لسا بدو تدوير
  handle text not null default '',
  info text not null default '',
  live boolean not null default true,
  at timestamptz not null default now()
);
create table if not exists public.acc_scout_seen(url text primary key, at timestamptz not null default now());
create table if not exists public.acc_scout_run(id bigserial primary key, at timestamptz not null default now(), n int not null default 0, note text);

-- صورة أو نص من مجموعة واتساب، بيضيفها المدير والكشّاف بيقراها بالجولة الجاية
create table if not exists public.acc_scout_shot(
  id bigserial primary key,
  at timestamptz not null default now(),
  img text check (img is null or (length(img) < 3000000 and img like 'data:image/%')),
  txt text check (txt is null or length(txt) < 4000),
  k uuid not null default gen_random_uuid(),
  done timestamptz,
  res text
);

do $$ declare t text; begin
  foreach t in array array['acc_scout','acc_scout_shops','acc_scout_seen','acc_scout_run','acc_scout_shot'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
  end loop;
end $$;
create policy acc_scout_r on public.acc_scout for select to authenticated using (public.acc_is_owner());
create policy acc_scout_u on public.acc_scout for update to authenticated using (public.acc_is_owner()) with check (public.acc_is_owner());
create policy acc_scout_shops_r on public.acc_scout_shops for select to authenticated using (public.acc_is_owner());
create policy acc_scout_shops_i on public.acc_scout_shops for insert to authenticated with check (public.acc_is_owner());
create policy acc_scout_shops_u on public.acc_scout_shops for update to authenticated using (public.acc_is_owner()) with check (public.acc_is_owner());
create policy acc_scout_run_r on public.acc_scout_run for select to authenticated using (public.acc_is_owner());
create policy acc_scout_shot_r on public.acc_scout_shot for select to authenticated using (public.acc_is_owner());
create policy acc_scout_shot_i on public.acc_scout_shot for insert to authenticated with check (public.acc_is_owner());
grant select on public.acc_scout, public.acc_scout_shops, public.acc_scout_run to authenticated;
grant select (id, at, txt, done, res) on public.acc_scout_shot to authenticated;
grant update (star, hid) on public.acc_scout to authenticated;
grant insert (name) on public.acc_scout_shops to authenticated;
grant update (live) on public.acc_scout_shops to authenticated;
grant insert (img, txt) on public.acc_scout_shot to authenticated;
grant usage on sequence public.acc_scout_shops_id_seq, public.acc_scout_shot_id_seq to authenticated;

-- الصورة بتنقرا بمفتاحها السري بس، ولحد ما الكشّاف يخلّص منها
create or replace function public.acc_scout_img(p_k uuid) returns text
language sql stable security definer set search_path to '' as $$
  select img from public.acc_scout_shot where k = p_k and done is null
$$;
revoke all on function public.acc_scout_img(uuid) from public;
grant execute on function public.acc_scout_img(uuid) to anon;

-- حفظ نتيجة جولة: {items:[], seen:[روابط], shots:[{id,res}], shops:[{id,city,net,handle,info}], note, quiet}
-- كل عرض جديد إلو إشعار. إذا أكتر من 3 بنفس الجولة: إشعار واحد فيه أسماءهم.
create or replace function public.acc_scout_save(p jsonb) returns int
language plpgsql security definer set search_path to '' as $$
declare x jsonb; nid bigint; ids bigint[] := '{}'; n int; r record; b text;
begin
  for x in select * from jsonb_array_elements(coalesce(p->'items', '[]'::jsonb)) loop
    if coalesce(x->>'title', '') = '' then continue; end if;
    if x->>'url' is not null and x->>'url' !~ '^https://' then raise exception 'bad url %', x->>'url'; end if;
    if x->>'url' is null and coalesce(x->>'src', '') <> 'واتساب' then raise exception 'no source: %', x->>'title'; end if;
    nid := null;
    insert into public.acc_scout(day, title, shop, city, src, url, price, usd, conf, have, code, note)
      values (nullif(x->>'day', '')::date, x->>'title', coalesce(x->>'shop', ''), coalesce(x->>'city', ''), coalesce(x->>'src', ''),
              x->>'url', nullif(x->>'price', ''), nullif(x->>'usd', '')::numeric, coalesce(nullif(x->>'conf', ''), 'w'),
              nullif(x->>'have', ''), nullif(x->>'code', ''), nullif(x->>'note', ''))
      on conflict do nothing returning id into nid;
    if nid is not null then ids := ids || nid; end if;
  end loop;
  insert into public.acc_scout_seen(url) select distinct v from jsonb_array_elements_text(coalesce(p->'seen', '[]'::jsonb)) v on conflict do nothing;
  update public.acc_scout_shot s set done = now(), res = y->>'res', img = null
    from jsonb_array_elements(coalesce(p->'shots', '[]'::jsonb)) y where s.id = (y->>'id')::bigint and s.done is null;
  update public.acc_scout_shops s set city = coalesce(y->>'city', s.city), net = coalesce(y->>'net', s.net),
         handle = coalesce(y->>'handle', s.handle), info = coalesce(y->>'info', s.info), name = coalesce(nullif(y->>'name', ''), s.name)
    from jsonb_array_elements(coalesce(p->'shops', '[]'::jsonb)) y where s.id = (y->>'id')::bigint;
  n := coalesce(array_length(ids, 1), 0);
  insert into public.acc_scout_run(n, note) values (n, p->>'note');
  if n = 0 or coalesce((p->>'quiet')::boolean, false) then return n; end if;
  if n <= 3 then
    for r in select * from public.acc_scout where id = any(ids) order by id loop
      b := concat_ws(' · ', nullif(r.shop, ''), r.price, case r.have when 'no' then 'ناقصك' when 'low' then 'رصيدك خلص' when 'ok' then 'عندك متلها' end);
      perform public.acc_notify_push('scout', '🕵️ ' || r.title, b, 'scout', 'scout:' || r.id);
    end loop;
  else
    select string_agg(title || case when shop <> '' then ' (' || shop || ')' else '' end, '، ' order by id) into b
      from (select * from public.acc_scout where id = any(ids) order by id limit 5) q;
    perform public.acc_notify_push('scout', '🕵️ ' || n || ' عروض جديدة بالسوق', b, 'scout', 'scout:' || ids[1]);
  end if;
  return n;
end $$;
revoke all on function public.acc_scout_save(jsonb) from public, anon, authenticated;

-- ===== 🌍 دول عربية (2026-12-23): أحدث أصناف متاجر الأردن ومصر والعراق ولبنان =====
-- الدالة acc-scout-ar (supabase/functions) بتقرا القائمة العلنية لكل متجر مرتين باليوم، بلا ذكاء اصطناعي وبلا صرف.
-- المتجر الجديد: سطر بـ acc_scout_ar_src. shopify = path قائمة products.json، و woo = path زيادة عالرابط (متل &category=40).
create table if not exists public.acc_scout_ar_src(
  id serial primary key,
  cc text not null check (cc in ('JO','EG','IQ','LB')),
  shop text not null,
  kind text not null check (kind in ('shopify','woo')),
  base text not null unique check (base ~ '^https://'),
  path text not null default '',
  cur text not null,
  live boolean not null default true,
  max_id bigint not null default 0,           -- آخر رقم صنف شفناه (woo ما بيكتب تاريخ)
  ok_at timestamptz,
  err text
);
create table if not exists public.acc_scout_ar(
  id bigserial primary key,
  at timestamptz not null default now(),
  day date,                                   -- تاريخ النزول عند المتجر، فاضي = المتجر ما بيكتبه
  cc text not null,
  shop text not null,
  title text not null,
  url text not null unique check (url ~ '^https://'),
  price numeric,
  cur text not null default '',
  usd numeric,
  img text check (img is null or img ~ '^https://'),
  k uuid not null default gen_random_uuid() unique,  -- مفتاح الصورة
  star boolean not null default false,
  hid boolean not null default false
);
create index if not exists acc_scout_ar_at on public.acc_scout_ar(at desc);
alter table public.acc_scout_ar_src enable row level security;
alter table public.acc_scout_ar enable row level security;
revoke all on public.acc_scout_ar_src, public.acc_scout_ar from anon, authenticated;
create policy acc_scout_ar_r on public.acc_scout_ar for select to authenticated using (public.acc_is_owner());
create policy acc_scout_ar_u on public.acc_scout_ar for update to authenticated using (public.acc_is_owner()) with check (public.acc_is_owner());
create policy acc_scout_ar_src_r on public.acc_scout_ar_src for select to authenticated using (public.acc_is_owner());
grant select on public.acc_scout_ar, public.acc_scout_ar_src to authenticated;
grant update (star, hid) on public.acc_scout_ar to authenticated;

-- حفظ جولة، وإشعار واحد فيه كل الجديد
create or replace function public.acc_scout_ar_save(p jsonb) returns int
language plpgsql security definer set search_path to '' as $$
declare x jsonb; nid bigint; ids bigint[] := '{}'; n int; b text;
begin
  for x in select * from jsonb_array_elements(coalesce(p->'items', '[]'::jsonb)) loop
    nid := null;
    insert into public.acc_scout_ar(day, cc, shop, title, url, price, cur, usd, img)
      values (nullif(x->>'day', '')::date, x->>'cc', x->>'shop', left(x->>'title', 300), x->>'url',
              nullif(x->>'price', '')::numeric, coalesce(x->>'cur', ''), nullif(x->>'usd', '')::numeric, nullif(x->>'img', ''))
      on conflict do nothing returning id into nid;
    if nid is not null then ids := ids || nid; end if;
  end loop;
  update public.acc_scout_ar_src s set err = y->>'err', max_id = greatest(s.max_id, coalesce((y->>'max_id')::bigint, 0)),
         ok_at = case when y->>'err' is null then now() else s.ok_at end
    from jsonb_array_elements(coalesce(p->'src', '[]'::jsonb)) y where s.id = (y->>'id')::int;
  n := coalesce(array_length(ids, 1), 0);
  if n = 0 or coalesce((p->>'quiet')::boolean, false) then return n; end if;
  select string_agg(left(title, 60) || ' (' || case cc when 'JO' then 'الأردن' when 'EG' then 'مصر' when 'IQ' then 'العراق' else 'لبنان' end || ')', '، ') into b
    from (select distinct on (shop) * from public.acc_scout_ar where id = any(ids) order by shop, id limit 4) q;
  perform public.acc_notify_push('scout', '🌍 ' || case when n = 1 then 'صنف جديد' when n = 2 then 'صنفين جداد' when n <= 10 then n || ' أصناف جديدة' else n || ' صنف جديد' end || ' بمتاجر الدول العربية', b, 'scout:ar', 'scoutar:' || ids[1]);
  return n;
end $$;
revoke all on function public.acc_scout_ar_save(jsonb) from public, anon, authenticated;
grant execute on function public.acc_scout_ar_save(jsonb) to service_role;

insert into public.acc_scout_ar_src(cc, shop, kind, base, path, cur) values
 ('JO','دكان خليل','shopify','https://dukkankhalil.com','/ar/products.json','JOD'),
 ('JO','عابدين هوم سنتر','shopify','https://abdeenhomecenter.com','/products.json','JOD'),
 ('JO','متجر العائلة','shopify','https://familyjostore.com','/products.json','JOD'),
 ('EG','حوائج','woo','https://hawaaeg.com','','EGP'),
 ('EG','HomePro','shopify','https://homeproeg.com','/products.json','EGP'),
 ('EG','Crackers','shopify','https://crackerseg.com','/products.json','EGP'),
 ('EG','Primo Store','shopify','https://primostore.net','/ar/products.json','EGP'),
 ('EG','Cupindy','shopify','https://www.cupindy.com','/ar/products.json','EGP'),
 ('EG','Cairo Hubs','woo','https://cairohubs.com','','EGP'),
 ('IQ','Newal','shopify','https://www.newal.com','/collections/أدوات-المطبخ/products.json','IQD'),
 ('IQ','عراق شوب','woo','https://iraqshop.online','&category=40','IQD'),
 ('IQ','كارت العراق','shopify','https://cartiraq.com','/collections/home-kitchen/products.json','IQD'),
 ('LB','Dear Home','shopify','https://dearhome.me','/products.json','USD'),
 ('LB','KitchyQuip','shopify','https://kitchyquip.com','/products.json','USD'),
 ('LB','Waf Store','shopify','https://www.wafstorelb.com','/products.json','USD'),
 ('LB','Homedash','woo','https://homedashlb.com','','USD'),
 ('LB','بيت بيتك','woo','https://baitbaitk.store','','USD'),
 ('LB','SmartSouks','shopify','https://smartsouks.com','/collections/home-kitchen/products.json','USD')
on conflict do nothing;

-- 10:07 الصبح و8:07 المسا بتوقيت دمشق
select cron.schedule('acc-scout-ar', '7 7,17 * * *', $$select net.http_post(url:='https://ecvzyptrpekgsouhgbdb.supabase.co/functions/v1/acc-scout-ar', headers:='{"Content-Type":"application/json"}'::jsonb, body:='{}'::jsonb, timeout_milliseconds:=140000)$$);
