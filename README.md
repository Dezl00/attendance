# Beyond Attendance

Beyond Attendance is a bilingual employee attendance system for construction teams. The Next.js web application and Flutter application use the same REST API and PostgreSQL database.

## Applications

- apps/web contains the web application, administration console, PWA shell, REST API, PostgreSQL migration, PDF reports, and Excel exports.
- apps/mobile contains the Android and iOS Flutter client. It keeps credentials in secure storage and attendance events in a durable SQLite queue.

## Local start

Use Node.js 24 with pnpm.

    cd D:\attendence\apps\web
    pnpm install
    pnpm db:local
    pnpm build
    pnpm start

The local setup command creates an ignored PGlite database and writes random local administrator credentials to D:\attendence\.local\login.txt.

Run Flutter with an HTTPS deployment address.

    cd D:\attendence\apps\mobile
    D:\attendence\.verification\flutter\bin\flutter.bat pub get
    D:\attendence\.verification\flutter\bin\flutter.bat run --dart-define=API_ORIGIN=https://attendance.example.com

## Neon deployment

Create a dedicated Neon database and set DATABASE_URL to its TLS connection string. Set PUBLIC_ORIGIN to the HTTPS deployment origin. Bootstrap the primary administrator once:

    cd D:\attendence\apps\web
    node node_modules\tsx\dist\cli.mjs scripts\setup.ts --owner

Provide BOOTSTRAP_NAME, BOOTSTRAP_PHONE, and BOOTSTRAP_PASSWORD in the deployment environment for that command. It refuses to create a second owner.

## Checks

    cd D:\attendence\apps\web
    pnpm build
    pnpm test

    cd D:\attendence\apps\mobile
    D:\attendence\.verification\flutter\bin\flutter.bat analyze
    D:\attendence\.verification\flutter\bin\flutter.bat test

The web suite covers device enrollment, session replacement, geofence validation, cross-project checkout, idempotency, offline review, corrections, policy history, account protection, and PDF/XLSX exports.

See docs/api.md, docs/architecture.md, and docs/mobile.md.
