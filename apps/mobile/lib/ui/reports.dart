import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:pdfx/pdfx.dart';
import 'package:share_plus/share_plus.dart';
import '../data/api.dart';
import '../data/session.dart';
import '../i18n.dart';
import 'common.dart';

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
  String type = 'attendance';
  String status = '';
  String lateOnly = '';
  String employeeType = '';
  String region = '';
  String project = '';
  Json? employee;
  late DateTime from;
  late DateTime to;
  Json? report;
  Object? error;
  bool loading = false;
  int page = 1;
  int requestId = 0;
  String? reportKey;
  @override
  void initState() {
    super.initState();
    final today = DateUtils.dateOnly(riyadh());
    from = DateTime(today.year, today.month, 1);
    to = today;
    preview();
  }

  Map<String, String> get filters => {
    if (widget.session.admin && employee != null) 'employee': employee!['id'],
    if (widget.session.admin && employeeType.isNotEmpty) 'employee_type': employeeType,
    if (widget.session.admin && region.trim().isNotEmpty) 'region': region.trim(),
    if (widget.session.admin && project.isNotEmpty) 'project': project,
    if (status.isNotEmpty) 'status': status,
    if (status == 'present' && lateOnly.isNotEmpty) 'late_only': lateOnly,
    'type': type,
    'from': dayKey(from),
    'to': dayKey(to),
    'locale': widget.session.locale,
    'layout': 'mobile',
  };
  String _key(Map<String, String> query) => Uri(queryParameters: query).query;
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

  Future<void> changeStatus(String value) async {
    setState(() {
      status = value;
      if (value != 'present') lateOnly = '';
    });
    await preview();
  }

  Future<void> changeLate(String value) async {
    setState(() => lateOnly = value);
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
                style: FilledButton.styleFrom(elevation: 0, minimumSize: const Size(0, 50),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999))),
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

  Future<void> openAdvancedFilters() async {
    final selected = await showModalBottomSheet<_ReportFilterSelection>(
      context: context, isScrollControlled: true, useSafeArea: true,
      showDragHandle: true, constraints: const BoxConstraints(maxWidth: 560),
      builder: (context) => FractionallySizedBox(
        heightFactor: .88,
        child: _ReportFiltersSheet(session: widget.session,
          initial: _ReportFilterSelection(type: type, employee: employee,
            employeeType: employeeType, project: project, region: region)),
      ),
    );
    if (selected == null || !mounted) return;
    setState(() {
      type = selected.type;
      if (_statuslessKinds.contains(type)) {
        status = '';
        lateOnly = '';
      }
      if (type == 'corrections') {
        project = '';
        region = '';
      }
      employee = selected.employee;
      employeeType = selected.employeeType;
      project = selected.project;
      region = selected.region;
    });
    await preview();
  }

  Future<void> preview({int target = 1}) async {
    final id = ++requestId;
    final query = {...filters, 'page': '$target'};
    final key = _key(query);
    var cached = widget.session.api.cached('reports', query: query);
    setState(() {
      loading = true;
      error = null;
      if (cached is Json) {
        report = cached;
        reportKey = key;
        page = target;
      } else if (reportKey != key) {
        report = null;
        reportKey = key;
      }
    });
    try {
      if (cached == null) {
        await widget.session.api.restoreCache('reports', query: query);
        cached = widget.session.api.cached('reports', query: query);
        if (mounted && id == requestId && cached is Json)
          setState(() {
            report = cached;
            reportKey = key;
            page = target;
          });
      }
      final data =
          await (cached is Json &&
                      !widget.session.api.isFresh('reports', query: query)
                  ? widget.session.api.refresh('reports', query: query)
                  : widget.session.api.json('reports', query: query))
              as Json;
      if (mounted && id == requestId)
        setState(() {
          report = data;
          reportKey = key;
          page = target;
          error = null;
        });
    } catch (e) {
      if (mounted && id == requestId && cached == null)
        setState(() => error = e);
    } finally {
      if (mounted && id == requestId) setState(() => loading = false);
    }
  }

  Future<void> previewPdf() async {
    try {
      final bytes = await widget.session.api.request('reports', query: {...filters, 'format': 'pdf'});
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => _PdfPreview(bytes: Uint8List.fromList(bytes), name: 'Beyond-Attendance-${dayKey(from)}.pdf'),
      ));
    } catch (e) {
      if (mounted) notify(context, issue(context, e));
    }
  }

  Future<void> download(String format) async {
    final bytes = await widget.session.api.request(
      'reports',
      query: {...filters, 'format': format},
    );
    if (!mounted) return;
    final box = context.findRenderObject() as RenderBox?;
    await SharePlus.instance.share(
      ShareParams(
        files: [
          XFile.fromData(
            bytes,
            mimeType: format == 'pdf'
                ? 'application/pdf'
                : 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
          ),
        ],
        fileNameOverrides: ['Beyond-Attendance-${dayKey(from)}.$format'],
        title: 'Beyond Attendance',
        sharePositionOrigin: box == null
            ? null
            : box.localToGlobal(Offset.zero) & box.size,
      ),
    );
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

  Widget _filterTab(BuildContext context, String label, bool selected, VoidCallback onTap) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: selected ? const Color(0xff0759ea) : colors.surface,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Container(
          height: 40,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          decoration: BoxDecoration(
            border: Border.all(color: selected ? const Color(0xff0759ea) : colors.outlineVariant),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (selected) ...[
                const Icon(Icons.check, size: 16, color: Colors.white),
                const SizedBox(width: 3),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: selected ? Colors.white : colors.onSurface),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _primaryFilters(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surface,
      border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      borderRadius: BorderRadius.circular(22),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!_statuslessKinds.contains(type))
          Row(
            children: [
              for (final option in const [
                ('', 'All'),
                ('present', 'Present'),
                ('absent', 'Absent'),
              ]) ...[
                Expanded(
                  child: _filterTab(context, t(context, option.$2), status == option.$1, () => changeStatus(option.$1)),
                ),
                const SizedBox(width: 6),
              ],
              FilledButton.tonalIcon(
                onPressed: loading ? null : () => previewPdf(),
                icon: const Icon(Icons.print_outlined, size: 18),
                label: Text(Localizations.localeOf(context).languageCode == 'ar' ? 'طباعة' : 'Print'),
                style: FilledButton.styleFrom(elevation: 0,
                    backgroundColor: Theme.of(context).brightness == Brightness.dark ? Theme.of(context).colorScheme.surfaceContainerHighest : const Color(0xfff0f2f5),
                    foregroundColor: Theme.of(context).brightness == Brightness.dark ? Theme.of(context).colorScheme.onSurface : const Color(0xff344054),
                    minimumSize: const Size(0, 40),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
              ),
            ],
          ),
        if (status == 'present') ...[
          const SizedBox(height: 14),
          DropdownButtonFormField<String>(
            isExpanded: true,
            key: ValueKey(lateOnly),
            initialValue: lateOnly,
            decoration: InputDecoration(
              labelText: t(context, 'Late arrival'),
              border: const OutlineInputBorder(),
            ),
            items: [
              DropdownMenuItem(value: '', child: Text(t(context, 'All present'))),
              DropdownMenuItem(value: 'true', child: Text(t(context, 'Late only'))),
              DropdownMenuItem(value: 'false', child: Text(t(context, 'On time'))),
            ],
            onChanged: (value) {
              if (value != null) changeLate(value);
            },
          ),
        ],
        const SizedBox(height: 18),
        Row(
          children: [
            for (var i = 0; i < 4; i++) ...[
              if (i > 0) const SizedBox(width: 6),
              Expanded(
                child: _filterTab(
                  context,
                  t(context, const ['daily', 'weekly', 'monthly', 'custom'][i]),
                  period == const ['daily', 'weekly', 'monthly', 'custom'][i],
                  () => changePeriod(const ['daily', 'weekly', 'monthly', 'custom'][i]),
                ),
              ),
            ],
          ],
        ),
        if (period == 'monthly') ...[
          const SizedBox(height: 12),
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
        ],
        if (period == 'custom') ...[
          const SizedBox(height: 12),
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
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    return Scaffold(
      appBar: pageHeader(
        context,
        'Reports',
        actions: [
          if (widget.session.admin)
            IconButton(
              tooltip: t(context, 'Filters'),
              onPressed: openAdvancedFilters,
              icon: const Icon(Icons.tune_rounded),
            ),
          if (widget.session.admin)
            IconButton(
              tooltip: t(context, 'Export'),
              onPressed: loading
                  ? null
                  : () async {
                      try {
                        await download('pdf');
                      } catch (e) {
                        if (context.mounted) notify(context, issue(context, e));
                      }
                    },
              icon: const Icon(Icons.ios_share_rounded),
            ),
        ],
      ),
      body: Pane(
        emptyTitle: report != null && (report!['rows'] as List).isEmpty
            ? t(context, 'No report records')
            : null,
        children: [
          _primaryFilters(context),
          const SizedBox(height: 16),
          if (error != null) Hint(error!, retry: preview),
          if (loading && report == null)
            const SizedBox(height: 260, child: Skeleton(rows: 2)),
          if (report != null) ...[
            if ((report!['rows'] as List).isNotEmpty)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  dataRowMinHeight: 40,
                  dataRowMaxHeight: 44,
                  headingRowHeight: 44,
                  columnSpacing: 18,
                  columns: [
                    for (var i = 0; i < report!['columns'].length; i++)
                      if (_visibleColumn(i))
                        DataColumn(label: Text(report!['columns'][i])),
                  ],
                  rows: [
                    for (final row in report!['rows'] as List)
                      DataRow(
                        cells: [
                          for (var i = 0; i < report!['columns'].length; i++)
                            if (_visibleColumn(i))
                              DataCell(_cell(i, row[i])),
                        ],
                      ),
                  ],
                ),
              ),
            if ((report!['rows'] as List).isNotEmpty)
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  TextButton(
                    onPressed: page > 1 && !loading
                        ? () => preview(target: page - 1)
                        : null,
                    child: Text(t(context, 'Previous')),
                  ),
                  Text('$page'),
                  TextButton(
                    onPressed: page * 80 < (report!['total'] as num) && !loading
                        ? () => preview(target: page + 1)
                        : null,
                    child: Text(t(context, 'Next')),
                  ),
                ],
              ),
          ],
          if (report != null && (report!['rows'] as List).isNotEmpty)
            const SizedBox(height: 90),
        ],
      ),
    );
  }


  bool _visibleColumn(int i) {
    final keys = report!['keys'] as List?;
    final key = keys != null && i < keys.length ? '${keys[i]}' : '';
    if (const {'outside', 'source', 'approved_ot', 'assignment'}.contains(key)) return false;
    if (!widget.session.admin && _isEmployeeNameColumn(report!['columns'][i].toString())) return false;
    return true;
  }

  Widget _cell(int i, Object? value) {
    final keys = report!['keys'] as List?;
    final key = keys != null && i < keys.length ? '${keys[i]}' : '';
    final text = latinDigits(value?.toString() ?? '—');
    if (key != 'status') return Text(text);
    final colors = switch (text) {
      'حاضر' || 'Present' => (const Color(0xffe4f3ec), const Color(0xff196c47)),
      'متأخر' || 'Late' => (const Color(0xfffbf0dc), const Color(0xff985400)),
      'غائب' || 'Absent' => (const Color(0xfffbe7e6), const Color(0xffab302e)),
      'عطلة' || 'Off' || 'إجازة' || 'Leave' => (const Color(0xffe3ecfd), const Color(0xff0759ea)),
      _ => (const Color(0xffeef1f4), const Color(0xff5b6672)),
    };
    return Container(
      width: 58,
      height: 24,
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(vertical: 3),
      decoration: BoxDecoration(color: Theme.of(context).brightness == Brightness.dark ? colors.$2.withValues(alpha: .22) : colors.$1, borderRadius: BorderRadius.circular(999)),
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

class _ReportFilterSelection {
  const _ReportFilterSelection({
    required this.type,
    required this.employee,
    required this.employeeType,
    required this.project,
    required this.region,
  });
  final String type;
  final Json? employee;
  final String employeeType;
  final String project;
  final String region;
}

class _ReportFiltersSheet extends StatefulWidget {
  const _ReportFiltersSheet({required this.session, required this.initial});
  final Session session;
  final _ReportFilterSelection initial;
  @override
  State<_ReportFiltersSheet> createState() => _ReportFiltersSheetState();
}

class _ReportFiltersSheetState extends State<_ReportFiltersSheet> {
  late String type = widget.initial.type;
  late Json? employee = widget.initial.employee;
  late String employeeType = widget.initial.employeeType;
  late String project = widget.initial.project;
  late String region = widget.initial.region;
  late final TextEditingController regionController = TextEditingController(text: region);

  @override
  void dispose() {
    regionController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final projects = widget.session.projects.where((row) => row['id'] != null);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  t(context, 'Filters'),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              IconButton(
                tooltip: t(context, 'Close'),
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
          Text(
            t(context, 'Choose additional report filters.'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 16),
          Expanded(
            child: ListView(
              children: [
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  key: ValueKey(type),
                  initialValue: type,
                  decoration: InputDecoration(
                    labelText: t(context, 'Report content'),
                    border: const OutlineInputBorder(),
                  ),
                  items: [
                    for (final item in _reportKinds)
                      DropdownMenuItem(value: item, child: Text(t(context, item))),
                  ],
                  onChanged: (value) {
                    if (value != null) setState(() => type = value);
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  key: ValueKey(employeeType),
                  initialValue: employeeType,
                  decoration: InputDecoration(
                    labelText: t(context, 'Employee type'),
                    border: const OutlineInputBorder(),
                  ),
                  items: [
                    DropdownMenuItem(value: '', child: Text(t(context, 'All'))),
                    for (final item in const [
                      'worker',
                      'supervisor',
                      'engineer',
                      'administrative',
                    ])
                      DropdownMenuItem(value: item, child: Text(t(context, item))),
                  ],
                  onChanged: (value) {
                    if (value != null) setState(() => employeeType = value);
                  },
                ),
                const SizedBox(height: 12),
                if (type != 'corrections') DropdownButtonFormField<String>(
                  isExpanded: true,
                  key: ValueKey(project),
                  initialValue: project,
                  decoration: InputDecoration(
                    labelText: t(context, 'Project'),
                    border: const OutlineInputBorder(),
                  ),
                  items: [
                    DropdownMenuItem(value: '', child: Text(t(context, 'All'))),
                    for (final row in projects)
                      DropdownMenuItem(
                        value: row['id'].toString(),
                        child: Text(row['name']?.toString() ?? ''),
                      ),
                  ],
                  onChanged: (value) {
                    if (value != null) setState(() => project = value);
                  },
                ),
                const SizedBox(height: 12),
                if (type != 'corrections') TextField(
                  controller: regionController,
                  maxLength: 90,
                  decoration: InputDecoration(
                    labelText: t(context, 'Region'),
                    border: const OutlineInputBorder(),
                    counterText: '',
                  ),
                  onChanged: (value) => region = value,
                ),
                const SizedBox(height: 8),
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: Text(t(context, 'Employee')),
                  subtitle: Text(employee?['name'] ?? t(context, 'All employees')),
                  children: [
                    _EmployeeOptions(
                      api: widget.session.api,
                      onPick: (row) => setState(() => employee = row),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: () => Navigator.pop(
              context,
              _ReportFilterSelection(
                type: type,
                employee: employee,
                employeeType: employeeType,
                project: project,
                region: regionController.text,
              ),
            ),
            icon: const Icon(Icons.visibility_outlined),
            label: Text(t(context, 'Preview')),
          ),
        ],
      ),
    );
  }
}

class _EmployeeOptions extends StatefulWidget {
  const _EmployeeOptions({required this.api, required this.onPick});
  final Api api;
  final ValueChanged<Json?> onPick;
  @override
  State<_EmployeeOptions> createState() => _EmployeeOptionsState();
}

class _EmployeeOptionsState extends State<_EmployeeOptions> {
  String search = '';
  @override
  Widget build(BuildContext c) {
    final available =
        MediaQuery.sizeOf(c).height - MediaQuery.viewInsetsOf(c).bottom;
    return SizedBox(
      height: (available * .50).clamp(160, 340).toDouble(),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(8),
            child: TextField(
              decoration: InputDecoration(
                hintText: t(c, 'Name or phone number'),
                prefixIcon: const Icon(Icons.search),
              ),
              onChanged: (v) => setState(() => search = v),
            ),
          ),
          if (search.isEmpty)
            ListTile(
              dense: true,
              title: Text(t(c, 'All employees')),
              onTap: () => widget.onPick(null),
            ),
          Expanded(
            child: PrimaryScrollController.none(
              child: RemoteList(
                api: widget.api,
                path: 'employees',
                query: const {'role': 'employee'},
                loadAllPages: true,
                matches: (row) => matchesEmployee(row, search),
                builder: (c, row, _) => ListTile(
                  title: Text(row['name']),
                  subtitle: Text(row['phone'] ?? ''),
                  onTap: () => widget.onPick(row),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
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
        leading: IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
        title: Text(ar ? 'معاينة الطباعة' : 'Print preview'),
      ),
      body: PdfViewPinch(controller: controller),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
          child: Row(children: [
            Expanded(child: FilledButton(
              onPressed: () => FilePicker.saveFile(fileName: widget.name, bytes: widget.bytes),
              style: FilledButton.styleFrom(backgroundColor: const Color(0xff0759ea), foregroundColor: Colors.white,
                  elevation: 0, minimumSize: const Size(0, 52),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999))),
              child: Text(ar ? 'حفظ' : 'Save'),
            )),
            const SizedBox(width: 10),
            Expanded(child: FilledButton.tonal(
              onPressed: () => SharePlus.instance.share(ShareParams(
                files: [XFile.fromData(widget.bytes, mimeType: 'application/pdf')],
                fileNameOverrides: [widget.name],
              )),
              style: FilledButton.styleFrom(elevation: 0, backgroundColor: Theme.of(context).brightness == Brightness.dark ? Theme.of(context).colorScheme.surfaceContainerHighest : const Color(0xfff0f2f5),
                  foregroundColor: Theme.of(context).brightness == Brightness.dark ? Theme.of(context).colorScheme.onSurface : const Color(0xff344054), minimumSize: const Size(0, 52),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999))),
              child: Text(ar ? 'مشاركة' : 'Share'),
            )),
          ]),
        ),
      ),
    );
  }
}
