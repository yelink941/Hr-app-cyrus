-- PeopleOS migration: sync Supabase Auth users into the HR employee directory.
-- Run this once in the PeopleOS Supabase SQL Editor.
-- Safe to run more than once.

alter table public.employees
  add column if not exists office_latitude double precision,
  add column if not exists office_longitude double precision,
  add column if not exists allowed_radius_meters integer not null default 100;

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  employee_name text;
begin
  employee_name := coalesce(
    nullif(trim(new.raw_user_meta_data ->> 'full_name'), ''),
    split_part(coalesce(new.email, ''), '@', 1)
  );

  insert into public.profiles (id, full_name, role)
  values (new.id, employee_name, 'Employee')
  on conflict (id) do update
    set full_name = excluded.full_name;

  if new.email is not null then
    insert into public.employees (
      id, name, email, department, job, status, joined, initials, tone
    )
    values (
      'USR-' || upper(substr(replace(new.id::text, '-', ''), 1, 10)),
      employee_name,
      lower(new.email),
      '',
      '',
      'Active',
      current_date,
      upper(left(employee_name, 2)),
      'blue'
    )
    on conflict (email) do update
      set name = excluded.name;
  end if;

  return new;
end;
$$;

drop trigger if exists on_auth_user_created_peopleos on auth.users;
create trigger on_auth_user_created_peopleos
after insert on auth.users
for each row execute procedure public.handle_new_user();

-- Add accounts that were registered before this migration.
insert into public.profiles (id, full_name, role)
select
  u.id,
  coalesce(
    nullif(trim(u.raw_user_meta_data ->> 'full_name'), ''),
    split_part(coalesce(u.email, ''), '@', 1)
  ),
  'Employee'
from auth.users u
where u.email is not null
on conflict (id) do nothing;

insert into public.employees (
  id, name, email, department, job, status, joined, initials, tone
)
select
  'USR-' || upper(substr(replace(u.id::text, '-', ''), 1, 10)),
  coalesce(
    nullif(trim(p.full_name), ''),
    nullif(trim(u.raw_user_meta_data ->> 'full_name'), ''),
    split_part(coalesce(u.email, ''), '@', 1)
  ),
  lower(u.email),
  '',
  '',
  'Active',
  coalesce(u.created_at::date, current_date),
  upper(left(coalesce(
    nullif(trim(p.full_name), ''),
    nullif(trim(u.raw_user_meta_data ->> 'full_name'), ''),
    split_part(coalesce(u.email, ''), '@', 1)
  ), 2)),
  'blue'
from auth.users u
left join public.profiles p on p.id = u.id
where u.email is not null
on conflict (email) do nothing;

-- Ensure HR/Admin can manage employee directory rows and employees can see only their own.
alter table public.employees enable row level security;
drop policy if exists employees_read_self_or_hr on public.employees;
create policy employees_read_self_or_hr on public.employees
for select to authenticated
using (
  public.is_peopleos_hr()
  or lower(email) = lower((select auth.jwt() ->> 'email'))
);
drop policy if exists employees_hr_write on public.employees;
create policy employees_hr_write on public.employees
for all to authenticated
using (public.is_peopleos_hr())
with check (public.is_peopleos_hr());

grant select, insert, update, delete on public.employees to authenticated;
