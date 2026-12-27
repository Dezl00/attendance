/// Native iOS Liquid Glass controls backed by UIKit platform views.
///
/// On iOS 26 the system draws the glass itself: [GlassSwitch] hosts a
/// `UISwitch`, [GlassButton] hosts a `UIButton` with a glass
/// configuration, and [GlassSurface] hosts a `UIGlassEffect` view.
/// Before iOS 26 the same UIKit controls render in their classic system
/// style. Nothing here is drawn by Flutter, so there is no imitation
/// glass to distort.
library glass_controls;

import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart' show CupertinoSwitch;
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Route-visibility gate for native glass controls, ported from
/// Beyond Track (commit 7acf07c, "Fix native glass overlays and route
/// visibility"). Platform views render in a UIKit layer above the
/// Flutter surface, so a switch on a covered page bleeds over menus,
/// sheets and the page pushed above it, and shows as a white/empty
/// shape until the native view mounts. While a page is covered, its
/// route is exiting, or the app is not resumed, every glass control
/// swaps its platform view for a Flutter-drawn twin of the same size
/// and colour, which clips and covers like ordinary Flutter content.
class GlassRouteObserver extends NavigatorObserver {
  /// Bumped on every navigation change so gated controls rebuild.
  final ValueNotifier<int> tick = ValueNotifier<int>(0);
  final Set<Route<dynamic>> _exiting = <Route<dynamic>>{};

  bool get hasExitingRoute => _exiting.isNotEmpty;
  bool isExiting(Route<dynamic>? route) =>
      route != null && _exiting.contains(route);

  bool _bumpScheduled = false;
  void _bump() {
    // Route changes can fire during build; deferring one frame keeps
    // ValueListenableBuilder from being marked dirty mid-build.
    if (_bumpScheduled) return;
    _bumpScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _bumpScheduled = false;
      tick.value++;
    });
  }

  void _trackExit(Route<dynamic> route) {
    _exiting.add(route);
    final animation = route is ModalRoute ? route.animation : null;
    if (animation == null) {
      _exiting.remove(route);
      return;
    }
    void listener(AnimationStatus status) {
      if (status == AnimationStatus.dismissed) {
        animation.removeStatusListener(listener);
        _exiting.remove(route);
        _bump();
      }
    }

    animation.addStatusListener(listener);
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) => _bump();
  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _trackExit(route);
    _bump();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _trackExit(route);
    _bump();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (oldRoute != null) _trackExit(oldRoute);
    _bump();
  }

  @override
  void didStartUserGesture(
    Route<dynamic> route,
    Route<dynamic>? previousRoute,
  ) => _bump();
  @override
  void didStopUserGesture() => _bump();
}

class _GlassScopeData extends InheritedWidget {
  const _GlassScopeData({required this.appResumed, required super.child});
  final bool appResumed;
  @override
  bool updateShouldNotify(_GlassScopeData old) => appResumed != old.appResumed;
}

/// Wrap the app in this and register [GlassScope.observer] in
/// `MaterialApp.navigatorObservers`.
class GlassScope extends StatefulWidget {
  const GlassScope({super.key, required this.child});
  final Widget child;

  static final GlassRouteObserver observer = GlassRouteObserver();

  /// True only while [context]'s page is the current route, no route
  /// is exiting over it, its own transition has settled, and the app
  /// is resumed. Outside a [GlassScope] (tests) the route checks
  /// still apply.
  static bool visible(BuildContext context) {
    final data = context.dependOnInheritedWidgetOfExactType<_GlassScopeData>();
    if (data != null && !data.appResumed) return false;
    final route = ModalRoute.of(context);
    if (route == null) return true;
    if (!route.isCurrent) return false;
    if (observer.isExiting(route)) return false;
    final animation = route.animation;
    if (animation != null &&
        animation.status != AnimationStatus.completed &&
        animation.status != AnimationStatus.dismissed) {
      return false;
    }
    return true;
  }

