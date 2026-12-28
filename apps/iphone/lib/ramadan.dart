import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:native_glass_navbar/native_glass_navbar.dart';

import 'brand_splash.dart';
import 'data/api.dart';
import 'data/session.dart';
import 'i18n.dart';
import 'ui/common.dart';

/// Ramadan mode, controlled centrally by the owner only.
///
/// Two server flags (app/version): ramadan_icon and ramadan_splash.
/// The app reads them on open and on every resume, caches the last
/// known values on device (offline keeps the last state), applies
/// the alternate icon immediately when it changes (Android silently,
/// iOS with the one system confirmation), and shows the Ramadan
/// splash from the next cold open after the flag turns on.
class RamadanSync with WidgetsBindingObserver {
  RamadanSync._();
  static final RamadanSync instance = RamadanSync._();

  static const _storage = FlutterSecureStorage();
  static const _iconKey = 'beyond:ramadan-icon';
  static const _splashKey = 'beyond:ramadan-splash';
  static const _channel = MethodChannel('beyond/app_icon');

  bool _started = false;
  bool _checking = false;
  DateTime? _lastCheck;

  /// True while the owner toggles are syncing an optimistic change.
  /// A resume check must not overwrite the just-applied local state
  /// with the server's not-yet-updated values.
  bool _optimisticHold = false;
  void setOptimisticHold(bool hold) => _optimisticHold = hold;

  /// Last known splash flag, read before the first frame so the
  /// splash decision never waits on the network.
  static Future<bool> cachedSplash() async {
    try {
      return await _storage.read(key: _splashKey) == '1';
    } catch (_) {
      return false;
    }
  }

  /// Last known flags from cache, so the owner toggles can show
  /// their state instantly instead of waiting for the network.
  static Future<({bool? icon, bool? splash})> cachedFlags() async {
    try {
      final icon = await _storage.read(key: _iconKey);
      final splash = await _storage.read(key: _splashKey);
      return (
        icon: icon == null ? null : icon == '1',
        splash: splash == null ? null : splash == '1',
      );
    } catch (_) {
      return (icon: null, splash: null);
    }
  }

  bool? _pendingIcon;
  bool? _pendingSplash;
  bool _applying = false;

  /// Apply a flag change on this device right now, without any
  /// network round trip: the splash cache updates for the next
  /// cold open and the alternate icon switches immediately.
  /// Rapid calls coalesce — only the latest queued state applies.
  Future<void> applyLocal({bool? icon, bool? splash}) async {
    if (icon != null) _pendingIcon = icon;
    if (splash != null) _pendingSplash = splash;
    if (_applying) return;
    _applying = true;
    try {
      while (_pendingIcon != null || _pendingSplash != null) {
        final nextIcon = _pendingIcon;
        final nextSplash = _pendingSplash;
        _pendingIcon = null;
        _pendingSplash = null;
        await _applyNow(icon: nextIcon, splash: nextSplash);
      }
    } finally {
      _applying = false;
    }
  }

  Future<void> _applyNow({bool? icon, bool? splash}) async {
    if (splash != null) {
      try {
        await _storage.write(key: _splashKey, value: splash ? '1' : '0');
      } catch (_) {}
    }
    if (icon == null) return;
    String? cachedIcon;
    try {
      cachedIcon = await _storage.read(key: _iconKey);
    } catch (_) {}
    if (cachedIcon == (icon ? '1' : '0')) return;
    // Throws when the native switch fails (e.g. the iOS system
    // prompt is declined); the cache stays untouched so the next
    // check retries instead of believing a switch that never ran.
    await _channel.invokeMethod('setRamadanIcon', {'enabled': icon});
    try {
      await _storage.write(key: _iconKey, value: icon ? '1' : '0');
    } catch (_) {}
  }

  void start() {
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    unawaited(check());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(check());
  }

