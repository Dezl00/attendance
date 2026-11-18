import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../data/api.dart';
import '../data/session.dart';
import '../i18n.dart';
import 'common.dart';

class ShiftCard extends StatefulWidget {
  const ShiftCard({
    super.key,
    required this.session,
    this.project,
    this.sites = const [],
    this.onProject,
  });
  final Json? project;
  final List<Json> sites;
  final ValueChanged<String?>? onProject;
  final Session session;
  @override
  State<ShiftCard> createState() => _ShiftCardState();
}

class _ShiftCardState extends State<ShiftCard> {
  Timer? feedback;
  Timer? ticker;
  @override void initState(){super.initState();ticker=Timer.periodic(const Duration(seconds:1),(_){if(mounted)setState((){});});}
  bool busy = false;
  String? success;

  double projectMenuWidth(BuildContext context) {
    final style = const TextStyle(fontSize: 14, fontWeight: FontWeight.w400);
    final direction = Directionality.of(context);
    final longest = widget.sites.fold<double>(0, (width, site) {
      final painter = TextPainter(
        text: TextSpan(text: site['name']?.toString() ?? '', style: style),
        textDirection: direction,
        maxLines: 1,
      )..layout();
      return math.max(width, painter.width);
    });
    final available = MediaQuery.sizeOf(context).width - 32;
    return math.min(available, math.min(185.0, math.max(125.0, longest + 24))).toDouble();
  }

  @override
  void dispose() {
    feedback?.cancel();
    ticker?.cancel();
    super.dispose();
  }

