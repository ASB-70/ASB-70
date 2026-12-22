-- إشعارات غوغل للموظفين (2026-12-22): كل إشعار إله صاحب واحد بس.
-- acc_notify.to_email فاضي = للمدير (متل قبل). فيه إيميل = لهالموظف وحده، بالجرس وبإشعار غوغل.
-- البيّاع: موافقة/رفض حركاته، رسائل المدير، تذكير بصمة الدوام، نسخة أندرويد جديدة.
-- «مشاهدة فقط»: الدفعات، الفواتير، المصاريف الكبيرة، طلبيات المتجر، ملخص آخر النهار، رسائل المدير، نسخة أندرويد جديدة.
-- ntfy بيضل للمدير بس.

-- ١) صاحب الإشعار + مين بيقرا شو
alter table public.acc_notify add column if not exists to_email text;
create index if not exists acc_notify_to on public.acc_notify(to_email, id desc) where to_email is not null;
alter policy acc_notify_owner_r on public.acc_notify using (public.acc_is_owner() and to_email is null);
alter policy acc_notify_owner_u on public.acc_notify using (public.acc_is_owner() and to_email is null) with check (public.acc_is_owner() and to_email is null);
create policy acc_notify_staff_r on public.acc_notify for select to authenticated
  using (to_email is not null and to_email = public.acc_my_email() and public.acc_chat_member());
create policy acc_notify_staff_u on public.acc_notify for update to authenticated
  using (to_email is not null and to_email = public.acc_my_email() and public.acc_chat_member())
  with check (to_email = public.acc_my_email());

-- ٢) على أي موبايلات بينبعت كل إشعار (بتناديها acc-push-send بس). موظف انشالت صلاحيته ما بيوصله شي.
create or replace function public.acc_push_targets(p_id bigint) returns table(token text)
language sql stable security definer set search_path to '' as $$
  select p.token from public.acc_notify n join public.acc_push p on p.ok
   where n.id = p_id and case when n.to_email is null
     then lower(p.email) = (select lower(u.email) from auth.users u where u.id = '7f945daa-6f7b-49c5-aa68-65801dae51c0'::uuid)
     else lower(p.email) = n.to_email and exists (select 1 from public.acc_docs d where d.path = 'roles/' || n.to_email and d.data->>'role' in ('sales','view')) end
$$;
revoke all on function public.acc_push_targets(bigint) from public, anon, authenticated;
grant execute on function public.acc_push_targets(bigint) to service_role;

-- تصليح: المبلغ كان يطلع مقرّب بالإشعار (38.76$ يصير 39$) لأن ## مو صيغة معروفة عند السيرفر
create or replace function public.acc_notify_money(a numeric, cur text) returns text
language sql immutable set search_path to '' as $$
  select case when cur = 'syp' then to_char(a, 'FM999,999,999,990') || ' ل.س'
              else rtrim(to_char(a, 'FM999,999,990.99'), '.') || '$' end
$$;

-- ٣) إشعار لموظف واحد، ولكل حسابات «مشاهدة فقط»
create or replace function public.acc_notify_to(p_email text, p_kind text, p_title text, p_body text, p_link text default null, p_ref text default null) returns void
language plpgsql security definer set search_path to '' as $$
declare nid bigint; em text := lower(coalesce(p_email, ''));
begin
  if not exists (select 1 from public.acc_docs d where d.path = 'roles/' || em and d.data->>'role' in ('sales','view')) then return; end if;
  insert into public.acc_notify(kind, title, body, link, ref, actor, to_email)
    values (p_kind, p_title, p_body, coalesce(nullif(p_link, ''), 'list'), case when p_ref is not null then 'u:' || em || ':' || p_ref end, nullif(public.acc_my_email(), ''), em)
    on conflict do nothing returning id into nid;
  if nid is not null then perform public.acc_push_kick(nid); end if;
exception when others then null;
end $$;
revoke all on function public.acc_notify_to(text,text,text,text,text,text) from public, anon, authenticated;

create or replace function public.acc_notify_viewers(p_kind text, p_title text, p_body text, p_link text default null, p_ref text default null) returns void
language plpgsql security definer set search_path to '' as $$
declare v text;
begin
  for v in select lower(substr(d.path, 7)) from public.acc_docs d where d.col = 'roles' and d.data->>'role' = 'view' loop
    -- حماية: استرجاع نسخة أو إدخال بالجملة ما بيغرّق الموبايل
    if (select count(*) from public.acc_notify n where n.to_email = v and n.at > now() - interval '10 minutes') < 25 then
      perform public.acc_notify_to(v, p_kind, p_title, p_body, p_link, p_ref);
    end if;
  end loop;
exception when others then null;
end $$;
revoke all on function public.acc_notify_viewers(text,text,text,text,text) from public, anon, authenticated;

