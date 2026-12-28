import 'dart:convert';

import 'package:beyond_attendance/main.dart';
import 'package:beyond_attendance/ui/common.dart';
import 'package:beyond_attendance/ui/employee.dart';
import 'package:beyond_attendance/ui/leave_notifications.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app(Widget child, {bool dark = false, String locale = 'ar'}) =>
    MaterialApp(
      theme: appTheme(dark, locale),
      locale: Locale(locale),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: Scaffold(
        body: Padding(padding: const EdgeInsets.all(16), child: child),
      ),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('liquid tabs: tap selects, pill settles, no splash', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(393, 852);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var selected = 0;
    await tester.pumpWidget(
      _app(
        StatefulBuilder(
          builder: (context, setState) => LiquidStatusTabs(
            labels: const ['الكل', 'قيد المراجعة', 'معتمد', 'مرفوض'],
            selected: selected,
            onChanged: (i) => setState(() => selected = i),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(LiquidStatusTabs)).height, 52);
    await tester.tap(find.text('معتمد'));
    await tester.pump(const Duration(milliseconds: 120));
    expect(selected, 2);
    await tester.pumpAndSettle();
    final ink = tester.widgetList<InkWell>(find.byType(InkWell)).first;
    expect(ink.splashFactory, NoSplash.splashFactory);
    expect(ink.highlightColor, Colors.transparent);
    // English + dark renders without overflow at a narrow width.
    tester.view.physicalSize = const Size(320, 700);
    await tester.pumpWidget(
      _app(
        const LiquidStatusTabs(
          labels: ['All', 'Pending', 'Approved', 'Rejected'],
          selected: 1,
          onChanged: _ignore,
        ),
        dark: true,
        locale: 'en',
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('correction and leave cards match design content', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(393, 852);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      _app(
        ListView(
          children: [
            const CorrectionCard(
              row: {
                'work_day': '2026-12-27',
                'requested_in': '2026-12-27T06:30:00Z',
                'requested_out': '2026-12-27T15:30:00Z',
                'reason': 'pf',
                'status': 'approved',
                'response': 'Approved',
              },
              name: 'SAMPLE EMPLOYEE ONE',
            ),
            const LeaveCard(
              row: {
                'kind': 'sick',
                'start_day': '2026-12-20',
                'end_day': '2026-12-20',
                'reason': 'نص تجريبي',
                'response': 'تم',
                'status': 'approved',
              },
              name: 'اسم موظف تجريبي أول',
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('الأحد'), findsOneWidget);
    expect(find.text('9:30\u00A0ص'), findsOneWidget);
    expect(find.text('6:30\u00A0م'), findsOneWidget);
    expect(find.text('إجازة مرضية'), findsWidgets);
    expect(find.byType(SoftStatusBadge), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  test('animated bot asset decodes to the exact webp bytes', () async {
    final encoded = await rootBundle.loadString(
      'assets/brand/beyond-bot-3d-256.webp.b64',
    );
    final bytes = base64Decode(encoded.replaceAll(RegExp(r'\s'), ''));
    expect(bytes.length, 647758);
    expect(String.fromCharCodes(bytes.sublist(0, 4)), 'RIFF');
    expect(String.fromCharCodes(bytes.sublist(8, 12)), 'WEBP');
  });
}

void _ignore(int _) {}
