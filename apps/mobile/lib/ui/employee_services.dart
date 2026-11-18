import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import '../data/api.dart';
import '../data/session.dart';
import '../i18n.dart';
import 'common.dart';

class ComplaintsPage extends StatefulWidget implements OwnPageHeader {
  const ComplaintsPage({super.key, required this.session});
  final Session session;
  @override
  State<ComplaintsPage> createState() => _ComplaintsPageState();
}

class _ComplaintsPageState extends State<ComplaintsPage> {
  int revision = 0;
  Future<void> openForm()async{
    final sent=await showFormDialog<bool>(context,'New complaint',ComplaintForm(session:widget.session));
    if(sent==true&&mounted)setState(()=>revision++);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar:pageHeader(context,'Complaints',actions:[
      if(!widget.session.admin)TextButton.icon(
        onPressed:openForm,
        icon:const Icon(Icons.add_circle_outline_rounded,size:18),
        label:Text(t(context,'New complaint'),style:const TextStyle(color:Colors.white,fontSize:13)),
        style:TextButton.styleFrom(padding:const EdgeInsets.symmetric(horizontal:8)),
      ),
    ]),
    body:RemoteList(
    key: ValueKey(revision),api: widget.session.api,path:'complaints',emptyTitle:'No complaints',
    query:{if(widget.session.admin)'all':'1'},
    builder: (context, row, reload) => Panel(
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                row['subject']?.toString() ?? '—',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            Status(row['status']?.toString() ?? 'review'),
          ],
        ),
        if (widget.session.admin)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(row['name']?.toString() ?? '—'),
          ),
        const SizedBox(height: 10),
        Text(row['message']?.toString() ?? ''),
        if(row['attachment_name']!=null)Padding(padding:const EdgeInsets.only(top:10),child:ListTile(
          contentPadding:EdgeInsets.zero,dense:true,leading:const Icon(Icons.image_outlined),
          title:Text(row['attachment_name'].toString(),maxLines:1,overflow:TextOverflow.ellipsis),
          onTap:()=>_openComplaintAttachment(context,row,widget.session),
        )),
        if (row['response'] != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text('${t(context, 'Response')}: ${row['response']}'),
          ),
        if (widget.session.admin && row['status'] == 'review')
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: OutlinedButton(
              onPressed: () async {
                final response = await reviewReason(context, 'Response');
                if (response == null || !context.mounted) return;
                final resolve = await showDialog<bool>(
                  context: context,
                  builder: (c) => AlertDialog(
                    title: Text(t(c, 'Review complaint')),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(c, false),
                        child: Text(t(c, 'Reject')),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(c, true),
                        child: Text(t(c, 'Resolve')),
                      ),
                    ],
                  ),
                );
                if (resolve == null) return;
                try {
                  await widget.session.api.json(
                    'complaints/${row['id']}/review',
                    method: 'POST',
                    body: {'resolve': resolve, 'response': response},
                  );
                  reload();
                } catch (e) {
                  if (context.mounted) notify(context, issue(context, e));
                }
              },
              child: Text(t(context, 'Review complaint')),
            ),
          ),
      ],
    ),
  ));
}

class ComplaintForm extends StatefulWidget {
  const ComplaintForm({super.key,required this.session});
  final Session session;
  @override State<ComplaintForm> createState()=>_ComplaintFormState();
}
class _ComplaintFormState extends State<ComplaintForm>{
  final form=GlobalKey<FormState>(),subject=TextEditingController(),message=TextEditingController();
  PlatformFile? attachment;
  Uint8List? bytes;
  @override void dispose(){subject.dispose();message.dispose();super.dispose();}
  String _mime(String name){final ext=name.toLowerCase().split('.').last;return ext=='png'?'image/png':ext=='webp'?'image/webp':'image/jpeg';}
  Future<void> pickImage()async{
    try{
      final result=await FilePicker.pickFiles(type:FileType.custom,allowedExtensions:const['jpg','jpeg','png','webp'],withData:true);
      if(result==null||result.files.isEmpty)return;
      final file=result.files.first;
      if(file.size>3*1024*1024){if(mounted)notify(context,t(context,'Attachment too large'));return;}
      if(file.bytes==null){if(mounted)notify(context,issue(context,const Failure('invalid_fields')));return;}
      if(mounted)setState((){attachment=file;bytes=file.bytes;});
    }catch(e){if(mounted)notify(context,issue(context,e));}
  }
  Future<void> submit()async{
    if(!form.currentState!.validate())return;
    final file=attachment;
    final payload=bytes;
    await widget.session.api.json('complaints',method:'POST',body:{
      'subject':subject.text.trim(),'message':message.text.trim(),
      if(file!=null&&payload!=null)'attachment_name':file.name,
      if(file!=null&&payload!=null)'attachment_type':_mime(file.name),
      if(file!=null&&payload!=null)'attachment_data':'data:${_mime(file.name)};base64,${base64Encode(payload)}',
    });
    if(mounted)Navigator.of(context).pop(true);
  }
  @override Widget build(BuildContext context)=>Padding(padding:const EdgeInsets.fromLTRB(16,12,16,16),child:Form(key:form,child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,mainAxisSize:MainAxisSize.min,children:[
    field(context,subject,'Subject'),field(context,message,'Complaint details',lines:3),
    FlatActionButton(icon:Icons.add_photo_alternate_outlined,label:t(context,'Attach image'),onPressed:pickImage),
    if(attachment!=null&&bytes!=null)Padding(padding:const EdgeInsets.only(top:8,bottom:8),child:Row(children:[
      ClipRRect(borderRadius:BorderRadius.circular(8),child:Image.memory(bytes!,width:48,height:48,fit:BoxFit.cover)),
      const SizedBox(width:10),Expanded(child:Text(attachment!.name,maxLines:1,overflow:TextOverflow.ellipsis)),
      IconButton(tooltip:t(context,'Remove attachment'),onPressed:()=>setState((){attachment=null;bytes=null;}),icon:const Icon(Icons.close_rounded)),
    ])),
    Submit(label:'Send complaint',action:submit),
  ])));
}

