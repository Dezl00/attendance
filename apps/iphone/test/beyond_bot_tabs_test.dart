import 'package:beyond_attendance/ui/beyond_bot.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(Widget child, {Brightness brightness = Brightness.light}) {
  return MaterialApp(
    theme: ThemeData(brightness: brightness),
    home: Scaffold(body: child),
  );
}

void main() {
  testWidgets('suggestion chip width shrink-wraps its label exactly',
      (tester) async {
    await tester.pumpWidget(_host(Row(children: [
      BeyondBotSuggestionChip(
          label: 'غياب', styleIndex: 0, onTap: () {}),
      BeyondBotSuggestionChip(
          label: 'مواعيد الزيت', styleIndex: 1, onTap: () {}),
      BeyondBotSuggestionChip(
          label: "Today", styleIndex: 2, onTap: () {}),
    ])));
    final chips = find.byType(BeyondBotSuggestionChip);
    expect(chips, findsNWidgets(3));
    for (var i = 0; i < 3; i++) {
      final chipSize = tester.getSize(chips.at(i));
      final textSize = tester.getSize(find.descendant(
          of: chips.at(i), matching: find.byType(Text)));
      // Text + 18px padding each side + 1px border each side, and
      // never the old fixed 280px every tab used to expand to.
      expect(chipSize.width, closeTo(textSize.width + 38, 1.0),
          reason: 'chip $i must hug its label');
      expect(chipSize.width, lessThan(280));
      expect(chipSize.height, 44);
    }
    // Shorter label, narrower chip.
    expect(tester.getSize(chips.at(0)).width,
        lessThan(tester.getSize(chips.at(1)).width));
  });

  testWidgets('suggestion chip label is vertically centered ar/en',
      (tester) async {
    await tester.pumpWidget(_host(Row(children: [
      BeyondBotSuggestionChip(
          label: 'مواعيد الزيت', styleIndex: 0, onTap: () {}),
      BeyondBotSuggestionChip(
          label: 'Oil schedule', styleIndex: 1, onTap: () {}),
    ])));
    final chips = find.byType(BeyondBotSuggestionChip);
    for (var i = 0; i < 2; i++) {
      final chipCenter = tester.getCenter(chips.at(i));
      final textCenter = tester.getCenter(find.descendant(
          of: chips.at(i), matching: find.byType(Text)));
      expect(textCenter.dy, closeTo(chipCenter.dy, 0.5),
          reason: 'chip $i label must sit on the vertical center');
      expect(tester.getSize(chips.at(i)).height, 44);
    }
  });

  testWidgets('every marquee tab stays tappable at every slide phase',
      (tester) async {
    tester.view.physicalSize = const Size(390, 200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final tapped = <String>[];
    List<Widget Function()> row(String prefix, int base) => [
          for (var i = 0; i < 6; i++)
            () => BeyondBotSuggestionChip(
                  label: '$prefix tab $i',
                  styleIndex: base + i,
                  onTap: () => tapped.add('$prefix tab $i'),
                ),
        ];
    await tester.pumpWidget(_host(Column(children: [
      BeyondBotMarqueeRow(chips: row('A', 0), seconds: 24),
      const SizedBox(height: 8),
      BeyondBotMarqueeRow(chips: row('B', 2), seconds: 28, reverse: true),
    ])));
    await tester.pump();

    // At each phase of both rows, tap the centre of every chip copy
    // that is actually on screen and require its callback to fire.
    // The old OverflowBox discarded taps once the row had slid, so
    // most phases failed this.
    for (var phase = 0; phase < 8; phase++) {
      if (phase > 0) {
        await tester.pump(const Duration(seconds: 3));
      }
      for (var i = 0; i < 6; i++) {
        for (final prefix in ['A', 'B']) {
          final label = '$prefix tab $i';
          final copies = find.text(label);
          for (var c = 0; c < copies.evaluate().length; c++) {
            final center = tester.getCenter(copies.at(c));
            if (center.dx < 4 || center.dx > 386) continue;
            if (center.dy < 0 || center.dy > 120) continue;
            final before = tapped.length;
            await tester.tapAt(center);
            await tester.pump();
            expect(tapped.length, before + 1,
                reason:
                    '$label copy $c at phase $phase (dx=${center.dx}) must respond');
            expect(tapped.last, label);
          }
        }
      }
    }
    expect(tapped.length, greaterThan(20));
    // Stop the repeating marquee animations before teardown.
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('chip renders in dark mode and English labels',
      (tester) async {
    var taps = 0;
    await tester.pumpWidget(_host(
      BeyondBotSuggestionChip(
          label: 'Pending leave requests',
          styleIndex: 1,
          onTap: () => taps++),
      brightness: Brightness.dark,
    ));
    await tester.tap(find.text('Pending leave requests'));
    expect(taps, 1);
    final container = tester.widget<Container>(find.descendant(
        of: find.byType(BeyondBotSuggestionChip),
        matching: find.byType(Container)));
    final decoration = container.decoration! as BoxDecoration;
    expect(decoration.color, const Color(0xff232833));
  });

  test('reversed chat index mapping opens on the latest message', () {
    // 5 messages, no typing, no older header: index 0 is message 4
    // (latest, bottom), index 4 is message 0 (oldest, top).
    for (var index = 0; index < 5; index++) {
      expect(
        beyondBotChatIndex(
            index: index, messageCount: 5, loading: false, hasOlder: false),
        4 - index,
      );
    }
    // Typing bubble sits below the latest message.
    expect(
        beyondBotChatIndex(
            index: 0, messageCount: 5, loading: true, hasOlder: false),
        beyondBotChatTyping);
    expect(
        beyondBotChatIndex(
            index: 1, messageCount: 5, loading: true, hasOlder: false),
        4);
    // Load-older header is the visual top (last index).
    expect(
        beyondBotChatIndex(
            index: 5, messageCount: 5, loading: false, hasOlder: true),
        beyondBotChatOlderHeader);
    expect(
        beyondBotChatIndex(
            index: 6, messageCount: 5, loading: true, hasOlder: true),
        beyondBotChatOlderHeader);
    // Single message and empty-with-typing edges.
    expect(
        beyondBotChatIndex(
            index: 0, messageCount: 1, loading: false, hasOlder: false),
        0);
    expect(
        beyondBotChatIndex(
            index: 0, messageCount: 0, loading: true, hasOlder: false),
        beyondBotChatTyping);
  });
}
