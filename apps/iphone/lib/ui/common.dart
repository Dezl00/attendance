import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../data/api.dart';
import '../i18n.dart';
import 'service_icon.dart';

String latinDigits(String value)=>String.fromCharCodes(value.runes.map((rune){
  if(rune>=0x0660&&rune<=0x0669)return rune-0x0660+0x30;
  if(rune>=0x06f0&&rune<=0x06f9)return rune-0x06f0+0x30;
  return rune;
}));

Future<DateTime?> showLatinDatePicker(BuildContext context,{required DateTime initialDate,required DateTime firstDate,required DateTime lastDate})=>
  showDialog<DateTime>(context:context,builder:(_)=>_LatinCalendarPicker(initialDate:initialDate,firstDate:firstDate,lastDate:lastDate));

Future<DateTimeRange?> showLatinDateRangePicker(BuildContext context,{required DateTimeRange initialDateRange,required DateTime firstDate,required DateTime lastDate})=>
  showDialog<DateTimeRange>(context:context,builder:(_)=>_LatinCalendarPicker(initialDate:initialDateRange.start,initialEnd:initialDateRange.end,range:true,firstDate:firstDate,lastDate:lastDate));

Future<TimeOfDay?> showLatinTimePicker(BuildContext context,{required TimeOfDay initialTime})=>
  showDialog<TimeOfDay>(context:context,builder:(_)=>_LatinTimePicker(initialTime:initialTime));

class _LatinCalendarPicker extends StatefulWidget {
  const _LatinCalendarPicker({required this.initialDate,required this.firstDate,required this.lastDate,this.initialEnd,this.range=false});
  final DateTime initialDate,firstDate,lastDate;
  final DateTime? initialEnd;
  final bool range;
  @override State<_LatinCalendarPicker> createState()=>_LatinCalendarPickerState();
}
class _LatinCalendarPickerState extends State<_LatinCalendarPicker> {
  late DateTime month=DateTime(widget.initialDate.year,widget.initialDate.month);
  late DateTime start=widget.initialDate;
  DateTime? end;
  @override void initState(){super.initState();end=widget.initialEnd;}
  @override Widget build(BuildContext context){
    final ar=Localizations.localeOf(context).languageCode=='ar';
    final weekdays=ar?['أحد','اثن','ثلا','أرب','خمي','جمع','سبت']:['Sun','Mon','Tue','Wed','Thu','Fri','Sat'];
    final days=DateTime(month.year,month.month+1,0).day,offset=DateTime(month.year,month.month,1).weekday%7;
    final previous=DateTime(month.year,month.month-1,1),next=DateTime(month.year,month.month+1,1);
    final canPrevious=!DateTime(previous.year,previous.month+1,0).isBefore(widget.firstDate),canNext=!next.isAfter(widget.lastDate);
    final title=latinDigits(MaterialLocalizations.of(context).formatMonthYear(month));
    return Dialog(child:Padding(padding:const EdgeInsets.all(18),child:Column(mainAxisSize:MainAxisSize.min,children:[
      Row(children:[IconButton(onPressed:canPrevious?()=>setState(()=>month=previous):null,icon:const Icon(Icons.chevron_left)),Expanded(child:Text(title,textAlign:TextAlign.center,style:Theme.of(context).textTheme.titleMedium)),IconButton(onPressed:canNext?()=>setState(()=>month=next):null,icon:const Icon(Icons.chevron_right))]),
      const SizedBox(height:8),
      Row(children:[for(final weekday in weekdays)Expanded(child:Center(child:Text(weekday,style:Theme.of(context).textTheme.labelSmall)))]),
      const SizedBox(height:8),
      GridView.builder(shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),itemCount:offset+days,gridDelegate:const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount:7,childAspectRatio:1.12),itemBuilder:(context,index){
        if(index<offset)return const SizedBox.shrink();
        final date=DateTime(month.year,month.month,index-offset+1),disabled=date.isBefore(widget.firstDate)||date.isAfter(widget.lastDate);
        final selected=date==start||date==end,inside=widget.range&&end!=null&&!date.isBefore(start)&&!date.isAfter(end!);
        final color=selected?Theme.of(context).colorScheme.primary:inside?Theme.of(context).colorScheme.primary.withValues(alpha:.12):Colors.transparent;
        final textColor=selected?Colors.white:disabled?Theme.of(context).disabledColor:Theme.of(context).colorScheme.onSurface;
        return Padding(padding:const EdgeInsets.all(2),child:Material(color:color,borderRadius:BorderRadius.circular(20),child:InkWell(onTap:disabled?null:()=>setState((){
          if(!widget.range){start=date;}else if(end!=null||date.isBefore(start)){start=date;end=null;}else{end=date;}
        }),borderRadius:BorderRadius.circular(20),child:Center(child:Text(latinDigits('${date.day}'),style:TextStyle(color:textColor,fontWeight:selected?FontWeight.w600:null))))));
      }),
      if(widget.range)Padding(padding:const EdgeInsets.only(top:8),child:Text('${latinDigits(dayKey(start))} — ${latinDigits(dayKey(end??start))}',textDirection:TextDirection.ltr)),
      const SizedBox(height:12),Row(mainAxisAlignment:MainAxisAlignment.end,children:[TextButton(onPressed:()=>Navigator.pop(context),child:Text(t(context,'Cancel'))),const SizedBox(width:8),FilledButton(onPressed:widget.range&&end==null?null:(){if(widget.range){Navigator.pop<DateTimeRange>(context,DateTimeRange(start:start,end:end??start));}else{Navigator.pop<DateTime>(context,start);}},child:Text(t(context,'Confirm')))]),
    ])));
  }
}

