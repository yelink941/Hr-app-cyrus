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
