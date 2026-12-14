-- AgentHub Phase 4: Preview deployment tracking & retention cleanup metadata

alter table public.task_previews
    add column if not exists deployment_id text,
    add column if not exists provider text not null default 'vercel'
        check (provider in ('vercel', 'webhook', 'mock')),
    add column if not exists cleaned_up_at timestamptz;

create index if not exists task_previews_expires_cleanup_idx
    on public.task_previews (expires_at)
    where cleaned_up_at is null and deployment_id is not null;
