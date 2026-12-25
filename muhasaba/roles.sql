-- ⚠️ لا تعيد تشغيل هالملف: devices.sql (2026-12-25) بدّل دوال الصلاحيات (acc_my_email / acc_is_owner / acc_is_seller / acc_is_viewer). تشغيله بيلغي قفل الأجهزة.
-- برنامج محاسبة شركة الثقة: صلاحيات الموظفين (يُشغَّل مرة واحدة في Supabase > SQL Editor)
-- صاحب الشركة (أقدم مستخدم) يبقى له كل شيء كما هو: هذه القواعد تضيف صلاحيات محدودة للموظف فقط.
-- الموظف يُضاف من البرنامج: الإعدادات ← المستخدمين والصلاحيات (يُكتب سجل roles/<الإيميل>).
-- صلاحية «بيّاع»: يقرأ ويكتب الفواتير والذمم والزبائن والصندوق والمخزون، ولا يقرأ الموظفين
-- ولا المصاريف ولا الموردين ولا الحسابات ولا الصلاحيات، ولا يحذف أي شيء.

create or replace function public.acc_staff_role() returns text
language sql stable security definer set search_path = ''
as $$ select d.data->>'role' from public.acc_docs d
      where d.path = 'roles/' || lower(coalesce(auth.jwt()->>'email','')) limit 1 $$;

create or replace function public.acc_staff_can_read(p text, c text) returns boolean
language sql stable security definer set search_path = ''
as $$ select public.acc_staff_role() = 'sales'
      and (c not in ('staff','fin','exp','macc','suppliers','sledgers','purch','roles','conflicts')
           or p = 'roles/' || lower(coalesce(auth.jwt()->>'email',''))) $$;

create or replace function public.acc_staff_can_write(p text, c text) returns boolean
language sql stable security definer set search_path = ''
as $$ select public.acc_staff_role() = 'sales'
      and (c in ('invoices','ledgers','customers','cash','audit')
           or p in ('meta/stock','meta/orders','meta/products','meta/stocklog')) $$;

drop policy if exists acc_staff_select on public.acc_docs;
create policy acc_staff_select on public.acc_docs for select to authenticated
  using (public.acc_staff_can_read(path, col));

drop policy if exists acc_staff_insert on public.acc_docs;
create policy acc_staff_insert on public.acc_docs for insert to authenticated
  with check (public.acc_staff_can_write(path, col));

drop policy if exists acc_staff_update on public.acc_docs;
create policy acc_staff_update on public.acc_docs for update to authenticated
  using (public.acc_staff_can_write(path, col)) with check (public.acc_staff_can_write(path, col));

-- لا توجد قاعدة حذف للموظف: الحذف لصاحب الشركة فقط.

-- «👁 مشاهدة فقط» (طُبّق على السيرفر 2026-12-02): يقرأ كل شي، ما بيكتب ولا بيحذف أبداً.
create or replace function public.acc_is_viewer() returns boolean
language sql stable security definer set search_path = ''
as $$ select exists(select 1 from public.acc_docs d
  where d.path = 'roles/' || lower(coalesce(auth.jwt()->>'email',''))
    and d.data->>'role' = 'view'
    and coalesce(auth.jwt()->>'email','') <> '') $$;
drop policy if exists acc_viewer_select on public.acc_docs;
create policy acc_viewer_select on public.acc_docs for select to authenticated using (public.acc_is_viewer());
drop policy if exists orders_viewer_select on public.orders;
create policy orders_viewer_select on public.orders for select to authenticated using (public.acc_is_viewer());

-- «بيّاع» (طُبّق على السيرفر 2026-12-02): يقرأ الزبائن والصندوق والمواد والإعدادات بس، ما بيقرأ الفواتير ولا الكشوف ولا الموظفين ولا المصاريف.
-- بيكتب بس: الصندوق، الدفعات المعلّقة (pend) لحتى يأكدها المالك، السجل (audit)، ومسودات الطلبات (meta/orders). ما بيحذف أبداً.
create or replace function public.acc_is_seller() returns boolean
language sql stable security definer set search_path = ''
as $$ select exists(select 1 from public.acc_docs d
  where d.path = 'roles/' || lower(coalesce(auth.jwt()->>'email',''))
    and d.data->>'role' = 'sales'
    and coalesce(auth.jwt()->>'email','') <> '') $$;
drop policy if exists acc_seller_select on public.acc_docs;
create policy acc_seller_select on public.acc_docs for select to authenticated
  using (public.acc_is_seller() and (col in ('customers','cash','settings','meta','pimg','pend')
         or path = 'roles/' || lower(coalesce(auth.jwt()->>'email',''))));
