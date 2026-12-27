import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../data/api.dart';
import '../data/session.dart';
import '../i18n.dart';
import 'attendance_home.dart';
import 'home_icons.dart';
import 'common.dart';
import 'shift.dart';
import 'project_proximity.dart';
import 'leave_notifications.dart';

part 'dashboard_home.part.dart';
void weekly(BuildContext context,[List<Json> sites=const []]){
            final today=riyadh();
            final start=today.subtract(Duration(days:(today.weekday+1)%7));
            final ar=Localizations.localeOf(context).languageCode=='ar';
            final weekdays=ar?['الاثنين','الثلاثاء','الأربعاء','الخميس','الجمعة','السبت','الأحد']:['Monday','Tuesday','Wednesday','Thursday','Friday','Saturday','Sunday'];
            showPage(context,'Weekly schedule',Pane(children:[
              if(sites.isNotEmpty) ...[
                Text(t(context,'Project schedules'),style:Theme.of(context).textTheme.titleMedium),
                for(final site in sites)Padding(padding:const EdgeInsets.only(bottom:8),child:Panel(children:[Text(site['name']??'—'),Text('${(site['start_time']??'06:00').toString().substring(0,5)} – ${(site['end_time']??'15:00').toString().substring(0,5)}',textDirection:TextDirection.ltr)])),
                const SizedBox(height:12),
              ],
              for(final day in List.generate(7,(i)=>start.add(Duration(days:i))))
              Padding(padding:const EdgeInsets.only(bottom:8),child:Row(children:[Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(weekdays[day.weekday-1],style:Theme.of(context).textTheme.titleSmall),const SizedBox(height:6),Text(latinDigits(dayKey(day)),textDirection:TextDirection.ltr)])),const SizedBox(width:16),Expanded(child:Container(padding:const EdgeInsets.all(12),decoration:BoxDecoration(color:Theme.of(context).colorScheme.primary.withValues(alpha:.07),borderRadius:BorderRadius.circular(14)),child:Text(day.weekday==DateTime.friday?t(context,'Weekly day off'):(sites.isEmpty?(ar?'6:00 ص – 3:00 م':'6:00 AM – 3:00 PM'):t(context,'See project schedules above')),textAlign:TextAlign.center)))]))]));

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
      Align(alignment:Alignment.center,child:TextButton(style:TextButton.styleFrom(backgroundColor:theme.colorScheme.primaryContainer,foregroundColor:theme.colorScheme.onPrimaryContainer),onPressed:()=>showFormDialog(context,'Request correction',CorrectionForm(session:widget.session,day:record['work_day'])),child:Text(t(context,'Request correction')))),
    ]);
  }
  @override Widget build(BuildContext context) {
    final rows=[...widget.session.history,...extra];
    final shown=calendar?rows.where((r)=>r['work_day']==dayKey(selected)):rows;
    final shownList=shown.toList();
    final showMore=more&&widget.session.history.length==80;
    final prefix=<Widget>[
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
    ];
    return Pane.builder(emptyTitle:shownList.isEmpty?t(context,'No attendance on this day'):null,
      onRefresh:()async{await widget.session.refresh();setState((){extra.clear();page=1;more=true;});},
      itemCount:prefix.length+shownList.length+(showMore?1:0),
      itemBuilder:(context,index){
        if(index<prefix.length)return prefix[index];
        final rowIndex=index-prefix.length;
        if(rowIndex>=shownList.length)return TextButton(onPressed:fetching?null:loadMore,child:Text(t(context,'Load more')));
        return card(shownList[rowIndex]);
      });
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
    pageHeader(context,'Corrections',actions:[if(!all)HeaderAddButton(label:'Request correction',onPressed:()async{await showFormDialog(context,'Request correction',CorrectionForm(session:session,day:dayKey(riyadh())));if(mounted)setState(()=>revision++);})]),
    body:RemoteList(key:ValueKey(revision),api:session.api,path:'corrections',statusFilter:true,query:{if(all)'all':'1'},emptyTitle:'No correction requests',builder:(context,row,reload)=>CorrectionCard(
      row:row,name:all?row['name']?.toString():null,
      actions:all&&row['status']=='review'?[ReviewActions(session:session,path:'corrections/${row['id']}/review',reload:reload)]:const [],
    )),
  );
}
class CorrectionCard extends StatelessWidget {
  const CorrectionCard({super.key,required this.row,this.name,this.actions=const []});
  final Json row;
  final String? name;
  final List<Widget> actions;
  Color _blue(BuildContext context)=>Theme.of(context).brightness==Brightness.dark?const Color(0xff9fc5ff):const Color(0xff245a9d);
  List<String> _time(BuildContext context,dynamic value){
    if(value==null)return ['—'];
    final parsed=DateTime.tryParse(value.toString());if(parsed==null)return [latinDigits(value.toString())];
    final date=riyadh(parsed),hour=date.hour%12==0?12:date.hour%12;
    return ['$hour:${date.minute.toString().padLeft(2,'0')}',t(context,date.hour<12?'AM':'PM')];
  }
  @override Widget build(BuildContext context){
    final theme=Theme.of(context),status=row['status']?.toString()??'review',dark=theme.brightness==Brightness.dark;
    final accepted=status=='approved',rejected=status=='rejected';
    final statusColor=accepted?(dark?const Color(0xff95d2a8):const Color(0xff267347)):rejected?(dark?const Color(0xffffa7a0):const Color(0xffb64b48)):dark?const Color(0xffe5c475):const Color(0xff8b6b24);
    final statusFill=accepted?(dark?const Color(0xff183226):const Color(0xffe9f5ed)):rejected?(dark?const Color(0xff382321):const Color(0xfffbeceb)):dark?const Color(0xff332d1e):const Color(0xfffff7e5);
    final statusIcon=accepted?Icons.check_rounded:rejected?Icons.close_rounded:Icons.schedule_rounded;
    final day=DateTime.tryParse(row['work_day']?.toString()??'');
    Widget timeRow(String title,dynamic value,IconData icon)=>Row(children:[
      Icon(icon,size:19,color:_blue(context)),const SizedBox(width:8),
      Expanded(child:Text(t(context,title),style:theme.textTheme.bodyMedium)),
      SizedBox(width:96,child:Container(padding:const EdgeInsets.symmetric(horizontal:6,vertical:6),decoration:BoxDecoration(color:theme.brightness==Brightness.dark?const Color(0xff202d3d):const Color(0xffedf4fc),borderRadius:BorderRadius.circular(10)),child:FittedBox(fit:BoxFit.scaleDown,child:Row(mainAxisSize:MainAxisSize.min,textDirection:TextDirection.ltr,spacing:4,children:[
        Icon(Icons.access_time_rounded,size:14,color:_blue(context)),
        for(final part in _time(context,value))Text(part,textDirection:TextDirection.ltr,style:theme.textTheme.labelMedium?.copyWith(color:_blue(context),fontWeight:FontWeight.w600)),
      ])))),
    ]);
    return Panel(children:[
      Row(children:[
        Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(latinDigits(day==null?(row['work_day']?.toString()??'—'):MaterialLocalizations.of(context).formatFullDate(day)),style:theme.textTheme.titleSmall),
          if(name!=null&&name!.isNotEmpty)Padding(padding:const EdgeInsets.only(top:3),child:Text(name!,style:theme.textTheme.bodySmall?.copyWith(color:theme.colorScheme.onSurfaceVariant))),
        ])),
        Container(padding:const EdgeInsets.symmetric(horizontal:10,vertical:6),decoration:BoxDecoration(color:statusFill,borderRadius:BorderRadius.circular(10)),child:Row(mainAxisSize:MainAxisSize.min,children:[
          Icon(statusIcon,size:15,color:statusColor),const SizedBox(width:5),Text(t(context,status=='review'?'Pending':status),style:theme.textTheme.labelMedium?.copyWith(color:statusColor,fontWeight:FontWeight.w600)),
        ])),
      ]),
      const SizedBox(height:15),
      timeRow('New check-in time',row['requested_in'],Icons.login_outlined),
      const SizedBox(height:10),
      timeRow('New check-out time',row['requested_out'],Icons.logout_outlined),
      if((row['reason']?.toString()??'').isNotEmpty)Padding(padding:const EdgeInsets.only(top:14),child:Container(
        width:double.infinity,padding:const EdgeInsets.symmetric(horizontal:11,vertical:9),
        decoration:BoxDecoration(color:theme.brightness==Brightness.dark?const Color(0xff252a2f):const Color(0xfff3f5f6),borderRadius:BorderRadius.circular(9)),
        child:Text(row['reason'].toString(),style:theme.textTheme.bodySmall?.copyWith(color:theme.colorScheme.onSurfaceVariant)),
      )),
      if(row['response']!=null)Padding(padding:const EdgeInsets.only(top:10),child:Text('${t(context,'Response')}: ${row['response']}',style:theme.textTheme.bodySmall)),
      if(actions.isNotEmpty)...[const SizedBox(height:12),...actions],
    ]);
  }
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
  @override Widget build(BuildContext context)=>Padding(padding:const EdgeInsets.fromLTRB(16,12,16,16),child:Form(key:form,child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    Text(t(context,'Date'),style:Theme.of(context).textTheme.labelMedium?.copyWith(color:Theme.of(context).colorScheme.onSurfaceVariant)),
    const SizedBox(height:4),
    FlatActionButton(icon:Icons.calendar_month_outlined,label:latinDigits(dayKey(date)),onPressed:()async{
      final day=await showLatinDatePicker(context,initialDate:date,firstDate:DateTime(2020),lastDate:riyadh());if(day!=null)setState(()=>date=day);
    }),
    const SizedBox(height:9),
    Row(children:[for(var i=0;i<2;i++)...[
      if(i>0)const SizedBox(width:9),
      Expanded(child:Builder(builder:(c){
        final checkIn=i==0,time=checkIn?start:end;
        final label=t(c,checkIn?'New check-in time':'New check-out time');
        return Material(color:Theme.of(c).colorScheme.surface,borderRadius:BorderRadius.circular(12),child:InkWell(borderRadius:BorderRadius.circular(12),onTap:()async{
          final selected=await showLatinTimePicker(context,initialTime:TimeOfDay(hour:checkIn?6:15,minute:0));
          if(selected!=null)setState((){if(checkIn)start=selected;else end=selected;});
        },child:Container(padding:const EdgeInsets.symmetric(horizontal:10,vertical:9),decoration:BoxDecoration(borderRadius:BorderRadius.circular(12),border:Border.all(color:Theme.of(c).dividerColor)),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(label,maxLines:1,overflow:TextOverflow.ellipsis,style:Theme.of(c).textTheme.labelSmall?.copyWith(color:Theme.of(c).colorScheme.onSurfaceVariant)),
          const SizedBox(height:3),Row(children:[Icon(checkIn?Icons.login_outlined:Icons.logout_outlined,size:15,color:Theme.of(c).colorScheme.primary),const SizedBox(width:5),Expanded(child:Text(latinDigits(time?.format(context)??'—'),style:Theme.of(c).textTheme.bodyMedium))]),
        ]))));
      })),
    ]]),
    const SizedBox(height:9),field(context,reason,'Reason',lines:2),
    Submit(label:'Submit',action:()async{
      if(!form.currentState!.validate())return;
      if(start==null&&end==null){notify(context,t(context,'Choose at least one time'));return;}
      await widget.session.api.json('corrections',method:'POST',body:{'work_day':dayKey(date),'requested_in':timestamp(start),'requested_out':timestamp(end),'reason':reason.text.trim()});
      if(context.mounted){Navigator.pop(context);await showSuccessOverlay(context,title:Localizations.localeOf(context).languageCode=='ar'?'تم إرسال طلب التصحيح':'Correction request sent');}
    }),
  ])));
}
