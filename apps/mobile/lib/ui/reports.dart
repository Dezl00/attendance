import 'dart:async';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:native_glass_navbar/native_glass_navbar.dart';
import 'package:pdfx/pdfx.dart';
import 'package:share_plus/share_plus.dart';
import '../data/api.dart';
import '../data/session.dart';
import '../i18n.dart';
import 'common.dart';
import 'interactive_page_route.dart';

const _reportKinds = [
  'attendance',
  'employee',
  'employee_type',
  'project',
  'region',
  'missing_checkout',
  'corrections',
  'anomalies',
  'late_history',
  'hours',
  'matrix',
];
const _statuslessKinds = {'missing_checkout', 'corrections', 'anomalies', 'late_history'};

class Reports extends StatefulWidget implements OwnPageHeader {
  const Reports({super.key, required this.session});
  final Session session;
  @override
  State<Reports> createState() => _ReportsState();
}

class _ReportsState extends State<Reports> {
  String period = 'monthly';
  final Set<String> contentTypes = {};
  final Set<String> employeeTypes = {};
  final Set<String> projectIds = {};
  final Map<String, String> selectedEmployees = {};
  String status = '';
  String lateOnly = '';
  late DateTime from;
  late DateTime to;
  List<Json> reports = [];
  List<String> reportTitles = [];
  Object? error;
  bool loading = false;
  bool printing = false;
  // Real staged progress: request sent 10%, response headers (server
  // finished generating) 40%, then downloaded bytes 40%->100%.
  // The displayed number animates up to the real stage target and
  // never past it, so it rises through the numbers without faking.
  double printProgress = 0;
  double _printShown = 0;
  Timer? _printTimer;
  int page = 1;
  int requestId = 0;
  @override
  void initState() {
    super.initState();
    final today = DateUtils.dateOnly(riyadh());
    from = DateTime(today.year, today.month, 1);
    to = today;
    preview();
  }

  @override
  void dispose() {
    _printTimer?.cancel();
    super.dispose();
  }

  void _setPrintTarget(double value) {
    final target = value.clamp(0.0, 1.0);
    if (target <= printProgress) return;
    printProgress = target;
    _printTimer ??= Timer.periodic(const Duration(milliseconds: 40), (_) {
      if (!mounted) return;
      if (_printShown >= printProgress) {
        if (printProgress >= 1) {
          _printTimer?.cancel();
          _printTimer = null;
        }
        return;
      }
      final step = (printProgress - _printShown) * 0.22;
      setState(() => _printShown =
          (_printShown + (step < 0.004 ? 0.004 : step))
              .clamp(0.0, printProgress));
    });
  }

  List<String> get _effectiveTypes => !widget.session.admin ||
          contentTypes.isEmpty
      ? const ['attendance']
      : [for (final kind in _reportKinds) if (contentTypes.contains(kind)) kind];
  bool get _allStatusless =>
      _effectiveTypes.every(_statuslessKinds.contains);
  Map<String, String> _queryFor(String type, String? employeeType,
          {String? format, int? target}) =>
      {
        if (widget.session.admin && selectedEmployees.isNotEmpty)
          'employee': selectedEmployees.keys.join(','),
        if (widget.session.admin && employeeType != null)
          'employee_type': employeeType,
        if (widget.session.admin && projectIds.isNotEmpty)
          'project': projectIds.join(','),
        if (status.isNotEmpty && !_statuslessKinds.contains(type))
          'status': status,
        if (status == 'present' &&
            lateOnly.isNotEmpty &&
            !_statuslessKinds.contains(type))
          'late_only': lateOnly,
        'type': type,
        'from': dayKey(from),
        'to': dayKey(to),
        'locale': widget.session.locale,
        'layout': 'mobile',
        if (format != null) 'format': format,
        if (target != null) 'page': '$target',
      };
  List<Map<String, String>> _queries({String? format, int? target}) => [
        for (final type in _effectiveTypes)
          for (final employeeType in !widget.session.admin ||
                  employeeTypes.isEmpty
              ? const <String?>[null]
              : employeeTypes.cast<String?>())
            _queryFor(type, employeeType, format: format, target: target),
      ];
  Future<void> changePeriod(String value) async {
    var end = DateUtils.dateOnly(riyadh());
    if (value == 'custom' && period != 'custom') {
      setState(() => period = value);
      await chooseCustomDate(start: true);
      return;
    }
    setState(() {
      period = value;
      if (value == 'daily') {
        from = end;
        to = end;
      } else if (value == 'weekly') {
        from = end.subtract(const Duration(days: 6));
        to = end;
      } else if (value == 'monthly') {
        from = DateTime(end.year, end.month, 1);
        to = end;
      }
    });
    await preview();
  }

