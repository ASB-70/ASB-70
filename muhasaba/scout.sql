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
  hot_t text,                                 -- دليل الطلب من المنشور نفسه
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
    insert into public.acc_scout(day, title, shop, city, src, url, price, usd, conf, have, code, note, hot_t)
      values (nullif(x->>'day', '')::date, x->>'title', coalesce(x->>'shop', ''), coalesce(x->>'city', ''), coalesce(x->>'src', ''),
              x->>'url', nullif(x->>'price', ''), nullif(x->>'usd', '')::numeric, coalesce(nullif(x->>'conf', ''), 'w'),
              nullif(x->>'have', ''), nullif(x->>'code', ''), nullif(x->>'note', ''), left(nullif(x->>'hot', ''), 80))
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

-- ===== 🇹🇷 تركيا و🇮🇶 أربيل و🇨🇳 سوق ييوو + زر «جولة هلق» (2026-12-23) =====
-- cc: ER = العراق (أربيل)، TR = تركيا، CN = سوق ييوو (بيروح لجدول acc_scout_yw لأنو جملة: أقل كمية ومورّد)
-- kind: hi = Home Istanbul، lz = متجر على Lezzoo، yw = كلمة بحث بموقع سوق ييوو Yiwugo (shop = اسم الفئة بالعربي)
alter table public.acc_scout_ar_src drop constraint if exists acc_scout_ar_src_cc_check, drop constraint if exists acc_scout_ar_src_kind_check;
alter table public.acc_scout_ar_src add constraint acc_scout_ar_src_cc_check check (cc in ('JO','EG','IQ','LB','TR','ER','CN')),
  add constraint acc_scout_ar_src_kind_check check (kind in ('shopify','woo','hi','lz','yw'));
alter table public.acc_scout_ar add column if not exists orig text;  -- الاسم الأصلي قبل الترجمة

create table if not exists public.acc_scout_yw(
  id bigserial primary key,
  at timestamptz not null default now(),
  day date,                                   -- تاريخ تنزيل الصورة بالسوق
  cat text not null,                          -- الفئة
  title text not null,
  orig text,
  url text not null unique check (url ~ '^https://'),
  price numeric,                              -- سعر الجملة باليوان، price2 = أعلى سعر إذا في مجال
  price2 numeric,
  usd numeric,
  moq text not null default '',
  sup text not null default '',
  sup_url text check (sup_url is null or sup_url ~ '^https://'),
  mart text not null default '',
  img text check (img is null or img ~ '^https://'),
  k uuid not null default gen_random_uuid() unique,
  star boolean not null default false,
  hid boolean not null default false
);
create index if not exists acc_scout_yw_at on public.acc_scout_yw(at desc);
-- كل كبسة على زر «جولة هلق» بتشغّل جولة منافسين
create table if not exists public.acc_scout_ask(id bigserial primary key, at timestamptz not null default now(), ok boolean not null default true, err text);
alter table public.acc_scout_yw enable row level security;
alter table public.acc_scout_ask enable row level security;
revoke all on public.acc_scout_yw, public.acc_scout_ask from anon, authenticated;
create policy acc_scout_yw_r on public.acc_scout_yw for select to authenticated using (public.acc_is_owner());
create policy acc_scout_yw_u on public.acc_scout_yw for update to authenticated using (public.acc_is_owner()) with check (public.acc_is_owner());
create policy acc_scout_ask_r on public.acc_scout_ask for select to authenticated using (public.acc_is_owner());
grant select on public.acc_scout_yw, public.acc_scout_ask to authenticated;
grant update (star, hid) on public.acc_scout_yw to authenticated;