  Future<void> check({bool force = false}) async {
    if (_checking || _optimisticHold) return;
    final now = DateTime.now();
    if (!force &&
        _lastCheck != null &&
        now.difference(_lastCheck!).inSeconds < 20) {
      return;
    }
    _checking = true;
    _lastCheck = now;
    try {
      final data = await Api(apiOrigin).uncachedJson('app/version') as Json;
      // An optimistic toggle landed while this fetch was in flight;
      // its background sync owns the state now, not this stale read.
      if (_optimisticHold) return;
      final icon = data['ramadan_icon'] == true;
      final splash = data['ramadan_splash'] == true;
      String? cachedIcon;
      try {
        cachedIcon = await _storage.read(key: _iconKey);
      } catch (_) {}
      // Apply immediately on change; also apply on first known state
      // when it differs from the default icon.
      if (cachedIcon != (icon ? '1' : '0')) {
        try {
          await _channel.invokeMethod('setRamadanIcon', {'enabled': icon});
        } catch (_) {
          // Native side unavailable (tests/desktop): keep the cache
          // untouched so the next check retries the switch.
          return;
        }
      }
      try {
        await _storage.write(key: _iconKey, value: icon ? '1' : '0');
        await _storage.write(key: _splashKey, value: splash ? '1' : '0');
      } catch (_) {}
    } catch (_) {
      // Offline: last known state stays applied.
    } finally {
      _checking = false;
    }
  }
}

/// Instant-then-sync state for the owner toggles.
///
/// A tap flips the switch and applies locally in the same moment;
/// the server sync runs in the background and never blocks the UI.
/// Rapid taps coalesce: while a sync is in flight only the latest
/// desired state is sent next, so requests never land out of order.
/// If the sync fails with no newer state queued, the switch and
/// the local apply revert to the last server-confirmed state and
/// the error is surfaced — local and server never silently differ.
// [ramadan-toggle-controller]
class RamadanToggleController {
  RamadanToggleController({
    required this.send,
    required this.apply,
    required this.onChanged,
    required this.onError,
    this.onSyncingChanged,
  });

  /// Persist the desired flags on the server.
  final Future<void> Function(bool? icon, bool? splash) send;

  /// Apply the desired flags on this device immediately.
  final Future<void> Function(bool? icon, bool? splash) apply;

  /// The visible state changed; rebuild now.
  final VoidCallback onChanged;

  /// A sync failed and the state was reverted.
  final void Function(Object error) onError;

  final void Function(bool syncing)? onSyncingChanged;

  bool? icon;
  bool? splash;
  bool? _confirmedIcon;
  bool? _confirmedSplash;
  bool _syncing = false;
  bool _touched = false;
  Completer<void>? _settled;

  bool get syncing => _syncing;

  /// Completes when no sync is in flight. Mainly for tests.
  Future<void> get settled => _settled?.future ?? Future<void>.value();

  /// Initial state from cache or server. Ignored once the owner
  /// has tapped, so a late load never overwrites a fresh choice.
  void seed({bool? icon, bool? splash}) {
    if (_touched) return;
    if (icon != null) {
      this.icon = icon;
      _confirmedIcon = icon;
    }
    if (splash != null) {
      this.splash = splash;
      _confirmedSplash = splash;
    }
    onChanged();
  }

  /// Flip instantly, apply locally instantly, sync in background.
  void set({bool? icon, bool? splash}) {
    _touched = true;
    if (icon != null) this.icon = icon;
    if (splash != null) this.splash = splash;
    onChanged();
    unawaited(apply(icon, splash).catchError((_) {}));
    if (_syncing) return;
    _syncing = true;
    _settled = Completer<void>();
    onSyncingChanged?.call(true);
    unawaited(_run());
  }

  Future<void> _run() async {
    try {
      while (true) {
        final sentIcon = icon;
        final sentSplash = splash;
        try {
          await send(sentIcon, sentSplash);
        } catch (e) {
          if (icon != sentIcon || splash != sentSplash) {
            // A newer choice is queued; sync that instead of
            // reverting over the owner's latest tap.
            continue;
          }
          icon = _confirmedIcon;
          splash = _confirmedSplash;
          onChanged();
          unawaited(apply(icon, splash).catchError((_) {}));
          onError(e);
          return;
        }
        _confirmedIcon = sentIcon;
        _confirmedSplash = sentSplash;
        if (icon == sentIcon && splash == sentSplash) return;
        // Tapped again mid-sync: loop sends only the latest state.
      }
    } finally {
      _syncing = false;
      onSyncingChanged?.call(false);
      _settled?.complete();
    }
  }
}
// [/ramadan-toggle-controller]

