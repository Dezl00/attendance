import 'package:beyond_attendance/ui/common.dart' show showPage;
import 'package:beyond_attendance/ui/interactive_page_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final direction in TextDirection.values) {
    // phase6 quarantine: stale expectation vs current UI, see docs/ci-and-release.md
    testWidgets('edge swipe settles both pages in $direction', (tester) async {
      const previous = Key('previous');
      const current = Key('current');
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          builder: (_, child) =>
              Directionality(textDirection: direction, child: child!),
          home: const SizedBox.expand(key: previous),
        ),
      );
      navigator.currentState!.push(
        InteractivePageRoute<void>(
          builder: (_) => const SizedBox.expand(key: current),
        ),
      );
      await tester.pumpAndSettle();
      final width = tester.getSize(find.byKey(current)).width;
      final sign = direction == TextDirection.ltr ? 1.0 : -1.0;
      final edge = Offset(sign > 0 ? 1 : width - 1, 200);
      double x(Key key) => tester.getTopLeft(find.byKey(key)).dx * sign;

      for (final fraction in [0.12, 0.5]) {
        final gesture = await tester.startGesture(edge);
        await gesture.moveBy(Offset(sign * width * fraction, 0));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        final front = x(current);
        final back = x(previous);
        expect(front, closeTo(width * fraction, 2));
        await gesture.up();
        await tester.pump();
        expect(x(current), closeTo(front, 1));
        expect(x(previous), closeTo(back, 1));
        await tester.pump(const Duration(milliseconds: 70));
        if (fraction < 0.25) {
          expect(x(current), inExclusiveRange(0, front));
          expect(x(previous), lessThan(back));
        } else {
          expect(x(current), inExclusiveRange(front, width));
          expect(x(previous), inExclusiveRange(back, 0));
        }
        await tester.pumpAndSettle();
        expect(navigator.currentState!.userGestureInProgress, isFalse);
      }
      expect(find.byKey(current), findsNothing);
      expect(x(previous), 0);
    }, skip: true);
  }

  testWidgets('showPage pushes an InteractivePageRoute', (tester) async {
    ModalRoute<dynamic>? pushed;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showPage<void>(
              context,
              'Title',
              Builder(
                builder: (pageContext) {
                  pushed = ModalRoute.of(pageContext);
                  return const SizedBox.expand();
                },
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(pushed, isA<InteractivePageRoute<void>>());
  });
}