-- حفظ جولة المتاجر وييوو، وإشعار واحد فيه عدد الجديد بكل بلد. q=1: متجر أول مرة بينقرا، بلا إشعار
create or replace function public.acc_scout_ar_save(p jsonb) returns int
language plpgsql security definer set search_path to '' as $$
declare x jsonb; nid bigint; n int := 0; nn int := 0; c jsonb := '{}'; k text; b text; ref text;
begin
  for x in select * from jsonb_array_elements(coalesce(p->'items', '[]'::jsonb)) loop
    nid := null; k := x->>'cc';
    if k = 'CN' then
      insert into public.acc_scout_yw(day, cat, title, url, price, price2, usd, moq, sup, sup_url, mart, img)
        values (nullif(x->>'day', '')::date, x->>'shop', left(x->>'title', 300), x->>'url', nullif(x->>'price', '')::numeric, nullif(x->>'price2', '')::numeric,
                nullif(x->>'usd', '')::numeric, left(coalesce(x->>'moq', ''), 60), left(coalesce(x->>'sup', ''), 120), nullif(x->>'sup_url', ''), coalesce(x->>'mart', ''), nullif(x->>'img', ''))
        on conflict do nothing returning id into nid;
    else
      insert into public.acc_scout_ar(day, cc, shop, title, url, price, cur, usd, img)
        values (nullif(x->>'day', '')::date, k, x->>'shop', left(x->>'title', 300), x->>'url',
                nullif(x->>'price', '')::numeric, coalesce(x->>'cur', ''), nullif(x->>'usd', '')::numeric, nullif(x->>'img', ''))
        on conflict do nothing returning id into nid;
    end if;
    if nid is null then continue; end if;
    n := n + 1;
    if x->>'q' is null then nn := nn + 1; c := c || jsonb_build_object(k, coalesce((c->>k)::int, 0) + 1); ref := coalesce(ref, k || nid); end if;
  end loop;
  update public.acc_scout_ar_src s set err = y->>'err', max_id = greatest(s.max_id, coalesce((y->>'max_id')::bigint, 0)),
         ok_at = case when y->>'err' is null then now() else s.ok_at end
    from jsonb_array_elements(coalesce(p->'src', '[]'::jsonb)) y where s.id = (y->>'id')::int;
  if nn = 0 then return n; end if;
  select string_agg(l.nm || ' ' || (c->>l.k), ' · ' order by l.o) into b
    from (values (1,'TR','تركيا'),(2,'CN','سوق ييوو'),(3,'ER','أربيل'),(4,'IQ','العراق'),(5,'LB','لبنان'),(6,'JO','الأردن'),(7,'EG','مصر')) l(o,k,nm) where c ? l.k;
  perform public.acc_notify_push('scout', '🌍 ' || case when nn = 1 then 'صنف جديد' when nn = 2 then 'صنفين جداد' when nn <= 10 then nn || ' أصناف جديدة' else nn || ' صنف جديد' end || ' من برّا سوريا',
    b, case when c - 'CN' = '{}'::jsonb then 'scout:yw' else 'scout:ar' end, 'scoutar:' || ref);
  return n;
end $$;
revoke all on function public.acc_scout_ar_save(jsonb) from public, anon, authenticated;
grant execute on function public.acc_scout_ar_save(jsonb) to service_role;

-- الأسماء اللي لسا بلا عربي، وحفظ ترجمتها. الجولة المجدولة بتترجمهم بطريقها، وhide=true بيخفي اللي مو أدوات منزلية. t: ar = المتاجر، yw = ييوو
create or replace function public.acc_scout_tr_list(p_n int default 40) returns table(t text, id bigint, title text)
language sql stable security definer set search_path to '' as $$
  select * from (select 'yw'::text, y.id, y.title from public.acc_scout_yw y where y.orig is null and not y.hid and y.title !~ '[ء-ي]'
    union all select 'ar', a.id, a.title from public.acc_scout_ar a where a.orig is null and not a.hid and a.title !~ '[ء-ي]') q(t, id, title) order by 2 desc limit least(p_n, 400)