class _LatinTimePicker extends StatefulWidget {
  const _LatinTimePicker({required this.initialTime});
  final TimeOfDay initialTime;
  @override State<_LatinTimePicker> createState()=>_LatinTimePickerState();
}
class _LatinTimePickerState extends State<_LatinTimePicker> {
  late int hour=widget.initialTime.hour%12==0?12:widget.initialTime.hour%12;
  late int minute=widget.initialTime.minute;
  late bool pm=widget.initialTime.hour>=12;
  @override Widget build(BuildContext context){
    final ar=Localizations.localeOf(context).languageCode=='ar';
    final minuteText=minute.toString().padLeft(2,'0');
    return Dialog(child:SizedBox(width:340,child:Padding(padding:const EdgeInsets.all(22),child:Column(mainAxisSize:MainAxisSize.min,children:[
      Text(ar?'اختر الوقت':'Choose a time',style:Theme.of(context).textTheme.titleLarge),const SizedBox(height:18),
      Row(mainAxisAlignment:MainAxisAlignment.center,children:[
        DropdownButton<int>(value:hour,items:[for(var value=1;value<=12;value++)DropdownMenuItem(value:value,child:Text(latinDigits('$value')))],onChanged:(value)=>setState(()=>hour=value??hour)),
        const Padding(padding:EdgeInsets.symmetric(horizontal:8),child:Text(':',style:TextStyle(fontSize:22))),
        DropdownButton<int>(value:minute,items:[for(var value=0;value<60;value++)DropdownMenuItem(value:value,child:Text(latinDigits(value.toString().padLeft(2,'0'))))],onChanged:(value)=>setState(()=>minute=value??minute)),
      ]),
      const SizedBox(height:8),SegmentedButton<bool>(segments:[ButtonSegment(value:false,label:Text(t(context,'AM'))),ButtonSegment(value:true,label:Text(t(context,'PM')))],selected:{pm},onSelectionChanged:(values)=>setState(()=>pm=values.first)),
      const SizedBox(height:8),Text(latinDigits('$hour:$minuteText ${t(context,pm?'PM':'AM')}'),textDirection:TextDirection.ltr,style:Theme.of(context).textTheme.titleMedium),
      const SizedBox(height:18),Row(mainAxisAlignment:MainAxisAlignment.end,children:[TextButton(onPressed:()=>Navigator.pop(context),child:Text(t(context,'Cancel'))),const SizedBox(width:8),FilledButton(onPressed:()=>Navigator.pop(context,TimeOfDay(hour:pm?hour%12+12:hour%12,minute:minute)),child:Text(t(context,'Confirm')))]),
    ]))));
  }
}