-- ٤) حركات المحاسبة: للمدير متل ما كانت بالزبط (بلا حركاته هو)، وفوقها البيّاع و«مشاهدة فقط»
create or replace function public.acc_notify_docs_staff() returns trigger
language plpgsql security definer set search_path to '' as $$
declare t jsonb; o jsonb; nm text; cid text; a numeric; rate numeric; big numeric; st text; ttl text; am text; cur text; dmin text;
begin
  if new.col not in ('invoices', 'ledgers', 'pend', 'cash') then return null; end if;
  begin
    dmin := to_char((now() at time zone 'Asia/Damascus') - interval '3 days', 'YYYY-MM-DD');
    if new.col = 'pend' then
      st := coalesce(new.data->>'st', '');
      if tg_op = 'UPDATE' and st in ('ok', 'no') and coalesce(old.data->>'st', '') = '' and coalesce(new.data->>'by', '') <> '' then
        ttl := case coalesce(new.data->>'kind', '')
          when 'cash' then case when new.data->'e'->>'dir' = 'out' then 'مصروفك' else 'مقبوضك' end
          when 'fix' then 'طلب التصحيح' when 'fixinv' then 'طلب تعديل الفاتورة' else 'دفعتك' end;
        if new.data->>'kind' = 'cash' then
          a := (new.data->'e'->>'a')::numeric; cur := coalesce(new.data->'e'->>'cur', 'usd');
        elsif new.data ? 'raw' and new.data->>'cur' = 'syp' then
          a := (new.data->>'raw')::numeric; cur := 'syp';
        else a := (new.data->>'usd')::numeric; cur := 'usd'; end if;
        am := case when a is not null then public.acc_notify_money(a, cur) end;
        perform public.acc_notify_to(new.data->>'by', 'appr',
          case when st = 'ok' then '✅ المدير وافق على ' else '❌ المدير رفض ' end || ttl,
          concat_ws(' · ', nullif(new.data->>'cname', ''), am, nullif(coalesce(new.data->>'n', new.data->'e'->>'n'), '')),
          'mine', 'appr:' || split_part(new.path, '/', 2) || ':' || st);
      end if;
      return null;
    end if;
    if not exists (select 1 from public.acc_docs d where d.col = 'roles' and d.data->>'role' = 'view') then return null; end if;
    if new.col = 'invoices' then
      if tg_op = 'INSERT' and new.data->'void' is null and coalesce(new.data->>'date', '') >= dmin then
        perform public.acc_notify_viewers('inv', '🧾 فاتورة جديدة رقم ' || coalesce(new.data->>'no', ''),
          coalesce(new.data->>'cname', '') || ' · ' || public.acc_notify_money(coalesce((new.data->>'total')::numeric, 0), 'usd')
            || coalesce(' (' || nullif(new.data->>'pay', '') || ')', ''),
          'i:' || coalesce(new.data->>'cid', '') || ':' || split_part(new.path, '/', 2), 'inv:' || split_part(new.path, '/', 2));
      end if;
      return null;
    end if;
    o := case when tg_op = 'UPDATE' then coalesce(old.data->'tx', '[]'::jsonb) else '[]'::jsonb end;
    if o is not distinct from new.data->'tx' then return null; end if;
    if new.col = 'ledgers' then
      cid := split_part(new.path, '/', 2);
      -- دفعة الفاتورة النقدية (inv) محكي عنها بإشعار الفاتورة
      for t in select x from jsonb_array_elements(coalesce(new.data->'tx', '[]'::jsonb)) x
               where x->>'k' = 'pay' and x->'void' is null and coalesce(x->>'inv', '') = '' and coalesce(x->>'d', '') >= dmin
                 and coalesce(x->>'id', '') not in (select coalesce(y->>'id', '') from jsonb_array_elements(o) y)
      loop
        select coalesce(d.data->>'name', '') into nm from public.acc_docs d where d.path = 'customers/' || cid;
        perform public.acc_notify_viewers('pay', '💵 وصلت دفعة: ' || coalesce(nm, ''),
          public.acc_notify_money(coalesce((t->>'a')::numeric, 0), 'usd') || coalesce(' · ' || nullif(t->>'n', ''), ''),
          'c:' || cid, 'pay:' || cid || ':' || (t->>'id'));
      end loop;
    elsif split_part(new.path, '/', 2) >= dmin then
      select (d.data->>'big')::numeric into big from public.acc_docs d where d.path = 'settings/notify';
      big := coalesce(big, 100); rate := nullif(coalesce((new.data->>'rate')::numeric, 0), 0);
      -- بلا التحويلات والسحوبات والعكس والرواتب، ودفعة الزبون (cid) محكي عنها من حسابه
      for t in select x from jsonb_array_elements(coalesce(new.data->'tx', '[]'::jsonb)) x
               where not (x ?| array['wd','pair','cid','sup','xfer','rv','rev','rvd','asset','staff','invoice','void'])
                 and coalesce(x->>'cat', '') <> 'loan'
                 and coalesce(x->>'id', '') not in (select coalesce(y->>'id', '') from jsonb_array_elements(o) y)
      loop
        a := coalesce((t->>'a')::numeric, 0);
        if t->>'dir' = 'out' then
          if (case when t->>'cur' = 'syp' then case when rate is null then 0 else a / rate end else a end) >= big then
            perform public.acc_notify_viewers('exp', '💸 مصروف ' || public.acc_notify_money(a, coalesce(t->>'cur', 'usd')),
              coalesce(t->>'n', ''), 'k:' || split_part(new.path, '/', 2), 'cash:' || (t->>'id'));
          end if;
        elsif t->>'dir' = 'in' then
          perform public.acc_notify_viewers('pay', '💵 قبض بالصندوق ' || public.acc_notify_money(a, coalesce(t->>'cur', 'usd')),
            coalesce(t->>'n', ''), 'k:' || split_part(new.path, '/', 2), 'cash:' || (t->>'id'));
        end if;
      end loop;
    end if;
  exception when others then null; -- الإشعار ما بيوقّف الحفظ أبداً
  end;
  return null;