$$;
create or replace function public.acc_scout_tr_save(p jsonb) returns int
language plpgsql security definer set search_path to '' as $$
declare a int; b int;
begin
  update public.acc_scout_ar s set hid = true from jsonb_array_elements(p) x where x->>'t' = 'ar' and x->>'hide' = 'true' and s.id = (x->>'id')::bigint and s.orig is null and not s.star;
  update public.acc_scout_yw s set hid = true from jsonb_array_elements(p) x where x->>'t' = 'yw' and x->>'hide' = 'true' and s.id = (x->>'id')::bigint and s.orig is null and not s.star;
  update public.acc_scout_ar s set orig = s.title, title = left(btrim(x->>'title'), 200) from jsonb_array_elements(p) x
    where x->>'t' = 'ar' and s.id = (x->>'id')::bigint and s.orig is null and x->>'title' ~ '[ء-ي]'; get diagnostics a = row_count;
  update public.acc_scout_yw s set orig = s.title, title = left(btrim(x->>'title'), 200) from jsonb_array_elements(p) x
    where x->>'t' = 'yw' and s.id = (x->>'id')::bigint and s.orig is null and x->>'title' ~ '[ء-ي]'; get diagnostics b = row_count;
  return a + b;
end $$;
revoke all on function public.acc_scout_tr_list(int), public.acc_scout_tr_save(jsonb) from public, anon, authenticated;

-- حماية الزر: جولة منافسين وحدة بالساعة، و3 باليوم (بتوقيت دمشق). بترجع رقم الكبسة، أو إيمتى بيصير فيه
create or replace function public.acc_scout_claim() returns jsonb
language plpgsql security definer set search_path to '' as $$
declare l timestamptz; n int; d timestamptz := date_trunc('day', now() at time zone 'Asia/Damascus') at time zone 'Asia/Damascus'; i bigint;
begin
  perform pg_advisory_xact_lock(hashtext('acc_scout_claim'));
  select max(at), count(*) filter (where at >= d) into l, n from public.acc_scout_ask where ok;
  if n >= 3 then return jsonb_build_object('next', d + interval '1 day'); end if;
  if l > now() - interval '1 hour' then return jsonb_build_object('next', l + interval '1 hour'); end if;
  insert into public.acc_scout_ask default values returning id into i;
  return jsonb_build_object('id', i);
end $$;
create or replace function public.acc_scout_unclaim(p_id bigint, p_err text) returns void
language sql security definer set search_path to '' as $$ update public.acc_scout_ask set ok = false, err = left(p_err, 200) where id = p_id $$;
revoke all on function public.acc_scout_claim(), public.acc_scout_unclaim(bigint, text) from public, anon, authenticated;
grant execute on function public.acc_scout_claim(), public.acc_scout_unclaim(bigint, text) to service_role;

insert into public.acc_scout_ar_src(cc, shop, kind, base, path, cur) values
 ('TR','Evle','shopify','https://www.evle.com.tr','/products.json','TRY'),
 ('TR','Nehir','shopify','https://www.nehir.com.tr','/products.json','TRY'),
 ('TR','Jumbo','shopify','https://www.jumbo.com.tr','/products.json','TRY'),
 ('TR','Rakle','shopify','https://www.rakle.com.tr','/products.json','TRY'),
 ('TR','Viracasa','shopify','https://viracasa.com','/products.json','TRY'),
 ('TR','Şahane Pazar','shopify','https://sahanepazar.com','/products.json','TRY'),
 ('TR','King','shopify','https://king.com.tr','/products.json','TRY'),
 ('TR','Soley','shopify','https://soley.com.tr','/products.json','TRY'),
 ('ER','Home Istanbul','hi','https://homeistanbul.com/home-decoration-ar','?category_id=79%2C84%2C76%2C81&sort=p.date_added&order=DESC','IQD'),
 ('ER','Nest Home','lz','https://www.lezzoo.com/ar/erbil/m/nest-home-8325','','IQD'),
 ('CN','أطقم قهوة وفناجين','yw','https://en.yiwugo.com/search/s.html?queryKey=ceramic+coffee+set','','CNY'),
 ('CN','مكات','yw','https://en.yiwugo.com/search/s.html?queryKey=ceramic+mug+gift+box','','CNY'),
 ('CN','أطقم شاي','yw','https://en.yiwugo.com/search/s.html?queryKey=ceramic+tea+set','','CNY'),
 ('CN','مراطبين وبهارات','yw','https://en.yiwugo.com/search/s.html?queryKey=ceramic+seasoning+jar+set','','CNY'),
 ('CN','صحون وزبادي','yw','https://en.yiwugo.com/search/s.html?queryKey=ceramic+tableware+set','','CNY'),
 ('CN','ضيافة وتقديم','yw','https://en.yiwugo.com/search/s.html?queryKey=fruit+plate+snack+tray','','CNY'),
 ('CN','كاسات بلور','yw','https://en.yiwugo.com/search/s.html?queryKey=glass+cup+set','','CNY'),
 ('CN','رفايع مطبخ','yw','https://en.yiwugo.com/search/s.html?queryKey=kitchen+gadgets','','CNY'),
 ('CN','تنظيم وتخزين','yw','https://en.yiwugo.com/search/s.html?queryKey=kitchen+storage+rack+organizer','','CNY')
