import 'package:beyond_attendance/main.dart';
import 'package:beyond_attendance/ui/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app(Widget child, {String locale = 'ar'}) => MaterialApp(
  theme: appTheme(false, locale),
  locale: Locale(locale),
  supportedLocales: const [Locale('ar'), Locale('en')],
  localizationsDelegates: GlobalMaterialLocalizations.delegates,
  home: Scaffold(
    body: Padding(padding: const EdgeInsets.all(16), child: child),
  ),
);

void main() {
  testWidgets('short swipe reveals pin before delete, pin tap closes', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(393, 852);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var pinned = 0;
    var deleted = 0;
    var opened = 0;
    String? openId;
    await tester.pumpWidget(
      _app(
        StatefulBuilder(
          builder: (context, setState) => Column(
            children: [
              for (final id in ['1', '2'])
                SwipeDeleteRow(
                  key: ValueKey(id),
                  borderRadius: 15,
                  isOpen: openId == id,
                  onOpenChanged: (open) =>
                      setState(() => openId = open ? id : null),
                  deleteSemanticsLabel: 'Delete conversation',
                  secondaryAction: SwipeRowAction(
                    label: 'تثبيت',
                    icon: Icons.push_pin_outlined,
                    background: const Color(0xffe3ecfd),
                    foreground: const Color(0xff0759ea),
                    onTap: () => pinned++,
                  ),
                  onDelete: () async => deleted++,
                  builder: (context, revealed, close) => Material(
                    color: Colors.white,
                    child: InkWell(
                      onTap: () {
                        if (revealed) {
                          close();
                        } else {
                          opened++;
                        }
                      },
                      child: SizedBox(
                        height: 66,
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: Text('محادثة $id'),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Short swipe left-to-right in Arabic reveals both actions, pin
    // beside the row (right) and delete outside it (left).
    await tester.timedDrag(
      find.text('محادثة 1'),
      const Offset(120, 0),
      const Duration(milliseconds: 300),
    );
    await tester.pumpAndSettle();
    expect(find.text('تثبيت'), findsOneWidget);
    expect(find.text('حذف'), findsOneWidget);
    expect(
      tester.getCenter(find.text('تثبيت')).dx,
      greaterThan(tester.getCenter(find.text('حذف')).dx),
    );
    expect(deleted, 0);

    // Tapping the visible part of the open row closes it instead of
    // opening it (the title itself has slid off-screen in Arabic).
    await tester.tapAt(const Offset(320, 49));
    await tester.pumpAndSettle();
    expect(opened, 0);
    expect(find.text('تثبيت'), findsNothing);

    // Reopen and tap pin: it fires once and the row closes.
    await tester.timedDrag(
      find.text('محادثة 1'),
      const Offset(120, 0),
      const Duration(milliseconds: 300),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('تثبيت'));
    await tester.pumpAndSettle();
    expect(pinned, 1);
    expect(find.text('تثبيت'), findsNothing);
    expect(deleted, 0);
  });

  testWidgets('long swipe deletes, only one row open at a time', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(393, 852);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final rows = ['1', '2'];
    String? openId;
    await tester.pumpWidget(
      _app(
        StatefulBuilder(
          builder: (context, setState) => Column(
            children: [
              for (final id in rows)
                SwipeDeleteRow(
                  key: ValueKey(id),
                  isOpen: openId == id,
                  onOpenChanged: (open) =>
                      setState(() => openId = open ? id : null),
                  deleteSemanticsLabel: 'Delete conversation',
                  secondaryAction: SwipeRowAction(
                    label: 'تثبيت',
                    icon: Icons.push_pin_outlined,
                    background: const Color(0xffe3ecfd),
                    foreground: const Color(0xff0759ea),
                    onTap: () {},
                  ),
                  onDelete: () async => setState(() => rows.remove(id)),
                  builder: (context, revealed, close) => Material(
                    color: Colors.white,
                    child: SizedBox(
                      height: 66,
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Text('محادثة $id'),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Opening the second row closes the first.
    await tester.timedDrag(
      find.text('محادثة 1'),
      const Offset(120, 0),
      const Duration(milliseconds: 300),
    );
    await tester.pumpAndSettle();
    expect(find.text('تثبيت'), findsOneWidget);
    await tester.timedDrag(
      find.text('محادثة 2'),
      const Offset(120, 0),
      const Duration(milliseconds: 300),
    );
    await tester.pumpAndSettle();
    expect(find.text('تثبيت'), findsOneWidget);

    // Long swipe past the threshold deletes on release, two stages.
    await tester.timedDragFrom(
      const Offset(320, 115),
      const Offset(260, 0),
      const Duration(milliseconds: 400),
    );
    await tester.pumpAndSettle();
    expect(find.text('محادثة 2'), findsNothing);
    expect(find.text('محادثة 1'), findsOneWidget);
  });

  testWidgets('english swipe mirrors: pin beside row, delete outside', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(393, 852);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var open = false;
    await tester.pumpWidget(
      _app(
        locale: 'en',
        StatefulBuilder(
          builder: (context, setState) => SwipeDeleteRow(
            isOpen: open,
            onOpenChanged: (value) => setState(() => open = value),
            deleteSemanticsLabel: 'Delete conversation',
            secondaryAction: const SwipeRowAction(
              label: 'Pin',
              icon: Icons.push_pin_outlined,
              background: Color(0xffe3ecfd),
              foreground: Color(0xff0759ea),
              onTap: _noop,
            ),
            onDelete: () async {},
            builder: (context, revealed, close) => const Material(
              color: Colors.white,
              child: SizedBox(
                height: 66,
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text('Chat 1'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.timedDrag(
      find.text('Chat 1'),
      const Offset(-120, 0),
      const Duration(milliseconds: 300),
    );
    await tester.pumpAndSettle();
    expect(find.text('Pin'), findsOneWidget);
    expect(find.text('Delete'), findsOneWidget);
    expect(
      tester.getCenter(find.text('Pin')).dx,
      lessThan(tester.getCenter(find.text('Delete')).dx),
    );
  });
}

void _noop() {}
