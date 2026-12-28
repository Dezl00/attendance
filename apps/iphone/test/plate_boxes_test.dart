import 'package:beyond_attendance/ui/vehicles.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// One plate case. [cells] is the expected cell sequence in visual
/// right-to-left order: the letter group first (rightmost), then the
/// separator (when both groups exist), then the digit group on the
/// left (Mohamed, 2026-12-27). Digits read in natural order
/// left-to-right (5070 shows 5-0-7-0), so in this right-to-left
/// sequence they appear reversed (Mohamed, 2026-12-28). [letterCount]
/// is how many of the leading cells are letters.
typedef _PlateCase = ({String plate, List<String> cells, int letterCount});

const _cases = <_PlateCase>[
  // 3 cells: digits only, letters only (spaced), mixed (spaced).
  (plate: '123', cells: ['3', '2', '1'], letterCount: 0),
  (plate: 'أ ب ت', cells: ['أ', 'ب', 'ت'], letterCount: 3),
  (plate: '12 أ', cells: ['أ', '2', '1'], letterCount: 1),
  // 5 cells: digits only, letters only, mixed (spaced).
  (plate: '12345', cells: ['5', '4', '3', '2', '1'], letterCount: 0),
  (plate: 'أبتثج', cells: ['أ', 'ب', 'ت', 'ث', 'ج'], letterCount: 5),
  (plate: '123 أ ب', cells: ['أ', 'ب', '3', '2', '1'], letterCount: 2),
  // 7 cells: digits only, letters only (spaced), mixed (spaced).
  (
    plate: '1234567',
    cells: ['7', '6', '5', '4', '3', '2', '1'],
    letterCount: 0,
  ),
  (
    plate: 'أ ب ت ث ج ح خ',
    cells: ['أ', 'ب', 'ت', 'ث', 'ج', 'ح', 'خ'],
    letterCount: 7,
  ),
  (
    plate: '1234 أ ب ت',
    cells: ['أ', 'ب', 'ت', '4', '3', '2', '1'],
    letterCount: 3,
  ),
  // 8 cells: digits only, letters only, mixed (spaced).
  (
    plate: '12345678',
    cells: ['8', '7', '6', '5', '4', '3', '2', '1'],
    letterCount: 0,
  ),
  (
    plate: 'أبتثجحخد',
    cells: ['أ', 'ب', 'ت', 'ث', 'ج', 'ح', 'خ', 'د'],
    letterCount: 8,
  ),
  (
    plate: '12345 أ ب ت',
    cells: ['أ', 'ب', 'ت', '5', '4', '3', '2', '1'],
    letterCount: 3,
  ),
  // 8 cells, interleaved input with spaces: digits are regrouped to the
  // right and digits to the left, whatever order they were typed in.
  (
    plate: 'أ 1 ب 2 ت 3 ث 4',
    cells: ['أ', 'ب', 'ت', 'ث', '4', '3', '2', '1'],
    letterCount: 4,
  ),
];

const _largeKey = Key('large-plate');
const _smallKey = Key('small-plate');
const _widths = [320.0, 393.0, 430.0];

