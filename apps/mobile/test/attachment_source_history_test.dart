import 'package:beyond_attendance/data/api.dart';
import 'package:beyond_attendance/data/local_store.dart';
import 'package:beyond_attendance/data/session.dart';
import 'package:beyond_attendance/ui/attachment_source.dart';
import 'package:beyond_attendance/ui/vehicles.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';

class _UnusedDatabase implements Database {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _EventsApi extends Api {
  _EventsApi() : super(apiOrigin);

  @override
  Future<dynamic> json(
    String path, {
    String method = 'GET',
    Json? body,
    Map<String, String>? query,
  }) async {
    return [
      {
        'id': 'event-1',
        'kind': 'edit',
        'status': 'done',
        'created_at': '2026-12-28T11:44:00Z',
        'actor_name': 'Mohamed',
        'details': {
          'from': {'color': 'White', 'plate': 'ABC1234'},
          'to': {'color': 'Black', 'plate': 'ABC1234'},
        },
        'files': <String>[],
        'response': null,
      },
      {
        'id': 'event-2',
        'kind': 'assignment',
        'status': 'done',
        'created_at': '2026-12-28T11:40:00Z',
        'actor_name': 'Mohamed',
        'from_name': null,
        'to_name': 'Ahmed',
        'details': {'from': null, 'to': 'user-2'},
        'files': <String>[],
        'response': null,
      },
    ];
  }
}

Widget _app(Widget home, {bool arabic = true, bool dark = false}) =>
    MaterialApp(
      locale: Locale(arabic ? 'ar' : 'en'),
      theme: ThemeData(brightness: dark ? Brightness.dark : Brightness.light),
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('ar'), Locale('en')],
      home: Scaffold(body: home),
    );

void main() {
  group('attachment sources', () {
    test('images offer camera, gallery and files', () {
      expect(attachmentSources(['jpg', 'png']), [
        AttachmentSource.camera,
        AttachmentSource.gallery,
        AttachmentSource.files,
      ]);
      expect(attachmentSources(['pdf', 'jpg']), [
        AttachmentSource.camera,
        AttachmentSource.gallery,
        AttachmentSource.files,
      ]);
    });

    test('documents only offer files', () {
      expect(attachmentSources(['pdf', 'doc', 'docx']), [
        AttachmentSource.files,
      ]);
    });

    testWidgets(
      'sheet shows camera/gallery/files in Arabic dark and returns the tap',
      (tester) async {
        AttachmentSource? picked;
        await tester.pumpWidget(
          _app(
            Builder(
              builder: (c) => TextButton(
                onPressed: () async =>
                    picked = await showAttachmentSourceSheet(c, ['jpg']),
                child: const Text('open'),
              ),
            ),
            dark: true,
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        expect(find.text('الكاميرا'), findsOneWidget);
        expect(find.text('الاستوديو'), findsOneWidget);
        expect(find.text('الملفات'), findsOneWidget);
        await tester.tap(find.text('الكاميرا'));
        await tester.pumpAndSettle();
        expect(picked, AttachmentSource.camera);
      },
    );

    testWidgets('sheet shows Camera/Gallery/Files in English', (tester) async {
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (c) => TextButton(
              onPressed: () => showAttachmentSourceSheet(c, ['pdf', 'png']),
              child: const Text('open'),
            ),
          ),
          arabic: false,
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('Camera'), findsOneWidget);
      expect(find.text('Gallery'), findsOneWidget);
      expect(find.text('Files'), findsOneWidget);
    });
  });

  group('vehicle history records expand', () {
    late _EventsApi api;
    late Session session;

    setUp(() {
      api = _EventsApi();
      session = Session(api, LocalStore(_UnusedDatabase()));
      session.user = {'id': 'owner-1', 'role': 'owner', 'name': 'Mohamed'};
    });

    tearDown(() {
      session.dispose();
      api.transport.close(force: true);
    });

    testWidgets(
      'tapping a record opens its real details and tapping again folds it',
      (tester) async {
        setVehiclesArabic(true);
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 1200);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          _app(
            VehicleDetail(
              session: session,
              initial: const {
                'id': 'car-1',
                'make': 'Mitsubishi',
                'model': '2006',
                'plate': 'AAH5396',
                'state': 'unknown',
                'km': 0,
                'oil_km': null,
                'oil_interval': 5000,
              },
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('السجل'));
        await tester.pumpAndSettle();

        // Collapsed: no detail rows yet.
        expect(find.text('بواسطة'), findsNothing);
        expect(find.textContaining('قبل:'), findsNothing);

        await tester.tap(find.text('تعديل بيانات السيارة'));
        await tester.pumpAndSettle();
        expect(find.text('بواسطة'), findsOneWidget);
        expect(find.text('Mohamed'), findsOneWidget);
        expect(find.textContaining('قبل: White'), findsOneWidget);
        expect(find.textContaining('بعد: Black'), findsOneWidget);

        await tester.tap(find.text('تعديل بيانات السيارة'));
        await tester.pumpAndSettle();
        expect(find.text('بواسطة'), findsNothing);

        await tester.tap(find.text('إسناد السيارة'));
        await tester.pumpAndSettle();
        expect(find.text('Ahmed'), findsOneWidget);
        expect(find.text('بدون إسناد'), findsWidgets);
      },
    );
  });
}