  Future<void> register(String kind) async {
    if (busy || success != null) return;
    setState(() => busy = true);
    try {
      final result = await widget.session.attend(kind, project: widget.project);
      if (!mounted) return;
      if (result['status'] == 'approved') {
        setState(
          () => success = kind == 'in'
              ? 'Check-in recorded'
              : 'Check-out recorded',
        );
        feedback = Timer(
          const Duration(milliseconds: 1700),
          () => setState(() => success = null),
        );
      } else {
        notify(
          context,
          result['status'] == 'rejected'
              ? issue(context, Failure(result['reason']))
              : t(context, result['status']),
          error: result['status'] == 'rejected',
        );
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
    return '$hour:${d.minute.toString().padLeft(2, '0')} ${t(context, d.hour < 12 ? 'AM' : 'PM')}';
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    final day = dayKey(riyadh());
    final cached = session.today?['record'] as Json?;
    final record = cached?['work_day'] == day || cached?['out_at'] == null
        ? cached
        : null;
    final recordedStart = DateTime.tryParse(record?['in_at'] ?? '');
    final outstanding =
        session.queue.where((r) {
          final captured = DateTime.tryParse(r['client_at'] ?? '');
          return ['pending', 'review'].contains(r['status']) &&
              captured != null &&
              (dayKey(riyadh(captured)) == day ||
                  (recordedStart != null &&
                      record?['out_at'] == null &&
                      !captured.isBefore(recordedStart)));
        }).toList()..sort(
          (a, b) => DateTime.parse(
            b['client_at'],
          ).compareTo(DateTime.parse(a['client_at'])),
        );
    final pending = outstanding.firstOrNull;
    final localIn = outstanding.where((r) => r['kind'] == 'in').firstOrNull;
    final start =
        recordedStart ?? DateTime.tryParse(localIn?['client_at'] ?? '');
    final localOut = outstanding
        .where(
          (r) =>
              r['kind'] == 'out' &&
              (start == null ||
                  !DateTime.parse(r['client_at']).isBefore(start)),
        )
        .firstOrNull;
    final end = DateTime.tryParse(
      record?['out_at'] ?? localOut?['client_at'] ?? '',
    );
    final done = end != null || pending?['kind'] == 'out';
    final provisional = done && record?['out_at'] == null;
    final kind = start != null || pending?['kind'] == 'in' ? 'out' : 'in';
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    final elapsed = start==null?Duration.zero:(end??DateTime.now()).difference(start);
    final seconds=math.max(0,elapsed.inSeconds);
    final hours=(seconds~/3600).toString().padLeft(2,'0')+':'+((seconds%3600)~/60).toString().padLeft(2,'0')+':'+(seconds%60).toString().padLeft(2,'0');
    final label =
        success ??
        (done
            ? provisional
                  ? (localOut?['status'] ?? 'pending')
                  : 'Completed'
            : kind == 'in'
            ? 'Check in'
            : 'Check out');
    final colors = Theme.of(context).colorScheme;
    final dark=colors.brightness==Brightness.dark;
    final dates = MaterialLocalizations.of(context), date = riyadh();
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border.all(color: dark?colors.outlineVariant:const Color(0xffd5dff1)),
        borderRadius: BorderRadius.circular(26),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.location_on_outlined,
                          color: Color(0xff0860e8),
                        ),
                        Text(ar ? 'موقع العمل' : 'Worksite'),
                      ],
                    ),
                    SizedBox(width:170,child:InputDecorator(
                      decoration: InputDecoration(
                        isDense: true,
                        contentPadding: const EdgeInsetsDirectional.only(start: 9, end: 3, top: 2, bottom: 2),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(13)),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(13),
                          borderSide: BorderSide(color: Theme.of(context).dividerColor),
                        ),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          key: ValueKey(widget.project?['id']),
                          menuWidth: projectMenuWidth(context),
                          menuMaxHeight: 210,
                          itemHeight:48,
                          elevation: 0,
                          dropdownColor: colors.surface,
                          borderRadius: BorderRadius.circular(16),
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w400,color:colors.onSurface),
                          isDense: true,
                          isExpanded: true,
                          value: widget.project?['id'],
                          hint: Text(ar ? 'اختر المشروع' : 'Select site'),
                          items: [
                            for (final p in widget.sites)
                              DropdownMenuItem<String>(
                                value: p['id'],
                                child: Text(p['name'], maxLines: 2, softWrap: true, overflow: TextOverflow.ellipsis),
                              ),
                          ],
                          onChanged: widget.onProject,
                        ),
                      ),
                    )),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        latinDigits(
                          dates.formatFullDate(date),
                        ).replaceFirst(RegExp(r'[,،] ?'), '\n'),
                        textAlign: TextAlign.end,
                      ),
                    ),
                    const SizedBox(width: 6),
                    const Icon(
                      Icons.calendar_month_outlined,
                      color: Color(0xff0860e8),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox.square(
            dimension: 150,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Positioned.fill(
                  child: CircularProgressIndicator(
                    value: busy ? null : 1,
                    backgroundColor: Theme.of(context).dividerColor,
                    color: done ? const Color(0xff25875e):const Color(0xff4d91dc),
                    strokeWidth: 1.3,
                  ),
                ),
                FilledButton(
                  onPressed:
                      busy ||
                          success != null ||
                          done ||
                          widget.project == null ||
                          session.today == null
                      ? null
                      : () => register(kind),
                  style: FilledButton.styleFrom(
                    padding: EdgeInsets.zero,
                    elevation: 0,
                    fixedSize: const Size.square(136),
                    shape: const CircleBorder(),
                    backgroundColor: done
                        ? const Color(0xff25875e)
                        : dark?const Color(0xff295d9d):const Color(0xff0759ea),
                    foregroundColor: Colors.white,
                    disabledForegroundColor: Colors.white,
                    disabledBackgroundColor: done
                        ? const Color(0xff25875e)
                        : dark?const Color(0xff39495c):const Color(0xff7695b7),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: SizedBox(
                      width: 115,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          AnimatedSwitcher(
                            duration: const Duration(milliseconds: 220),
                            child: Icon(
                              success != null || (end != null && !provisional)
                                  ? Icons.check_rounded
                                  : provisional
                                  ? Icons.cloud_upload_outlined
                                  : Icons.fingerprint,
                              key: ValueKey(label),
                              size: 42,
                            ),
                          ),
                          Text(
                            t(context, label),
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w400,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (pending != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                t(context, pending['status']),
                style: TextStyle(color: colors.onSurfaceVariant),
              ),
            ),
          const SizedBox(height: 12),

          Row(
            children: [
              for (final metric in [
                (
                  'Check in',
                  clock(start),
                  Icons.login,
                  dark?const Color(0xff7cd6a5):const Color(0xff18804b),
                  dark?const Color(0xff193028):const Color(0xffe7fae9),
                ),
                (
                  'Check out',
                  clock(end),
                  Icons.logout,
                  dark?colors.onPrimaryContainer:const Color(0xff0860e8),
                  dark?colors.primaryContainer:const Color(0xffeaf2ff),
                ),
                (
                  'Working hours',
                  hours,
                  Icons.timer_outlined,
                  dark?const Color(0xffe8bb85):const Color(0xffa4530c),
                  dark?const Color(0xff33291f):const Color(0xfffdf1df),
                ),
              ])
                Expanded(
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    padding: const EdgeInsets.symmetric(
                      vertical: 8,
                      horizontal: 5,
                    ),
                    decoration: BoxDecoration(
                      color: metric.$5,
                      borderRadius: BorderRadius.circular(15),
                    ),
                    child: Column(
                      children: [
                        Icon(metric.$3, size: 18, color: metric.$4),
                        Text(
                          t(context, metric.$1),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w400,
                            color: colors.onSurface,
                          ),
                        ),
                        const SizedBox(height: 6),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            metric.$2,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w400,
                              color: colors.onSurface,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
