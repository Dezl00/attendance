// Single source of truth for the iPhone build identity inside the app.
// pubspec.yaml `version: 1.0.2+86` must carry the same build number:
// Codemagic builds from pubspec (no --build-number override) and fails
// the build when the two disagree, so the force-update gate and the
// login version always report the build that is actually installed.
// Bump both together for every TestFlight build.
const appBuild = 86;
const appVersion = '1.0.2+86';
