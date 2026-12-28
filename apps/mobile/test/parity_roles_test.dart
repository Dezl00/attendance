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
    expect(pubspec, contains('version: 1.0.3+46'));
    expect(version, contains('const appBuild = 46;'));
    expect(version, contains("const appVersion = '1.0.3+46';"));
  });
}
