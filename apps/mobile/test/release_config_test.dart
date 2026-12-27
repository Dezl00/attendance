import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// Phase 6 guards: release signing fails closed (never a silent debug
// fallback) and R8 stays on. These read the Gradle files as text; the
// real proof is the first signed release build, which CI now gates on
// analyze + this test suite before packaging.
void main() {
  test('release signing is fail-closed and R8 is enabled', () {
    final gradle = File('android/app/build.gradle.kts').readAsStringSync();
    expect(gradle, contains('isMinifyEnabled = true'));
    expect(gradle, contains('isShrinkResources = true'));
    expect(gradle, contains('proguard-rules.pro'));
    expect(gradle, contains('allowDebugReleaseSigning'));
    expect(
      gradle,
      isNot(contains(
          'else signingConfig = signingConfigs.getByName("debug")')),
    );
    expect(File('android/app/proguard-rules.pro').existsSync(), isTrue);
  });

  test('lint is actually enabled', () {
    expect(File('pubspec.yaml').readAsStringSync(),
        contains('flutter_lints: ^6.0.0'));
    expect(File('analysis_options.yaml').readAsStringSync(),
        contains('include: package:flutter_lints/flutter.yaml'));
  });
}
