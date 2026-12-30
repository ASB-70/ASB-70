-- سدّ نقاط الضعف (2026-12-30، نسخة احتياطية #139 قبله). طُبّق على السيرفر.
-- 1) الموظف (بيّاع): بيحذف ويعدّل مسوداته هو بس وقبل ما تصير فاتورة. مسودات غيره والمسلّمة ما بتنمسح ولا بتتغيّر من حسابه
--    (مسموح بس: علامة الطباعة، الموعد والملاحظة للمسودة الناطرة، والرقم إذا كان فاضي). الزبون الجديد من عنده بيبدا برصيد صفر.
--    السيرفر بيصلّح الكتابة لحالو بدل ما يرفضها، فشغل الموظف بلا نت ما بيعلق.
create or replace function public.acc_seller_guard() returns trigger
language plpgsql security definer set search_path = ''
as $fn$
declare me text; o jsonb; n jsonb; k text; res jsonb := '[]'::jsonb; mine boolean; olds jsonb; news jsonb; b jsonb;
begin
  if auth.uid() is null or not public.acc_is_seller() then return new; end if;
  if tg_op = 'INSERT' and new.col = 'customers' then
    new.data := (new.data - 'limit' - 'age' - 'lastPay') || jsonb_build_object('balance', 0); return new; end if;
  if tg_op = 'INSERT' and new.col = 'ledgers' then new.data := '{"tx":[]}'::jsonb; return new; end if;
  if new.path is distinct from 'meta/orders' then return new; end if;
  -- upsert على ملف موجود: القاعدة بتتطبّق بخطوة التعديل
  if tg_op = 'INSERT' and exists (select 1 from public.acc_docs d where d.path = new.path) then return new; end if;
  me := lower(public.acc_my_email());
  news := case when jsonb_typeof(new.data->'list') = 'array' then new.data->'list' else '[]'::jsonb end;
  if tg_op = 'UPDATE' then
    olds := case when jsonb_typeof(old.data->'list') = 'array' then old.data->'list' else '[]'::jsonb end;
    b := old.data;
  else olds := '[]'::jsonb; b := '{}'::jsonb; end if;
  for o in select e.value from jsonb_array_elements(olds) with ordinality e(value, i) order by e.i loop
    select e.value into n from jsonb_array_elements(news) e(value) where e.value->>'id' = o->>'id' limit 1;
    mine := lower(coalesce(o->>'by', '')) = me and coalesce(o->>'invNo', '') = '' and coalesce(o->>'st', '') <> 'd';
    if n is null then
      if not mine then res := res || jsonb_build_array(o); end if;
      continue;
    end if;
    if n = o then res := res || jsonb_build_array(o); continue; end if;
    if mine then
      foreach k in array array['st','invNo','invId','doneAt','by','byName'] loop
        n := n - k; if o ? k then n := n || jsonb_build_object(k, o->k); end if;
      end loop;
      res := res || jsonb_build_array(n);
    else
      if n ? 'printed' then o := o || jsonb_build_object('printed', n->'printed'); end if;
      if coalesce(o->>'no', '') = '' and n ? 'no' then o := o || jsonb_build_object('no', n->'no'); end if;
      if coalesce(o->>'st', '') <> 'd' then
        if n ? 'due' then o := o || jsonb_build_object('due', n->'due'); end if;
        if n ? 'note' then o := o || jsonb_build_object('note', n->'note'); end if;
      end if;
      res := res || jsonb_build_array(o);
    end if;
  end loop;
  -- المسودات الجديدة: باسم صاحبها، وناطرة تأكيد المدير
  select res || coalesce(jsonb_agg((e.value - 'invNo' - 'invId' - 'doneAt') || jsonb_build_object('by', me, 'st', 'w') order by e.i), '[]'::jsonb) into res
    from jsonb_array_elements(news) with ordinality e(value, i)
    where not exists (select 1 from jsonb_array_elements(olds) x(value) where x.value->>'id' = e.value->>'id');
  new.data := b || jsonb_build_object('list', res);
  return new;