end $$;
revoke all on function public.acc_notify_docs_staff() from public, anon, authenticated;
create trigger acc_notify_docs_staff after insert or update on public.acc_docs for each row execute function public.acc_notify_docs_staff();

create or replace function public.acc_notify_orders_staff() returns trigger
language plpgsql security definer set search_path to '' as $$
begin
  perform public.acc_notify_viewers('order', '🛒 طلبية جديدة من المتجر',
    concat_ws(' · ', nullif(new.name, ''), nullif(new.city, ''), case when new.total is not null then new.total::text || '$' end), 'ord', 'ord:' || new.id::text);
  return null;
exception when others then return null;
end $$;
revoke all on function public.acc_notify_orders_staff() from public, anon, authenticated;
create trigger acc_notify_orders_staff after insert on public.orders for each row execute function public.acc_notify_orders_staff();

-- ٥) رسالة من المدير لموظف (by غير الغرفة)
create or replace function public.acc_chat_notify_staff() returns trigger
language plpgsql security definer set search_path to '' as $$
begin
  if new."by" is distinct from new.room then
    perform public.acc_notify_to(new.room, 'chat', '💬 رسالة من المدير', left(new.body, 160), 'chat', 'chat:' || new.id::text);
  end if;
  return null;
exception when others then return null;
end $$;
revoke all on function public.acc_chat_notify_staff() from public, anon, authenticated;
create trigger acc_chat_notify_staff after insert on public.acc_chat for each row execute function public.acc_chat_notify_staff();

-- ٦) ملخص آخر النهار ونسخة الأندرويد: منضيف سطر الموظفين على الدوال الموجودة
do $do$
declare s text; r text;
begin
  s := pg_get_functiondef('public.acc_evening_summary(boolean)'::regprocedure);
  if position('acc_notify_viewers' in s) = 0 then
    r := replace(s, E'  if not coalesce($1, false) and not public.acc_notify_on(\'eve\') then return; end if;\n', '');
    r := replace(r, E', msg, \'rep\', null);', E', msg, \'rep\', null);\n  if not coalesce($1, false) then perform public.acc_notify_viewers(\'eve\', \'🌙 ملخص آخر النهار · شركة الثقة\', msg, \'rep\', \'eve:\' || d); end if;');
    if position('acc_notify_viewers' in r) = 0 or position('acc_notify_on' in r) > 0 then raise exception 'eve patch failed'; end if;
    execute r;
  end if;
  s := pg_get_functiondef('public.acc_ver_check(text,text,text,text,text)'::regprocedure);
  if position('acc_notify_to' in s) = 0 then
    r := replace(s, E'  return \'sent\';', E'  if p_k = \'apk\' then\n    perform public.acc_notify_to(substr(d.path, 7), \'upd\', left(p_title, 120), \'اكبس لتنزّلها\', \'apk\', \'ver:apk:\' || p_v)\n      from public.acc_docs d where d.col = \'roles\' and d.data->>\'role\' in (\'sales\',\'view\');\n  end if;\n  return \'sent\';');
    if position('acc_notify_to' in r) = 0 then raise exception 'ver patch failed'; end if;
    execute r;
  end if;
end $do$;

