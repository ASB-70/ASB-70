-- 💬 الشات: تسجيل صوتي + صور + «مسح عند الكل» لصاحب الشركة بس (2026-12-27). تشغيله مرة تانية ما بيضر.
-- كل الصلاحيات بتمر من acc_my_email / acc_is_owner (قفل الأجهزة + الرمز التاني).
-- الملفات بمخزن خاص اسمه chat: الملف بينقرا بس من طرفي الرسالة اللي هو فيها، وبس طول ما الرسالة مو ممسوحة.

alter table public.acc_chat add column if not exists kind text not null default 'text';
alter table public.acc_chat add column if not exists file text;      -- <معرّف المرسل>/<رقم عشوائي>.jpg|webm…
alter table public.acc_chat add column if not exists dur int;        -- ثواني التسجيل
alter table public.acc_chat add column if not exists wave text;      -- شكل الصوت: أرقام 0-9
alter table public.acc_chat add column if not exists del timestamptz; -- انمسحت عند الكل أيمتى
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'acc_chat_media_ck') then
    alter table public.acc_chat add constraint acc_chat_media_ck check (
      (kind = 'text' and file is null and dur is null and wave is null)
      or (kind = 'photo' and file is not null and dur is null and wave is null)
      or (kind = 'voice' and file is not null and dur between 1 and 600 and (wave is null or wave ~ '^[0-9]{1,60}$')));
  end if;
end $$;
create index if not exists acc_chat_file on public.acc_chat (file) where file is not null;

-- السيرفر بيختم المرسل والوقت. والملف لازم يكون بمجلد المرسل نفسه: ما حدا بيقدر يحط بمحادثته ملف مو إله حتى يفتحه
create or replace function public.acc_chat_stamp() returns trigger
language plpgsql set search_path = ''
as $$ begin
  new."by" := public.acc_my_email(); new.at := now(); new.seen := null; new.del := null; new.room := lower(new.room); new.body := btrim(new.body);
  if new.file is not null and (auth.uid() is null or new.file !~ ('^' || auth.uid()::text || '/[a-z0-9-]{8,60}\.(jpg|webm|m4a|ogg)$')) then
    raise exception 'bad file' using errcode = '42501';
  end if;
  return new; end $$;

-- مين بيقدر يفتح ملف: صاحب الشركة، أو الموظف إذا الملف برسالة بمحادثته ومو ممسوحة
create or replace function public.acc_chat_file_ok(p_name text) returns boolean
language sql stable security definer set search_path = ''
as $$ select exists (select 1 from public.acc_chat c where c.file = p_name and c.del is null
  and (public.acc_is_owner() or (public.acc_chat_member() and c.room = public.acc_my_email()))) $$;
revoke all on function public.acc_chat_file_ok(text) from public, anon;
grant execute on function public.acc_chat_file_ok(text) to authenticated;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('chat', 'chat', false, 5242880, array['image/jpeg','audio/webm','audio/mp4','audio/ogg'])
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

do $$ begin
  if not exists (select 1 from pg_policies where schemaname = 'storage' and policyname = 'chat_read') then
    create policy chat_read on storage.objects for select to authenticated
      using (bucket_id = 'chat' and public.acc_chat_file_ok(name));
  end if;
  if not exists (select 1 from pg_policies where schemaname = 'storage' and policyname = 'chat_insert') then
    create policy chat_insert on storage.objects for insert to authenticated
      with check (bucket_id = 'chat' and (storage.foldername(name))[1] = (select auth.uid())::text
        and ((select public.acc_is_owner()) or (select public.acc_chat_member())));
  end if;
end $$;

-- أصل الرسالة الممسوحة: محفوظ بالسيرفر بس، ولا حساب بالتطبيق بيقدر يقراه
create table if not exists public.acc_chat_gone (
  id bigint primary key, room text, "by" text, body text, at timestamptz, seen timestamptz, bc boolean,
  kind text, file text, dur int, wave text, gone_at timestamptz not null default now(), gone_by text);
alter table public.acc_chat_gone enable row level security;
revoke all on public.acc_chat_gone from public, anon, authenticated;

-- «مسح عند الكل»: لصاحب الشركة بس. الرسالة الجماعية (نفس الوقت بالضبط ونفس المرسل) بتنمسح عند كل اللي وصلتهم
create or replace function public.acc_chat_wipe(p_id bigint) returns int
language plpgsql security definer set search_path = ''
as $$ declare m public.acc_chat; ids bigint[]; begin
  if not public.acc_is_owner() then raise exception 'owner only' using errcode = '42501'; end if;
  select * into m from public.acc_chat where id = p_id and del is null for update;
  if not found then return 0; end if;
  select array_agg(c.id) into ids from public.acc_chat c where c.del is null
    and (c.id = m.id or (m."by" <> m.room and c."by" = m."by" and c.at = m.at and c."by" <> c.room));
  insert into public.acc_chat_gone (id, room, "by", body, at, seen, bc, kind, file, dur, wave, gone_by)
    select c.id, c.room, c."by", c.body, c.at, c.seen, c.bc, c.kind, c.file, c.dur, c.wave, public.acc_my_email()
    from public.acc_chat c where c.id = any(ids) on conflict (id) do nothing;
  update public.acc_chat set body = '🚫 رسالة ممسوحة', kind = 'text', file = null, dur = null, wave = null,
    del = now(), seen = coalesce(seen, now()) where id = any(ids);
  -- ونصها بجرس الإشعارات جوّا التطبيق كمان
  update public.acc_notify n set body = '🚫 رسالة ممسوحة' from public.acc_chat c
    where c.id = any(ids) and n.ref = 'u:' || c.room || ':chat:' || c.id::text;
  return cardinality(ids); end $$;
revoke all on function public.acc_chat_wipe(bigint) from public, anon;
grant execute on function public.acc_chat_wipe(bigint) to authenticated;
