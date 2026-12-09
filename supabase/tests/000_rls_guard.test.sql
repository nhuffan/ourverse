-- Gate from spec §7: every exposed table must have RLS enabled.
-- Runs with `supabase test db` (pgTAP). Stays green as tables are added in Stage 2+ only if RLS is on.
begin;
select plan(1);

select is(
  (select count(*)::int from pg_tables where schemaname = 'public' and not rowsecurity),
  0,
  'every table in public schema has row level security enabled'
);

select * from finish();
rollback;
