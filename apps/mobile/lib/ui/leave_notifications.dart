import 'dart:convert';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../data/api.dart';
import '../data/session.dart';
import '../i18n.dart';
import 'common.dart';

class LeaveRequestPage extends StatefulWidget {
  const LeaveRequestPage({super.key,required this.session});
  final Session session;
  @override State<LeaveRequestPage> createState()=>_LeaveRequestPageState();
}
class _LeaveRequestPageState extends State<LeaveRequestPage> {
  final form=GlobalKey<FormState>(),reason=TextEditingController();
  String kind='ordinary';
  DateTime start=riyadh(),end=riyadh();
  PlatformFile? attachment;
  Uint8List? attachmentBytes;
  bool busy=false;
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
      if(mounted)setState((){attachment=file;attachmentBytes=bytes;});
    }catch(e){if(mounted)notify(context,issue(context,e));}
  }
  Future<void> submit()async{
    if(!form.currentState!.validate())return;
    if(end.isBefore(start)){notify(context,t(context,'Choose a valid date range'));return;}
    if(kind=='sick'&&attachmentBytes==null){notify(context,t(context,'Medical proof is required'));return;}
    setState(()=>busy=true);
    try{
      final file=attachment,bytes=attachmentBytes;
      await widget.session.api.json('leaves',method:'POST',body:{'kind':kind,'start_day':dayKey(start),'end_day':dayKey(end),'reason':reason.text.trim(),
        if(file!=null&&bytes!=null)'attachment_name':file.name,
        if(file!=null&&bytes!=null)'attachment_type':_mime(file.name),
        if(file!=null&&bytes!=null)'attachment_data':'data:${_mime(file.name)};base64,${base64Encode(bytes)}',
      });
      if(!mounted)return;
      reason.clear();setState((){attachment=null;attachmentBytes=null;});
      notify(context,t(context,'Leave request sent'),error:false);
    }catch(e){if(mounted)notify(context,issue(context,e));}
    finally{if(mounted)setState(()=>busy=false);}
  }
  String _mime(String name){final ext=name.toLowerCase().split('.').last;return ext=='pdf'?'application/pdf':ext=='png'?'image/png':'image/jpeg';}
  Future<void> chooseDate(bool isStart)async{
    final selected=await showLatinDatePicker(context,initialDate:isStart?start:end,firstDate:DateTime(2020),lastDate:DateTime(riyadh().year+3));
    if(selected!=null)setState(()=>isStart?start=selected:end=selected);
  }
  @override Widget build(BuildContext context)=>Pane(children:[
    Text(t(context,'Request leave'),style:Theme.of(context).textTheme.headlineSmall),const SizedBox(height:14),
    Form(key:form,child:Panel(children:[
      DropdownButtonFormField<String>(initialValue:kind,decoration:InputDecoration(labelText:t(context,'Leave type')),items:[
        DropdownMenuItem(value:'ordinary',child:Text(t(context,'Ordinary leave'))),DropdownMenuItem(value:'sick',child:Text(t(context,'Sick leave'))),
      ],onChanged:(value)=>setState(()=>kind=value??'ordinary')),
      const SizedBox(height:10),
      Row(children:[Expanded(child:ListTile(contentPadding:EdgeInsets.zero,title:Text(t(context,'From')),subtitle:Text(latinDigits(dayKey(start)),textDirection:TextDirection.ltr),onTap:()=>chooseDate(true))),
        Expanded(child:ListTile(contentPadding:EdgeInsets.zero,title:Text(t(context,'To')),subtitle:Text(latinDigits(dayKey(end)),textDirection:TextDirection.ltr),onTap:()=>chooseDate(false)))]),
      if(kind=='sick')Padding(padding:const EdgeInsets.only(bottom:12),child:OutlinedButton.icon(onPressed:busy?null:pickAttachment,icon:const Icon(Icons.attach_file),label:Text(attachment?.name??t(context,'Attach medical proof')))),
      field(context,reason,'Reason',lines:3),
      Submit(label:'Submit leave request',enabled:!busy,action:submit),
    ])),
    Text(t(context,'My leave requests'),style:Theme.of(context).textTheme.titleLarge),
    SizedBox(height:420,child:RemoteList(api:widget.session.api,path:'leaves',paginate:false,builder:(c,row,_)=>Panel(children:[
      Row(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[Text(t(c,row['kind']=='sick'?'Sick leave':'Ordinary leave'),style:Theme.of(c).textTheme.titleMedium),Status(row['status'])]),
      detail(c,'Date range','${row['start_day']} — ${row['end_day']}'),Text(row['reason']),if(row['response']!=null)detail(c,'Response',row['response']),
    ])))),
  ]);
}

