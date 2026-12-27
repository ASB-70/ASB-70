-- ⚠️ لا تعيد تشغيل هالملف: devices.sql (2026-12-25) بدّل دوال الصلاحيات (acc_my_email / acc_is_owner / acc_is_seller / acc_is_viewer). تشغيله بيلغي قفل الأجهزة.
-- 2026-12-27: الصوت والصور والمسح بملف chat-media.sql (بدّل acc_chat_stamp وزاد أعمدة).
-- برنامج محاسبة شركة الثقة: 💬 الشات (2026-12-06)
-- ملاحظة: by كلمة محجوزة بـ plpgsql، لازم تنكتب "by" بين علامتين.
-- جدول منفصل عن acc_docs لأن حساب «مشاهدة فقط» بيقرا كل acc_docs.
-- صاحب الشركة بيشوف كل المحادثات؛ كل موظف (بيّاع أو مشاهدة) بيشوف محادثته بس. ما في تعديل ولا مسح لأي رسالة.
create table if not exists public.acc_chat (
  id bigint generated always as identity primary key,
  room text not null,              -- إيميل الموظف (محادثته مع صاحب الشركة)
  "by" text not null,                -- مين بعت (السيرفر بيكتبها)
  body text not null check (char_length(btrim(body)) between 1 and 1000),
  at timestamptz not null default now(),
  seen timestamptz,                -- انقرت أيمتى (✓✓)
  bc boolean not null default false -- «رسالة للكل»
);
create index if not exists acc_chat_room_id on public.acc_chat (room, id);
create index if not exists acc_chat_unseen on public.acc_chat (room) where seen is null;

create or replace function public.acc_my_email() returns text
language sql stable set search_path = ''
as $$ select lower(coalesce(auth.jwt()->>'email','')) $$;

create or replace function public.acc_chat_member() returns boolean
language sql stable security definer set search_path = ''
as $$ select public.acc_my_email() <> '' and exists(select 1 from public.acc_docs d
  where d.path = 'roles/' || public.acc_my_email() and d.data->>'role' in ('sales','view')) $$;

alter table public.acc_chat enable row level security;
revoke all on public.acc_chat from anon;
revoke all on public.acc_chat from authenticated;
grant select, insert on public.acc_chat to authenticated;

drop policy if exists acc_chat_select on public.acc_chat;
create policy acc_chat_select on public.acc_chat for select to authenticated
  using (public.acc_is_owner() or (public.acc_chat_member() and room = public.acc_my_email()));

drop policy if exists acc_chat_insert on public.acc_chat;
create policy acc_chat_insert on public.acc_chat for insert to authenticated
  with check (
    "by" = public.acc_my_email() and seen is null
    and (
      (public.acc_is_owner() and exists(select 1 from public.acc_docs d where d.path = 'roles/' || room))
      or (public.acc_chat_member() and room = public.acc_my_email() and not bc)
    ));

-- السيرفر بيختم المرسل والوقت؛ الجهاز ما بيقدر يزوّرهن
create or replace function public.acc_chat_stamp() returns trigger
language plpgsql set search_path = ''
as $$ begin
  new."by" := public.acc_my_email(); new.at := now(); new.seen := null; new.room := lower(new.room); new.body := btrim(new.body);
  return new; end $$;
drop trigger if exists acc_chat_stamp on public.acc_chat;
create trigger acc_chat_stamp before insert on public.acc_chat for each row execute function public.acc_chat_stamp();

-- «انقرت»: بتغيّر seen بس لرسائل الطرف التاني
create or replace function public.acc_chat_seen(p_room text) returns int
language plpgsql security definer set search_path = ''
as $$ declare n int; begin
  if not (public.acc_is_owner() or (public.acc_chat_member() and lower(p_room) = public.acc_my_email())) then return 0; end if;
  update public.acc_chat set seen = now() where room = lower(p_room) and seen is null and "by" <> public.acc_my_email();
  get diagnostics n = row_count; return n; end $$;
revoke all on function public.acc_chat_seen(text) from public, anon;
grant execute on function public.acc_chat_seen(text) to authenticated;

-- اسم موضوع ntfy سرّي: محفوظ بالسيرفر بس بدالة public.acc_ntfy_topic() وما بينكتب بهالملف لأن المستودع عام.
-- إشعار ntfy لصاحب الشركة: أول رسالة من الموظف بعد ١٠ دقايق سكوت
create or replace function public.acc_chat_notify() returns trigger
language plpgsql security definer set search_path = ''
as $$ declare nm text; begin
  if new."by" = new.room and not exists(select 1 from public.acc_chat c
       where c.room = new.room and c."by" = new."by" and c.id <> new.id and c.at > now() - interval '10 minutes') then
    select coalesce(nullif(d.data->>'name',''), new."by") into nm from public.acc_docs d where d.path = 'roles/' || new.room;
    begin
      perform public.acc_ntfy_send(jsonb_build_object('topic',public.acc_ntfy_topic(),
        'title','💬 رسالة من ' || coalesce(nm, new."by"),'message', left(new.body, 120),
        'click','https://asb-70.github.io/ASB-70/muhasaba/#chat'));
    exception when others then null; end;
  end if;
  return new; end $$;
drop trigger if exists acc_chat_notify on public.acc_chat;
create trigger acc_chat_notify after insert on public.acc_chat for each row execute function public.acc_chat_notify();
