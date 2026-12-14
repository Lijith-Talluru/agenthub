-- AgentHub Migration 000009: Cloud Workspaces, Create-Project Flow, Antigravity Plan/Session Fields, and Desktop Companion Sync

-- 1. Extend repositories framework check for Python & custom stacks
alter table public.repositories
    drop constraint if exists repositories_framework_check;

alter table public.repositories
    add constraint repositories_framework_check
    check (framework in ('Next.js', 'Vite', 'React', 'Astro', 'Swift / iOS', 'Node API', 'Python API', 'Full-Stack'));

-- 2. Extend tasks for Antigravity IDE workflow: plan, explanation, persistent session, and push authorization
alter table public.tasks
    add column if not exists plan_summary text,
    add column if not exists agent_explanation text,
    add column if not exists antigravity_session_id text,
    add column if not exists authorize_push boolean not null default false;

-- 3. Extend task_logs with structured entry_kind & metadata (terminal command, exit code, tool name)
alter table public.task_logs
    add column if not exists entry_kind text not null default 'log'
        check (entry_kind in ('log', 'plan', 'terminal', 'tool', 'thought')),
    add column if not exists metadata jsonb not null default '{}'::jsonb;

create index if not exists task_logs_task_id_kind_idx
    on public.task_logs (task_id, entry_kind, created_at asc);

-- 4. Persistent Cloud Workspaces
create table if not exists public.cloud_workspaces (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null references auth.users(id) on delete cascade,
    workspace_profile_id uuid references public.workspace_profiles(id) on delete cascade,
    repository_id uuid not null references public.repositories(id) on delete cascade,
    worker_id uuid references public.cloud_workers(id) on delete set null,
    workspace_path text not null default '',
    current_branch text not null default 'main',
    last_synced_sha text,
    status text not null default 'PROVISIONING'
        check (status in ('PROVISIONING', 'READY', 'RUNNING', 'IDLE', 'ARCHIVED', 'ERROR')),
    idle_shutdown_at timestamptz,
    last_active_at timestamptz not null default now(),
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

create unique index if not exists cloud_workspaces_user_repo_uidx
    on public.cloud_workspaces (user_id, repository_id);
create index if not exists cloud_workspaces_profile_idx
    on public.cloud_workspaces (workspace_profile_id, updated_at desc);

drop trigger if exists cloud_workspaces_set_updated_at on public.cloud_workspaces;
create trigger cloud_workspaces_set_updated_at
    before update on public.cloud_workspaces
    for each row execute function public.set_updated_at();

revoke all on public.cloud_workspaces from anon, public;
grant select, insert, update, delete on public.cloud_workspaces to authenticated;
alter table public.cloud_workspaces enable row level security;
alter table public.cloud_workspaces force row level security;

create policy cloud_workspaces_select_own on public.cloud_workspaces
    for select to authenticated using ((select auth.uid()) = user_id);
create policy cloud_workspaces_insert_own on public.cloud_workspaces
    for insert to authenticated with check ((select auth.uid()) = user_id);
create policy cloud_workspaces_update_own on public.cloud_workspaces
    for update to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
create policy cloud_workspaces_delete_own on public.cloud_workspaces
    for delete to authenticated using ((select auth.uid()) = user_id);

-- 5. Pending Local Clone Requests for Windows / macOS Desktop Companion
create table if not exists public.local_clone_requests (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null references auth.users(id) on delete cascade,
    workspace_profile_id uuid references public.workspace_profiles(id) on delete cascade,
    repository_id uuid references public.repositories(id) on delete set null,
    repo_full_name text not null,
    clone_url text not null,
    default_branch text not null default 'main',
    target_folder_suggestion text not null,
    local_path text,
    companion_device_id text,
    status text not null default 'PENDING'
        check (status in ('PENDING', 'CONFIRMED', 'CLONED', 'DISMISSED', 'FAILED')),
    error_message text,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

create index if not exists local_clone_requests_user_status_idx
    on public.local_clone_requests (user_id, status, created_at desc);

drop trigger if exists local_clone_requests_set_updated_at on public.local_clone_requests;
create trigger local_clone_requests_set_updated_at
    before update on public.local_clone_requests
    for each row execute function public.set_updated_at();

revoke all on public.local_clone_requests from anon, public;
grant select, insert, update, delete on public.local_clone_requests to authenticated;
alter table public.local_clone_requests enable row level security;
alter table public.local_clone_requests force row level security;

create policy local_clone_requests_select_own on public.local_clone_requests
    for select to authenticated using ((select auth.uid()) = user_id);
create policy local_clone_requests_insert_own on public.local_clone_requests
    for insert to authenticated with check ((select auth.uid()) = user_id);
create policy local_clone_requests_update_own on public.local_clone_requests
    for update to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
create policy local_clone_requests_delete_own on public.local_clone_requests
    for delete to authenticated using ((select auth.uid()) = user_id);

-- 6. Bidirectional Desktop Companion Sync & Conflict Events
create table if not exists public.companion_sync_events (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null references auth.users(id) on delete cascade,
    workspace_profile_id uuid references public.workspace_profiles(id) on delete cascade,
    repository_id uuid references public.repositories(id) on delete cascade,
    device_id text not null,
    device_name text not null default 'Desktop Companion',
    local_path text not null,
    branch text not null default 'main',
    last_cloud_sha text,
    last_local_sha text,
    conflict_files jsonb not null default '[]'::jsonb,
    sync_status text not null default 'SYNCED'
        check (sync_status in ('SYNCED', 'LOCAL_AHEAD', 'CLOUD_AHEAD', 'CONFLICT', 'DIRTY_UNCOMMITTED', 'OFFLINE')),
    last_error text,
    last_seen_at timestamptz not null default now(),
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

create unique index if not exists companion_sync_events_user_repo_device_uidx
    on public.companion_sync_events (user_id, repository_id, device_id);
create index if not exists companion_sync_events_profile_idx
    on public.companion_sync_events (workspace_profile_id, last_seen_at desc);

drop trigger if exists companion_sync_events_set_updated_at on public.companion_sync_events;
create trigger companion_sync_events_set_updated_at
    before update on public.companion_sync_events
    for each row execute function public.set_updated_at();

revoke all on public.companion_sync_events from anon, public;
grant select, insert, update, delete on public.companion_sync_events to authenticated;
alter table public.companion_sync_events enable row level security;
alter table public.companion_sync_events force row level security;

create policy companion_sync_events_select_own on public.companion_sync_events
    for select to authenticated using ((select auth.uid()) = user_id);
create policy companion_sync_events_insert_own on public.companion_sync_events
    for insert to authenticated with check ((select auth.uid()) = user_id);
create policy companion_sync_events_update_own on public.companion_sync_events
    for update to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
create policy companion_sync_events_delete_own on public.companion_sync_events
    for delete to authenticated using ((select auth.uid()) = user_id);

-- 7. Publish Realtime changes for cloud workspaces & desktop companion sync
do $$
begin
    begin
        alter publication supabase_realtime add table public.cloud_workspaces;
    exception when duplicate_object then null;
    end;
    begin
        alter publication supabase_realtime add table public.local_clone_requests;
    exception when duplicate_object then null;
    end;
    begin
        alter publication supabase_realtime add table public.companion_sync_events;
    exception when duplicate_object then null;
    end;
end $$;