on conflict do nothing;

-- ===== 🔥 الأحدث واللي عم ينباع بس (قاعدة سام 2026-12-23) =====
-- best = قائمة «الأكثر مبيعاً» العلنية بمتجر shopify. hot = مكان الصنف فيها (أو بترتيب المبيع عند woo)، hot_t = الجملة اللي بتبيّن عالكرت، out = خلصت الكمية عندهم
alter table public.acc_scout_ar_src add column if not exists best text;
alter table public.acc_scout_ar add column if not exists hot int, add column if not exists hot_t text, add column if not exists out boolean not null default false;
alter table public.acc_scout add column if not exists hot_t text;  -- دليل الطلب من المنشور نفسه (مشاهدات، خلصت الكمية، رجع توفّر)

update public.acc_scout_ar_src s set best = v.b from (values
 ('دكان خليل','best-sellers'),('متجر العائلة','الأكثر-مبيعاً'),('HomePro','best-sellers'),('Crackers','avada-best-sellers'),('Cupindy','best-seller'),
 ('Newal','best-sellers'),('KitchyQuip','best-sellers'),('Viracasa','cok-satanlar'),('Evle','cok-satanlar'),('Nehir','ayin-en-cok-satanlari'),('Soley','cok-satanlar-2')) v(n, b)
 where s.shop = v.n and s.kind = 'shopify';
insert into public.acc_scout_ar_src(cc, shop, kind, base, path, cur) values
 ('CN','مطرات وتروامس','yw','https://en.yiwugo.com/search/s.html?queryKey=vacuum+flask+thermos','','CNY'),
 ('CN','علب حفظ طعام','yw','https://en.yiwugo.com/search/s.html?queryKey=food+storage+container+set','','CNY'),
 ('CN','تنظيف ومماسح','yw','https://en.yiwugo.com/search/s.html?queryKey=mop+cleaning+brush','','CNY'),
 ('CN','طناجر ومقالي','yw','https://en.yiwugo.com/search/s.html?queryKey=cookware+pot+set','','CNY'),
 ('CN','أدوات حمام','yw','https://en.yiwugo.com/search/s.html?queryKey=bathroom+accessories+set','','CNY')
on conflict do nothing;

