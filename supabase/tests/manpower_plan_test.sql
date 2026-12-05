-- Checks 20261205120000_manpower_plan.sql. Run after `supabase start`:
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/tests/manpower_plan_test.sql
-- Everything runs in one transaction that is rolled back.
begin;

insert into auth.users (id, email, aud, role) values
  ('3a000000-0000-4000-8000-0000000000a1', 'mp-owner@example.test', 'authenticated', 'authenticated'),
  ('3a000000-0000-4000-8000-0000000000a2', 'mp-eng@example.test', 'authenticated', 'authenticated'),
  ('3a000000-0000-4000-8000-0000000000a3', 'mp-view@example.test', 'authenticated', 'authenticated');
insert into companies (id, name, join_code, created_by) values
  ('3a000000-0000-4000-8000-00000000c0a0', 'Plan Co', 'PLANAAAAA1', '3a000000-0000-4000-8000-0000000000a1');
insert into company_members (company_id, user_id, role) values
  ('3a000000-0000-4000-8000-00000000c0a0', '3a000000-0000-4000-8000-0000000000a1', 'owner'),
  ('3a000000-0000-4000-8000-00000000c0a0', '3a000000-0000-4000-8000-0000000000a2', 'site_engineer'),
  ('3a000000-0000-4000-8000-00000000c0a0', '3a000000-0000-4000-8000-0000000000a3', 'site_engineer');
insert into projects (id, company_id, name) values
  ('3a000000-0000-4000-8000-0000000000f1', '3a000000-0000-4000-8000-00000000c0a0', 'Site A');

insert into project_members (project_id, user_id, role) values
  ('3a000000-0000-4000-8000-0000000000f1', '3a000000-0000-4000-8000-0000000000a2', 'site_engineer'),
  ('3a000000-0000-4000-8000-0000000000f1', '3a000000-0000-4000-8000-0000000000a3', 'viewer');

create or replace function pg_temp.refused(p_sql text, p_what text) returns void language plpgsql as $$
begin
  begin execute p_sql; exception when sqlstate '42501' or sqlstate '23514' then return; end;
  raise exception 'should have been refused: %', p_what;
end $$;

-- The owner sets a plan as themselves.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"3a000000-0000-4000-8000-0000000000a1","role":"authenticated"}', true);
insert into site_manpower_plan (id, project_id, trade, days_per_week, set_by) values
  ('3a000000-0000-4000-8000-0000000009a1', '3a000000-0000-4000-8000-0000000000f1', 'Mason', 30, '3a000000-0000-4000-8000-0000000000a1');
update site_manpower_plan set days_per_week = 36 where id = '3a000000-0000-4000-8000-0000000009a1';

-- Not for someone else, a negative or silly plan.
select pg_temp.refused($$insert into site_manpower_plan (id, project_id, trade, days_per_week, set_by) values
  ('3a000000-0000-4000-8000-0000000009a2', '3a000000-0000-4000-8000-0000000000f1', 'Helper', 10, '3a000000-0000-4000-8000-0000000000a2')$$, 'set as another person');
select pg_temp.refused($$insert into site_manpower_plan (id, project_id, trade, days_per_week, set_by) values
  ('3a000000-0000-4000-8000-0000000009a3', '3a000000-0000-4000-8000-0000000000f1', 'Helper', -1, '3a000000-0000-4000-8000-0000000000a1')$$, 'negative days');
select pg_temp.refused($$insert into site_manpower_plan (id, project_id, trade, days_per_week, set_by) values
  ('3a000000-0000-4000-8000-0000000009a4', '3a000000-0000-4000-8000-0000000000f1', '', 5, '3a000000-0000-4000-8000-0000000000a1')$$, 'blank trade');

-- An engineer can read the plan but not set it.
select set_config('request.jwt.claims', '{"sub":"3a000000-0000-4000-8000-0000000000a2","role":"authenticated"}', true);
select pg_temp.refused($$insert into site_manpower_plan (id, project_id, trade, days_per_week, set_by) values
  ('3a000000-0000-4000-8000-0000000009a5', '3a000000-0000-4000-8000-0000000000f1', 'Helper', 10, '3a000000-0000-4000-8000-0000000000a2')$$, 'engineer sets the plan');
select pg_temp.refused($$update site_manpower_plan set days_per_week = 1 where id = '3a000000-0000-4000-8000-0000000009a1'$$, 'engineer changes the plan');
do $$ begin
  if (select days_per_week from site_manpower_plan where id = '3a000000-0000-4000-8000-0000000009a1') <> 36 then
    raise exception 'the owner''s plan should read 36 and be unchanged';
  end if;
end $$;

-- A viewer can read it too, and change nothing.
select set_config('request.jwt.claims', '{"sub":"3a000000-0000-4000-8000-0000000000a3","role":"authenticated"}', true);
do $$ begin
  if (select count(*) from site_manpower_plan) <> 1 then raise exception 'a viewer should read the plan'; end if;
end $$;
select pg_temp.refused($$update site_manpower_plan set days_per_week = 1 where id = '3a000000-0000-4000-8000-0000000009a1'$$, 'viewer changes the plan');

reset role;
rollback;
select 'manpower_plan_test passed';