abstract interface class OwnPageHeader {}

class AdminLayout extends InheritedWidget {
  const AdminLayout({super.key,required this.enabled,required super.child});
  final bool enabled;
  @override bool updateShouldNotify(AdminLayout oldWidget)=>oldWidget.enabled!=enabled;
}
PreferredSizeWidget pageHeader(BuildContext context,String title,{List<Widget> actions=const []}){
  final admin=context.dependOnInheritedWidgetOfExactType<AdminLayout>()?.enabled??false;
  final actionsBeforeTitle=admin && Directionality.of(context)==TextDirection.ltr && actions.isNotEmpty;
  final heading=Text(t(context,title),textAlign:TextAlign.start,maxLines:1,overflow:TextOverflow.ellipsis);
  return AppBar(
  title:actionsBeforeTitle?Row(children:[...actions, Expanded(child:heading)]):heading,
  actions:actionsBeforeTitle?null:actions,toolbarHeight:64,
  titleTextStyle:TextStyle(fontFamily:Theme.of(context).textTheme.bodyMedium?.fontFamily,fontSize:16,fontWeight:FontWeight.w400,color:Colors.white),
  backgroundColor:const Color(0xff0759ea),foregroundColor:Colors.white,
  elevation:0,scrolledUnderElevation:0,
  shape:const RoundedRectangleBorder(borderRadius:BorderRadius.vertical(bottom:Radius.circular(28))),
); }

Future<T?> showFormDialog<T>(BuildContext context,String title,Widget child)=>showDialog<T>(context:context,builder:(c){
  final height=math.min(540.0,MediaQuery.sizeOf(c).height*.72).toDouble();
  return Dialog(
    elevation:0,clipBehavior:Clip.antiAlias,backgroundColor:Theme.of(c).colorScheme.surface,
    insetPadding:const EdgeInsets.symmetric(horizontal:22,vertical:18),
    shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(22)),
    child:ConstrainedBox(constraints:BoxConstraints(maxWidth:500,maxHeight:height),child:Column(mainAxisSize:MainAxisSize.min,children:[
      Padding(padding:const EdgeInsetsDirectional.fromSTEB(18,8,8,6),child:Row(children:[
        Expanded(child:Text(t(c,title),style:Theme.of(c).textTheme.titleMedium)),
        IconButton(visualDensity:VisualDensity.compact,onPressed:()=>Navigator.pop(c),icon:const Icon(Icons.close_rounded)),
      ])),
      Divider(height:1,color:Theme.of(c).dividerColor),
      Flexible(fit:FlexFit.loose,child:child),
    ])),
  );
});

class FlatActionButton extends StatelessWidget {
  const FlatActionButton({super.key,required this.icon,required this.label,required this.onPressed});
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  @override Widget build(BuildContext context){
    final theme=Theme.of(context);
    return Material(color:theme.colorScheme.surfaceContainerHighest,borderRadius:BorderRadius.circular(13),child:InkWell(
      onTap:onPressed,borderRadius:BorderRadius.circular(13),child:Padding(padding:const EdgeInsets.symmetric(horizontal:12,vertical:9),child:Row(mainAxisAlignment:MainAxisAlignment.center,children:[
        Icon(icon,size:19,color:theme.colorScheme.primary),const SizedBox(width:8),Flexible(child:Text(label,maxLines:1,overflow:TextOverflow.ellipsis,style:theme.textTheme.labelLarge)),
      ])),
    ));
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key,required this.title,this.height=220});
  final String title;
  final double? height;
  @override Widget build(BuildContext context){
    final theme=Theme.of(context);
    return SizedBox(height:height,child:Center(heightFactor:1,child:Semantics(label:title,child:Column(mainAxisSize:MainAxisSize.min,children:[
      SizedBox(height:(height??200)<=146?52:80,child:FittedBox(child:SizedBox(width:100,height:94,child:CustomPaint(painter:_EmptyStatePainter(theme.brightness==Brightness.dark))))),
      const SizedBox(height:8),
      Text(title,textAlign:TextAlign.center,style:theme.textTheme.bodyMedium?.copyWith(color:theme.colorScheme.onSurfaceVariant.withValues(alpha:.72),fontWeight:FontWeight.w400)),
    ]))));
  }
}

