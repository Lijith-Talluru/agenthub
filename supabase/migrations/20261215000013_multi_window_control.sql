-- SparkFlow Migration 000013: Multi-Window Antigravity Discovery,
-- Window-Scoped Permissions & Prompt Routing, and APNs Deep-Link Metadata.
-- Strictly additive & preserves all existing tables, rows, and RLS policies.

-- 1. cloud_workspaces: stable window identity, process metadata, and active ACP sessions
alter table public.cloud_workspaces
    add column if not exists window_id text,
    add column if not exists process_id integer,
    add column if not exists os_window_handle text,
    add column if not exists active_session_ids jsonb not null default '[]'::jsonb;

create index if not exists cloud_workspaces_user_window_idx
    on public.cloud_workspaces (user_id, window_id)
    where window_id is not null;

-- 2. tasks: explicit window_id binding alongside local_workspace_id & acp_cwd
alter table public.tasks
    add column if not exists window_id text;

create index if not exists tasks_window_id_idx
    on public.tasks (user_id, window_id, updated_at desc)
    where window_id is not null;

-- 3. permission_requests: associate every permission with window ID, project ID, workspace path & ACP session ID
alter table public.permission_requests
    add column if not exists local_workspace_id uuid references public.cloud_workspaces(id) on delete set null,
    add column if not exists window_id text,
    add column if not exists workspace_path text,
    add column if not exists project_name text,
    add column if not exists acp_session_id text;

create index if not exists permission_requests_window_status_idx
    on public.permission_requests (local_workspace_id, status, created_at desc)
    where local_workspace_id is not null;

-- 4. prompt_queue: scope every queued prompt strictly to window + ACP session
alter table public.prompt_queue
    add column if not exists local_workspace_id uuid references public.cloud_workspaces(id) on delete set null,
    add column if not exists window_id text,
    add column if not exists acp_session_id text;

create index if not exists prompt_queue_workspace_idx
    on public.prompt_queue (local_workspace_id, created_at desc)
    where local_workspace_id is not null;

-- 5. notifications: include workspace/window/permission deep-link identity
alter table public.notifications
    add column if not exists local_workspace_id uuid references public.cloud_workspaces(id) on delete set null,
    add column if not exists window_id text,
    add column if not exists permission_request_id uuid references public.permission_requests(id) on delete set null;
