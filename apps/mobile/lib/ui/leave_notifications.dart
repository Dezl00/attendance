import 'dart:convert';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../data/api.dart';
import '../data/session.dart';
import '../i18n.dart';
import 'common.dart';

class LeaveRequestPage extends StatefulWidget implements OwnPageHeader {
  const LeaveRequestPage({super.key,required this.session});
  final Session session;
  @override State<LeaveRequestPage> createState()=>_LeaveRequestPageState();
}
class _LeaveRequestPageState extends State<LeaveRequestPage> {
  final form=GlobalKey<FormState>(),reason=TextEditingController();
  String kind='ordinary';
  late DateTime start=DateUtils.dateOnly(riyadh()),end=start;
  PlatformFile? attachment;
  Uint8List? attachmentBytes;
  bool busy=false,formOpen=false;
  StateSetter? updateDialog;
  void updateForm(VoidCallback change){setState(change);updateDialog?.call((){});}
  int revision=0;
  @override void dispose(){reason.dispose();super.dispose();}
  Future<void> pickAttachment()async{
    try{
      final result=await FilePicker.pickFiles(type:FileType.custom,allowedExtensions:const['pdf','jpg','jpeg','png'],withData:true);
      if(result==null||result.files.isEmpty)return;
      final file=result.files.first;
      final length=file.size;
      if(length>3*1024*1024){if(mounted)notify(context,t(context,'Attachment too large'));return;}
      final bytes=file.bytes;
      if(bytes==null){if(mounted)notify(context,issue(context,const Failure('invalid_fields')));return;}
      if(mounted)updateForm((){attachment=file;attachmentBytes=bytes;});
    }catch(e){if(mounted)notify(context,issue(context,e));}
  }
  Future<void> submit()async{
    if(!form.currentState!.validate())return;
    if(end.isBefore(start)){notify(context,t(context,'Choose a valid date range'));return;}
    if(kind=='sick'&&attachmentBytes==null){notify(context,t(context,'Medical proof is required'));return;}
    updateForm(()=>busy=true);
    try{
      final file=kind=='sick'?attachment:null,bytes=kind=='sick'?attachmentBytes:null;
      await widget.session.api.json('leaves',method:'POST',body:{'kind':kind,'start_day':dayKey(start),'end_day':dayKey(end),'reason':reason.text.trim(),
        if(file!=null&&bytes!=null)'attachment_name':file.name,
        if(file!=null&&bytes!=null)'attachment_type':_mime(file.name),
        if(file!=null&&bytes!=null)'attachment_data':'data:${_mime(file.name)};base64,${base64Encode(bytes)}',
      });
      if(!mounted)return;
      if(formOpen)Navigator.pop(context);
      reason.clear();setState((){attachment=null;attachmentBytes=null;formOpen=false;revision++;});
      notify(context,t(context,'Leave request sent'),error:false);
    }catch(e){if(mounted)notify(context,issue(context,e));}
    finally{if(mounted)updateForm(()=>busy=false);}
  }
  String _mime(String name){final ext=name.toLowerCase().split('.').last;return ext=='pdf'?'application/pdf':ext=='png'?'image/png':'image/jpeg';}
  Future<void> chooseDate(bool isStart)async{
    final selected=await showLatinDatePicker(context,initialDate:isStart?start:end,firstDate:DateTime(2020),lastDate:DateTime(riyadh().year+3));
    if(selected!=null)updateForm(()=>isStart?start=selected:end=selected);
  }
  Widget dateChoice(String label,DateTime value,VoidCallback onTap){
    final theme=Theme.of(context);
    return Expanded(child:Material(color:theme.colorScheme.surface,borderRadius:BorderRadius.circular(12),child:InkWell(
      onTap:onTap,borderRadius:BorderRadius.circular(12),child:Container(
        padding:const EdgeInsets.symmetric(horizontal:12,vertical:9),
        decoration:BoxDecoration(borderRadius:BorderRadius.circular(12),border:Border.all(color:theme.dividerColor)),
        child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(t(context,label),style:theme.textTheme.labelSmall?.copyWith(color:theme.colorScheme.onSurfaceVariant)),
          const SizedBox(height:3),Text(latinDigits(dayKey(value)),textDirection:TextDirection.ltr,style:theme.textTheme.bodyMedium),
        ]),
      ),
    )));
  }
  Future<void> openForm()async{
    setState(()=>formOpen=true);
    await showFormDialog(context,'Request leave',StatefulBuilder(builder:(c,setDialog){
      updateDialog=setDialog;
      return Padding(padding:const EdgeInsets.fromLTRB(16,12,16,16),child:Form(key:form,child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        DropdownButtonFormField<String>(initialValue:kind,isExpanded:true,elevation:0,borderRadius:BorderRadius.circular(12),
          dropdownColor:Theme.of(context).colorScheme.surface,menuMaxHeight:220,
          decoration:InputDecoration(labelText:t(context,'Leave type')),items:[
          DropdownMenuItem(value:'ordinary',child:Text(t(context,'Ordinary leave'))),DropdownMenuItem(value:'sick',child:Text(t(context,'Sick leave'))),
        ],onChanged:(value)=>updateForm(()=>kind=value??'ordinary')),
        const SizedBox(height:9),
        Row(children:[dateChoice('From',start,()=>chooseDate(true)),const SizedBox(width:9),dateChoice('To',end,()=>chooseDate(false))]),
        if(kind=='sick')Padding(padding:const EdgeInsets.only(top:9,bottom:4),child:FlatActionButton(
          icon:Icons.attach_file_rounded,label:attachment?.name??t(context,'Attach medical proof'),onPressed:busy?null:pickAttachment,
        )),
        const SizedBox(height:6),field(context,reason,'Reason',lines:2),
        Submit(label:'Submit leave request',enabled:!busy,action:submit),
      ])));
    }));
    updateDialog=null;
    if(mounted)setState(()=>formOpen=false);
  }
  @override Widget build(BuildContext context)=>Scaffold(
    appBar:pageHeader(context,Localizations.localeOf(context).languageCode=='ar'?'الإجازات':'Leaves',actions:[TextButton(onPressed:openForm,child:Text(t(context,'Request leave'),style:const TextStyle(color:Colors.white)))]),
    body:RemoteList(key:ValueKey(revision),api:widget.session.api,path:'leaves',statusFilter:true,emptyTitle:'No leave requests',
      builder:(c,row,_)=>LeaveCard(row:row,name:widget.session.user?['name']?.toString()??'—')),
  );
}