  Future<void> chooseMonth() async {
    final today = DateUtils.dateOnly(riyadh());
    final selected = await showMonthYearPicker(context,
      initial: from, first: DateTime(2020), last: today);
    if (selected == null || !mounted) return;
    final last = DateTime(selected.year, selected.month + 1, 0);
    setState(() {
      period = 'monthly';
      from = DateTime(selected.year, selected.month, 1);
      to = last.isAfter(today) ? today : last;
    });
    await preview();
  }

  Future<void> chooseCustomDate({required bool start}) async {
    final today = DateUtils.dateOnly(riyadh());
    final selected = await showLatinDatePicker(context,
      initialDate: start ? from : to,
      firstDate: start ? DateTime(2020) : from,
      lastDate: today);
    if (selected == null || !mounted) return;
    setState(() {
      period = 'custom';
      if (start) {
        from = selected;
        if (to.isBefore(from)) to = from;
      } else {
        to = selected;
      }
    });
    await preview();
  }


  Future<void> choosePeriod() async {
    var draft = period;
    final applied = await showModalBottomSheet<String>(
      context: context, isScrollControlled: true, useSafeArea: true, showDragHandle: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 24),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(t(context, 'Report period'), style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 14),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final value in const ['daily', 'weekly', 'monthly', 'custom'])
                ChoiceChip(
                  label: Text(t(context, value)),
                  selected: draft == value,
                  selectedColor: const Color(0xff0759ea),
                  labelStyle: TextStyle(color: draft == value ? Colors.white : null),
                  onSelected: (_) => setSheetState(() => draft = value),
                ),
            ]),
            const SizedBox(height: 22),
            Row(children: [
              Expanded(child: FilledButton.tonal(
                onPressed: () => setSheetState(() => draft = 'monthly'),
                style: resetButtonStyle(context, height: 50, radius: 999),
                child: Text(t(context, 'Reset')),
              )),
              const SizedBox(width: 10),
              Expanded(child: FilledButton(
                onPressed: () => Navigator.pop(sheetContext, draft),
                style: FilledButton.styleFrom(backgroundColor: const Color(0xff0759ea), foregroundColor: Colors.white,
                    elevation: 0, minimumSize: const Size(0, 50),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999))),
                child: Text(t(context, 'Apply')),
              )),
            ]),
          ]),
        ),
      ),
    );
    if (applied != null && mounted) await changePeriod(applied);
  }

  Future<void> _pickContent() async {
    final picked = await showFilterSheet<String>(context,
        title: 'Content',
        options: [for (final kind in _reportKinds) (kind, t(context, kind))],
        selected: contentTypes,
        multiple: true);
    if (picked == null || !mounted) return;
    setState(() {
      contentTypes
        ..clear()
        ..addAll(picked.length >= _reportKinds.length ? const <String>{} : picked);
      if (_allStatusless) {
        status = '';
        lateOnly = '';
      }
    });
    await preview();
  }

  Future<void> _pickCategory() async {
    const categories = ['worker', 'supervisor', 'engineer', 'administrative'];
    final picked = await showFilterSheet<String>(context,
        title: 'Category',
        options: [for (final v in categories) (v, t(context, v))],
        selected: employeeTypes,
        multiple: true);
    if (picked == null || !mounted) return;
    setState(() {
      employeeTypes
        ..clear()
        ..addAll(picked.length >= categories.length ? const <String>{} : picked);
    });
    await preview();
  }

  Future<void> _pickProjects() async {
    final projects = [
      for (final row in widget.session.projects)
        if (row['id'] != null) row
    ];
    final picked = await showFilterSheet<String>(context,
        title: 'Project',
        options: [
          for (final row in projects)
            ('${row['id']}', row['name']?.toString() ?? '')
        ],
        selected: projectIds,
        multiple: true);
    if (picked == null || !mounted) return;
    setState(() {
      projectIds
        ..clear()
        ..addAll(picked.length >= projects.length && projects.isNotEmpty
            ? const <String>{}
            : picked);
    });
    await preview();
  }

  Future<void> _pickEmployees() async {
    final picked = await showModalBottomSheet<Map<String, String>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (context) => _EmployeeMultiSheet(
          api: widget.session.api, initial: selectedEmployees),
    );
    if (picked == null || !mounted) return;
    setState(() {
      selectedEmployees
        ..clear()
        ..addAll(picked);
    });
    await preview();
  }

  String get _statusValue => status == 'present' && lateOnly == 'true'
      ? 'late'
      : status == 'present' && lateOnly == 'false'
          ? 'ontime'
          : status;

  Future<void> _pickStatus() async {
    final picked = await showFilterSheet<String>(context,
        title: 'Attendance and absence',
        options: [
          ('', t(context, 'All')),
          ('present', t(context, 'Present')),
          ('absent', t(context, 'Absent')),
          ('late', t(context, 'Late only')),
          ('ontime', t(context, 'On time')),
        ],
        selected: {_statusValue});
    if (picked == null || !mounted) return;
    final value = picked.isEmpty ? '' : picked.first;
    setState(() {
      if (value == 'late') {
        status = 'present';
        lateOnly = 'true';
      } else if (value == 'ontime') {
        status = 'present';
        lateOnly = 'false';
      } else {
        status = value;
        lateOnly = '';
      }
    });
    await preview();
  }

  Widget _filterTabs(BuildContext context) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          if (!_allStatusless) ...[
            FilterTabButton(
              label: t(context, 'Attendance and absence'),
              active: status.isNotEmpty,
              onTap: _pickStatus,
            ),
            const SizedBox(width: 8),
          ],
          FilterTabButton(
            label: t(context, 'Duration'),
            active: period != 'monthly',
            onTap: choosePeriod,
          ),
          if (widget.session.admin) ...[
            const SizedBox(width: 8),
            FilterTabButton(
              label: t(context, 'Content'),
              active: contentTypes.isNotEmpty,
              count: contentTypes.length,
              onTap: _pickContent,
            ),
            const SizedBox(width: 8),
            FilterTabButton(
              label: t(context, 'Category'),
              active: employeeTypes.isNotEmpty,
              count: employeeTypes.length,
              onTap: _pickCategory,
            ),
            const SizedBox(width: 8),
            FilterTabButton(
              label: t(context, 'Project'),
              active: projectIds.isNotEmpty,
              count: projectIds.length,
              onTap: _pickProjects,
            ),
            const SizedBox(width: 8),
            FilterTabButton(
              label: t(context, 'Report employees'),
              active: selectedEmployees.isNotEmpty,
              count: selectedEmployees.length,
              onTap: _pickEmployees,
            ),
          ],
        ]),
      );

  Future<void> preview({int target = 1}) async {
    final id = ++requestId;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final sections = <Json>[];
      final titles = <String>[];
      for (final type in _effectiveTypes) {
        final datas = await Future.wait([
          for (final employeeType in !widget.session.admin ||
                  employeeTypes.isEmpty
              ? const <String?>[null]
              : employeeTypes.cast<String?>())
            widget.session.api.json('reports',
                query: _queryFor(type, employeeType, target: target)),
        ]);
        final rows = <dynamic>[];
        var total = 0;
        var overtime = 0;
        for (final data in datas) {
          final json = data as Json;
          rows.addAll(json['rows'] as List);
          total += (json['total'] as num).toInt();
          overtime +=
              ((json['stats'] as Json?)?['extra'] as num?)?.toInt() ?? 0;
        }
        final first = datas.first as Json;
        sections.add({
          ...first,
          'rows': rows,
          'total': total,
          'overtime_total_minutes': overtime,
        });
        titles.add(type);
      }
      if (mounted && id == requestId)
        setState(() {
          reports = sections;
          reportTitles = titles;
          page = target;
          error = null;
        });
    } catch (e) {
      if (mounted && id == requestId && reports.isEmpty)
        setState(() => error = e);
    } finally {
      if (mounted && id == requestId) setState(() => loading = false);
    }
  }

  Future<void> printReport() async {
    if (printing) return;
    final queries = _queries(format: 'pdf');
    setState(() {
      printing = true;
      printProgress = 0;
      _printShown = 0;
    });
    // Real staged progress per file: 10% request sent, 40% when the
    // response headers arrive (server finished generating), then
    // 40%->100% by downloaded bytes received/total. 100% is held
    // briefly before the preview opens so completion is seen.
    try {
      final files = <XFile>[];
      final names = <String>[];
      for (var i = 0; i < queries.length; i++) {
        _setPrintTarget((i + 0.1) / queries.length);
        final bytes = await widget.session.api.requestWithProgress('reports',
            query: queries[i],
            onStage: () => _setPrintTarget((i + 0.4) / queries.length),
            onProgress: (received, total) {
          if (total > 0)
            _setPrintTarget((i +
                    0.4 +
                    0.6 * (received / total).clamp(0.0, 1.0)) /
                queries.length);
        });
        _setPrintTarget((i + 1) / queries.length);
        if (queries.length == 1) {
          while (mounted && _printShown < 0.999) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
          }
          await Future<void>.delayed(const Duration(milliseconds: 400));
          if (!mounted) return;
          await Navigator.of(context).push(InteractivePageRoute(
            builder: (_) => _PdfPreview(
                bytes: Uint8List.fromList(bytes),
                name: 'Beyond-Attendance-${dayKey(from)}.pdf'),
          ));
          return;
        }
        files.add(XFile.fromData(bytes, mimeType: 'application/pdf'));
        names.add(
            'Beyond-Attendance-${queries[i]['type']}-${dayKey(from)}-${i + 1}.pdf');
      }
      while (mounted && _printShown < 0.999) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      await Future<void>.delayed(const Duration(milliseconds: 400));
      if (!mounted) return;
      final box = context.findRenderObject() as RenderBox?;
      await SharePlus.instance.share(ShareParams(
        files: files,
        fileNameOverrides: names,
        title: 'Beyond Attendance',
        sharePositionOrigin:
            box == null ? null : box.localToGlobal(Offset.zero) & box.size,
      ));
    } catch (e) {
      if (mounted) notify(context, issue(context, e));
    } finally {
      _printTimer?.cancel();
      _printTimer = null;
      if (mounted)
        setState(() {
          printing = false;
          printProgress = 0;
          _printShown = 0;
        });
    }
  }

  Widget _dateButton(
    BuildContext context, {
    required String label,
    required DateTime value,
    required VoidCallback onPressed,
  }) => Expanded(
    child: OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      child: Row(
        children: [
          const Icon(Icons.calendar_month_outlined, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(t(context, label), style: Theme.of(context).textTheme.labelSmall),
                Text(latinDigits(dayKey(value)), textDirection: TextDirection.ltr),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  // Date controls only; the filter tabs live in the sticky row and
  // the old framed container is gone (Mohamed: delete the frame).
  Widget _dateControls(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (period == 'monthly')
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: chooseMonth,
            icon: const Icon(Icons.calendar_month_outlined),
            label: Text(
              t(context, 'Month') + ': ' +
                  latinDigits(MaterialLocalizations.of(context).formatMonthYear(from)),
            ),
          ),
        ),
      if (period == 'custom')
        Row(
          children: [
            _dateButton(context, label: 'From', value: from,
              onPressed: () => chooseCustomDate(start: true)),
            const SizedBox(width: 9),
            _dateButton(context, label: 'To', value: to,
              onPressed: () => chooseCustomDate(start: false)),
          ],
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final hasRows =
        reports.any((report) => (report['rows'] as List).isNotEmpty);
    final hasMore = reports.any(
        (report) => page * 80 < (report['total'] as num).toInt());
    return Scaffold(
      appBar: pageHeader(
        context,
        'Reports',
        actions: [
          TextButton(
            onPressed: printing ? null : printReport,
            style: TextButton.styleFrom(
              foregroundColor: Colors.white,
              // Fixed white shape while the preview loads or the PDF
              // generates; never the faded disabled look.
              disabledForegroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 12),
            ),
            child: printing
                ? Row(mainAxisSize: MainAxisSize.min, children: [
                    SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        value: _printShown,
                        strokeWidth: 2,
                        color: Colors.white,
                        backgroundColor: Colors.white38,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      latinDigits('${(_printShown * 100).round()}%'),
                      style: const TextStyle(
                          color: Colors.white, fontSize: 14),
                    ),
                  ])
                : Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.print_outlined, size: 19),
                    const SizedBox(width: 6),
                    Text(t(context, 'Print'),
                        style: const TextStyle(
                            color: Colors.white, fontSize: 14)),
                  ]),
          ),
        ],
      ),
      body: Column(
        children: [
          // Sticky filter row: stays while results scroll under it.
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: _filterTabs(context),
          ),
          Expanded(
            child: Pane(
        emptyTitle: reports.isNotEmpty && !hasRows
            ? t(context, 'No report records')
            : null,
        children: [
          _dateControls(context),
          const SizedBox(height: 16),
          if (error != null) Hint(error!, retry: preview),
          if (loading && reports.isEmpty)
            const SizedBox(height: 260, child: Skeleton(rows: 2)),
          for (var section = 0; section < reports.length; section++) ...[
            if (reports.length > 1) ...[
              Text(t(context, reportTitles[section]),
                  style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
            ],
            if ((reports[section]['rows'] as List).isNotEmpty)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  dataRowMinHeight: 40,
                  dataRowMaxHeight: 44,
                  headingRowHeight: 44,
                  columnSpacing: 18,
                  columns: [
                    for (var i = 0;
                        i < reports[section]['columns'].length;
                        i++)
                      if (_visibleColumn(reports[section], i))
                        DataColumn(
                            label: Text(reports[section]['columns'][i])),
                  ],
                  rows: [
                    for (final row in reports[section]['rows'] as List)
                      DataRow(
                        cells: [
                          for (var i = 0;
                              i < reports[section]['columns'].length;
                              i++)
                            if (_visibleColumn(reports[section], i))
                              DataCell(_cell(reports[section], i, row[i],
                                  row.isNotEmpty &&
                                      const {'الإجمالي', 'Total'}
                                          .contains(row.first))),
                        ],
                      ),
                  ],
                ),
              ),
            if (const {'hours', 'attendance'}
                    .contains(reportTitles[section]) &&
                (reports[section]['rows'] as List).isNotEmpty) ...[
              const SizedBox(height: 10),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  '${t(context, 'Total recorded overtime')}: '
                  '${latinDigits(_overtimeText(reports[section]['overtime_total_minutes']))}',
                  style: Theme.of(context)
                      .textTheme
                      .titleSmall
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
            ],
            if (reports.length > 1) const SizedBox(height: 20),
          ],
          if (hasRows)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                TextButton(
                  onPressed: page > 1 && !loading
                      ? () => preview(target: page - 1)
                      : null,
                  child: Text(t(context, 'Previous')),
                ),
                Text(latinDigits('$page')),
                TextButton(
                  onPressed: hasMore && !loading
                      ? () => preview(target: page + 1)
                      : null,
                  child: Text(t(context, 'Next')),
                ),
              ],
            ),
          if (hasRows) const SizedBox(height: 90),
        ],
            ),
          ),
        ],
      ),
    );
  }

  String _overtimeText(Object? minutes) {
    final total = (minutes as num?)?.toInt() ?? 0;
    final hours = total ~/ 60;
    final rest = (total % 60).toString().padLeft(2, '0');
    return '$hours:$rest';
  }

  bool _visibleColumn(Json report, int i) {
    final keys = report['keys'] as List?;
    final key = keys != null && i < keys.length ? '${keys[i]}' : '';
    if (const {'outside', 'source', 'approved_ot', 'assignment'}.contains(key)) return false;
    if (!widget.session.admin && _isEmployeeNameColumn(report['columns'][i].toString())) return false;
    return true;
  }

  Widget _cell(Json report, int i, Object? value, [bool totalRow = false]) {
    final keys = report['keys'] as List?;
    final key = keys != null && i < keys.length ? '${keys[i]}' : '';
    final text = latinDigits(value?.toString() ?? '—');
    if (key != 'status')
      return Text(text,
          style: totalRow
              ? const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)
              : null);
    final dark = Theme.of(context).brightness == Brightness.dark;
    // Brighter text variants in dark mode for readable contrast.
    final colors = switch (text) {
      'حاضر' || 'Present' => (const Color(0xffe4f3ec), dark ? const Color(0xff32d583) : const Color(0xff196c47)),
      'متأخر' || 'Late' => (const Color(0xfffbf0dc), dark ? const Color(0xfffdb022) : const Color(0xff985400)),
      'غائب' || 'Absent' => (const Color(0xfffbe7e6), dark ? const Color(0xfff97066) : const Color(0xffab302e)),
      'عطلة' || 'Off' || 'إجازة' || 'Leave' => (const Color(0xffe3ecfd), dark ? const Color(0xff84adff) : const Color(0xff0759ea)),
      _ => (const Color(0xffeef1f4), dark ? const Color(0xffd0d5dd) : const Color(0xff5b6672)),
    };
    return Container(
      width: 58,
      height: 24,
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(vertical: 3),
      decoration: BoxDecoration(color: dark ? colors.$2.withValues(alpha: .22) : colors.$1, borderRadius: BorderRadius.circular(999)),
      child: Text(text, maxLines: 1, style: TextStyle(color: colors.$2, fontSize: 11, fontWeight: FontWeight.w600)),
    );
  }

  bool _isEmployeeNameColumn(String value) => const {
    'Employee',
    'الموظف',
    'اسم الموظف',
    'Employee name',
  }.contains(value.trim());
}