end $fn$;
revoke all on function public.acc_seller_guard() from public, anon, authenticated;
create or replace trigger acc_seller_guard before insert or update on public.acc_docs for each row execute function public.acc_seller_guard();

-- 2) طلبات المتجر: الحد لكل جهاز لحالو (10 بالساعة) بدل 20 للكل سوا. عنوان الجهاز بينحفظ مشفّر (hash) مو متل ما هو.
create table if not exists public.acc_order_src(id bigint generated always as identity primary key, h text not null, at timestamptz not null default now());
create index if not exists acc_order_src_h on public.acc_order_src(h, at);
alter table public.acc_order_src enable row level security;
revoke all on public.acc_order_src from anon, authenticated;

create or replace function public.orders_guard() returns trigger
language plpgsql security definer set search_path = ''
as $fn$
declare hd jsonb; ip text; hs text;
begin
  if auth.role() = 'anon' then
    if new.status is distinct from 'new' then raise exception 'bad status'; end if;
    if length(coalesce(new.name,'')) > 80 or length(coalesce(new.phone,'')) > 25 or length(coalesce(new.gov,'')) > 40
       or length(coalesce(new.city,'')) > 80 or length(coalesce(new.pay,'')) > 40 or length(coalesce(new.ship,'')) > 120
       or length(coalesce(new.inv,'')) > 40 or octet_length(coalesce(new.items::text,'')) > 60000 then
      raise exception 'order too large';
    end if;
    if new.rate is not null and not (new.rate > 0 and new.rate < 100000) then new.rate := null; end if;
    if new.total_syp is not null and not (new.total_syp >= 0 and new.total_syp < 1e12) then new.total_syp := null; end if;
    new.admin_note := null;
    begin hd := nullif(current_setting('request.headers', true), '')::jsonb; exception when others then hd := null; end;
    ip := coalesce(nullif(hd->>'cf-connecting-ip', ''), nullif(btrim(split_part(coalesce(hd->>'x-forwarded-for', ''), ',', 1)), ''), '');
    hs := md5('thiqa-ord:' || ip);
    if (select count(*) from public.acc_order_src s where s.h = hs and s.at > now() - interval '1 hour') >= (case when ip = '' then 20 else 10 end) then
      raise exception 'too many orders, try later';
    end if;
    -- سقف أمان عام، بعيد عن أي يوم شغل حقيقي
    if (select count(*) from public.orders where created_at > now() - interval '1 hour') >= 200 then
      raise exception 'too many orders, try later';
    end if;
    if new.phone is not null and (select count(*) from public.orders where phone = new.phone and created_at > now() - interval '10 minutes') >= 3 then
      raise exception 'too many orders from this phone';
    end if;
    insert into public.acc_order_src(h) values (hs);
  end if;
  return new;
end $fn$;

-- 3) النسخة التلقائية صار فيها كمان: طلبات المتجر، بصمات الدوام، ومحادثة الموظفين (نصوصها)
create or replace function public.acc_backup_extra() returns trigger
language plpgsql security definer set search_path = ''
as $fn$
begin
  begin
    new.data := new.data || jsonb_build_object('extra', jsonb_build_object(
      'orders', (select coalesce(jsonb_agg(to_jsonb(t)), '[]'::jsonb) from public.orders t),
      'acc_att', (select coalesce(jsonb_agg(to_jsonb(t)), '[]'::jsonb) from public.acc_att t),
      'acc_chat', (select coalesce(jsonb_agg(to_jsonb(t)), '[]'::jsonb) from public.acc_chat t)));
    new.bytes := octet_length(new.data::text);
  exception when others then null; end; -- النسخة الأساسية ما بتوقف أبداً بسبب الزيادة
  return new;
end $fn$;
revoke all on function public.acc_backup_extra() from public, anon, authenticated;
create or replace trigger acc_backup_extra before insert on public.acc_backups for each row execute function public.acc_backup_extra();
