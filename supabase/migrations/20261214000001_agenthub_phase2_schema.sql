-- AgentHub Phase 2 Schema: Auth Profiles, GitHub Installations, Repositories,
-- Tasks (14 lifecycle states), Messages, Logs, Code Changes, Tests, and Previews.

create extension if not exists pgcrypto;

-- 1. User Profiles (1:1 with auth.users)
create table if not exists public.profiles (
    id uuid primary key references auth.users(id) on delete cascade,
    email text,
    display_name text not null default 'Developer',
    avatar_url text,
    default_provider text not null default 'GeminiProvider'
        check (default_provider in ('GeminiProvider', 'AntigravitySDKProvider')),
    default_timeout_minutes integer not null default 20
        check (default_timeout_minutes between 5 and 60),
    preview_retention_days integer not null default 7
        check (preview_retention_days between 1 and 30),
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

-- 2. GitHub App Installations (server-side installation_id only; tokens never stored here)
create table if not exists public.github_installations (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null references auth.users(id) on delete cascade,
    github_installation_id bigint not null unique,
    account_login text not null,
    account_type text not null default 'User',
    is_active boolean not null default true,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

create index if not exists github_installations_user_id_idx
    on public.github_installations (user_id);

-- 3. Connected Repositories
create table if not exists public.repositories (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null references auth.users(id) on delete cascade,
    installation_id uuid references public.github_installations(id) on delete set null,
    github_repo_id bigint not null,
    owner text not null,
    name text not null,
    full_name text generated always as (owner || '/' || name) stored,
    default_branch text not null default 'main',
    framework text not null default 'Next.js'
        check (framework in ('Next.js', 'Vite', 'React', 'Astro', 'Swift / iOS', 'Node API')),
    is_private boolean not null default true,
    instructions_file text,
    last_synced_at timestamptz not null default now(),
    created_at timestamptz not null default now(),
    unique (user_id, github_repo_id)
);

create index if not exists repositories_user_id_idx
    on public.repositories (user_id);
create index if not exists repositories_installation_id_idx
    on public.repositories (installation_id);

-- 4. Coding Tasks
create sequence if not exists public.tasks_display_number_seq start with 1043;

create table if not exists public.tasks (
    id uuid primary key default gen_random_uuid(),
    display_number integer not null default nextval('public.tasks_display_number_seq'),
    user_id uuid not null references auth.users(id) on delete cascade,
    repository_id uuid not null references public.repositories(id) on delete cascade,
    repository_name text not null,
    title text not null,
    base_branch text not null default 'main',
    feature_branch text not null,
    provider_kind text not null
        check (provider_kind in ('GeminiProvider', 'AntigravitySDKProvider', 'FutureManagedAntigravityProvider')),
    selected_model text not null,
    status text not null default 'QUEUED'
        check (status in (
            'QUEUED', 'STARTING', 'CLONING', 'CODING', 'TESTING', 'BUILDING_PREVIEW',
            'REVIEW_REQUIRED', 'REVISION_REQUESTED', 'APPROVED', 'PUSHING',
            'PR_CREATED', 'COMPLETED', 'FAILED', 'CANCELLED'
        )),
    progress double precision not null default 0.05
        check (progress >= 0.0 and progress <= 1.0),
    revision_count integer not null default 1 check (revision_count >= 1),
    commit_sha text,
    pull_request_number integer,
    pull_request_url text,
    error_message text,
    cancel_requested boolean not null default false,
    worker_run_id text,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

create index if not exists tasks_user_id_updated_at_idx
    on public.tasks (user_id, updated_at desc);
create index if not exists tasks_repository_id_idx
    on public.tasks (repository_id);
create index if not exists tasks_status_idx
    on public.tasks (status) where status not in ('COMPLETED', 'FAILED', 'CANCELLED');

-- 5. Task Conversation Messages (preserved across revision rounds)
create table if not exists public.task_messages (
    id uuid primary key default gen_random_uuid(),
    task_id uuid not null references public.tasks(id) on delete cascade,
    user_id uuid not null references auth.users(id) on delete cascade,
    sender text not null check (sender in ('user', 'agent', 'system')),
    author_label text not null,
    body text not null,
    revision_tag integer,
    related_preview_url text,
    created_at timestamptz not null default now()
);

create index if not exists task_messages_task_id_created_at_idx
    on public.task_messages (task_id, created_at asc);
create index if not exists task_messages_user_id_idx
    on public.task_messages (user_id);

-- 6. Streaming Execution Logs
create table if not exists public.task_logs (
    id uuid primary key default gen_random_uuid(),
    task_id uuid not null references public.tasks(id) on delete cascade,
    user_id uuid not null references auth.users(id) on delete cascade,
    stage text not null,
    severity text not null check (severity in ('INFO', 'STEP', 'PASS', 'WARN', 'ERR')),
    message text not null,
    created_at timestamptz not null default now()
);

create index if not exists task_logs_task_id_created_at_idx
    on public.task_logs (task_id, created_at asc);
create index if not exists task_logs_user_id_idx
    on public.task_logs (user_id);

-- 7. Code Changes & Diffs
create table if not exists public.task_code_changes (
    id uuid primary key default gen_random_uuid(),
    task_id uuid not null references public.tasks(id) on delete cascade,
    user_id uuid not null references auth.users(id) on delete cascade,
    revision_number integer not null default 1,
    file_path text not null,
    change_kind text not null check (change_kind in ('Added', 'Modified', 'Deleted')),
    additions integer not null default 0,
    deletions integer not null default 0,
    summary text not null default '',
    diff_lines jsonb not null default '[]'::jsonb,
    created_at timestamptz not null default now()
);

create index if not exists task_code_changes_task_id_idx
    on public.task_code_changes (task_id);
create index if not exists task_code_changes_user_id_idx
    on public.task_code_changes (user_id);

-- 8. Test Run Summaries
create table if not exists public.task_test_runs (
    id uuid primary key default gen_random_uuid(),
    task_id uuid not null references public.tasks(id) on delete cascade,
    user_id uuid not null references auth.users(id) on delete cascade,
    revision_number integer not null default 1,
    total_count integer not null default 0,
    passed_count integer not null default 0,
    failed_count integer not null default 0,
    lint_passed boolean not null default true,
    build_passed boolean not null default true,
    command text not null,
    duration_seconds double precision not null default 0,
    cases jsonb not null default '[]'::jsonb,
    executed_at timestamptz not null default now()
);

create index if not exists task_test_runs_task_id_idx
    on public.task_test_runs (task_id, executed_at desc);
create index if not exists task_test_runs_user_id_idx
    on public.task_test_runs (user_id);

-- 9. Cloud Preview Deployments (enforces HTTPS & rejects localhost at DB layer)
create table if not exists public.task_previews (
    id uuid primary key default gen_random_uuid(),
    task_id uuid not null references public.tasks(id) on delete cascade,
    user_id uuid not null references auth.users(id) on delete cascade,
    revision_number integer not null default 1,
    status text not null default 'PENDING'
        check (status in ('PENDING', 'BUILDING', 'READY', 'FAILED')),
    preview_url text
        check (
            preview_url is null
            or (
                preview_url ~* '^https://'
                and preview_url !~* '^https://(localhost|127\.0\.0\.1|0\.0\.0\.0|\[::1\])([:/]|$)'
                and preview_url !~* '^https://[^/]+\.local([:/]|$)'
            )
        ),
    framework text not null default 'Next.js',
    build_command text not null default 'npm run build',
    start_command text not null default 'npm run start',
    build_log_excerpt jsonb not null default '[]'::jsonb,
    build_error_message text,
    expires_at timestamptz not null default (now() + interval '7 days'),
    updated_at timestamptz not null default now()
);

create index if not exists task_previews_task_id_idx
    on public.task_previews (task_id, revision_number desc);
create index if not exists task_previews_user_id_idx
    on public.task_previews (user_id);

-- 10. Updated_at trigger helper (SECURITY INVOKER, locked search_path)
create or replace function public.set_updated_at()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
begin
    new.updated_at = now();
    return new;
end;
$$;

drop trigger if exists profiles_set_updated_at on public.profiles;
create trigger profiles_set_updated_at
    before update on public.profiles
    for each row execute function public.set_updated_at();

drop trigger if exists github_installations_set_updated_at on public.github_installations;
create trigger github_installations_set_updated_at
    before update on public.github_installations
    for each row execute function public.set_updated_at();

drop trigger if exists tasks_set_updated_at on public.tasks;
create trigger tasks_set_updated_at
    before update on public.tasks
    for each row execute function public.set_updated_at();

-- 11. Auto-create profile row on auth.users signup
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    insert into public.profiles (id, email, display_name)
    values (
        new.id,
        new.email,
        coalesce(new.raw_user_meta_data ->> 'full_name', split_part(coalesce(new.email, 'Developer'), '@', 1))
    )
    on conflict (id) do nothing;
    return new;
end;
$$;

revoke execute on function public.handle_new_user() from public, anon, authenticated;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
    after insert on auth.users
    for each row execute function public.handle_new_user();

-- 12. Explicit Data API Privileges + Strict RLS (per Supabase security checklist)
revoke all on all tables in schema public from anon;

grant select, insert, update, delete on public.profiles to authenticated;
grant select, insert, update, delete on public.github_installations to authenticated;
grant select, insert, update, delete on public.repositories to authenticated;
grant select, insert, update, delete on public.tasks to authenticated;
grant select, insert on public.task_messages to authenticated;
grant select on public.task_logs to authenticated;
grant select on public.task_code_changes to authenticated;
grant select on public.task_test_runs to authenticated;
grant select on public.task_previews to authenticated;
grant usage, select on sequence public.tasks_display_number_seq to authenticated;

alter table public.profiles enable row level security;
alter table public.profiles force row level security;
create policy profiles_select_own on public.profiles for select to authenticated
    using ((select auth.uid()) = id);
create policy profiles_insert_own on public.profiles for insert to authenticated
    with check ((select auth.uid()) = id);
create policy profiles_update_own on public.profiles for update to authenticated
    using ((select auth.uid()) = id) with check ((select auth.uid()) = id);

alter table public.github_installations enable row level security;
alter table public.github_installations force row level security;
create policy installations_select_own on public.github_installations for select to authenticated
    using ((select auth.uid()) = user_id);
create policy installations_insert_own on public.github_installations for insert to authenticated
    with check ((select auth.uid()) = user_id);
create policy installations_update_own on public.github_installations for update to authenticated
    using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
create policy installations_delete_own on public.github_installations for delete to authenticated
    using ((select auth.uid()) = user_id);

alter table public.repositories enable row level security;
alter table public.repositories force row level security;
create policy repositories_select_own on public.repositories for select to authenticated
    using ((select auth.uid()) = user_id);
create policy repositories_insert_own on public.repositories for insert to authenticated
    with check ((select auth.uid()) = user_id);
create policy repositories_update_own on public.repositories for update to authenticated
    using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
create policy repositories_delete_own on public.repositories for delete to authenticated
    using ((select auth.uid()) = user_id);

alter table public.tasks enable row level security;
alter table public.tasks force row level security;
create policy tasks_select_own on public.tasks for select to authenticated
    using ((select auth.uid()) = user_id);
create policy tasks_insert_own on public.tasks for insert to authenticated
    with check ((select auth.uid()) = user_id);
create policy tasks_update_own on public.tasks for update to authenticated
    using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);

alter table public.task_messages enable row level security;
alter table public.task_messages force row level security;
create policy task_messages_select_own on public.task_messages for select to authenticated
    using ((select auth.uid()) = user_id);
create policy task_messages_insert_own on public.task_messages for insert to authenticated
    with check ((select auth.uid()) = user_id);

alter table public.task_logs enable row level security;
alter table public.task_logs force row level security;
create policy task_logs_select_own on public.task_logs for select to authenticated
    using ((select auth.uid()) = user_id);

alter table public.task_code_changes enable row level security;
alter table public.task_code_changes force row level security;
create policy task_code_changes_select_own on public.task_code_changes for select to authenticated
    using ((select auth.uid()) = user_id);

alter table public.task_test_runs enable row level security;
alter table public.task_test_runs force row level security;
create policy task_test_runs_select_own on public.task_test_runs for select to authenticated
    using ((select auth.uid()) = user_id);

alter table public.task_previews enable row level security;
alter table public.task_previews force row level security;
create policy task_previews_select_own on public.task_previews for select to authenticated
    using ((select auth.uid()) = user_id);

-- 13. Realtime publication for live iOS updates
do $$
begin
    if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
        alter publication supabase_realtime add table public.tasks;
        alter publication supabase_realtime add table public.task_messages;
        alter publication supabase_realtime add table public.task_logs;
        alter publication supabase_realtime add table public.task_previews;
    end if;
exception when duplicate_object then
    null;
end;
$$;