drop policy if exists acc_seller_insert on public.acc_docs;
create policy acc_seller_insert on public.acc_docs for insert to authenticated
  with check (public.acc_is_seller() and (col in ('cash','pend','audit') or path = 'meta/orders'));
drop policy if exists acc_seller_update on public.acc_docs;
create policy acc_seller_update on public.acc_docs for update to authenticated
  using (public.acc_is_seller() and (col in ('cash','pend') or path = 'meta/orders'))
  with check (public.acc_is_seller() and (col in ('cash','pend') or path = 'meta/orders'));

-- نسخ نظيفة للبيّاع (2026-12-02): sx/customers (أسماء بلا أرصدة) و sx/stock (كميات بلا تكلفة)، بتتحدث لحالها بـ trigger.
-- البيّاع ما بيقرأ customers ولا meta/stock الأصليين أبداً.
-- (التعريف الكامل مطبّق على السيرفر: acc_sx_rebuild, acc_sx_sync, trigger acc_sx_sync)
drop policy if exists acc_seller_select on public.acc_docs;
create policy acc_seller_select on public.acc_docs for select to authenticated
  using (public.acc_is_seller() and (col in ('cash','settings','pimg','pend','sx')
         or path in ('meta/products','meta/orders')
         or path = 'roles/' || lower(coalesce(auth.jwt()->>'email',''))));

-- 2026-12-02: البيّاع ما بيكتب عالصندوق أبداً؛ كل حركاته (مقبوض، مصروف، دفعة) بتروح pend لحتى يأكدها المالك.
drop policy if exists acc_seller_insert on public.acc_docs;
create policy acc_seller_insert on public.acc_docs for insert to authenticated
  with check (public.acc_is_seller() and (col in ('pend','audit') or path = 'meta/orders'));
drop policy if exists acc_seller_update on public.acc_docs;
create policy acc_seller_update on public.acc_docs for update to authenticated
  using (public.acc_is_seller() and (col = 'pend' or path = 'meta/orders'))
  with check (public.acc_is_seller() and (col = 'pend' or path = 'meta/orders'));

-- 2026-12-02 (مساءً): البيّاع بيقدر يضيف زبون جديد بس (إدخال سطر جديد customers/ledgers)، وما بيقدر يعدّل زبون موجود ولا كشف.
alter policy acc_seller_insert on public.acc_docs
  with check (public.acc_is_seller() and (col in ('pend','audit','customers','ledgers') or path = 'meta/orders'));

-- 2026-12-03: البيّاع ما بيقرأ الصندوق أبداً (ولا رصيد ولا حركات). بيسجّل بس، وكلو بيروح pend.
alter policy acc_seller_select on public.acc_docs
  using (public.acc_is_seller() and (col in ('settings','pimg','pend','sx')
         or path in ('meta/products','meta/orders')
         or path = 'roles/' || lower(coalesce(auth.jwt()->>'email',''))));

-- 2026-12-06 (طُبّق على السيرفر): البيّاع بيشوف ويعدّل حركاته هو بس بـ pend، وبس وهي ناطرة التأكيد (أو بيلغيها st='x').
-- الحركة المؤكدة (st='ok') أو حركة غيره ما بيقدر يلمسها. التصحيح بعد التأكيد بيروح «طلب تصحيح» (kind fix / fixinv) والمالك بيوافق.
create or replace function public.acc_seller_pend_ok(d jsonb) returns boolean
language sql stable security definer set search_path = ''
as $$ select lower(coalesce(d->>'by','')) = lower(coalesce(auth.jwt()->>'email',''))
         and coalesce(auth.jwt()->>'email','') <> ''
         and coalesce(d->>'st','') in ('','x') $$;
alter policy acc_seller_select on public.acc_docs
  using (public.acc_is_seller() and (col in ('settings','pimg','sx')
         or (col = 'pend' and lower(coalesce(data->>'by','')) = lower(coalesce(auth.jwt()->>'email','')))
         or path in ('meta/products','meta/orders')
         or path = 'roles/' || lower(coalesce(auth.jwt()->>'email',''))));
alter policy acc_seller_insert on public.acc_docs
  with check (public.acc_is_seller() and ((col = 'pend' and public.acc_seller_pend_ok(data))
         or col in ('audit','customers','ledgers') or path = 'meta/orders'));
alter policy acc_seller_update on public.acc_docs
  using (public.acc_is_seller() and ((col = 'pend' and public.acc_seller_pend_ok(data) and coalesce(data->>'st','') = '') or path = 'meta/orders'))
  with check (public.acc_is_seller() and ((col = 'pend' and public.acc_seller_pend_ok(data)) or path = 'meta/orders'));
