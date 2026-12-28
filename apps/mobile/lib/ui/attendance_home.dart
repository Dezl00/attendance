import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:native_glass_navbar/native_glass_navbar.dart'
    show BackSwipeExclusion;

/// Design tokens for the attendance home screen (iPhone).
abstract final class HomeColors {
  static const primary = Color(0xff0759ea);
  static const primaryBright = Color(0xff0759ea);
  static const navy = Color(0xff0b1f4d);
  static const primaryTint = Color(0xffe3ebfd);
  static const knobBlue = Color(0xff8fb4ff);
  static const surfaceGrey = Color(0xfff1f4f7);
  static const textMuted = Color(0xff4f5b69);
  static const dateText = Color(0xff35434f);
  static const mapBg = Color(0xffe3e9ef);
  static const warning = Color(0xffb45309);
  static const warningBg = Color(0xfffdebd5);
  static const warningText = Color(0xff8a4307);
  static const disabledBg = Color(0xffe5e9ed);
}

/// Double left chevron drawn for the slide knob.
class _DoubleChevronPainter extends CustomPainter {
  const _DoubleChevronPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final w = size.width, h = size.height;
    for (final offset in [0.0, w * 0.34]) {
      final path = Path()
        ..moveTo(offset + w * 0.42, h * 0.12)
        ..lineTo(offset + w * 0.1, h * 0.5)
        ..lineTo(offset + w * 0.42, h * 0.88);
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(_DoubleChevronPainter old) => old.color != color;
}

/// Single small chevron (14x20) used in the animated hint row.
class _ChevronPainter extends CustomPainter {
  const _ChevronPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final path = Path()
      ..moveTo(size.width * 0.72, size.height * 0.1)
      ..lineTo(size.width * 0.28, size.height * 0.5)
      ..lineTo(size.width * 0.72, size.height * 0.9);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_ChevronPainter old) => old.color != color;
}

/// Slide-to-confirm button. The knob starts on the right and is dragged
/// leftwards; releasing at 80% or more calls [onConfirm].
class SlideToConfirm extends StatefulWidget {
  const SlideToConfirm({
    super.key,
    required this.label,
    required this.trackColor,
    required this.labelColor,
    required this.knobColor,
    required this.enabled,
    required this.onConfirm,
    this.lockedCheck = false,
    this.busy = false,
  });

  final String label;
  final Color trackColor;
  final Color labelColor;
  final Color knobColor;
  final bool enabled;
  final bool lockedCheck;
  final bool busy;

  /// Returns true when the action succeeded and the knob may stay at the end.
  final Future<bool> Function() onConfirm;

  @override
  State<SlideToConfirm> createState() => _SlideToConfirmState();
}

