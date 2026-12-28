// Single source of truth for the Android build identity inside the app.
// pubspec.yaml `version: 1.0.3+53` must carry the same build number:
// The AAB build uses pubspec and the release check fails
// when the two disagree, so the force-update gate and the
// login version always report the build that is actually installed.
// Bump both together for every Play release.
const appBuild = 53;
const appVersion = '1.0.3+53';
