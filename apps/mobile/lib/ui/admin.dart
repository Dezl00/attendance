import 'package:flutter/material.dart';
import '../data/api.dart';
import '../data/session.dart';
import '../i18n.dart';
import 'account.dart';
import 'common.dart';
import 'reports.dart';
import 'employee.dart';
import 'admin_records.dart';
import 'leave_notifications.dart';

class Admin extends StatelessWidget {
  const Admin({super.key,required this.session});
  final Session session;
  @override Widget build(BuildContext context)=>Pane(onRefresh:session.refresh,children:[
    Text(t(context,'Administration'),style:Theme.of(context).textTheme.headlineSmall),const SizedBox(height:20),
    _Dashboard(key:ValueKey(session.revision),session:session),
    Text(t(context,'Quick actions'),style:Theme.of(context).textTheme.titleMedium),const SizedBox(height:12),
    Wrap(spacing:10,runSpacing:10,children:[
      FilledButton.icon(onPressed:()=>showPage(context,'Leave requests',LeaveReviewsPage(session:session)),icon:const Icon(Icons.event_note_outlined),label:Text(t(context,'Leave requests'))),
      FilledButton.tonalIcon(onPressed:()=>showPage(context,'Employees',Directory(session:session)),icon:const Icon(Icons.people_outline),label:Text(t(context,'Employees'))),
      FilledButton.tonalIcon(onPressed:()=>showPage(context,'Projects',Projects(session:session)),icon:const Icon(Icons.apartment_outlined),label:Text(t(context,'Projects'))),
      FilledButton.tonalIcon(onPressed:()=>showPage(context,'Reports',Reports(session:session)),icon:const Icon(Icons.bar_chart_rounded),label:Text(t(context,'Reports'))),
    ]),const SizedBox(height:20),
    Panel(children:[
      _go(context,'Employees',Icons.people_outline,Directory(session:session)),
      _go(context,'Administrators',Icons.admin_panel_settings_outlined,Directory(session:session,administrators:true)),
      _go(context,'Projects',Icons.apartment_outlined,Projects(session:session)),
      ListTile(leading:const Icon(Icons.fact_check_outlined),title:Text(t(context,'Attendance')),onTap:()async{
        final person=await pickRow(context,session,'employees','Employees',(row)=>"${row['employee_no']} · ${row['name']}");
        if(person==null||!context.mounted)return;
        await showPage(context,'Attendance',RemoteList(api:session.api,path:'attendance/history',query:{'employee':person['id']},
          builder:(c,row,_)=>Panel(children:[Text(row['work_day']),detail(c,'Check in',stamp(row['in_at'])),
            detail(c,'Check out',stamp(row['out_at'])),detail(c,'Check-in project',row['in_project']),detail(c,'Net minutes',row['net_minutes'])])));
      }),
      _go(context,'Pending reviews',Icons.rule_folder_outlined,Reviews(session:session)),
      _go(context,'Leave requests',Icons.event_note_outlined,LeaveReviewsPage(session:session)),
      _go(context,'Corrections',Icons.edit_calendar_outlined,Corrections(session:session,all:true)),
      _go(context,'Exceptions',Icons.event_available_outlined,AdminRecords(session:session,exceptions:true)),
      _go(context,'Adjustments',Icons.receipt_long_outlined,AdminRecords(session:session,exceptions:false)),
      _go(context,'Policy history',Icons.history,RemoteList(api:session.api,path:'policy/history',builder:(c,row,_)=>Panel(children:[
        Text(stamp(row['effective_at'])),detail(c,'Reason',row['reason']),detail(c,'GPS accuracy (m)',row['max_accuracy']),
      ]))),
      _go(context,'Reports',Icons.description_outlined,Reports(session:session)),
      _go(context,'Devices and sessions',Icons.devices_other_outlined,Directory(session:session)),
      _go(context,'Audit log',Icons.history_outlined,AuditLog(session:session)),
      _go(context,'Settings',Icons.settings_outlined,PolicyEditor(session:session)),
    ])
  ]);
  Widget _go(BuildContext c,String label,IconData icon,Widget screen)=>ListTile(contentPadding:EdgeInsets.zero,leading:Icon(icon),title:Text(t(c,label)),trailing:const Icon(Icons.chevron_right),onTap:()=>showPage(c,label,screen));
}

