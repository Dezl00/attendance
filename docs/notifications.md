# Push notifications

Push delivery uses Firebase Cloud Messaging. Android and web clients register their FCM installation token with the Beyond Attendance API after the user grants notification permission. The administrator composer accepts an HTTPS image URL so it does not require a separate image-hosting account.

## Deployment settings

Add these environment variables to the Vercel `web` project:

- `NEXT_PUBLIC_FIREBASE_API_KEY`
- `NEXT_PUBLIC_FIREBASE_AUTH_DOMAIN`
- `NEXT_PUBLIC_FIREBASE_PROJECT_ID`
- `NEXT_PUBLIC_FIREBASE_MESSAGING_SENDER_ID`
- `NEXT_PUBLIC_FIREBASE_APP_ID`
- `NEXT_PUBLIC_FIREBASE_VAPID_KEY`
- `FIREBASE_SERVICE_ACCOUNT_JSON` (the entire private service-account JSON; server only)
- `CRON_SECRET` (a random secret shared with the GitHub Actions secret of the same name)

Add `CRON_SECRET` to GitHub under **Settings → Secrets and variables → Actions**. Scheduled GitHub Actions call the Vercel reminder endpoint at 6:10 AM and 3:05 PM Riyadh time. GitHub schedules are free but can start late during high load, so delivery is not guaranteed to the exact minute.

The API applies migration `003_notifications.sql` on the first push-token or reminder request. FCM errors are returned as a service-unavailable response; missing Firebase deployment settings must be added before notifications can be sent.