/// Owner-only toggles shown in the account settings section.
/// The server rejects changes from anyone but the owner.
class RamadanOwnerToggles extends StatefulWidget {
  const RamadanOwnerToggles({super.key, required this.session});
  final Session session;

  @override
  State<RamadanOwnerToggles> createState() => _RamadanOwnerTogglesState();
}

class _RamadanOwnerTogglesState extends State<RamadanOwnerToggles> {
  late final RamadanToggleController _controller;
  bool _applyFailed = false;

  @override
  void initState() {
    super.initState();
    _controller = RamadanToggleController(
      send: (icon, splash) async {
        await widget.session.api.json(
          'app/ramadan-settings',
          method: 'PATCH',
          body: {
            'ramadan_icon': ?icon,
            'ramadan_splash': ?splash,
          },
        );
      },
      apply: (icon, splash) async {
        try {
          await RamadanSync.instance.applyLocal(icon: icon, splash: splash);
        } catch (_) {
          // Native icon switch failed (e.g. iOS prompt declined):
          // reconcile from the server once the sync settles, which
          // retries the switch against the confirmed state.
          _applyFailed = true;
          rethrow;
        }
      },
      onChanged: () {
        if (mounted) setState(() {});
      },
      onError: (e) {
        if (mounted) notify(context, issue(context, e));
      },
      onSyncingChanged: (syncing) {
        RamadanSync.instance.setOptimisticHold(syncing);
        if (!syncing && _applyFailed) {
          _applyFailed = false;
          unawaited(RamadanSync.instance.check(force: true));
        }
      },
    );
    _load();
  }

  Future<void> _load() async {
    // Cached state first so the switches are live instantly,
    // then the server refreshes them in the background.
    final cached = await RamadanSync.cachedFlags();
    if (!mounted) return;
    _controller.seed(icon: cached.icon, splash: cached.splash);
    try {
      final data =
          await widget.session.api.uncachedJson('app/version') as Json;
      if (!mounted) return;
      _controller.seed(
        icon: data['ramadan_icon'] == true,
        splash: data['ramadan_splash'] == true,
      );
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    Widget row(String title, bool? value, ValueChanged<bool> onChanged) =>
        ListTile(
          leading: const Icon(Icons.nightlight_round_outlined),
          title: Text(title),
          trailing: GlassSwitch(
            value: value ?? false,
            semanticLabel: title,
            // Never disabled while syncing: taps are instant and
            // coalesce into the latest state.
            onChanged: value == null ? null : onChanged,
          ),
        );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        row(ar ? 'عرض أيقونة رمضان' : 'Show Ramadan icon', _controller.icon,
            (v) => _controller.set(icon: v)),
        row(ar ? 'عرض شاشة رمضان' : 'Show Ramadan screen',
            _controller.splash, (v) => _controller.set(splash: v)),
      ],
    );
  }
}

/// شاشة بداية رمضان: فوانيس وهلال ونجوم ومسجد. بتحل محل شاشة
/// البداية الأصلية بالكامل وبنفس مدتها (2.5 ثانية)، مش بتتعرض قبلها.
class RamadanSplashScreen extends StatefulWidget {
  const RamadanSplashScreen(
      {super.key, required this.ready, required this.onFinished});

  /// Startup resolved (session or error), same gate as BrandSplash.
  final bool ready;

  /// بتتنادى لما الحركة تخلص والجاهزية توصل، أيهما أخير.
  final VoidCallback onFinished;

  @override
  State<RamadanSplashScreen> createState() => _RamadanSplashScreenState();
}