class _Dashboard extends StatefulWidget{const _Dashboard({super.key,required this.session});final Session session;@override State<_Dashboard> createState()=>_DashboardState();}
class _DashboardState extends State<_Dashboard>{
  Json? data; Object? error;
  @override void initState(){super.initState();load();}
  Future<void> load()async{try{final v=await widget.session.api.json('dashboard') as Json;if(mounted)setState((){data=v;error=null;});}catch(e){if(mounted)setState(()=>error=e);}}
  @override Widget build(BuildContext c){
    if(data==null&&error==null)return const SizedBox(height:280,child:Skeleton(rows:2));
    if(error!=null)return Hint(error!,retry:load);
    final s=data!['stats'] as Json;
    final stats=<String>['employees','active','checked_in','completed','open','absent','pending',if(s['late']!=null)'late'];
    final colors=[const Color(0xff1765ad),const Color(0xff167548),const Color(0xff7054b5),const Color(0xffb86d16)];
    final allTrend=(data!['trend'] as List).cast<Json>();
    final trend=allTrend.skip(allTrend.length>7?allTrend.length-7:0).toList();
    final peak=trend.map((row)=>(row['count'] as num?)?.toInt()??0).fold<int>(1,(max,count)=>count>max?count:max);
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      LayoutBuilder(builder:(c,constraints){final columns=constraints.maxWidth>600?4:2;final width=(constraints.maxWidth-12*(columns-1))/columns;
        return Wrap(spacing:12,runSpacing:12,children:[for(var i=0;i<stats.length;i++)Container(width:width,padding:const EdgeInsets.all(16),
          decoration:BoxDecoration(color:colors[i%colors.length].withValues(alpha:.09),borderRadius:BorderRadius.circular(16)),
          child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(t(c,stats[i]=='checked_in'?'Check in':stats[i]=='completed'?'Completed':stats[i]=='pending'?'Pending reviews':stats[i]=='open'?'Open records':stats[i]=='late'?'Late employees':stats[i]),maxLines:2,overflow:TextOverflow.ellipsis),
            const SizedBox(height:8),Text('${s[stats[i]]??0}',style:Theme.of(c).textTheme.headlineMedium?.copyWith(color:colors[i%colors.length],fontWeight:FontWeight.w600)),
          ]))]);
      }),
      const SizedBox(height:16),Panel(children:[
        Text(t(c,'Attendance trend'),style:Theme.of(c).textTheme.titleMedium),const SizedBox(height:16),
        SizedBox(height:112,child:Row(crossAxisAlignment:CrossAxisAlignment.end,children:[for(final row in trend)Expanded(child:Padding(padding:const EdgeInsets.symmetric(horizontal:3),child:Column(mainAxisAlignment:MainAxisAlignment.end,children:[
          Text('${row['count']??0}',style:Theme.of(c).textTheme.labelSmall),const SizedBox(height:4),
          Expanded(child:Align(alignment:Alignment.bottomCenter,child:FractionallySizedBox(widthFactor:.65,heightFactor:(((row['count'] as num?)?.toDouble()??0)/peak).clamp(.025,1.0),child:DecoratedBox(decoration:BoxDecoration(color:Theme.of(c).colorScheme.primary,borderRadius:BorderRadius.circular(5)))))),
          const SizedBox(height:6),Text((row['day'] as String).substring(8),style:Theme.of(c).textTheme.labelSmall),
        ])))])),
      ]),
      Panel(children:[
        Text(t(c,'Attendance overview'),style:Theme.of(c).textTheme.titleMedium),const SizedBox(height:16),
        Row(children:[SizedBox.square(dimension:90,child:Stack(alignment:Alignment.center,children:[
          SizedBox.expand(child:CircularProgressIndicator(value:((s['checked_in'] as num)/((s['active'] as num)>0?s['active']:1)).clamp(0,1).toDouble(),strokeWidth:9,backgroundColor:Theme.of(c).colorScheme.surfaceContainerHighest,color:const Color(0xff167548))),
          Text('${((s['checked_in'] as num)/((s['active'] as num)>0?s['active']:1)*100).clamp(0,100).round()}%',style:Theme.of(c).textTheme.titleLarge),
        ])),const SizedBox(width:24),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(t(c,'Attendance rate'),style:Theme.of(c).textTheme.titleSmall),
          const SizedBox(height:6),Text('${s['checked_in']} / ${s['active']} ${t(c,'Employees')}'),
        ]))]),
      ]),
      Panel(children:[Text(t(c,'Projects'),style:Theme.of(c).textTheme.titleMedium),for(final row in (data!['projects'] as List).cast<Json>())detail(c,row['name'].toString(),row['count'])])
    ]);
  }
}

