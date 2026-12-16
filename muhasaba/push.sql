create table if not exists public.acc_push(
  token text primary key,
  email text,
  dev text,
  at timestamptz not null default now(),
  ok boolean not null default true,
  last_err text
);
alter table public.acc_push enable row level security;
revoke all on public.acc_push from anon, authenticated;

create or replace function public.acc_fcm_cfg() returns jsonb
language plpgsql stable security definer set search_path to '' as $$
begin
  if not public.acc_is_owner() then raise exception 'not allowed'; end if;
  return '<إعدادات Firebase: محفوظة بالسيرفر بس>'::jsonb;
end $$;
revoke all on function public.acc_fcm_cfg() from public, anon;
grant execute on function public.acc_fcm_cfg() to authenticated;

create or replace function public.acc_push_reg(p_token text, p_dev text default null) returns void
language plpgsql security definer set search_path to '' as $$
begin
  if not public.acc_is_owner() then raise exception 'not allowed'; end if;
  if p_token is null or length(p_token) < 20 or length(p_token) > 4096 then raise exception 'bad token'; end if;
  insert into public.acc_push(token, email, dev, at, ok) values (p_token, public.acc_my_email(), left(p_dev, 120), now(), true)
    on conflict (token) do update set at = now(), ok = true, dev = coalesce(excluded.dev, public.acc_push.dev), email = excluded.email;
end $$;
revoke all on function public.acc_push_reg(text,text) from public, anon;
grant execute on function public.acc_push_reg(text,text) to authenticated;

-- بعد كل إشعار: إذا في موبايل مسجّل، منطلب من دالة acc-push-send تبعته عن طريق جوجل
create or replace function public.acc_push_kick(p_id bigint) returns void
language plpgsql security definer set search_path to '' as $$
begin
  if not exists (select 1 from public.acc_push where ok) then return; end if;
  perform net.http_post(url := 'https://ecvzyptrpekgsouhgbdb.supabase.co/functions/v1/acc-push-send',
    body := jsonb_build_object('id', p_id), headers := '{"Content-Type":"application/json"}'::jsonb, timeout_milliseconds := 20000);
exception when others then null;
end $$;
revoke all on function public.acc_push_kick(bigint) from public, anon, authenticated;
-- acc_notify_push و acc_notify_test صاروا ينادوا acc_push_kick(id) بعد ntfy (شوف notify.sql)