class _RamadanSplashScreenState extends State<RamadanSplashScreen>
    with SingleTickerProviderStateMixin {
  static const _duration = Duration(milliseconds: 2500);

  late final AnimationController _controller =
      AnimationController(vsync: this, duration: _duration);

  bool _announced = false;

  void _announce() {
    if (_announced || !widget.ready || !_controller.isCompleted) return;
    _announced = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onFinished();
    });
  }

  @override
  void initState() {
    super.initState();
    _controller.forward().whenComplete(_announce);
  }

  @override
  void didUpdateWidget(RamadanSplashScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    _announce();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // لو المستخدم موقف الحركة في الجهاز نعرض الشكل النهائي ثابت.
    final still = MediaQuery.of(context).disableAnimations;
    return Scaffold(
      backgroundColor: const Color(0xFF060B20),
      body: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final t =
              still ? 2.5 : _controller.value * _duration.inMilliseconds / 1000;
          // Logo + name move exactly as in BrandSplash (2.5s intro):
          // mark lifts 22, "Beyond" then "Attendance" fade/rise in.
          final intro = (t / 2.5).clamp(0.0, 1.0).toDouble();
          double phase(double start, double end) => still
              ? 1.0
              : Curves.easeOutCubic
                  .transform(((intro - start) / (end - start)).clamp(0.0, 1.0));
          final lift = phase(.30, .55);
          final first = phase(.37, .61);
          final second = phase(.47, .73);
          final kareem = phase(.60, .85);
          Widget word(String value, FontWeight weight, double visibility) =>
              Opacity(
                opacity: visibility,
                child: Transform.translate(
                  offset: Offset(0, 10 * (1 - visibility)),
                  child: Text(value,
                      style: TextStyle(
                          fontFamily: 'IBM Plex Sans',
                          fontSize: 23,
                          fontWeight: weight,
                          color: Colors.white,
                          decoration: TextDecoration.none)),
                ),
              );
          return Stack(fit: StackFit.expand, children: [
            CustomPaint(
              size: Size.infinite,
              painter: _RamadanPainter(t, still),
            ),
            Center(
              child: SizedBox(
                height: 264,
                width: 280,
                child: Stack(alignment: Alignment.center, children: [
                  Transform.translate(
                      offset: Offset(0, -44 - 22 * lift),
                      child: const SplashMark()),
                  Positioned(
                    bottom: 39,
                    left: 0,
                    right: 0,
                    child: Directionality(
                      textDirection: TextDirection.ltr,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          word('Beyond', FontWeight.w600, first),
                          const SizedBox(width: 3),
                          word('Attendance', FontWeight.w400, second),
                        ]),
                      ),
                    ),
                  ),
                  Positioned(
                    bottom: 0,
                    left: 0,
                    right: 0,
                    child: Opacity(
                      opacity: kareem,
                      child: Transform.translate(
                        offset: Offset(0, 10 * (1 - kareem)),
                        child: const Text(
                          'رمضان كريم',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontFamily: 'IBM Plex Sans Arabic',
                              fontSize: 20,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFFFFD36A),
                              decoration: TextDecoration.none),
                        ),
                      ),
                    ),
                  ),
                ]),
              ),
            ),
          ]);
        },
      ),
    );
  }
}

class _RamadanPainter extends CustomPainter {
  _RamadanPainter(this.t, this.still);

  /// الوقت بالثواني.
  final double t;
  final bool still;

  static const _soft = Cubic(0.22, 1, 0.36, 1);
  static const _bounce = Cubic(0.34, 1.3, 0.64, 1);

  double _progress(double delay, double duration, Curve curve) {
    if (still) return 1;
    final x = ((t - delay) / duration).clamp(0.0, 1.0).toDouble();
    return curve.transform(x);
  }

  void _draw(Canvas canvas, Path path,
      {Color? fill, Color? stroke, double width = 1, bool round = false}) {
    if (fill != null) canvas.drawPath(path, Paint()..color = fill);
    if (stroke != null) {
      canvas.drawPath(
        path,
        Paint()
          ..color = stroke
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..strokeJoin = round ? StrokeJoin.round : StrokeJoin.miter,
      );
    }
  }

