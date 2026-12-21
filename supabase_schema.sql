-- ShopSaathi v2 cloud sync schema for Supabase
-- Run this whole file in Supabase Dashboard > SQL Editor.
create table if not exists public.shop_state (
  user_id uuid primary key references auth.users(id) on delete cascade,
  payload jsonb not null default '{}'::jsonb,
  version bigint not null default 1,
  updated_at timestamptz not null default now()
);
alter table public.shop_state enable row level security;
drop policy if exists "Users can read own shop state" on public.shop_state;
create policy "Users can read own shop state" on public.shop_state
  for select to authenticated using (auth.uid() = user_id);
-- No direct insert/update policy: writes go through the checked RPC below.

create or replace function public.sync_shop_state(p_payload jsonb, p_expected_version bigint)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := auth.uid();
  current_version bigint;
begin
  if uid is null then
    raise exception 'Authentication required';
  end if;
  if p_payload is null or jsonb_typeof(p_payload) <> 'object' then
    raise exception 'Invalid shop payload';
  end if;

  select version into current_version
    from public.shop_state where user_id = uid for update;

  if not found then
    if p_expected_version <> 0 then
      return jsonb_build_object('ok', false, 'reason', 'missing_remote', 'version', 0);
    end if;
    insert into public.shop_state(user_id, payload, version, updated_at)
      values(uid, p_payload, 1, now());
    return jsonb_build_object('ok', true, 'version', 1);
  end if;

  if current_version <> p_expected_version then
    return jsonb_build_object('ok', false, 'reason', 'version_conflict', 'version', current_version);
  end if;

  update public.shop_state
    set payload = p_payload, version = current_version + 1, updated_at = now()
    where user_id = uid;
  return jsonb_build_object('ok', true, 'version', current_version + 1);
end;
$$;
revoke all on function public.sync_shop_state(jsonb, bigint) from public;
grant execute on function public.sync_shop_state(jsonb, bigint) to authenticated;
