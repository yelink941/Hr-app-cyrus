-- PeopleOS initial Supabase schema
-- Run this in Supabase SQL Editor for the NEW PeopleOS project only.

create extension if not exists pgcrypto;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null default '',
  role text not null default 'Employee' check (role in ('HR','Employee')),
  created_at timestamptz not null default now()
);

-- Support both HR and Admin managers in PeopleOS.
alter table public.profiles drop constraint if exists profiles_role_check;
alter table public.profiles add constraint profiles_role_check
  check (role in ('HR', 'Admin', 'Employee'));

create or replace function public.is_peopleos_hr()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.profiles
    where id = (select auth.uid()) and role in ('HR', 'Admin')
  );
$$;

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.profiles (id, full_name, role)
  values (
    new.id,
    coalesce(new.raw_user_meta_data ->> 'full_name', split_part(new.email, '@', 1)),
    'Employee'
  )
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created_peopleos on auth.users;
create trigger on_auth_user_created_peopleos
after insert on auth.users
for each row execute procedure public.handle_new_user();

create or replace function public.is_peopleos_hr()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.profiles
    where id = (select auth.uid()) and role in ('HR', 'Admin')
  );
$$;

create table if not exists public.employees (
  id text primary key,
  name text not null,
  email text not null unique,
  department text not null default '',
  job text not null default '',
  status text not null default 'Active',
  joined date not null default current_date,
  initials text not null default '',
  tone text not null default 'blue',
  created_at timestamptz not null default now()
);

-- Each employee is assigned an office and an individual geofence radius by HR.
alter table public.employees add column if not exists office_latitude double precision;
alter table public.employees add column if not exists office_longitude double precision;
alter table public.employees add column if not exists allowed_radius_meters integer not null default 100;

-- Keep the HR employee directory in sync with Supabase Auth registrations.
-- New self-registrations and HR invitations both receive an Employee directory row.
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

  return new;
end;
$$;

-- Backfill accounts that registered before this synchronization was installed.
insert into public.employees (
  id, name, email, department, job, status, joined, initials, tone
)
select
  'USR-' || upper(substr(replace(u.id::text, '-', ''), 1, 10)),
  coalesce(nullif(trim(p.full_name), ''), split_part(coalesce(u.email, ''), '@', 1)),
  lower(u.email),
  '',
  '',
  'Active',
  coalesce(u.created_at::date, current_date),
  upper(left(coalesce(nullif(trim(p.full_name), ''), split_part(coalesce(u.email, ''), '@', 1)), 2)),
  'blue'
from auth.users u
left join public.profiles p on p.id = u.id
where u.email is not null
on conflict (email) do nothing;

create table if not exists public.departments (
  name text primary key,
  created_at timestamptz not null default now()
);

create table if not exists public.attendance (
  id text primary key,
  employee_email text not null,
  employee_name text not null,
  work_date date not null,
  check_in text not null default '',
  check_out text not null default '',
  hours numeric(8,2),
  created_at timestamptz not null default now()
);

-- GPS is captured only when an employee checks in or checks out.
alter table public.attendance add column if not exists check_in_latitude double precision;
alter table public.attendance add column if not exists check_in_longitude double precision;
alter table public.attendance add column if not exists check_out_latitude double precision;
alter table public.attendance add column if not exists check_out_longitude double precision;

-- Enforce the assigned employee geofence in the database as well as in the UI.
-- Location is checked only for attendance check-in/check-out submissions.
create or replace function public.enforce_peopleos_attendance_geofence()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  office_lat double precision;
  office_lon double precision;
  allowed_radius integer;
  actual_lat double precision;
  actual_lon double precision;
  distance_m double precision;
  lat1 double precision;
  lat2 double precision;
  dlat double precision;
  dlon double precision;
  hav double precision;
begin
  if public.is_peopleos_hr() then
    return new;
  end if;

  select e.office_latitude, e.office_longitude, e.allowed_radius_meters
    into office_lat, office_lon, allowed_radius
  from public.employees e
  where lower(e.email) = lower(new.employee_email)
  limit 1;

  if office_lat is null or office_lon is null then
    raise exception 'Your HR administrator has not assigned an office location.';
  end if;

  if tg_op = 'INSERT' then
    actual_lat := new.check_in_latitude;
    actual_lon := new.check_in_longitude;
  elsif new.check_in_latitude is distinct from old.check_in_latitude
     or new.check_in_longitude is distinct from old.check_in_longitude then
    actual_lat := new.check_in_latitude;
    actual_lon := new.check_in_longitude;
  elsif new.check_out is distinct from old.check_out
     or new.check_out_latitude is distinct from old.check_out_latitude
     or new.check_out_longitude is distinct from old.check_out_longitude then
    actual_lat := new.check_out_latitude;
    actual_lon := new.check_out_longitude;
  else
    return new;
  end if;

  if actual_lat is null or actual_lon is null then
    raise exception 'GPS coordinates are required for attendance.';
  end if;

  lat1 := radians(office_lat);
  lat2 := radians(actual_lat);
  dlat := radians(actual_lat - office_lat);
  dlon := radians(actual_lon - office_lon);
  hav := power(sin(dlat / 2), 2)
       + cos(lat1) * cos(lat2) * power(sin(dlon / 2), 2);
  distance_m := 6371000 * 2 * asin(least(1, sqrt(hav)));

  if distance_m > coalesce(allowed_radius, 100) then
    raise exception 'Attendance denied: you are % meters from your assigned office; allowed radius is % meters.',
      round(distance_m)::integer, coalesce(allowed_radius, 100);
  end if;

  return new;
