import 'package:beyond_attendance/data/api.dart';
import 'package:beyond_attendance/data/local_store.dart';
import 'package:beyond_attendance/data/session.dart';
import 'package:beyond_attendance/ui/vehicles.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';

class _UnusedDatabase implements Database {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _VehiclesApi extends Api {
  _VehiclesApi() : super(apiOrigin);

  @override
  Future<dynamic> refresh(String path, {Map<String, String>? query}) async {
    return {
      'rows': [
        {
          'id': 'car-1',
          'make': 'Toyota',
          'model': 'Hilux',
          'plate': 'ABC1234',
          'assignee_name': 'Hidden Assignee',
          'state': 'ok',
          'km': 12000,
          'oil_km': 10000,
          'oil_interval': 5000,
        },
        {
          'id': 'car-2',
          'make': 'Nissan',
          'model': 'Patrol',
          'plate': 'XYZ9876',
          'assignee_name': 'Hidden Assignee',
          'state': 'near',
          'km': 30000,
          'oil_km': 28000,
          'oil_interval': 5000,
        },
      ],
      'counts': {'ok': 1, 'near': 1, 'late': 0},
      'archived_count': 0,
      'more': false,
    };
  }
}

void main() {
  late _VehiclesApi api;
  late Session session;

  setUp(() {
    api = _VehiclesApi();
    session = Session(api, LocalStore(_UnusedDatabase()));
  });

  tearDown(() {
    session.dispose();
    api.transport.close(force: true);
  });

  Future<void> render(
    WidgetTester tester, {
    required Json user,
    required bool arabic,
    bool dark = false,
  }) async {
    session.user = user;
    setVehiclesArabic(arabic);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        locale: Locale(arabic ? 'ar' : 'en'),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: dark ? ThemeData.dark(useMaterial3: true) : ThemeData(useMaterial3: true),
        home: Scaffold(body: Vehicles(session: session)),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  testWidgets('employee vehicle list hides assignee in Arabic dark mode',
      (tester) async {
    await render(
      tester,
      user: {'id': 'employee', 'role': 'employee', 'name': 'Employee'},
      arabic: true,
      dark: true,
    );

    expect(find.text('Hidden Assignee'), findsNothing);
    expect(find.byIcon(Icons.person_outline), findsNothing);
    expect(find.text('سليم'), findsOneWidget);
    expect(find.text('قرب'), findsOneWidget);
    expect(find.byIcon(Icons.expand_more), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('vehicles-scope admin still sees assignee in English',
      (tester) async {
    await render(
      tester,
      user: {
        'id': 'admin',
        'role': 'admin',
        'name': 'Admin',
        'admin_permissions': ['vehicles'],
      },
      arabic: false,
    );

    expect(find.text('Hidden Assignee'), findsNWidgets(2));
    expect(find.byIcon(Icons.person_outline), findsNWidgets(2));
    // Stat card label plus the first vehicle's status pill.
    expect(find.text('OK'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('admin without vehicles scope gets employee assignee hiding',
      (tester) async {
    await render(
      tester,
      user: {
        'id': 'admin',
        'role': 'admin',
        'name': 'Admin',
        'admin_permissions': <String>[],
      },
      arabic: false,
    );

    expect(find.text('Hidden Assignee'), findsNothing);
    expect(find.byIcon(Icons.person_outline), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
