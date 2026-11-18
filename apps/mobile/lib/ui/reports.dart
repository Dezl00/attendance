import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import '../data/api.dart';
import '../data/session.dart';
import '../i18n.dart';
import 'common.dart';


class Reports extends StatefulWidget implements OwnPageHeader {
  const Reports({super.key,required this.session});
  final Session session;
  @override State<Reports> createState()=>_ReportsState();
}
class _ReportsState extends State<Reports> {
  String type='monthly';
  DateTime from=DateUtils.dateOnly(riyadh()).subtract(const Duration(days:29)),to=DateUtils.dateOnly(riyadh());
  Json? report; Object? error; bool loading=false; int page=1; int requestId=0;
  @override void initState(){super.initState();preview();}
  Map<String,String> get filters=>{'type':type=='custom'?'attendance':type,'from':dayKey(from),'to':dayKey(to),'locale':widget.session.locale,'layout':'mobile'};
  Future<void> changePeriod(String value)async{
    var end=DateUtils.dateOnly(riyadh());
    var start=end.subtract(Duration(days:value=='weekly'?6:29));
    if(value=='custom'){
      final range=await showLatinDateRangePicker(context,initialDateRange:DateTimeRange(start:from,end:to),firstDate:DateTime(2020),lastDate:end);
      if(range==null||!mounted)return;
      start=range.start;end=range.end;
    }
    setState((){type=value;from=start;to=end;});
    await preview();
  }
  Future<void> preview({int target=1}) async {
    final id=++requestId;
    setState((){loading=true;report=null;error=null;});
    try {
      final data=await widget.session.api.json('reports',query:{...filters,'page':'$target'}) as Json;
      if(mounted&&id==requestId)setState((){report=data;page=target;error=null;});
    }catch(e){if(mounted&&id==requestId)setState(()=>error=e);}
    finally{if(mounted&&id==requestId)setState(()=>loading=false);}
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
    final ar=Localizations.localeOf(context).languageCode=='ar';
    return Scaffold(
      appBar:pageHeader(context,'Reports',actions:[PopupMenuButton<String>(
        tooltip:t(context,'Date range'),onSelected:changePeriod,
        itemBuilder:(_)=>[for(final value in ['weekly','monthly','custom'])PopupMenuItem(value:value,child:Text(value=='weekly'?(ar?'آخر أسبوع':'Last week'):value=='monthly'?(ar?'آخر شهر':'Last month'):(ar?'فترة مخصصة':'Custom range')))],
        child:Padding(padding:const EdgeInsets.symmetric(horizontal:16),child:Row(children:[Text(type=='weekly'?(ar?'آخر أسبوع':'Last week'):type=='monthly'?(ar?'آخر شهر':'Last month'):(ar?'فترة مخصصة':'Custom range'),style:const TextStyle(color:Colors.white)),const Icon(Icons.keyboard_arrow_down,color:Colors.white)])),
      )]),
      floatingActionButtonLocation:FloatingActionButtonLocation.centerFloat,
      floatingActionButton:FloatingActionButton.extended(elevation:0,onPressed:loading?null:()async{try{await download('pdf');}catch(e){if(context.mounted)notify(context,issue(context,e));}},icon:const Icon(Icons.ios_share_rounded),label:Text(ar?'تصدير':'Export')),
      body:Pane(children:[
      Container(padding:const EdgeInsets.all(16),decoration:BoxDecoration(color:Theme.of(context).colorScheme.primary.withValues(alpha:.06),borderRadius:BorderRadius.circular(18)),child:Row(children:[const Icon(Icons.date_range_outlined),const SizedBox(width:12),Expanded(child:Text(latinDigits(dayKey(from)+' — '+dayKey(to)),textDirection:TextDirection.ltr)),if(type=='custom')IconButton(onPressed:()=>changePeriod('custom'),icon:const Icon(Icons.edit_calendar_outlined))])),
      const SizedBox(height:16),
      if(error!=null)Hint(error!,retry:preview),
      if(loading&&report==null)const SizedBox(height:260,child:Skeleton(rows:2)),
      if(report!=null)...[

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
      const SizedBox(height:90),
    ]));
  }
}