class LeaveCard extends StatelessWidget {
  const LeaveCard({super.key,required this.row,required this.name,this.actions=const []});
  final Json row;
  final String name;
  final List<Widget> actions;
  @override Widget build(BuildContext context){
    final theme=Theme.of(context),colors=theme.colorScheme,status=row['status']?.toString()??'review',dark=theme.brightness==Brightness.dark;
    final approved=status=='approved',rejected=status=='rejected';
    final statusColor=approved?(dark?const Color(0xff95d2a8):const Color(0xff287448)):rejected?(dark?const Color(0xffffa7a0):const Color(0xffb64a46)):dark?const Color(0xffe5c475):const Color(0xff8b6b24);
    final statusFill=approved?(dark?const Color(0xff183226):const Color(0xffe9f5ed)):rejected?(dark?const Color(0xff382321):const Color(0xfffbeceb)):dark?const Color(0xff332d1e):const Color(0xfffff7e5);
    final statusIcon=approved?Icons.check_rounded:rejected?Icons.close_rounded:Icons.schedule_rounded;
    final kind=row['kind']=='sick'?'Sick leave':'Ordinary leave';
    final start=latinDigits(row['start_day']?.toString()??'—'),end=latinDigits(row['end_day']?.toString()??'—');
    return Panel(children:[
      Row(children:[
        Container(width:38,height:38,decoration:BoxDecoration(color:statusFill,borderRadius:BorderRadius.circular(12)),child:Icon(Icons.event_available_outlined,color:statusColor,size:20)),
        const SizedBox(width:10),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(name,style:theme.textTheme.titleSmall,overflow:TextOverflow.ellipsis),
          const SizedBox(height:2),Text(t(context,kind),style:theme.textTheme.bodySmall?.copyWith(color:colors.onSurfaceVariant)),
        ])),
        const SizedBox(width:8),Container(padding:const EdgeInsets.symmetric(horizontal:9,vertical:6),decoration:BoxDecoration(color:statusFill,borderRadius:BorderRadius.circular(10)),child:Row(mainAxisSize:MainAxisSize.min,children:[
          Icon(statusIcon,size:15,color:statusColor),const SizedBox(width:4),Text(t(context,status=='review'?'Pending':status),style:theme.textTheme.labelSmall?.copyWith(color:statusColor,fontWeight:FontWeight.w600)),
        ])),
      ]),
      const SizedBox(height:15),
      Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Icon(Icons.date_range_outlined,size:18,color:colors.onSurfaceVariant),const SizedBox(width:8),
        Expanded(child:Wrap(spacing:6,runSpacing:3,crossAxisAlignment:WrapCrossAlignment.center,children:[
          Text(start,textDirection:TextDirection.ltr,style:theme.textTheme.bodyMedium?.copyWith(fontWeight:FontWeight.w500)),
          Text(t(context,'To'),style:theme.textTheme.bodySmall?.copyWith(color:colors.onSurfaceVariant)),
          Text(end,textDirection:TextDirection.ltr,style:theme.textTheme.bodyMedium?.copyWith(fontWeight:FontWeight.w500)),
        ])),
      ]),
      if((row['reason']?.toString()??'').isNotEmpty)Padding(padding:const EdgeInsets.only(top:11),child:Text(row['reason'].toString(),style:theme.textTheme.bodySmall?.copyWith(color:colors.onSurfaceVariant,height:1.35))),
      if(row['response']!=null)Padding(padding:const EdgeInsets.only(top:9),child:Text('${t(context,'Response')}: ${row['response']}',style:theme.textTheme.bodySmall)),
      if(actions.isNotEmpty)...[const SizedBox(height:12),Divider(color:theme.dividerColor,height:1),const SizedBox(height:10),...actions],
    ]);
  }
}