Future<void> _openComplaintAttachment(BuildContext context,Json row,Session session)async{
  try{
    final attached=await session.api.uncachedJson('complaints/${row['id']}');
    final data=attached['attachment_data'] as String?;
    if(data==null)throw const Failure('not_found');
    final image=base64Decode(data.substring(data.indexOf(',')+1));
    if(!context.mounted)return;
    await showDialog<void>(context:context,builder:(c)=>Dialog(child:Padding(padding:const EdgeInsets.all(12),child:ConstrainedBox(
      constraints:BoxConstraints(maxWidth:MediaQuery.sizeOf(c).width*.85,maxHeight:MediaQuery.sizeOf(c).height*.78),
      child:InteractiveViewer(child:Image.memory(image,fit:BoxFit.contain)),
    ))));
  }catch(e){if(context.mounted)notify(context,issue(context,e));}
}

class SalariesPage extends StatefulWidget {
  const SalariesPage({super.key, required this.session});
  final Session session;
  @override
  State<SalariesPage> createState() => _SalariesPageState();
}

class _SalariesPageState extends State<SalariesPage> {
  final form = GlobalKey<FormState>(),
      amount = TextEditingController(),
      note = TextEditingController(),
      employeeSearch = TextEditingController();
  List<Json> employees = [];
  String? employee;
  DateTime period = DateTime(riyadh().year, riyadh().month);
  int revision = 0;
  @override
  void initState() {
    super.initState();
    if (widget.session.admin) loadEmployees();
  }

  Future<void> loadEmployees() async {
    try {
      final data = asRows(
        await widget.session.api.json(
          'employees',
          query: {'q': employeeSearch.text.trim()},
        ),
      );
      if (mounted)
        setState(() {
          employees = data.where((r) => r['role'] == 'employee').toList();
          if (!employees.any((person) => person['id'] == employee))
            employee = null;
        });
    } catch (e) {
      if (mounted) notify(context, issue(context, e));
    }
  }

  @override
  void dispose() {
    amount.dispose();
    note.dispose();
    employeeSearch.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RemoteList(
    key: ValueKey(revision),
    api: widget.session.api,
    path: widget.session.admin ? 'salaries?all=1' : 'salaries',
    emptyTitle:'No salary records',
    header: widget.session.admin
        ? [
            Panel(
              children: [
                Form(
                  key: form,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        t(context, 'Record salary'),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: employeeSearch,
                              decoration: InputDecoration(
                                labelText: t(context, 'Search employee'),
                              ),
                              onSubmitted: (_) => loadEmployees(),
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton(
                            onPressed: loadEmployees,
                            tooltip: t(context, 'Search employee'),
                          icon: const Icon(Icons.person_outline),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      DropdownButtonFormField<String>(
                        key: ValueKey(
                          employees.map((person) => person['id']).join(','),
                        ),
                        initialValue: employee,
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: t(context, 'Employee'),
                        ),
                        items: [
                          for (final person in employees)
                            DropdownMenuItem(
                              value: person['id']?.toString(),
                              child: Text(person['name']?.toString() ?? '—'),
                            ),
                        ],
                        onChanged: (value) => setState(() => employee = value),
                        validator: (value) =>
                            value == null ? t(context, 'Required') : null,
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: () async {
                          final result = await showLatinDatePicker(
                            context,
                            initialDate: period,
                            firstDate: DateTime(2020),
                            lastDate: DateTime(riyadh().year + 3),
                          );
                          if (result != null)
                            setState(
                              () =>
                                  period = DateTime(result.year, result.month),
                            );
                        },
                        icon: const Icon(Icons.calendar_month_outlined),
                        label: Text(
                          '${t(context, 'Period')}: ${period.year}-${period.month.toString().padLeft(2, '0')}',
                        ),
                      ),
                      const SizedBox(height: 10),
                      field(
                        context,
                        amount,
                        'Amount (SAR)',
                        keyboard: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                      ),
                      field(context, note, 'Note', required: false, lines: 2),
                      Submit(
                        label: 'Record salary',
                        action: () async {
                          if (!form.currentState!.validate()) return;
                          await widget.session.api.json(
                            'salaries',
                            method: 'POST',
                            body: {
                              'user_id': employee,
                              'period':
                                  '${period.year}-${period.month.toString().padLeft(2, '0')}',
                              'amount': amount.text.trim(),
                              'note': note.text.trim(),
                            },
                          );
                          amount.clear();
                          note.clear();
                          if (mounted) {
                            setState(() => revision++);
                            notify(
                              context,
                              t(context, 'Salary saved'),
                              error: false,
                            );
                          }
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ]
        : [],
    builder: (context, row, _) => Panel(
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                (row['period']?.toString() ?? '—').substring(0, 7),
                textDirection: TextDirection.ltr,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            Text(
              '${row['amount']} ${row['currency']}',
              textDirection: TextDirection.ltr,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ],
        ),
        if (widget.session.admin)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(row['name']?.toString() ?? '—'),
          ),
        if ((row['note']?.toString() ?? '').isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(row['note'].toString()),
          ),
      ],
    ),
  );
}
