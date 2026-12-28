import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Beyond Bot is admin-only and OTP stays iPhone-only', () {
    final account = File('lib/ui/account_screen.dart').readAsStringSync();
    expect(account, contains('if (!session.admin) return list;'));
    expect(account, contains('BeyondBotPage(session: session)'));

    final main = File('lib/main.dart').readAsStringSync();
    expect(main, isNot(contains('Forgot password?')));
    expect(main, isNot(contains('auth/password-reset')));
    expect(main, contains("data['min_android_build']"));
    expect(main, contains("data['android_store_url']"));
  });

  test('Android build number is unified', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final version = File('lib/data/app_version.dart').readAsStringSync();
    final match = RegExp(r'^version: ([^+]+)\+(\d+)', multiLine: true)
        .firstMatch(pubspec);
    expect(match, isNotNull);
    final name = match!.group(1)!;
    final build = match.group(2)!;
    expect(version, contains('const appBuild = $build;'));
    expect(version, contains("const appVersion = '$name+$build';"));
  });
}
