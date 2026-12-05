-- The state a site is in, as its two-digit GST state code ('36' Telangana,
-- '29' Karnataka). Building work is supplied where the site is (IGST Act
-- s.12(3)), so this decides CGST + SGST or IGST on a bill and the place of
-- supply it prints. Null where the owner has not said. Additive and safe to
-- apply before the app build that sends it.
alter table projects add column if not exists site_state text;

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.projects'::regclass and conname = 'projects_site_state_check'
  ) then
    alter table projects add constraint projects_site_state_check
      check (site_state is null or site_state ~ '^[0-9]{2}$');
  end if;
end $$;
