# REST API

All routes are under /api/v1. Browser clients use secure ba-session and ba-device cookies. Mobile clients use an Authorization bearer token plus X-Installation. The machine-readable OpenAPI 3.1 contract is public/openapi.json.

Owners and administrators may use multiple approved devices concurrently, including browser and native clients. A new login replaces only the session on the same device. Employees retain one approved device and one active session. Logout affects the current session; password changes revoke other sessions. Demoting an administrator to employee revokes sessions and clears device approvals before the next employee enrollment. Apply database migrations with `scripts/setup.ts` before deploying authentication changes.

| Group | Routes | Access |
| --- | --- | --- |
| Authentication | POST /auth/login, POST /auth/mobile, POST /auth/logout | Public or authenticated |
| Profile | GET /me, PATCH /preferences, POST /me/password, GET /me/devices | Employee |
| Attendance | GET /attendance/today, POST /attendance/events, GET /attendance/history, GET /events | Employee scope |
| Corrections | GET/POST /corrections, POST /corrections/:id/review | Employee or administrator |
| Projects | GET /projects, POST /projects, PATCH /projects/:id | Administrator for writes |
| Employees | GET/POST /employees, GET/PATCH /employees/:id, device actions | Administrator |
| Governance | Policy, exceptions, adjustments, audit routes | Administrator |
| Reports | GET /reports | Employee own data or administrator data |

The attendance event has client UUID, type in or out, ISO time with offset, coordinates, GPS accuracy, and offline state. Repeating the same UUID with identical evidence is idempotent. A changed payload with the same UUID returns event_conflict.

Reports accept date range, organization filters, locale, type, page, and format. Use format=pdf or format=xlsx for a download.
