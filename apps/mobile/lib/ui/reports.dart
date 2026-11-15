import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import '../data/api.dart';
import '../data/session.dart';
import '../i18n.dart';
import 'common.dart';
import 'admin_records.dart';

class Reports extends StatefulWidget {
  const Reports({super.key,required this.session});
  final Session session;
  @override State<Reports> createState()=>_ReportsState();
}
class _ReportsState extends State<Reports> {
  String type='monthly';
  DateTime from=DateTime(riyadh().year,riyadh().month,1),to=riyadh();
  Json? report; Object? error; bool loading=false; int page=1;
  final region=TextEditingController();
  Json? employee,project;
  String employeeType='';
  @override void dispose(){region.dispose();super.dispose();}
  Map<String,String> get filters=>{'type':type,'from':dayKey(from),'to':dayKey(to),'locale':widget.session.locale,
    if(employee!=null)'employee':employee!['id'],if(region.text.isNotEmpty)'region':region.text.trim(),
    if(project!=null)'project':project!['id'],if(employeeType.isNotEmpty)'employee_type':employeeType};
  Future<void> preview({int target=1}) async {
    setState(()=>loading=true);
    try {
      final data=await widget.session.api.json('reports',query:{...filters,'page':'$target'}) as Json;
      if(mounted)setState((){report=data;page=target;error=null;});
    }catch(e){if(mounted)setState(()=>error=e);}
    finally{if(mounted)setState(()=>loading=false);}
  }
  Future<void> download(String format) async {
    final bytes=await widget.session.api.request('reports',query:{...filters,'format':format});
    if(!mounted)return;
    final box=context.findRenderObject() as RenderBox?;
    await SharePlus.instance.share(ShareParams(
      files:[XFile.fromData(bytes,mimeType:format=='pdf'?'application/pdf':'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet')],
      fileNameOverrides:['Beyond-Attendance-${dayKey(from)}.$format'],title:'Beyond Attendance',
      sharePositionOrigin:box==null?null:box.localToGlobal(Offset.zero)&box.size));
  }
  @override Widget build(BuildContext context) {
    final types=['daily','weekly','monthly','attendance',if(widget.session.admin)...['employee','employee_type','project','region','missing_checkout','corrections','late_history','anomalies','hours','matrix']];
    return Pane(children:[
      Text(t(context,'Reports'),style:Theme.of(context).textTheme.headlineSmall),const SizedBox(height:20),
      Panel(children:[
        DropdownButtonFormField<String>(initialValue:type,isExpanded:true,decoration:InputDecoration(labelText:t(context,'Type')),items:[
          for(final value in types)DropdownMenuItem(value:value,child:Text(t(context,value))),
        ],onChanged:(value){setState((){type=value!;report=null;if(value=='daily')from=to; if(value=='weekly')from=to.subtract(const Duration(days:6));if(value=='monthly'||value=='matrix')from=DateTime(to.year,to.month,1);});}),
        ListTile(contentPadding:EdgeInsets.zero,title:Text(t(context,'Date range')),subtitle:Text('${latinDigits(dayKey(from))} — ${latinDigits(dayKey(to))}',textDirection:TextDirection.ltr),trailing:const Icon(Icons.calendar_month),
          onTap:()async{final range=await showLatinDateRangePicker(context,firstDate:DateTime(2020),lastDate:riyadh(),initialDateRange:DateTimeRange(start:from,end:to));
            if(range!=null)setState((){from=range.start;to=range.end;report=null;});}),
        if(widget.session.admin)...[
          ListTile(contentPadding:EdgeInsets.zero,title:Text(t(context,'Employee')),subtitle:Text(employee?['name']??t(context,'All')),
            trailing:employee==null?const Icon(Icons.chevron_right):IconButton(tooltip:t(context,'All'),icon:const Icon(Icons.close),onPressed:()=>setState(()=>employee=null)),
            onTap:()async{final chosen=await pickRow(context,widget.session,'employees','Employees',(r)=>"${r['employee_no']} · ${r['name']}");if(chosen!=null&&mounted)setState(()=>employee=chosen);}),
          ListTile(contentPadding:EdgeInsets.zero,title:Text(t(context,'Projects')),subtitle:Text(project?['name']??t(context,'All')),
            trailing:project==null?const Icon(Icons.chevron_right):IconButton(tooltip:t(context,'All'),icon:const Icon(Icons.close),onPressed:()=>setState(()=>project=null)),
            onTap:()async{final chosen=await pickRow(context,widget.session,'projects?all=1','Projects',(r)=>"${r['code']} · ${r['name']}");if(chosen!=null&&mounted)setState(()=>project=chosen);}),
          field(context,region,'Region',required:false),
          DropdownButtonFormField(initialValue:employeeType,decoration:InputDecoration(labelText:t(context,'Employee type')),items:[
            DropdownMenuItem(value:'',child:Text(t(context,'All'))),
            for(final v in ['worker','supervisor','engineer','administrative'])DropdownMenuItem(value:v,child:Text(t(context,v))),
          ],onChanged:(v)=>setState(()=>employeeType=v!)),
        ],
        const SizedBox(height:16),Wrap(spacing:10,runSpacing:10,children:[
          Submit(label:'Preview',action:preview),Submit(label:'Export PDF',action:()=>download('pdf')),
          if(widget.session.admin)Submit(label:'Export Excel',action:()=>download('xlsx')),
        ]),
      ]),
      if(error!=null)Hint(error!,retry:preview),
      if(loading&&report==null)const SizedBox(height:260,child:Skeleton(rows:2)),
      if(report!=null)...[
        Text(report!['title'],style:Theme.of(context).textTheme.titleLarge),const SizedBox(height:14),
        if((report!['rows'] as List).isEmpty)Text(t(context,'No records'))
        else SingleChildScrollView(scrollDirection:Axis.horizontal,child:DataTable(
          columns:[for(final c in report!['columns'])DataColumn(label:Text(c))],
          rows:[for(final row in report!['rows'])DataRow(cells:[for(final cell in row)DataCell(Text(latinDigits(cell?.toString()??'—')))])],
        )),
        Row(mainAxisAlignment:MainAxisAlignment.end,children:[
          TextButton(onPressed:page>1&&!loading?()=>preview(target:page-1):null,child:Text(t(context,'Previous'))),
          Text('$page'),TextButton(onPressed:page*80<(report!['total'] as num)&&!loading?()=>preview(target:page+1):null,child:Text(t(context,'Next'))),
        ]),
      ],
    ]);
  }
}
