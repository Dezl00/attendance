import 'package:beyond_attendance/ui/vehicles.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('plate confirm boxes: typed groups, refusal, exact match',
      (tester) async {
    String value = '';
    bool matches = false;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: PlateConfirmInput(
            plate: 'ABC1234',
            onChanged: (v, m) {
              value = v;
              matches = m;
            },
          ),
        ),
      ),
    ));
    final fields = find.byType(TextField);
    // 3 letter boxes + 4 digit boxes, all empty.
    expect(fields, findsNWidgets(7));
    // A digit in a letter box is refused.
    await tester.enterText(fields.at(0), '5');
    await tester.pump();
    expect(tester.widget<TextField>(fields.at(0)).controller!.text, '');
    expect(matches, isFalse);
    // Letters then digits, each in its own kind of box.
    await tester.enterText(fields.at(0), 'A');
    await tester.enterText(fields.at(1), 'B');
    await tester.enterText(fields.at(2), 'C');
    // A letter in a digit box is refused.
    await tester.enterText(fields.at(3), 'X');
    await tester.pump();
    expect(tester.widget<TextField>(fields.at(3)).controller!.text, '');
    await tester.enterText(fields.at(3), '1');
    await tester.enterText(fields.at(4), '2');
    await tester.enterText(fields.at(5), '3');
    await tester.pump();
    expect(matches, isFalse);
    await tester.enterText(fields.at(6), '4');
    await tester.pump();
    expect(value, 'ABC1234');
    expect(matches, isTrue);
  });

  testWidgets('plate confirm boxes count follows the actual plate',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: PlateConfirmInput(plate: 'AB12', onChanged: (_, __) {}),
      ),
    ));
    expect(find.byType(TextField), findsNWidgets(4));
  });
}
