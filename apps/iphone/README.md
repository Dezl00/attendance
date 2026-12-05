# Beyond Attendance for iPhone

This Flutter client includes the employee and administrator screens and uses the same HTTPS API as the web application. Run `flutter pub get` from this folder. On macOS, run `flutter run` with an iPhone selected.

The repository's Codemagic workflow `iphone-testflight` builds this directory. Configure an Apple Distribution certificate and matching App Store provisioning profile for com.beyondtrack.attendance in the Codemagic team. The profile must include Push Notifications. Deploy the server changes and database migration 022 to register iPhone devices for notifications.
