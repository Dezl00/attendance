import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/gestures.dart';

/// Lets a deliberate edge swipe finish the pop even if the finger stops
/// before the centre. Both pages follow the same route animation on release.
class InteractivePageRoute<T> extends CupertinoPageRoute<T> {
  InteractivePageRoute({required super.builder})
    : super(allowSnapshotting: false);

  @override
  DelegatedTransitionBuilder get delegatedTransition => _slidePreviousPage;

  static Widget _slidePreviousPage(
    BuildContext context,
    Animation<double> primary,
    Animation<double> secondary,
    bool allowSnapshotting,
    Widget? child,
  ) {
    return SlideTransition(
      position: secondary.drive(
        Tween(begin: Offset.zero, end: const Offset(-1 / 3, 0)),
      ),
      textDirection: Directionality.of(context),
      transformHitTests: false,
      child: child,
    );
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final curved = popGestureInProgress
        ? animation
        : CurvedAnimation(parent: animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
    return SlideTransition(
      position: curved.drive(
        Tween(begin: Offset(rtl ? -1 : 1, 0), end: Offset.zero),
      ),
      transformHitTests: false,
      child: _EdgeSwipe(
        enabled: () => popGestureEnabled,
        controller: controller!,
        route: this,
        child: child,
        ),
    );
  }
}

class _EdgeSwipe extends StatefulWidget {
  const _EdgeSwipe({
    required this.enabled,
    required this.controller,
    required this.route,
    required this.child,
  });

  final bool Function() enabled;
  final AnimationController controller;
  final PageRoute<dynamic> route;
  final Widget child;

  @override
  State<_EdgeSwipe> createState() => _EdgeSwipeState();
}

class _EdgeSwipeState extends State<_EdgeSwipe> {
  late final _drag = HorizontalDragGestureRecognizer(debugOwner: this)
    ..dragStartBehavior = DragStartBehavior.down
    ..onStart = (_) {
      if (!widget.enabled()) return;
      _navigator = widget.route.navigator!..didStartUserGesture();
    }
    ..onUpdate = (details) {
      if (_navigator == null || !widget.route.isCurrent) return;
      widget.controller.value -=
          _sign * details.primaryDelta! / context.size!.width;
    }
    ..onEnd = (details) {
      _finish(_sign * details.velocity.pixelsPerSecond.dx);
    }
    ..onCancel = () => _finish(0, cancelled: true);

  NavigatorState? _navigator;
  double get _sign => Directionality.of(context) == TextDirection.rtl ? -1 : 1;

  void _finish(double velocity, {bool cancelled = false}) {
    final navigator = _navigator;
    if (navigator == null) return;
    _navigator = null;
    final controller = widget.controller;
    if (!widget.route.isCurrent) {
      navigator.didStopUserGesture();
      return;
    }
    final width = context.size!.width;
    final progress = 1 - controller.value;
    final pop =
        !cancelled &&
        widget.route.popDisposition == RoutePopDisposition.pop &&
        (velocity >= width || (velocity > -width && progress >= 0.25));
    final remaining = pop ? controller.value : progress;
    final duration = Duration(milliseconds: (170 + 200 * remaining).round());
    if (pop) navigator.pop();
    final settling = pop
        ? controller.animateBack(
            0,
            duration: duration,
            curve: Curves.easeOutCubic,
          )
        : controller.animateTo(
            1,
            duration: duration,
            curve: Curves.easeOutCubic,
          );
    settling.whenCompleteOrCancel(() {
      if (navigator.mounted) navigator.didStopUserGesture();
    });
  }

  @override
  Widget build(BuildContext context) {
    final padding = MediaQuery.paddingOf(context);
    return Stack(
      fit: StackFit.passthrough,
      children: [
        widget.child,
        PositionedDirectional(
          start: 0,
          top: 0,
          bottom: 0,
          width: math.max(20, _sign < 0 ? padding.right : padding.left),
          child: Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: (event) {
              if (widget.enabled()) _drag.addPointer(event);
            },
          ),
        ),
      ],
    );
  }

  @override
  void dispose() {
    final navigator = _navigator;
    _navigator = null;
    _drag.dispose();
    if (navigator != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (navigator.mounted) navigator.didStopUserGesture();
      });
    }
    super.dispose();
  }
}
