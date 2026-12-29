-- 🏪 أسعار المنافسين المعلنة على مواقعهم (2026-12-29): مقارنة «بالصورة والسعر»، ومفرق أو نوعها مو مكتوب.
-- منفصلة عن acc_mkt (السعر اللي منسمعه ومنسجّله بإيدنا). القراءة لصاحب الشركة لحاله، والبرنامج ما بيكتب فيها: بتتعبّى من السيرفر كل ما تتحدّث المقارنة.
-- src = [{n:الشركة, lo, hi, r:1 إذا كاتبين مفرق وإلا 0, t:كم موديل, c:'photo' طابقت بالصورة | 'sam' أكدها المدير | غير هيك بدها نظرة، I:[[الاسم, السعر $, الرابط, عدد القطع إذا انضرب, رابط صورتهم]]}]
-- إذا نفس الرابط لكذا قياس، منزيد #القياس بآخر الرابط. جواب المدير (نفسها / مو نفسها) محفوظ بـ acc_docs path='fin/mktw'، مو هون.
create table if not exists public.acc_mkt_web(
  id int primary key,
  codes text[] not null,
  name text not null,
  unit text not null default '',
  note text not null default '',
  src jsonb not null default '[]'::jsonb,
  at date not null,
  hid boolean not null default false
);
alter table public.acc_mkt_web enable row level security;
revoke all on public.acc_mkt_web from anon, authenticated;
create policy acc_mkt_web_r on public.acc_mkt_web for select to authenticated using ((select public.acc_is_owner()));
grant select on public.acc_mkt_web to authenticated;
