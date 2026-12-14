-- AgentHub Add-On Migration:
-- 1. Persistent project memory
-- 2. Parallel branch collision lock preventing simultaneous agents overwriting the same branch
-- 3. Agent clarifying questions & user answers
-- 4. Task recovery checkpoints & retry counts
-- 5. Smart notifications, device tokens & notification preferences

-- 1. Persistent Project Memory
create table if not exists public.project_memories (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null references auth.users(id) on delete cascade,
    repository_id uuid not null references public.repositories(id) on delete cascade,
    summary text not null default '',
    conventions text not null default '',
    recent_decisions jsonb not null default '[]'::jsonb,
    updated_at timestamptz not null default now(),
    unique (user_id, repository_id)
);

create index if not exists project_memories_user_id_idx
    on public.project_memories (user_id);
create index if not exists project_memories_repository_id_idx
    on public.project_memories (repository_id);

drop trigger if exists project_memories_set_updated_at on public.project_memories;
create trigger project_memories_set_updated_at
    before update on public.project_memories
    for each row execute function public.set_updated_at();

grant select, insert, update, delete on public.project_memories to authenticated;
alter table public.project_memories enable row level security;
alter table public.project_memories force row level security;

create policy project_memories_select_own on public.project_memories for select to authenticated
    using ((select auth.uid()) = user_id);
create policy project_memories_insert_own on public.project_memories for insert to authenticated
    with check ((select auth.uid()) = user_id);
create policy project_memories_update_own on public.project_memories for update to authenticated
    using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
create policy project_memories_delete_own on public.project_memories for delete to authenticated
    using ((select auth.uid()) = user_id);

-- 2. Task recovery checkpoints & concurrent branch lock
alter table public.tasks
    add column if not exists retry_count integer not null default 0,
    add column if not exists last_checkpoint_stage text,
    add column if not exists rollback_commit_sha text;

-- Prevent two active agents from working on the exact same repository + branch simultaneously.
create unique index if not exists tasks_active_branch_lock_idx
    on public.tasks (repository_id, feature_branch)
    where status in (
        'QUEUED', 'STARTING', 'CLONING', 'CODING', 'TESTING',
        'BUILDING_PREVIEW', 'REVISION_REQUESTED', 'PUSHING'
    );

-- 3. Agent Questions & User Responses
create table if not exists public.agent_questions (
    id uuid primary key default gen_random_uuid(),
    task_id uuid not null references public.tasks(id) on delete cascade,
    user_id uuid not null references auth.users(id) on delete cascade,
    question text not null,
    context text not null default '',
    user_reply text,
    status text not null default 'PENDING' check (status in ('PENDING', 'ANSWERED')),
    created_at timestamptz not null default now(),
    answered_at timestamptz
);

create index if not exists agent_questions_task_id_idx
    on public.agent_questions (task_id, created_at desc);
create index if not exists agent_questions_user_id_idx
    on public.agent_questions (user_id);

grant select, update on public.agent_questions to authenticated;
alter table public.agent_questions enable row level security;
alter table public.agent_questions force row level security;

create policy agent_questions_select_own on public.agent_questions for select to authenticated
    using ((select auth.uid()) = user_id);
create policy agent_questions_update_own on public.agent_questions for update to authenticated
    using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);

-- 4. APNs Device Tokens
create table if not exists public.device_tokens (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null references auth.users(id) on delete cascade,
    device_token text not null,
    platform text not null default 'ios' check (platform in ('ios')),
    environment text not null default 'production' check (environment in ('sandbox', 'production')),
    is_active boolean not null default true,
    updated_at timestamptz not null default now(),
    unique (user_id, device_token)
);

create index if not exists device_tokens_user_id_idx
    on public.device_tokens (user_id);

drop trigger if exists device_tokens_set_updated_at on public.device_tokens;
create trigger device_tokens_set_updated_at
    before update on public.device_tokens
    for each row execute function public.set_updated_at();

