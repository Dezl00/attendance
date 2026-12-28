import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:beyond_attendance/ramadan.dart';

void main() {
  test('flips and applies instantly, syncs in background', () async {
    final gate = Completer<void>();
    final sent = <(bool?, bool?)>[];
    final applied = <(bool?, bool?)>[];
    final controller = RamadanToggleController(
      send: (icon, splash) {
        sent.add((icon, splash));
        return gate.future;
      },
      apply: (icon, splash) async => applied.add((icon, splash)),
      onChanged: () {},
      onError: (_) => fail('no error expected'),
    )..seed(icon: false, splash: false);

    controller.set(icon: true);
    // Same moment, before the server answers: switch flipped,
    // local apply fired, sync merely started.
    expect(controller.icon, isTrue);
    expect(applied, [(true, null)]);
    expect(sent, [(true, false)]);

    gate.complete();
    await controller.settled;
    expect(controller.icon, isTrue);
    expect(sent, hasLength(1));
  });

  test('rapid taps sync only the latest state, in order', () async {
    final gates = <Completer<void>>[];
    final sent = <(bool?, bool?)>[];
    final controller = RamadanToggleController(
      send: (icon, splash) {
        sent.add((icon, splash));
        final gate = Completer<void>();
        gates.add(gate);
        return gate.future;
      },
      apply: (icon, splash) async {},
      onChanged: () {},
      onError: (_) => fail('no error expected'),
    )..seed(icon: false, splash: false);

    controller.set(icon: true);
    controller.set(icon: false);
    controller.set(splash: true);
    // Still one request in flight; intermediate states never sent.
    expect(sent, [(true, false)]);

    gates[0].complete();
    await Future<void>.delayed(Duration.zero);
    expect(sent, [(true, false), (false, true)]);

    gates[1].complete();
    await controller.settled;
    expect(controller.icon, isFalse);
    expect(controller.splash, isTrue);
  });

  test('failed sync reverts switch and local apply, reports error',
      () async {
    final applied = <(bool?, bool?)>[];
    Object? reported;
    final controller = RamadanToggleController(
      send: (icon, splash) async => throw StateError('offline'),
      apply: (icon, splash) async => applied.add((icon, splash)),
      onChanged: () {},
      onError: (e) => reported = e,
    )..seed(icon: false, splash: true);

    controller.set(icon: true);
    expect(controller.icon, isTrue);
    await controller.settled;

    expect(controller.icon, isFalse);
    expect(controller.splash, isTrue);
    expect(applied, [(true, null), (false, true)]);
    expect(reported, isA<StateError>());
  });

  test('failure with a newer tap queued syncs the newer state',
      () async {
    final gates = <Completer<void>>[];
    final sent = <(bool?, bool?)>[];
    final controller = RamadanToggleController(
      send: (icon, splash) {
        sent.add((icon, splash));
        final gate = Completer<void>();
        gates.add(gate);
        return gate.future;
      },
      apply: (icon, splash) async {},
      onChanged: () {},
      onError: (_) => fail('newer state must win, no revert'),
    )..seed(icon: false, splash: false);

    controller.set(icon: true);
    controller.set(icon: false);
    gates[0].completeError(StateError('offline'));
    await Future<void>.delayed(Duration.zero);
    expect(sent, [(true, false), (false, false)]);
    expect(controller.icon, isFalse);

    gates[1].complete();
    await controller.settled;
    expect(controller.icon, isFalse);
  });

  test('late seed never overwrites a fresh tap', () async {
    final controller = RamadanToggleController(
      send: (icon, splash) async {},
      apply: (icon, splash) async {},
      onChanged: () {},
      onError: (_) {},
    )..seed(icon: false, splash: false);

    controller.set(splash: true);
    controller.seed(icon: true, splash: false);
    expect(controller.icon, isFalse);
    expect(controller.splash, isTrue);
    await controller.settled;
  });
}
