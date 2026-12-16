-- نظام الإشعارات (2026-12-16): كل حركة مهمة بتنحفظ بجدول acc_notify وبتنبعت لموبايل المدير (ntfy، وبعدين Google).
-- اسم موضوع ntfy سرّي: محفوظ بالسيرفر بس بدالة public.acc_ntfy_topic() وما بينكتب هون لأن المستودع عام.
-- القواعد: الشي اللي بيعمله المدير بإيده ما بيجيه عليه إشعار. كل نوع إله زر تشغيل/إيقاف بـ acc_docs settings/notify {off:{نوع:true}, big:100}.
-- الأنواع: pay دفعة · pend موافقة · exp مصروف كبير · fx سعر الصرف · inv فاتورة · order طلبية متجر · chat شات · att بصمة · due موعد زبون · eve ملخص المسا

create table if not exists public.acc_notify(
  id bigserial primary key,
  at timestamptz not null default now(),
  kind text not null,
  title text not null,
  body text,
  link text,
  ref text,
  actor text,
  seen timestamptz,
  fcm text
);
create index if not exists acc_notify_at on public.acc_notify(at desc);
create unique index if not exists acc_notify_ref on public.acc_notify(ref) where ref is not null;
alter table public.acc_notify enable row level security;
create policy acc_notify_owner_r on public.acc_notify for select to authenticated using (public.acc_is_owner());
create policy acc_notify_owner_u on public.acc_notify for update to authenticated using (public.acc_is_owner()) with check (public.acc_is_owner());
revoke all on public.acc_notify from anon, authenticated;
grant select on public.acc_notify to authenticated;
grant update (seen) on public.acc_notify to authenticated;

create or replace function public.acc_notify_on(p_kind text) returns boolean
language sql stable security definer set search_path to '' as $$
  select coalesce((select not coalesce((d.data->'off'->>p_kind)::boolean,
           p_kind = 'att') from public.acc_docs d where d.path = 'settings/notify'), p_kind <> 'att')
$$;

-- يحفظ الإشعار ويبعته. ما بيوقف الحفظ الأصلي أبداً إذا صار خطأ.
create or replace function public.acc_notify_push(p_kind text, p_title text, p_body text, p_link text default null, p_ref text default null)
returns void language plpgsql security definer set search_path to '' as $$
declare nid bigint;
begin
  if not public.acc_notify_on(p_kind) then return; end if;
  insert into public.acc_notify(kind, title, body, link, ref, actor)
    values (p_kind, p_title, p_body, p_link, p_ref, nullif(public.acc_my_email(), ''))
    on conflict do nothing returning id into nid;
  if nid is null then return; end if;
  begin
    perform public.acc_ntfy_send(jsonb_build_object('topic', public.acc_ntfy_topic(),
      'title', p_title, 'message', coalesce(nullif(p_body, ''), ' '),
      'click', 'https://asb-70.github.io/ASB-70/muhasaba/#n=' || coalesce(p_link, 'list')));
  exception when others then null; end;
  perform public.acc_push_kick(nid); -- جوجل (push.sql)
end $$;
revoke all on function public.acc_notify_push(text,text,text,text,text) from public, anon, authenticated;

create or replace function public.acc_notify_name(p_email text) returns text
language sql stable security definer set search_path to '' as $$
  select coalesce((select nullif(d.data->>'name', '') from public.acc_docs d where d.path = 'roles/' || lower(p_email)),
                  split_part(coalesce(p_email, ''), '@', 1))
$$;

create or replace function public.acc_notify_money(a numeric, cur text) returns text
language sql immutable set search_path to '' as $$
  select case when cur = 'syp' then to_char(a, 'FM999,999,999,990') || ' ل.س'
              else rtrim(to_char(a, 'FM999,999,990.##'), '.') || '$' end
$$;

