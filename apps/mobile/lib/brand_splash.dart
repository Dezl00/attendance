import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Place once above the router. Signal ready when local startup resolves.
class BrandSplash extends StatefulWidget {
  const BrandSplash({super.key, required this.ready, required this.child});

  final bool ready;
  final Widget child;

  @override
  State<BrandSplash> createState() => _BrandSplashState();
}

class _BrandSplashState extends State<BrandSplash> {
  bool _minimumElapsed=false;
  Timer? _minimum;
  @override void initState(){super.initState();_minimum=Timer(const Duration(seconds:3),(){if(mounted){_minimumElapsed=true;_exitIfReady();}});}
  @override void dispose(){_minimum?.cancel();super.dispose();}
  bool _leaving = false;
  bool _finished = false;
  bool _markReady = false;
  bool _requestedMark = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_requestedMark) return;
    _requestedMark = true;
    precacheImage(const AssetImage('assets/brand/mark.png'), context).then((_) {
      if (!mounted) return;
      _markReady = true;
      _exitIfReady();
    });
  }

  @override
  void didUpdateWidget(covariant BrandSplash oldWidget) {
    super.didUpdateWidget(oldWidget);
    _exitIfReady();
  }

  void _exitIfReady() {
    if (!_minimumElapsed || !_markReady || !widget.ready || _leaving || _finished) return;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    setState(() {
      _leaving = true;
      _finished = reduceMotion;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Stack(fit: StackFit.expand, children: [
      ExcludeFocus(excluding: !_finished, child: ExcludeSemantics(
        excluding: !_finished,
        child: IgnorePointer(ignoring: !_finished, child: widget.child),
      )),
      if (!_finished)
        AnimatedOpacity(
          opacity: _leaving ? 0 : 1,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          onEnd: () { if (_leaving) setState(() => _finished = true); },
          child: ColoredBox(color: Theme.of(context).colorScheme.surface, child: const Center(child: _SplashMark())),
        ),
    ]);
  }
}

class BeyondLogo extends StatelessWidget {
  const BeyondLogo({super.key, this.width = 112});
  final double width;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Image.asset('assets/brand/${dark ? 'logo-dark' : 'logo'}.png',
        width: width, height: width * 54 / 161.85,
        fit: BoxFit.contain, semanticLabel: 'Beyond Attendance');
  }
}

class _SplashMark extends StatefulWidget {
  const _SplashMark();
  @override
  State<_SplashMark> createState() => _SplashMarkState();
}

class _SplashMarkState extends State<_SplashMark> with SingleTickerProviderStateMixin {
  // Both reference rotations return to their starting angle after 45 seconds.
  late final _turn = AnimationController(vsync: this, duration: const Duration(seconds: 45));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _turn.stop();
      _turn.value = 0;
    } else if (!_turn.isAnimating) {
      _turn.repeat();
    }
  }

  @override
  void dispose() { _turn.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Beyond Attendance',
    child: RepaintBoundary(child: SizedBox.square(dimension: 160, child: CustomPaint(
      painter: _Rings(_turn),
      child: Center(child: Image.asset('assets/brand/mark.png', width: 46, height: 52, fit: BoxFit.contain)),
    ))),
  );
}

class _Rings extends CustomPainter {
  _Rings(this.turn) : super(repaint: turn);
  final Animation<double> turn;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radians = turn.value * 2 * math.pi;
    final pen = Paint()..strokeWidth = 1.5..strokeCap = StrokeCap.round..style = PaintingStyle.stroke;
    pen.color = const Color(0xffa6c7eb);
    canvas.drawArc(Rect.fromCircle(center: center, radius: 67), -radians * 25, 285 / 67, false, pen);
    pen.color = const Color(0xff1766c4);
    canvas.drawArc(Rect.fromCircle(center: center, radius: 54), radians * 36, 210 / 54, false, pen);
  }

  @override
  bool shouldRepaint(_Rings oldDelegate) => oldDelegate.turn != turn;
}