class _SlideToConfirmState extends State<SlideToConfirm>
    with TickerProviderStateMixin {
  late final AnimationController _chevrons;
  late final AnimationController _spring;
  double _progress = 0;
  double _springFrom = 0;
  bool _dragging = false;
  bool _saving = false;

  bool get _interactive => widget.enabled && !widget.busy && !_saving;

  @override
  void initState() {
    super.initState();
    _chevrons = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );
    _spring = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    )..addListener(() {
        final curve = const Cubic(0.3, 1.9, 0.45, 1).transform(_spring.value);
        setState(() => _progress = _springFrom * (1 - curve));
      });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (reduceMotion || !widget.enabled) {
      _chevrons.stop();
    } else if (!_chevrons.isAnimating) {
      _chevrons.repeat();
    }
  }

  @override
  void didUpdateWidget(SlideToConfirm old) {
    super.didUpdateWidget(old);
    if (old.enabled != widget.enabled) didChangeDependencies();
  }

  @override
  void dispose() {
    _chevrons.dispose();
    _spring.dispose();
    super.dispose();
  }

  void _springBack() {
    if (MediaQuery.disableAnimationsOf(context)) {
      setState(() => _progress = 0);
      return;
    }
    _springFrom = _progress;
    _spring.forward(from: 0);
  }

  Future<void> _confirm() async {
    if (!_interactive) return;
    setState(() {
      _saving = true;
      _progress = 1;
    });
    var ok = false;
    try {
      ok = await widget.onConfirm();
    } catch (_) {
      ok = false;
    }
    if (!mounted) return;
    setState(() => _saving = false);
    if (!ok) _springBack();
  }

  @override
  Widget build(BuildContext context) {
    final showChevrons = widget.enabled && !widget.lockedCheck;
    // Slide knob: its pointers must not start the interactive
    // back swipe.
    return BackSwipeExclusion(
      child: Semantics(
      button: true,
      enabled: _interactive,
      label: widget.label,
      onTap: _interactive ? _confirm : null,
      child: LayoutBuilder(
        builder: (context, box) {
          final travel = math.max(0.0, box.maxWidth - 72);
          final dx = _progress * travel;
          final fade = (1 - _progress).clamp(0.0, 1.0);
          return Container(
            height: 72,
            decoration: BoxDecoration(
              color: widget.trackColor,
              borderRadius: BorderRadius.circular(36),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(36),
              child: Stack(
                children: [
                  if (_progress > 0)
                    PositionedDirectional(
                      start: 0,
                      top: 0,
                      bottom: 0,
                      width: dx + 64,
                      child: const ColoredBox(color: HomeColors.primaryBright),
                    ),
                  Center(
                    child: Opacity(
                      opacity: fade,
                      child: Text(
                        widget.label,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: widget.labelColor,
                        ),
                      ),
                    ),
                  ),
                  if (showChevrons)
                    PositionedDirectional(
                      end: 20,
                      top: 0,
                      bottom: 0,
                      child: Opacity(
                        opacity: fade,
                        child: AnimatedBuilder(
                          animation: _chevrons,
                          builder: (context, _) => Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              for (var i = 0; i < 3; i++)
                                Transform.translate(
                                  offset: Offset(
                                    _chevronShift(i, Directionality.of(context) == TextDirection.rtl),
                                    0,
                                  ),
                                  child: Opacity(
                                    opacity: _chevronOpacity(i),
                                    child: Transform(
                                      alignment: Alignment.center,
                                      transform: Matrix4.diagonal3Values(
                                        Directionality.of(context) == TextDirection.rtl ? 1 : -1,
                                        1,
                                        1,
                                      ),
                                      child: const CustomPaint(
                                        size: Size(14, 20),
                                        painter: _ChevronPainter(Colors.white),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  PositionedDirectional(
                    start: 8 + dx,
                    top: 8,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onHorizontalDragStart: _interactive
                          ? (_) {
                              _spring.stop();
                              setState(() => _dragging = true);
                            }
                          : null,
                      onHorizontalDragUpdate: _interactive
                          ? (details) {
                              // Drag leftwards only (towards the end side).
                              final rtl = Directionality.of(context) ==
                                  TextDirection.rtl;
                              final delta = rtl
                                  ? -details.primaryDelta!
                                  : details.primaryDelta!;
                              setState(() {
                                _progress = (_progress + delta / travel)
                                    .clamp(0.0, 1.0);
                              });
                            }
                          : null,
                      onHorizontalDragEnd: _interactive
                          ? (_) {
                              setState(() => _dragging = false);
                              if (_progress >= 0.8) {
                                _confirm();
                              } else {
                                _springBack();
                              }
                            }
                          : null,
                      onHorizontalDragCancel: _interactive
                          ? () {
                              setState(() => _dragging = false);
                              _springBack();
                            }
                          : null,
                      child: Container(
                        width: 56,
                        height: 56,
                        decoration: BoxDecoration(
                          color: widget.knobColor,
                          shape: BoxShape.circle,
                          boxShadow: _dragging
                              ? [
                                  BoxShadow(
                                    color: HomeColors.knobBlue
                                        .withValues(alpha: 0.35),
                                    spreadRadius: 8,
                                  ),
                                ]
                              : null,
                        ),
                        alignment: Alignment.center,
                        child: _saving || widget.busy
                            ? const SizedBox.square(
                                dimension: 24,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.6,
                                  color: HomeColors.navy,
                                ),
                              )
                            : widget.lockedCheck
                                ? const Icon(
                                    Icons.check_rounded,
                                    size: 30,
                                    color: HomeColors.navy,
                                  )
                                : Transform(
                                    alignment: Alignment.center,
                                    transform: Matrix4.diagonal3Values(
                                      Directionality.of(context) == TextDirection.rtl ? 1 : -1,
                                      1,
                                      1,
                                    ),
                                    child: const CustomPaint(
                                      size: Size(26, 26),
                                      painter: _DoubleChevronPainter(
                                        HomeColors.navy,
                                      ),
                                    ),
                                  ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
      ),
    );
  }

  double _phase(int index) =>
      (_chevrons.value - index * 0.15) % 1.0;

  double _chevronOpacity(int index) {
    if (!_chevrons.isAnimating) return 1;
    final phase = _phase(index);
    // 0.2 -> 1 -> 0.2 over the loop.
    return 0.2 + 0.8 * (1 - (phase * 2 - 1).abs());
  }

  double _chevronShift(int index, bool rtl) {
    if (!_chevrons.isAnimating) return 0;
    // Moves in the drag direction: leftwards in RTL, rightwards in LTR.
    final shift = 3 - 6 * _phase(index);
    return rtl ? shift : -shift;
  }
}

/// Animated check drawn with a CustomPainter.
class _CheckPainter extends CustomPainter {
  const _CheckPainter(this.progress);
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final path = Path()
      ..moveTo(size.width * 0.24, size.height * 0.53)
      ..lineTo(size.width * 0.43, size.height * 0.72)
      ..lineTo(size.width * 0.78, size.height * 0.3);
    final metric = path.computeMetrics().first;
    canvas.drawPath(
      metric.extractPath(0, metric.length * progress.clamp(0.0, 1.0)),
      paint,
    );
  }

  @override
  bool shouldRepaint(_CheckPainter old) => old.progress != progress;
}

class _SuccessOverlay extends StatefulWidget {
  const _SuccessOverlay({required this.title, this.subtitle});
  final String title;
  final String? subtitle;

  @override
  State<_SuccessOverlay> createState() => _SuccessOverlayState();
}

class _SuccessOverlayState extends State<_SuccessOverlay>
    with TickerProviderStateMixin {
  late final AnimationController _pop;
  late final AnimationController _check;
  late final AnimationController _ripple;
  Timer? _dismiss;

  @override
  void initState() {
    super.initState();
    _pop = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 450),
    );
    _check = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
    );
    _ripple = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 1),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      HapticFeedback.lightImpact();
      if (MediaQuery.disableAnimationsOf(context)) {
        _pop.value = 1;
        _check.value = 1;
      } else {
        _pop.forward();
        Future<void>.delayed(const Duration(milliseconds: 250), () {
          if (mounted) _check.forward();
        });
        _ripple.repeat(count: 2);
      }
      _dismiss = Timer(const Duration(milliseconds: 2400), _close);
    });
  }

  void _close() {
    if (mounted) Navigator.of(context).pop();
  }

  @override
  void dispose() {
    _dismiss?.cancel();
    _pop.dispose();
    _check.dispose();
    _ripple.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _close,
      child: ColoredBox(
        color: HomeColors.navy.withValues(alpha: 0.92),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox.square(
                dimension: 128,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    AnimatedBuilder(
                      animation: _ripple,
                      builder: (context, _) {
                        final value = _ripple.value;
                        return Transform.scale(
                          scale: 1 + 0.9 * value,
                          child: Container(
                            width: 128,
                            height: 128,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: HomeColors.primaryBright.withValues(
                                  alpha: 0.6 * (1 - value),
                                ),
                                width: 3,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                    AnimatedBuilder(
                      animation: _pop,
                      builder: (context, child) => Transform.scale(
                        scale: 0.4 +
                            0.6 *
                                const Cubic(0.3, 1.8, 0.5, 1)
                                    .transform(_pop.value),
                        child: child,
                      ),
                      child: Container(
                        width: 128,
                        height: 128,
                        decoration: const BoxDecoration(
                          color: HomeColors.primaryBright,
                          shape: BoxShape.circle,
                        ),
                        alignment: Alignment.center,
                        child: AnimatedBuilder(
                          animation: _check,
                          builder: (context, _) => CustomPaint(
                            size: const Size(68, 68),
                            painter: _CheckPainter(_check.value),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              Text(
                widget.title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily:
                      Theme.of(context).textTheme.bodyMedium?.fontFamily,
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                  decoration: TextDecoration.none,
                ),
              ),
              if (widget.subtitle != null) ...[
                const SizedBox(height: 8),
                Text(
                  widget.subtitle!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily:
                        Theme.of(context).textTheme.bodyMedium?.fontFamily,
                    fontSize: 15,
                    color: Colors.white,
                    decoration: TextDecoration.none,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Shows the success overlay once. Call only after the server confirms.
Future<void> showSuccessOverlay(
  BuildContext context, {
  required String title,
  String? subtitle,
}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: false,
    barrierColor: Colors.transparent,
    transitionDuration: Duration.zero,
    pageBuilder: (context, _, __) =>
        _SuccessOverlay(title: title, subtitle: subtitle),
  );
}