  void _layer(Canvas canvas, double dy, double opacity, VoidCallback paint) {
    canvas.saveLayer(
      null,
      Paint()
        ..color = Color.fromRGBO(0, 0, 0, opacity.clamp(0.0, 1.0).toDouble()),
    );
    canvas.translate(0, dy);
    paint();
    canvas.restore();
  }

  void _rise(Canvas canvas, double delay, VoidCallback paint) {
    final p = _progress(delay, 0.9, _soft);
    _layer(canvas, 80 * (1 - p), p, paint);
  }

  void _drop(Canvas canvas, double delay, VoidCallback paint) {
    final p = _progress(delay, 0.6, _soft);
    _layer(canvas, -60 * (1 - p), p, paint);
  }

  void _lantern(Canvas canvas, double delay, VoidCallback paint) {
    final p = _progress(delay, 0.9, _bounce);
    canvas.save();
    canvas.translate(0, -240 * (1 - p));
    paint();
    canvas.restore();
  }

  void _swing(Canvas canvas, double x, double delay, VoidCallback paint) {
    final angle = still
        ? 0.0
        : 4 * math.pi / 180 * math.sin(2 * math.pi * math.max(t - delay, 0) / 1.8);
    canvas.save();
    canvas.translate(x, 0);
    canvas.rotate(angle);
    canvas.translate(-x, 0);
    paint();
    canvas.restore();
  }

  void _twinkle(Canvas canvas, double offset, VoidCallback paint) {
    final opacity =
        still ? 1.0 : 0.575 + 0.425 * math.cos(2 * math.pi * (t + offset) / 1.8);
    _layer(canvas, 0, opacity, paint);
  }

  void _star(Canvas canvas, double cx, double cy, double r, double offset) {
    _twinkle(canvas, offset, () {
      final p = Path();
      for (var i = 0; i < 8; i++) {
        final rad = i.isEven ? r : r * 0.32;
        final a = -math.pi / 2 + i * math.pi / 4;
        final x = cx + rad * math.cos(a), y = cy + rad * math.sin(a);
        i == 0 ? p.moveTo(x, y) : p.lineTo(x, y);
      }
      _draw(canvas, p..close(), fill: const Color(0xFFFFE39A));
    });
  }

  void _lanternShape(Canvas canvas, double x, double top, double scale) {
    _draw(canvas, Path()..moveTo(x, 0)..lineTo(x, top),
        stroke: const Color(0xFFD9A63E), width: 2);
    canvas.save();
    canvas.translate(x, top);
    canvas.scale(scale);
    _draw(
        canvas,
        Path()
          ..moveTo(-18, 24)
          ..quadraticBezierTo(-17, 2, 0, 0)
          ..quadraticBezierTo(17, 2, 18, 24)
          ..close(),
        fill: const Color(0xFFE8B54A),
        stroke: const Color(0xFFE8B54A),
        width: 3,
        round: true);
    _draw(
        canvas,
        Path()
          ..moveTo(-18, 30)
          ..lineTo(18, 30)
          ..lineTo(24, 58)
          ..lineTo(14, 80)
          ..lineTo(-14, 80)
          ..lineTo(-24, 58)
          ..close(),
        fill: const Color(0x59FFD873),
        stroke: const Color(0xFFE8B54A),
        width: 3,
        round: true);
    _draw(
        canvas,
        Path()
          ..moveTo(-7, 30)
          ..lineTo(-10, 58)
          ..lineTo(-6, 80)
          ..moveTo(7, 30)
          ..lineTo(10, 58)
          ..lineTo(6, 80),
        stroke: const Color(0xFFE8B54A),
        width: 2,
        round: true);
    _draw(
        canvas,
        Path()
          ..moveTo(-16, 86)
          ..lineTo(16, 86)
          ..lineTo(10, 98)
          ..lineTo(-10, 98)
          ..close(),
        fill: const Color(0xFFE8B54A),
        stroke: const Color(0xFFE8B54A),
        width: 3,
        round: true);
    canvas.restore();
  }

