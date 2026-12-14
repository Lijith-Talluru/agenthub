-- AgentHub: Make Google Antigravity the Primary Coding Engine & Gemini Secondary

alter table public.profiles
    alter column default_provider set default 'AntigravitySDKProvider';

alter table public.repositories
    add column if not exists default_provider text not null default 'AntigravitySDKProvider'
        check (default_provider in ('AntigravitySDKProvider', 'GeminiProvider'));

alter table public.tasks
    alter column provider_kind set default 'AntigravitySDKProvider';

alter table public.tasks
    add column if not exists auto_fallback_enabled boolean not null default false,
    add column if not exists fallback_from_provider text;

-- Execution & AI usage audit records (independent per provider; never fabricates quotas)
create table if not exists public.ai_usage_records (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null references auth.users(id) on delete cascade,
    task_id uuid references public.tasks(id) on delete cascade,
    provider_kind text not null
        check (provider_kind in ('AntigravitySDKProvider', 'GeminiProvider', 'FutureManagedAntigravityProvider')),
    model text not null,
    tokens_used integer,
    requests_count integer not null default 1,
    estimated_cost_usd numeric(10, 4),
    telemetry_available boolean not null default false,
    notes text,
    created_at timestamptz not null default now()
);

create index if not exists ai_usage_records_user_id_created_at_idx
    on public.ai_usage_records (user_id, created_at desc);
create index if not exists ai_usage_records_task_id_idx
    on public.ai_usage_records (task_id);

grant select on public.ai_usage_records to authenticated;
alter table public.ai_usage_records enable row level security;
alter table public.ai_usage_records force row level security;

create policy ai_usage_records_select_own on public.ai_usage_records
    for select to authenticated
    using ((select auth.uid()) = user_id);
