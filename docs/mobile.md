# Mobile build notes

The native hosts request location only while attendance is registered. Android declares internet, coarse location, and fine location. iOS declares location when in use.

Set production signing before store distribution. The Android application identifier is com.beyondtrack.attendance.

    cd D:\attendence\apps\mobile
    D:\attendence\.verification\flutter\bin\flutter.bat build apk --release

The default backend is https://be-gro.vercel.app. Override it for an isolated deployment with `--dart-define=API_ORIGIN=https://your-host`. The Android preview workflow creates a test-installable APK from the selected Git revision. Store distribution requires a persistent signing key.

Open the app online once to sign in and download projects and attendance policy. With the app open, pending requests synchronize on reconnection. Reopening the app also retries the durable SQLite queue. Offline captures are submitted for server review.

Build iOS from macOS and Xcode after configuring the Team and signing identity. The native launch page is followed once by the branded Flutter splash.

The Mobile preview builds workflow also compiles an unsigned iOS release on macOS. Its archived `.app` verifies native compilation; it cannot be installed on an iPhone until signed with an Apple developer team and distributed through TestFlight or a registered-device profile.

The shift cards show locally captured times while receipts are pending or awaiting review. The elapsed counter stops at the local checkout time; the receipt status remains visible until the server resolves it. Administrative edits, reports, and approvals require a live connection. Offline access covers the cached personal history, assigned projects, attendance policy, and durable attendance queue.
