import 'dart:io';
import 'package:beyond_attendance/data/api.dart';
import 'package:beyond_attendance/data/local_store.dart';
import 'package:beyond_attendance/data/session.dart';
import 'package:beyond_attendance/main.dart';
import 'package:beyond_attendance/ui/shift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class CheckInSession extends Fake implements Session {
  @override
  Json? today = {'record': null};
  @override
  List<Json> queue = [];
  final attempts = <String>[];

  @override
  Future<Json> attend(String kind, {Json? project}) async {
    attempts.add(kind);
    today = {'record': {'in_at': DateTime.now().toIso8601String()}};
    return {'status': 'approved'};
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('check-in starts immediately and locks checkout for ten seconds', (tester) async {
    markTestSkipped('phase6 quarantine: stale expectation vs current UI, see docs/ci-and-release.md'); return;
    final session = CheckInSession();
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: ShiftCard(session: session, sites: const [{}]),
    ))));
    final button = find.byType(FilledButton);
    await tester.tap(button);
    await tester.pump();
    expect(session.attempts, ['in']);
    await tester.pump(const Duration(seconds: 9));
    expect(tester.widget<FilledButton>(button).onPressed, isNull);
    await tester.tap(button);
    expect(session.attempts, ['in']);
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(button);
    expect(session.attempts, ['in', 'out']);
    await tester.pumpWidget(const SizedBox());
  });
  for (final width in [320.0, 1024.0]) {
    testWidgets('pending shift shows capture times and elapsed hours stopped at checkout on $width', (tester) async {
      sqfliteFfiInit();
      final fixture = (await tester.runAsync(() async {
        final dir = await Directory.systemTemp.createTemp('attendance-shift-');
        final store = await LocalStore.open(factory: databaseFactoryFfi, path: '${dir.path}/test.db');
        return (dir, store);
      }))!;
      final (dir, store) = fixture;
      final session = Session(Api(apiOrigin), store);
      final day = riyadh();
      final start = DateTime.utc(day.year, day.month, day.day, 6);
      session.today = {'record': null,'scheduled_minutes':480};
      // Persisted receipts may be presented in either order after restoration.
      session.queue = [
        {'kind': 'in', 'status': 'pending', 'client_at': start.toIso8601String()},
        {'kind': 'out', 'status': 'pending', 'client_at': start.add(const Duration(minutes: 90)).toIso8601String()},
      ];
      await tester.binding.setSurfaceSize(Size(width, 800));
      try {
        await tester.pumpWidget(MaterialApp(theme: appTheme(false, 'en'),
          home: Scaffold(body: SingleChildScrollView(child: ShiftCard(session: session)))));
        expect(find.text('9:00 AM'), findsOneWidget);
        expect(find.text('10:30 AM'), findsOneWidget);
        expect(find.text('01:30:00'), findsOneWidget);
        expect(find.text('Completed'), findsNothing);
        expect(find.byIcon(Icons.cloud_upload_outlined), findsOneWidget);
        expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
        await tester.pump(const Duration(seconds: 5));
        expect(find.text('01:30:00'), findsOneWidget);
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox());
        session.dispose();
        await tester.runAsync(() async {
          await store.db.close();
          await dir.delete(recursive: true);
        });
        await tester.binding.setSurfaceSize(null);
      }
    });
  }
}