class _EmptyStatePainter extends CustomPainter {
  const _EmptyStatePainter(this.dark);
  final bool dark;
  @override void paint(Canvas canvas,Size size){
    final outline=dark?const Color(0xff505860):const Color(0xffd9dfe4);
    final fill=dark?const Color(0xff282d32):const Color(0xfff7f8f9);
    final line=dark?const Color(0xff3c4349):const Color(0xffe6eaed);
    final page=RRect.fromRectAndRadius(const Rect.fromLTWH(18,7,54,69),const Radius.circular(9));
    canvas.drawRRect(page,Paint()..color=fill);
    canvas.drawRRect(page,Paint()..color=outline..style=PaintingStyle.stroke..strokeWidth=2);
    final strokes=Paint()..color=line..strokeWidth=2.4..strokeCap=StrokeCap.round;
    canvas.drawLine(const Offset(28,23),const Offset(59,23),strokes);
    canvas.drawLine(const Offset(28,32),const Offset(54,32),strokes);
    canvas.drawLine(const Offset(28,41),const Offset(48,41),strokes);
    final glass=Paint()..color=dark?const Color(0xff30363c):const Color(0xffeef1f3);
    final glassOutline=Paint()..color=outline..style=PaintingStyle.stroke..strokeWidth=4;
    canvas.drawCircle(const Offset(63,57),16,glass);
    canvas.drawCircle(const Offset(63,57),16,glassOutline);
    canvas.drawLine(const Offset(74,69),const Offset(85,80),Paint()..color=outline..strokeWidth=6..strokeCap=StrokeCap.round);
    final mark=TextPainter(text:TextSpan(text:'?',style:TextStyle(color:dark?const Color(0xff8e979f):const Color(0xffaeb7bf),fontSize:19,fontWeight:FontWeight.w600)),textDirection:TextDirection.ltr)..layout();
    mark.paint(canvas,const Offset(57,46));
  }
  @override bool shouldRepaint(covariant _EmptyStatePainter oldDelegate)=>oldDelegate.dark!=dark;
}

Future<T?> showPage<T>(BuildContext context,String title,Widget child) => Navigator.of(context).push<T>(PageRouteBuilder(
  transitionDuration:const Duration(milliseconds:180),
  reverseTransitionDuration:const Duration(milliseconds:160),
  pageBuilder:(routeContext,__,___) => child is OwnPageHeader
      ? SafeArea(top:false,child:child)
      : Scaffold(appBar:pageHeader(routeContext,title),body:SafeArea(child:child)),
  transitionsBuilder:(c,animation,__,child)=>MediaQuery.disableAnimationsOf(c)?child:SlideTransition(textDirection:Directionality.of(c),position:Tween<Offset>(begin:const Offset(1,0),end:Offset.zero).animate(CurvedAnimation(parent:animation,curve:Curves.easeOutCubic)),child:child),
));

