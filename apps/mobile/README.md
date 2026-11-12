# Beyond Attendance mobile

Native Flutter app for Android and iOS, connected to the same authenticated API as the web application at `https://be-gro.vercel.app`. Database credentials are never embedded in the app.

## Features

- Branded native launch and animated startup screen.
- Persistent navigation, Arabic/English, RTL, light/dark themes, English digits, and 12-hour times.
- Attendance with location permission, project boundary checks, and live shift cards.
- Durable SQLite attendance queue, ordered retries with stable event IDs, and explicit pending/review statuses.
- Cached personal history, projects, policy, and profile for offline use after the first online login.
- Employee/project management, device management, corrections, exceptions, adjustments, policy, reports, and audit screens for authorized administrators.

## Development

Use Flutter 3.47.9 and run:

```sh
flutter pub get --enforce-lockfile
flutter analyze --no-pub
flutter test --no-pub
flutter run
```

Override the API for a test environment with `--dart-define=API_ORIGIN=https://your-host`.

The manual **Mobile preview builds** GitHub workflow produces a test-signed Android APK and verifies an unsigned iOS release. Android store distribution needs a persistent release signing key. Installing iOS requires Apple signing and TestFlight or registered-device distribution.

Synchronization retries while the app is active and when reopened; it does not rely on unrestricted background execution. Management changes and exports require connectivity. Offline attendance remains pending or under review until the server resolves it.

See [build notes](../../docs/mobile.md) for distribution details.
