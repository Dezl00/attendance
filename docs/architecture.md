# Architecture

Web and mobile clients connect to the versioned Next.js REST API. The API connects to Neon PostgreSQL and is responsible for account state, client installation enrollment, roles, geofence decisions, policy versions, attendance, corrections, exports, and audit history.

The web shell has a shared layout for the top bar and responsive navigation. A route transition replaces only the content pane. The Flutter client keeps visited tab state in an IndexedStack.

Raw location events, derived attendance records, adjustments, corrections, audit records, and policy versions are distinct tables. Policy history and audit rows are immutable.

PGlite is available only for single-process local verification. Use Neon through DATABASE_URL in deployed environments.
