import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Place once above the router. Signal ready when local startup resolves.
class BrandSplash extends StatefulWidget {
  const BrandSplash({super.key, required this.ready, required this.child, this.onFinished});

  final bool ready;
  final Widget child;
  final VoidCallback? onFinished;

  @override
  State<BrandSplash> createState() => _BrandSplashState();
}

class _BrandSplashState extends State<BrandSplash> with SingleTickerProviderStateMixin {
  bool announced=false;
  void announce(){
    if(announced || !widget.ready || !intro.isCompleted)return;
    announced=true;
    WidgetsBinding.instance.addPostFrameCallback((_){if(mounted)widget.onFinished?.call();});
  }
  @override void didUpdateWidget(BrandSplash oldWidget){super.didUpdateWidget(oldWidget);announce();}
  late final AnimationController intro=AnimationController(vsync:this,
    duration:const Duration(milliseconds:2500),animationBehavior:AnimationBehavior.preserve)
    ..addStatusListener((status){if(status==AnimationStatus.completed){announce();setState((){});}})
    ..forward();

  @override void dispose(){intro.dispose();super.dispose();}

  @override Widget build(BuildContext context){
    final finished=intro.isCompleted && widget.ready;
    final reduced=MediaQuery.disableAnimationsOf(context);
    final dark=MediaQuery.platformBrightnessOf(context)==Brightness.dark;
    final ink=dark?const Color(0xfff1f6ff):const Color(0xff183452);
    Widget word(String value,FontWeight weight,double visibility)=>Opacity(opacity:visibility,
      child:Transform.translate(offset:Offset(0,10*(1-visibility)),child:Text(value,
        style:TextStyle(fontFamily:'IBM Plex Sans',fontSize:23,fontWeight:weight,color:ink,decoration:TextDecoration.none))));
    return Stack(textDirection:TextDirection.ltr,fit:StackFit.expand,children:[
      ExcludeFocus(excluding:!finished,child:ExcludeSemantics(excluding:!finished,child:IgnorePointer(ignoring:!finished,child:widget.child))),
      if(!finished)AnimatedBuilder(animation:intro,child:const SplashMark(),builder:(context,mark){
        double phase(double start,double end)=>Curves.easeOutCubic.transform(((intro.value-start)/(end-start)).clamp(0.0,1.0));
        final lift=reduced?1.0:phase(.30,.55);
        final first=reduced?1.0:phase(.37,.61);
        final second=reduced?1.0:phase(.47,.73);
        return Opacity(opacity:widget.ready && !reduced?1-phase(.93,1):1,
          child:ColoredBox(color:dark?const Color(0xff080808):Colors.white,child:Directionality(textDirection:TextDirection.ltr,
            child:Center(child:SizedBox(height:220,width:280,child:Stack(alignment:Alignment.center,children:[
              Transform.translate(offset:Offset(0,-22*lift),child:mark),
              Positioned(bottom:5,left:0,right:0,child:FittedBox(fit:BoxFit.scaleDown,child:Row(mainAxisSize:MainAxisSize.min,children:[
                word('Beyond',FontWeight.w600,first),const SizedBox(width:3),word('Attendance',FontWeight.w400,second),
              ]))),
            ]))),
          )),
        );
      }),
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

class SplashMark extends StatefulWidget {
  const SplashMark({super.key});
  @override
  State<SplashMark> createState() => _SplashMarkState();
}

class _SplashMarkState extends State<SplashMark> with SingleTickerProviderStateMixin {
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