  @override
  State<GlassScope> createState() => _GlassScopeState();
}

class _GlassScopeState extends State<GlassScope> with WidgetsBindingObserver {
  bool _resumed = true;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (resumed != _resumed) setState(() => _resumed = resumed);
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
    valueListenable: GlassScope.observer.tick,
    builder: (context, _, child) =>
        _GlassScopeData(appResumed: _resumed, child: child!),
    child: widget.child,
  );
}

/// The one switch tint used everywhere in the app.
const Color glassSwitchTint = Color(0xff218552);

Map<String, dynamic> _baseParams(
  BuildContext context, {
  bool forceDark = false,
}) {
  final media = MediaQuery.of(context);
  return <String, dynamic>{
    'isDark': forceDark || Theme.of(context).brightness == Brightness.dark,
    'isRTL': Directionality.of(context) == TextDirection.rtl,
    'reduceMotion': media.disableAnimations,
    // Flutter does not expose iOS Reduce Transparency. Send only the
    // separate high-contrast flag; the native side reads
    // UIAccessibility.isReduceTransparencyEnabled itself and treats
    // either one as a request for the solid fallback.
    'highContrast': media.highContrast,
  };
}

bool _paramsEqual(Map<String, dynamic> a, Map<String, dynamic> b) {
  if (a.length != b.length) return false;
  for (final entry in a.entries) {
    if (b[entry.key] != entry.value) return false;
  }
  return true;
}

/// A native `UISwitch`.
///
/// [semanticLabel] is required so VoiceOver always has a name for the
/// control; the native view is the single accessibility stop.
// Gesture note: switch/button platform views use a tap recognizer,
// not eager, so a scroll drag starting on them scrolls the list.
class GlassSwitch extends StatefulWidget {
  const GlassSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    required this.semanticLabel,
    this.tintColor = glassSwitchTint,
  });

  final bool value;

  /// Null disables the switch, matching Flutter's [Switch].
  final ValueChanged<bool>? onChanged;

  final String semanticLabel;
  final Color tintColor;

  /// Reserved box for the switch, native and Flutter twin alike.
  ///
  /// The iOS 26 Liquid Glass `UISwitch` is intrinsically wider than
  /// the classic 51pt switch, so reserving only 51 (build 72) let
  /// `clipsToBounds`/`ClipRect` cut its rounded end into a straight
  /// square edge. 68x48 is the Beyond Track reservation: the native
  /// switch sits centered at its intrinsic size with margin on both
  /// sides, in RTL and LTR, and is never scaled.
  static const Size reservedSize = Size(68, 48);

  @override
  State<GlassSwitch> createState() => _GlassSwitchState();
}

class _GlassSwitchState extends State<GlassSwitch> {
  MethodChannel? _channel;
  Map<String, dynamic>? _lastSent;

  /// Latest state seen before the platform view exists. Updates that
  /// arrive before creation are kept here and applied on creation
  /// instead of being dropped.
  Map<String, dynamic>? _pendingParams;

  Map<String, dynamic> _params(BuildContext context) => <String, dynamic>{
    ..._baseParams(context),
    'value': widget.value,
    'enabled': widget.onChanged != null,
    'tintColor': widget.tintColor.toARGB32(),
    'semanticLabel': widget.semanticLabel,
  };

  void _sendUpdate() {
    if (!mounted) return;
    final params = _params(context);
    final channel = _channel;
    if (channel == null) {
      _pendingParams = params;
      return;
    }
    if (_lastSent != null && _paramsEqual(_lastSent!, params)) return;
    _lastSent = params;
    channel.invokeMethod('update', params);
  }

  /// Applies any state that changed while the platform view was still
  /// being created, on top of the [creationParams] it was built with.
  void _flushPending(Map<String, dynamic> creationParams) {
    final pending = _pendingParams;
    _pendingParams = null;
    if (pending == null || _paramsEqual(pending, creationParams)) {
      _lastSent = creationParams;
      return;
    }
    _lastSent = pending;
    _channel?.invokeMethod('update', pending);
  }

