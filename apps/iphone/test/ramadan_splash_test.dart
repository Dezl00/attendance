import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:beyond_attendance/ramadan.dart';

void main() {
  testWidgets('finishes at 2.5s when ready', (tester) async {
    var finished = false;
    await tester.pumpWidget(MaterialApp(
        home: RamadanSplashScreen(
            ready: true, onFinished: () => finished = true)));
    await tester.pump(const Duration(milliseconds: 2400));
    expect(finished, isFalse);
    await tester.pump(const Duration(milliseconds: 200));
    expect(finished, isTrue);
  });
  testWidgets('waits for ready after animation', (tester) async {
    var finished = false;
    Widget app(bool ready) => MaterialApp(
        home: RamadanSplashScreen(
            ready: ready, onFinished: () => finished = true));
    await tester.pumpWidget(app(false));
    await tester.pump(const Duration(seconds: 4));
    expect(finished, isFalse);
    await tester.pumpWidget(app(true));
    await tester.pump();
    expect(finished, isTrue);
  });
}
