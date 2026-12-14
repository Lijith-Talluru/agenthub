-- AgentHub Phase 2+: Multi-Profile Workspaces, Independent Antigravity & GitHub Accounts,
-- Encrypted Server-Side Credential Vault, Cloud Workers Registry, and Audit Events.

create schema if not exists private;
revoke all on schema private from anon, authenticated, public;

-- 1. Workspace Profiles (Netflix-style independent workspaces per authenticated user)
create table if not exists public.workspace_profiles (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null references auth.users(id) on delete cascade,
    name text not null check (char_length(trim(name)) between 1 and 40),
    profile_kind text not null default 'personal'
        check (profile_kind in ('personal', 'work', 'client', 'custom')),
    avatar_key text not null default 'mascot-sakura',
    accent_color_hex text not null default '#E9A6AE',
    default_antigravity_account_id uuid,
    default_github_connection_id uuid,
    is_archived boolean not null default false,
    last_selected_at timestamptz,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

create index if not exists workspace_profiles_user_id_idx
    on public.workspace_profiles (user_id, created_at asc);

drop trigger if exists workspace_profiles_set_updated_at on public.workspace_profiles;
create trigger workspace_profiles_set_updated_at
    before update on public.workspace_profiles
    for each row execute function public.set_updated_at();

revoke all on public.workspace_profiles from anon, public;
grant select, insert, update, delete on public.workspace_profiles to authenticated;
alter table public.workspace_profiles enable row level security;
alter table public.workspace_profiles force row level security;

create policy workspace_profiles_select_own on public.workspace_profiles
    for select to authenticated using ((select auth.uid()) = user_id);
create policy workspace_profiles_insert_own on public.workspace_profiles
    for insert to authenticated with check ((select auth.uid()) = user_id);
create policy workspace_profiles_update_own on public.workspace_profiles
    for update to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
create policy workspace_profiles_delete_own on public.workspace_profiles
    for delete to authenticated using ((select auth.uid()) = user_id);

-- 2. Independent Google Antigravity Accounts (scoped strictly to user + workspace profile)
create table if not exists public.antigravity_accounts (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null references auth.users(id) on delete cascade,
    workspace_profile_id uuid not null references public.workspace_profiles(id) on delete cascade,
    label text not null check (char_length(trim(label)) between 1 and 60),
    auth_mode text not null
        check (auth_mode in ('gemini_api_key', 'vertex_express_key', 'agy_cli_session', 'cloud_adc')),
    account_identity text not null default '',
    auth_status text not null default 'disconnected'
        check (auth_status in ('connected', 'expired', 'disconnected', 'error')),
    last_validated_at timestamptz,
    last_error text,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

create index if not exists antigravity_accounts_profile_idx
    on public.antigravity_accounts (workspace_profile_id, created_at desc);
create index if not exists antigravity_accounts_user_idx
    on public.antigravity_accounts (user_id);

drop trigger if exists antigravity_accounts_set_updated_at on public.antigravity_accounts;
create trigger antigravity_accounts_set_updated_at
    before update on public.antigravity_accounts
    for each row execute function public.set_updated_at();

revoke all on public.antigravity_accounts from anon, public;
grant select, update, delete on public.antigravity_accounts to authenticated;
alter table public.antigravity_accounts enable row level security;
alter table public.antigravity_accounts force row level security;

create policy antigravity_accounts_select_own on public.antigravity_accounts
    for select to authenticated using ((select auth.uid()) = user_id);
create policy antigravity_accounts_update_own on public.antigravity_accounts
    for update to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
create policy antigravity_accounts_delete_own on public.antigravity_accounts
    for delete to authenticated using ((select auth.uid()) = user_id);

-- 3. Independent GitHub Connections per Workspace Profile
create table if not exists public.github_connections (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null references auth.users(id) on delete cascade,
    workspace_profile_id uuid not null references public.workspace_profiles(id) on delete cascade,
    connection_mode text not null default 'fine_grained_pat'
        check (connection_mode in ('github_app', 'oauth_token', 'fine_grained_pat')),
    github_account_login text not null,
    github_account_id bigint,
    github_installation_id bigint,
    avatar_url text,
    auth_status text not null default 'connected'
        check (auth_status in ('connected', 'expired', 'disconnected', 'error')),
    scopes text[] not null default '{}',
    last_validated_at timestamptz,
    last_error text,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

create index if not exists github_connections_profile_idx
    on public.github_connections (workspace_profile_id, created_at desc);
create index if not exists github_connections_user_idx
    on public.github_connections (user_id);

drop trigger if exists github_connections_set_updated_at on public.github_connections;
create trigger github_connections_set_updated_at
    before update on public.github_connections
    for each row execute function public.set_updated_at();

revoke all on public.github_connections from anon, public;
grant select, update, delete on public.github_connections to authenticated;
alter table public.github_connections enable row level security;
alter table public.github_connections force row level security;

create policy github_connections_select_own on public.github_connections
    for select to authenticated using ((select auth.uid()) = user_id);
create policy github_connections_update_own on public.github_connections
    for update to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
create policy github_connections_delete_own on public.github_connections
    for delete to authenticated using ((select auth.uid()) = user_id);

-- Link default workspace account FKs now that both tables exist
alter table public.workspace_profiles
    drop constraint if exists workspace_profiles_default_ag_fk,
    add constraint workspace_profiles_default_ag_fk
        foreign key (default_antigravity_account_id) references public.antigravity_accounts(id) on delete set null,
    drop constraint if exists workspace_profiles_default_gh_fk,
    add constraint workspace_profiles_default_gh_fk
        foreign key (default_github_connection_id) references public.github_connections(id) on delete set null;

-- 4. Server-only Encrypted Credential Vault (private schema: ZERO client/PostgREST access)
create table if not exists private.account_credentials (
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

create index if not exists private_account_credentials_user_idx
    on private.account_credentials (user_id, workspace_profile_id);

drop trigger if exists private_account_credentials_set_updated_at on private.account_credentials;
create trigger private_account_credentials_set_updated_at
    before update on private.account_credentials
    for each row execute function public.set_updated_at();

revoke all on private.account_credentials from anon, authenticated, public;
alter table private.account_credentials enable row level security;
alter table private.account_credentials force row level security;

-- 5. Cloud Worker / Persistent Container / VM Registry
create table if not exists public.cloud_workers (
    id uuid primary key default gen_random_uuid(),
    name text not null unique,
    worker_kind text not null check (worker_kind in ('github_actions', 'docker_container', 'persistent_vm')),
    status text not null default 'online' check (status in ('online', 'busy', 'draining', 'offline')),
    endpoint_url text,
    capabilities jsonb not null default '{}'::jsonb,
    last_heartbeat_at timestamptz not null default now(),
    created_at timestamptz not null default now()
);

revoke all on public.cloud_workers from anon, public;
grant select on public.cloud_workers to authenticated;
alter table public.cloud_workers enable row level security;
alter table public.cloud_workers force row level security;

create policy cloud_workers_select_auth on public.cloud_workers
    for select to authenticated using (true);

-- 6. Immutable Audit Log for Account, Approval & Deployment Actions
create table if not exists public.audit_events (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null references auth.users(id) on delete cascade,
    workspace_profile_id uuid references public.workspace_profiles(id) on delete set null,
    event_type text not null,
    resource_type text not null,
    resource_id uuid,
    metadata jsonb not null default '{}'::jsonb,
    created_at timestamptz not null default now()
);

create index if not exists audit_events_user_profile_idx
    on public.audit_events (user_id, workspace_profile_id, created_at desc);

revoke all on public.audit_events from anon, public;
grant select on public.audit_events to authenticated;
alter table public.audit_events enable row level security;
alter table public.audit_events force row level security;

create policy audit_events_select_own on public.audit_events
    for select to authenticated using ((select auth.uid()) = user_id);

-- 7. Profile & Account Isolation Columns on Existing Tables
alter table public.repositories
    add column if not exists workspace_profile_id uuid references public.workspace_profiles(id) on delete cascade,
    add column if not exists github_connection_id uuid references public.github_connections(id) on delete cascade;

alter table public.repositories
    drop constraint if exists repositories_user_id_github_repo_id_key;

create unique index if not exists repositories_profile_repo_unique_idx
    on public.repositories (workspace_profile_id, github_repo_id)
    where workspace_profile_id is not null;

create unique index if not exists repositories_legacy_user_repo_unique_idx
    on public.repositories (user_id, github_repo_id)
    where workspace_profile_id is null;

create index if not exists repositories_profile_idx
    on public.repositories (workspace_profile_id, last_synced_at desc);

alter table public.tasks
    add column if not exists workspace_profile_id uuid references public.workspace_profiles(id) on delete cascade,
    add column if not exists antigravity_account_id uuid references public.antigravity_accounts(id) on delete set null,
    add column if not exists github_connection_id uuid references public.github_connections(id) on delete set null,
    add column if not exists execution_target text not null default 'github_actions'
        check (execution_target in ('github_actions', 'container_worker')),
    add column if not exists worker_id uuid references public.cloud_workers(id) on delete set null,
    add column if not exists idempotency_key text;

create index if not exists tasks_profile_updated_at_idx
    on public.tasks (workspace_profile_id, updated_at desc);
create index if not exists tasks_antigravity_account_idx
    on public.tasks (antigravity_account_id);
create unique index if not exists tasks_idempotency_key_unique_idx
    on public.tasks (user_id, idempotency_key)
    where idempotency_key is not null;

alter table public.project_memories
    add column if not exists workspace_profile_id uuid references public.workspace_profiles(id) on delete cascade;

create unique index if not exists project_memories_profile_repo_unique_idx
    on public.project_memories (workspace_profile_id, repository_id)
    where workspace_profile_id is not null;

alter table public.ai_usage_records
    add column if not exists workspace_profile_id uuid references public.workspace_profiles(id) on delete cascade,
    add column if not exists antigravity_account_id uuid references public.antigravity_accounts(id) on delete set null;

create index if not exists ai_usage_records_profile_idx
    on public.ai_usage_records (workspace_profile_id, created_at desc);

alter table public.notifications
    add column if not exists workspace_profile_id uuid references public.workspace_profiles(id) on delete cascade;

create index if not exists notifications_profile_idx
    on public.notifications (workspace_profile_id, created_at desc);

-- 8. Realtime Publication for Live Task & Multi-Profile Updates
do $$
declare
    tbl text;
begin
    foreach tbl in array array[
        'workspace_profiles',
        'antigravity_accounts',
        'github_connections',
        'tasks',
        'task_logs',
        'task_messages'
    ]
    loop
        begin
            execute format('alter publication supabase_realtime add table public.%I', tbl);
        exception when duplicate_object then
            null;
        end;
    end loop;
end $$;