-- نفس الدالة، والصنف الموجود بيتحدّث دليل مبيعه. صنف قديم عنا صار من الأكثر مبيعاً ما بيرجع بيبعت إشعار
create or replace function public.acc_scout_ar_save(p jsonb) returns int
language plpgsql security definer set search_path to '' as $$
declare x jsonb; nid bigint; isn boolean; n int := 0; nn int := 0; h int := 0; c jsonb := '{}'; kk text; b text; ref text;
begin
  -- المتاجر اللي انقرا دليل مبيعها هالمرة: منمسح القديم وبيرجع بينكتب من جديد
  update public.acc_scout_ar a set hot = null, hot_t = null from public.acc_scout_ar_src s, jsonb_array_elements(coalesce(p->'src', '[]'::jsonb)) y
    where s.id = (y->>'id')::int and y->>'hot' = 'true' and a.shop = s.shop and a.cc = s.cc and a.hot is not null;
  for x in select * from jsonb_array_elements(coalesce(p->'items', '[]'::jsonb)) loop
    nid := null; isn := true; kk := x->>'cc';
    if kk = 'CN' then
      insert into public.acc_scout_yw(day, cat, title, url, price, price2, usd, moq, sup, sup_url, mart, img)
        values (nullif(x->>'day', '')::date, x->>'shop', left(x->>'title', 300), x->>'url', nullif(x->>'price', '')::numeric, nullif(x->>'price2', '')::numeric,
                nullif(x->>'usd', '')::numeric, left(coalesce(x->>'moq', ''), 60), left(coalesce(x->>'sup', ''), 120), nullif(x->>'sup_url', ''), coalesce(x->>'mart', ''), nullif(x->>'img', ''))
        on conflict (url) do update set day = least(acc_scout_yw.day, excluded.day) returning id, (xmax = 0) into nid, isn;
    else
      insert into public.acc_scout_ar(day, cc, shop, title, url, price, cur, usd, img, hot, hot_t, out)
        values (nullif(x->>'day', '')::date, kk, x->>'shop', left(x->>'title', 300), x->>'url',
                nullif(x->>'price', '')::numeric, coalesce(x->>'cur', ''), nullif(x->>'usd', '')::numeric, nullif(x->>'img', ''), (x->>'hot')::int, left(x->>'hot_t', 80), coalesce((x->>'out')::boolean, false))
        on conflict (url) do update set hot = excluded.hot, hot_t = excluded.hot_t, out = excluded.out, day = case when kk = 'ER' then acc_scout_ar.day else coalesce(acc_scout_ar.day, excluded.day) end returning id, (xmax = 0) into nid, isn;
    end if;
    if nid is null or not isn then continue; end if;
    n := n + 1;
    if x->>'q' is null then nn := nn + 1; if x->>'hot' is not null then h := h + 1; end if; c := c || jsonb_build_object(kk, coalesce((c->>kk)::int, 0) + 1); ref := coalesce(ref, kk || nid); end if;
  end loop;
  update public.acc_scout_ar_src s set err = y->>'err', max_id = greatest(s.max_id, coalesce((y->>'max_id')::bigint, 0)),
         ok_at = case when y->>'err' is null then now() else s.ok_at end
    from jsonb_array_elements(coalesce(p->'src', '[]'::jsonb)) y where s.id = (y->>'id')::int;
  if nn = 0 then return n; end if;
  select string_agg(l.nm || ' ' || (c->>l.k), ' · ' order by l.o) into b
    from (values (1,'TR','تركيا'),(2,'CN','سوق ييوو'),(3,'ER','أربيل'),(4,'IQ','العراق'),(5,'LB','لبنان'),(6,'JO','الأردن'),(7,'EG','مصر')) l(o,k,nm) where c ? l.k;
  if h > 0 then b := '🔥 ' || h || ' منهم من الأكثر مبيعاً. ' || b; end if;
  perform public.acc_notify_push('scout', '🌍 ' || case when nn = 1 then 'صنف جديد' when nn = 2 then 'صنفين جداد' when nn <= 10 then nn || ' أصناف جديدة' else nn || ' صنف جديد' end || ' من برّا سوريا',
    b, case when c - 'CN' = '{}'::jsonb then 'scout:yw' else 'scout:ar' end, 'scoutar:' || ref);
  return n;
end $$;

