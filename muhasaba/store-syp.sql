-- المتجر بالليرة السورية بس (سام 2026-12-26). انطبق على قاعدة البيانات الحية بنفس اليوم بعد نسخة acc_make_backup رقم 106.
-- سعر الصرف بينزل بسطر '__FX__' بجدول pub_prices من السيرفر لحاله، بنفس قاعدة البرنامج (fxLive / defRate):
-- LiraScope إذا التلقائي شغّال وما في سعر يدوي اليوم، وإلا سعر الإعدادات. سعر أقدم من 3 أيام والتلقائي شغّال = 0، والمتجر بيكتب «السعر عم يتحدّث».
-- ⚠️ من 2027-01-02 acc_pub_fx_calc صارت بملف fx-last.sql (آخر سعر بيضل دايماً، بلا حد 3 أيام). لا تشغّل النسخة اللي هون.

create or replace function public.acc_pub_fx_calc() returns numeric
language plpgsql stable security definer set search_path to '' as $$
declare m jsonb; f jsonb; v numeric := 0; at timestamptz;
begin
  select data into m from public.acc_docs where path = 'settings/main';
  select data into f from public.acc_docs where path = 'settings/fxauto';
  m := coalesce(m, '{}'::jsonb); f := coalesce(f, '{}'::jsonb);
  if coalesce(m->>'rtAuto', '') <> 'false'
     and coalesce(m->>'rtMan', '') <> to_char(now() at time zone 'Asia/Damascus', 'YYYY-MM-DD')
     and f->>'kind' in ('ok', 'diff') then
    v := coalesce(nullif((f->'lira'->>'v')::numeric, 0), (f->>'rate')::numeric, 0);
    at := coalesce(f->'lira'->>'at', f->>'rateAt', f->>'at')::timestamptz;
    if at is not null and at < now() - interval '3 days' then v := 0; end if;
  end if;
  if not (v > 0) then
    v := coalesce((m->>'rate')::numeric, 0);
    if coalesce(m->>'rtAuto', '') <> 'false'
       and coalesce((m->>'rtAt')::timestamptz, '-infinity'::timestamptz) < now() - interval '3 days' then v := 0; end if;
  end if;
  if v >= 1000 then v := v / 100; end if;
  return round(greatest(v, 0), 2);
end $$;
revoke all on function public.acc_pub_fx_calc() from public, anon, authenticated;

create or replace function public.acc_pub_fx_trg() returns trigger
language plpgsql security definer set search_path to '' as $$
declare v numeric;
begin
  if new.path in ('settings/fxauto', 'settings/main') then
    begin
      v := public.acc_pub_fx_calc();
      insert into public.pub_prices as p (code, price, updated_at) values ('__FX__', v, now())
      on conflict (code) do update set price = excluded.price, updated_at = now()
        where p.price is distinct from excluded.price or p.updated_at < now() - interval '5 minutes';
    exception when others then null; -- المتجر ما بيوقّف حفظ البرنامج أبداً
    end;
  end if;
  return null;
end $$;
revoke all on function public.acc_pub_fx_trg() from public, anon, authenticated;
create or replace trigger acc_pub_fx after insert or update on public.acc_docs for each row execute function public.acc_pub_fx_trg();

-- سعر الصرف والمجموع بالليرة متل ما شافهم الزبون وقت الطلب
alter table public.orders add column if not exists rate numeric, add column if not exists total_syp numeric;

create or replace function public.orders_guard() returns trigger
language plpgsql security definer set search_path to '' as $$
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
    if (select count(*) from public.orders where created_at > now() - interval '1 hour') >= 20 then
      raise exception 'too many orders, try later';
    end if;
    if new.phone is not null and (select count(*) from public.orders where phone = new.phone and created_at > now() - interval '10 minutes') >= 3 then
      raise exception 'too many orders from this phone';
    end if;
  end if;
  return new;
end $$;

-- مبلغ الطلبية بالإشعار: بالليرة دايماً
create or replace function public.acc_order_syp(o public.orders) returns text
language sql stable security definer set search_path to '' as $$
  select case when s.v > 0 then to_char(round(s.v), 'FM999,999,999,999') || ' ل.س' end
  from (select coalesce(o.total_syp, o.total * coalesce(o.rate, nullif(public.acc_pub_fx_calc(), 0))) v) s $$;
revoke all on function public.acc_order_syp(public.orders) from public, anon, authenticated;

create or replace function public.acc_notify_orders() returns trigger
language plpgsql security definer set search_path to '' as $$
begin
  begin
    perform public.acc_notify_push('order', '🛒 طلبية جديدة من المتجر',
      concat_ws(' · ', nullif(new.name, ''), nullif(new.city, ''), public.acc_order_syp(new)),
      'ord', 'ord:' || new.id::text);
  exception when others then null; end;
  return null;
end $$;

create or replace function public.acc_notify_orders_staff() returns trigger
language plpgsql security definer set search_path to '' as $$
begin
  perform public.acc_notify_viewers('order', '🛒 طلبية جديدة من المتجر',
    concat_ws(' · ', nullif(new.name, ''), nullif(new.city, ''), public.acc_order_syp(new)), 'ord', 'ord:' || new.id::text);
  return null;
exception when others then return null;
end $$;

-- أول تعبئة للسعر
insert into public.pub_prices (code, price, updated_at) values ('__FX__', public.acc_pub_fx_calc(), now())
on conflict (code) do update set price = excluded.price, updated_at = now();