class _EmployeeMultiSheet extends StatefulWidget {
  const _EmployeeMultiSheet({required this.api, required this.initial});
  final Api api;
  final Map<String, String> initial;
  @override
  State<_EmployeeMultiSheet> createState() => _EmployeeMultiSheetState();
}

class _EmployeeMultiSheetState extends State<_EmployeeMultiSheet> {
  late final Map<String, String> selected = {...widget.initial};
  String search = '';
  @override
  Widget build(BuildContext c) {
    final theme = Theme.of(c);
    final height = (MediaQuery.sizeOf(c).height * .85)
        .clamp(MediaQuery.sizeOf(c).height * .4, double.infinity)
        .toDouble();
    return SizedBox(
      height: height,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
            16, 10, 16, 16 + MediaQuery.viewInsetsOf(c).bottom),
        child: Column(children: [
          Container(
              width: 44,
              height: 5,
              decoration: BoxDecoration(
                  color: theme.colorScheme.outlineVariant,
                  borderRadius: BorderRadius.circular(999))),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(
                child: Text(t(c, 'Report employees'),
                    style: theme.textTheme.titleMedium)),
            IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: () => Navigator.pop(c),
                icon: const Icon(Icons.close_rounded)),
          ]),
          const SizedBox(height: 6),
          TextField(
            decoration: InputDecoration(
              hintText: t(c, 'Name or phone number'),
              prefixIcon: const Icon(Icons.search),
            ),
            onChanged: (v) => setState(() => search = v),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: PrimaryScrollController.none(
              child: RemoteList(
                api: widget.api,
                path: 'employees',
                query: const {'tracked': 'true'},
                loadAllPages: true,
                loadingPlaceholder: const Skeleton(rows: 3),
                matches: (row) => matchesEmployee(row, search),
                builder: (c, row, _) {
                  final id = '${row['id']}';
                  final checked = selected.containsKey(id);
                  return Material(
                    color: checked
                        ? theme.colorScheme.surfaceContainerHighest
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(12),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => setState(() {
                        if (checked) {
                          selected.remove(id);
                        } else {
                          selected[id] = row['name']?.toString() ?? '';
                        }
                      }),
                      child: SizedBox(
                        height: 52,
                        child: Row(children: [
                          const SizedBox(width: 12),
                          Icon(
                              checked
                                  ? Icons.check_box
                                  : Icons.check_box_outline_blank,
                              size: 20,
                              color: checked
                                  ? (theme.brightness == Brightness.dark
                                      ? const Color(0xff84adff)
                                      : const Color(0xff0759ea))
                                  : theme.colorScheme.onSurfaceVariant),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(row['name']?.toString() ?? '',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 14)),
                                if ((row['phone']?.toString() ?? '')
                                    .isNotEmpty)
                                  Text(latinDigits(row['phone'].toString()),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.bodySmall),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                        ]),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
                child: FilledButton.tonal(
              onPressed: () => setState(selected.clear),
              style: resetButtonStyle(c),
              child: Text(t(c, 'Reset')),
            )),
            const SizedBox(width: 8),
            Expanded(
                child: FilledButton(
              onPressed: () => Navigator.pop(c, selected),
              style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xff0759ea),
                  foregroundColor: Colors.white,
                  elevation: 0,
                  minimumSize: const Size(0, 48),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14))),
              child: Text(t(c, 'Apply')),
            )),
          ]),
        ]),
      ),
    );
  }
}