class Panel extends StatelessWidget {
  const Panel({super.key, required this.children});
  final List<Widget> children;
  @override Widget build(BuildContext context) => Padding(
    padding:const EdgeInsets.only(bottom:16),
    child:Material(color:Theme.of(context).colorScheme.surface,
      shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(12),side:BorderSide(color:Theme.of(context).dividerColor)),
      child:Padding(padding:const EdgeInsets.all(20),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:children))));
}
class HeaderAddButton extends StatelessWidget {
  const HeaderAddButton({super.key,required this.label,required this.onPressed});
  final String label;
  final VoidCallback onPressed;
  @override Widget build(BuildContext context)=>Padding(
    padding:const EdgeInsetsDirectional.only(end:12),
    child:Center(child:TextButton.icon(
      style:TextButton.styleFrom(backgroundColor:const Color(0xffe7f1ff),foregroundColor:const Color(0xff124984),
        minimumSize:const Size(0,34),padding:const EdgeInsets.symmetric(horizontal:11),shape:const StadiumBorder()),
      onPressed:onPressed,icon:const ServiceIcon(ServiceSymbol.plus,color:Color(0xff124984),size:16),
      label:Text(t(context,label),style:const TextStyle(fontSize:13,fontWeight:FontWeight.w600)),
    )),
  );
}

class Pane extends StatelessWidget {
  const Pane({super.key, required this.children, this.onRefresh,this.emptyTitle});
  final String? emptyTitle;
  final List<Widget> children;
  final Future<void> Function()? onRefresh;
  @override Widget build(BuildContext context) {
    if(emptyTitle!=null){
      return CustomScrollView(primary:false,physics:const ClampingScrollPhysics(),slivers:[
        SliverToBoxAdapter(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:1000),
          child:Padding(padding:const EdgeInsets.fromLTRB(20,16,20,0),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:children))))),
        SliverFillRemaining(hasScrollBody:false,child:Align(alignment:const Alignment(0,-.32),
          child:EmptyState(title:emptyTitle!,height:null))),
      ]);
    }
    final scroll = ListView(primary:false,padding:const EdgeInsets.all(20),physics:const AlwaysScrollableScrollPhysics(),children:[
      Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:960),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:children))),
    ]);
    return onRefresh == null ? scroll : RefreshIndicator(onRefresh:onRefresh!,child:scroll);
  }
}
class Skeleton extends StatefulWidget {
  const Skeleton({super.key,this.rows=4});
  final int rows;
  @override State<Skeleton> createState()=>_SkeletonState();
}
class _SkeletonState extends State<Skeleton> with SingleTickerProviderStateMixin {
  late final AnimationController animation=AnimationController(vsync:this,duration:const Duration(milliseconds:1800));
  @override void didChangeDependencies(){super.didChangeDependencies();if(MediaQuery.disableAnimationsOf(context)){animation.stop();}else{animation.repeat();}}
  @override void dispose(){animation.dispose();super.dispose();}
  @override Widget build(BuildContext context)=>AnimatedBuilder(animation:animation,builder:(context,_) {
    final theme=Theme.of(context),dark=theme.brightness==Brightness.dark;
    final base=dark?const Color(0xff202020):const Color(0xffeff1f3),highlight=dark?const Color(0xff292929):const Color(0xfffafbfc);
    Widget block(double height,{double? width,double radius=7})=>SizedBox(width:width,height:height,child:ClipRRect(borderRadius:BorderRadius.circular(radius),child:Stack(fit:StackFit.expand,children:[
      ColoredBox(color:base),
      Positioned(top:(height+56)*animation.value-56,left:0,right:0,height:56,
        child:DecoratedBox(decoration:BoxDecoration(gradient:LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,colors:[base,highlight,base])))),
    ])));
    return Pane(children:[for(var i=0;i<widget.rows;i++)Container(margin:const EdgeInsets.only(bottom:12),padding:const EdgeInsets.all(18),decoration:BoxDecoration(color:theme.colorScheme.surface,borderRadius:BorderRadius.circular(18),border:Border.all(color:theme.dividerColor)),child:Row(children:[block(44,width:44,radius:14),const SizedBox(width:14),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[block(10,width:140),const SizedBox(height:10),block(10,width:210),const SizedBox(height:10),block(10,width:90)]))]))]);
  });
}
class Hint extends StatelessWidget {
  const Hint(this.error,{super.key,this.retry});
  final Object error;
  final VoidCallback? retry;
  @override Widget build(BuildContext context) => Padding(padding:const EdgeInsets.symmetric(vertical:12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    Text(issue(context,error),style:TextStyle(color:Theme.of(context).colorScheme.error)),
    if(retry!=null) TextButton(onPressed:retry,child:Text(t(context,'Retry'))),
  ]));
}
const accountGradient=LinearGradient(colors:[Color(0xffe9f4ff),Color(0xffb9dcff)],
  begin:Alignment.topLeft,end:Alignment.bottomRight);
