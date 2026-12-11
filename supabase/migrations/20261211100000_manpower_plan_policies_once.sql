-- The manpower plan policies (20261205120000) called has_project_access once
-- per row, the shape 20261127130000 removed everywhere else. Same rule, but
-- through accessible_project_ids() so Postgres evaluates it once per query.
drop policy if exists "site reads manpower plan" on site_manpower_plan;
create policy "site reads manpower plan" on site_manpower_plan for select
  to authenticated using (project_id in (select accessible_project_ids()));
drop policy if exists "site adds manpower plan" on site_manpower_plan;
create policy "site adds manpower plan" on site_manpower_plan for insert
  to authenticated with check (project_id in (select accessible_project_ids()));
drop policy if exists "site updates manpower plan" on site_manpower_plan;
create policy "site updates manpower plan" on site_manpower_plan for update
  to authenticated using (project_id in (select accessible_project_ids()))
  with check (project_id in (select accessible_project_ids()));
