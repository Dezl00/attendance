import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:native_glass_navbar/native_glass_navbar.dart'
    show BackSwipeExclusion;

/// Interactive back-swipe page motion ported from Beyond Track
/// (branch `codex/android-1.1.0`, `lib/page_motion.dart`):
/// [_InteractiveRoute], [InteractivePageMotion], [BackDrag],
/// [_PageDrag], [BackSwipeExclusion] and [settleDuration].
///
/// The previous route built on `CupertinoPageRoute` lost the
/// back swipe and moved slowly on device, so every page now goes
/// through this route instead: drag from the right edge (48 wide,
/// both languages), release past 35% of the width or at a speed
/// of 0.9 to go back, otherwise the page settles back. Horizontal
/// controls wrapped in [BackSwipeExclusion] (the native switch,
/// swipe-to-delete rows, the slide-to-check-in knob) keep their
/// own drags.
class InteractivePageRoute<T> extends _InteractiveRoute<T> {
  InteractivePageRoute({required super.builder, super.settings});
}

class _PageDrag extends HorizontalDragGestureRecognizer {
  static const edgeWidth = 48.0;
  late double Function() rightEdge;
  @override
  bool isPointerAllowed(PointerEvent event) =>
      event.localPosition.dx >= rightEdge() - edgeWidth &&
      !BackSwipeExclusion.isExcluded(event.pointer) &&
      super.isPointerAllowed(event);
}

class BackDrag extends StatefulWidget {
  const BackDrag({
    super.key,
    required this.child,
    required this.begin,
    required this.update,
    required this.finish,
  });
  final Widget child;
  final bool Function() begin;
  final ValueChanged<double> update;
  final ValueChanged<bool> finish;
  @override
  State<BackDrag> createState() => _BackDragState();
}

class _BackDragState extends State<BackDrag> {
  double signedDistance = 0, width = 1;
  bool dragging = false;
  void end(double? velocity) {
    if (!dragging) return;
    dragging = false;
    final speed = (velocity ?? 0) * signedDistance.sign / width;
    widget.finish(
      velocity != null &&
          (speed.abs() >= .9 ? speed > 0 : signedDistance.abs() >= .35),
    );
  }

  @override
  Widget build(BuildContext context) => RawGestureDetector(
    behavior: HitTestBehavior.translucent,
    excludeFromSemantics: true,
    gestures: {
      _PageDrag: GestureRecognizerFactoryWithHandlers<_PageDrag>(
        _PageDrag.new,
        (g) {
          g.rightEdge = () => context.size!.width;
          g
            ..dragStartBehavior = DragStartBehavior.down
            ..onStart = (_) {
              width = context.size!.width;
              signedDistance = 0;
              dragging = width > 0 && widget.begin();
            }
            ..onUpdate = (d) {
              if (!dragging) return;
              final step = d.delta.dx / width;
              final next = signedDistance + step;
              signedDistance = next.clamp(-.9999, 0.0).toDouble();
              widget.update(signedDistance);
            }
            ..onCancel = () {
              end(null);
            }
            ..onEnd = (d) => end(d.primaryVelocity);
        },
      ),
    },
    child: widget.child,
  );
}

Duration settleDuration(double remaining) =>
    Duration(milliseconds: (135 + 165 * remaining).round());

// Both overlay entries read the same physical direction until the animation
// reaches its endpoint. Restoring normal push curves earlier causes a jump.
final _directions = Expando<ValueNotifier<double>>();
ValueNotifier<double> _direction(NavigatorState nav) =>
    _directions[nav] ??= ValueNotifier(0);

class InteractivePageMotion extends PageTransitionsBuilder {
  const InteractivePageMotion();
  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final direction = _direction(route.navigator!);
    // Match the physical right-edge back gesture in both languages.
    const normal = -1.0;
    return AnimatedBuilder(
      animation: Listenable.merge([direction, animation, secondaryAnimation]),
      child: child,
      builder: (_, content) {
        final interactive = direction.value != 0;
        final sign = interactive ? direction.value : normal;
        double position(double t) =>
            interactive ? t : Curves.easeInOutCubic.transform(t);
        final offset =
            1 -
            position(animation.value) -
            .30 * position(secondaryAnimation.value);
        return FractionalTranslation(
          translation: Offset(sign * offset, 0),
          child: content,
        );
      },
    );
  }
}

class _InteractiveRoute<T> extends MaterialPageRoute<T> {
  _InteractiveRoute({required super.builder, super.settings})
    : super(allowSnapshotting: false);
  NavigatorState? owner;
  bool begin() {
    if (!isCurrent ||
        isFirst ||
        willHandlePopInternally ||
        !animation!.isCompleted ||
        !secondaryAnimation!.isDismissed ||
        navigator!.userGestureInProgress) {
      return false;
    }
    owner = navigator!;
    owner!.didStartUserGesture();
    return true;
  }

  void update(double dx) {
    if (!isCurrent || owner == null) return;
    if (dx != 0) _direction(owner!).value = dx.sign;
    controller!.value = 1 - dx.abs();
  }

  void stop() {
    final nav = owner;
    owner = null;
    if (nav == null || !nav.mounted) return;
    _direction(nav).value = 0;
    nav.didStopUserGesture();
  }

  Future<void> finish(bool commit) async {
    final nav = owner;
    if (nav == null) return;
    final move = controller!;
    final blocked = popDisposition != RoutePopDisposition.pop;
    final pop = commit && isCurrent && !blocked;
    try {
      if (pop) {
        nav.pop<T>();
        if (move.isAnimating) {
          await move
              .animateBack(
                0,
                duration: settleDuration(move.value),
                curve: Curves.easeOutCubic,
              )
              .orCancel;
        }
      } else if (isActive) {
        await move
            .animateTo(
              1,
              duration: settleDuration(1 - move.value),
              curve: Curves.easeOutCubic,
            )
            .orCancel;
      }
    } on TickerCanceled {
      return;
    } finally {
      stop();
    }
    if (commit && blocked && isCurrent && nav.mounted) await nav.maybePop();
  }

  @override
  void dispose() {
    if (owner != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => stop());
    }
    super.dispose();
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return const InteractivePageMotion().buildTransitions(
      this,
      context,
      animation,
      secondaryAnimation,
      BackDrag(begin: begin, update: update, finish: finish, child: child),
    );
  }
}
