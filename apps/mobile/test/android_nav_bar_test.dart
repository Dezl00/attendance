import 'package:beyond_attendance/main.dart';
import 'package:flutter/material.dart';
import 'package:native_glass_navbar/native_glass_navbar.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const labels = ['Attendance', 'History', 'Reports', 'Vehicles', 'Account'];
  const icons = <(IconData, IconData)>[
    (Icons.watch_later_outlined, Icons.watch_later),
    (Icons.restore_page_outlined, Icons.restore_page),
    (Icons.description_outlined, Icons.description),
    (Icons.directions_car_outlined, Icons.directions_car),
    (Icons.person_outline, Icons.person),
  ];

  Future<void> pumpBar(
    WidgetTester tester, {
    required bool dark,
    required String locale,
    int selected = 4,
    ValueChanged<int>? onSelect,
    double bottomInset = 0,
    List<String>? barLabels,
    List<(IconData, IconData)>? barIcons,
  }) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = FakeViewPadding(bottom: bottomInset);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(dark, locale),
        home: Directionality(
          textDirection: locale == 'ar' ? TextDirection.rtl : TextDirection.ltr,
          child: Scaffold(
            body: const SizedBox.expand(),
            bottomNavigationBar: AndroidFallbackNavBar(
              labels: barLabels ?? labels,
              icons: barIcons ?? icons,
              selectedIndex: selected,
              onDestinationSelected: onSelect ?? (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  for (final dark in [false, true]) {
    for (final locale in ['ar', 'en']) {
      testWidgets(
        'approved metrics hold (${dark ? 'dark' : 'light'}, $locale)',
        (tester) async {
          await pumpBar(tester, dark: dark, locale: locale);

          final bar = find.byType(NavigationBar);
          expect(tester.widget<NavigationBar>(bar).height, 64);
          expect(
            tester.widget<NavigationBar>(bar).indicatorColor,
            Colors.transparent,
          );
          // 8 horizontal margin on a 360-wide screen, 4 bottom margin,
          // and the bar itself is exactly the designed 64 high.
          expect(tester.getSize(bar).width, 360 - 16);
          expect(tester.getSize(bar).height, 64);
          expect(800 - tester.getBottomLeft(bar).dy, 4);

          final capsule = find.byKey(const ValueKey('android-nav-indicator'));
          expect(capsule, findsOneWidget);
          expect(tester.getSize(capsule), const Size(48, 30));
          final decoration =
              tester.widget<Container>(capsule).decoration! as BoxDecoration;
          expect(
            decoration.color,
            dark ? const Color(0xff2b4a7a) : const Color(0xffe3efff),
          );
          expect((decoration.borderRadius! as BorderRadius).topLeft.x, 15);

          final selectedLabel = tester.widget<Text>(find.text('Account'));
          expect(selectedLabel.style!.fontSize, 11);
          expect(selectedLabel.style!.fontWeight, FontWeight.bold);
          expect(
            selectedLabel.style!.color,
            dark ? Colors.white : const Color(0xff0759ea),
          );
          final unselectedLabel = tester.widget<Text>(find.text('Attendance'));
          expect(unselectedLabel.style!.fontSize, 11);
          expect(unselectedLabel.style!.fontWeight, FontWeight.normal);

          final surface = tester.widget<GlassSurface>(
            find.byType(GlassSurface),
          );
          expect(surface.cornerRadius, 32);
          expect(surface.tintColor, dark ? const Color(0xff1e2a3c) : null);

          final selectedIcon = tester.widget<Icon>(
            find.descendant(of: capsule, matching: find.byType(Icon)),
          );
          expect(selectedIcon.size, 24);
        },
      );
    }
  }


  // With a 48 system bottom inset (3-button navigation) the inset is
  // counted once, outside the bar: the bar stays 64 high with its
  // content centred, sitting 4 above the system buttons. Before the
  // fix Material added the inset inside the bar too, making it
  // 64 + 48 = 112 high with empty space under the labels.
  for (final dark in [false, true]) {
    for (final locale in ['ar', 'en']) {
      for (final admin in [false, true]) {
        testWidgets(
          'system inset counted once (${dark ? 'dark' : 'light'}, $locale, '
          '${admin ? 'admin' : 'employee'})',
          (tester) async {
            const adminLabels = [
              'Attendance',
              'Administration',
              'Employees',
              'More',
              'Account',
            ];
            const adminIcons = <(IconData, IconData)>[
              (Icons.watch_later_outlined, Icons.watch_later),
              (Icons.admin_panel_settings_outlined,
                  Icons.admin_panel_settings),
              (Icons.group_outlined, Icons.group),
              (Icons.pending_outlined, Icons.pending),
              (Icons.person_outline, Icons.person),
            ];
            await pumpBar(
              tester,
              dark: dark,
              locale: locale,
              bottomInset: 48,
              barLabels: admin ? adminLabels : labels,
              barIcons: admin ? adminIcons : icons,
            );
            final bar = find.byType(NavigationBar);
            expect(tester.getSize(bar).height, 64);
            // 4 margin above the 48 system inset.
            expect(800 - tester.getBottomLeft(bar).dy, 52);
            // Content is centred in the 64 bar, not stuck to the top:
            // the selected label sits in the lower half but well above
            // the bar's bottom edge.
            final labelCentre = tester.getCenter(find.text('Account'));
            final barRect = tester.getRect(bar);
            expect(labelCentre.dy, greaterThan(barRect.center.dy));
            expect(barRect.bottom - labelCentre.dy, lessThan(20));
          },
        );
      }
    }
  }

  testWidgets('tapping a destination still selects it', (tester) async {
    int? tapped;
    await pumpBar(
      tester,
      dark: false,
      locale: 'en',
      onSelect: (i) => tapped = i,
    );
    await tester.tap(find.text('Reports'));
    expect(tapped, 2);
  });

  test('approved constants stay pinned', () {
    expect(androidNavBarHeight, 64);
    expect(androidNavBarHorizontalMargin, 8);
    expect(androidNavBarBottomMargin, 4);
    expect(androidNavBarCornerRadius, 32);
    expect(androidNavBarIndicatorSize, const Size(48, 30));
    expect(androidNavBarLabelFontSize, 11);
    expect(androidNavBarIconSize, 24);
  });
}