  @override
  void didUpdateWidget(GlassSwitch oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sendUpdate();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sendUpdate();
  }

  @override
  void dispose() {
    _channel?.setMethodCallHandler(null);
    _channel = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // A disabled switch is display-only: it must not swallow touches
    // meant for the row or menu item around it, and it must not be an
    // extra VoiceOver stop (the row text carries the name then).
    final disabled = widget.onChanged == null;
    if (defaultTargetPlatform != TargetPlatform.iOS ||
        !GlassScope.visible(context)) {
      // Tests, non-iOS previews, and covered pages (Beyond Track
      // gate): the Flutter twin clips and covers normally, so no
      // native switch bleeds over a menu, sheet or pushed page.
      _channel = null;
      _lastSent = null;
      // the native UISwitch, classic before iOS 26 and glass after.
      return IgnorePointer(
        ignoring: disabled,
        child: ExcludeSemantics(
          excluding: disabled,
          child: Semantics(
            label: widget.semanticLabel,
            toggled: widget.value,
            enabled: !disabled,
            onTap: disabled ? null : () => widget.onChanged!(!widget.value),
            child: ExcludeSemantics(
              child: SizedBox(
                width: GlassSwitch.reservedSize.width,
                height: GlassSwitch.reservedSize.height,
                child: CupertinoSwitch(
                  value: widget.value,
                  onChanged: widget.onChanged,
                  activeTrackColor: widget.tintColor,
                ),
              ),
            ),
          ),
        ),
      );
    }
    final params = _params(context);
    // The native switch keeps its intrinsic size; the platform view
    // reserves the full 68x48 box around it (see [reservedSize]) so
    // the wider iOS 26 switch is never clipped. Never scaled.
    return IgnorePointer(
      ignoring: disabled,
      child: ExcludeSemantics(
        excluding: disabled,
        child: SizedBox(
          width: GlassSwitch.reservedSize.width,
          height: GlassSwitch.reservedSize.height,
          child: ClipRect(
            child: UiKitView(
              viewType: 'NativeGlassSwitch',
              creationParams: params,
              creationParamsCodec: const StandardMessageCodec(),
              gestureRecognizers: <Factory<OneSequenceGestureRecognizer>>{
                Factory<TapGestureRecognizer>(TapGestureRecognizer.new),
              },
              onPlatformViewCreated: (id) {
                _channel = MethodChannel('NativeGlassSwitch_$id');
                _channel!.setMethodCallHandler((call) async {
                  if (call.method == 'changed') {
                    final value = call.arguments['value'] as bool;
                    // The native side already shows the new value; record it
                    // as sent so the rebuild does not echo it back.
                    _lastSent = <String, dynamic>{
                      ...?_lastSent,
                      'value': value,
                    };
                    widget.onChanged?.call(value);
                  }
                });
                _flushPending(params);
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// How a [GlassButton] is filled.
enum GlassButtonStyle {
  /// Translucent native glass (iOS 26) / tinted capsule before it.
  glass,

  /// Prominent native glass (iOS 26) / filled capsule before it.
  prominent,

  /// No fill of its own; for buttons sitting on a [GlassSurface].
  plain,
}

/// A native `UIButton` with a glass configuration, for the floating
/// layer only. Content and form buttons stay flat Flutter buttons.
///
/// Give it an SF Symbol name in [symbol] and/or a [title]. The parent
/// sizes it; keep at least a 44x44 touch target.
class GlassButton extends StatefulWidget {
  const GlassButton({
    super.key,
    required this.onPressed,
    required this.semanticLabel,
    this.symbol,
    this.title,
    this.style = GlassButtonStyle.glass,
    this.tintColor,
    this.foregroundColor,
    this.symbolSize = 20,
    this.forceDark = false,
  }) : assert(symbol != null || title != null);

  final VoidCallback? onPressed;
  final String semanticLabel;
  final String? symbol;
  final String? title;
  final GlassButtonStyle style;
  final Color? tintColor;
  final Color? foregroundColor;
  final double symbolSize;

  /// Render with the dark system appearance regardless of app theme,
  /// for buttons sitting on a fixed dark/colored background (black
  /// attachment viewer, blue header) where light glass would wash out.
  final bool forceDark;

  @override
  State<GlassButton> createState() => _GlassButtonState();
}

class _GlassButtonState extends State<GlassButton> {
  MethodChannel? _channel;
  Map<String, dynamic>? _lastSent;
  Map<String, dynamic>? _pendingParams;

  Map<String, dynamic> _params(BuildContext context) => <String, dynamic>{
    ..._baseParams(context, forceDark: widget.forceDark),
    'enabled': widget.onPressed != null,
    'semanticLabel': widget.semanticLabel,
    'symbol': widget.symbol ?? '',
    'title': widget.title ?? '',
    'style': widget.style.name,
    'tintColor': widget.tintColor?.toARGB32(),
    'foregroundColor': widget.foregroundColor?.toARGB32(),
    'symbolSize': widget.symbolSize,
  };

  void _sendUpdate() {
    if (!mounted) return;
    final params = _params(context);
    final channel = _channel;
    if (channel == null) {
      // Platform view not created yet: keep the latest state and
      // apply it on creation instead of dropping the update.
      _pendingParams = params;
      return;
    }
    if (_lastSent != null && _paramsEqual(_lastSent!, params)) return;
    _lastSent = params;
    channel.invokeMethod('update', params);
  }

  void _flushPending(Map<String, dynamic> creationParams) {
    final pending = _pendingParams;
    _pendingParams = null;
    if (pending == null || _paramsEqual(pending, creationParams)) {
      _lastSent = creationParams;
      return;
    }
    _lastSent = pending;
    _channel?.invokeMethod('update', pending);
  }

  @override
  void didUpdateWidget(GlassButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sendUpdate();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sendUpdate();
  }

  @override
  void dispose() {
    _channel?.setMethodCallHandler(null);
    _channel = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (defaultTargetPlatform != TargetPlatform.iOS ||
        !GlassScope.visible(context)) {
      _channel = null;
      _lastSent = null;
      const icons = <String, IconData>{
        'xmark': Icons.close,
        'gearshape': Icons.settings_outlined,
        'arrow.down': Icons.arrow_downward,
        'arrow.down.to.line': Icons.download_outlined,
        'square.and.arrow.up': Icons.ios_share_outlined,
        'slider.horizontal.3': Icons.tune,
        'clock.arrow.circlepath': Icons.history,
        'chevron.left': Icons.chevron_left,
        'chevron.right': Icons.chevron_right,
      };
      final child = Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (widget.symbol != null)
            Icon(
              icons[widget.symbol] ?? Icons.circle_outlined,
              size: widget.symbolSize,
            ),
          if (widget.symbol != null && widget.title != null)
            const SizedBox(width: 6),
          if (widget.title != null) Text(widget.title!),
        ],
      );
      return Semantics(
        button: true,
        label: widget.semanticLabel,
        child: switch (widget.style) {
          GlassButtonStyle.prominent => FilledButton(
            onPressed: widget.onPressed,
            style: FilledButton.styleFrom(
              backgroundColor: widget.tintColor,
              foregroundColor: widget.foregroundColor,
              padding: EdgeInsets.zero,
              shape: const StadiumBorder(),
            ),
            child: child,
          ),
          GlassButtonStyle.plain => TextButton(
            onPressed: widget.onPressed,
            style: TextButton.styleFrom(
              foregroundColor: widget.foregroundColor,
              padding: EdgeInsets.zero,
              shape: const StadiumBorder(),
            ),
            child: child,
          ),
          GlassButtonStyle.glass => FilledButton.tonal(
            onPressed: widget.onPressed,
            style: FilledButton.styleFrom(
              foregroundColor: widget.foregroundColor,
              padding: EdgeInsets.zero,
              shape: const StadiumBorder(),
            ),
            child: child,
          ),
        },
      );
    }
    final params = _params(context);
    return ClipRect(
      child: UiKitView(
        viewType: 'NativeGlassButton',
        creationParams: params,
        creationParamsCodec: const StandardMessageCodec(),
        gestureRecognizers: <Factory<OneSequenceGestureRecognizer>>{
          Factory<TapGestureRecognizer>(TapGestureRecognizer.new),
        },
        onPlatformViewCreated: (id) {
          _channel = MethodChannel('NativeGlassButton_$id');
          _channel!.setMethodCallHandler((call) async {
            if (call.method == 'pressed') widget.onPressed?.call();
          });
          _flushPending(params);
        },
      ),
    );
  }
}

/// A native glass surface behind [child], for floating groups.
///
/// The glass is a `UIGlassEffect` view on iOS 26 and a system material
/// blur before it; with Reduce Transparency it becomes a solid system
/// background. The surface itself never takes touches.
class GlassSurface extends StatefulWidget {
  const GlassSurface({
    super.key,
    required this.child,
    this.cornerRadius = 22,
    this.tintColor,
  });

  final Widget child;
  final double cornerRadius;
  final Color? tintColor;

  @override
  State<GlassSurface> createState() => _GlassSurfaceState();
}

class _GlassSurfaceState extends State<GlassSurface> {
  MethodChannel? _channel;
  Map<String, dynamic>? _lastSent;
  Map<String, dynamic>? _pendingParams;

  Map<String, dynamic> _params(BuildContext context) => <String, dynamic>{
    ..._baseParams(context),
    'cornerRadius': widget.cornerRadius,
    'tintColor': widget.tintColor?.toARGB32(),
  };

  void _sendUpdate() {
    if (!mounted) return;
    final params = _params(context);
    final channel = _channel;
    if (channel == null) {
      // Platform view not created yet: keep the latest state and
      // apply it on creation instead of dropping the update.
      _pendingParams = params;
      return;
    }
    if (_lastSent != null && _paramsEqual(_lastSent!, params)) return;
    _lastSent = params;
    channel.invokeMethod('update', params);
  }

  void _flushPending(Map<String, dynamic> creationParams) {
    final pending = _pendingParams;
    _pendingParams = null;
    if (pending == null || _paramsEqual(pending, creationParams)) {
      _lastSent = creationParams;
      return;
    }
    _lastSent = pending;
    _channel?.invokeMethod('update', pending);
  }

  @override
  void didUpdateWidget(GlassSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sendUpdate();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sendUpdate();
  }

  @override
  void dispose() {
    _channel?.setMethodCallHandler(null);
    _channel = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (defaultTargetPlatform != TargetPlatform.iOS ||
        !GlassScope.visible(context)) {
      // Beyond Track gate: a Flutter blur twin while covered, so the
      // native surface cannot bleed or flash white over other pages.
      _channel = null;
      _lastSent = null;
      return ClipRRect(
        borderRadius: BorderRadius.circular(widget.cornerRadius),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: Container(
            decoration: BoxDecoration(
              color:
                  widget.tintColor ??
                  Theme.of(context).colorScheme.surfaceContainerHighest
                      .withValues(alpha: 0.72),
              borderRadius: BorderRadius.circular(widget.cornerRadius),
            ),
            child: widget.child,
          ),
        ),
      );
    }
    final params = _params(context);
    return Stack(
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: ClipRect(
              child: UiKitView(
                viewType: 'NativeGlassSurface',
                creationParams: params,
                creationParamsCodec: const StandardMessageCodec(),
                onPlatformViewCreated: (id) {
                  _channel = MethodChannel('NativeGlassSurface_$id');
                  _flushPending(params);
                },
              ),
            ),
          ),
        ),
        widget.child,
      ],
    );
  }
}