const accountBlue=Color(0xff1765ad);

OverlayEntry? _currentNotice;
void notify(BuildContext context,String text,{bool error=true}) {
  final overlay=Overlay.of(context,rootOverlay:true);
  _currentNotice?.remove();
  final foreground=error?const Color(0xff861b26):accountBlue;
  final entry=OverlayEntry(builder:(context)=>Positioned(top:0,left:16,right:16,child:SafeArea(
    child:IgnorePointer(child:Align(alignment:Alignment.topCenter,child:Padding(
      padding:const EdgeInsets.only(top:10),child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:400),
        child:Material(color:Colors.transparent,child:Semantics(liveRegion:true,child:Container(
          decoration:BoxDecoration(color:error?const Color(0xf5ffe1e4):const Color(0xf5e8f4ff),
            borderRadius:BorderRadius.circular(16)),
          padding:const EdgeInsets.symmetric(horizontal:16,vertical:12),
          child:Row(mainAxisSize:MainAxisSize.min,children:[Icon(error?Icons.error_outline:Icons.info_outline,color:foreground,size:20),
            const SizedBox(width:8),Flexible(child:Text(text,style:TextStyle(color:foreground,fontWeight:FontWeight.w600)))]),
        ))))))))));
  _currentNotice=entry;
  overlay.insert(entry);
  Future<void>.delayed(const Duration(seconds:3),(){
    if(_currentNotice==entry){entry.remove();_currentNotice=null;}
  });
}

class Submit extends StatefulWidget {
  const Submit({super.key,required this.label,required this.action,this.enabled=true,this.icon,this.radius});
  final String label;
  final Future<void> Function() action;
  final bool enabled;
  final IconData? icon;
  final BorderRadiusGeometry? radius;
  @override State<Submit> createState()=>_SubmitState();
}
class _SubmitState extends State<Submit> {
  bool busy=false;
  @override Widget build(BuildContext context) => FilledButton(
    style:widget.radius==null?null:FilledButton.styleFrom(shape:RoundedRectangleBorder(borderRadius:widget.radius!)),
    onPressed:busy||!widget.enabled?null:() async {
      setState(()=>busy=true);
      try { await widget.action(); } catch(e) { if(context.mounted) notify(context,issue(context,e)); }
      finally { if(mounted)setState(()=>busy=false); }
    },
    child:busy ? SizedBox.square(dimension:20,child:CircularProgressIndicator(strokeWidth:2,semanticsLabel:t(context,'Synchronizing'))) : Row(mainAxisSize:MainAxisSize.min,children:[
      if(widget.icon!=null) ...[Icon(widget.icon,size:20),const SizedBox(width:8)],
      Flexible(child:Text(t(context,widget.label),textAlign:TextAlign.center)),
    ]),
  );
}
Widget field(BuildContext context,TextEditingController controller,String label,{bool secret=false,bool required=true,TextInputType? keyboard,int lines=1}) =>
  Padding(padding:const EdgeInsets.only(bottom:16),child:TextFormField(controller:controller,obscureText:secret,minLines:lines,maxLines:secret?1:lines,
    keyboardType:keyboard,autocorrect:!secret,enableSuggestions:!secret,
    decoration:InputDecoration(labelText:t(context,label)),validator:(value)=>required&&(value??'').trim().isEmpty?t(context,'Required'):null));
