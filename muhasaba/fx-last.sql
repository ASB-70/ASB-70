-- آخر سعر بيضل دايماً، مع تنبيه (قرار سام 2027-01-02: «خليك عالسعر»).
-- بيبدّل قاعدة «3 أيام ← المتجر بيخبّي الأسعار» الموجودة بـ store-syp.sql. نفس قاعدة fxLive / defRate بالبرنامج.

create or replace function public.acc_pub_fx_calc() returns numeric
language plpgsql stable security definer set search_path to '' as $$
declare m jsonb; f jsonb; v numeric := 0;
begin
  select data into m from public.acc_docs where path = 'settings/main';
  select data into f from public.acc_docs where path = 'settings/fxauto';
  m := coalesce(m, '{}'::jsonb); f := coalesce(f, '{}'::jsonb);
  -- سعر السوق، إلا إذا التلقائي مطفي، أو في سعر يدوي اليوم، أو السعر اليدوي أحدث من آخر سعر وصل
  if coalesce(m->>'rtAuto', '') <> 'false'
     and coalesce(m->>'rtMan', '') <> to_char(now() at time zone 'Asia/Damascus', 'YYYY-MM-DD')
     and not (coalesce(m->>'rtSrc', '') = 'manual' and coalesce(nullif(m->>'rtAt', '')::timestamptz, '-infinity')
              > coalesce(nullif(f->>'rateAt', '')::timestamptz, '-infinity')) then
    v := coalesce(nullif((f->>'rate')::numeric, 0), (f->'lira'->>'v')::numeric, 0);
  end if;
  if not (v > 0) then v := coalesce((m->>'rate')::numeric, 0); end if;
  if v >= 1000 then v := v / 100; end if;
  return round(greatest(v, 0), 2);
end $$;
revoke all on function public.acc_pub_fx_calc() from public, anon, authenticated;

-- كل نص ساعة: بيجدّد سطر المتجر (المتجر ما بيقبل سطر أقدم من يوم، فلو وقفت acc-fx-rate كلها ما بيفضى)،
-- وبينبّه المدير مرة باليوم بين 9 و21 إذا المصدر واقف وما وصل ولا انكتب سعر من 6 ساعات.
create or replace function public.acc_fx_watch() returns void
language plpgsql security definer set search_path to '' as $$
declare m jsonb; f jsonb; v numeric; lst timestamptz; loc timestamp := now() at time zone 'Asia/Damascus';
begin
  v := public.acc_pub_fx_calc();
  if v > 0 then
    insert into public.pub_prices as p (code, price, updated_at) values ('__FX__', v, now())
    on conflict (code) do update set price = excluded.price, updated_at = now();
  end if;
  select data into m from public.acc_docs where path = 'settings/main';
  select data into f from public.acc_docs where path = 'settings/fxauto';
  m := coalesce(m, '{}'::jsonb); f := coalesce(f, '{}'::jsonb);
  if coalesce(m->>'rtAuto', '') = 'false' or extract(hour from loc) not between 9 and 20 then return; end if;
  -- واقف = المصدرين ما ردّوا، أو الدالة نفسها ما كتبت شي من ساعتين
  if coalesce(f->>'kind', 'err') <> 'err' and coalesce((f->>'at')::timestamptz, '-infinity') > now() - interval '2 hours' then return; end if;
  lst := greatest(coalesce(nullif(f->>'rateAt', '')::timestamptz, '-infinity'),
                  case when m->>'rtSrc' = 'manual' then coalesce(nullif(m->>'rtAt', '')::timestamptz, '-infinity') else '-infinity' end);
  if lst > now() - interval '6 hours' then return; end if;
  perform public.acc_notify_push('fx', '⚠️ سعر الدولار واقف · شركة الثقة',
    'ما وصل سعر جديد' || case when lst > '-infinity' then ' من ' || to_char(lst at time zone 'Asia/Damascus', 'DD/MM HH24:MI') else '' end
    || '. المتجر والبرنامج ماشيين على آخر سعر: ' || trim_scale(v) || E'.\nإذا تغيّر السوق، اكتب سعر اليوم من الصندوق.',
    'cash', 'fxstale:' || to_char(loc, 'YYYY-MM-DD'));
end $$;
revoke all on function public.acc_fx_watch() from public, anon, authenticated;
select cron.schedule('acc-fx-watch', '*/30 * * * *', 'select public.acc_fx_watch()');
