import 'package:beyond_attendance/main.dart';
import 'package:beyond_attendance/ui/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('account accents stay the same as the app surfaces switch theme', () {
    final light = appTheme(false, 'ar').colorScheme;
    final dark = appTheme(true, 'ar').colorScheme;
    expect(dark.primary, light.primary);
    expect(dark.error, light.error);
    expect(dark.surface, isNot(light.surface));
  });

  testWidgets('a second location error replaces the first for three seconds', (tester) async {
    late BuildContext context;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (c) {
      context = c;
      return const SizedBox();
    }))));
    notify(context, 'Poor accuracy');
    await tester.pump();
    expect(tester.getCenter(find.text('Poor accuracy')).dy, lessThan(90));
    await tester.pump(const Duration(seconds: 2));
    notify(context, 'Outside project');
    await tester.pump();
    expect(find.text('Poor accuracy'), findsNothing);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Outside project'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(find.text('Outside project'), findsNothing);
  });
}