  void _dome(Canvas canvas, double cx, double baseY, double w, double h,
      Color fill) {
    _draw(
        canvas,
        Path()
          ..moveTo(cx - w / 2, baseY)
          ..cubicTo(cx - w * 0.62, baseY - h * 0.55, cx - w * 0.14,
              baseY - h * 0.72, cx, baseY - h)
          ..cubicTo(cx + w * 0.14, baseY - h * 0.72, cx + w * 0.62,
              baseY - h * 0.55, cx + w / 2, baseY)
          ..close(),
        fill: fill,
        stroke: const Color(0x992B3A78),
        width: 1.2);
    _draw(canvas, Path()..moveTo(cx, baseY - h)..lineTo(cx, baseY - h - 6),
        stroke: const Color(0xFF2B3A78), width: 1.4);
    canvas.save();
    canvas.translate(cx, baseY - h - 9);
    _draw(
        canvas,
        Path()
          ..moveTo(0.9, -3)
          ..arcToPoint(const Offset(3, 1.65),
              radius: const Radius.elliptical(3, 3),
              largeArc: true,
              clockwise: false)
          ..arcToPoint(const Offset(0.9, -3),
              radius: const Radius.elliptical(2.4, 2.4),
              largeArc: false,
              clockwise: true)
          ..close(),
        fill: const Color(0xFF2B3A78));
    canvas.restore();
  }

  void _window(Canvas canvas, double cx, double top, double w, double h,
      double opacity, double offset) {
    _twinkle(canvas, offset, () {
      _draw(
          canvas,
          Path()
            ..moveTo(cx - w / 2, top + h)
            ..lineTo(cx - w / 2, top + h * 0.35)
            ..quadraticBezierTo(cx - w / 2, top, cx, top)
            ..quadraticBezierTo(cx + w / 2, top, cx + w / 2, top + h * 0.35)
            ..lineTo(cx + w / 2, top + h)
            ..close(),
          fill: Color.fromRGBO(0xFF, 0xD3, 0x6A, opacity));
    });
  }

  void _minaret(Canvas canvas, double cx, double baseY, double height,
      Color fill) {
    final top = baseY - height;
    _draw(canvas, Path()..addRect(Rect.fromLTWH(cx - 7, top + 34, 14, height - 34)),
        fill: fill);
    _draw(canvas, Path()..addRect(Rect.fromLTWH(cx - 5.5, top + 2, 11, 34)),
        fill: fill);
    for (final y in [top + 30, top + 62]) {
      _draw(
          canvas,
          Path()
            ..moveTo(cx - 13, y)
            ..lineTo(cx + 13, y)
            ..lineTo(cx + 13, y + 4)
            ..lineTo(cx + 8, y + 10)
            ..lineTo(cx - 8, y + 10)
            ..lineTo(cx - 13, y + 4)
            ..close(),
          fill: fill,
          stroke: const Color(0x992B3A78),
          width: 1);
    }
    _dome(canvas, cx, top + 2, 16, 20, fill);
    _window(canvas, cx, top + 48, 4, 11, 0.9, cx / 100);
    _window(canvas, cx, top + 88, 4, 12, 0.9, cx / 90);
    _window(canvas, cx, top + 124, 4, 12, 0.6, cx / 80);
  }