/// Pumps both sizes of [plate] at screen [width]: the large plate on its
/// own row (16px page padding, so its full width is `width - 32`) and the
/// small plate sharing a row with a long ellipsized vehicle name, as in
/// the vehicle list.
Future<void> _pumpPlates(
  WidgetTester tester, {
  required double width,
  required Object? plate,
  Brightness brightness = Brightness.light,
  TextDirection ambientDirection = TextDirection.ltr,
  double textScale = 1,
}) async {
  tester.view.physicalSize = Size(width, 852);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(brightness: brightness),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Scaffold(
        body: Directionality(
          textDirection: ambientDirection,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                PlateBoxes(plate, key: _largeKey, large: true),
                const SizedBox(height: 12),
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Very long vehicle name that must ellipsis',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    PlateBoxes(plate, key: _smallKey),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  // Any RenderFlex overflow (or other layout error) surfaces here.
  expect(tester.takeException(), isNull, reason: 'layout must not overflow');
}

/// Cell boxes are the decorated Containers inside the plate; the separator
/// is the only plain colored Container (1px wide, no decoration).
Finder _boxes(Finder plate) => find.descendant(
      of: plate,
      matching: find.byWidgetPredicate(
        (w) => w is Container && w.decoration != null,
      ),
    );

Finder _separator(Finder plate) => find.descendant(
      of: plate,
      matching: find.byWidgetPredicate(
        (w) => w is Container && w.decoration == null && w.color != null,
      ),
    );

Finder _cellTexts(Finder plate) =>
    find.descendant(of: plate, matching: find.byType(Text));

/// Verifies one rendered plate: exact total size, cell count and content,
/// RTL order (letters rightmost, then separator, then digits left), separator
/// presence/absence, and that the cells span the plate's full width.
void _expectPlate(
  WidgetTester tester, {
  required Key key,
  required Size expectedSize,
  required List<String> cells,
  required int letterCount,
  required bool large,
}) {
  final plate = find.byKey(key);
  expect(plate, findsOneWidget);
  expect(tester.getSize(plate), expectedSize);
  final plateRect = tester.getRect(plate);

  // The plate forces RTL internally, whatever the ambient direction is.
  final directionality = tester.widget<Directionality>(
    find.descendant(of: plate, matching: find.byType(Directionality)),
  );
  expect(directionality.textDirection, TextDirection.rtl);

  // Cell count and content, in right-to-left visual order.
  final texts = _cellTexts(plate);
  expect(texts, findsNWidgets(cells.length));
  expect(
    tester.widgetList<Text>(texts).map((t) => t.data).toList(),
    cells,
  );
  final centers = [
    for (var i = 0; i < cells.length; i++)
      tester.getCenter(texts.at(i)).dx,
  ];
  for (var i = 1; i < centers.length; i++) {
    expect(
      centers[i],
      lessThan(centers[i - 1]),
      reason: 'cell ${cells[i]} must sit left of cell ${cells[i - 1]} (RTL)',
    );
  }

  // Boxes: one per cell, all the same width and full height, together
  // spanning the plate from its left edge to its right edge.
  final boxes = _boxes(plate);
  expect(boxes, findsNWidgets(cells.length));
  if (cells.isNotEmpty) {
    final rects = [
      for (var i = 0; i < cells.length; i++) tester.getRect(boxes.at(i)),
    ];
    for (final rect in rects) {
      expect(rect.height, expectedSize.height);
      expect(rect.width, closeTo(rects.first.width, 0.01));
    }
    final left = rects.map((r) => r.left).reduce((a, b) => a < b ? a : b);
    final right = rects.map((r) => r.right).reduce((a, b) => a > b ? a : b);
    expect(left, closeTo(plateRect.left, 0.01));
    expect(right, closeTo(plateRect.right, 0.01));
  }

  // Separator: exactly one, between the digit and letter groups, when
  // both groups exist; absent when either group is missing.
  final separator = _separator(plate);
  final mixed = letterCount > 0 && letterCount < cells.length;
  if (!mixed) {
    expect(separator, findsNothing);
  } else {
    expect(separator, findsOneWidget);
    final rect = tester.getRect(separator);
    expect(rect.width, 1);
    expect(rect.height, large ? 30 : 14);
    expect(
      rect.center.dx,
      lessThan(centers[letterCount - 1]),
      reason: 'separator must sit left of the last letter',
    );
    expect(
      rect.center.dx,
      greaterThan(centers[letterCount]),
      reason: 'separator must sit right of the digit group',
    );
  }
}

/// Verifies both sizes of a pumped plate at screen [width]: the large
/// plate takes the full padded width at 46 high, the small plate is
/// always exactly 150x24.
void _expectBothSizes(
  WidgetTester tester, {
  required double width,
  required List<String> cells,
  required int letterCount,
}) {
  _expectPlate(
    tester,
    key: _largeKey,
    expectedSize: Size(width - 32, 46),
    cells: cells,
    letterCount: letterCount,
    large: true,
  );
  _expectPlate(
    tester,
    key: _smallKey,
    expectedSize: const Size(150, 24),
    cells: cells,
    letterCount: letterCount,
    large: false,
  );
}

void main() {
  // Mohamed's plates (2026-12-28): digits must read left-to-right in
  // natural order in Arabic (ambient RTL) and English (ambient LTR).
  for (final dir in [TextDirection.rtl, TextDirection.ltr]) {
    testWidgets('digits read naturally left-to-right, ambient $dir',
        (tester) async {
      await _pumpPlates(tester,
          width: 393, plate: 'برق5070', ambientDirection: dir);
      final texts = _cellTexts(find.byKey(_largeKey));
      final byX = [
        for (var i = 0; i < 7; i++)
          (tester.getCenter(texts.at(i)).dx,
              tester.widget<Text>(texts.at(i)).data),
      ]..sort((a, b) => a.$1.compareTo(b.$1));
      expect(byX.map((e) => e.$2).toList(),
          ['5', '0', '7', '0', 'ق', 'ر', 'ب']);
    });
  }

  for (final width in _widths) {
    for (final c in _cases) {
      testWidgets(
        'plate "${c.plate}" (${c.cells.length} cells) at $width, both sizes',
        (tester) async {
          await _pumpPlates(tester, width: width, plate: c.plate);
          _expectBothSizes(
            tester,
            width: width,
            cells: c.cells,
            letterCount: c.letterCount,
          );
        },
      );
    }
  }

  // No digits and no letters: no cells, no separator, sizes unchanged.
  for (final plate in <Object?>['', '   ', null]) {
    testWidgets(
        'empty plate ($plate) keeps both sizes, no cells/separator',
        (tester) async {
      await _pumpPlates(tester, width: 393, plate: plate);
      _expectBothSizes(tester, width: 393, cells: const [], letterCount: 0);
    });
  }

  // Dark mode, ambient RTL/LTR, and large text: the 8-cell mixed plate
  // must keep its sizes, order, and separator with no overflow.
  final variants = <
      ({String name, Brightness brightness, TextDirection dir, double scale})>[
    (
      name: 'dark + ambient RTL + text scale 2',
      brightness: Brightness.dark,
      dir: TextDirection.rtl,
      scale: 2,
    ),
    (
      name: 'dark + ambient LTR',
      brightness: Brightness.dark,
      dir: TextDirection.ltr,
      scale: 1,
    ),
    (
      name: 'light + ambient RTL + text scale 2.5',
      brightness: Brightness.light,
      dir: TextDirection.rtl,
      scale: 2.5,
    ),
  ];
  const mixed8 = ['أ', 'ب', 'ت', '5', '4', '3', '2', '1'];
  for (final width in _widths) {
    for (final v in variants) {
      testWidgets('8-cell mixed plate at $width, ${v.name}', (tester) async {
        await _pumpPlates(
          tester,
          width: width,
          plate: '12345 أ ب ت',
          brightness: v.brightness,
          ambientDirection: v.dir,
          textScale: v.scale,
        );
        _expectBothSizes(
          tester,
          width: width,
          cells: mixed8,
          letterCount: 3,
        );

        // The dark theme must actually reach the boxes: surface fill and
        // outlineVariant border in dark, the fixed light border otherwise.
        final theme = ThemeData(brightness: v.brightness);
        final box =
            tester.widget<Container>(_boxes(find.byKey(_largeKey)).first);
        final decoration = box.decoration! as BoxDecoration;
        expect(decoration.color, theme.colorScheme.surface);
        expect(
          (decoration.border! as Border).top.color,
          v.brightness == Brightness.dark
              ? theme.colorScheme.outlineVariant
              : const Color(0xffd0d5dd),
        );
      });
    }
  }
}
