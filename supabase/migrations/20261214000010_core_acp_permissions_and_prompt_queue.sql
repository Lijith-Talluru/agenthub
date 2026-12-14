-- SparkFlow Core Simplification Migration 000010:
-- 1. Live Antigravity permission_requests (ACCEPT / REJECT from iPhone)
-- 2. Queued additional prompts (prompt_queue) for active/idle tasks
-- 3. Task pause, ACP cwd recovery, AI Pro tier & genuine usage snapshot fields
-- Safe additive migration: preserves all existing tables, rows, auth, and RLS.

alter table public.tasks
    drop constraint if exists tasks_status_check;

alter table public.tasks
    add constraint tasks_status_check
    check (status in (
        'QUEUED', 'STARTING', 'CLONING', 'CODING', 'WAITING_PERMISSION', 'PAUSED',
        'TESTING', 'BUILDING_PREVIEW', 'REVIEW_REQUIRED', 'REVISION_REQUESTED',
        'APPROVED', 'PUSHING', 'PR_CREATED', 'COMPLETED', 'FAILED', 'CANCELLED'
    ));

alter table public.tasks
    add column if not exists acp_cwd text,
    add column if not exists is_paused boolean not null default false,
    add column if not exists antigravity_tier text,
    add column if not exists last_usage_snapshot jsonb;

-- Keep parallel active branch lock inclusive of WAITING_PERMISSION and PAUSED
drop index if exists public.tasks_active_branch_lock_idx;
create unique index tasks_active_branch_lock_idx
    on public.tasks (repository_id, feature_branch)
    where status in (
        'QUEUED', 'STARTING', 'CLONING', 'CODING', 'WAITING_PERMISSION',
        'PAUSED', 'TESTING', 'BUILDING_PREVIEW', 'REVISION_REQUESTED', 'PUSHING'
    );

-- 1. Interactive Antigravity Permission Requests (from `agy acp` session/request_permission)
create table if not exists public.permission_requests (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null references auth.users(id) on delete cascade,
    workspace_profile_id uuid references public.workspace_profiles(id) on delete cascade,
    task_id uuid not null references public.tasks(id) on delete cascade,
    tool_call_id text not null,
    rpc_request_id text not null,
    tool_name text not null,
    action_title text not null,
    command_line text,
    arguments jsonb not null default '{}'::jsonb,
    affected_files text[] not null default '{}',
    risk_level text not null default 'medium'
        check (risk_level in ('low', 'medium', 'high', 'critical')),
    options jsonb not null default '[]'::jsonb,
    status text not null default 'PENDING'
        check (status in ('PENDING', 'ACCEPTED', 'REJECTED', 'EXPIRED', 'CANCELLED')),
    decision_option_id text,
    decision_note text,
    decided_by uuid references auth.users(id) on delete set null,
    decided_at timestamptz,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

create index if not exists permission_requests_user_status_idx
    on public.permission_requests (user_id, status, created_at desc);
create index if not exists permission_requests_task_idx
    on public.permission_requests (task_id, created_at desc);

drop trigger if exists permission_requests_set_updated_at on public.permission_requests;
create trigger permission_requests_set_updated_at
    before update on public.permission_requests
    for each row execute function public.set_updated_at();

revoke all on public.permission_requests from anon, public;
grant select, update on public.permission_requests to authenticated;
alter table public.permission_requests enable row level security;
alter table public.permission_requests force row level security;

create policy permission_requests_select_own on public.permission_requests
    for select to authenticated using ((select auth.uid()) = user_id);
create policy permission_requests_update_own on public.permission_requests
    for update to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);

-- 2. Queued Additional Prompts (send, edit, cancel safely without losing instructions)
create table if not exists public.prompt_queue (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null references auth.users(id) on delete cascade,
    workspace_profile_id uuid references public.workspace_profiles(id) on delete cascade,
    task_id uuid not null references public.tasks(id) on delete cascade,
    prompt_text text not null check (char_length(trim(prompt_text)) >= 1),
    status text not null default 'QUEUED'
        check (status in ('QUEUED', 'RUNNING', 'COMPLETED', 'CANCELLED', 'FAILED')),
    position integer not null default 1,
    error_message text,
    started_at timestamptz,
    completed_at timestamptz,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

create index if not exists prompt_queue_task_status_idx
    on public.prompt_queue (task_id, status, position asc, created_at asc);
create index if not exists prompt_queue_user_idx
    on public.prompt_queue (user_id, created_at desc);

drop trigger if exists prompt_queue_set_updated_at on public.prompt_queue;
create trigger prompt_queue_set_updated_at
    before update on public.prompt_queue
    for each row execute function public.set_updated_at();

revoke all on public.prompt_queue from anon, public;
grant select, insert, update, delete on public.prompt_queue to authenticated;
alter table public.prompt_queue enable row level security;
alter table public.prompt_queue force row level security;

create policy prompt_queue_select_own on public.prompt_queue
    for select to authenticated using ((select auth.uid()) = user_id);
create policy prompt_queue_insert_own on public.prompt_queue
    for insert to authenticated with check ((select auth.uid()) = user_id);
create policy prompt_queue_update_own on public.prompt_queue
    for update to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
create policy prompt_queue_delete_own on public.prompt_queue
    for delete to authenticated using ((select auth.uid()) = user_id and status = 'QUEUED');

-- Enable Realtime streaming for permissions and queued prompts
do $$
begin
    if not exists (
        select 1 from pg_publication_tables
        where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'permission_requests'
    ) then
        alter publication supabase_realtime add table public.permission_requests;
    end if;
    if not exists (
        select 1 from pg_publication_tables
        where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'prompt_queue'
    ) then
        alter publication supabase_realtime add table public.prompt_queue;
    end if;
end $$;
