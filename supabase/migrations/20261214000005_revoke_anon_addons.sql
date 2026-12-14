-- Defense-in-depth: explicitly revoke anonymous role privileges on add-on tables so unauthenticated REST requests fail fast with 401.
revoke all on public.project_memories from anon, public;
revoke all on public.agent_questions from anon, public;
revoke all on public.device_tokens from anon, public;
revoke all on public.notification_preferences from anon, public;
revoke all on public.notifications from anon, public;