-- الحارس على acc_docs: فواتير، دفعات، موافقات، صندوق
create or replace function public.acc_notify_docs() returns trigger
language plpgsql security definer set search_path to '' as $$
declare me text; who text; t jsonb; nm text; cid text; a numeric; rate numeric; big numeric; s jsonb; lbl text;
begin
  if new.col not in ('invoices', 'ledgers', 'pend', 'cash') then return null; end if;
  if public.acc_is_owner() then return null; end if; -- شغلات المدير نفسه ما بتعمل إشعار
  begin
    me := nullif(public.acc_my_email(), '');
    who := coalesce(public.acc_notify_name(me), 'حدا');
    if new.col = 'invoices' and tg_op = 'INSERT' then
      perform public.acc_notify_push('inv',
        '🧾 فاتورة جديدة رقم ' || coalesce(new.data->>'no', ''),
        who || ' ← ' || coalesce(new.data->>'cname', '') || ' · ' || public.acc_notify_money(coalesce((new.data->>'total')::numeric, 0), 'usd')
          || coalesce(' (' || nullif(new.data->>'pay', '') || ')', ''),
        'c:' || coalesce(new.data->>'cid', ''), 'inv:' || split_part(new.path, '/', 2));
    elsif new.col = 'pend' and tg_op = 'INSERT' and coalesce(new.data->>'st', '') = '' then
      lbl := case coalesce(new.data->>'kind', '') when 'cash' then 'حركة صندوق' when 'fix' then 'تعديل دفعة'
               when 'fixinv' then 'تعديل فاتورة' else 'دفعة' end;
      perform public.acc_notify_push('pend',
        '🙋 ' || coalesce(nullif(new.data->>'byName', ''), who) || ' سجّل ' || lbl || ' بدها موافقتك',
        concat_ws(' · ', nullif(new.data->>'cname', ''),
          case when new.data ? 'usd' then public.acc_notify_money((new.data->>'usd')::numeric, 'usd') end,
          nullif(new.data->>'n', '')),
        'pend', 'pend:' || split_part(new.path, '/', 2));
    elsif new.col = 'ledgers' then
      cid := split_part(new.path, '/', 2);
      select coalesce(d.data->>'name', '') into nm from public.acc_docs d where d.path = 'customers/' || cid;
      for t in select x from jsonb_array_elements(coalesce(new.data->'tx', '[]'::jsonb)) x
               where x->>'k' = 'pay' and not exists (select 1 from jsonb_array_elements(case when tg_op = 'UPDATE' then coalesce(old.data->'tx', '[]'::jsonb) else '[]'::jsonb end) o where o->>'id' = x->>'id')
      loop
        perform public.acc_notify_push('pay', '💵 وصلت دفعة: ' || coalesce(nm, ''),
          public.acc_notify_money(coalesce((t->>'a')::numeric, 0), 'usd') || ' · سجّلها ' || who || coalesce(' · ' || nullif(t->>'n', ''), ''),
          'c:' || cid, 'pay:' || cid || ':' || coalesce(t->>'id', ''));
      end loop;
    elsif new.col = 'cash' then
      select d.data into s from public.acc_docs d where d.path = 'settings/notify';
      big := coalesce((s->>'big')::numeric, 100);
      rate := nullif(coalesce((new.data->>'rate')::numeric, 0), 0);
      for t in select x from jsonb_array_elements(coalesce(new.data->'tx', '[]'::jsonb)) x
               where not exists (select 1 from jsonb_array_elements(case when tg_op = 'UPDATE' then coalesce(old.data->'tx', '[]'::jsonb) else '[]'::jsonb end) o where o->>'id' = x->>'id')
      loop
        a := coalesce((t->>'a')::numeric, 0);
        if t->>'dir' = 'out' then
          if (case when t->>'cur' = 'syp' then case when rate is null then 0 else a / rate end else a end) >= big then
            perform public.acc_notify_push('exp', '💸 مصروف ' || public.acc_notify_money(a, coalesce(t->>'cur', 'usd')),
              who || coalesce(' · ' || nullif(t->>'n', ''), ''), 'cash', 'cash:' || coalesce(t->>'id', ''));
          end if;
        elsif t->>'dir' = 'in' then
          perform public.acc_notify_push('pay', '💵 قبض بالصندوق ' || public.acc_notify_money(a, coalesce(t->>'cur', 'usd')),
            who || coalesce(' · ' || nullif(t->>'n', ''), ''), 'cash', 'cash:' || coalesce(t->>'id', ''));
        end if;
      end loop;
    end if;
  exception when others then null; -- الإشعار ما لازم يوقّف الحفظ أبداً
  end;
  return null;
end $$;
create trigger acc_notify_docs after insert or update on public.acc_docs for each row execute function public.acc_notify_docs();

-- طلبية جديدة من المتجر
create or replace function public.acc_notify_orders() returns trigger
language plpgsql security definer set search_path to '' as $$
begin
  begin
    perform public.acc_notify_push('order', '🛒 طلبية جديدة من المتجر',
      concat_ws(' · ', nullif(new.name, ''), nullif(new.city, ''), case when new.total is not null then new.total::text || '$' end),
      'ord', 'ord:' || new.id::text);
  exception when others then null; end;
  return null;
end $$;
create trigger acc_notify_orders after insert on public.orders for each row execute function public.acc_notify_orders();

