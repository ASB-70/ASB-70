-- 🟢 حالة الاتصال بالشات: صاحب الشركة بس بيشوف حالة الموظفين، وحالته هو ما بتنحفظ.
create table if not exists public.acc_presence(
  email text primary key,
  at timestamptz not null default now(),
  chat_at timestamptz
);
alter table public.acc_presence enable row level security;
revoke all on public.acc_presence from anon;
revoke insert, update, delete, truncate on public.acc_presence from authenticated;
grant select on public.acc_presence to authenticated;
drop policy if exists acc_presence_select on public.acc_presence;
create policy acc_presence_select on public.acc_presence for select to authenticated
  using (public.acc_is_owner());

create or replace function public.acc_presence_ping(p_chat boolean default false)
returns timestamptz language plpgsql security definer set search_path to '' as $$
declare me text := public.acc_my_email();
begin
  -- the owner's own presence is never stored
  if me = '' or public.acc_is_owner() or not public.acc_chat_member() then return now(); end if;
  insert into public.acc_presence(email, at, chat_at)
  values (me, now(), case when p_chat then now() end)
  on conflict (email) do update set at = now(),
    chat_at = case when p_chat then now() else public.acc_presence.chat_at end;
  return now();
end $$;
revoke all on function public.acc_presence_ping(boolean) from public, anon;
grant execute on function public.acc_presence_ping(boolean) to authenticated;

-- 🔒 حالة قفل جهاز كل موظف (on محمي / none جوال بلا قفل / old تطبيق قديم / web متصفح بلا بصمة). الموظف بيكتب حالته بس، وصاحب الشركة بيشوفها بالإعدادات ← المستخدمين.
alter table public.acc_presence add column if not exists sec text;
alter table public.acc_presence add column if not exists sec_at timestamptz;

create or replace function public.acc_presence_sec(p_sec text)
returns void language plpgsql security definer set search_path to '' as $$
declare me text := public.acc_my_email();
begin
  if me = '' or public.acc_is_owner() or not public.acc_chat_member() then return; end if;
  if p_sec not in ('on','none','old','web','pin') then return; end if;
  insert into public.acc_presence(email, at, sec, sec_at)
  values (me, now(), p_sec, now())
  on conflict (email) do update set sec = p_sec, sec_at = now();
end $$;
revoke all on function public.acc_presence_sec(text) from public, anon;
grant execute on function public.acc_presence_sec(text) to authenticated;
