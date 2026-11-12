import 'package:flutter/material.dart';
import '../data/api.dart';
import '../i18n.dart';

Future<T?> showPage<T>(BuildContext context,String title,Widget child) => Navigator.of(context).push<T>(PageRouteBuilder(
  transitionDuration:const Duration(milliseconds:180),
  reverseTransitionDuration:const Duration(milliseconds:160),
  pageBuilder:(_,__,___) => Scaffold(appBar:AppBar(title:Text(t(context,title))),body:SafeArea(child:child)),
  transitionsBuilder:(_,animation,__,child)=>FadeTransition(opacity:animation,child:child),
));

class Panel extends StatelessWidget {
  const Panel({super.key, required this.children});
  final List<Widget> children;
  @override Widget build(BuildContext context) => Container(
    margin:const EdgeInsets.only(bottom:16),padding:const EdgeInsets.all(20),
    decoration:BoxDecoration(color:Theme.of(context).colorScheme.surface,borderRadius:BorderRadius.circular(12),
      border:Border.all(color:Theme.of(context).dividerColor)),
    child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:children));
}
class Pane extends StatelessWidget {
  const Pane({super.key, required this.children, this.onRefresh});
  final List<Widget> children;
  final Future<void> Function()? onRefresh;
  @override Widget build(BuildContext context) {
    final scroll = ListView(padding:const EdgeInsets.all(20),physics:const AlwaysScrollableScrollPhysics(),children:[
      Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:960),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:children))),
    ]);
    return onRefresh == null ? scroll : RefreshIndicator(onRefresh:onRefresh!,child:scroll);
  }
}
class Skeleton extends StatelessWidget {
  const Skeleton({super.key,this.rows=4});
  final int rows;
  @override Widget build(BuildContext context) => Semantics(label:t(context,'Load failed'),child:Pane(children:[
    for(var i=0;i<rows;i++) Container(height:i==0?140:74,margin:const EdgeInsets.only(bottom:16),
      decoration:BoxDecoration(color:Theme.of(context).colorScheme.surfaceContainerHighest,borderRadius:BorderRadius.circular(12))),
  ]));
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
void notify(BuildContext context,String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(text)));

class Submit extends StatefulWidget {
  const Submit({super.key,required this.label,required this.action,this.enabled=true,this.icon});
  final String label;
  final Future<void> Function() action;
  final bool enabled;
  final IconData? icon;
  @override State<Submit> createState()=>_SubmitState();
}
class _SubmitState extends State<Submit> {
  bool busy=false;
  @override Widget build(BuildContext context) => FilledButton(
    onPressed:busy||!widget.enabled?null:() async {
      setState(()=>busy=true);
      try { await widget.action(); } catch(e) { if(context.mounted) notify(context,issue(context,e)); }
      finally { if(mounted)setState(()=>busy=false); }
    },
    child:busy ? SizedBox.square(dimension:20,child:CircularProgressIndicator(strokeWidth:2,semanticsLabel:t(context,'Synchronizing'))) : Row(mainAxisSize:MainAxisSize.min,children:[
      if(widget.icon!=null) ...[Icon(widget.icon,size:20),const SizedBox(width:8)],
      Text(t(context,widget.label)),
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
  if(date==null)return value.toString();
  final d=riyadh(date);
  final hour=d.hour%12==0?12:d.hour%12;
  final period=d.hour<12?'AM':'PM';
  return '${dayKey(d)}  $hour:${d.minute.toString().padLeft(2,'0')} $period';
}
class Status extends StatelessWidget {
  const Status(this.status,{super.key});
  final String status;
  @override Widget build(BuildContext context) {
    final color=switch(status){'approved'=>const Color(0xff23834d),'rejected'=>const Color(0xffc23e3e),_=>const Color(0xff947000)};
    return Text(t(context,status),style:TextStyle(color:color,fontWeight:FontWeight.w600));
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
  const RemoteList({super.key,required this.api,required this.path,required this.builder,this.query=const {},this.paginate=true});
  final Api api;
  final String path;
  final Map<String,String> query;
  final Widget Function(BuildContext,Json,VoidCallback) builder;
  final bool paginate;
  @override State<RemoteList> createState()=>_RemoteListState();
}
class _RemoteListState extends State<RemoteList> {
  List<Json>? rows; Object? error; bool loading=false; int page=1; bool more=true;
  @override void initState(){super.initState();load();}
  Future<void> load({bool append=false}) async {
    if(loading)return;setState(()=>loading=true);
    try {
      final result=asRows(await widget.api.json(widget.path,query:{...widget.query,'page':'${append?page+1:1}'}));
      if(!mounted)return;
      setState((){rows=append?[...rows!,...result]:result;page=append?page+1:1;more=result.length==80;error=null;});
    } catch(e){if(mounted)setState(()=>error=e);}
    finally{if(mounted)setState(()=>loading=false);}
  }
  @override Widget build(BuildContext context) {
    if(rows==null&&error==null)return const Skeleton();
    return Pane(onRefresh:load,children:[
      if(error!=null)Hint(error!,retry:load),
      if(rows?.isEmpty==true)Text(t(context,'No records')),
      for(final row in rows??<Json>[])widget.builder(context,row,load),
      if(widget.paginate&&more&&rows!=null) TextButton(onPressed:loading?null:()=>load(append:true),child:Text(t(context,'Load more'))),
    ]);
  }
}
