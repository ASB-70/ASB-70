-- ⚠️ لا تعيد تشغيل هالملف: devices.sql (2026-12-25) بدّل دوال الصلاحيات (acc_my_email / acc_is_owner / acc_is_seller / acc_is_viewer). تشغيله بيلغي قفل الأجهزة.
-- طُبّق على السيرفر 2026-12-24 (نسخة احتياطية #100 قبله). ما إلو أي أثر لحد ما تتفعّل الخطوة الثانية.
-- الخطوة الثانية للدخول (رمز من تطبيق الرموز).
-- قبل التفعيل: ما بيتغيّر شي أبداً. بعد ما يفعّلها صاحب الحساب: كلمة السر لحالها ما بتفتح ولا معلومة.
-- طريق الرجوع إذا ضاع الموبايل: Supabase ← Authentication ← Users ← الحساب ← Remove MFA factors، وبيرجع الدخول بكلمة السر بس.
create or replace function public.acc_mfa_ok()
returns boolean language sql stable security definer set search_path to '' as $$
  select case when auth.jwt() ->> 'aal' = 'aal2' then true
    else not exists (select 1 from auth.mfa_factors f where f.user_id = auth.uid() and f.status = 'verified') end
$$;
revoke execute on function public.acc_mfa_ok() from public, anon;
grant execute on function public.acc_mfa_ok() to authenticated, service_role;

create or replace function public.acc_is_owner()
returns boolean language sql stable security definer set search_path to '' as $$
  select auth.uid() = '7f945daa-6f7b-49c5-aa68-65801dae51c0'::uuid and public.acc_mfa_ok()
$$;

-- صور وبيانات «ملصق الأسعار» مربوطة برقم الحساب مو بـ acc_is_owner، فإلها نفس الشرط
create policy label_items_mfa on public.label_items as restrictive for all to authenticated using ((select public.acc_mfa_ok())) with check ((select public.acc_mfa_ok()));
create policy label_settings_mfa on public.label_settings as restrictive for all to authenticated using ((select public.acc_mfa_ok())) with check ((select public.acc_mfa_ok()));
create policy objects_mfa on storage.objects as restrictive for all to authenticated using ((select public.acc_mfa_ok())) with check ((select public.acc_mfa_ok()));

-- سرعة: الفحص بينعمل مرة وحدة لكل طلب بدل مرة لكل سطر (نفس الصلاحية بالضبط)
alter policy acc_owner_only on public.acc_docs using ((select public.acc_is_owner())) with check ((select public.acc_is_owner()));
