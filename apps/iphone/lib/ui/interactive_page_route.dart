import 'package:flutter/cupertino.dart';

/// Default iOS page transition, with one change: the transition stays
/// linear after the finger lifts. The stock route switches from linear
/// (while dragging) to curved (on release), which makes the page jump
/// the moment the finger leaves the screen. Keeping it linear keeps the
/// current page and the previous page moving in harmony, and the back
/// arrow uses the same motion as the swipe.
class InteractivePageRoute<T> extends CupertinoPageRoute<T> {
  InteractivePageRoute({required super.builder});

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return CupertinoPageTransition(
      primaryRouteAnimation: animation,
      secondaryRouteAnimation: secondaryAnimation,
      linearTransition: true,
      child: child,
    );
  }

  @override
  DelegatedTransitionBuilder? get delegatedTransition =>
      (
        BuildContext context,
        Animation<double> animation,
        Animation<double> secondaryAnimation,
        bool allowSnapshotting,
        Widget? child,
      ) {
        return CupertinoPageTransition(
          primaryRouteAnimation: animation,
          secondaryRouteAnimation: secondaryAnimation,
          linearTransition: true,
          child: child!,
        );
      };
}
