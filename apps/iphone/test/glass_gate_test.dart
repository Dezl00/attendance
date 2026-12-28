import 'package:beyond_attendance/ui/common.dart';
import 'package:flutter/cupertino.dart' show CupertinoSwitch;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:native_glass_navbar/native_glass_navbar.dart';

void main() {
  testWidgets('GlassScope hides native glass on covered pages',
      (tester) async {
    bool? firstVisible;
    bool? firstVisibleAfterPush;
    late BuildContext firstContext;
    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [GlassScope.observer],
        home: GlassScope(
          child: Builder(
            builder: (context) {
              firstContext = context;
              firstVisible = GlassScope.visible(context);
              return Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const Scaffold(body: Text('second')),
                      ),
                    ),
                    child: const Text('open'),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(firstVisible, isTrue);

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    firstVisibleAfterPush = GlassScope.visible(firstContext);
    expect(firstVisibleAfterPush, isFalse,
        reason: 'covered page must swap native glass for the twin');

    Navigator.of(firstContext).pop();
    await tester.pumpAndSettle();
    expect(GlassScope.visible(firstContext), isTrue);
  });

  testWidgets('LiquidStatusTabs pill animates through every tab',
      (tester) async {
    var selected = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Directionality(
            textDirection: TextDirection.rtl,
            child: StatefulBuilder(
            builder: (context, setState) => LiquidStatusTabs(
              key: const ValueKey('liquid-status-tabs'),
              labels: const ['الكل', 'قيد المراجعة', 'معتمد', 'مرفوض'],
              selected: selected,
              onChanged: (i) => setState(() => selected = i),
            ),
            ),
          ),
        ),
      ),
    );
    double pillLeft() {
      final boxes = find.descendant(
        of: find.byType(LiquidStatusTabs),
        matching: find.byType(DecoratedBox),
      );
      for (final element in boxes.evaluate()) {
        final box = element.widget as DecoratedBox;
        final decoration = box.decoration;
        if (decoration is BoxDecoration &&
            decoration.color == const Color(0xff0759ea)) {
          return tester.getTopLeft(find.byWidget(box)).dx;
        }
      }
      fail('blue pill not found');
    }

    final starts = <double>[pillLeft()];
    for (final label in ['قيد المراجعة', 'معتمد', 'مرفوض', 'الكل']) {
      await tester.tap(find.text(label));
      await tester.pump(const Duration(milliseconds: 120));
      final mid = pillLeft();
      await tester.pumpAndSettle();
      final end = pillLeft();
      expect(mid, isNot(closeTo(end, 0.5)),
          reason: 'pill must still be moving toward $label at 120ms');
      starts.add(end);
    }
    // RTL: later tabs sit further left, and returning restores start.
    expect(starts[1], lessThan(starts[0]));
    expect(starts[2], lessThan(starts[1]));
    expect(starts[3], lessThan(starts[2]));
    expect(starts[4], closeTo(starts[0], 0.5));
  });

  testWidgets('GlassSwitch reserves 68x48 centered in RTL and LTR',
      (tester) async {
    for (final direction in TextDirection.values) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Directionality(
              textDirection: direction,
              child: Center(
                child: GlassSwitch(
                  value: true,
                  semanticLabel: 'switch',
                  onChanged: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      // The reserved box is the Beyond Track 68x48, wide enough for
      // the iOS 26 switch's intrinsic size so neither rounded end is
      // clipped into a straight edge (build 72 reserved only 51).
      expect(GlassSwitch.reservedSize, const Size(68, 48));
      expect(tester.getSize(find.byType(GlassSwitch)),
          GlassSwitch.reservedSize,
          reason: 'reserved size in $direction');
      // The non-iOS Flutter twin uses the same box and sits
      // centered in it, matching the native switch alignment. On
      // iOS this twin never appears (see the native test below).
      final twin = find.byType(CupertinoSwitch);
      expect(twin, findsOneWidget);
      expect(tester.getSize(twin), GlassSwitch.reservedSize);
      expect(tester.getCenter(twin),
          tester.getCenter(find.byType(GlassSwitch)),
          reason: 'twin centered in $direction');
    }
  });

  testWidgets(
      'iOS GlassSwitch stays native under sheet, dialog and pushed page',
      (tester) async {
    // Platform only, like Beyond Track's current switch: on iOS the
    // native UISwitch platform view must stay mounted at 68x48
    // before, during and after any covering route. The old
    // visibility gate swapped in a 51x31 CupertinoSwitch under a
    // sheet/menu/page, so the switch visibly shrank and grew back.
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    // No real UIKit in tests: accept platform-view creation calls.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('flutter/platform_views'),
      (call) async => null,
    );
    addTearDown(() => TestDefaultBinaryMessengerBinding
        .instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('flutter/platform_views'), null));

    void expectNative(String stage) {
      expect(find.byType(UiKitView, skipOffstage: false), findsOneWidget,
          reason: 'native platform view present $stage');
      expect(
          find.byType(CupertinoSwitch, skipOffstage: false), findsNothing,
          reason: 'no Flutter twin on iOS $stage');
      expect(
          tester.getSize(find.byType(GlassSwitch, skipOffstage: false)),
          GlassSwitch.reservedSize,
          reason: 'reserved 68x48 $stage');
      expect(GlassSwitch.reservedSize, const Size(68, 48));
    }

    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [GlassScope.observer],
        home: GlassScope(
          child: Scaffold(
            body: Builder(
              builder: (context) => Column(
                children: [
                  GlassSwitch(
                    value: true,
                    semanticLabel: 'Quick sign-in',
                    onChanged: (_) {},
                  ),
                  ElevatedButton(
                    onPressed: () => showModalBottomSheet<void>(
                      context: context,
                      isScrollControlled: true,
                      builder: (_) => const SizedBox(
                        height: 700,
                        child: Center(child: Text('long sheet')),
                      ),
                    ),
                    child: const Text('open sheet'),
                  ),
                  ElevatedButton(
                    onPressed: () => showDialog<void>(
                      context: context,
                      builder: (_) =>
                          const AlertDialog(content: Text('dialog')),
                    ),
                    child: const Text('open dialog'),
                  ),
                  ElevatedButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            const Scaffold(body: Text('pushed page')),
                      ),
                    ),
                    child: const Text('push page'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expectNative('before any cover');

    // 1) Long bottom sheet over the switch (language picker case).
    await tester.tap(find.text('open sheet'));
    await tester.pumpAndSettle();
    expect(find.text('long sheet'), findsOneWidget);
    expectNative('under the long sheet');
    Navigator.of(tester.element(find.text('long sheet'))).pop();
    await tester.pumpAndSettle();
    expectNative('after the sheet closes');

    // 2) Dialog over the switch.
    await tester.tap(find.text('open dialog'));
    await tester.pumpAndSettle();
    expect(find.text('dialog'), findsOneWidget);
    expectNative('under the dialog');
    Navigator.of(tester.element(find.text('dialog'))).pop();
    await tester.pumpAndSettle();
    expectNative('after the dialog closes');

    // 3) Page pushed over the switch.
    await tester.tap(find.text('push page'));
    await tester.pumpAndSettle();
    expect(find.text('pushed page'), findsOneWidget);
    expectNative('under the pushed page');
    Navigator.of(tester.element(find.text('pushed page'))).pop();
    await tester.pumpAndSettle();
    expectNative('after returning from the pushed page');
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('SoftActionButton uses the theme font at 13 w600',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(fontFamily: 'IBM Plex Sans Arabic'),
        home: Scaffold(
          body: Column(
            children: [
              SoftActionButton(
                  label: 'اعتماد', approve: true, onPressed: () {}),
              SoftActionButton(
                  label: 'رفض', approve: false, onPressed: () {}),
              SoftActionButton(label: 'عرض المرفق', onPressed: () {}),
              SoftActionButton(label: 'تحميل', onPressed: () {}),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    final buttons = find.byType(FilledButton);
    expect(buttons, findsNWidgets(4));
    for (final element in buttons.evaluate()) {
      final button = element.widget as FilledButton;
      final style = button.style!.textStyle!.resolve({});
      // Explicit family: a bare TextStyle(fontSize: 13) dropped the
      // IBM Plex family and these buttons fell back to system font.
      expect(style!.fontFamily, 'IBM Plex Sans Arabic');
      expect(style.fontSize, 13);
      expect(style.fontWeight, FontWeight.w600);
    }
  });

  testWidgets(
      'employee corrections: pill animates to pending even when empty',
      (tester) async {
    var selected = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Directionality(
            textDirection: TextDirection.rtl,
            child: StatefulBuilder(
              builder: (context, setState) => Pane.builder(
                // Pending filter empties the employee list: this used
                // to swap the scroll-view type, destroy the tabs
                // state, and the pill jumped with no liquid motion.
                emptyTitle: selected == 1 ? 'لا توجد طلبات تصحيح' : null,
                itemCount: selected == 1 ? 1 : 3,
                itemBuilder: (context, index) => index == 0
                    ? LiquidStatusTabs(
                        key: const ValueKey('liquid-status-tabs'),
                        labels: const [
                          'الكل',
                          'قيد المراجعة',
                          'معتمد',
                          'مرفوض'
                        ],
                        selected: selected,
                        onChanged: (i) => setState(() => selected = i),
                      )
                    : Text('طلب $index'),
              ),
            ),
          ),
        ),
      ),
    );
    double pillLeft() {
      final boxes = find.descendant(
        of: find.byType(LiquidStatusTabs),
        matching: find.byType(DecoratedBox),
      );
      for (final element in boxes.evaluate()) {
        final box = element.widget as DecoratedBox;
        final decoration = box.decoration;
        if (decoration is BoxDecoration &&
            decoration.color == const Color(0xff0759ea)) {
          return tester.getTopLeft(find.byWidget(box)).dx;
        }
      }
      fail('blue pill not found');
    }

    final start = pillLeft();
    await tester.tap(find.text('قيد المراجعة'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    final mid = pillLeft();
    // Label stays readable mid-move: already turning white with the
    // pill coverage instead of sitting grey on blue.
    final label = tester.widget<Text>(find.text('قيد المراجعة'));
    expect(label.style!.color, isNot(const Color(0xff475467)));
    await tester.pumpAndSettle();
    final end = pillLeft();
    expect(mid, isNot(closeTo(start, 0.5)),
        reason: 'pill must have left «الكل» by 120ms');
    expect(mid, isNot(closeTo(end, 0.5)),
        reason: 'pill must still be moving toward «قيد المراجعة» at 120ms, '
            'not jumped there when the list emptied');
    // And back: approved repopulates the list, pill still animates.
    await tester.tap(find.text('معتمد'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    final midBack = pillLeft();
    await tester.pumpAndSettle();
    expect(midBack, isNot(closeTo(pillLeft(), 0.5)),
        reason: 'pill must animate back out of the empty pending tab');
  });
}
