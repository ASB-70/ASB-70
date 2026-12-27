-- 🏷️ سعر السوق (2026-12-27): سعر سمعه المدير أو الموظف عن صنف عندنا، و«راحت عالسعر».
-- الكتابة عن طريق acc_mkt_add بس (المدير والبيّاع). القراءة لصاحب الشركة لحاله: الموظف ما بيقرا ولا سعر، حتى اللي سجّله هو.

create table if not exists public.acc_mkt(
  id text primary key check (id ~ '^[a-z0-9]{8,40}$'),   -- من الجهاز: إذا انبعتت مرتين بتنحفظ مرة وحدة
  at timestamptz not null default now(),
  by text not null default '',
  code text not null check (length(code) between 1 and 80),
  name text not null default '' check (length(name) <= 200),
  px numeric check (px > 0 and px < 1e10),               -- متل ما انكتب
  cur text not null default 'usd' check (cur in ('usd','syp')),
  usd numeric check (usd > 0 and usd < 1e7),             -- بالدولار لوحدة الصنف (الدزينة إذا بينباع بالدزينة)
  tier text not null default 'w' check (tier in ('w','r')), -- جملة / مفرق
  area text not null default '' check (length(area) <= 60),
  src text not null default '' check (length(src) <= 120),
  lost boolean not null default false,                    -- ما اشترى، راحت عالسعر
  our numeric check (our >= 0 and our < 1e7),             -- سعرنا وقتها
  cust text not null default '' check (length(cust) <= 120),
  img text check (img is null or (length(img) < 1500000 and img like 'data:image/%')),
  pic boolean generated always as (img is not null) stored,
  hid boolean not null default false,
  check (usd is not null or lost)
);
create index if not exists acc_mkt_at on public.acc_mkt(at desc);
alter table public.acc_mkt enable row level security;
revoke all on public.acc_mkt from anon, authenticated;
create policy acc_mkt_r on public.acc_mkt for select to authenticated using ((select public.acc_is_owner()));
create policy acc_mkt_u on public.acc_mkt for update to authenticated using ((select public.acc_is_owner())) with check ((select public.acc_is_owner()));
grant select on public.acc_mkt to authenticated;
grant update (hid) on public.acc_mkt to authenticated;

create or replace function public.acc_mkt_add(p jsonb) returns void
language plpgsql security definer set search_path to '' as $$
declare me text := public.acc_my_email(); own boolean := public.acc_is_owner(); t timestamptz; n int; r public.acc_mkt%rowtype;
begin
  if not (own or public.acc_is_seller()) then raise exception 'not allowed' using errcode = '42501'; end if;
  -- سقف للبيّاع حتى ما ينغرق الجدول بالغلط
  if not own and (select count(*) from public.acc_mkt m where m.by = me and m.at > now() - interval '1 day') >= 300 then
    raise exception 'too many' using errcode = '54000'; end if;
  t := least(coalesce((p->>'at')::timestamptz, now()), now());
  if t < now() - interval '30 days' then t := now(); end if;
  insert into public.acc_mkt(id, at, by, code, name, px, cur, usd, tier, area, src, lost, our, cust, img)
  values (p->>'id', t, coalesce(me, ''), p->>'code', left(coalesce(p->>'name', ''), 200), (p->>'px')::numeric, coalesce(p->>'cur', 'usd'), (p->>'usd')::numeric,
          coalesce(p->>'tier', 'w'), left(coalesce(p->>'area', ''), 60), left(coalesce(p->>'src', ''), 120), coalesce((p->>'lost')::boolean, false),
          (p->>'our')::numeric, left(coalesce(p->>'cust', ''), 120), p->>'img')
  on conflict (id) do nothing returning * into r;
  get diagnostics n = row_count;
  if n = 0 or own then return; end if;
  begin
    perform public.acc_notify_push('scout',
      case when r.lost then '😕 بيعة راحت عالسعر: ' else '🏷️ سعر من السوق: ' end || coalesce(nullif(r.name, ''), r.code),
      concat_ws(' · ', case when r.px is not null then trim(to_char(r.px, 'FM999,999,999,990.##'), '.') || case r.cur when 'syp' then ' ل.س' else ' $' end end,
        nullif(r.area, ''), nullif(r.src, ''), 'سجّلها ' || public.acc_notify_name(me)), 'scout:price', 'mkt:' || r.id);
  exception when others then null; end;
end $$;
revoke all on function public.acc_mkt_add(jsonb) from public, anon;
grant execute on function public.acc_mkt_add(jsonb) to authenticated;
