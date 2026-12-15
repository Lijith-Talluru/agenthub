-- SparkFlow Migration 000012: Live Antigravity Window State (Live Projects vs Saved Projects)
-- Additive migration: closing an Antigravity workspace window marks is_live_open = false without deleting saved rows.

alter table public.cloud_workspaces
    add column if not exists is_live_open boolean not null default false,
    add column if not exists is_focused_window boolean not null default false,
    add column if not exists live_source text,
    add column if not exists closed_at timestamptz;

create index if not exists cloud_workspaces_live_open_idx
    on public.cloud_workspaces (user_id, is_live_open, last_active_at desc);