class LeaveReviewsPage extends StatelessWidget {
  const LeaveReviewsPage({super.key, required this.session});
  final Session session;
  @override
  Widget build(BuildContext context) => RemoteList(
    api: session.api,
    path: 'leaves?all=1',
    statusFilter: true,
    emptyTitle:'No leave requests',
    builder: (c, row, reload) => LeaveCard(
      row: row,
      name: row['name']?.toString() ?? '—',
      actions: [
        if (row['attachment_name'] != null)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.picture_as_pdf_outlined),
            title: Text(row['attachment_name']),
            onTap: () => _openAttachment(c, row),
          ),
        if (row['status'] == 'review')
          Wrap(
            spacing: 10,
            children: [
              _decision(c, row, reload, true),
              _decision(c, row, reload, false),
            ],
          ),
      ],
    ),
  );
  Widget _decision(
    BuildContext c,
    Json row,
    VoidCallback reload,
    bool approve,
  ) => FilledButton.icon(
    style: FilledButton.styleFrom(
      backgroundColor: approve
          ? (Theme.of(c).brightness == Brightness.dark
                ? const Color(0xff11281b)
                : const Color(0xffe7f4eb))
          : (Theme.of(c).brightness == Brightness.dark
                ? const Color(0xff301615)
                : const Color(0xfffbeae8)),
      foregroundColor: approve
          ? (Theme.of(c).brightness == Brightness.dark
                ? const Color(0xff8cdbab)
                : const Color(0xff21613a))
          : (Theme.of(c).brightness == Brightness.dark
                ? const Color(0xffffaaa2)
                : const Color(0xff9d302b)),
    ),
    onPressed: () async {
      final confirmed = await showDialog<bool>(
        context: c,
        builder: (context) => AlertDialog(
          icon: Icon(
            approve ? Icons.check_circle_outline : Icons.cancel_outlined,
            color: approve ? const Color(0xff21613a) : const Color(0xff9d302b),
          ),
          title: Text(
            t(
              context,
              approve ? 'Approve leave request?' : 'Reject leave request?',
            ),
          ),
          content: Text(
            '${row['name']} · ${row['start_day']} — ${row['end_day']}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(t(context, 'Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(t(context, 'Confirm')),
            ),
          ],
        ),
      );
      if (confirmed != true || !c.mounted) return;
      try {
        await session.api.json(
          'leaves/${row['id']}/review',
          method: 'POST',
          body: {
            'approve': approve,
            'response': t(c, approve ? 'Approved' : 'Rejected'),
          },
        );
        reload();
        if (c.mounted) notify(c, t(c, 'Decision saved'), error: false);
      } catch (e) {
        if (c.mounted) notify(c, issue(c, e));
      }
    },
    icon: Icon(approve ? Icons.check : Icons.close),
    label: Text(t(c, approve ? 'Approve' : 'Reject')),
  );
  Future<void> _openAttachment(BuildContext c, Json row) async {
    try {
      final file = await session.api.uncachedJson('leaves/${row['id']}');
      final data = file['attachment_data'] as String?;
      if (data == null) throw const Failure('not_found');
      final bytes = base64Decode(data.substring(data.indexOf(',') + 1)),
          mime = file['attachment_type'] as String? ?? '';
      if (!c.mounted) return;
      if (mime.startsWith('image/')) {
        await showDialog<void>(
          context: c,
          builder: (context) => Dialog(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Image.memory(bytes, fit: BoxFit.contain),
            ),
          ),
        );
      } else {
        final path = await FilePicker.saveFile(
          fileName: file['attachment_name'] as String? ?? 'leave-proof.pdf',
          bytes: bytes,
        );
        if (path != null && c.mounted)
          notify(c, t(c, 'Attachment saved'), error: false);
      }
    } catch (e) {
      if (c.mounted) notify(c, issue(c, e));
    }
  }
}

