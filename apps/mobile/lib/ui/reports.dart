import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import '../data/api.dart';
import '../data/session.dart';
import '../i18n.dart';
import 'common.dart';

class Reports extends StatefulWidget implements OwnPageHeader {
  const Reports({super.key, required this.session});
  final Session session;
  @override
  State<Reports> createState() => _ReportsState();
}

class _ReportsState extends State<Reports> {
  String type = 'monthly';
  Json? employee;
  final employeeMenu = MenuController();
  DateTime from = DateUtils.dateOnly(
        riyadh(),
      ).subtract(const Duration(days: 29)),
      to = DateUtils.dateOnly(riyadh());
  Json? report;
  Object? error;
  bool loading = false;
  int page = 1;
  int requestId = 0;
  String? reportKey;
  @override
  void initState() {
    super.initState();
    preview();
  }

  Map<String, String> get filters => {
    if (widget.session.admin && employee != null) 'employee': employee!['id'],
    'type': type == 'custom' ? 'attendance' : type,
    'from': dayKey(from),
    'to': dayKey(to),
    'locale': widget.session.locale,
    'layout': 'mobile',
  };
  String _key(Map<String, String> query) => Uri(queryParameters: query).query;
  Future<void> changePeriod(String value) async {
    var end = DateUtils.dateOnly(riyadh());
    var start = end.subtract(Duration(days: value == 'weekly' ? 6 : 29));
    if (value == 'custom') {
      final range = await showLatinDateRangePicker(
        context,
        initialDateRange: DateTimeRange(start: from, end: to),
        firstDate: DateTime(2020),
        lastDate: end,
      );
      if (range == null || !mounted) return;
      start = range.start;
      end = range.end;
    }
    setState(() {
      type = value;
      from = start;
      to = end;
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

  void pickEmployee() {
    if (employeeMenu.isOpen) {
      employeeMenu.close();
    } else {
      employeeMenu.open();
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
              tooltip: t(context, 'Select employee'),
              onPressed: pickEmployee,
              icon: const Icon(Icons.person_search_outlined),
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
          PopupMenuButton<String>(
            tooltip: t(context, 'Date range'),
            onSelected: changePeriod,
            itemBuilder: (_) => [
              for (final value in ['weekly', 'monthly', 'custom'])
                PopupMenuItem(
                  value: value,
                  child: Text(
                    value == 'weekly'
                        ? (ar ? 'آخر أسبوع' : 'Last week')
                        : value == 'monthly'
                        ? (ar ? 'آخر شهر' : 'Last month')
                        : (ar ? 'فترة مخصصة' : 'Custom range'),
                  ),
                ),
            ],
            child: widget.session.admin
                ? const SizedBox.square(
                    dimension: 48,
                    child: Icon(Icons.date_range_outlined),
                  )
                : Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(
                      children: [
                        Text(
                          type == 'weekly'
                              ? (ar ? 'آخر أسبوع' : 'Last week')
                              : type == 'monthly'
                              ? (ar ? 'آخر شهر' : 'Last month')
                              : (ar ? 'فترة مخصصة' : 'Custom range'),
                          style: const TextStyle(color: Colors.white),
                        ),
                        const Icon(
                          Icons.keyboard_arrow_down,
                          color: Colors.white,
                        ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: widget.session.admin
          ? null
          : FloatingActionButton.extended(
              backgroundColor: Theme.of(context).colorScheme.primaryContainer,
              foregroundColor: Theme.of(context).colorScheme.onPrimaryContainer,
              elevation: 0,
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
              label: Text(ar ? 'تصدير' : 'Export'),
            ),
      body: Pane(
        emptyTitle: report != null && (report!['rows'] as List).isEmpty
            ? t(context, 'No report records')
            : null,
        children: [
          if (widget.session.admin)
            LayoutBuilder(
              builder: (c, box) => MenuAnchor(
                controller: employeeMenu,
                menuChildren: [
                  SizedBox(
                    width: box.maxWidth.clamp(200, 400).toDouble(),
                    child: _EmployeeOptions(
                      api: widget.session.api,
                      onPick: (row) {
                        employeeMenu.close();
                        setState(() => employee = row);
                        preview();
                      },
                    ),
                  ),
                ],
                builder: (c, _, __) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: OutlinedButton(
                    onPressed: pickEmployee,
                    child: Row(
                      children: [
                        const Icon(Icons.people_outline),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            employee?['name'] ?? t(c, 'All employees'),
                            textAlign: TextAlign.start,
                          ),
                        ),
                        const Icon(Icons.arrow_drop_down),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Theme.of(
                context,
              ).colorScheme.primary.withValues(alpha: .06),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              children: [
                const Icon(Icons.date_range_outlined),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    latinDigits(dayKey(from) + ' — ' + dayKey(to)),
                    textDirection: TextDirection.ltr,
                  ),
                ),
                if (!widget.session.admin && type == 'custom')
                  IconButton(
                    onPressed: () => changePeriod('custom'),
                    icon: const Icon(Icons.edit_calendar_outlined),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (error != null) Hint(error!, retry: preview),
          if (loading && report == null)
            const SizedBox(height: 260, child: Skeleton(rows: 2)),
          if (report != null) ...[
            if ((report!['rows'] as List).isNotEmpty)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  columns: [
                    for (final c in report!['columns'])
                      if (widget.session.admin ||
                          !_isEmployeeNameColumn(c.toString()))
                        DataColumn(label: Text(c)),
                  ],
                  rows: [
                    for (final row in report!['rows'] as List)
                      DataRow(
                        cells: [
                          for (var i = 0; i < report!['columns'].length; i++)
                            if (widget.session.admin ||
                                !_isEmployeeNameColumn(
                                  report!['columns'][i].toString(),
                                ))
                              DataCell(
                                Text(latinDigits(row[i]?.toString() ?? '—')),
                              ),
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

  bool _isEmployeeNameColumn(String value) => const {
    'Employee',
    'الموظف',
    'اسم الموظف',
    'Employee name',
  }.contains(value.trim());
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
