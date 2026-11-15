import 'dart:async';
import 'package:flutter/material.dart';
import '../data/api.dart';
import '../data/session.dart';
import '../i18n.dart';
import 'common.dart';

class ShiftCard extends StatefulWidget {
  const ShiftCard({super.key, required this.session});
  final Session session;
  @override
  State<ShiftCard> createState() => _ShiftCardState();
}

class _ShiftCardState extends State<ShiftCard> {
  Timer? tick, feedback;
  bool busy = false;
  String? success;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    tick?.cancel();
    if (TickerMode.valuesOf(context).enabled) {
      tick = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
    }
  }
  @override
  void dispose() {
    tick?.cancel();
    feedback?.cancel();
    super.dispose();
  }
  Future<void> register(String kind) async {
    if (busy || success != null) return;
    setState(() => busy = true);
    try {
      final result = await widget.session.attend(kind);
      if (!mounted) return;
      if (result['status'] == 'approved') {
        setState(() => success = kind == 'in' ? 'Check-in recorded' : 'Check-out recorded');
        feedback = Timer(const Duration(milliseconds: 1700), () => setState(() => success = null));
      } else {
        notify(context, result['status'] == 'rejected'
            ? issue(context, Failure(result['reason'])) : t(context, result['status']));
      }
    } catch (e) {
      if (mounted) notify(context, issue(context, e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String clock(DateTime? instant) {
    if (instant == null) return '—';
    final d = riyadh(instant);
    final hour = d.hour % 12 == 0 ? 12 : d.hour % 12;
    return '$hour:${d.minute.toString().padLeft(2,'0')} ${t(context,d.hour < 12 ? 'AM' : 'PM')}';
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    final day = dayKey(riyadh());
    final cached = session.today?['record'] as Json?;
    final record = cached?['work_day'] == day || cached?['out_at'] == null ? cached : null;
    final recordedStart = DateTime.tryParse(record?['in_at'] ?? '');
    final outstanding = session.queue.where((r) {
      final captured = DateTime.tryParse(r['client_at'] ?? '');
      return ['pending','review'].contains(r['status']) && captured != null &&
        (dayKey(riyadh(captured)) == day || (recordedStart != null &&
          record?['out_at'] == null && !captured.isBefore(recordedStart)));
    }).toList()..sort((a,b) => DateTime.parse(b['client_at']).compareTo(DateTime.parse(a['client_at'])));
    final pending = outstanding.firstOrNull;
    final localIn = outstanding.where((r) => r['kind'] == 'in').firstOrNull;
    final start = recordedStart ?? DateTime.tryParse(localIn?['client_at'] ?? '');
    final localOut = outstanding.where((r) => r['kind'] == 'out' &&
      (start == null || !DateTime.parse(r['client_at']).isBefore(start))).firstOrNull;
    final end = DateTime.tryParse(record?['out_at'] ?? localOut?['client_at'] ?? '');
    final done = end != null || pending?['kind'] == 'out';
    final provisional = done && record?['out_at'] == null;
    final kind = start != null || pending?['kind'] == 'in' ? 'out' : 'in';
    final elapsed = start == null ? null : (end ?? DateTime.now()).difference(start);
    final total = elapsed == null ? null : elapsed.isNegative ? Duration.zero : elapsed;
    final hours = total == null ? '—' : [total.inHours,total.inMinutes%60,total.inSeconds%60]
        .map((v)=>v.toString().padLeft(2,'0')).join(':');
    final label = success ?? (done ? provisional ? (localOut?['status'] ?? 'pending') : 'Completed' : kind == 'in' ? 'Check in' : 'Check out');
    return Column(children: [
      Container(width: double.infinity, padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(color: Theme.of(context).colorScheme.primary,borderRadius: BorderRadius.circular(22)),
        child: Column(children: [
          Row(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[
            Expanded(child:Text(t(context,'Riyadh time'),style:const TextStyle(color:Colors.white70))),
            const SizedBox(width:12),
            Flexible(child:FittedBox(fit:BoxFit.scaleDown,child:Text(clock(DateTime.now()),textDirection:TextDirection.ltr,style:const TextStyle(color:Colors.white,fontSize:22)))),
          ]),
          const SizedBox(height:12),
          SizedBox.square(dimension:164,child:Stack(alignment:Alignment.center,children:[
            Positioned.fill(child:CircularProgressIndicator(value:busy ? null : success != null ? 1 : 0,
              backgroundColor:const Color(0xff385d79),color:const Color(0xff8ae3e9),strokeWidth:3)),
            FilledButton(onPressed:busy || success!=null || done || session.today==null ? null : ()=>register(kind),
              style:FilledButton.styleFrom(fixedSize:const Size.square(146),shape:const CircleBorder(),
                backgroundColor:const Color(0xff9de3f2),foregroundColor:const Color(0xff123651),
                disabledForegroundColor:Colors.white,disabledBackgroundColor:const Color(0xff294c66)),
              child:Column(mainAxisAlignment:MainAxisAlignment.center,children:[
                AnimatedSwitcher(duration:const Duration(milliseconds:220),
                  child:Icon(success!=null || (end!=null && !provisional) ? Icons.check_rounded : provisional ? Icons.cloud_upload_outlined : kind=='in' ? Icons.login : Icons.logout,
                    key:ValueKey(label),size:32)),
                Text(t(context,label),textAlign:TextAlign.center),
              ])),
          ])),
          if(pending!=null) Padding(padding:const EdgeInsets.only(top:12),child:Text(t(context,pending['status']),style:const TextStyle(color:Colors.white))),
        ])),
      const SizedBox(height:10),
      Row(children:[
        for(final metric in [('Check in',clock(start)),('Check out',clock(end)),('Actual hours worked',hours)])
          Expanded(child:Container(margin:const EdgeInsets.symmetric(horizontal:2),padding:const EdgeInsets.symmetric(vertical:12,horizontal:5),
            decoration:BoxDecoration(color:Theme.of(context).colorScheme.surface,
              border:Border.all(color:Theme.of(context).dividerColor),borderRadius:BorderRadius.circular(12)),
            child:Column(children:[
              Text(t(context,metric.$1),textAlign:TextAlign.center,style:Theme.of(context).textTheme.labelSmall),
              const SizedBox(height:6),FittedBox(fit:BoxFit.scaleDown,child:Text(metric.$2,textDirection:TextDirection.ltr)),
            ]))),
      ]),
      const SizedBox(height:16),
    ]);
  }
}
