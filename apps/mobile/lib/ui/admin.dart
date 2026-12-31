import 'package:flutter/material.dart';
import 'package:native_glass_navbar/native_glass_navbar.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'dart:async';

import '../data/api.dart';
import '../data/session.dart';
import '../i18n.dart';
import 'account.dart';
import 'attachment_source.dart';
import 'project_proximity.dart';

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'common.dart';
import 'service_icon.dart';
import 'reports.dart';
import 'employee.dart';
import 'admin_records.dart';
import 'admin_notifications.dart';
import 'leave_notifications.dart';
import 'vehicles.dart';

class Admin extends StatelessWidget {
  const Admin({super.key, required this.session});
  final Session session;
  @override
  Widget build(BuildContext context) => Pane(
    onRefresh: session.refresh,
    children: [
      _AdminActions(session: session),
      const SizedBox(height: 18),
      _Dashboard(session: session),
    ],
  );
}

/// Top action row on the Administration page: one flexible row of soft
/// light-gray buttons without icons, per the approved design.
class _AdminActions extends StatelessWidget {
  const _AdminActions({required this.session});
  final Session session;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final actions = <(String, Widget)>[
      ('Reports', Reports(session: session)),
      ('Employees', Directory(session: session)),
      ('Projects', Projects(session: session)),
      ('Corrections', Corrections(session: session, all: true)),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final fontSize = constraints.maxWidth < 340 ? 12.0 : 13.0;
        return Row(
          children: [
            for (var i = 0; i < actions.length; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(
                child: Material(
                  color: theme.colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(14),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () =>
                        showPage(context, actions[i].$1, actions[i].$2),
                    child: SizedBox(
                      height: 48,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Center(
                          child: Text(
                            t(context, actions[i].$1),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: fontSize,
                              fontWeight: FontWeight.w600,
                              color: dark
                                  ? theme.colorScheme.onSurface
                                  : const Color(0xff344054),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

class AdminMore extends StatelessWidget implements OwnPageHeader {
  const AdminMore({super.key, required this.session});
  final Session session;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: pageHeader(context, 'More'),
    body: Pane(
      children: [
        Panel(
          children: [
            _go(
              context,
              'Employees',
              Icons.people_outline,
              Directory(session: session),
            ),
            _go(
              context,
              'Vehicles',
              Icons.directions_car_outlined,
              Vehicles(key: ValueKey(session.owner), session: session),
            ),
            _go(
              context,
              'Administrators',
              Icons.admin_panel_settings_outlined,
              Directory(session: session, administrators: true),
            ),
            _go(
              context,
              'Projects',
              Icons.apartment_outlined,
              Projects(session: session),
            ),
            _go(
              context,
              'Leave requests',
              Icons.event_note_outlined,
              LeaveReviewsPage(session: session),
            ),
            _go(
              context,
              'Corrections',
              Icons.edit_calendar_outlined,
              Corrections(session: session, all: true),
            ),
            _go(
              context,
              'Exceptions',
              Icons.event_available_outlined,
              AdminRecords(session: session, exceptions: true),
            ),
            _go(
              context,
              'Adjustments',
              Icons.receipt_long_outlined,
              AdminRecords(session: session, exceptions: false),
            ),
            _go(
              context,
              'Reports',
              Icons.description_outlined,
              Reports(session: session),
            ),
            _go(
              context,
              'Notifications',
              Icons.notifications_active_outlined,
              AdminNotifications(session: session),
            ),
            _go(
              context,
              'Devices and sessions',
              Icons.devices_other_outlined,
              DeviceDirectory(session: session),
            ),
            _go(
              context,
              'Settings',
              Icons.settings_outlined,
              PolicyEditor(session: session),
            ),
          ],
        ),
      ],
    ),
  );
  Widget _go(BuildContext c, String label, IconData icon, Widget screen) =>
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(icon),
        title: Text(t(c, label)),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => showPage(c, label, screen),
      );
}

class _Dashboard extends StatefulWidget {
  const _Dashboard({required this.session});
  final Session session;
  @override
  State<_Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<_Dashboard> {
  Json? data;
  Object? error;
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void didUpdateWidget(_Dashboard old) {
    super.didUpdateWidget(old);
    if (widget.session.revision != revision) load();
  }

  int revision = -1;
  Future<void> load() async {
    revision = widget.session.revision;
    try {
      final v = await widget.session.api.json('dashboard') as Json;
      if (mounted)
        setState(() {
          data = v;
          error = null;
        });
    } catch (e) {
      if (mounted) setState(() => error = e);
    }
  }

  @override
  Widget build(BuildContext c) {
    if (data == null && error == null)
      return const SizedBox(height: 280, child: Skeleton(rows: 2));
    if (error != null) return Hint(error!, retry: load);
    final s = data!['stats'] as Json;
    final active = (s['active'] as num?)?.toInt() ?? 0;
    final present = (s['checked_in'] as num?)?.toInt() ?? 0;
    final absent = (s['absent'] as num?)?.toInt() ?? 0;
    final late = (s['late'] as num?)?.toInt() ?? 0;
    final rate = active == 0
        ? 0.0
        : (present / active).clamp(0.0, 1.0).toDouble();
    final allTrend = (data!['trend'] as List).cast<Json>();
    final projects = (data!['projects'] as List).cast<Json>();
    final projectTotal = projects.fold<int>(
      0,
      (sum, row) => sum + ((row['count'] as num?)?.toInt() ?? 0),
    );
    final ar = Localizations.localeOf(c).languageCode == 'ar';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _AdminHero(active: active, present: present, rate: rate),
        const SizedBox(height: 18),
        _AdminSection(
          title: t(c, 'Attendance trend'),
          child: _TrendChart(rows: allTrend, arabic: ar),
        ),
        const SizedBox(height: 14),
        _StatusSection(
          active: active,
          present: present,
          absent: absent,
          late: late,
          arabic: ar,
        ),
        const SizedBox(height: 14),
        _AdminSection(
          title: t(c, 'Projects'),
          subtitle: t(c, 'Project distribution by location'),
          child: Column(
            children: [
              for (var i = 0; i < projects.length; i++)
                _ProjectDistributionRow(
                  row: projects[i],
                  total: projectTotal,
                  leading: i == 0 && projectTotal > 0,
                  last: i == projects.length - 1,
                ),
            ],
          ),
        ),
      ],
    );
  }
}

const _dashBlue = Color(0xff0860e8), _dashGreen = Color(0xff18a957);

class _AdminHero extends StatelessWidget {
  const _AdminHero({
    required this.active,
    required this.present,
    required this.rate,
  });
  final int active, present;
  final double rate;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
    decoration: BoxDecoration(
      color: _dashBlue,
      borderRadius: BorderRadius.circular(22),
    ),
    child: Row(
      children: [
        SizedBox(
          width: 122,
          height: 122,
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: rate),
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 850),
            curve: Curves.easeOutCubic,
            builder: (context, value, _) => Stack(
              alignment: Alignment.center,
              children: [
                SizedBox.expand(
                  child: CircularProgressIndicator(
                    value: value,
                    strokeWidth: 9,
                    strokeCap: StrokeCap.round,
                    backgroundColor: Colors.white.withValues(alpha: .24),
                    color: Colors.white,
                  ),
                ),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${(rate * 100).round()}%',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 34,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      t(context, 'Attendance rate'),
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Row(
            children: [
              Expanded(
                child: _HeroMetric(
                  value: active,
                  label: 'Employees',
                  icon: Icons.people_outline_rounded,
                ),
              ),
              Container(
                width: 1,
                height: 82,
                margin: const EdgeInsets.symmetric(horizontal: 5),
                color: Colors.white.withValues(alpha: .28),
              ),
              Expanded(
                child: _HeroMetric(
                  value: present,
                  label: 'Present',
                  icon: Icons.check_circle_outline_rounded,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _HeroMetric extends StatelessWidget {
  const _HeroMetric({
    required this.value,
    required this.label,
    required this.icon,
  });
  final int value;
  final String label;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, color: Colors.white, size: 21),
      const SizedBox(height: 5),
      Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: value.toDouble()),
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 800),
            builder: (_, n, __) => Text(
              '${n.round()}',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 21,
                height: 1.1,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Text(
            t(context, label),
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Colors.white.withValues(alpha: .82),
              fontSize: 12,
            ),
          ),
        ],
      ),
    ],
  );
}

class _AdminSection extends StatelessWidget {
  const _AdminSection({
    required this.title,
    required this.child,
    this.subtitle,
  });
  final String title;
  final String? subtitle;
  final Widget child;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surface,
      border: Border.all(color: Theme.of(context).dividerColor),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
            ),
          ],
        ),
        if (subtitle != null)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(
              subtitle!,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontSize: 12,
              ),
            ),
          ),
        const SizedBox(height: 14),
        child,
      ],
    ),
  );
}

class _TrendChart extends StatefulWidget {
  const _TrendChart({required this.rows, required this.arabic});
  final List<Json> rows;
  final bool arabic;
  @override
  State<_TrendChart> createState() => _TrendChartState();
}

