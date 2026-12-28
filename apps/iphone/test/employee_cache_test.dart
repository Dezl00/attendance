import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:beyond_attendance/data/api.dart';
import 'package:beyond_attendance/data/local_store.dart';
import 'package:beyond_attendance/data/session.dart';
import 'package:beyond_attendance/main.dart';
import 'package:beyond_attendance/ui/account.dart';
import 'package:beyond_attendance/ui/admin.dart';
import 'package:beyond_attendance/ui/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';

class UnusedDatabase implements Database {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class EmployeeApi extends Api {
  EmployeeApi() : super(apiOrigin);
  int calls = 0;
  Completer<void>? gate;
  List<Json> people = [
    for (var i = 1; i <= 85; i++)
      {
        'id': 'e$i',
        'name': 'Employee ${i.toString().padLeft(2, '0')}',
        'role': 'employee',
        'employee_type': 'worker',
        'active': true,
        'account_ready': true,
        'phone': '05000000${i.toString().padLeft(2, '0')}',
      },
  ];

  @override
  Future<Uint8List> request(
    String path, {
    String method = 'GET',
    Json? body,
    Map<String, String>? query,
  }) async {
    calls++;
    if (gate != null) await gate!.future;
    dynamic result;
    if (path == 'employees' && method == 'GET') {
      final page = int.parse(query?['page'] ?? '1');
      final start = (page - 1) * 80;
      result = people
          .skip(start)
          .take(80)
          .map((row) => {...row})
          .toList();
    } else if (path.startsWith('employees/') && method == 'GET' && !path.endsWith('/devices')) {
      final id = path.split('/')[1];
      result = {
        ...people.firstWhere((row) => row['id'] == id),
        'bank_account': 'SA00-TEST',
        'department': 'Operations',
      };
    } else if (path.endsWith('/devices') && method == 'GET') {
      result = {
        'role': 'employee',
        'allow_multiple_devices': true,
        'devices': [
          {
            'id': 'd1',
            'label': 'iPhone 17 Pro Max',
            'platform': 'ios',
            'linked_at': '2026-12-20T00:00:00Z',
            'last_seen': '2026-12-28T00:00:00Z',
            'unbound_at': null,
            'ip': '203.0.113.7',
          },
        ],
        'sessions': [
          {
            'id': 's1',
            'device_id': 'd1',
            'created_at': '2026-12-28T00:00:00Z',
            'expires_at': '2027-01-28T00:00:00Z',
            'active': true,
          },
        ],
      };
    } else if (path.startsWith('employees/') && method == 'PATCH') {
      final id = path.split('/')[1];
      final row = people.firstWhere((row) => row['id'] == id);
      row.addAll(body!);
      result = {...row, 'bank_account': 'SA00-TEST'};
    } else {
      result = {'ok': true};
    }
    return Uint8List.fromList(utf8.encode(jsonEncode(result)));
  }
}

Widget listApp(Api api) => MaterialApp(
  theme: appTheme(false, 'en'),
  home: Scaffold(
    body: RemoteList(
      api: api,
      path: 'employees',
      query: const {'role': 'employee'},
      loadAllPages: true,
      loadingPlaceholder: const Skeleton(rows: 2),
      builder: (c, row, reload) => Text('${row['name']}'),
    ),
  ),
);

void main() {
  late EmployeeApi api;
  setUp(() {
    api = EmployeeApi()..cacheOwner = 'admin';
  });
  tearDown(() => api.transport.close(force: true));

  testWidgets('first entry skeletons, then shows the complete set once', (
    tester,
  ) async {
    api.gate = Completer<void>();
    await tester.pumpWidget(listApp(api));
    await tester.pump();
    expect(find.byType(Skeleton), findsOneWidget);
    expect(find.text('Employee 01'), findsNothing);
    api.gate!.complete();
    api.gate = null;
    await tester.pumpAndSettle();
    expect(find.byType(Skeleton), findsNothing);
    expect(find.text('Employee 01'), findsOneWidget);
    // Both pages were fetched before anything was displayed.
    expect(api.calls, 2);
  });

  testWidgets('second entry with a fresh cache makes no request', (
    tester,
  ) async {
    await tester.pumpWidget(listApp(api));
    await tester.pumpAndSettle();
    expect(api.calls, 2);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(listApp(api));
    await tester.pump();
    expect(find.text('Employee 01'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(api.calls, 2);
  });

  testWidgets('saved cache shows instantly without a saved-data badge, refreshes behind', (
    tester,
  ) async {
    final disk = <String, dynamic>{};
    // Seed the disk cache the way a previous session left it: the
    // restored age is stale, so a background refresh must follow.
    final seed = EmployeeApi()..cacheOwner = 'admin';
    seed.writeCache = (owner, key, value) async => disk['$owner:$key'] = value;
    await seed.json('employees', query: {'role': 'employee', 'page': '1'});
    await seed.json('employees', query: {'role': 'employee', 'page': '2'});
    seed.transport.close(force: true);
    api.people[0] = {...api.people[0], 'name': 'Renamed Employee'};
    api.readCache = (owner, key) async => disk['$owner:$key'];
    api.writeCache = (owner, key, value) async => disk['$owner:$key'] = value;

    api.gate = Completer<void>();
    await tester.pumpWidget(listApp(api));
    await tester.pump();
    await tester.pump();
    expect(find.text('Employee 01'), findsOneWidget);
    expect(find.text('Showing saved data'), findsNothing);
    api.gate!.complete();
    api.gate = null;
    await tester.pumpAndSettle();
    expect(find.text('Renamed Employee'), findsOneWidget);
    expect(find.text('Showing saved data'), findsNothing);
    expect(api.calls, 2);
  });

  test('saved row updates the cached list locally, sensitive fields stay out', () async {
    await api.json('employees', query: {'role': 'employee', 'page': '1'});
    await api.json('employees', query: {'role': 'employee', 'page': '2'});
    final callsBefore = api.calls;
    api.updateCachedEmployeeRow({
      'id': 'e85',
      'name': 'Ziad Renamed',
      'role': 'employee',
      'bank_account': 'SA00-SECRET',
      'national_id': '1234567890',
    });
    expect(api.calls, callsBefore);
    final page1 = api.cached(
      'employees',
      query: {'role': 'employee', 'page': '1'},
    ) as List;
    final page2 = api.cached(
      'employees',
      query: {'role': 'employee', 'page': '2'},
    ) as List;
    final all = [...page1, ...page2];
    final renamed = all.firstWhere((row) => row['id'] == 'e85') as Map;
    expect(renamed['name'], 'Ziad Renamed');
    expect(renamed.containsKey('bank_account'), isFalse);
    expect(renamed.containsKey('national_id'), isFalse);
    // Detail keeps the sensitive fields in memory only.
    final detail = api.cached('employees/e85') as Map;
    expect(detail['bank_account'], 'SA00-SECRET');
    // A new employee is inserted in name order across the pages.
    api.updateCachedEmployeeRow({
      'id': 'e86',
      'name': 'Aardvark New',
      'role': 'employee',
      'active': true,
      'account_ready': true,
    });
    final firstPage = api.cached(
      'employees',
      query: {'role': 'employee', 'page': '1'},
    ) as List;
    expect((firstPage.first as Map)['name'], 'Aardvark New');
    expect(firstPage.length, 80);
    // Delete removes locally.
    api.updateCachedEmployeeRow({'id': 'e86'}, remove: true);
    final afterDelete = api.cached(
      'employees',
      query: {'role': 'employee', 'page': '1'},
    ) as List;
    expect(afterDelete.any((row) => row['id'] == 'e86'), isFalse);
    expect(api.calls, callsBefore);
  });

  test('employee detail is never persisted to the disk cache', () async {
    final disk = <String, dynamic>{};
    api.readCache = (owner, key) async => disk['$owner:$key'];
    api.writeCache = (owner, key, value) async => disk['$owner:$key'] = value;
    final detail = await api.json('employees/e1') as Map;
    expect(detail['bank_account'], 'SA00-TEST');
    expect(disk.keys.any((key) => key.contains('employees/e1')), isFalse);
    // Fresh in-memory detail: re-entry makes no request.
    final callsBefore = api.calls;
    await api.json('employees/e1');
    expect(api.calls, callsBefore);
    // Account switch drops it with the rest of the response cache.
    api.clearResponseCache();
    expect(api.cached('employees/e1'), isNull);
  });

  testWidgets('devices skeleton fills naturally and cache re-entry is instant', (
    tester,
  ) async {
    final session = Session(api, LocalStore(UnusedDatabase()));
    addTearDown(session.dispose);
    session.user = {'id': 'admin', 'role': 'admin', 'name': 'Manager'};
    Widget app() => MaterialApp(
      theme: appTheme(false, 'en'),
      home: Devices(session: session, employee: 'e1', name: 'Employee 01'),
    );
    api.gate = Completer<void>();
    await tester.pumpWidget(app());
    await tester.pump();
    // Four natural-height cards, not the old 180px cropped box.
    expect(find.byType(Skeleton), findsOneWidget);
    expect(tester.getSize(find.byType(Skeleton)).height, greaterThan(300));
    api.gate!.complete();
    api.gate = null;
    await tester.pumpAndSettle();
    expect(find.text('iPhone 17 Pro Max'), findsWidgets);
    final callsBefore = api.calls;
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(app());
    await tester.pump();
    expect(find.text('iPhone 17 Pro Max'), findsWidgets);
    await tester.pumpAndSettle();
    expect(api.calls, callsBefore);
  });

  test('devices cache strips the device ip before persisting', () async {
    final disk = <String, dynamic>{};
    api.readCache = (owner, key) async => disk['$owner:$key'];
    api.writeCache = (owner, key, value) async => disk['$owner:$key'] = value;
    final data = await api.json('employees/e1/devices') as Map;
    final device = (data['devices'] as List).single as Map;
    expect(device.containsKey('ip'), isFalse);
    expect(jsonEncode(disk), isNot(contains('203.0.113.7')));
  });

  testWidgets('editor opens instantly from cached detail', (tester) async {
    final session = Session(api, LocalStore(UnusedDatabase()));
    addTearDown(session.dispose);
    session.user = {'id': 'admin', 'role': 'admin', 'name': 'Manager'};
    await api.json('employees/e1');
    final callsBefore = api.calls;
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(false, 'en'),
        home: PersonEditor(
          session: session,
          person: api.people.first,
          reload: () {},
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(Skeleton), findsNothing);
    expect(find.text('SA00-TEST'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(api.calls, callsBefore);
  });
}