class Directory extends StatefulWidget{
  const Directory({super.key,required this.session,this.administrators=false});final Session session;final bool administrators;
  @override State<Directory> createState()=>_DirectoryState();
}
class _DirectoryState extends State<Directory>{
  int revision=0;
  Session get session=>widget.session;
  @override Widget build(BuildContext c)=>Column(children:[
    Padding(padding:const EdgeInsets.all(16),child:FilledButton(onPressed:()=>showPage(c,'Add employee',PersonEditor(session:session,adminRole:widget.administrators,reload:(){if(mounted)setState(()=>revision++);})),child:Text(t(c,'Add employee')))),
    Expanded(child:RemoteList(key:ValueKey(revision),api:session.api,path:'employees',query:{if(widget.administrators)'role':'admin'},builder:(c,row,reload)=>Panel(children:[
      ListTile(contentPadding:EdgeInsets.zero,title:Text(row['name']),subtitle:Text('${row['employee_no']} · ${row['phone']}'),trailing:Status(row['active']==true?'active':'inactive'),
        onTap:()=>showPage(c,'Employee details',PersonEditor(session:session,person:row,reload:reload))),
    ])))
  ]);
}

class PersonEditor extends StatefulWidget{
  const PersonEditor({super.key,required this.session,this.person,this.adminRole=false,required this.reload});final Session session;final Json? person;final bool adminRole;final VoidCallback reload;
  @override State<PersonEditor> createState()=>_PersonEditorState();
}
class _PersonEditorState extends State<PersonEditor>{
  final form=GlobalKey<FormState>();
  late final name=TextEditingController(text:widget.person?['name']??''),number=TextEditingController(text:widget.person?['employee_no']??''),phone=TextEditingController(text:widget.person?['phone']??''),password=TextEditingController();
  late String type=(widget.person?['employee_type'] as String?)??'worker',role=widget.person?['role']=='owner'?'admin':(widget.person?['role'] as String?)??(widget.adminRole?'admin':'employee');late bool active=widget.person?['active'] as bool? ?? true;
  @override void dispose(){name.dispose();number.dispose();phone.dispose();password.dispose();super.dispose();}
  @override Widget build(BuildContext c)=>Pane(children:[Form(key:form,child:Panel(children:[
    field(c,name,'Name'),field(c,number,'Employee ID'),field(c,phone,'Mobile number',keyboard:TextInputType.phone),
    DropdownButtonFormField<String>(initialValue:type,decoration:InputDecoration(labelText:t(c,'Employee type')),items:const ['worker','supervisor','engineer','administrative'].map((x)=>DropdownMenuItem<String>(value:x,child:Text(x))).toList(),onChanged:(x)=>setState(()=>type=x!)),
    DropdownButtonFormField<String>(initialValue:role,decoration:InputDecoration(labelText:t(c,'Role')),items:const ['employee','admin'].map((x)=>DropdownMenuItem<String>(value:x,child:Text(x))).toList(),onChanged:widget.person?['role']=='owner'?null:(x)=>setState(()=>role=x!)),
    SwitchListTile(contentPadding:EdgeInsets.zero,value:active,title:Text(t(c,'Active')),onChanged:widget.person?['role']=='owner'?null:(x)=>setState(()=>active=x)),
    field(c,password,'New password',secret:true,required:widget.person==null),
    Submit(label:'Save',action:()async{if(!form.currentState!.validate())return;final body=<String,dynamic>{'name':name.text.trim(),'employee_no':number.text.trim(),'phone':phone.text.trim(),'employee_type':type,if(widget.person?['role']!='owner') ...{'role':role,'active':active}};if(password.text.isNotEmpty)body['password']=password.text;await widget.session.api.json(widget.person==null?'employees':'employees/${widget.person!['id']}',method:widget.person==null?'POST':'PATCH',body:body);widget.reload();if(c.mounted)Navigator.pop(c);}),
    if(widget.person!=null)TextButton(onPressed:()=>showPage(c,'Devices and sessions',Devices(session:widget.session,employee:widget.person!['id'])),child:Text(t(c,'Devices and sessions'))),
  ]))]);
}

