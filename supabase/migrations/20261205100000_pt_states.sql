-- Professional tax: Karnataka, Maharashtra (men and women rows), West Bengal
-- and Gujarat join Telangana and Andhra Pradesh. Only widens a check, so it
-- is safe to apply before or after the app build that offers them.
do $$
declare c text;
begin
  for c in
    select conname from pg_constraint
    where conrelid = 'public.staff_members'::regclass
      and contype = 'c'
      and pg_get_constraintdef(oid) like '%pt_state%'
  loop
    execute format('alter table public.staff_members drop constraint %I', c);
  end loop;
end $$;

alter table public.staff_members
  add constraint staff_members_pt_state_check
  check (pt_state in ('TS', 'AP', 'KA', 'MH', 'MHW', 'WB', 'GJ', 'none'));