Widget detail(BuildContext context,String label,dynamic value) => Padding(padding:const EdgeInsets.symmetric(vertical:7),child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
  Expanded(child:Text(t(context,label),style:TextStyle(color:Theme.of(context).colorScheme.onSurfaceVariant))),
  const SizedBox(width:14),Flexible(child:Text(value?.toString() ?? '—',textAlign:TextAlign.end)),
]));
String stamp(dynamic value) {
  if(value==null)return '—';
  final date=DateTime.tryParse(value.toString());
  if(date==null)return latinDigits(value.toString());
  final d=riyadh(date);
  final hour=d.hour%12==0?12:d.hour%12;
  final period=d.hour<12?'ص':'م';
  return latinDigits('${dayKey(d)}  $hour:${d.minute.toString().padLeft(2,'0')} $period');
}
class Status extends StatelessWidget {
  const Status(this.status,{super.key});
  final String status;
  @override Widget build(BuildContext context) {
    final color=switch(status){'approved'||'Completed'||'resolved'=>const Color(0xff23834d),'rejected'=>const Color(0xffc23e3e),_=>const Color(0xff947000)};
    return Align(alignment:AlignmentDirectional.centerStart,child:Container(padding:const EdgeInsets.symmetric(horizontal:12,vertical:5),decoration:BoxDecoration(color:color.withValues(alpha:.10),borderRadius:BorderRadius.circular(12)),child:Text(t(context,status),style:TextStyle(color:color,fontWeight:FontWeight.w500))));
  }
}
Future<String?> reviewReason(BuildContext context,String title) async {
  final controller=TextEditingController();
  final form=GlobalKey<FormState>();
  final result=await showDialog<String>(context:context,builder:(context)=>AlertDialog(title:Text(t(context,title)),
    content:Form(key:form,child:field(context,controller,'Reason',lines:3)),
    actions:[TextButton(onPressed:()=>Navigator.pop(context),child:Text(t(context,'Cancel'))),
      FilledButton(onPressed:(){if(form.currentState!.validate())Navigator.pop(context,controller.text.trim());},child:Text(t(context,'Confirm')))]));
  controller.dispose();return result;
}
class RemoteList extends StatefulWidget {
  const RemoteList({
    super.key,
    required this.api,
    required this.path,
    required this.builder,
    this.query = const {},
    this.paginate = true,
    this.header = const [],
    this.statusFilter = false,
    this.emptyTitle = 'No records',
    this.loadAllPages = false,
    this.responsiveCards = false,
    this.matches,
  });
  final Api api;
  final String path;
  final Map<String, String> query;
  final Widget Function(BuildContext, Json, VoidCallback) builder;
  final bool paginate;
  final bool loadAllPages, responsiveCards;
  final bool Function(Json)? matches;
  final List<Widget> header;
  final bool statusFilter;
  final String emptyTitle;
  @override
  State<RemoteList> createState() => _RemoteListState();
}