class Projects extends StatefulWidget{
  const Projects({super.key,required this.session});final Session session;
  @override State<Projects> createState()=>_ProjectsState();
}
class _ProjectsState extends State<Projects>{
  int revision=0;
  Session get session=>widget.session;
  @override Widget build(BuildContext c)=>Column(children:[
    Padding(padding:const EdgeInsets.all(16),child:FilledButton(onPressed:()=>showPage(c,'Add project',ProjectEditor(session:session,reload:(){if(mounted)setState(()=>revision++);})),child:Text(t(c,'Add project')))),
    Expanded(child:RemoteList(key:ValueKey(revision),api:session.api,path:'projects?all=1',builder:(c,row,reload)=>Panel(children:[
      ListTile(contentPadding:EdgeInsets.zero,title:Text(row['name']),subtitle:Text('${row['code']} · ${row['region']}'),trailing:Status(row['active']==true?'active':'inactive'),onTap:()=>showPage(c,'Projects',ProjectEditor(session:session,project:row,reload:reload)))
    ])))
  ]);
}
class ProjectEditor extends StatefulWidget{const ProjectEditor({super.key,required this.session,this.project,required this.reload});final Session session;final Json? project;final VoidCallback reload;@override State<ProjectEditor> createState()=>_ProjectEditorState();}
class _ProjectEditorState extends State<ProjectEditor>{
  final form=GlobalKey<FormState>();late final name=TextEditingController(text:widget.project?['name']??''),code=TextEditingController(text:widget.project?['code']??''),region=TextEditingController(text:widget.project?['region']??''),address=TextEditingController(text:widget.project?['address']??''),description=TextEditingController(text:widget.project?['description']??''),latitude=TextEditingController(text:'${widget.project?['latitude']??''}'),longitude=TextEditingController(text:'${widget.project?['longitude']??''}'),radius=TextEditingController(text:'${widget.project?['radius']??100}');late bool active=widget.project?['active']??true;
  @override void dispose(){for(final x in [name,code,region,address,description,latitude,longitude,radius])x.dispose();super.dispose();}
  @override Widget build(BuildContext c)=>Pane(children:[Form(key:form,child:Panel(children:[
    field(c,name,'Name'),field(c,code,'Code'),field(c,region,'Region'),field(c,address,'Address',required:false),field(c,description,'Description',required:false,lines:3),field(c,latitude,'Latitude',keyboard:TextInputType.number),field(c,longitude,'Longitude',keyboard:TextInputType.number),field(c,radius,'Radius (m)',keyboard:TextInputType.number),
    SwitchListTile(contentPadding:EdgeInsets.zero,value:active,title:Text(t(c,'Active')),onChanged:(x)=>setState(()=>active=x)),
    Submit(label:'Save',action:()async{if(!form.currentState!.validate())return;final lat=double.tryParse(latitude.text),lon=double.tryParse(longitude.text),r=int.tryParse(radius.text);if(lat==null||lon==null||r==null){notify(c,t(c,'Numbers are invalid'));return;}await widget.session.api.json(widget.project==null?'projects':'projects/${widget.project!['id']}',method:widget.project==null?'POST':'PATCH',body:{'name':name.text.trim(),'code':code.text.trim(),'region':region.text.trim(),'address':address.text.trim(),'description':description.text.trim(),'latitude':lat,'longitude':lon,'radius':r,'active':active});widget.reload();if(c.mounted)Navigator.pop(c);})
  ]))]);
}

