-- نشر المتجر بالبصمة (طُبّق على السيرفر 2026-12-16، نسخة احتياطية #72 قبله).
-- خزنة مقفولة: RLS شغّال وبلا أي قاعدة، يعني ما حدا بيقراها من البرنامج. بس دالة acc-store-pub (بمفتاح السيرفر).
create table if not exists public.acc_vault(name text primary key, v jsonb not null, updated_at timestamptz not null default now());
alter table public.acc_vault enable row level security;
revoke all on public.acc_vault from anon, authenticated;