end;
$$;

drop trigger if exists peopleos_attendance_geofence on public.attendance;
create trigger peopleos_attendance_geofence
before insert or update of check_in_latitude, check_in_longitude, check_out, check_out_latitude, check_out_longitude
on public.attendance
for each row execute function public.enforce_peopleos_attendance_geofence();

create table if not exists public.leave_requests (
  id text primary key,
  employee_email text not null,
  employee_name text not null,
  employee_initials text not null default '',
  request_type text not null,
  dates text not null default '',
  duration text not null default '',
  status text not null default 'Pending',
  created_at timestamptz not null default now()
);

create table if not exists public.forms (
  id text primary key,
  title text not null,
  description text not null default '',
  fields jsonb not null default '[]'::jsonb,
  active boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.form_submissions (
  id text primary key,
  form_id text not null references public.forms(id) on delete cascade,
  title text not null,
  employee_name text not null,
  employee_email text not null,
  data jsonb not null default '{}'::jsonb,
  status text not null default 'Pending',
  submitted_on date not null default current_date,
  created_at timestamptz not null default now()
);

alter table public.profiles enable row level security;
alter table public.employees enable row level security;
alter table public.departments enable row level security;
alter table public.attendance enable row level security;
alter table public.leave_requests enable row level security;
alter table public.forms enable row level security;
alter table public.form_submissions enable row level security;

drop policy if exists "profiles_read_self_or_hr" on public.profiles;
create policy "profiles_read_self_or_hr" on public.profiles
for select to authenticated using (id = (select auth.uid()) or public.is_peopleos_hr());

drop policy if exists "employees_read_self_or_hr" on public.employees;
create policy "employees_read_self_or_hr" on public.employees
for select to authenticated using (public.is_peopleos_hr() or lower(email) = lower((select auth.jwt() ->> 'email')));

drop policy if exists "employees_hr_write" on public.employees;
create policy "employees_hr_write" on public.employees
for all to authenticated using (public.is_peopleos_hr()) with check (public.is_peopleos_hr());

drop policy if exists "departments_read_authenticated" on public.departments;
create policy "departments_read_authenticated" on public.departments
for select to authenticated using (true);

drop policy if exists "departments_hr_write" on public.departments;
create policy "departments_hr_write" on public.departments
for all to authenticated using (public.is_peopleos_hr()) with check (public.is_peopleos_hr());

drop policy if exists "attendance_read_self_or_hr" on public.attendance;
create policy "attendance_read_self_or_hr" on public.attendance
for select to authenticated using (public.is_peopleos_hr() or lower(employee_email) = lower((select auth.jwt() ->> 'email')));

drop policy if exists "attendance_insert_self_or_hr" on public.attendance;
create policy "attendance_insert_self_or_hr" on public.attendance
for insert to authenticated with check (public.is_peopleos_hr() or lower(employee_email) = lower((select auth.jwt() ->> 'email')));

drop policy if exists "attendance_update_self_or_hr" on public.attendance;
create policy "attendance_update_self_or_hr" on public.attendance
for update to authenticated using (public.is_peopleos_hr() or lower(employee_email) = lower((select auth.jwt() ->> 'email'))) with check (public.is_peopleos_hr() or lower(employee_email) = lower((select auth.jwt() ->> 'email')));

drop policy if exists "leave_read_self_or_hr" on public.leave_requests;
create policy "leave_read_self_or_hr" on public.leave_requests
for select to authenticated using (public.is_peopleos_hr() or lower(employee_email) = lower((select auth.jwt() ->> 'email')));

drop policy if exists "leave_insert_self" on public.leave_requests;
create policy "leave_insert_self" on public.leave_requests
for insert to authenticated with check (lower(employee_email) = lower((select auth.jwt() ->> 'email')));

drop policy if exists "leave_hr_update" on public.leave_requests;
create policy "leave_hr_update" on public.leave_requests
for update to authenticated using (public.is_peopleos_hr()) with check (public.is_peopleos_hr());

drop policy if exists "forms_read_active_or_hr" on public.forms;
create policy "forms_read_active_or_hr" on public.forms
for select to authenticated using (active = true or public.is_peopleos_hr());

drop policy if exists "forms_hr_write" on public.forms;
create policy "forms_hr_write" on public.forms
for all to authenticated using (public.is_peopleos_hr()) with check (public.is_peopleos_hr());

drop policy if exists "submissions_read_self_or_hr" on public.form_submissions;
create policy "submissions_read_self_or_hr" on public.form_submissions
for select to authenticated using (public.is_peopleos_hr() or lower(employee_email) = lower((select auth.jwt() ->> 'email')));

drop policy if exists "submissions_insert_self" on public.form_submissions;
create policy "submissions_insert_self" on public.form_submissions
for insert to authenticated with check (lower(employee_email) = lower((select auth.jwt() ->> 'email')));

drop policy if exists "submissions_hr_update" on public.form_submissions;
create policy "submissions_hr_update" on public.form_submissions
for update to authenticated using (public.is_peopleos_hr()) with check (public.is_peopleos_hr());

grant usage on schema public to authenticated;
grant select, insert, update, delete on public.profiles to authenticated;
grant select, insert, update, delete on public.employees to authenticated;
grant select, insert, update, delete on public.departments to authenticated;
grant select, insert, update, delete on public.attendance to authenticated;
grant select, insert, update, delete on public.leave_requests to authenticated;
grant select, insert, update, delete on public.forms to authenticated;
grant select, insert, update, delete on public.form_submissions to authenticated;