class Reviews extends StatelessWidget{
  const Reviews({super.key,required this.session});final Session session;
  @override Widget build(BuildContext c)=>RemoteList(api:session.api,path:'events?review=1',builder:(c,row,reload)=>Panel(children:[
    Text('${t(c,row['kind'])} · ${row['name']}',style:Theme.of(c).textTheme.titleMedium),Status(row['status']),detail(c,'Location accuracy',row['accuracy']),detail(c,'Reason',row['reason']),
    if(row['status']=='review')Wrap(spacing:10,children:[for(final approve in [true,false])Submit(label:approve?'Approve':'Reject',action:()async{final reason=await reviewReason(c,approve?'Approve':'Reject');if(reason==null)return;await session.api.json('events/${row['id']}/review',method:'POST',body:{'approve':approve,'reason':reason});reload();await session.refresh();})])
  ]));
}
class AuditLog extends StatelessWidget{const AuditLog({super.key,required this.session});final Session session;@override Widget build(BuildContext c)=>RemoteList(api:session.api,path:'audit',builder:(c,row,reload)=>Panel(children:[Text(row['action'],style:Theme.of(c).textTheme.titleMedium),detail(c,'Date',stamp(row['created_at'])),detail(c,'Name',row['name']),detail(c,'Status',row['subject'])]));}
class PolicyEditor extends StatefulWidget{const PolicyEditor({super.key,required this.session});final Session session;@override State<PolicyEditor> createState()=>_PolicyEditorState();}
class _PolicyEditorState extends State<PolicyEditor>{
  Json? policy;Object? error;final reason=TextEditingController();
  @override void initState(){super.initState();load();}@override void dispose(){reason.dispose();super.dispose();}
  Future<void> load()async{try{final p=await widget.session.api.json('policy') as Json;if(mounted)setState((){policy=p;error=null;});}catch(e){if(mounted)setState(()=>error=e);}}
  @override Widget build(BuildContext c){if(policy==null&&error==null)return const Skeleton();if(error!=null)return Hint(error!,retry:load);final p=policy!;return Pane(children:[Form(child:Panel(children:[
    for(final item in [('late_enabled','Enable lateness'),('grace_enabled','Enable grace period'),('warnings','Warnings'),('deductions','Deductions')])SwitchListTile(contentPadding:EdgeInsets.zero,value:p[item.$1] as bool,title:Text(t(c,item.$2)),onChanged:(x)=>setState(()=>p[item.$1]=x)),
    TextFormField(initialValue:'${p['grace_minutes']}',keyboardType:TextInputType.number,decoration:InputDecoration(labelText:t(c,'Grace period (minutes)')),onChanged:(x)=>p['grace_minutes']=int.tryParse(x)??p['grace_minutes']),
    TextFormField(initialValue:'${p['max_accuracy']}',keyboardType:TextInputType.number,decoration:InputDecoration(labelText:t(c,'GPS accuracy (m)')),onChanged:(x)=>p['max_accuracy']=int.tryParse(x)??p['max_accuracy']),
    DropdownButtonFormField<String>(initialValue:p['overtime'] as String,decoration:InputDecoration(labelText:t(c,'Overtime')),items:const ['record','automatic','approval'].map((x)=>DropdownMenuItem<String>(value:x,child:Text(x))).toList(),onChanged:(x)=>p['overtime']=x),
    field(c,reason,'Reason'),Submit(label:'Save',action:()async{await widget.session.api.json('policy',method:'PATCH',body:{...p,'reason':reason.text.trim()});await load();if(c.mounted)notify(c,t(c,'Updated'),error:false);})
  ]))]);}
}