class PdfPreview extends _PdfPreview {
  const PdfPreview(
      {required Uint8List bytes, required String name})
      : super(bytes: bytes, name: name);
}

class _PdfPreview extends StatefulWidget {
  const _PdfPreview({required this.bytes, required this.name});
  final Uint8List bytes;
  final String name;
  @override
  State<_PdfPreview> createState() => _PdfPreviewState();
}

class _PdfPreviewState extends State<_PdfPreview> {
  late final PdfControllerPinch controller =
      PdfControllerPinch(document: PdfDocument.openData(widget.bytes));
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    return Scaffold(
      appBar: AppBar(
        elevation: 0,
        leading: Padding(
          padding: const EdgeInsets.all(6),
          child: GlassButton(
            symbol: 'xmark',
            semanticLabel: ar ? 'إغلاق' : 'Close',
            onPressed: () => Navigator.pop(context),
          ),
        ),
        title: Text(ar ? 'معاينة الطباعة' : 'Print preview'),
      ),
      body: PdfViewPinch(controller: controller),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
          child: Row(children: [
            Expanded(child: SizedBox(
              height: 52,
              child: GlassButton(
                symbol: 'arrow.down.to.line',
                title: ar ? 'حفظ' : 'Save',
                semanticLabel: ar ? 'حفظ' : 'Save',
                style: GlassButtonStyle.prominent,
                tintColor: const Color(0xff0759ea),
                foregroundColor: Colors.white,
                onPressed: () => FilePicker.saveFile(fileName: widget.name, bytes: widget.bytes),
              ),
            )),
            const SizedBox(width: 10),
            Expanded(child: SizedBox(
              height: 52,
              child: GlassButton(
                symbol: 'square.and.arrow.up',
                title: ar ? 'مشاركة' : 'Share',
                semanticLabel: ar ? 'مشاركة' : 'Share',
                onPressed: () => SharePlus.instance.share(ShareParams(
                  files: [XFile.fromData(widget.bytes, mimeType: 'application/pdf')],
                  fileNameOverrides: [widget.name],
                )),
              ),
            )),
          ]),
        ),
      ),
    );
  }
}
