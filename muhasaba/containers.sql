-- 🚢 الحاويات بالبحر (2026-12-27): مكان كل حاوية وموعد وصولها، بيبينوا لصاحب الشركة بس.
-- خدمة acc-cont (supabase/functions) بتجيب المعلومات من مزوّد التتبع وبتحفظها عن طريق acc_cont_save.
-- مفتاح المزوّد سر: إما سر بالسيرفر TRAQO_KEY أو سطر traqo بجدول acc_vault المقفول. ما بينكتب هون ولا بيطلع للتطبيق.
-- محتويات الحاوية وملاحظاتها وتاريخ دخولها المستودع بيكتبها المدير، ومحفوظة بـ acc_docs (fin/cont) متل باقي بيانات البرنامج.

create table if not exists public.acc_cont(
  no text primary key check (no ~ '^[A-Z]{4}[0-9]{7}$'),
  line text not null default '',              -- كود خط الشحن (CMDU / MSCU)
  t jsonb,                                    -- آخر معلومات من المزوّد، بشكل موحّد مهما كان المزوّد
  off text check (off in ('hid','done')),     -- مخفية / دخلت المستودع: ما عاد منسأل عنها
  err text,                                   -- آخر مشكلة بالتحديث
  tried_at timestamptz,
  synced_at timestamptz,
  created_at timestamptz not null default now()
);
alter table public.acc_cont enable row level security;
revoke all on public.acc_cont from anon, authenticated;
create policy acc_cont_r on public.acc_cont for select to authenticated using ((select public.acc_is_owner()));
create policy acc_cont_u on public.acc_cont for update to authenticated using ((select public.acc_is_owner())) with check ((select public.acc_is_owner()));
grant select on public.acc_cont to authenticated;
grant update (off) on public.acc_cont to authenticated;
grant select, insert, update on public.acc_cont to service_role;

-- مين دوره بالتحديث. الحجز هون بيمنع إنو طلبين سوا يصرفوا من حد المزوّد.
create or replace function public.acc_cont_claim(p_no text, p_gap int)
returns table(no text, line text, fresh boolean, age_h numeric) language sql security definer set search_path to '' as $$
  update public.acc_cont c set tried_at = now()
   where c.off is null and (p_no is null or c.no = p_no)
     and (c.tried_at is null or c.tried_at < now() - make_interval(secs => greatest(p_gap, 20)))
  returning c.no, c.line, c.t is null, round((extract(epoch from now() - c.created_at) / 3600)::numeric, 1)
$$;

-- يحفظ آخر معلومات وبيبعت إشعار إذا تغيّر الموعد أو وصلت أو فات موعدها.
create or replace function public.acc_cont_save(p_no text, p_line text, p_t jsonb, p_err text)
returns void language plpgsql security definer set search_path to '' as $$
declare o public.acc_cont%rowtype; oe date; ne date; na date; d int; td date := (now() at time zone 'Asia/Damascus')::date; port text; dn text;
begin
  select * into o from public.acc_cont where no = p_no for update;
  insert into public.acc_cont as c (no, line, t, err, tried_at, synced_at)
    values (p_no, coalesce(p_line, ''), p_t, p_err, now(), case when p_t is not null then now() end)
    on conflict (no) do update set line = coalesce(nullif(excluded.line, ''), c.line), t = coalesce(excluded.t, c.t),
      err = excluded.err, tried_at = now(), synced_at = coalesce(excluded.synced_at, c.synced_at);
  if p_t is null or o.t is null or o.off is not null then return; end if;
  oe := left(o.t->>'eta', 10)::date; ne := left(p_t->>'eta', 10)::date; na := left(p_t->>'ata', 10)::date;
  port := case when p_t->>'to' ~* 'latt?akia' then 'مرفأ اللاذقية' when p_t->>'to' ~* 'tart(o)?us' then 'مرفأ طرطوس' else coalesce(nullif(p_t->>'to', ''), 'المرفأ') end;
  if na is not null then
    if o.t->>'ata' is null then
      perform public.acc_notify_push('cont', '⚓ وصلت الحاوية ' || p_no, 'وصلت على ' || port || ' بتاريخ ' || to_char(na, 'DD/MM/YYYY') || '.', 'cont:' || p_no, 'cont:' || p_no || ':ata');
    end if;
    return;
  end if;
  if oe is not null and ne is not null and oe <> ne then
    d := ne - oe;
    dn := case abs(d) when 1 then 'يوم واحد' when 2 then 'يومين' else abs(d) || case when abs(d) <= 10 then ' أيام' else ' يوم' end end;
    perform public.acc_notify_push('cont', case when d > 0 then '⏰ تأخّرت الحاوية ' else '🚢 تقدّم موعد الحاوية ' end || p_no,
      'الموعد صار ' || to_char(ne, 'DD/MM/YYYY') || ' بدل ' || to_char(oe, 'DD/MM/YYYY') || ' (' || case when d > 0 then 'تأخير' else 'أبكر' end || ' ' || dn || ').',
      'cont:' || p_no, 'cont:' || p_no || ':eta:' || oe || '>' || ne || ':' || td);
  elsif ne is not null and ne < td then
    perform public.acc_notify_push('cont', '⚠️ فات موعد الحاوية ' || p_no, 'كان لازم توصل ' || to_char(ne, 'DD/MM/YYYY') || ' ولسا ما انسجّل وصولها.', 'cont:' || p_no, 'cont:' || p_no || ':late:' || ne);
  end if;
end $$;
revoke all on function public.acc_cont_claim(text,int) from public, anon, authenticated;
revoke all on function public.acc_cont_save(text,text,jsonb,text) from public, anon, authenticated;
grant execute on function public.acc_cont_claim(text,int) to service_role;
grant execute on function public.acc_cont_save(text,text,jsonb,text) to service_role;

-- كل 4 ساعات (المزوّد نفسه بيحدّث كل 12 ساعة، وكل 4 ساعات بآخر يومين):
-- select cron.schedule('acc-cont', '23 */4 * * *', $c$select net.http_post(url:='https://<project>.supabase.co/functions/v1/acc-cont', headers:='{"Content-Type":"application/json"}'::jsonb, body:='{"op":"tick"}'::jsonb, timeout_milliseconds:=140000)$c$);
