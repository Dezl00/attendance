import 'package:flutter/material.dart';

import '../data/api.dart';
import '../data/session.dart';
import '../i18n.dart';
import 'common.dart';
import 'shift.dart';
import 'project_proximity.dart';
import 'leave_notifications.dart';

part 'dashboard_home.part.dart';
void weekly(BuildContext context){
            final today=riyadh();
            final start=today.subtract(Duration(days:(today.weekday+1)%7));
            final ar=Localizations.localeOf(context).languageCode=='ar';
            final weekdays=ar?['الاثنين','الثلاثاء','الأربعاء','الخميس','الجمعة','السبت','الأحد']:['Monday','Tuesday','Wednesday','Thursday','Friday','Saturday','Sunday'];
            showPage(context,'Weekly schedule',Pane(children:[for(final day in List.generate(7,(i)=>start.add(Duration(days:i))))
              Padding(padding:const EdgeInsets.only(bottom:8),child:Row(children:[Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(weekdays[day.weekday-1],style:Theme.of(context).textTheme.titleSmall),const SizedBox(height:6),Text(latinDigits(dayKey(day)),textDirection:TextDirection.ltr)])),const SizedBox(width:16),Expanded(child:Container(padding:const EdgeInsets.all(12),decoration:BoxDecoration(color:Theme.of(context).colorScheme.primary.withValues(alpha:.07),borderRadius:BorderRadius.circular(14)),child:Text(day.weekday==DateTime.friday?t(context,'Weekly day off'):(ar?'6:00 ص – 3:00 م':'6:00 AM – 3:00 PM'),textAlign:TextAlign.center)))]))]));

}
class QueuePage extends StatelessWidget {
  const QueuePage({super.key,required this.session});
  final Session session;
  @override Widget build(BuildContext context)=>ListenableBuilder(listenable:session,builder:(_,__)=>Pane(onRefresh:session.sync,children:[
    Submit(label:'Sync now',enabled:!session.syncing,action:session.sync),
    if(session.error!=null)Hint(session.error!),
    const SizedBox(height:16),
    for(final event in session.queue)Panel(children:[
      Text(t(context,event['kind']??'Attendance')),Text(stamp(event['client_at'])),Status(event['status']),
      if(event['reason']!=null&&event['reason']!='')Text(issue(context,Failure(event['reason']))),
    ]),
    Text(t(context,'Recent events'),style:Theme.of(context).textTheme.titleLarge),
    SizedBox(height:400,child:RemoteList(api:session.api,path:'events',builder:(context,e,reload)=>Panel(children:[
      Text(t(context,e['kind'])),Text(stamp(e['client_at'])),Status(e['status']),
      if(e['reason']!=null&&e['reason']!='')Text(issue(context,Failure(e['reason']))),
    ]))),
  ]));
}
class History extends StatefulWidget {
  const History({super.key,required this.session});
  final Session session;
  @override State<History> createState()=>_HistoryState();
}
class _HistoryState extends State<History> {
  bool calendar=true; late DateTime selected=riyadh(); int page=1; bool more=true; bool fetching=false; final extra=<Json>[];
  Future<void> loadMore() async {
    setState(()=>fetching=true);
    try {
      final rows=asRows(await widget.session.api.json('attendance/history',query:{'page':'${page+1}'}));
      if(mounted)setState((){extra.addAll(rows);page++;more=rows.length==80;});
    }catch(e){if(mounted)notify(context,issue(context,e));}finally{if(mounted)setState(()=>fetching=false);}
  }
  String time(dynamic value){
    final date=value==null?null:DateTime.tryParse(value.toString());if(date==null)return '—';
    final d=riyadh(date),hour=d.hour%12==0?12:d.hour%12;
    return latinDigits('$hour:${d.minute.toString().padLeft(2,'0')} ${t(context,d.hour<12?'AM':'PM')}');
  }
  Widget stage(String label,dynamic instant,dynamic project,{bool last=false}){
    final complete=instant!=null,theme=Theme.of(context),positive=const Color(0xff2e9c70);
    return IntrinsicHeight(child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
      SizedBox(width:34,child:Column(children:[
        Container(width:28,height:28,decoration:BoxDecoration(color:complete?positive.withValues(alpha:.12):theme.colorScheme.surfaceContainerHighest,borderRadius:BorderRadius.circular(14)),
          child:Icon(complete?Icons.check_rounded:Icons.access_time_rounded,size:16,color:complete?positive:theme.colorScheme.onSurfaceVariant)),
        if(!last)Expanded(child:Container(width:2,color:theme.dividerColor)),
      ])),
      Expanded(child:Padding(padding:const EdgeInsetsDirectional.only(start:10,bottom:16),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Row(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[Expanded(child:Text(t(context,label),style:theme.textTheme.titleSmall)),Text(time(instant),textDirection:TextDirection.ltr,style:theme.textTheme.titleSmall)]),
        const SizedBox(height:5),Row(children:[Icon(Icons.location_on_outlined,size:15,color:theme.colorScheme.primary),const SizedBox(width:5),Expanded(child:Text(project?.toString()??'—',style:theme.textTheme.bodySmall,maxLines:1,overflow:TextOverflow.ellipsis))]),
      ]))),
    ]));
  }
  Widget card(Json record){
    final theme=Theme.of(context);
    return Panel(children:[
      Row(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[Expanded(child:Text(latinDigits(record['work_day'].toString()),style:theme.textTheme.titleMedium)),Status(record['out_at']==null?'Open':'Completed')]),
      const SizedBox(height:18),stage('Check in',record['in_at'],record['in_project']),
      stage('Check out',record['out_at'],record['out_project'],last:true),
      Align(alignment:Alignment.center,child:TextButton(style:TextButton.styleFrom(backgroundColor:const Color(0xffe8f1ff),foregroundColor:const Color(0xff3573bf)),onPressed:()=>showFormDialog(context,'Request correction',CorrectionForm(session:widget.session,day:record['work_day'])),child:Text(t(context,'Request correction')))),
    ]);
  }
  @override Widget build(BuildContext context) {
    final rows=[...widget.session.history,...extra];
    final shown=calendar?rows.where((r)=>r['work_day']==dayKey(selected)):rows;
    return Pane(onRefresh:()async{await widget.session.refresh();setState((){extra.clear();page=1;more=true;});},children:[
      if(calendar)...[
        Row(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[
          IconButton(onPressed:()=>setState(()=>selected=DateTime(selected.year,selected.month-1,1)),icon:const Icon(Icons.chevron_left)),
          Text(latinDigits(MaterialLocalizations.of(context).formatMonthYear(selected)),style:Theme.of(context).textTheme.titleMedium),
          IconButton(onPressed:()=>setState(()=>selected=DateTime(selected.year,selected.month+1,1)),icon:const Icon(Icons.chevron_right)),
        ]),
        SizedBox(height:82,child:ListView.separated(controller:ScrollController(initialScrollOffset:(selected.day-1)*66.0),scrollDirection:Axis.horizontal,itemCount:DateTime(selected.year,selected.month+1,0).day,separatorBuilder:(_,__)=>const SizedBox(width:8),itemBuilder:(c,i){
          final day=DateTime(selected.year,selected.month,i+1);
          final ar=Localizations.localeOf(c).languageCode=='ar';
          final names=ar?['الاثنين','الثلاثاء','الأربعاء','الخميس','الجمعة','السبت','الأحد']:['Monday','Tuesday','Wednesday','Thursday','Friday','Saturday','Sunday'];
          final active=selected.day==i+1,blue=Theme.of(c).colorScheme.primary;
          return SizedBox(width:58,height:82,child:Material(color:active?blue:(day.isBefore(DateUtils.dateOnly(riyadh()))?Theme.of(c).colorScheme.surfaceContainerHighest:Theme.of(c).colorScheme.surface),borderRadius:BorderRadius.circular(15),child:InkWell(borderRadius:BorderRadius.circular(15),onTap:()=>setState(()=>selected=day),child:Container(
            decoration:BoxDecoration(borderRadius:BorderRadius.circular(15),border:Border.all(color:active?blue:Theme.of(c).dividerColor)),
            padding:const EdgeInsets.symmetric(horizontal:5,vertical:8),child:Column(mainAxisAlignment:MainAxisAlignment.center,children:[
              FittedBox(fit:BoxFit.scaleDown,child:Text(names[day.weekday-1],maxLines:1,softWrap:false,style:TextStyle(fontSize:11,color:active?Colors.white:Theme.of(c).colorScheme.onSurfaceVariant))),
              Text(latinDigits('${i+1}'),style:TextStyle(fontSize:19,fontWeight:FontWeight.w600,color:active?Colors.white:Theme.of(c).colorScheme.onSurface)),
            ])))));
        })),
      ],
      const SizedBox(height:16),
      if(shown.isEmpty)Text(t(context,'No attendance on this day')),
      for(final row in shown)card(row),
      if(more&&widget.session.history.length==80)TextButton(onPressed:fetching?null:loadMore,child:Text(t(context,'Load more'))),
    ]);
  }
}
class Corrections extends StatefulWidget implements OwnPageHeader {
  const Corrections({super.key,required this.session,this.all=false});
  final Session session; final bool all;
  @override State<Corrections> createState()=>_CorrectionsState();
}
class _CorrectionsState extends State<Corrections>{
  int revision=0;
  Session get session=>widget.session;
  bool get all=>widget.all;
  @override Widget build(BuildContext context)=>Scaffold(appBar:
    pageHeader(context,'Corrections',actions:[if(!all)TextButton(onPressed:()async{await showFormDialog(context,'Request correction',CorrectionForm(session:session,day:dayKey(riyadh())));if(mounted)setState(()=>revision++);},child:Text(t(context,'Request correction'),style:const TextStyle(color:Colors.white)))]),
    body:RemoteList(key:ValueKey(revision),api:session.api,path:'corrections',query:{if(all)'all':'1'},builder:(context,row,reload)=>Panel(children:[
      Text('${row['work_day']} ${all?row['name']:''}',style:Theme.of(context).textTheme.titleMedium),
      Status(row['status']),detail(context,'New check-in time',stamp(row['requested_in'])),detail(context,'New check-out time',stamp(row['requested_out'])),
      Text(row['reason']),if(row['response']!=null)detail(context,'Response',row['response']),
      if(all&&row['status']=='review')ReviewActions(session:session,path:'corrections/${row['id']}/review',reload:reload),
    ])),
  );
}
class ReviewActions extends StatelessWidget {
  const ReviewActions({super.key,required this.session,required this.path,required this.reload});
  final Session session; final String path; final VoidCallback reload;
  @override Widget build(BuildContext context)=>Wrap(spacing:10,children:[
    for(final approve in [true,false])Submit(label:approve?'Approve':'Reject',action:()async{
      final reason=await reviewReason(context,approve?'Approve':'Reject');if(reason==null)return;
      await session.api.json(path,method:'POST',body:{'approve':approve,'reason':reason});reload();await session.refresh();
    }),
  ]);
}
class CorrectionForm extends StatefulWidget {
  const CorrectionForm({super.key,required this.session,required this.day});
  final Session session; final String day;
  @override State<CorrectionForm> createState()=>_CorrectionFormState();
}
class _CorrectionFormState extends State<CorrectionForm> {
  late DateTime date=DateTime.parse(widget.day);
  final reason=TextEditingController(),form=GlobalKey<FormState>();
  TimeOfDay? start,end;
  @override void dispose(){reason.dispose();super.dispose();}
  String? timestamp(TimeOfDay? time)=>time==null?null:'${dayKey(date)}T${time.hour.toString().padLeft(2,'0')}:${time.minute.toString().padLeft(2,'0')}:00+03:00';
  @override Widget build(BuildContext context)=>Pane(children:[Form(key:form,child:Panel(children:[
    ListTile(title:Text(t(context,'Date')),subtitle:Text(latinDigits(dayKey(date)),textDirection:TextDirection.ltr),trailing:const Icon(Icons.calendar_month),onTap:()async{
      final day=await showLatinDatePicker(context,initialDate:date,firstDate:DateTime(2020),lastDate:riyadh());if(day!=null)setState(()=>date=day);
    }),
    for(final checkIn in [true,false])ListTile(title:Text(t(context,checkIn?'New check-in time':'New check-out time')),
      subtitle:Text(latinDigits((checkIn?start:end)?.format(context)??'—')),trailing:const Icon(Icons.access_time),onTap:()async{
        final time=await showLatinTimePicker(context,initialTime:TimeOfDay(hour:checkIn?6:15,minute:0));
        if(time!=null)setState((){if(checkIn)start=time;else end=time;});
      }),
    const SizedBox(height:16),field(context,reason,'Reason',lines:3),
    Submit(label:'Submit',action:()async{
      if(!form.currentState!.validate())return;
      if(start==null&&end==null){notify(context,t(context,'Choose at least one time'));return;}
      await widget.session.api.json('corrections',method:'POST',body:{'work_day':dayKey(date),'requested_in':timestamp(start),'requested_out':timestamp(end),'reason':reason.text.trim()});
      if(context.mounted){notify(context,t(context,'Sent for review'),error:false);Navigator.pop(context);}
    }),
  ]))]);
}
