-- 👆 تسجيل الدوام بالبصمة (2026-12-13، مطبّق على السيرفر بعد نسخة احتياطية #65)
-- الموظف بيبصم حضور وانصراف، والوقت بياخده السيرفر. الموظف بيسجّل حالو بس (عن طريق الدوال)، ما بيعدّل ولا بيمحي، وصاحب الشركة بس بيشوف الكل.
create table if not exists public.acc_att(
  email text not null, day date not null, kind text not null check (kind in ('in','out')),
  at timestamptz not null default now(), lat double precision, lng double precision, acc real,
  claim text, note text, ok text, dec_at timestamptz, off_at timestamptz, trust boolean,
  primary key (email, day, kind));
alter table public.acc_att enable row level security;
revoke all on public.acc_att from anon;
revoke insert, update, delete, truncate on public.acc_att from authenticated;
grant select on public.acc_att to authenticated;
drop policy if exists acc_att_select on public.acc_att;
create policy acc_att_select on public.acc_att for select to authenticated
  using (public.acc_is_owner() or email = public.acc_my_email());
-- الدوال المطبّقة: acc_now() وقت السيرفر، acc_att_mark3(kind, lat, lng, acc, claim, note, off, trust) تسجيل بصمة
-- (claim = وقت كتبه الموظف بإيدو بيستنى موافقة، off = وقت بصمة بلا نت من عدّاد الجوال، trust = العدّاد مزبوط فبينقبل لحالو)،
-- acc_att_decide(email, day, kind, ok) لصاحب الشركة بس. acc_att_mark و acc_att_mark2 القدام مسكّرين (revoke).
-- الحساب لازم يكون عليه roles/<email>.att = true (من البرنامج: الإعدادات ← المستخدمين).

-- 2026-12-13 مساءً (بعد نسخة #66): الموقع صار إجباري. acc_att_mark4(kind, lat, lng, acc, claim, note, off, trust, mock):
-- من دون lat/lng بيرفض ('no loc'). عمود mock = الجوال كشف برنامج موقع مزيّف (بيطلع للمدير 🚨). acc_att_mark3 بيتسكّر بعد الدمج.
alter table public.acc_att add column if not exists mock boolean;
