import 'package:beyond_attendance/ui/common.dart';
import 'package:flutter/material.dart';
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
}