class NotificationMenu extends StatefulWidget {
  const NotificationMenu({super.key,required this.session});
  final Session session;
  @override State<NotificationMenu> createState()=>_NotificationMenuState();
}
class _NotificationMenuState extends State<NotificationMenu>{
  Session get session=>widget.session;
  late final Future<bool> hasMessages=session.api.json('notifications').then<bool>((value)=>asRows(value).isNotEmpty,onError:(_)=>false);
  bool opened=false;
  @override Widget build(BuildContext context)=>IconButton(
    tooltip:t(context,'Notifications'),icon:FutureBuilder<bool>(future:hasMessages,builder:(context,snapshot)=>Badge(isLabelVisible:!opened&&snapshot.data==true,backgroundColor:const Color(0xffff2525),child:const Icon(Icons.notifications_none_rounded,color:Colors.white))),
    onPressed:(){
      setState(()=>opened=true);
      final request=session.api.json('notifications');
      showDialog<void>(context:context,barrierColor:Colors.black12,builder:(dialogContext)=>SafeArea(
        child:Align(alignment:Alignment.topLeft,child:Padding(padding:const EdgeInsets.fromLTRB(12,60,12,12),
          child:Material(elevation:0,borderRadius:BorderRadius.circular(26),clipBehavior:Clip.antiAlias,
            child:ConstrainedBox(constraints:BoxConstraints(maxWidth:360,maxHeight:MediaQuery.sizeOf(dialogContext).height*.7),
              child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
                Padding(padding:const EdgeInsetsDirectional.fromSTEB(18,8,8,4),child:Row(children:[
                  Expanded(child:Text(t(dialogContext,'Notifications'),style:Theme.of(dialogContext).textTheme.titleMedium)),
                  IconButton(tooltip:t(dialogContext,'Close'),onPressed:()=>Navigator.pop(dialogContext),icon:const Icon(Icons.close,size:20)),
                ])),
                Flexible(child:FutureBuilder<dynamic>(future:request,builder:(c,snapshot){
                  if(snapshot.hasError)return Padding(padding:const EdgeInsets.all(16),child:Hint(snapshot.error!));
                  if(!snapshot.hasData)return const Padding(padding:EdgeInsets.all(28),child:Center(child:CircularProgressIndicator()));
                  final rows=asRows(snapshot.data).take(5).toList();
                  if(rows.isEmpty)return EmptyState(title:t(c,'No notifications'),height:140);
                  return ListView.separated(shrinkWrap:true,padding:EdgeInsets.zero,itemCount:rows.length,separatorBuilder:(_,__)=>const Divider(height:1),itemBuilder:(c,index){
                    final row=rows[index];
                    return ListTile(leading:const Icon(Icons.notifications_outlined,color:accountBlue),
                      title:Text(row['title'],maxLines:2,overflow:TextOverflow.ellipsis),
                      subtitle:Text('${row['body']}\n${stamp(row['created_at'])}',maxLines:4,overflow:TextOverflow.ellipsis),
                      onTap:(){Navigator.pop(dialogContext);showPage(context,'Notifications',NotificationList(session:session));});
                  });
                })),
                const Divider(height:1),
                TextButton(onPressed:(){Navigator.pop(dialogContext);showPage(context,'Notifications',NotificationList(session:session));},child:Text(t(dialogContext,'View all'))),
              ]),
            ),
          ),
        )),
      ));
    },
  );
}

class NotificationList extends StatelessWidget {
  const NotificationList({super.key,required this.session});
  final Session session;
  @override Widget build(BuildContext context)=>RemoteList(api:session.api,path:'notifications',emptyTitle:'No notifications',builder:(c,row,_)=>Panel(children:[
    Row(crossAxisAlignment:CrossAxisAlignment.start,children:[Container(padding:const EdgeInsets.all(12),decoration:BoxDecoration(color:Theme.of(c).colorScheme.primary.withValues(alpha:.08),borderRadius:BorderRadius.circular(16)),child:Icon(Icons.notifications_outlined,color:Theme.of(c).colorScheme.primary)),const SizedBox(width:12),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(row['title'],style:Theme.of(c).textTheme.titleMedium),Text(row['body']),const SizedBox(height:6),Text(stamp(row['created_at']),style:Theme.of(c).textTheme.bodySmall),
      if(row['image_url']!=null)Padding(padding:const EdgeInsets.only(top:12),child:Image.network(row['image_url'],errorBuilder:(_,__,___)=>const SizedBox.shrink())),
    ]))]),
  ]));
}