class _RemoteListState extends State<RemoteList> {
  List<Json>? rows;
  Object? error;
  bool loading = false;
  int page = 1;
  bool more = true;
  bool refreshQueued = false;
  String selectedStatus = 'all';
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load({bool append = false,bool force = false}) async {
    if (loading) {if(force)refreshQueued=true;return;}
    final query={...widget.query,'page':'${append ? page + 1 : 1}'};
    final api=widget.api;
    void display(dynamic value) {
      final result=asRows(value);
      setState((){
        rows=append?[...?rows,...result]:result;
        more=result.length==80;
        if(append)page++;else page=1;
        error=null;
      });
    }
    setState(()=>loading=true);
    try{
      if(!append){
        if(api.cached(widget.path,query:query)==null)await api.restoreCache(widget.path,query:query);
        if(!mounted)return;
        final cached=api.cached(widget.path,query:query);
        if(cached!=null){
          display(cached);
          if(!force&&api.isFresh(widget.path,query:query)&&!(widget.loadAllPages&&more))return;
        }
      }
      final value=force||(!widget.loadAllPages&&!append&&api.cached(widget.path,query:query)!=null)
          ? await api.refresh(widget.path,query:query)
          : await api.json(widget.path,query:query);
      if(!mounted)return;
      display(value);
      while(widget.loadAllPages && more && mounted){
        final nextQuery={...widget.query,'page':'${page+1}'};
        final next=asRows(await (force?api.refresh(widget.path,query:nextQuery):api.json(widget.path,query:nextQuery)));
        if(!mounted)return;
        setState((){ rows=[...?rows,...next];page++;more=next.length==80; });
      }
    }catch(e){
      if(mounted && (rows==null || append || force))setState(()=>error=e);
    }finally{
      if(mounted){
        setState(()=>loading=false);
        if(refreshQueued){refreshQueued=false;await load(force:true);}
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final Iterable<Json> byStatus = widget.statusFilter
        ? (rows ?? <Json>[]).where(
            (row) => selectedStatus == 'all' || row['status'] == selectedStatus,
          )
        : (rows ?? <Json>[]);
    final shown=widget.matches==null?byStatus:byStatus.where(widget.matches!);
    return Pane(
      emptyTitle:rows!=null && shown.isEmpty?t(context,widget.emptyTitle):null,
      onRefresh: () => load(force:true),
      children: [
        ...widget.header,
        if (widget.statusFilter)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final status in const [
                    'all',
                    'review',
                    'approved',
                    'rejected',
                  ])
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      child: ChoiceChip(
                        showCheckmark: false,
                        selectedColor: const Color(0xff0759ea),
                        backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
                        side: BorderSide.none,
                        shape: const StadiumBorder(),
                        label: Text(
                          t(
                            context,
                            status == 'all'
                                ? 'All'
                                : status == 'review'
                                ? 'Pending'
                                : status,
                          ),
                        ),
                        selected: selectedStatus == status,
                        labelStyle: TextStyle(
                          color: selectedStatus == status ? Colors.white : Theme.of(context).colorScheme.onSurfaceVariant,
                          fontWeight: FontWeight.w400,
                          fontSize: 13,
                        ),
                        onSelected: (_) =>
                            setState(() => selectedStatus = status),
                      ),
                    ),
                ],
              ),
            ),
          ),
        if (error != null) Hint(error!, retry: load),
        if(widget.responsiveCards)
          ResponsiveCards(children:[for(final row in shown) widget.builder(context,row,()=>load(force:true))])
        else
          for (final row in shown) widget.builder(context, row, () => load(force:true)),
        if (widget.paginate && !widget.loadAllPages && more && rows != null)
          TextButton(
            onPressed: loading ? null : () => load(append: true),
            child: Text(t(context, 'Load more')),
          ),
      ],
    );
  }
}

class ResponsiveCards extends StatelessWidget {
  const ResponsiveCards({super.key,required this.children});
  final List<Widget> children;
  @override Widget build(BuildContext context)=>LayoutBuilder(builder:(context,box){
    final double width=MediaQuery.sizeOf(context).shortestSide>=600 && box.maxWidth>=530
        ? (box.maxWidth-16)/2 : box.maxWidth;
    return Wrap(spacing:16,children:[for(final child in children) SizedBox(key:child.key,width:width,child:child)]);
  });
}

bool matchesEmployee(Json person,String query){
  final text=latinDigits(query.trim()).toLowerCase();
  if(text.isEmpty || person['name'].toString().toLowerCase().contains(text))return true;
  final number=text.replaceAll(RegExp(r'[\s()+-]'),'');
  if(number.isEmpty || !RegExp(r'^\d+$').hasMatch(number))return false;
  final phone=latinDigits(person['phone']?.toString()??'').replaceAll(RegExp(r'\D'),'');
  return phone.contains(number) || (phone.startsWith('966') && ('0'+phone.substring(3)).contains(number));
}
