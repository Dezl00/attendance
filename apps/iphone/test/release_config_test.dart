import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// Phase 6 guards: lint is on, the Dart floor matches the glass package,
// and Codemagic builds this codebase (not the Android one) with pinned
// tools, gated on analyze + tests.
void main() {
  test('lint enabled and SDK floor matches native_glass_navbar', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('flutter_lints: ^6.0.0'));
    expect(pubspec, contains('sdk: ">=3.9.2 <4.0.0"'));
    expect(File('analysis_options.yaml').readAsStringSync(),
        contains('include: package:flutter_lints/flutter.yaml'));
  });

  test('codemagic is pinned and builds apps/iphone', () {
    final codemagic = File('../../codemagic.yaml').readAsStringSync();
    expect(codemagic, contains('flutter: 3.47.9'));
    expect(codemagic, contains('working_directory: apps/iphone'));
    expect(codemagic, isNot(contains('cd apps/mobile')));
    expect(codemagic, isNot(contains('flutter: stable')));
    expect(codemagic, contains('flutter analyze --no-pub'));
    expect(codemagic, contains('flutter test --no-pub'));
  });
}
