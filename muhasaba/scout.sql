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
