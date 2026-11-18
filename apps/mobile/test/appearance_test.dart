import 'package:beyond_attendance/main.dart';
import 'package:beyond_attendance/ui/common.dart';
import 'package:beyond_attendance/ui/project_proximity.dart';
import 'package:geolocator/geolocator.dart';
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

  testWidgets('the person and diameter stay visible in a narrow map', (tester) async {
    final fix = Position(latitude:24,longitude:46,accuracy:4,altitude:0,altitudeAccuracy:0,
      heading:0,headingAccuracy:0,speed:0,speedAccuracy:0,timestamp:DateTime(2026));
    await tester.pumpWidget(MaterialApp(home:Center(child:SizedBox(width:280,height:210,
      child:ZoneMap(site:{'name':'North office','latitude':24.0005,'longitude':46.0005,'radius':75},
        fix:fix,showSiteLabel:true)))));
    await tester.pump();
    expect(find.text('Zone diameter 150 m'),findsOneWidget);
    final person=tester.getRect(find.byIcon(Icons.person_rounded));
    expect(person.overlaps(tester.getRect(find.text('North office'))),isFalse);
    expect(person.overlaps(tester.getRect(find.text('Zone diameter 150 m'))),isFalse);
    expect(tester.takeException(),isNull);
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
