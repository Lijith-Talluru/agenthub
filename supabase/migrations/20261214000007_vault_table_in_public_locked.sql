-- Move encrypted credential vault into public.account_credentials so Edge Functions (service_role)
-- can access it via standard PostgREST while anon/authenticated have zero privileges and deny-all RLS.
drop table if exists private.account_credentials cascade;

create table if not exists public.account_credentials (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null references auth.users(id) on delete cascade,
    workspace_profile_id uuid not null references public.workspace_profiles(id) on delete cascade,
    account_type text not null check (account_type in ('antigravity', 'github')),
    account_id uuid not null,
    encrypted_payload text not null,
    key_version integer not null default 1,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    unique (account_type, account_id)
);

create index if not exists account_credentials_user_profile_idx
    on public.account_credentials (user_id, workspace_profile_id);

drop trigger if exists account_credentials_set_updated_at on public.account_credentials;
create trigger account_credentials_set_updated_at
    before update on public.account_credentials
    for each row execute function public.set_updated_at();

revoke all on public.account_credentials from anon, authenticated, public;
grant all on public.account_credentials to service_role;

alter table public.account_credentials enable row level security;
alter table public.account_credentials force row level security;

create policy account_credentials_deny_clients on public.account_credentials
    for all to anon, authenticated
    using (false)
    with check (false);
