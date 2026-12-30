# PeopleOS — HR Management Frontend Demo

Responsive HR dashboard built with React + Vite. This is a frontend-only demo: no backend, API, or database is connected.

## Included
- Workforce overview dashboard and headcount chart
- Employee directory with search, add employee, and CSV export
- Leave/request review with approve and reject actions
- Department summary
- Responsive desktop/mobile navigation
- Browser localStorage persistence for demo data

## Run locally
```bash
npm install
npm run dev
```

## Build
```bash
npm run build
```

## Vercel
Framework: Vite | Build: `npm run build` | Output: `dist`

## Important
Data stays in the current browser and is not synced between devices. There is no real login or access control. Do not enter real or sensitive employee information.

## Roadmap
Department CRUD, attendance, dynamic forms and approvals, Excel/PDF/Word import/export, then Spring Boot + PostgreSQL + secure authentication.

## Current frontend demo features

- Demo role login: Admin, HR, and Employee.
- Employee create, edit, delete, and search.
- Department create and delete (a department cannot be deleted while employees are assigned to it).
- Manual employee attendance check-in/check-out and attendance history.
- Dynamic form builder with text, long-text, date, number, and email fields; employee submissions; Admin/HR review.
- Employee import from Excel (.xlsx) or CSV.
- Employee and attendance export to Excel (.xlsx); employee reports can also be printed/saved as PDF and exported as Word-compatible .doc files.
- Data is stored in browser LocalStorage. This is a demonstration only, not secure storage for real employee information.

### Demo accounts

| Role | Email | Password |
|---|---|---|
| Admin | admin@hrdemo.com | Admin@123 |
| HR | hr@hrdemo.com | Hr@12345 |
| Employee | employee@hrdemo.com | Emp@12345 |

### Import template

The first row should contain column headers. Supported employee columns include id, name, email, department, job (or job title), status, and joined (or joined date). The name and email columns are required. Excel import reads the first worksheet.

### Important demo limitations

Role login is a client-side demo gate, not real authentication. Users can inspect or modify LocalStorage, and data does not sync between browsers or devices. PDF and Word are export formats; structured employee import currently supports Excel and CSV. A Spring Boot API with PostgreSQL and server-side authorization is required before using real HR data.


## Supabase setup (Free project)

This repository now includes a Supabase client and the initial database/RLS schema.

1. In the dedicated PeopleOS Supabase project, open **SQL Editor**.
2. Run the complete script in `supabase/schema.sql`.
3. Create the first HR user in **Authentication → Users → Add user** (confirm the email or use the dashboard's confirmed-user option).
4. Promote that user to HR by running the following SQL, replacing the email:

```sql
update public.profiles
set role = 'HR'
where id = (select id from auth.users where email = 'your-hr-email@example.com');
```

5. In the Vercel project settings, add these Environment Variables for Production, Preview, and Development:
   - `VITE_SUPABASE_URL` = the PeopleOS project URL
   - `VITE_SUPABASE_ANON_KEY` = the PeopleOS publishable key (or legacy anon key)
6. Redeploy the Vercel project.

Do not add a Supabase service-role/secret key to frontend environment variables or commit it to GitHub.

**Current integration status:** Supabase email/password authentication is wired into the login screen. Employee directory records and attendance records are stored in Supabase; some other HR features still use browser LocalStorage. Do not use this build for real employee records until all required workflows and access controls have been tested.


## Employee registration, invitations, and attendance GPS

- The login screen allows public self-registration only as an Employee. The database trigger always assigns the `Employee` role; do not expose HR role selection in the browser.
- HR adds an employee from the Employees page. The app calls the `invite-employee` Supabase Edge Function, which verifies the signed-in HR profile and sends a Supabase Auth invitation email.
- Deploy the function from the repository root with the Supabase CLI:
  ```bash
  supabase functions deploy invite-employee
  supabase secrets set SUPABASE_SERVICE_ROLE_KEY=YOUR_PEOPLEOS_SERVICE_ROLE_KEY
  ```
  The service-role key is a server-only Edge Function secret. Never put it in Vercel frontend environment variables or commit it to GitHub. The project URL and anon/publishable key remain the Vercel frontend variables.
- Run the updated `supabase/schema.sql` in the PeopleOS Supabase SQL Editor. It adds separate latitude/longitude columns for check-in and check-out.
- Employee attendance buttons request browser GPS permission only when clicked. Coordinates and timestamps are saved in Supabase. HR can open each recorded point in Google Maps. GPS requires HTTPS (Vercel provides HTTPS) and device location permission.
- Existing attendance history stored only in browser LocalStorage is not automatically migrated to Supabase.


## Employee-specific attendance geofencing

HR/Admin assigns an office location and an individual allowed radius to each employee from **Employees → Add/Edit employee**.

- Enter the office latitude and longitude, or stand at the office and click **Use my current GPS location for this office**.
- Set the employee's allowed radius in meters (for example, 50, 100, 200, or 500).
- The employee can check in and check out only when the device GPS position is within that assigned radius.
- The app checks the distance before submitting, and a PostgreSQL trigger in Supabase checks it again so a client-side bypass cannot submit an out-of-area attendance record.
- The device location is requested only when Check in or Check out is clicked. No continuous/background tracking is used.

After updating the code, run the latest complete `supabase/schema.sql` in the PeopleOS Supabase SQL Editor, then redeploy the Vercel project. Existing employee rows will have a default radius of 100 meters but no office coordinates; HR must edit each employee and assign coordinates before attendance is enabled. Employee directory rows are stored in the Supabase `employees` table so the assignment is shared across devices.
