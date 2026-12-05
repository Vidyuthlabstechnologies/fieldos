-- Manpower plan: the days of pay planned per week for each trade on a site,
-- so the Labour tab can show the week's actual days against the plan
-- (Onsite's "plan vs actual" labour productivity).
--
-- One row per (site, trade). The phone keeps the newest row for a trade, so
-- two phones that each add "Mason" while offline never block each other's
-- sync (no unique key on trade). Only the owner or a project manager sets
-- the plan, as themselves; everyone on the site can read it.

create table if not exists site_manpower_plan (
  id uuid primary key,
  project_id uuid not null references projects(id) on delete cascade,
  trade text not null check (char_length(trade) between 1 and 60),
  days_per_week double precision not null check (days_per_week >= 0 and days_per_week <= 1000),
  set_by uuid not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  synced_at timestamptz not null default now()
);
create index if not exists site_manpower_plan_project_idx on site_manpower_plan (project_id);

create or replace function site_manpower_plan_guard()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if (select auth.uid()) is null then
    return new;
  end if;
  if not coalesce(is_project_owner_or_pm(new.project_id), false) then
    raise exception 'Only the owner or a project manager sets the manpower plan.' using errcode = '42501';
  end if;
  if new.set_by is distinct from (select auth.uid()) then
    raise exception 'The manpower plan is set as yourself.' using errcode = '42501';
  end if;
  if tg_op = 'UPDATE' and new.project_id <> old.project_id then
    raise exception 'A plan row cannot move to another site.' using errcode = '42501';
  end if;
  return new;
end $$;
revoke all on function site_manpower_plan_guard() from public, anon, authenticated;

drop trigger if exists site_manpower_plan_stamp on site_manpower_plan;
create trigger site_manpower_plan_stamp before insert or update on site_manpower_plan
  for each row execute function site_execution_stamp();
drop trigger if exists site_manpower_plan_guard on site_manpower_plan;
create trigger site_manpower_plan_guard before insert or update on site_manpower_plan
  for each row execute function site_manpower_plan_guard();
drop trigger if exists site_manpower_plan_log_sync_change on site_manpower_plan;
create trigger site_manpower_plan_log_sync_change after insert or update or delete on site_manpower_plan
  for each row execute function log_sync_change();
drop trigger if exists site_manpower_plan_site_viewer_read_only on site_manpower_plan;
create trigger site_manpower_plan_site_viewer_read_only before insert or update or delete on site_manpower_plan
  for each row execute function site_viewer_read_only();

alter table site_manpower_plan enable row level security;
revoke all on table site_manpower_plan from anon, authenticated;
grant select, insert, update on table site_manpower_plan to authenticated;
drop policy if exists "site reads manpower plan" on site_manpower_plan;
create policy "site reads manpower plan" on site_manpower_plan for select
  to authenticated using ((select has_project_access(project_id)));
drop policy if exists "site adds manpower plan" on site_manpower_plan;
create policy "site adds manpower plan" on site_manpower_plan for insert
  to authenticated with check ((select has_project_access(project_id)));
drop policy if exists "site updates manpower plan" on site_manpower_plan;
create policy "site updates manpower plan" on site_manpower_plan for update
  to authenticated using ((select has_project_access(project_id)))
  with check ((select has_project_access(project_id)));
