# Mobile build notes

The native hosts request location only while attendance is registered. Android declares internet, coarse location, and fine location. iOS declares location when in use.

Set production signing before store distribution. The Android application identifier is com.beyondtrack.attendance.

    cd D:\attendence\apps\mobile
    D:\attendence\.verification\flutter\bin\flutter.bat build apk --release --dart-define=API_ORIGIN=https://attendance.example.com

Build iOS from macOS and Xcode after configuring the Team and signing identity. The native launch page is followed once by the branded Flutter splash.