class LeaveReviewsPage extends StatelessWidget {
  const LeaveReviewsPage({super.key,required this.session});
  final Session session;
  @override Widget build(BuildContext context)=>RemoteList(api:session.api,path:'leaves?all=1',paginate:false,builder:(c,row,reload)=>Panel(children:[
    Row(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[Expanded(child:Text(row['name'],style:Theme.of(c).textTheme.titleMedium)),Status(row['status'])]),
    detail(c,'Leave type',t(c,row['kind']=='sick'?'Sick leave':'Ordinary leave')),
    detail(c,'Date range','${row['start_day']} — ${row['end_day']}'),Text(row['reason']),
    if(row['attachment_name']!=null)ListTile(contentPadding:EdgeInsets.zero,leading:const Icon(Icons.picture_as_pdf_outlined),title:Text(row['attachment_name']),onTap:()=>_openAttachment(c,row)),
    if(row['status']=='review')Wrap(spacing:10,children:[
      _decision(c,row,reload,true),_decision(c,row,reload,false),
    ]),
  ]));
  Widget _decision(BuildContext c,Json row,VoidCallback reload,bool approve)=>FilledButton.icon(
    style:FilledButton.styleFrom(backgroundColor:approve?const Color(0xff167548):const Color(0xffb33a3a),foregroundColor:Colors.white),
    onPressed:()async{final confirmed=await showDialog<bool>(context:c,builder:(context)=>AlertDialog(
      icon:Icon(approve?Icons.check_circle_outline:Icons.cancel_outlined,color:approve?const Color(0xff167548):const Color(0xffb33a3a)),
      title:Text(t(context,approve?'Approve leave request?':'Reject leave request?')),
      content:Text('${row['name']} · ${row['start_day']} — ${row['end_day']}'),
      actions:[TextButton(onPressed:()=>Navigator.pop(context,false),child:Text(t(context,'Cancel'))),FilledButton(onPressed:()=>Navigator.pop(context,true),child:Text(t(context,'Confirm')))],
    ));if(confirmed!=true)return;
    try{await session.api.json('leaves/${row['id']}/review',method:'POST',body:{'approve':approve,'response':t(c,approve?'Approved':'Rejected')});reload();if(c.mounted)notify(c,t(c,'Decision saved'),error:false);}
    catch(e){if(c.mounted)notify(c,issue(c,e));}
    },icon:Icon(approve?Icons.check:Icons.close),label:Text(t(c,approve?'Approve':'Reject')),
  );
  Future<void> _openAttachment(BuildContext c,Json row)async{
    try{final file=await session.api.json('leaves/${row['id']}');final data=file['attachment_data'] as String?;if(data==null)throw const Failure('not_found');
      final bytes=base64Decode(data.substring(data.indexOf(',')+1)),mime=file['attachment_type'] as String? ?? '';
      if(mime.startsWith('image/')){
        await showDialog<void>(context:c,builder:(context)=>Dialog(child:Padding(padding:const EdgeInsets.all(12),child:Image.memory(bytes,fit:BoxFit.contain))));
      }else{
        final path=await FilePicker.saveFile(fileName:file['attachment_name'] as String? ?? 'leave-proof.pdf',bytes:bytes);
        if(path!=null&&c.mounted)notify(c,t(c,'Attachment saved'),error:false);
      }
    }catch(e){if(c.mounted)notify(c,issue(c,e));}
  }
}

class NotificationList extends StatelessWidget {
  const NotificationList({super.key,required this.session});
  final Session session;
  @override Widget build(BuildContext context)=>RemoteList(api:session.api,path:'notifications',paginate:false,builder:(c,row,_)=>Panel(children:[
    Row(crossAxisAlignment:CrossAxisAlignment.start,children:[const Icon(Icons.notifications_active_outlined),const SizedBox(width:12),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(row['title'],style:Theme.of(c).textTheme.titleMedium),Text(row['body']),const SizedBox(height:6),Text(stamp(row['created_at']),style:Theme.of(c).textTheme.bodySmall),
    ]))]),
  ]));
}