-- بصمة دخول/طلوع موظف (مطفية من الأساس)
create or replace function public.acc_notify_att() returns trigger
language plpgsql security definer set search_path to '' as $$
begin
  begin
    perform public.acc_notify_push('att',
      case when new.kind = 'in' then '🕘 بصمة دخول: ' else '🕘 بصمة طلوع: ' end || public.acc_notify_name(new.email),
      to_char(new.at at time zone 'Asia/Damascus', 'HH12:MI') || case when extract(hour from new.at at time zone 'Asia/Damascus') < 12 then ' ص' else ' م' end
        || coalesce(' · ' || nullif(new.note, ''), ''),
      'att', 'att:' || new.email || ':' || new.day || ':' || new.kind || ':' || extract(epoch from new.at)::bigint);
  exception when others then null; end;
  return null;
end $$;
create trigger acc_notify_att after insert or update of at on public.acc_att for each row execute function public.acc_notify_att();

-- موعد دفعة الزبون: كل ربع ساعة، بالوقت اللي محطوط بالزبون (dueAt بتوقيت حلب)، بس إذا عليه رصيد
create or replace function public.acc_notify_due() returns void
language plpgsql security definer set search_path to '' as $$
declare loc timestamp := now() at time zone 'Asia/Damascus'; L jsonb; r jsonb; n int; tot numeric; names text;
begin
  select coalesce(jsonb_agg(jsonb_build_object('cid', cid, 'nm', nm, 'bal', bal, 'ref', ref) order by bal desc), '[]'::jsonb) into L from (
    select split_part(c.path, '/', 2) cid, coalesce(c.data->>'name', '') nm, (c.data->>'balance')::numeric bal,
           'due:' || split_part(c.path, '/', 2) || ':' || (c.data->>'dueAt') ref
    from public.acc_docs c
    where c.col = 'customers' and coalesce((c.data->>'walkin')::boolean, false) = false
      and coalesce(c.data->>'dueAt', '') ~ '^\d{4}-\d{2}-\d{2}'
      and coalesce((c.data->>'balance')::numeric, 0) > 0.005
      and (case when length(c.data->>'dueAt') >= 16 then left(c.data->>'dueAt', 16)::timestamp else (left(c.data->>'dueAt', 10) || ' 09:30')::timestamp end)
          between loc - interval '3 hours' and loc
      and not exists (select 1 from public.acc_notify x where x.ref = 'due:' || split_part(c.path, '/', 2) || ':' || (c.data->>'dueAt'))) z;
  n := jsonb_array_length(L);
  if n = 0 then return; end if;
  if n <= 3 then
    for r in select * from jsonb_array_elements(L) loop
      perform public.acc_notify_push('due', '⏰ موعد دفعة: ' || (r->>'nm'), 'عليه ' || public.acc_notify_money((r->>'bal')::numeric, 'usd') || ' · اضغط لتبعتله تذكير', 'c:' || (r->>'cid'), r->>'ref');
    end loop;
  else
    select sum((x->>'bal')::numeric), string_agg(x->>'nm', '، ') filter (where o <= 6) into tot, names from jsonb_array_elements(L) with ordinality y(x, o);
    perform public.acc_notify_push('due', '⏰ هلّق موعد دفعة ' || n || ' زباين',
      'مجموعهم ' || public.acc_notify_money(tot, 'usd') || ' · ' || names || case when n > 6 then ' …' else '' end, 'due', 'dueg:' || to_char(loc, 'YYYY-MM-DD HH24:MI'));
    -- علامة لكل زبون إنه انذكر (نوع due_m ما بيطلع بالجرس)
    if public.acc_notify_on('due') then
      insert into public.acc_notify(kind, title, link, ref, seen)
        select 'due_m', x->>'nm', 'c:' || (x->>'cid'), x->>'ref', now() from jsonb_array_elements(L) x on conflict do nothing;
    end if;
  end if;
end $$;
revoke all on function public.acc_notify_due() from public, anon, authenticated;
select cron.schedule('acc-notify-due', '*/15 * * * *', 'select public.acc_notify_due()');

-- الشات: كل رسالة من موظف (إذا بعت كذا رسالة ورا بعض خلال دقيقتين، إشعار واحد بس)
create or replace function public.acc_chat_notify() returns trigger
language plpgsql security definer set search_path to '' as $$
begin
  if new."by" = new.room and not exists(select 1 from public.acc_chat c
       where c.room = new.room and c."by" = new."by" and c.id <> new.id and c.at > now() - interval '2 minutes') then
    begin
      perform public.acc_notify_push('chat', '💬 رسالة من ' || public.acc_notify_name(new.room), left(new.body, 160), 'chat', null);
    exception when others then null; end;
  end if;
  return new;