grant select, insert, update, delete on public.device_tokens to authenticated;
alter table public.device_tokens enable row level security;
alter table public.device_tokens force row level security;

create policy device_tokens_select_own on public.device_tokens for select to authenticated
    using ((select auth.uid()) = user_id);
create policy device_tokens_insert_own on public.device_tokens for insert to authenticated
    with check ((select auth.uid()) = user_id);
create policy device_tokens_update_own on public.device_tokens for update to authenticated
    using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
create policy device_tokens_delete_own on public.device_tokens for delete to authenticated
    using ((select auth.uid()) = user_id);

-- 5. Notification Preferences & Smart Notification Records
create table if not exists public.notification_preferences (
    user_id uuid primary key references auth.users(id) on delete cascade,
    task_completion_alerts boolean not null default true,
    approval_alerts boolean not null default true,
    agent_failure_alerts boolean not null default true,
    agent_progress_alerts boolean not null default true,
    progress_frequency text not null default 'Milestones Only',
    ai_quota_warnings boolean not null default true,
    quota_threshold_percent integer not null default 80 check (quota_threshold_percent between 10 and 100),
    budget_alerts boolean not null default true,
    quiet_hours_enabled boolean not null default false,
    quiet_hours_start_hour integer not null default 22 check (quiet_hours_start_hour between 0 and 23),
    quiet_hours_end_hour integer not null default 7 check (quiet_hours_end_hour between 0 and 23),
    play_sounds boolean not null default true,
    show_content_previews boolean not null default true,
    gemini_alerts_enabled boolean not null default true,
    antigravity_alerts_enabled boolean not null default true,
    updated_at timestamptz not null default now()
);

drop trigger if exists notification_preferences_set_updated_at on public.notification_preferences;
create trigger notification_preferences_set_updated_at
    before update on public.notification_preferences
    for each row execute function public.set_updated_at();

grant select, insert, update on public.notification_preferences to authenticated;
alter table public.notification_preferences enable row level security;
alter table public.notification_preferences force row level security;

create policy notification_preferences_select_own on public.notification_preferences for select to authenticated
    using ((select auth.uid()) = user_id);
create policy notification_preferences_insert_own on public.notification_preferences for insert to authenticated
    with check ((select auth.uid()) = user_id);
create policy notification_preferences_update_own on public.notification_preferences for update to authenticated
    using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);

create table if not exists public.notifications (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null references auth.users(id) on delete cascade,
    task_id uuid references public.tasks(id) on delete cascade,
    category text not null check (category in (
        'TASK_APPROVAL', 'AGENT_COMPLETED', 'AGENT_NEEDS_INPUT',
        'AGENT_FAILED', 'AGENT_PROGRESS', 'AI_USAGE_WARNING', 'BUDGET_WARNING'
    )),
    title text not null,
    subtitle text not null default '',
    body text not null,
    project_name text,
    provider_kind text,
    metadata_badge text,
    is_read boolean not null default false,
    delivery_status text not null default 'STORED' check (delivery_status in ('STORED', 'APNS_SENT', 'APNS_SKIPPED', 'FAILED')),
    created_at timestamptz not null default now()
);

create index if not exists notifications_user_id_created_at_idx
    on public.notifications (user_id, created_at desc);
create index if not exists notifications_task_id_idx
    on public.notifications (task_id);

grant select, update on public.notifications to authenticated;
alter table public.notifications enable row level security;
alter table public.notifications force row level security;

create policy notifications_select_own on public.notifications for select to authenticated
    using ((select auth.uid()) = user_id);
create policy notifications_update_own on public.notifications for update to authenticated
    using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);

-- Expose notifications & agent_questions via Supabase Realtime
do $$
begin
    if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
        alter publication supabase_realtime add table public.agent_questions;
        alter publication supabase_realtime add table public.notifications;
    end if;
exception when duplicate_object then
    null;
end;
$$;