class _TrendChartState extends State<_TrendChart> {
  int selected = -1;
  int days = 7;
  double zoom = 1;
  double _zoomStart = 1;
  final ScrollController _chartScroll = ScrollController();
  @override
  void dispose() {
    _chartScroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (widget.rows.isEmpty)
      return SizedBox(
        height: 172,
        child: Center(
          child: Text(
            t(context, 'No attendance data'),
            style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
          ),
        ),
      );
    final rows = widget.rows
        .skip(widget.rows.length > days ? widget.rows.length - days : 0)
        .toList();
    if (selected >= rows.length) selected = -1;
    final maxValue = rows
        .map((r) => (r['count'] as num?)?.toInt() ?? 0)
        .fold<int>(1, (max, count) => count > max ? count : max);
    final pointSelected = selected < 0 ? rows.length - 1 : selected;
    final chosen = rows[pointSelected];
    final parsed = DateTime.tryParse(chosen['day']?.toString() ?? '');
    final dateLabel = parsed == null
        ? latinDigits(chosen['day']?.toString() ?? '')
        : latinDigits(MaterialLocalizations.of(context).formatFullDate(parsed));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          textDirection: TextDirection.ltr,
          children: [
            Expanded(
              child: Text(
                dateLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textDirection: TextDirection.ltr,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.onSurface,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            PopupMenuButton<int>(
              tooltip: t(context, 'Filter days'),
              padding: EdgeInsets.zero,
              color: theme.colorScheme.surfaceContainerHighest,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              onSelected: (value) => setState(() {
                days = value;
                selected = -1;
                zoom = 1;
                _chartScroll.jumpTo(0);
              }),
              itemBuilder: (c) => [
                PopupMenuItem(
                  value: 7,
                  child: Row(
                    children: [
                      Icon(
                        Icons.calendar_today_outlined,
                        size: 17,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 9),
                      Expanded(child: Text(t(c, 'Last 7 days'))),
                      if (days == 7) const Icon(Icons.check, size: 17),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 30,
                  child: Row(
                    children: [
                      Icon(
                        Icons.calendar_month_outlined,
                        size: 17,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 9),
                      Expanded(child: Text(t(c, 'Last 30 days'))),
                      if (days == 30) const Icon(Icons.check, size: 17),
                    ],
                  ),
                ),
              ],
              child: Container(
                height: 36,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.calendar_month_outlined,
                      size: 17,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      t(context, days == 7 ? 'Last 7 days' : 'Last 30 days'),
                      style: theme.textTheme.labelSmall,
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      Icons.keyboard_arrow_down,
                      size: 17,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 7),
        SizedBox(
          height: 164,
          child: LayoutBuilder(
            builder: (context, box) {
              final chartWidth = math
                  .max(box.maxWidth, box.maxWidth * zoom)
                  .toDouble();
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onScaleStart: (_) => _zoomStart = zoom,
                onScaleUpdate: (details) {
                  if (details.pointerCount > 1)
                    setState(
                      () => zoom = (_zoomStart * details.horizontalScale)
                          .clamp(.75, 2.8)
                          .toDouble(),
                    );
                },
                onTapDown: (d) {
                  final x =
                      d.localPosition.dx +
                      (_chartScroll.hasClients ? _chartScroll.offset : 0);
                  setState(
                    () => selected = ((x / chartWidth * rows.length).floor())
                        .clamp(0, rows.length - 1)
                        .toInt(),
                  );
                },
                child: SingleChildScrollView(
                  controller: _chartScroll,
                  scrollDirection: Axis.horizontal,
                  physics: const ClampingScrollPhysics(),
                  child: SizedBox(
                    width: chartWidth,
                    child: Column(
                      children: [
                        SizedBox(
                          height: 140,
                          width: chartWidth,
                          child: TweenAnimationBuilder<double>(
                            tween: Tween(begin: 0, end: 1),
                            duration: MediaQuery.disableAnimationsOf(context)
                                ? Duration.zero
                                : const Duration(milliseconds: 700),
                            curve: Curves.easeOutCubic,
                            builder: (context, progress, _) => CustomPaint(
                              size: Size(chartWidth, 140),
                              painter: _TrendPainter(
                                rows: rows,
                                selected: pointSelected,
                                maxValue: maxValue,
                                progress: progress,
                                gridColor: theme.dividerColor,
                                areaColor: theme.colorScheme.primary.withValues(
                                  alpha: theme.brightness == Brightness.dark
                                      ? .16
                                      : .10,
                                ),
                              ),
                            ),
                          ),
                        ),
                        SizedBox(
                          height: 20,
                          child: Row(
                            children: [
                              for (var i = 0; i < rows.length; i++)
                                Expanded(
                                  child: GestureDetector(
                                    onTap: () => setState(() => selected = i),
                                    child: Text(
                                      (i == 0 ||
                                              i == rows.length - 1 ||
                                              days == 7)
                                          ? (rows[i]['day'] as String)
                                                .substring(8)
                                          : '',
                                      maxLines: 1,
                                      softWrap: false,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 10,
                                        color: selected == i
                                            ? theme.colorScheme.primary
                                            : theme
                                                  .colorScheme
                                                  .onSurfaceVariant,
                                        fontWeight: selected == i
                                            ? FontWeight.w700
                                            : FontWeight.w400,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _TrendPainter extends CustomPainter {
  _TrendPainter({
    required this.rows,
    required this.selected,
    required this.maxValue,
    required this.progress,
    required this.gridColor,
    required this.areaColor,
  });
  final List<Json> rows;
  final int selected, maxValue;
  final double progress;
  final Color gridColor, areaColor;
  @override
  void paint(Canvas canvas, Size size) {
    const left = 24.0, top = 8.0, bottom = 10.0;
    final w = size.width - left - 4, h = size.height - top - bottom;
    final grid = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (var i = 0; i < 4; i++) {
      final y = top + h * i / 3;
      canvas.drawLine(Offset(left, y), Offset(size.width, y), grid);
    }
    final points = <Offset>[];
    for (var i = 0; i < rows.length; i++) {
      final v = (rows[i]['count'] as num?)?.toDouble() ?? 0;
      points.add(
        Offset(
          left + (rows.length == 1 ? w / 2 : w * i / (rows.length - 1)),
          top + h * (1 - v / maxValue).clamp(0.04, 1.0).toDouble(),
        ),
      );
    }
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (var i = 1; i < points.length; i++) {
      final prev = points[i - 1],
          curr = points[i],
          mid = (prev.dx + curr.dx) / 2;
      path.cubicTo(mid, prev.dy, mid, curr.dy, curr.dx, curr.dy);
    }
    final area = Path.from(path)
      ..lineTo(points.last.dx, size.height - bottom)
      ..lineTo(points.first.dx, size.height - bottom)
      ..close();
    canvas.drawPath(area, Paint()..color = areaColor);
    final metric = path.computeMetrics().first;
    canvas.drawPath(
      metric.extractPath(0, metric.length * progress),
      Paint()
        ..color = _dashBlue
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    if (selected >= 0 && selected < points.length) {
      final p = points[selected];
      final text = TextPainter(
        text: TextSpan(
          text: '${rows[selected]['count']}',
          style: const TextStyle(
            color: Colors.white,
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final left = (p.dx - text.width - 18).clamp(
        0.0,
        size.width - text.width - 18,
      );
      final bubble = RRect.fromRectAndRadius(
        Rect.fromLTWH(
          left,
          math.max(0, p.dy - 34).toDouble(),
          text.width + 18,
          25,
        ),
        const Radius.circular(8),
      );
      canvas.drawRRect(bubble, Paint()..color = _dashBlue);
      text.paint(canvas, Offset(bubble.left + 9, bubble.top + 5));
      canvas.drawCircle(p, 7, Paint()..color = _dashBlue);
      canvas.drawCircle(p, 3.5, Paint()..color = Colors.white);
    }
  }

  @override
  bool shouldRepaint(covariant _TrendPainter old) =>
      old.rows != rows ||
      old.selected != selected ||
      old.maxValue != maxValue ||
      old.progress != progress ||
      old.gridColor != gridColor ||
      old.areaColor != areaColor;
}

class _StatusSection extends StatefulWidget {
  const _StatusSection({
    required this.active,
    required this.present,
    required this.absent,
    required this.late,
    required this.arabic,
  });
  final int active, present, absent, late;
  final bool arabic;
  @override
  State<_StatusSection> createState() => _StatusSectionState();
}

class _StatusSectionState extends State<_StatusSection> {
  int selected = -1;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final labels = widget.arabic
        ? ['حاضر', 'غائب', 'متأخر']
        : ['Present', 'Absent', 'Late'];
    final counts = [widget.present, widget.absent, widget.late];
    final colors = [_dashGreen, _dashBlue, const Color(0xff98a2b3)];
    return _AdminSection(
      title: widget.arabic ? 'حالة الموظفين اليوم' : 'Employee status today',
      child: Column(
        children: [
          Row(
            children: [
              SizedBox(
                width: 120,
                height: 120,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    CustomPaint(
                      size: const Size.square(120),
                      painter: _DonutPainter(
                        counts: counts,
                        colors: colors,
                        selected: selected,
                        trackColor: theme.dividerColor,
                      ),
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${widget.active}',
                          style: TextStyle(
                            fontSize: 25,
                            fontWeight: FontWeight.w700,
                            color: theme.colorScheme.onSurface,
                          ),
                        ),
                        Text(
                          widget.arabic ? 'الموظفون' : 'Employees',
                          style: TextStyle(
                            fontSize: 11,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  children: [
                    for (var i = 0; i < 3; i++)
                      InkWell(
                        onTap: () =>
                            setState(() => selected = selected == i ? -1 : i),
                        borderRadius: BorderRadius.circular(10),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 9,
                          ),
                          decoration: BoxDecoration(
                            color: selected == i
                                ? colors[i].withValues(alpha: .08)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  color: colors[i],
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 7),
                              Expanded(
                                child: Text(
                                  labels[i],
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: theme.colorScheme.onSurface,
                                  ),
                                ),
                              ),
                              Text(
                                '${counts[i]}',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: theme.colorScheme.onSurface,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: colors[i].withValues(alpha: .10),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  widget.active == 0
                                      ? '—'
                                      : '${(counts[i] / widget.active * 100).round()}%',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: colors[i],
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          if (counts.fold<int>(0, (sum, v) => sum + v) != widget.active)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                widget.arabic
                    ? t(
                        context,
                        'Late check-ins can overlap with present employees; percentages use active employees.',
                      )
                    : 'Late check-ins can overlap with present employees; percentages use active employees.',
                style: TextStyle(
                  fontSize: 10,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _DonutPainter extends CustomPainter {
  _DonutPainter({
    required this.counts,
    required this.colors,
    required this.selected,
    required this.trackColor,
  });
  final List<int> counts;
  final List<Color> colors;
  final int selected;
  final Color trackColor;
  @override
  void paint(Canvas canvas, Size size) {
    final total = counts.fold<int>(0, (a, b) => a + b);
    final rect = Offset.zero & size;
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 13
      ..strokeCap = StrokeCap.round;
    if (total == 0) {
      canvas.drawArc(
        rect.deflate(8),
        -math.pi / 2,
        math.pi * 2,
        false,
        p..color = trackColor,
      );
      return;
    }
    var start = -math.pi / 2;
    for (var i = 0; i < counts.length; i++) {
      final sweep = math.pi * 2 * counts[i] / total;
      p.color = i == selected
          ? colors[i]
          : colors[i].withValues(alpha: selected < 0 ? 1 : .28);
      canvas.drawArc(
        rect.deflate(8),
        start,
        math.max(0, sweep - .035).toDouble(),
        false,
        p,
      );
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutPainter old) =>
      old.selected != selected ||
      old.counts != counts ||
      old.trackColor != trackColor;
}

class _ProjectDistributionRow extends StatefulWidget {
  const _ProjectDistributionRow({
    required this.row,
    required this.total,
    required this.leading,
    required this.last,
  });
  final Json row;
  final int total;
  final bool leading, last;
  @override
  State<_ProjectDistributionRow> createState() =>
      _ProjectDistributionRowState();
}

class _ProjectDistributionRowState extends State<_ProjectDistributionRow> {
  bool selected = false;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final count = (widget.row['count'] as num?)?.toInt() ?? 0;
    final percent = widget.total == 0
        ? 0
        : (count / widget.total * 100).round();
    final color = count == 0
        ? const Color(0xffc2c8d0)
        : widget.leading
        ? _dashGreen
        : _dashBlue;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => setState(() => selected = !selected),
        borderRadius: BorderRadius.circular(10),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 5),
          decoration: BoxDecoration(
            color: selected
                ? theme.colorScheme.primary.withValues(alpha: .08)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            border: widget.last
                ? null
                : Border(bottom: BorderSide(color: theme.dividerColor)),
          ),
          child: Row(
            children: [
              Container(
                width: 31,
                height: 31,
                decoration: BoxDecoration(
                  color: _dashBlue.withValues(alpha: .08),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: const Icon(
                  Icons.folder_outlined,
                  size: 17,
                  color: _dashBlue,
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 93,
                child: Text(
                  '${widget.row['name'] ?? ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: count == 0
                        ? theme.colorScheme.onSurfaceVariant
                        : theme.colorScheme.onSurface,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: percent / 100),
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 650),
                    curve: Curves.easeOutCubic,
                    builder: (_, v, __) => LinearProgressIndicator(
                      value: v,
                      minHeight: 7,
                      backgroundColor:
                          theme.colorScheme.surfaceContainerHighest,
                      color: color,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 9),
              SizedBox(
                width: 22,
                child: Text(
                  '$count',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: theme.colorScheme.onSurface,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                width: 42,
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(vertical: 4),
                decoration: BoxDecoration(
                  color: count == 0
                      ? theme.colorScheme.surfaceContainerHighest
                      : color.withValues(alpha: .1),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Text(
                  '$percent%',
                  style: TextStyle(
                    color: count == 0
                        ? theme.colorScheme.onSurfaceVariant
                        : color,
                    fontWeight: FontWeight.w600,
                    fontSize: 11,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ManagementCard extends StatefulWidget {
  const _ManagementCard({
    super.key,
    required this.session,
    required this.path,
    required this.row,
    required this.summary,
    required this.icon,
    required this.edit,
    required this.reload,
    this.editable = true,
    this.protected = false,
    this.trackAttendance = false,
    this.directoryRow = false,
    this.projectRow = false,
    this.badge,
    this.subtitle,
  });
  final Session session;
  final String path, summary;
  final Json row;
  final IconData icon;
  final VoidCallback edit, reload;
  final bool editable, protected;
  final bool trackAttendance, directoryRow, projectRow;
  final String? badge, subtitle;
  @override
  State<_ManagementCard> createState() => _ManagementCardState();
}

class _ManagementCardState extends State<_ManagementCard> {
  bool changingActive = false, changingAttendance = false, busy = false;
  bool? pendingActive;
  bool? pendingAttendance;
  bool? pendingMobile;
  Future<void>? _activeTail, _attendanceTail, _mobileTail;
  int _activeVersion = 0, _attendanceVersion = 0, _mobileVersion = 0;

  Future<void> _changeEmployeeToggle({
    bool? active,
    bool? attendanceEnabled,
    bool? mobileAttendance,
  }) async {
    final isActive = active != null;
    final isMobile = mobileAttendance != null;
    final value = active ?? attendanceEnabled ?? mobileAttendance!;
    final field = isActive
        ? 'active'
        : isMobile
        ? 'mobile_attendance'
        : 'attendance_enabled';
    final version = isActive
        ? ++_activeVersion
        : isMobile
        ? ++_mobileVersion
        : ++_attendanceVersion;
    final previous = isActive
        ? _activeTail
        : isMobile
        ? _mobileTail
        : _attendanceTail;
    setState(() {
      if (isActive) {
        pendingActive = value;
      } else if (isMobile) {
        pendingMobile = value;
      } else {
        pendingAttendance = value;
      }
    });
    var succeeded = false;
    final request = (previous ?? Future<void>.value())
        .catchError((Object _) {})
        .then((_) async {
          try {
            final saved = await widget.session.api.json(
              '${widget.path}/${widget.row['id']}',
              method: 'PATCH',
              body: {field: value},
            );
            if (widget.path == 'employees' && saved is Json) {
              widget.session.api.updateCachedEmployeeRow(saved);
            }
            succeeded = true;
            if (!mounted) return;
            widget.row[field] = value;
            if ((isActive ? _activeVersion : isMobile ? _mobileVersion : _attendanceVersion) == version) {
              widget.reload();
            }
          } catch (e) {
            if (mounted &&
                (isActive ? _activeVersion : isMobile ? _mobileVersion : _attendanceVersion) == version) {
              setState(() {
                if (isActive) {
                  pendingActive = null;
                } else if (isMobile) {
                  pendingMobile = null;
                } else {
                  pendingAttendance = null;
                }
              });
              widget.reload();
              notify(context, issue(context, e));
            }
          }
        });
    if (isActive) {
      _activeTail = request;
    } else if (isMobile) {
      _mobileTail = request;
    } else {
      _attendanceTail = request;
    }
    await request;
    if (mounted &&
        (isActive ? _activeVersion : isMobile ? _mobileVersion : _attendanceVersion) == version) {
      setState(() {
        // On failure pending stays null so the switch falls back to the
        // unchanged row value; only a successful PATCH pins the new value.
        if (isActive) {
          pendingActive = succeeded ? value : null;
          _activeTail = null;
        } else if (isMobile) {
          pendingMobile = succeeded ? value : null;
          _mobileTail = null;
        } else {
          pendingAttendance = succeeded ? value : null;
          _attendanceTail = null;
        }
      });
    }
  }

  Future<void> change({bool? active, bool? attendanceEnabled}) async {
    if (active != null) {
      if (changingActive) return;
      setState(() {
        changingActive = true;
        pendingActive = active;
      });
      try {
        final saved = await widget.session.api.json(
          '${widget.path}/${widget.row['id']}',
          method: 'PATCH',
          body: {'active': active},
        );
        if (widget.path == 'employees' && saved is Json) {
          widget.session.api.updateCachedEmployeeRow(saved);
        }
        if (mounted) {
          widget.row['active'] = active;
          widget.reload();
        }
      } catch (e) {
        if (mounted) {
          setState(() => pendingActive = null);
          notify(context, issue(context, e));
        }
      } finally {
        if (mounted) setState(() => changingActive = false);
      }
      return;
    }
    if (attendanceEnabled != null) {
      if (changingAttendance) return;
      setState(() {
        changingAttendance = true;
        pendingAttendance = attendanceEnabled;
      });
      try {
        final saved = await widget.session.api.json(
          '${widget.path}/${widget.row['id']}',
          method: 'PATCH',
          body: {'attendance_enabled': attendanceEnabled},
        );
        if (widget.path == 'employees' && saved is Json) {
          widget.session.api.updateCachedEmployeeRow(saved);
        }
        if (mounted) {
          widget.row['attendance_enabled'] = attendanceEnabled;
          widget.reload();
        }
      } catch (e) {
        if (mounted) {
          setState(() => pendingAttendance = null);
          notify(context, issue(context, e));
        }
      } finally {
        if (mounted) setState(() => changingAttendance = false);
      }
      return;
    }
    if (busy) return;
    setState(() => busy = true);
    try {
      if (active == null && attendanceEnabled == null) {
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text(t(c, 'Delete')),
            content: Text(widget.row['name']),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: Text(t(c, 'Cancel')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: Text(t(c, 'Delete')),
              ),
            ],
          ),
        );
        if (confirmed != true || !mounted) return;
      }
      final saved = await widget.session.api.json(
        '${widget.path}/${widget.row['id']}',
        method: active == null && attendanceEnabled == null
            ? 'DELETE'
            : 'PATCH',
        body: active != null
            ? {'active': active}
            : attendanceEnabled != null
            ? {'attendance_enabled': attendanceEnabled}
            : {},
      );
      if (widget.path == 'employees') {
        if (active == null && attendanceEnabled == null) {
          widget.session.api.updateCachedEmployeeRow(
            widget.row,
            remove: true,
          );
        } else if (saved is Json) {
          widget.session.api.updateCachedEmployeeRow(saved);
        }
      }
      if (mounted) {
        if (active != null) widget.row['active'] = active;
        if (attendanceEnabled != null)
          widget.row['attendance_enabled'] = attendanceEnabled;
        widget.reload();
      }
    } catch (e) {
      if (mounted) notify(context, issue(context, e));
    } finally {
      if (mounted)
        setState(() {
          busy = false;
          pendingActive = null;
          pendingAttendance = null;
        });
    }
  }

  @override
  Widget build(BuildContext c) {
    if (widget.directoryRow) return _employeeRow(c);
    if (widget.projectRow) return _projectRow(c);
    return Panel(
      children: [
        Row(
          children: [
            CircleAvatar(child: Icon(widget.icon, size: 20)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.row['name'],
                    style: Theme.of(c).textTheme.titleMedium,
                  ),
                  Text(widget.summary, style: Theme.of(c).textTheme.bodySmall),
                ],
              ),
            ),
          ],
        ),
        const Divider(height: 24),
        Row(
          children: [
            GlassSwitch(
              value: pendingActive ?? (widget.row['active'] == true),
              semanticLabel: t(c, 'Login access'),
              onChanged:
                  busy ||
                      changingActive ||
                      widget.protected ||
                      widget.row['account_ready'] != true
                  ? null
                  : (v) => change(active: v),
            ),
            if (widget.trackAttendance)
              GlassSwitch(
                value:
                    pendingAttendance ??
                    (widget.row['attendance_enabled'] != false),
                semanticLabel: t(c, 'Attendance tracking'),
                onChanged: busy || changingAttendance || widget.protected
                    ? null
                    : (v) => change(attendanceEnabled: v),
              ),
            const Spacer(),
            IconButton(
              tooltip: t(c, 'Edit'),
              onPressed: widget.editable && !busy ? widget.edit : null,
              icon: ServiceIcon(
                ServiceSymbol.edit,
                size: 22,
                color: widget.editable
                    ? Theme.of(c).colorScheme.primary
                    : Theme.of(c).disabledColor,
              ),
            ),
            IconButton(
              tooltip: t(c, 'Delete'),
              onPressed: busy || widget.protected ? null : () => change(),
              icon: ServiceIcon(
                ServiceSymbol.delete,
                size: 22,
                color: widget.protected
                    ? Theme.of(c).disabledColor
                    : Theme.of(c).colorScheme.error,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _projectRow(BuildContext c) {
    final dark = Theme.of(c).brightness == Brightness.dark;
    final code = widget.row['code']?.toString() ?? '';
    final region = widget.row['region']?.toString() ?? '';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: Theme.of(c).colorScheme.surface,
          border: Border.all(color: designBorder(c)),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.row['name']?.toString() ?? '—',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  Row(
                    children: [
                      if (code.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          decoration: BoxDecoration(
                            color: dark
                                ? const Color(0xff102a56)
                                : designBlueSoft,
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Text(
                            latinDigits(code),
                            textDirection: TextDirection.ltr,
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: 11,
                              color: dark
                                  ? const Color(0xff84adff)
                                  : designBlueDeep,
                            ),
                          ),
                        ),
                      if (code.isNotEmpty && region.isNotEmpty)
                        const SizedBox(width: 6),
                      if (region.isNotEmpty)
                        Flexible(
                          child: Text(
                            region,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              color: designMuted(c),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            GlassSwitch(
              value: pendingActive ?? (widget.row['active'] == true),
              semanticLabel: t(c, 'Enable project'),
              onChanged: busy || changingActive
                  ? null
                  : (v) => change(active: v),
            ),
            SizedBox(
              width: 54,
              height: 44,
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(99),
                  onTap: widget.editable && !busy ? widget.edit : null,
                  child: Center(
                    child: Container(
                      width: 54,
                      height: 30,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: designSoft(c),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        t(c, 'Edit'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: dark
                              ? const Color(0xffc3cad4)
                              : const Color(0xff475467),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            SizedBox(
              width: 34,
              height: 44,
              child: IconButton(
                tooltip: t(c, 'Delete'),
                padding: EdgeInsets.zero,
                onPressed: busy || widget.protected ? null : () => change(),
                icon: Icon(
                  Icons.delete_outline,
                  size: 18,
                  color: dark
                      ? const Color(0xffc3cad4)
                      : const Color(0xff475467),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _employeeRow(BuildContext c) {
    final theme = Theme.of(c),
        dark = theme.brightness == Brightness.dark,
        attendance =
            pendingAttendance ?? (widget.row['attendance_enabled'] != false);
    final muted = dark
        ? theme.colorScheme.onSurfaceVariant
        : const Color(0xff667085);
    final soft = dark
        ? theme.colorScheme.surfaceContainerHighest
        : const Color(0xfff2f4f7);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: dark
                ? theme.colorScheme.outlineVariant
                : const Color(0xffeaecf0),
          ),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Latin names lay out LTR (ellipsis at the real end)
                // while staying aligned to the Arabic start side.
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Directionality(
                    textDirection:
                        RegExp(r'[A-Za-z]').hasMatch(
                              widget.row['name']?.toString() ?? '',
                            ) &&
                            !RegExp(r'[\u0600-\u06FF]').hasMatch(
                              widget.row['name']?.toString() ?? '',
                            )
                        ? TextDirection.ltr
                        : TextDirection.rtl,
                    child: Text(
                      widget.row['name']?.toString() ?? '—',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                LayoutBuilder(
                  builder: (c, box) => Row(
                    children: [
                      if (widget.badge != null)
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: widget.subtitle == null
                                ? box.maxWidth
                                : box.maxWidth * 0.65,
                          ),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            decoration: BoxDecoration(
                              color: soft,
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Text(
                              widget.badge!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: dark
                                    ? theme.colorScheme.onSurfaceVariant
                                    : const Color(0xff475467),
                              ),
                            ),
                          ),
                        ),
                      if (widget.badge != null && widget.subtitle != null)
                        const SizedBox(width: 6),
                      if (widget.subtitle != null)
                        Expanded(
                          child: Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: Directionality(
                              // Phone numbers are LTR so the leading +
                              // stays first in the Arabic UI.
                              textDirection:
                                  RegExp(r'^[+0-9]').hasMatch(widget.subtitle!)
                                  ? TextDirection.ltr
                                  : Directionality.of(c),
                              child: Text(
                                latinDigits(widget.subtitle!),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 11, color: muted),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          GlassSwitch(
            value: pendingActive ?? (widget.row['active'] == true),
            semanticLabel: t(c, 'Login access'),
            onChanged: widget.protected || widget.row['account_ready'] != true
                ? null
                : (v) => _changeEmployeeToggle(active: v),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 54,
            height: 44,
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(99),
                onTap: widget.editable ? widget.edit : null,
                child: Center(
                  child: Container(
                    width: 54,
                    height: 30,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: soft,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      t(c, 'Edit'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: widget.editable
                            ? (dark
                                  ? theme.colorScheme.onSurfaceVariant
                                  : const Color(0xff475467))
                            : theme.disabledColor,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          PopupMenuButton<String>(
            tooltip: t(c, 'More'),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            elevation: 0,
            color: theme.colorScheme.surface,
            surfaceTintColor: Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(
                color: dark
                    ? theme.colorScheme.outline
                    : const Color(0xffd0d5dd),
              ),
            ),
            icon: SizedBox(
              width: 44,
              height: 44,
              child: Icon(
                Icons.more_vert,
                size: 17,
                color: dark
                    ? theme.colorScheme.onSurface
                    : const Color(0xff344054),
              ),
            ),
            onSelected: (v) {
              if (v == 'attendance')
                _changeEmployeeToggle(attendanceEnabled: !attendance);
              if (v == 'mobile')
                _changeEmployeeToggle(
                  mobileAttendance:
                      !(pendingMobile ??
                          widget.row['mobile_attendance'] == true),
                );
              if (v == 'delete') change();
            },
            itemBuilder: (context) => [
              if (widget.trackAttendance)
                PopupMenuItem(
                  value: 'attendance',
                  child: Row(
                    children: [
                      const Icon(Icons.toggle_on_outlined, size: 19),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          t(
                            c,
                            attendance
                                ? 'Disable attendance tracking'
                                : 'Enable attendance tracking',
                          ),
                        ),
                      ),
                      Icon(
                        attendance
                            ? Icons.check_circle
                            : Icons.circle_outlined,
                        size: 20,
                        color: attendance
                            ? glassSwitchTint
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              if (widget.row['role'] == 'employee')
                PopupMenuItem(
                  value: 'mobile',
                  child: Row(
                    children: [
                      const Icon(Icons.toggle_on_outlined, size: 19),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          t(
                            c,
                            (pendingMobile ??
                                    widget.row['mobile_attendance'] == true)
                                ? 'Disable attendance from anywhere'
                                : 'Enable attendance from anywhere',
                          ),
                        ),
                      ),
                      Icon(
                        (pendingMobile ??
                                widget.row['mobile_attendance'] == true)
                            ? Icons.check_circle
                            : Icons.circle_outlined,
                        size: 20,
                        color:
                            (pendingMobile ??
                                widget.row['mobile_attendance'] == true)
                            ? glassSwitchTint
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              PopupMenuItem(
                value: 'delete',
                enabled: !widget.protected && !busy,
                child: Row(
                  children: [
                    const Icon(Icons.delete_outline, size: 19),
                    const SizedBox(width: 8),
                    Text(t(c, 'Delete')),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class Directory extends StatefulWidget implements OwnPageHeader {
  const Directory({
    super.key,
    required this.session,
    this.administrators = false,
  });
  final Session session;
  final bool administrators;
  @override
  State<Directory> createState() => _DirectoryState();
}

class _DirectoryState extends State<Directory> {
  final listKey = GlobalKey<RemoteListState>();
  String search = '';
  final Set<String> statusFilter = {}, jobFilter = {}, loginFilter = {};
  Session get session => widget.session;
  @override
  Widget build(BuildContext c) {
    final label = widget.administrators ? 'Administrators' : 'Employees';
    final theme = Theme.of(c), dark = theme.brightness == Brightness.dark;
    final muted = dark
        ? theme.colorScheme.onSurfaceVariant
        : const Color(0xff667085);
    final border = dark
        ? theme.colorScheme.outlineVariant
        : const Color(0xffeaecf0);
    void edit([Json? row]) => showPage(
      c,
      row == null
          ? (widget.administrators ? 'Add administrator' : 'Add employee')
          : 'Edit',
      PersonEditor(
        session: session,
        adminRole: widget.administrators,
        person: row,
        // The editor already wrote the saved row into the cache;
        // re-display it locally with no request and no recreation.
        reload: () => listKey.currentState?.syncFromCache(),
      ),
    );
    Widget filter(
      String title,
      Set<String> selected,
      List<(String, String)> options,
    ) {
      final chosen = options.where((o) => selected.contains(o.$1)).toList();
      return Expanded(
        child: FilterTabButton(
          label: t(c, title),
          active: chosen.isNotEmpty,
          count: chosen.length,
          semanticLabel: chosen.isEmpty
              ? t(c, title)
              : '${t(c, title)}: ${chosen.map((o) => o.$2).join(Localizations.localeOf(c).languageCode == 'ar' ? '، ' : ', ')}',
          onTap: () async {
            final picked = await showFilterSheet<String>(
              c,
              title: title,
              options: options,
              selected: selected,
              multiple: true,
            );
            if (picked != null && mounted)
              setState(() {
                selected
                  ..clear()
                  ..addAll(
                    picked.length >= options.length ? const <String>{} : picked,
                  );
              });
          },
        ),
      );
    }

    return Scaffold(
      appBar: pageHeader(
        c,
        label,
        actions: [
          HeaderAddButton(
            label: widget.administrators ? 'Add administrator' : 'Add employee',
            onPressed: () => edit(),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 960),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: SizedBox(
                  height: 46,
                  child: TextField(
                    style: const TextStyle(fontSize: 14),
                    decoration: InputDecoration(
                      hintText: t(
                        c,
                        widget.administrators
                            ? 'Search an administrator'
                            : 'Search an employee',
                      ),
                      hintStyle: TextStyle(fontSize: 14, color: muted),
                      prefixIcon: Icon(Icons.search, size: 20, color: muted),
                      suffixIcon: search.isEmpty
                          ? null
                          : IconButton(
                              icon: const Icon(Icons.close, size: 18),
                              onPressed: () => setState(() => search = ''),
                            ),
                      filled: false,
                      contentPadding: EdgeInsets.zero,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(color: border),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(color: border),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(color: Color(0xff0759ea)),
                      ),
                    ),
                    onChanged: (s) => setState(() => search = s),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Row(
                  children: [
                    filter('Status', statusFilter, [
                      ('active', t(c, 'Active')),
                      ('inactive', t(c, 'Inactive')),
                    ]),
                    const SizedBox(width: 8),
                    filter('Job title', jobFilter, [
                      for (final v in [
                        'worker',
                        'supervisor',
                        'engineer',
                        'administrative',
                      ])
                        (v, t(c, v)),
                    ]),
                    const SizedBox(width: 8),
                    filter('Login', loginFilter, [
                      ('has', t(c, 'Has login account')),
                      ('without', t(c, 'No login')),
                      ('mobile', t(c, 'Attendance from anywhere')),
                    ]),
                  ],
                ),
              ),
              Expanded(
                child: RemoteList(
                  key: listKey,
                  api: session.api,
                  path: 'employees',
                  loadAllPages: true,
                  loadingPlaceholder: const Skeleton(rows: 4),
                  responsiveCards: false,
                  listPadding: const EdgeInsets.fromLTRB(16, 0, 16, 90),
                  matches: (row) =>
                      (statusFilter.isEmpty ||
                          statusFilter.contains(
                            row['active'] == true ? 'active' : 'inactive',
                          )) &&
                      (jobFilter.isEmpty ||
                          row['employee_type'] == null ||
                          jobFilter.contains('${row['employee_type']}')) &&
                      (loginFilter.isEmpty ||
                          (loginFilter.contains('has') &&
                              row['account_ready'] == true) ||
                          (loginFilter.contains('without') &&
                              row['account_ready'] != true) ||
                          (loginFilter.contains('mobile') &&
                              row['mobile_attendance'] == true)) &&
                      matchesEmployee(row, search),
                  query: {'role': widget.administrators ? 'admin' : 'employee'},
                  builder: (c, row, reload) => _ManagementCard(
                    key: ValueKey(row['id']),
                    session: session,
                    path: 'employees',
                    row: row,
                    summary: '',
                    badge: row['employee_type'] != null
                        ? t(c, row['employee_type'])
                        : t(c, row['role'] ?? 'employee'),
                    subtitle:
                        (row['phone']?.toString().trim().isNotEmpty ?? false)
                        ? row['phone'].toString()
                        : (row['account_ready'] != true
                              ? t(c, 'No login account')
                              : null),
                    icon: widget.administrators
                        ? Icons.admin_panel_settings_outlined
                        : Icons.person_outline,
                    protected:
                        row['role'] == 'owner' || row['id'] == session.owner,
                    trackAttendance: true,
                    directoryRow: true,
                    editable:
                        row['role'] != 'owner' || row['id'] == session.owner,
                    edit: () => edit(row),
                    // Toggle/delete already updated the cache from
                    // the server response; sync locally, no reload.
                    reload: () => listKey.currentState?.syncFromCache(),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class PersonEditor extends StatefulWidget implements OwnPageHeader {
  const PersonEditor({
    super.key,
    required this.session,
    this.person,
    this.adminRole = false,
    required this.reload,
  });
  final Session session;
  final Json? person;
  final bool adminRole;
  final VoidCallback reload;
  @override
  State<PersonEditor> createState() => _PersonEditorState();
}

class _PersonEditorState extends State<PersonEditor> {
  final form = GlobalKey<FormState>();
  late final name = TextEditingController(text: widget.person?['name'] ?? ''),
      phone = TextEditingController(text: widget.person?['phone'] ?? ''),
      email = TextEditingController(text: widget.person?['email'] ?? ''),
      password = TextEditingController();
  late final hr = {
    for (final key in _hrFields.keys)
      key: TextEditingController(text: widget.person?[key]?.toString() ?? ''),
  };
  late String type = (widget.person?['employee_type'] as String?) ?? 'worker',
      role =
          (widget.person?['role'] as String?) ??
          (widget.adminRole ? 'admin' : 'employee');
  late bool active = widget.person?['active'] as bool? ?? true;
  // The employees list no longer carries the sensitive HR fields, so
  // editing loads the single record first. Saving stays blocked
  // until it arrives: otherwise the empty HR fields would wipe the
  // stored bank/identity/passport data.
  bool _detailLoaded = false;
  String? _contractName;
  void _applyDetail(Map<String, dynamic> detail) {
    name.text = detail['name']?.toString() ?? name.text;
    phone.text = detail['phone']?.toString() ?? phone.text;
    email.text = detail['email']?.toString() ?? '';
    for (final key in _hrFields.keys) {
      hr[key]!.text = detail[key]?.toString() ?? '';
    }
    type = (detail['employee_type'] as String?) ?? type;
    role = (detail['role'] as String?) ?? role;
    active = detail['active'] as bool? ?? active;
    _contractName = detail['contract_file_name'] as String?;
    _detailLoaded = true;
  }

  @override
  void initState() {
    super.initState();
    _contractName = widget.person?['contract_file_name'] as String?;
    if (widget.person == null) {
      _detailLoaded = true;
    } else {
      // Instant from the in-memory detail cache when present, so
      // the HR fields never pop in after the page opens.
      final cached = widget.session.api.cached(
        'employees/${widget.person!['id']}',
      );
      if (cached is Map) {
        _applyDetail(Map<String, dynamic>.from(cached));
      }
      _loadDetail();
    }
  }

  Future<void> _loadDetail() async {
    final api = widget.session.api;
    final path = 'employees/${widget.person!['id']}';
    // Fresh cached detail: no request at all on re-entry.
    if (_detailLoaded && api.isFresh(path) && !api.isDirty(path)) return;
    try {
      final data = _detailLoaded
          ? await api.refresh(path)
          : await api.json(path);
      if (!mounted) return;
      setState(() => _applyDetail(Map<String, dynamic>.from(data as Map)));
    } catch (e) {
      if (mounted && !_detailLoaded) notify(context, issue(context, e));
    }
  }

  @override
  void dispose() {
    name.dispose();
    phone.dispose();
    email.dispose();
    password.dispose();
    for (final controller in hr.values) controller.dispose();
    super.dispose();
  }

  Future<void> save() async {
    final c = context;
    if (!_detailLoaded) {
      notify(c, issue(c, const Failure('loading')));
      return;
    }
    if (!form.currentState!.validate()) return;
    final body = <String, dynamic>{
      'name': name.text.trim(),
      'email': email.text.trim(),
      if (widget.person == null ||
          phone.text.trim().isNotEmpty &&
              phone.text.trim() != widget.person?['phone'])
        'phone': phone.text.trim(),
      'employee_type': type,
      for (final key in _hrFields.keys) key: hr[key]!.text.trim(),
      if (widget.person == null ||
          (widget.person!['role'] != 'owner' &&
              widget.person!['id'] != widget.session.owner)) ...{
        'role': role,
        'active': active,
      },
    };
    if (password.text.isNotEmpty) body['password'] = password.text;
    final saved = await widget.session.api.json(
      widget.person == null ? 'employees' : 'employees/${widget.person!['id']}',
      method: widget.person == null ? 'POST' : 'PATCH',
      body: body,
    );
    if (saved is Json) widget.session.api.updateCachedEmployeeRow(saved);
    widget.reload();
    if (c.mounted) Navigator.pop(c);
  }

  Future<void> attachContract() async {
    if (widget.person == null) return;
    final picked = await pickAttachmentFiles(
      context,
      extensions: const ['pdf', 'doc', 'docx'],
    );
    if (picked == null || picked.isEmpty) return;
    final file = picked.single,
        bytes =
            file.bytes ??
            (file.path != null ? await File(file.path!).readAsBytes() : null);
    if (bytes == null) {
      if (mounted)
        notify(
          context,
          issue(context, StateError('Could not read selected file')),
        );
      return;
    }
    final mime = switch (file.extension?.toLowerCase()) {
      'pdf' => 'application/pdf',
      'doc' => 'application/msword',
      'docx' => 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      _ => '',
    };
    if (mime.isEmpty) return;
    final saved = await widget.session.api.json(
      'employees/${widget.person!['id']}/contract',
      method: 'POST',
      body: {
        'file_name': file.name,
        'file_type': mime,
        'file_data': 'data:$mime;base64,${base64Encode(bytes)}',
      },
    );
    if (saved is Json && saved['file_name'] != null) {
      widget.session.api.updateCachedEmployeeRow({
        'id': widget.person!['id'],
        'contract_file_name': saved['file_name'],
      });
      if (mounted) setState(() => _contractName = '${saved['file_name']}');
    }
    if (mounted) {
      widget.reload();
      notify(context, t(context, 'Saved'));
    }
  }

  @override
  Widget build(BuildContext c) => Scaffold(
    appBar: pageHeader(
      c,
      widget.person == null
          ? (widget.adminRole ? 'Add administrator' : 'Add employee')
          : 'Edit',
      actions: [
        Submit(label: 'Save', action: save),
        if (widget.person != null)
          IconButton(
            tooltip: t(c, 'Devices and sessions'),
            icon: const Icon(Icons.devices_outlined),
            onPressed: () => showPage(
              c,
              'Devices and sessions',
              Devices(
                session: widget.session,
                employee: widget.person!['id'],
                name: widget.person!['name'],
              ),
            ),
          ),
      ],
    ),
    body: widget.person != null && !_detailLoaded
        ? const Padding(
            padding: EdgeInsets.all(16),
            child: Skeleton(rows: 3),
          )
        : Pane(
      children: [
        Form(
          key: form,
          child: Panel(
            children: [
              field(c, name, 'Name'),
              field(
                c,
                email,
                'Email',
                keyboard: TextInputType.emailAddress,
                required: false,
              ),
              TextFormField(
                key: const ValueKey('employee-phone'),
                controller: phone,
                enabled:
                    widget.person == null ||
                    widget.person?['role'] == 'employee',
                keyboardType: TextInputType.phone,
                decoration: InputDecoration(
                  labelText: t(c, 'Mobile number'),
                  helperText: widget.person?['account_ready'] == false
                      ? t(c, 'Phone required for login')
                      : null,
                ),
                validator: (value) =>
                    (widget.person?['account_ready'] == false &&
                            (value ?? '').trim().isEmpty) ||
                        RegExp(r'^\+?[0-9 ()-]{8,34}$')
                            .hasMatch((value ?? '').trim())
                    ? null
                    : t(c, 'Required'),
              ),
              const SizedBox(height: 18),
              for (final entry in _hrFields.entries)
                field(c, hr[entry.key]!, entry.value, required: false),
              DropdownButtonFormField<String>(
                initialValue: type,
                decoration: InputDecoration(labelText: t(c, 'Employee type')),
                items:
                    const ['worker', 'supervisor', 'engineer', 'administrative']
                        .map(
                          (x) => DropdownMenuItem<String>(
                            value: x,
                            child: Text(t(c, x)),
                          ),
                        )
                        .toList(),
                onChanged: (x) => setState(() => type = x!),
              ),
              DropdownButtonFormField<String>(
                initialValue: role,
                decoration: InputDecoration(labelText: t(c, 'Role')),
                items: ['employee', 'admin', if (role == 'owner') 'owner']
                    .map(
                      (x) => DropdownMenuItem<String>(
                        value: x,
                        child: Text(t(c, x)),
                      ),
                    )
                    .toList(),
                onChanged:
                    widget.person != null &&
                        widget.person!['id'] == widget.session.owner
                    ? null
                    : (x) => setState(() => role = x!),
              ),
              GlassSwitchTile(
                value: active,
                title: t(c, 'Active'),
                onChanged:
                    widget.person != null &&
                        (widget.person!['id'] == widget.session.owner ||
                            widget.person!['account_ready'] != true &&
                                phone.text.trim().isEmpty)
                    ? null
                    : (x) => setState(() => active = x),
              ),
              if (widget.person != null || widget.adminRole)
                field(
                  c,
                  password,
                  'New password',
                  secret: true,
                  required: widget.person == null && widget.adminRole,
                ),
              if (widget.person != null)
                OutlinedButton.icon(
                  onPressed: attachContract,
                  icon: const Icon(Icons.attach_file),
                  label: Text(_contractName ?? t(c, 'Attach contract')),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}

const _hrFields = {
  'personal_email': 'Personal email',
  'department': 'Department',
  'job_title': 'Job title',
  'bank_account': 'Bank account',
  'nationality': 'Nationality',
  'national_id': 'National ID / residence permit',
  'residence_expiry': 'Residence permit expiry',
  'passport_number': 'Passport number',
  'passport_expiry': 'Passport expiry',
  'gender': 'Gender',
  'birth_date': 'Date of birth',
  'residency_status': 'Residency status',
  'marital_status': 'Marital status',
  'address_street': 'Street',
  'address_country': 'Country',
  'address_city': 'City',
  'address_state': 'State / region',
  'address_postal_code': 'Postal code',
  'contract_reference': 'Contract reference',
  'contract_start': 'Contract start',
  'contract_end': 'Contract end',
  'contract_type': 'Contract type',
  'insurance_document_no': 'Insurance document number',
  'insurance_expiry': 'Insurance expiry',
};

class Projects extends StatefulWidget implements OwnPageHeader {
  const Projects({super.key, required this.session});
  final Session session;
  @override
  State<Projects> createState() => _ProjectsState();
}

class _ProjectsState extends State<Projects> {
  int revision = 0;
  Session get session => widget.session;
  @override
  Widget build(BuildContext c) {
    void edit([Json? row]) => showPage(
      c,
      row == null ? 'Add project' : 'Edit',
      ProjectEditor(
        session: session,
        project: row,
        reload: () {
          if (mounted) setState(() => revision++);
        },
      ),
    );
    return Scaffold(
      appBar: pageHeader(
        c,
        'Projects',
        actions: [
          HeaderAddButton(label: 'Add project', onPressed: () => edit()),
        ],
      ),
      body: RemoteList(
        key: ValueKey(revision),
        api: session.api,
        path: 'projects?all=1',
        paginate: false,
        listPadding: const EdgeInsets.all(16),
        builder: (c, row, reload) => _ManagementCard(
          key: ValueKey(row['id']),
          session: session,
          path: 'projects',
          row: row,
          summary: "${row['code']} · ${row['region']}",
          icon: Icons.apartment_outlined,
          edit: () => edit(row),
          reload: reload,
          projectRow: true,
        ),
      ),
    );
  }
}

class ProjectEditor extends StatefulWidget implements OwnPageHeader {
  const ProjectEditor({
    super.key,
    required this.session,
    this.project,
    required this.reload,
  });
  final Session session;
  final Json? project;
  final VoidCallback reload;
  @override
  State<ProjectEditor> createState() => _ProjectEditorState();
}

class _ProjectEditorState extends State<ProjectEditor> {
  final form = GlobalKey<FormState>();
  late final name = TextEditingController(text: widget.project?['name'] ?? ''),
      code = TextEditingController(text: widget.project?['code'] ?? ''),
      region = TextEditingController(text: widget.project?['region'] ?? ''),
      address = TextEditingController(text: widget.project?['address'] ?? ''),
      description = TextEditingController(
        text: widget.project?['description'] ?? '',
      ),
      latitude = TextEditingController(
        text: '${widget.project?['latitude'] ?? ''}',
      ),
      longitude = TextEditingController(
        text: '${widget.project?['longitude'] ?? ''}',
      ),
      radius = TextEditingController(
        text: '${widget.project?['radius'] ?? 100}',
      ),
      startTime = TextEditingController(
        text: '${widget.project?['start_time'] ?? '06:00'}'.substring(0, 5),
      ),
      endTime = TextEditingController(
        text: '${widget.project?['end_time'] ?? '15:00'}'.substring(0, 5),
      );
  late bool active = widget.project?['active'] ?? true;
  List<Json> matches = [];
  bool searching = false;
  int camera = 0;
  Future<void> search() async {
    final q = address.text.trim();
    if (q.isEmpty || searching) return;
    setState(() {
      searching = true;
      matches = [];
    });
    final http = HttpClient()
      ..connectionTimeout = const Duration(seconds: 8)
      ..userAgent = 'BeyondAttendance/1.0 (com.beyondtrack.attendance)';
    try {
      final uri = Uri.https('nominatim.openstreetmap.org', '/search', {
        'format': 'jsonv2',
        'limit': '5',
        'q': q,
        'accept-language': widget.session.locale,
      });
      final request = await http.getUrl(uri);
      final response = await request.close().timeout(
        const Duration(seconds: 10),
      );
      if (response.statusCode != 200)
        throw const Failure('service_unavailable');
      final rows = asRows(
        jsonDecode(
          await utf8.decoder
              .bind(response)
              .join()
              .timeout(const Duration(seconds: 10)),
        ),
      );
      if (mounted && q == address.text.trim()) {
        setState(() => matches = rows);
        if (rows.isEmpty)
          notify(context, t(context, 'No records'), error: false);
      }
    } catch (e) {
      if (mounted) notify(context, issue(context, e));
    } finally {
      http.close(force: true);
      if (mounted) setState(() => searching = false);
    }
  }

  void locate(double lat, double lon, {String? title}) => setState(() {
    latitude.text = lat.toStringAsFixed(6);
    longitude.text = lon.toStringAsFixed(6);
    matches = [];
    if (title != null) {
      address.text = title.characters.take(300).toString();
      camera++;
    }
  });
  Future<void> pickScheduleTime(TextEditingController controller) async {
    final parts = controller.text.split(':');
    final initial = TimeOfDay(
      hour: int.tryParse(parts.first) ?? 6,
      minute: parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0,
    );
    final picked = await showLatinTimePicker(context, initialTime: initial);
    if (picked != null)
      setState(
        () => controller.text =
            '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}',
      );
  }

  Widget scheduleTimeField(String label, TextEditingController controller) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: InkWell(
          onTap: () => pickScheduleTime(controller),
          child: InputDecorator(
            decoration: InputDecoration(
              labelText: t(context, label),
              suffixIcon: const Icon(Icons.schedule_outlined),
              border: const OutlineInputBorder(),
            ),
            child: Text(controller.text, textDirection: TextDirection.ltr),
          ),
        ),
      );
  @override
  void dispose() {
    for (final x in [
      name,
      code,
      region,
      address,
      description,
      latitude,
      longitude,
      radius,
      startTime,
      endTime,
    ])
      x.dispose();
    super.dispose();
  }

  Future<void> save() async {
    final c = context;
    if (!form.currentState!.validate()) return;
    final lat = double.tryParse(latitude.text),
        lon = double.tryParse(longitude.text),
        r = int.tryParse(radius.text);
    if (lat == null || lon == null || r == null) {
      notify(c, t(c, 'Numbers are invalid'));
      return;
    }
    if (!RegExp(r'^([01]\d|2[0-3]):[0-5]\d$').hasMatch(startTime.text) ||
        !RegExp(r'^([01]\d|2[0-3]):[0-5]\d$').hasMatch(endTime.text) ||
        startTime.text.compareTo(endTime.text) >= 0) {
      notify(c, t(c, 'Invalid shift times'));
      return;
    }
    await widget.session.api.json(
      widget.project == null ? 'projects' : 'projects/${widget.project!['id']}',
      method: widget.project == null ? 'POST' : 'PATCH',
      body: {
        'name': name.text.trim(),
        'code': code.text.trim(),
        'region': region.text.trim(),
        'address': address.text.trim(),
        'description': description.text.trim(),
        'latitude': lat,
        'longitude': lon,
        'radius': r,
        'start_time': startTime.text.trim(),
        'end_time': endTime.text.trim(),
        'active': active,
      },
    );
    widget.reload();
    if (c.mounted) Navigator.pop(c);
  }

  @override
  Widget build(BuildContext c) => Scaffold(
    appBar: pageHeader(
      c,
      widget.project == null ? 'Add project' : 'Edit',
      actions: [Submit(label: 'Save', action: save)],
    ),
    body: Pane(
      children: [
        Form(
          key: form,
          child: Panel(
            children: [
              field(c, name, 'Name'),
              field(c, code, 'Code'),
              field(c, region, 'Region'),
              scheduleTimeField('Start time', startTime),
              scheduleTimeField('End time', endTime),
              TextFormField(
                controller: address,
                decoration: InputDecoration(
                  labelText: t(c, 'Address'),
                  suffixIcon: IconButton(
                    tooltip: t(c, 'Search'),
                    onPressed: searching ? null : search,
                    icon: const Icon(Icons.search),
                  ),
                ),
                onFieldSubmitted: (_) => search(),
              ),
              for (final result in matches)
                ListTile(
                  leading: const Icon(Icons.place_outlined),
                  title: Text(result['display_name']),
                  onTap: () => locate(
                    double.parse(result['lat']),
                    double.parse(result['lon']),
                    title: result['display_name'],
                  ),
                ),
              const SizedBox(height: 10),
              Text(t(c, 'Tap map to set location')),
              SizedBox(
                height: 245,
                child: ZoneMap(
                  key: ValueKey(camera),
                  site: {
                    'latitude': double.tryParse(latitude.text) ?? 24.7136,
                    'longitude': double.tryParse(longitude.text) ?? 46.6753,
                    'radius': int.parse(radius.text),
                  },
                  onPick: (lat, lon) => locate(lat, lon),
                ),
              ),
              Text(
                '${t(c, 'Diameter')} · ${2 * int.parse(radius.text)} ${t(c, 'm')}',
              ),
              Slider(
                min: 0,
                max: 5,
                value:
                    (math.log(int.parse(radius.text).clamp(1, 100000)) /
                            math.ln10)
                        .clamp(0.0, 5.0),
                onChanged: (v) => setState(
                  () => radius.text = math.pow(10, v).round().toString(),
                ),
              ),
              Text(
                latitude.text.isEmpty
                    ? t(c, 'Select location')
                    : '${latitude.text}, ${longitude.text}',
                textDirection: TextDirection.ltr,
              ),
              field(c, description, 'Description', required: false, lines: 3),
              GlassSwitchTile(
                value: active,
                title: t(c, 'Active'),
                onChanged: (x) => setState(() => active = x),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _SwapIconPainter extends CustomPainter {
  _SwapIconPainter(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final s = size.width / 24;
    canvas.drawPath(
      Path()
        ..moveTo(4 * s, 8 * s)
        ..lineTo(18 * s, 8 * s)
        ..moveTo(15 * s, 4 * s)
        ..lineTo(19 * s, 8 * s)
        ..lineTo(15 * s, 12 * s)
        ..moveTo(20 * s, 16 * s)
        ..lineTo(6 * s, 16 * s)
        ..moveTo(9 * s, 12 * s)
        ..lineTo(5 * s, 16 * s)
        ..lineTo(9 * s, 20 * s),
      paint,
    );
  }

  @override
  bool shouldRepaint(_SwapIconPainter old) => old.color != color;
}

class DeviceDirectory extends StatefulWidget implements OwnPageHeader {
  const DeviceDirectory({super.key, required this.session});
  final Session session;
  @override
  State<DeviceDirectory> createState() => _DeviceDirectoryState();
}

class _DeviceDirectoryState extends State<DeviceDirectory> {
  final search = TextEditingController();
  String query = '';
  bool busy = false;

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Future<void> act(Json row, String action) async {
    if (busy) return;
    final reason = await reviewReason(
      context,
      action == 'revoke' ? 'Revoke session' : 'Replace device',
    );
    if (reason == null || !mounted) return;
    setState(() => busy = true);
    try {
      await widget.session.api.json(
        'employees/${row['id']}/$action',
        method: 'POST',
        body: {'reason': reason},
      );
      if (mounted) notify(context, t(context, 'Updated'), error: false);
    } catch (e) {
      if (mounted) notify(context, issue(context, e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext c) {
    final dark = Theme.of(c).brightness == Brightness.dark;
    final border = dark ? Theme.of(c).dividerColor : const Color(0xffeaecf0);
    final muted = dark
        ? Theme.of(c).colorScheme.onSurfaceVariant
        : const Color(0xff667085);
    final iconColor = dark
        ? Theme.of(c).colorScheme.onSurfaceVariant
        : const Color(0xff475467);
    Widget actionButton(
      String tooltip,
      Widget icon,
      VoidCallback onPressed, {
      double width = 40,
    }) => SizedBox(
      width: width,
      height: 44,
      child: IconButton(
        tooltip: t(c, tooltip),
        padding: EdgeInsets.zero,
        iconSize: 20,
        color: iconColor,
        icon: icon,
        onPressed: onPressed,
      ),
    );
    return Scaffold(
      appBar: pageHeader(c, 'Devices and sessions'),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: SizedBox(
              height: 46,
              child: TextField(
                controller: search,
                onChanged: (value) =>
                    setState(() => query = value.trim().toLowerCase()),
                style: const TextStyle(fontSize: 14),
                decoration: InputDecoration(
                  hintText: t(c, 'Search by name or mobile number'),
                  prefixIcon: Icon(Icons.search, size: 20, color: muted),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: border),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: border),
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: RemoteList(
              api: widget.session.api,
              path: 'employees',
              loadAllPages: true,
              loadingPlaceholder: const Skeleton(rows: 4),
              query: const {'role': 'employee'},
              listPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              emptyTitle: 'No results',
              matches: (row) =>
                  query.isEmpty ||
                  '${row['name']} ${row['phone'] ?? ''}'
                      .toLowerCase()
                      .contains(query),
              builder: (ctx, row, _) => Container(
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: border)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsetsDirectional.only(end: 6),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${row['name']}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            Text(
                              '${row['phone'] ?? ''}',
                              textDirection: TextDirection.ltr,
                              style: TextStyle(fontSize: 12, color: muted),
                            ),
                          ],
                        ),
                      ),
                    ),
                    actionButton(
                      'Devices and sessions',
                      const Icon(Icons.devices_outlined),
                      () => showPage(
                        c,
                        'Devices and sessions',
                        Devices(
                          session: widget.session,
                          employee: row['id'],
                          name: row['name'],
                        ),
                      ),
                      width: 46,
                    ),
                    actionButton(
                      'Revoke session',
                      const Icon(Icons.logout),
                      () => act(row, 'revoke'),
                    ),
                    actionButton(
                      'Replace device',
                      CustomPaint(size: const Size(20, 20), painter: _SwapIconPainter(iconColor)),
                      () => act(row, 'unbind'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class PolicyEditor extends StatefulWidget implements OwnPageHeader {
  const PolicyEditor({super.key, required this.session});
  final Session session;
  @override
  State<PolicyEditor> createState() => _PolicyEditorState();
}

class _PolicyEditorState extends State<PolicyEditor> {
  Json? policy;
  Object? error;
  final reason = TextEditingController();
  @override
  void initState() {
    super.initState();
    final cached = widget.session.api.cached('policy');
    if (cached is Json) {
      policy = Map.of(cached);
    } else {
      load();
    }
  }

  @override
  void dispose() {
    reason.dispose();
    super.dispose();
  }

  Future<void> load({bool force = false}) async {
    try {
      final api = widget.session.api;
      if (!force) await api.restoreCache('policy');
      final p = force
          ? await api.refresh('policy')
          : api.cached('policy') ?? await api.json('policy');
      if (mounted)
        setState(() {
          policy = Map<String, dynamic>.from(p);
          error = null;
        });
    } catch (e) {
      if (mounted) setState(() => error = e);
    }
  }

  @override
  Widget build(BuildContext c) {
    if (policy == null)
      return Scaffold(
        appBar: pageHeader(c, 'Settings'),
        body: error == null
            ? const SizedBox.shrink()
            : Hint(error!, retry: load),
      );
    final p = policy!;
    return Scaffold(
      appBar: pageHeader(
        c,
        'Settings',
        actions: [
          Submit(
            label: 'Save',
            action: () async {
              final saved = await widget.session.api.json(
                'policy',
                method: 'PATCH',
                body: {...p, 'reason': reason.text.trim()},
              );
              if (!c.mounted) return;
              setState(() => policy = Map<String, dynamic>.from(saved));
              reason.clear();
              notify(c, t(c, 'Updated'), error: false);
            },
          ),
        ],
      ),
      body: Pane(
        onRefresh: () => load(force: true),
        children: [
          Form(
            child: Panel(
              children: [
                for (final item in [
                  ('late_enabled', 'Enable lateness'),
                  ('grace_enabled', 'Enable grace period'),
                  ('warnings', 'Warnings'),
                  ('deductions', 'Deductions'),
                ])
                  GlassSwitchTile(
                    value: p[item.$1] as bool,
                    title: t(c, item.$2),
                    onChanged: (x) => setState(() => p[item.$1] = x),
                  ),
                TextFormField(
                  initialValue: '${p['grace_minutes']}',
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: t(c, 'Grace period (minutes)'),
                  ),
                  onChanged: (x) => p['grace_minutes'] =
                      int.tryParse(x) ?? p['grace_minutes'],
                ),
                TextFormField(
                  initialValue: '${p['max_accuracy']}',
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: t(c, 'GPS accuracy (m)'),
                  ),
                  onChanged: (x) =>
                      p['max_accuracy'] = int.tryParse(x) ?? p['max_accuracy'],
                ),
                DropdownButtonFormField<String>(
                  initialValue: p['overtime'] as String,
                  decoration: InputDecoration(labelText: t(c, 'Overtime')),
                  items: const ['record', 'automatic', 'approval']
                      .map(
                        (x) =>
                            DropdownMenuItem<String>(value: x, child: Text(x)),
                      )
                      .toList(),
                  onChanged: (x) => p['overtime'] = x,
                ),
                field(c, reason, 'Reason'),
              ],
            ),
          ),
          _BotSettingsCard(session: widget.session),
        ],
      ),
    );
  }
}

/// Beyond Bot settings (dialect + voice), saved on the server for this
/// admin account and applied to text replies and Gemini voice.
class _BotSettingsCard extends StatefulWidget {
  const _BotSettingsCard({required this.session});
  final Session session;
  @override
  State<_BotSettingsCard> createState() => _BotSettingsCardState();
}

class _BotSettingsCardState extends State<_BotSettingsCard> {
  String _dialect = 'egyptian';
  String _voice = 'female';
  // Apply first, sync later: the tab flips in the same frame and the
  // local choice is authoritative; the server copy catches up quietly.
  static const _store = FlutterSecureStorage();
  bool _pending = false;
  bool _syncing = false;
  Timer? _retry;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _retry?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final dialect = await _store.read(key: 'bot_dialect');
      final voice = await _store.read(key: 'bot_voice');
      _pending = await _store.read(key: 'bot_settings_pending') == '1';
      if (mounted &&
          (dialect == 'egyptian' || dialect == 'saudi' || dialect == 'fusha')) {
        setState(() => _dialect = dialect!);
      }
      if (mounted && (voice == 'male' || voice == 'female')) {
        setState(() => _voice = voice!);
      }
    } catch (_) {}
    if (_pending) {
      unawaited(_sync());
      return;
    }
    try {
      final data = await widget.session.api.json(
        'beyond-bot',
        method: 'POST',
        body: {'kind': 'settings'},
      );
      final settings = data is Map ? data['settings'] : null;
      if (mounted && settings is Map && !_pending) {
        setState(() {
          _dialect = settings['dialect']?.toString() ?? _dialect;
          _voice = settings['voice']?.toString() ?? _voice;
        });
      }
    } catch (_) {}
  }

  void _applyLocally() {
    _pending = true;
    unawaited(() async {
      try {
        await _store.write(key: 'bot_dialect', value: _dialect);
        await _store.write(key: 'bot_voice', value: _voice);
        await _store.write(key: 'bot_settings_pending', value: '1');
      } catch (_) {}
    }());
    unawaited(_sync());
  }

  Future<void> _sync() async {
    if (_syncing || !_pending) return;
    _syncing = true;
    final dialect = _dialect;
    final voice = _voice;
    try {
      await widget.session.api.json(
        'beyond-bot',
        method: 'POST',
        body: {'kind': 'save_settings', 'dialect': dialect, 'voice': voice},
      );
      if (_dialect == dialect && _voice == voice) {
        _pending = false;
        try {
          await _store.write(key: 'bot_settings_pending', value: '0');
        } catch (_) {}
      }
    } catch (_) {
      _retry?.cancel();
      _retry = Timer(const Duration(seconds: 30), () => unawaited(_sync()));
    } finally {
      _syncing = false;
      if (_pending && _retry?.isActive != true) unawaited(_sync());
    }
  }

  Widget _choices(
    List<(String, String)> options,
    String value,
    ValueChanged<String> onPick,
  ) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final option in options)
          ChoiceChip(
            label: Text(
              t(context, option.$2),
              style: TextStyle(
                fontSize: 14,
                color: value == option.$1 ? Colors.white : null,
              ),
            ),
            selected: value == option.$1,
            selectedColor: const Color(0xff0759ea),
            checkmarkColor: Colors.white,
            side: BorderSide(
              color: value == option.$1
                  ? const Color(0xff0759ea)
                  : Theme.of(context).colorScheme.outlineVariant,
            ),
            onSelected: (_) {
              setState(() => onPick(option.$1));
              _applyLocally();
            },
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext c) {
    return Panel(
      children: [
        Text(
          t(c, 'Smart assistant'),
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 14),
        Text(t(c, 'Assistant dialect'), style: const TextStyle(fontSize: 14)),
        const SizedBox(height: 8),
        _choices(
          const [
            ('egyptian', 'Egyptian'),
            ('saudi', 'Saudi'),
            ('fusha', 'Fusha'),
          ],
          _dialect,
          (value) => _dialect = value,
        ),
        const SizedBox(height: 16),
        Text(t(c, 'Assistant voice'), style: const TextStyle(fontSize: 14)),
        const SizedBox(height: 8),
        _choices(
          const [('male', 'Male voice'), ('female', 'Female voice')],
          _voice,
          (value) => _voice = value,
        ),
        const SizedBox(height: 12),
        Text(
          t(
            c,
            'Assistant settings apply to new replies and to listening to any older reply in the current voice.',
          ),
          style: TextStyle(
            fontSize: 12.5,
            height: 1.5,
            color: Theme.of(c).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}