-- ===== 🏭 المعامل + 🎁 الهدايا (2026-12-27): أصناف المعامل قبل ما توصل سوق ييوو =====
-- الجولة الأسبوعية بتكتب بـ acc_scout_fac_save بس. الهدايا ما إلها جدول: بتنفرز بالتطبيق من acc_scout_ar.
-- cc: CN الصين، TR تركيا (حساب يوم الوصول بالتطبيق). verdict: go قنصة، try كمية قليلة، wait اسأل أول، no اتركه.
create table if not exists public.acc_scout_fac(
  id bigint generated always as identity primary key,
  at timestamptz not null default now(),
  day date,                                   -- التاريخ المكتوب عند المعمل، أو فاضي
  kind text not null check (kind in ('porcelain','glass','steel','gift','stock')),
  cc text not null check (cc in ('CN','TR')),
  title text not null check (length(title) between 1 and 200),
  fac text not null,
  place text not null default '',
  url text not null unique check (url ~ '^https://'),
  img text check (img is null or img ~ '^https://'),
  price text not null default '',
  moq text not null default '',
  rival text not null default '',             -- مين عندو ياه: نتيجة الفحص
  ready boolean not null default false,       -- بضاعة جاهزة، بلا وقت تصنيع
  verdict text not null default 'wait' check (verdict in ('go','try','wait','no')),
  why text not null default '',
  sure text not null default '',              -- شو تأكدنا منه عن المعمل
  item_en text not null default '',           -- اسم الصنف بالإنكليزي لرسالة المعمل
  wa text not null default '' check (wa ~ '^[0-9]*$'),
  tel text not null default '',
  mail text not null default '',
  star boolean not null default false,
  hid boolean not null default false,
  k uuid not null default gen_random_uuid()
);
alter table public.acc_scout_fac enable row level security;
revoke all on public.acc_scout_fac from anon, authenticated;
drop policy if exists acc_scout_fac_r on public.acc_scout_fac;
drop policy if exists acc_scout_fac_u on public.acc_scout_fac;
create policy acc_scout_fac_r on public.acc_scout_fac for select to authenticated using (public.acc_is_owner());
create policy acc_scout_fac_u on public.acc_scout_fac for update to authenticated using (public.acc_is_owner()) with check (public.acc_is_owner());
grant select on public.acc_scout_fac to authenticated;
grant update (star, hid) on public.acc_scout_fac to authenticated;

-- نفس الرابط = تحديث (السعر والحكم)، والجديد بس بيبعت إشعار، والـ no ما بيبعت
create or replace function public.acc_scout_fac_save(p jsonb) returns int
language plpgsql security definer set search_path to '' as $$
declare x jsonb; nid bigint; isn boolean; n int := 0; g int := 0; b text; ref bigint;
begin
  for x in select * from jsonb_array_elements(coalesce(p->'items', '[]'::jsonb)) loop
    insert into public.acc_scout_fac(day, kind, cc, title, fac, place, url, img, price, moq, rival, ready, verdict, why, sure, item_en, wa, tel, mail)
      values (nullif(x->>'day', '')::date, x->>'kind', x->>'cc', left(btrim(x->>'title'), 200), left(x->>'fac', 80), left(coalesce(x->>'place', ''), 80), x->>'url', nullif(x->>'img', ''),
              left(coalesce(x->>'price', ''), 80), left(coalesce(x->>'moq', ''), 80), left(coalesce(x->>'rival', ''), 160), coalesce((x->>'ready')::boolean, false), coalesce(x->>'verdict', 'wait'),
              left(coalesce(x->>'why', ''), 300), left(coalesce(x->>'sure', ''), 300), left(coalesce(x->>'item_en', ''), 200), regexp_replace(coalesce(x->>'wa', ''), '\D', '', 'g'), left(coalesce(x->>'tel', ''), 40), left(coalesce(x->>'mail', ''), 80))
      on conflict (url) do update set price = excluded.price, moq = excluded.moq, rival = excluded.rival, ready = excluded.ready, verdict = excluded.verdict, why = excluded.why,
        img = coalesce(excluded.img, acc_scout_fac.img), day = coalesce(acc_scout_fac.day, excluded.day)
      returning id, (xmax = 0) into nid, isn;
    if not isn then continue; end if;
    n := n + 1;
    if x->>'verdict' in ('go', 'try') then g := g + 1; ref := coalesce(ref, nid); b := concat_ws('، ', b, left(btrim(x->>'title'), 60)); end if;
  end loop;
  if g > 0 and not coalesce((p->>'quiet')::boolean, false) then
    perform public.acc_notify_push('scout', '🏭 ' || case when g = 1 then 'صنف جديد من معمل' when g = 2 then 'صنفين جداد من المعامل' when g <= 10 then g || ' أصناف جديدة من المعامل' else g || ' صنف جديد من المعامل' end, left(b, 180), 'scout:fac', 'scoutfac:' || ref);
  end if;
  return n;
end $$;
revoke all on function public.acc_scout_fac_save(jsonb) from public, anon, authenticated;
grant execute on function public.acc_scout_fac_save(jsonb) to service_role;

-- مستوردين بينقروا مرة بالأسبوع بس (live = كل جولة يومية)
alter table public.acc_scout_shops add column if not exists wk boolean not null default false;
