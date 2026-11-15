import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import '../data/api.dart';
import '../data/session.dart';
import '../i18n.dart';
import 'common.dart';
import 'shift.dart';
import 'project_proximity.dart';

class Home extends StatelessWidget {
  const Home({super.key,required this.session});
  final Session session;
  @override Widget build(BuildContext context) {
    final s=session;
    return Pane(onRefresh:s.resume,children:[
      ShiftCard(session:s),
      ProjectProximity(session:s),
      Panel(children:[Text(t(context,'Working hours')),Text('6:00 ${t(context,"AM")} – 3:00 ${t(context,"PM")}',textDirection:TextDirection.ltr)]),
      if(s.error!=null)Hint(s.error!,retry:s.resume),
      if(s.error is Failure && (s.error as Failure).code.startsWith('location'))TextButton(onPressed:Geolocator.openAppSettings,child:Text(t(context,'Open device settings'))),
      Panel(children:[
        ListTile(contentPadding:EdgeInsets.zero,leading:const Icon(Icons.date_range_outlined),title:Text(t(context,'Weekly schedule')),
          onTap:(){
            final today=riyadh();
            final start=today.subtract(Duration(days:(today.weekday+1)%7));
            final ar=Localizations.localeOf(context).languageCode=='ar';
            final weekdays=ar?['الاثنين','الثلاثاء','الأربعاء','الخميس','الجمعة','السبت','الأحد']:['Monday','Tuesday','Wednesday','Thursday','Friday','Saturday','Sunday'];
            showPage(context,'Weekly schedule',Pane(children:[for(final day in List.generate(7,(i)=>start.add(Duration(days:i))))
              ListTile(title:Text(weekdays[day.weekday-1]),subtitle:Text(dayKey(day)),
                trailing:Text(day.weekday==DateTime.friday?t(context,'Weekly day off'):'6:00 ${t(context,"AM")} – 3:00 ${t(context,"PM")}'))]));
          }),
        if(s.admin)ListTile(contentPadding:EdgeInsets.zero,leading:const Icon(Icons.sync),title:Text(t(context,'Queue and synchronization')),
          trailing:Text('${s.queue.where((q)=>q['status']=='pending').length}'),onTap:()=>showPage(context,'Queue and synchronization',QueuePage(session:s))),
        ListTile(contentPadding:EdgeInsets.zero,leading:const Icon(Icons.edit_calendar_outlined),title:Text(t(context,'Corrections')),
          onTap:()=>showPage(context,'Corrections',Corrections(session:s))),
        if(s.admin)ListTile(contentPadding:EdgeInsets.zero,leading:const Icon(Icons.location_on_outlined),title:Text(t(context,'Projects')),
          onTap:()=>showPage(context,'Projects',Pane(children:[for(final p in s.projects)Panel(children:[
            Text(p['name'],style:Theme.of(context).textTheme.titleMedium),detail(context,'Region',p['region']),detail(context,'Radius (m)',p['radius']),
          ])]))),
      ]),
    ]);
  }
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
  Widget card(Json record)=>Panel(children:[
    ListTile(contentPadding:EdgeInsets.zero,title:Text(record['work_day']),subtitle:Text(record['out_at']==null?t(context,'Open'):t(context,'Completed')),
      trailing:const Icon(Icons.chevron_right),onTap:()=>showPage(context,'Attendance details',Pane(children:[Panel(children:[
        detail(context,'Date',record['work_day']),detail(context,'Check in',stamp(record['in_at'])),detail(context,'Check out',stamp(record['out_at'])),
        detail(context,'Check-in project',record['in_project']),detail(context,'Check-out project',record['out_project']),detail(context,'Net minutes',record['net_minutes']),
        if(record['late_minutes']!=null)detail(context,'Late minutes',record['late_minutes']),
        TextButton(onPressed:()=>showPage(context,'Request correction',CorrectionForm(session:widget.session,day:record['work_day'])),child:Text(t(context,'Request correction'))),
      ])]))),
  ]);
  @override Widget build(BuildContext context) {
    final rows=[...widget.session.history,...extra];
    final shown=calendar?rows.where((r)=>r['work_day']==dayKey(selected)):rows;
    return Pane(onRefresh:()async{await widget.session.refresh();setState((){extra.clear();page=1;more=true;});},children:[
      Row(children:[Expanded(child:Text(t(context,'History'),style:Theme.of(context).textTheme.headlineSmall)),
        IconButton(tooltip:t(context,calendar?'List':'Calendar'),onPressed:()=>setState(()=>calendar=!calendar),icon:Icon(calendar?Icons.list:Icons.calendar_month))]),
      if(calendar)...[
        Row(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[
          IconButton(onPressed:()=>setState(()=>selected=DateTime(selected.year,selected.month-1,1)),icon:const Icon(Icons.chevron_left)),
          Text(MaterialLocalizations.of(context).formatMonthYear(selected),style:Theme.of(context).textTheme.titleMedium),
          IconButton(onPressed:()=>setState(()=>selected=DateTime(selected.year,selected.month+1,1)),icon:const Icon(Icons.chevron_right)),
        ]),
        SizedBox(height:76,child:ListView.separated(controller:ScrollController(initialScrollOffset:(selected.day-1)*70.0),scrollDirection:Axis.horizontal,itemCount:DateTime(selected.year,selected.month+1,0).day,separatorBuilder:(_,__)=>const SizedBox(width:8),itemBuilder:(c,i){
          final day=DateTime(selected.year,selected.month,i+1);
          final ar=Localizations.localeOf(c).languageCode=='ar';
          final names=ar?['اثن','ثلا','أرب','خمي','جمع','سبت','أحد']:['Mon','Tue','Wed','Thu','Fri','Sat','Sun'];
          return ChoiceChip(selected:selected.day==i+1,onSelected:(_)=>setState(()=>selected=day),selectedColor:Theme.of(c).colorScheme.primary, label:Column(mainAxisSize:MainAxisSize.min,children:[Text(names[day.weekday-1]),Text('${i+1}',style:TextStyle(fontSize:20,color:selected.day==i+1?Theme.of(c).colorScheme.onPrimary:null))]));
        })),
      ],
      const SizedBox(height:16),
      if(shown.isEmpty)Text(t(context,'No attendance on this day')),
      for(final row in shown)card(row),
      if(more&&widget.session.history.length==80)TextButton(onPressed:fetching?null:loadMore,child:Text(t(context,'Load more'))),
      TextButton(onPressed:()=>showPage(context,'Request correction',CorrectionForm(session:widget.session,day:dayKey(selected))),child:Text(t(context,'Request correction'))),
    ]);
  }
}
class Corrections extends StatelessWidget {
  const Corrections({super.key,required this.session,this.all=false});
  final Session session; final bool all;
  @override Widget build(BuildContext context)=>Column(children:[
    if(!all)Padding(padding:const EdgeInsets.all(16),child:FilledButton(onPressed:()=>showPage(context,'Request correction',CorrectionForm(session:session,day:dayKey(riyadh()))),child:Text(t(context,'Request correction')))),
    Expanded(child:RemoteList(api:session.api,path:'corrections',query:{if(all)'all':'1'},builder:(context,row,reload)=>Panel(children:[
      Text('${row['work_day']} ${all?row['name']:''}',style:Theme.of(context).textTheme.titleMedium),
      Status(row['status']),detail(context,'New check-in time',stamp(row['requested_in'])),detail(context,'New check-out time',stamp(row['requested_out'])),
      Text(row['reason']),if(row['response']!=null)detail(context,'Response',row['response']),
      if(all&&row['status']=='review')ReviewActions(session:session,path:'corrections/${row['id']}/review',reload:reload),
    ]))),
  ]);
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
    ListTile(title:Text(t(context,'Date')),subtitle:Text(dayKey(date)),trailing:const Icon(Icons.calendar_month),onTap:()async{
      final day=await showDatePicker(context:context,initialDate:date,firstDate:DateTime(2020),lastDate:riyadh());if(day!=null)setState(()=>date=day);
    }),
    for(final checkIn in [true,false])ListTile(title:Text(t(context,checkIn?'New check-in time':'New check-out time')),
      subtitle:Text((checkIn?start:end)?.format(context)??'—'),trailing:const Icon(Icons.access_time),onTap:()async{
        final time=await showTimePicker(context:context,initialTime:TimeOfDay(hour:checkIn?6:15,minute:0));
        if(time!=null)setState((){if(checkIn)start=time;else end=time;});
      }),
    const SizedBox(height:16),field(context,reason,'Reason',lines:3),
    Submit(label:'Submit',action:()async{
      if(!form.currentState!.validate())return;
      if(start==null&&end==null){notify(context,t(context,'Choose at least one time'));return;}
      await widget.session.api.json('corrections',method:'POST',body:{'work_day':dayKey(date),'requested_in':timestamp(start),'requested_out':timestamp(end),'reason':reason.text.trim()});
      if(context.mounted){notify(context,t(context,'Sent for review'));Navigator.pop(context);}
    }),
  ]))]);
}
