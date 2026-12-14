-- Ensure composite unique indexes are non-partial so PostgREST ON CONFLICT inference succeeds cleanly
drop index if exists public.repositories_profile_repo_unique_idx;
create unique index if not exists repositories_profile_repo_unique_idx
    on public.repositories (workspace_profile_id, github_repo_id);

drop index if exists public.project_memories_profile_repo_unique_idx;
create unique index if not exists project_memories_profile_repo_unique_idx
    on public.project_memories (workspace_profile_id, repository_id);
