import 'package:beyond_attendance/ui/vehicles.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final width in [320.0, 393.0, 430.0]) {
    for (final plate in ['123', '1234 أ', '8888 تتت', '12345 أ ب ت', '1234', 'أ ب ت']) {
      testWidgets('plate $plate at $width', (tester) async {
        tester.view.physicalSize = Size(width, 852);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(MaterialApp(
          home: Scaffold(body: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(children: [
              PlateBoxes(plate, large: true),
              Row(children: [
                const Expanded(child: Text('Very long vehicle name that must ellipsis', maxLines: 1, overflow: TextOverflow.ellipsis)),
                const SizedBox(width: 8),
                PlateBoxes(plate),
              ]),
            ]),
          )),
        ));
        expect(tester.takeException(), isNull);
        expect(tester.getSize(find.byType(PlateBoxes).first).height, 46);
        expect(tester.getSize(find.byType(PlateBoxes).last), const Size(150, 24));
      });
    }
  }
}
