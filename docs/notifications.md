# Push notifications

Push delivery uses Firebase Cloud Messaging. Android registers a 22-character Firebase Installation ID (FID); web registers a legacy FCM token. The API accepts both formats and selects the matching FCM target field. Android retries failed registration on session resume, reconnect and after the required password change. The administrator composer accepts an HTTPS image URL.

## Deployment settings

Add these environment variables to the Vercel `web` project:

- `NEXT_PUBLIC_FIREBASE_API_KEY`
- `NEXT_PUBLIC_FIREBASE_AUTH_DOMAIN`
- `NEXT_PUBLIC_FIREBASE_PROJECT_ID`
- `NEXT_PUBLIC_FIREBASE_MESSAGING_SENDER_ID`
- `NEXT_PUBLIC_FIREBASE_APP_ID`
- `NEXT_PUBLIC_FIREBASE_VAPID_KEY`
- `FIREBASE_SERVICE_ACCOUNT_JSON` (the entire private service-account JSON; server only)
- `CRON_SECRET` (a random secret shared with Cron-job.org and the GitHub Actions secret of the same name)

Add the same `CRON_SECRET` to GitHub under **Settings → Secrets and variables → Actions** and to both Cron-job.org requests as `Authorization: Bearer <CRON_SECRET>`. If rotating it, update all three services together. Cron-job.org runs the reminder and auto-checkout endpoints every five minutes in the `Asia/Riyadh` timezone. The GitHub workflows are manual-only fallbacks and no longer have a schedule.

Attendance reminders are gated to four Asia/Riyadh windows only (start inclusive, end exclusive): 05:30-06:00, 08:30-09:30, 14:30-15:30, and 16:30-17:30. Outside them the reminder endpoint returns `outside_reminder_hours` before any database query, so the database compute can sleep. Auto-checkout is gated separately to 15:00-22:00 Asia/Riyadh and likewise returns `outside_auto_checkout_hours` before any database query outside that window; its 5-hour grace after shift end is unchanged. Neither gate affects vehicle alerts (an explicit `vehicles` request always runs, and the daily 19:00 Riyadh vehicle alerts still run on reminder hits during that hour with reminders skipped), contract alerts, or any other notifications.

Check-in reminders use the project where the employee checked in on the previous calendar day in Riyadh. The employee is eligible from ten minutes after that project's scheduled start, with a one-hour retry window. Employees who already checked in today or have no active project on yesterday's check-in record are skipped. Check-out reminders use today's open attendance record and are sent during the ten minutes before that project's scheduled end.

Delivery claims are per user, device, day and reminder kind. Successful devices are skipped on retry; failed devices remain eligible. Abandoned claims expire after five minutes. A crash after FCM accepts delivery but before the database records success can still cause a duplicate on recovery.

The API applies migrations, including `004_reminder_deliveries.sql`, on the first push-token or reminder request. Manual sends report accepted, failed and expired-device counts; acceptance by FCM is not proof that the device displayed a notification. Missing sender settings return `push_not_configured`. Reminder delivery failures return HTTP 503 with counts so the scheduler exposes the failure.

For web, register a Firebase Web App and copy its SDK configuration into the public environment variables. Generate the VAPID public key under Firebase Project Settings → Cloud Messaging → Web Push certificates. Do not use an Android app ID as the web app ID. Redeploy Vercel after setting the environment.

Android 1.0.0+5 includes native manifest and notification-channel changes and requires a full APK update. Opening the updated app online with notification permission granted registers the device. A Dart-only patch cannot apply these native changes.

Verify registration produces a row in `push_tokens`, then check manual delivery on a real device. Exercise both reminder windows and confirm successful devices are not resent. Friday and approved leave exclusions still apply. Manual workflow dispatch also respects project reminder windows; outside them, the endpoint returns `outside_window` without sending.