end $$;

-- سعر الصرف وملخص المسا: نفس الرسائل القديمة بس صاروا يمشوا من زر التشغيل/الإيقاف (ومنحطهم بالجرس)
do $do$
declare d text; n text;
begin
  d := pg_get_functiondef('public.acc_fx_notify2(numeric,numeric,boolean,text,numeric)'::regprocedure);
  if position('acc_notify_push' in d) = 0 then
    n := regexp_replace(d, 'perform public\.acc_ntfy_send\(jsonb_build_object\(\s*''topic'',\s*''[^'']*'',\s*''title'',\s*''([^'']*)'',\s*''message'',\s*msg,\s*''click'',\s*''[^'']*''\)\);',
                        'perform public.acc_notify_push(''fx'', ''💱 \1'', msg, ''list'', null);');
    if n = d then raise exception 'fx_notify2 pattern not found'; end if;
    execute n;
  end if;
  d := pg_get_functiondef('public.acc_evening_summary(boolean)'::regprocedure);
  if position('acc_notify_on' in d) = 0 then
    n := regexp_replace(d, '\nbegin\n', E'\nbegin\n  if not coalesce($1, false) and not public.acc_notify_on(''eve'') then return; end if;\n');
    if n = d then raise exception 'evening pattern not found'; end if;
    execute n;
  end if;
end $do$;

-- زر «اشترك» و«جرّب إشعار» من الإعدادات (للمدير بس)
create or replace function public.acc_notify_sub() returns text
language plpgsql stable security definer set search_path to '' as $$
begin
  if not public.acc_is_owner() then raise exception 'not allowed'; end if;
  return public.acc_ntfy_topic();
end $$;
revoke all on function public.acc_notify_sub() from public, anon;
grant execute on function public.acc_notify_sub() to authenticated;

create or replace function public.acc_notify_test() returns void
language plpgsql security definer set search_path to '' as $$
begin
  if not public.acc_is_owner() then raise exception 'not allowed'; end if;
  insert into public.acc_notify(kind, title, body, link, actor)
    values ('test', '🔔 تجربة إشعار', 'إذا شفت هالرسالة على الموبايل، الإشعارات واصلة تمام ✅', 'list', public.acc_my_email());
  perform public.acc_ntfy_send(jsonb_build_object('topic', public.acc_ntfy_topic(), 'title', '🔔 تجربة إشعار',
    'message', 'إذا شفت هالرسالة على الموبايل، الإشعارات واصلة تمام ✅', 'click', 'https://asb-70.github.io/ASB-70/muhasaba/#n=list'));
end $$;
revoke all on function public.acc_notify_test() from public, anon;
grant execute on function public.acc_notify_test() to authenticated;

-- ===== Deep links (2026-12-16, applied live as migration acc_notify_deep_links) =====
-- Links: i:<cid>:<invId> (invoice), k:<YYYY-MM-DD> (cash day), chat:<email>, cash (fx),
--        due (morning reminder 'morn'), rep (evening summary 'eve'), ord, pend, att, c:<cid>.
-- ntfy tap opens the APK via thiqa://n/<link> (APK 1.20+), plus a «فتح بالمتصفح» action.
create or replace function public.acc_notify_push(p_kind text, p_title text, p_body text, p_link text default null, p_ref text default null)
returns void language plpgsql security definer set search_path to '' as $function$
declare nid bigint; l text := coalesce(nullif(p_link, ''), 'list');
begin
  if not public.acc_notify_on(p_kind) then return; end if;
  insert into public.acc_notify(kind, title, body, link, ref, actor)
    values (p_kind, p_title, p_body, l, p_ref, nullif(public.acc_my_email(), ''))
    on conflict do nothing returning id into nid;
  if nid is null then return; end if;
  begin
    perform public.acc_ntfy_send(jsonb_build_object('topic', public.acc_ntfy_topic(),
      'title', p_title, 'message', coalesce(nullif(p_body, ''), ' '),
      'click', 'thiqa://n/' || l,
      'actions', jsonb_build_array(jsonb_build_object('action', 'view', 'label', 'فتح بالمتصفح',
        'url', 'https://asb-70.github.io/ASB-70/muhasaba/#n=' || l))));
  exception when others then null; end;
  perform public.acc_push_kick(nid);
end $function$;
-- acc_notify_docs / acc_chat_notify / acc_fx_notify2 links were patched in place (see live defs);
-- acc_evening_summary and acc_daily_reminder now also call acc_notify_push('eve',...,'rep') / ('morn',...,'due').