  void _palm(Canvas canvas, double x, double baseY, double h, bool flip) {
    final s = flip ? -1.0 : 1.0;
    final topY = baseY - h;
    _draw(
        canvas,
        Path()
          ..moveTo(x, baseY)
          ..quadraticBezierTo(x + 4 * s, baseY - h * 0.5, x + 9 * s, topY)
          ..lineTo(x + 13 * s, topY)
          ..quadraticBezierTo(x + 8 * s, baseY - h * 0.5, x + 8 * s, baseY)
          ..close(),
        fill: const Color(0xFF040818));
    for (final (dx, dy) in [
      (-34.0, 10.0),
      (-28.0, -12.0),
      (-8.0, -24.0),
      (16.0, -22.0),
      (32.0, -6.0),
      (34.0, 16.0),
    ]) {
      _draw(
          canvas,
          Path()
            ..moveTo(x + 11 * s, topY)
            ..quadraticBezierTo(
                x + (11 + dx * 0.55) * s, topY + dy - 4, x + (11 + dx) * s,
                topY + dy + 10)
            ..quadraticBezierTo(
                x + (11 + dx * 0.55) * s, topY + dy + 3, x + 11 * s, topY + 4)
            ..close(),
          fill: const Color(0xFF040818));
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF060B20), Color(0xFF111C45)],
        ).createShader(rect),
    );

    // التصميم مرسوم على عرض 390، والمسجد ملزوق في أسفل الشاشة.
    final scale = size.width / 390;
    final bottomShift = size.height / scale - 844;
    canvas.save();
    canvas.scale(scale);
    _star(canvas, 52, 230, 7, 0);
    _star(canvas, 340, 285, 6, 0.53);
    _star(canvas, 300, 590, 8, 1.06);
    _star(canvas, 80, 640, 5, 1.59);
    _star(canvas, 205, 90, 6, 0.32);
    for (final (x, y, o) in [(130.0, 180.0, 0.85), (355.0, 460.0, 1.38), (40.0, 480.0, 0.11)]) {
      _twinkle(canvas, o, () {
        _draw(canvas,
            Path()..addOval(Rect.fromCircle(center: Offset(x, y), radius: 2)),
            fill: const Color(0xFFFFE39A));
      });
    }
    _drop(canvas, 0.1, () {
      _draw(
          canvas,
          Path()
            ..moveTo(314, 92)
            ..arcToPoint(const Offset(352, 149),
                radius: const Radius.elliptical(40, 40),
                largeArc: true,
                clockwise: false)
            ..arcToPoint(const Offset(314, 92),
                radius: const Radius.elliptical(33, 33),
                largeArc: false,
                clockwise: true)
            ..close(),
          fill: const Color(0xFFEDBD55));
    });
    _lantern(canvas, 0, () {
      _swing(canvas, 62, 0.9, () => _lanternShape(canvas, 62, 70, 0.95));
    });
    _lantern(canvas, 0.15, () {
      _swing(canvas, 128, 1.05, () => _lanternShape(canvas, 128, 30, 0.65));
    });

    // طبقة المسجد الخلفية
    canvas.save();
    canvas.translate(0, bottomShift);
    _rise(canvas, 0.1, () {
      _draw(
          canvas,
          Path()
            ..moveTo(0, 844)
            ..lineTo(0, 752)..lineTo(20, 752)..lineTo(20, 736)
            ..lineTo(58, 736)..lineTo(58, 752)..lineTo(84, 752)
            ..lineTo(84, 742)..lineTo(128, 742)..lineTo(128, 760)
            ..lineTo(262, 760)..lineTo(262, 740)..lineTo(306, 740)
            ..lineTo(306, 754)..lineTo(332, 754)..lineTo(332, 732)
            ..lineTo(372, 732)..lineTo(372, 750)..lineTo(390, 750)
            ..lineTo(390, 844)
            ..close(),
          fill: const Color(0xFF1D2B66));
      _dome(canvas, 39, 736, 31, 34, const Color(0xFF1D2B66));
      _dome(canvas, 106, 742, 36, 40, const Color(0xFF1D2B66));
      _dome(canvas, 284, 740, 36, 40, const Color(0xFF1D2B66));
      _dome(canvas, 352, 732, 31, 34, const Color(0xFF1D2B66));
      for (final (x, top) in [(14.0, 675.0), (146.0, 661.0), (244.0, 661.0), (376.0, 671.0)]) {
        _draw(canvas, Path()..addRect(Rect.fromLTWH(x - 3, top + 15, 6, 844 - top - 15)),
            fill: const Color(0xFF1D2B66));
        _draw(canvas, Path()..addRect(Rect.fromLTWH(x - 7, top + 37, 14, 4)),
            fill: const Color(0xFF1D2B66));
        _dome(canvas, x, top + 16, 17, 16, const Color(0xFF1D2B66));
      }
      _window(canvas, 39, 739, 6, 11, 1, 0.2);
      _window(canvas, 106, 747, 6, 11, 1, 1.1);
      _window(canvas, 284, 745, 6, 11, 1, 0.6);
      _window(canvas, 352, 737, 6, 11, 1, 1.4);
    });
    canvas.restore();

    // طبقة المسجد الأمامية
    canvas.save();
    canvas.translate(0, bottomShift);
    _rise(canvas, 0.2, () {
      const fill = Color(0xFF0E1742);
      _minaret(canvas, 58, 844, 234, fill);
      _minaret(canvas, 332, 844, 234, fill);
      _dome(canvas, 128, 748, 46, 54, fill);
      _dome(canvas, 262, 748, 46, 54, fill);
      _draw(canvas, Path()..addRect(const Rect.fromLTWH(100, 746, 56, 98)), fill: fill);
      _draw(canvas, Path()..addRect(const Rect.fromLTWH(234, 746, 56, 98)), fill: fill);
      _dome(canvas, 195, 718, 96, 100, fill);
      _draw(canvas, Path()..addRect(const Rect.fromLTWH(143, 716, 104, 128)), fill: fill);
      _draw(
          canvas,
          Path()
            ..moveTo(141, 718)..lineTo(249, 718)
            ..moveTo(98, 748)..lineTo(158, 748)
            ..moveTo(232, 748)..lineTo(292, 748),
          stroke: const Color(0xFF2B3A78),
          width: 2);
      for (var i = 0; i < 6; i++) {
        _window(canvas, 155.0 + i * 16, 725, 8, 15, 0.9, i * 0.3);
      }
      for (final x in [113.0, 128.0, 143.0, 247.0, 262.0, 277.0]) {
        _window(canvas, x, 755, 9, 17, 0.75, x / 120);
      }
      _draw(
          canvas,
          Path()
            ..moveTo(167, 812)
            ..lineTo(167, 768)
            ..quadraticBezierTo(167, 750, 195, 736)
            ..quadraticBezierTo(223, 750, 223, 768)
            ..lineTo(223, 812)
            ..close(),
          fill: const Color(0xFF142056),
          stroke: const Color(0xFF2B3A78),
          width: 1.6);
      _draw(
          canvas,
          Path()
            ..moveTo(179, 812)
            ..lineTo(179, 778.4)
            ..quadraticBezierTo(179, 760.8, 195, 756)
            ..quadraticBezierTo(211, 760.8, 211, 778.4)
            ..lineTo(211, 812)
            ..close(),
          fill: const Color(0xF2FFD36A));
      _draw(
          canvas,
          Path()
            ..moveTo(195, 757)..lineTo(195, 812)
            ..moveTo(187, 812)..lineTo(187, 776)
            ..moveTo(203, 812)..lineTo(203, 776),
          stroke: fill,
          width: 1.6);
    });
    canvas.restore();

    // السور والنخيل
    canvas.save();
    canvas.translate(0, bottomShift);
    _rise(canvas, 0.3, () {
      final wall = Path()..moveTo(0, 844)..lineTo(0, 806);
      for (var x = 0.0; x < 380; x += 19) {
        wall
          ..lineTo(x + 6, 806)..lineTo(x + 6, 800)..lineTo(x + 13, 800)
          ..lineTo(x + 13, 806)..lineTo(x + 19, 806);
      }
      _draw(canvas, wall..lineTo(390, 806)..lineTo(390, 844)..close(),
          fill: const Color(0xFF070D28));
      for (var i = 0; i < 10; i++) {
        final x = 18.0 + i * 32;
        if (x > 150 && x < 240) continue;
        _window(canvas, x, 816, 11, 20, 0.55, i * 0.2);
      }
      _draw(
          canvas,
          Path()
            ..moveTo(175, 844)..lineTo(187, 812)..lineTo(203, 812)
            ..lineTo(215, 844)..close(),
          fill: const Color(0x402B3A78));
      _palm(canvas, 16, 812, 88, false);
      _palm(canvas, 366, 812, 88, true);
      _palm(canvas, 84, 812, 52, false);
      _palm(canvas, 298, 812, 52, true);
    });
    canvas.restore();
    canvas.restore();
  }

  @override
  bool shouldRepaint(_RamadanPainter old) => old.t != t || old.still != still;
}
