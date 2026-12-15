-- SparkFlow Migration 000011: Local Workspace Discovery (GitHub Optional),
-- Task Binding to Local Workspaces, and Real-Time File Activity Telemetry.
-- Strictly additive & preserves all existing tables, rows, and RLS policies.

-- 1. Allow cloud_workspaces to represent local Windows/Mac projects without requiring a GitHub repository row first.
alter table public.cloud_workspaces
    alter column repository_id drop not null;

alter table public.cloud_workspaces
    add column if not exists name text not null default '',
    add column if not exists project_kind text not null default 'local'
        check (project_kind in ('local', 'github', 'hybrid')),
    add column if not exists worker_name text,
    add column if not exists git_remote_url text,
    add column if not exists framework text,
    add column if not exists is_dirty boolean not null default false,
    add column if not exists changed_files_summary jsonb not null default '[]'::jsonb,
    add column if not exists recent_file_events jsonb not null default '[]'::jsonb,
    add column if not exists recently_modified_file text,
    add column if not exists recently_modified_at timestamptz,
    add column if not exists last_agent_file text,
    add column if not exists last_agent_action text,
    add column if not exists last_agent_at timestamptz,
    add column if not exists active_editor_file text,
    add column if not exists preview_url text;

-- Non-partial unique index so worker-callback PostgREST upserts with onConflict="user_id,workspace_path" work reliably.
create unique index if not exists cloud_workspaces_user_path_uidx
    on public.cloud_workspaces (user_id, workspace_path);

-- 2. Allow tasks to target either a GitHub repository OR an existing local Windows/Mac workspace directly.
alter table public.tasks
    alter column repository_id drop not null;

alter table public.tasks
    add column if not exists local_workspace_id uuid references public.cloud_workspaces(id) on delete set null,
    add column if not exists local_workspace_path text;

create index if not exists tasks_local_workspace_idx
    on public.tasks (local_workspace_id)
    where local_workspace_id is not null;