-- ٧) تذكير بصمة الدوام: 9:40 إذا ما بصم حضور، و9:20 المسا إذا بصم حضور وما بصم انصراف. السبت للخميس، مرة وحدة باليوم.
create or replace function public.acc_notify_att_due() returns void
language plpgsql security definer set search_path to '' as $$
declare loc timestamp := now() at time zone 'Asia/Damascus'; dd date := loc::date; hm text := to_char(loc, 'HH24:MI'); e text;
begin
  if extract(dow from loc) = 5 then return; end if;
  if hm >= '09:40' and hm < '11:00' then
    for e in select lower(substr(d.path, 7)) from public.acc_docs d where d.col = 'roles' and d.data->>'att' = 'true' loop
      if not exists (select 1 from public.acc_att x where x.email = e and x.day = dd and x.kind = 'in') then
        perform public.acc_notify_to(e, 'attme', '👆 نسيت بصمة الحضور؟', 'ما وصلت بصمة حضورك اليوم لسا. افتح البرنامج وابصم.', 'attme', 'attin:' || dd);
      end if;
    end loop;
  elsif hm >= '21:20' and hm < '22:30' then
    for e in select lower(substr(d.path, 7)) from public.acc_docs d where d.col = 'roles' and d.data->>'att' = 'true' loop
      if exists (select 1 from public.acc_att x where x.email = e and x.day = dd and x.kind = 'in')
         and not exists (select 1 from public.acc_att x where x.email = e and x.day = dd and x.kind = 'out') then
        perform public.acc_notify_to(e, 'attme', '👋 نسيت بصمة الانصراف؟', 'ما وصلت بصمة انصرافك اليوم لسا. ابصم قبل ما تترك المحل.', 'attme', 'attout:' || dd);
      end if;
    end loop;
  end if;
end $$;
revoke all on function public.acc_notify_att_due() from public, anon, authenticated;
select cron.schedule('acc-notify-att-due', '*/10 * * * *', 'select public.acc_notify_att_due()');

-- ٨) حالة الإشعارات عند كل موظف (بيشوفها المدير بشاشة المستخدمين): on شغّالة · off مسكّرة · nogoogle غوغل ما ردّ · web من اللابتوب
alter table public.acc_presence add column if not exists ntf text;
alter table public.acc_presence add column if not exists ntf_at timestamptz;
create or replace function public.acc_presence_ntf(p_ntf text) returns void
language plpgsql security definer set search_path to '' as $$
declare me text := public.acc_my_email(); was text;
begin
  if me = '' or public.acc_is_owner() or not public.acc_chat_member() then return; end if;
  if p_ntf not in ('on','off','nogoogle','web') then return; end if;
  select p.ntf into was from public.acc_presence p where p.email = me;
  -- اللابتوب (web) ما بيغطّي حالة الموبايل
  insert into public.acc_presence as p (email, at, ntf, ntf_at) values (me, now(), p_ntf, now())
    on conflict (email) do update set ntf = p_ntf, ntf_at = now() where p_ntf <> 'web' or p.ntf is null;
  -- خبر للمدير أول ما تشتغل عند موظف (مرة باليوم بالكتير لكل واحد)
  if p_ntf = 'on' and was is distinct from 'on' then
    begin
      perform public.acc_notify_push('ntfon', '🔔 اشتغلت الإشعارات عند ' || public.acc_notify_name(me), 'موبايله صار يستقبل إشعارات غوغل ✅', 'list',
        'ntfon:' || me || ':' || to_char(now() at time zone 'Asia/Damascus', 'YYYY-MM-DD'));
    exception when others then null; end;
  end if;
end $$;
revoke all on function public.acc_presence_ntf(text) from public, anon;
grant execute on function public.acc_presence_ntf(text) to authenticated;

-- ٩) تسكير إشعارات هالجهاز عند تسجيل الخروج
create or replace function public.acc_push_off(p_token text) returns void
language plpgsql security definer set search_path to '' as $$
begin
  update public.acc_push set ok = false, last_err = 'logout' where token = p_token and lower(email) = public.acc_my_email();
end $$;
revoke all on function public.acc_push_off(text) from public, anon;
grant execute on function public.acc_push_off(text) to authenticated;

-- ١٠) آخر خطوة، بعد ما تنزل نسخة acc-push-send اللي بتستعمل acc_push_targets: نفتح التسجيل للموظفين
do $do$
declare f regprocedure; s text; r text;
begin
  foreach f in array array['public.acc_fcm_cfg()'::regprocedure, 'public.acc_push_reg(text,text)'::regprocedure, 'public.acc_push_diag(text)'::regprocedure] loop
    s := pg_get_functiondef(f);
    if position('acc_chat_member' in s) = 0 then
      r := replace(s, 'if not public.acc_is_owner() then', 'if not (public.acc_is_owner() or public.acc_chat_member()) then');
      if r = s then raise exception 'patch failed %', f; end if;
      execute r;
    end if;
  end loop;
end $do$;
