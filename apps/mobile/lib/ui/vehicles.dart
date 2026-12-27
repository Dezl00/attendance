import '../i18n.dart';
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:uuid/uuid.dart';
import '../data/api.dart';
import '../data/session.dart';
import 'attachment_viewer.dart';
import 'common.dart';

Map<String, String> get _states => {
  'ok': _t('سليم', 'OK'),
  'near': _t('قرب', 'Near'),
  'late': _t('متأخر', 'Late'),
  'unknown': _t('تحتاج بيانات', 'Needs data'),
};
Map<String, String> get _actions => {
  'reading': _t('قراءة العداد', 'Odometer reading'),
  'maintenance': _t('طلب صيانة', 'Maintenance request'),
  'fault': _t('بلاغ عطل', 'Fault report'),
  'accident': _t('بلاغ حادث', 'Accident report'),
  'oil': _t('تغيير الزيت', 'Oil change'),
  'assignment': _t('إسناد السيارة', 'Assign vehicle'),
  'settings': _t('إعدادات السيارة', 'Vehicle settings'),
  'new': _t('إضافة سيارة', 'Add vehicle'),
  'review': _t('رد الإدارة', 'Admin reply'),
  'edit': _t('تعديل بيانات السيارة', 'Edit vehicle'),
  'delete': _t('حذف السيارة', 'Delete vehicle'),
  'mileage': _t('تصحيح العداد', 'Correct odometer'),
  'archive': _t('أرشفة السيارة', 'Archive vehicle'),
  'restore': _t('إلغاء الأرشفة', 'Unarchive'),
  'created': _t('تسجيل السيارة', 'Register vehicle'),
};
Map<String, String> get _categories => {
  'tires': _t('كفرات', 'Tires'),
  'battery': _t('بطارية', 'Battery'),
  'brakes': _t('فرامل', 'Brakes'),
  'oil': _t('زيت', 'Oil'),
  'other': _t('أخرى', 'Other'),
};
Color _color(String? s) => switch (s) {
  'ok' => const Color(0xff196c47),
  'near' => const Color(0xff985400),
  'late' => const Color(0xffab302e),
  _ => Colors.grey,
};

Color _softColor(BuildContext c, String? s) {
  final dark = Theme.of(c).brightness == Brightness.dark;
  return switch (s) {
    'ok' => dark ? const Color(0xff17352a) : const Color(0xffe4f3ec),
    'near' => dark ? const Color(0xff3d2f14) : const Color(0xfffbf0dc),
    'late' => dark ? const Color(0xff3d1d1c) : const Color(0xfffbe7e6),
    _ => Theme.of(c).colorScheme.surfaceContainerHighest,
  };
}

bool _vAr = true;
// Single writer called from MaterialApp's builder on every frame
// with the session locale; build methods no longer assign it.
void setVehiclesArabic(bool arabic) => _vAr = arabic;
String _t(String ar, String en) => _vAr ? ar : en;
String _num(Object? v) {
  if (v is! num) return '${v ?? '—'}';
  final text = v.toInt().toString();
  final buffer = StringBuffer();
  for (var i = 0; i < text.length; i++) {
    if (i > 0 && (text.length - i) % 3 == 0) buffer.write(',');
    buffer.write(text[i]);
  }
  return buffer.toString();
}

Widget _plateBoxes(BuildContext c, Object? plate, {bool small = false}) {
  final chars = '${plate ?? ''}'.replaceAll(RegExp(r'\s+'), '').split('');
  return Directionality(
    textDirection: TextDirection.ltr,
    child: Wrap(
      spacing: 3,
      children: [
        for (final ch in chars)
          Container(
            width: small ? 19 : 26,
            height: small ? 26 : 32,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              border: Border.all(color: Theme.of(c).colorScheme.outlineVariant),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(ch, style: TextStyle(fontSize: small ? 12 : 15, fontWeight: FontWeight.w600)),
          ),
      ],
    ),
  );
}

Widget _statusPill(BuildContext c, Json car) {
  final archived = car['archived_at'] != null;
  final key = archived ? 'archived' : '${car['state']}';
  return Container(
    padding: EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(color: _softColor(c, key), borderRadius: BorderRadius.circular(999)),
    child: Text(archived ? _t('مؤرشفة', 'Archived') : (_states[key] ?? key),
        style: TextStyle(color: _color(key), fontSize: 12, fontWeight: FontWeight.w600)),
  );
}

Widget _grayButton(BuildContext c, String label, VoidCallback onPressed, {IconData? icon}) {
  return FilledButton.tonalIcon(
    onPressed: onPressed,
    icon: icon == null ? const SizedBox.shrink() : Icon(icon, size: 17),
    label: Text(label, maxLines: 1, softWrap: false, style: const TextStyle(fontSize: 13)),
    style: FilledButton.styleFrom(
      backgroundColor: Theme.of(c).colorScheme.surfaceContainerHighest,
      foregroundColor: Theme.of(c).colorScheme.onSurface,
      elevation: 0,
      minimumSize: const Size(0, 44),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
    ),
  );
}



String _when12(Object? value) {
  final parsed = DateTime.tryParse('${value ?? ''}');
  if (parsed == null) return '${value ?? ''}';
  final local = parsed.toLocal();
  final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
  final period = local.hour >= 12 ? _t('مساءً', 'PM') : _t('صباحاً', 'AM');
  return '${local.year}-${local.month.toString().padLeft(2, '0')}-${local.day.toString().padLeft(2, '0')} · ${hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')} $period';
}

class Vehicles extends StatefulWidget {
  const Vehicles({super.key, required this.session});
  final Session session;
  @override
  State<Vehicles> createState() => _VehiclesState();
}

class _VehiclesState extends State<Vehicles> {
  int page = 1;
  String state = 'all';
  String insurance = 'all';
  String oil = 'all';
  bool archived = false;
  String term = '';
  Timer? searchTimer;
  final searchController = TextEditingController();
  late Future<dynamic> list;
  Future<dynamic> load() => widget.session.api.json(
    'vehicles',
    query: {
      'page': '$page',
      'state': state,
      'insurance': insurance,
      'oil': oil,
      'archived': archived ? 'archived' : 'active',
      'q': term,
    },
  );
  @override
  void initState() {
    super.initState();
    list = load();
  }

  void reload() => setState(() => list = load());
  @override
  void dispose() {
    searchTimer?.cancel();
    searchController.dispose();
    super.dispose();
  }
  @override
  Widget build(BuildContext context) => FutureBuilder<dynamic>(
    future: list,
    builder: (c, s) {
      if (s.connectionState != ConnectionState.done)
        return const Center(child: CircularProgressIndicator());
      if (s.hasError)
        return Center(
          child: TextButton(onPressed: reload, child: Text(issue(c, s.error!))),
        );
      final data = s.data as Json, rows = (data['rows'] as List).cast<Json>();
      final assignedTotal = (data['counts'] as Map? ?? const {})
          .values
          .fold<int>(0, (sum, n) => sum + ((n as num?)?.toInt() ?? 0));
      if (!widget.session.admin && assignedTotal == 1 && rows.length == 1)
        return VehicleDetail(session: widget.session, initial: rows.single);
      return RefreshIndicator(
        onRefresh: () async {
          reload();
          await list;
        },
        child: ListView(
          padding: EdgeInsets.fromLTRB(16, 16, 16, 24 + MediaQuery.paddingOf(c).bottom),
          children: [
            if (!widget.session.api.hasNetworkLink)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(Localizations.localeOf(c).languageCode == 'ar' ? 'لا يوجد اتصال — دي آخر بيانات محفوظة وممكن تكون قديمة' : 'No connection — showing last saved data, which may be outdated',
                    textAlign: TextAlign.center),
              ),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (widget.session.admin)
                  IconButton(
                    tooltip: _t('إضافة سيارة', 'Add vehicle'),
                    icon: const Icon(Icons.add),
                    onPressed: () async {
                      if (await showPage<bool>(
                                c,
                                _t('إضافة سيارة', 'Add vehicle'),
                                VehicleForm(
                                  session: widget.session,
                                  kind: 'new',
                                ),
                              ) ==
                              true &&
                          mounted)
                        reload();
                    },
                  ),
              ],
            ),
            if (widget.session.admin)
              Row(
                children: [
                  for (final k in ['ok', 'near', 'late', 'archived'])
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsetsDirectional.only(end: 6),
                        child: Material(
                          color: _softColor(c, k),
                          borderRadius: BorderRadius.circular(14),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () => setState(() {
                              page = 1;
                              if (k == 'archived') {
                                archived = !archived;
                              } else {
                                archived = false;
                                state = state == k ? 'all' : k;
                              }
                              list = load();
                            }),
                            child: Container(
                              height: 56,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(14),
                                border: (k == 'archived' ? archived : (!archived && state == k))
                                    ? Border.all(color: _color(k), width: 1.6)
                                    : null,
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(k == 'archived' ? _t('المؤرشفة', 'Archived') : _states[k]!,
                                      maxLines: 1,
                                      style: TextStyle(color: _color(k), fontSize: 12)),
                                  Text('${k == 'archived' ? (data['archived_count'] ?? 0) : (data['counts'][k] ?? 0)}',
                                      style: TextStyle(color: _color(k), fontWeight: FontWeight.w700, fontSize: 16)),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            const SizedBox(height: 12),
            TextField(
              controller: searchController,
              onChanged: (value) {
                searchTimer?.cancel();
                searchTimer = Timer(const Duration(milliseconds: 300), () {
                  if (mounted)
                    setState(() {
                      term = value.trim();
                      page = 1;
                      list = load();
                    });
                });
              },
              decoration: InputDecoration(
                hintText: _t('ابحث باللوحة أو السيارة أو الموظف…', 'Search by plate, vehicle or employee…'),
                prefixIcon: const Icon(Icons.search),
                suffixIcon: term.isEmpty
                    ? null
                    : IconButton(
                        tooltip: _t('مسح البحث', 'Clear search'),
                        icon: const Icon(Icons.close),
                        onPressed: () => setState(() {
                          searchController.clear();
                          term = '';
                          page = 1;
                          list = load();
                        }),
                      ),
                filled: false,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(999)),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(999),
                  borderSide: BorderSide(color: Theme.of(c).colorScheme.outlineVariant),
                ),
              ),
            ),
            const SizedBox(height: 12),
            if (widget.session.admin) ...[
              const SizedBox(height: 12),
              LayoutBuilder(
                builder: (context, constraints) {
                  final width = (constraints.maxWidth - 12) / 3;
                  Widget menu(
                    String title,
                    String value,
                    IconData icon,
                    Map<String, String> choices,
                    ValueChanged<String> changed,
                  ) => SizedBox(
                    width: width,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                        PopupMenuButton<String>(
                          tooltip: title,
                          initialValue: value,
                          elevation: 0,
                          color: Theme.of(context).colorScheme.surface,
                          surfaceTintColor: Colors.transparent,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          onSelected: changed,
                          itemBuilder: (context) => [
                            for (final option in choices.entries)
                              PopupMenuItem(
                                value: option.key,
                                child: Text(option.value),
                              ),
                          ],
                          child: Container(
                            height: 42,
                            padding: const EdgeInsets.symmetric(horizontal: 7),
                            decoration: BoxDecoration(
                              color: Theme.of(context)
                                  .colorScheme
                                  .surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              children: [
                                Icon(icon, size: 17),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: Text(
                                    choices[value] ?? _t('الكل', 'All'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context).textTheme.labelSmall,
                                  ),
                                ),
                                const Icon(Icons.expand_more, size: 16),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  );

                  void apply(void Function() change) {
                    setState(() {
                      page = 1;
                      change();
                      list = load();
                    });
                  }

                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      menu(
                        _t('حالة السيارة', 'Vehicle status'),
                        state,
                        Icons.directions_car_outlined,
                        {
                          'all': _t('الكل', 'All'),
                          'ok': _t('سليم', 'OK'),
                          'near': _t('قرب', 'Near'),
                          'late': _t('متأخر', 'Late'),
                        },
                        (value) => apply(() => state = value),
                      ),
                      SizedBox(width: 6),
                      menu(
                        _t('التأمين', 'Insurance'),
                        insurance,
                        Icons.verified_user_outlined,
                        {
                          'all': _t('الكل', 'All'),
                          'expired': _t('منتهي', 'Expired'),
                          'near': _t('قارب', 'Near'),
                          'valid': _t('ساري', 'Valid'),
                        },
                        (value) => apply(() => insurance = value),
                      ),
                      SizedBox(width: 6),
                      menu(
                        _t('تغيير الزيت', 'Oil change'),
                        oil,
                        Icons.oil_barrel_outlined,
                        {
                          'all': _t('الكل', 'All'),
                          'unknown': _t('غير محدد', 'Not set'),
                          'late': _t('متأخر', 'Late'),
                          'near': _t('قارب', 'Near'),
                          'ok': _t('سليم', 'OK'),
                        },
                        (value) => apply(() => oil = value),
                      ),
                    ],
                  );
                },
              ),
            ],
            for (final car in rows)
              InkWell(
                onTap: () async {
                  await showPage(
                    c,
                    widget.session.admin ? '${car['make']} ${car['model']}' : _t('سيارتي', 'My vehicle'),
                    VehicleDetail(session: widget.session, initial: car),
                  );
                  if (mounted) reload();
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: Theme.of(c).colorScheme.outlineVariant)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${car['make']} ${car['model']}',
                                style: const TextStyle(fontWeight: FontWeight.w700)),
                            const SizedBox(height: 5),
                            _plateBoxes(c, car['plate'], small: true),
                          ],
                        ),
                      ),
                      Expanded(
                        flex: 3,
                        child: Text('${car['assignee_name'] ?? _t('بدون إسناد', 'Unassigned')}',
                            maxLines: 2, overflow: TextOverflow.ellipsis),
                      ),
                      _statusPill(c, car),
                      const SizedBox(
                        width: 44,
                        height: 44,
                        child: Icon(Icons.expand_more),
                      ),
                    ],
                  ),
                ),
              ),
            if (rows.isEmpty)
              Center(child: Padding(padding: EdgeInsets.all(24), child: Text(widget.session.admin ? _t('لا توجد سيارات مطابقة', 'No matching vehicles') : _t('لا توجد سيارة مسندة إليك', 'No vehicle assigned to you')))),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                if (page > 1)
                  TextButton(
                    onPressed: () {
                      page--;
                      reload();
                    },
                    child: Text(_t('السابق', 'Previous')),
                  ),
                if (data['more'] == true)
                  TextButton(
                    onPressed: () {
                      page++;
                      reload();
                    },
                    child: Text(_t('التالي', 'Next')),
                  ),
              ],
            ),
          ],
        ),
      );
    },
  );
}

class VehicleDetail extends StatefulWidget {
  const VehicleDetail({
    super.key,
    required this.session,
    required this.initial,
  });
  final Session session;
  final Json initial;
  @override
  State<VehicleDetail> createState() => _VehicleDetailState();
}

class _VehicleDetailState extends State<VehicleDetail> {
  late Json car;
  late Future<dynamic> events;
  int page = 1;
  final Set<String> expanded = {};
  Future<dynamic> load() => widget.session.api.json(
    "vehicles/${car['id']}/events",
    query: {'page': '$page'},
  );
  @override
  void initState() {
    super.initState();
    car = widget.initial;
    events = load();
    widget.session.addListener(_permission);
  }

  void _permission() {
    if (!widget.session.admin &&
        widget.session.user?['has_vehicles'] != true &&
        mounted)
      Navigator.of(context).popUntil((r) => r.isFirst);
  }

  @override
  void dispose() {
    widget.session.removeListener(_permission);
    super.dispose();
  }

  Future<void> form(String kind, [String? event]) async {
    final result = await showFormDialog<bool>(
      context,
      _actions[kind]!,
      VehicleForm(session: widget.session, kind: kind, car: car, event: event),
    );
    if (result != true || !mounted) return;
    try {
      final updated = await widget.session.api.refresh(
        "vehicles/${car['id']}",
      );
      if (mounted)
        setState(() {
          car = updated;
          events = load();
        });
    } catch (_) {
      if (mounted) Navigator.pop(context);
    }
  }

  Widget _dataCells(BuildContext c) {
    // VIN/insurance rows follow the server: vehicles-scope managers
    // only; an admin without the scope sees the employee view.
    final admin = widget.session.hasScope('vehicles');
    final cells = <(String, String)>[
      if (admin) ...[
        (_t('المسند إليه', 'Assignee'), '${car['assignee_name'] ?? _t('بدون إسناد', 'Unassigned')}'),
        (_t('رقم الهيكل', 'VIN'), '${car['vin'] ?? '—'}'),
        (_t('التأمين', 'Insurance'), '${car['insurer'] ?? '—'}'),
        (_t('انتهاء التأمين', 'Insurance expiry'), '${car['insurance_end'] ?? '—'}'),
      ],
      (_t('العداد الحالي', 'Current odometer'), '${_num(car['km'])} ${_t('كم', 'km')}'),
      (
        _t('تغيير الزيت القادم', 'Next oil change'),
        car['oil_km'] == null
            ? _t('غير محدد', 'Not set')
            : '${_num((car['oil_km'] as num) + (car['oil_interval'] as num))} ${_t('كم', 'km')}'
      ),
      (_t('موعد قراءة العداد', 'Odometer reading due'), '${car['reading_due'] ?? '—'}'),
    ];
    Widget cell((String, String) item) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(item.$1, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center,
                  style: Theme.of(c).textTheme.labelSmall),
              const SizedBox(height: 3),
              Text(item.$2, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center,
                  style: const TextStyle(fontWeight: FontWeight.w600)),
            ],
          ),
        );
    final rows = <List<(String, String)>>[];
    if (admin) {
      for (var i = 0; i < cells.length; i += 2)
        rows.add(cells.sublist(i, i + 2 > cells.length ? cells.length : i + 2));
    } else {
      rows.add(cells);
    }
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(c).colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          for (var r = 0; r < rows.length; r++)
            Container(
              decoration: BoxDecoration(
                border: r == 0
                    ? null
                    : Border(top: BorderSide(color: Theme.of(c).colorScheme.outlineVariant)),
              ),
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < rows[r].length; i++) ...[
                      if (i > 0)
                        VerticalDivider(
                            width: 1, color: Theme.of(c).colorScheme.outlineVariant),
                      Expanded(child: cell(rows[r][i])),
                    ],
                    if (admin && rows[r].length == 1) const Expanded(child: SizedBox()),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _history(BuildContext c) => FutureBuilder<dynamic>(
        future: events,
        builder: (ctx, s) {
          if (s.hasError) return Text(issue(c, s.error!));
          if (!s.hasData) return const LinearProgressIndicator();
          final rows = (s.data as List).cast<Json>();
          if (rows.isEmpty) return Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: Text(_t('لا توجد أحداث بعد', 'No events yet'))),
          );
          return Column(
            children: [
              for (final r in rows)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: Theme.of(c).colorScheme.outlineVariant)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(_actions[r['kind']] ?? '${r['kind']}',
                                style: const TextStyle(fontWeight: FontWeight.w700)),
                          ),
                          IconButton(
                            tooltip: expanded.contains('${r['id']}') ? _t('طي', 'Collapse') : _t('توسيع', 'Expand'),
                            icon: AnimatedRotation(
                              turns: expanded.contains('${r['id']}') ? .5 : 0,
                              duration: const Duration(milliseconds: 180),
                              child: const Icon(Icons.expand_more),
                            ),
                            onPressed: () => setState(() {
                              if (!expanded.remove('${r['id']}')) expanded.add('${r['id']}');
                            }),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                            decoration: BoxDecoration(
                              color: _softColor(c, r['status'] == 'open' ? 'near' : 'ok'),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(r['status'] == 'open' ? _t('مفتوح', 'Open') : _t('تم', 'Done'),
                                style: TextStyle(
                                    color: _color(r['status'] == 'open' ? 'near' : 'ok'),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600)),
                          ),
                        ],
                      ),
                      if (expanded.contains('${r['id']}'))
                        for (final file in (r['files'] as List? ?? const []))
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: SizedBox(
                              height: 34,
                              child: FilledButton.tonal(
                                onPressed: () => openAppAttachment(
                              c,
                              widget.session.api,
                              "vehicles/${car['id']}/files/$file",
                              _t('المرفق', 'Attachment'),
                                ),
                                style: FilledButton.styleFrom(
                                  backgroundColor: Theme.of(c).colorScheme.surfaceContainerHighest,
                                  foregroundColor: Theme.of(c).colorScheme.onSurface,
                                  elevation: 0,
                                  padding: const EdgeInsets.symmetric(horizontal: 14),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
                                ),
                                child: Text(_t('عرض المرفق', 'View attachment'), style: TextStyle(fontSize: 12)),
                              ),
                            ),
                          ),
                        ),
                      Text(
                        [
                          _when12(r['created_at']),
                          _categories[r['details']?['category']],
                          r['details']?['other'],
                          r['details']?['description'],
                          if (r['details']?['km'] != null) '${_num(r['details']['km'])} ${_t('كم', 'km')}',
                          r['details']?['oil_type'],
                          if (r['details']?['cost'] != null) '${_t('التكلفة', 'Cost')} ${_num(r['details']['cost'])}',
                        ].where((v) => v != null && '$v'.isNotEmpty).join(' · '),
                      ),
                      if (expanded.contains('${r['id']}') && r['response'] != null)
                        Container(
                          width: double.infinity,
                          margin: const EdgeInsets.only(top: 8),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: _softColor(c, 'ok'),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text('${_t('رد الإدارة', 'Admin reply')}: ${r['response']}'),
                        ),
                      if (widget.session.admin && r['status'] == 'open')
                        _grayButton(c, _t('الرد وإغلاق الطلب', 'Reply and close request'), () => form('review', r['id'])),
                    ],
                  ),
                ),
              Row(
                children: [
                  if (page > 1)
                    TextButton(
                      onPressed: () => setState(() {
                        page--;
                        events = load();
                      }),
                      child: Text(_t('السابق', 'Previous')),
                    ),
                  if (rows.length == 30)
                    TextButton(
                      onPressed: () => setState(() {
                        page++;
                        events = load();
                      }),
                      child: Text(_t('التالي', 'Next')),
                    ),
                ],
              ),
            ],
          );
        },
      );

  @override
  Widget build(BuildContext c) {
    final admin = widget.session.admin;
    final today = DateTime.now().toIso8601String().split('T').first;
    final readingLate = !admin && '${car['reading_due'] ?? ''}'.compareTo(today) <= 0;
    final actions = admin
        ? ['reading', 'maintenance', 'fault', 'accident', 'oil', 'assignment', 'settings']
        : ['maintenance', 'fault', 'accident', 'oil'];
    final dataTab = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _dataCells(c),
        if (admin && car['contract_name'] != null)
          TextButton(
            onPressed: () => openAppAttachment(
              c,
              widget.session.api,
              "vehicles/${car['id']}/contract",
              car['contract_name'],
            ),
            child: Text(_t('عرض العقد', 'View contract')),
          ),
      ],
    );
    return ListView(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 24 + MediaQuery.paddingOf(c).bottom),
      children: [
        if (readingLate)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(13),
            margin: const EdgeInsets.only(bottom: 14),
            decoration: BoxDecoration(
              color: _softColor(c, 'late'),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(
              '${_t('قراءة العداد مستحقة — كان موعدها', 'Odometer reading due — was due')} ${car['reading_due']}',
              style: TextStyle(color: _color('late'), fontWeight: FontWeight.w700),
            ),
          ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: AlignmentDirectional.centerStart,
                          child: Text("${car['make']} ${car['model']}",
                              maxLines: 1,
                              softWrap: false,
                              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
                        ),
                      ),
                      const SizedBox(width: 6),
                      _plateBoxes(c, car['plate'], small: true),
                      const SizedBox(width: 6),
                      _statusPill(c, car),
                    ],
                  ),
                ],
              ),
            ),
            if (admin) ...[
              IconButton(
                tooltip: _t('تعديل بيانات السيارة', 'Edit vehicle'),
                icon: const Icon(Icons.edit_outlined),
                onPressed: () => form('edit'),
              ),
              IconButton(
                tooltip: _t('حذف السيارة', 'Delete vehicle'),
                icon: Icon(Icons.delete_outline, color: _color('late')),
                onPressed: () => form('delete'),
              ),
              PopupMenuButton<String>(
                tooltip: _t('المزيد', 'More'),
                icon: const Icon(Icons.more_horiz),
                elevation: 0,
                color: Theme.of(c).colorScheme.surface,
                surfaceTintColor: Colors.transparent,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                onSelected: (kind) => form(kind),
                itemBuilder: (context) => [
                  PopupMenuItem(value: 'mileage', child: Text(_t('تصحيح العداد', 'Correct odometer'))),
                  PopupMenuItem(
                    value: 'archive',
                    child: Text(car['archived_at'] != null ? _t('إلغاء الأرشفة', 'Unarchive') : _t('أرشفة السيارة', 'Archive vehicle')),
                  ),
                ],
              ),
            ],
          ],
        ),
        const SizedBox(height: 16),
        if (!admin) ...[
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: () => form('reading'),
              icon: Icon(Icons.speed),
              label: Text(_t('إدخال قراءة العداد', 'Enter odometer reading')),
              style: FilledButton.styleFrom(
                elevation: 0,
                minimumSize: const Size(0, 52),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],
        if (admin)
          SizedBox(
            height: 46,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: actions.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, i) => _grayButton(c, _actions[actions[i]]!, () => form(actions[i])),
            ),
          )
        else
          Row(
            children: [
              for (var i = 0; i < actions.length; i++) ...[
                if (i > 0) const SizedBox(width: 6),
                Expanded(
                    child: _grayButton(c, _actions[actions[i]]!, () => form(actions[i]))),
              ],
            ],
          ),
        const SizedBox(height: 18),
        if (admin)
          DefaultTabController(
            length: 2,
            child: Column(
              children: [
                TabBar(tabs: [Tab(text: _t('البيانات', 'Details')), Tab(text: _t('السجل', 'History'))]),
                SizedBox(
                  height: 520,
                  child: TabBarView(children: [
                    SingleChildScrollView(padding: const EdgeInsets.only(top: 14), child: dataTab),
                    SingleChildScrollView(child: _history(c)),
                  ]),
                ),
              ],
            ),
          )
        else ...[
          dataTab,
          SizedBox(height: 18),
          Text(_t('طلباتي وسجل السيارة', 'My requests and vehicle history'), style: Theme.of(c).textTheme.titleMedium),
          _history(c),
        ],
      ],
    );
  }
}

class VehicleForm extends StatefulWidget {
  const VehicleForm({
    super.key,
    required this.session,
    required this.kind,
    this.car,
    this.event,
  });
  final Session session;
  final String kind;
  final Json? car;
  final String? event;
  @override
  State<VehicleForm> createState() => _VehicleFormState();
}

class _VehicleFormState extends State<VehicleForm> {
  final formKey = GlobalKey<FormState>(), requestId = const Uuid().v4();
  final Json values = {};
  final Map<String, TextEditingController> _dateControllers = {};
  String get kind => widget.kind;
  List<PlatformFile> files = [];
  bool saving = false;
  late String category;
  String? assignee;
  String assigneeLabel = _t('بدون إسناد', 'Unassigned');
  @override
  void initState() {
    super.initState();
    category = 'tires';
    assignee = widget.car?['assignee'];
    assigneeLabel = widget.car?['assignee_name'] ?? assigneeLabel;
  }

  @override
  void dispose() {
    for (final controller in _dateControllers.values) controller.dispose();
    super.dispose();
  }
  Widget field(
    String key,
    String title, {
    bool number = false,
    bool required = true,
    Object? initial,
    bool date = false,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: TextFormField(
      key: ValueKey(key),
      controller: date ? _dateControllers.putIfAbsent(key, () => TextEditingController(text: initial?.toString() ?? '')) : null,
      initialValue: date ? null : initial?.toString(),
      readOnly: date,
      onTap: date
          ? () async {
              final controller = _dateControllers[key]!;
              final current = DateTime.tryParse(controller.text) ?? DateTime.now();
              final picked = await showLatinDatePicker(
                context,
                initialDate: current,
                firstDate: DateTime(2000),
                lastDate: DateTime(2100),
              );
              if (picked != null)
                controller.text =
                    '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
            }
          : null,
      decoration: InputDecoration(labelText: title),
      keyboardType: number
          ? const TextInputType.numberWithOptions(decimal: true)
          : null,
      validator: (v) {
        if ((v ?? '').trim().isEmpty) return required ? _t('مطلوب', 'Required') : null;
        if (number && num.tryParse(v!) == null) return _t('أدخل رقمًا', 'Enter a number');
        return null;
      },
      onSaved: (v) => values[key] = number ? num.tryParse(v ?? '') : v?.trim(),
    ),
  );
  Future<void> pick() async {
    final p = await FilePicker.pickFiles(
      allowMultiple: ['fault', 'accident'].contains(kind),
      type: FileType.custom,
      allowedExtensions: [
        'jpg',
        'jpeg',
        'png',
        'webp',
        if (['new', 'oil'].contains(kind)) 'pdf',
      ],
      withData: true,
    );
    if (p != null && mounted) {
      if (p.files.length > 4 ||
          p.files.fold<int>(0, (a, f) => a + f.size) > 3200000) {
        notify(context, _t('أقصى حجم إجمالي 3.2 ميجابايت', 'Max total size 3.2 MB'));
        return;
      }
      setState(() => files = p.files);
    }
  }

  Future<void> person() async {
    final p = await showPage<Json>(
      context,
      _t('اختيار المسند إليه', 'Select assignee'),
      VehiclePeople(api: widget.session.api),
    );
    if (p != null && mounted)
      setState(() {
        assignee = p['id'];
        assigneeLabel = p['name'];
      });
  }

  Future<void> submit() async {
    if (saving || !formKey.currentState!.validate()) return;
    formKey.currentState!.save();
    if (['reading', 'oil'].contains(kind) && files.isEmpty) {
      notify(context, _t('أرفق صورة العداد أو الفاتورة', 'Attach odometer photo or invoice'));
      return;
    }
    setState(() => saving = true);
    try {
      final attachments = files.map((f) {
        final mime = switch (f.extension?.toLowerCase()) {
          'pdf' => 'application/pdf',
          'webp' => 'image/webp',
          'png' => 'image/png',
          _ => 'image/jpeg',
        };
        return {
          'name': f.name,
          'mime': mime,
          'data': 'data:$mime;base64,${base64Encode(f.bytes!)}',
        };
      }).toList();
      final base = "vehicles/${widget.car?['id']}",
          path = switch (kind) {
            'new' => 'vehicles',
            'assignment' || 'review' || 'settings' || 'edit' || 'delete' || 'mileage' || 'archive' => '$base/$kind',
            _ => '$base/events',
          };
      final payload = <String, dynamic>{
        ...values,
        'id': requestId,
        'kind': kind,
        'assignee': assignee,
        'event': widget.event,
        if (kind == 'maintenance') 'category': category,
        'files': attachments,
        if (['new', 'edit'].contains(kind) && attachments.isNotEmpty)
          'contract': attachments.first,
        if (kind == 'archive') 'archived': widget.car?['archived_at'] == null,
      };
      await widget.session.api.json(path, method: 'POST', body: payload);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) notify(context, issue(context, e));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext c) { return Form(
    key: formKey,
    child: ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        if (kind == 'edit') ...[
          field('make', _t('نوع السيارة', 'Make'), initial: widget.car?['make']),
          field('model', _t('الموديل', 'Model'), initial: widget.car?['model']),
          field('plate', _t('رقم اللوحة', 'Plate number'), initial: widget.car?['plate']),
          field('vin', _t('رقم الهيكل', 'VIN'), initial: widget.car?['vin']),
        ],
        if (kind == 'mileage') ...[
          field('km', _t('قراءة العداد الصحيحة', 'Correct odometer reading'), number: true, initial: widget.car?['km']),
          field('oil_km', _t('عداد آخر تغيير زيت', 'Odometer at last oil change'), number: true, required: false, initial: widget.car?['oil_km']),
        ],
        if (kind == 'delete') ...[
          Text(_t('حذف نهائي لا يمكن التراجع عنه، وسيُحذف سجل السيارة ومرفقاتها. اكتب رقم اللوحة للتأكيد.', 'Permanent deletion cannot be undone; history and attachments will be deleted. Type the plate to confirm.')),
          SizedBox(height: 10),
          field('confirm_plate', _t('رقم اللوحة للتأكيد', 'Plate to confirm')),
        ],
        if (kind == 'archive')
          Text(widget.car?['archived_at'] != null
              ? _t('إلغاء أرشفة السيارة وإعادتها للقوائم؟', 'Unarchive this vehicle and return it to lists?')
              : _t('أرشفة السيارة وإخفاؤها من القوائم والتنبيهات؟', 'Archive this vehicle and hide it from lists and alerts?')),
        if (kind == 'new') ...[
          field('make', _t('نوع السيارة', 'Make')),
          field('model', _t('الموديل', 'Model')),
          field('plate', _t('رقم اللوحة', 'Plate number')),
          field('vin', _t('رقم الهيكل', 'VIN')),
          field('km', _t('العداد الحالي', 'Current odometer'), number: true),
          field(
            'oil_km',
            _t('عداد آخر تغيير معروف', 'Last known change odometer'),
            number: true,
            required: false,
          ),
        ],
        if (['new', 'settings'].contains(kind)) ...[
          field('insurer', _t('شركة التأمين', 'Insurer'), initial: widget.car?['insurer']),
          field(
            'insurance_end',
            _t('انتهاء التأمين', 'Insurance expiry'),
            date: true,
            initial: widget.car?['insurance_end'],
          ),
          field(
            'oil_interval',
            _t('فترة تغيير الزيت بالكيلومتر', 'Oil change interval (km)'),
            number: true,
            initial: widget.car?['oil_interval'] ?? 5000,
          ),
        ],
        if (['new', 'settings'].contains(kind)) ...[
          field(
            'oil_notice',
            _t('تنبيه الزيت قبل (كم)', 'Oil alert before (km)'),
            number: true,
            initial: widget.car?['oil_notice'] ?? 200,
          ),
          field(
            'insurance_notice',
            _t('تنبيه التأمين قبل (أيام)', 'Insurance alert before (days)'),
            number: true,
            initial: widget.car?['insurance_notice'] ?? 30,
          ),
        ],
        if (['assignment', 'new'].contains(kind))
          ListTile(
            title: Text(_t('المسند إليه', 'Assignee')),
            subtitle: Text(assigneeLabel),
            trailing: const Icon(Icons.person_search),
            onTap: person,
          ),
        if (['reading', 'oil'].contains(kind))
          field('km', _t('العداد', 'Odometer'), number: true),
        if (kind == 'oil') ...[
          field('date', _t('تاريخ التغيير', 'Change date'), date: true, initial: DateTime.now().toIso8601String().split('T').first),
          field('oil_type', _t('نوع الزيت', 'Oil type')),
          field('cost', _t('التكلفة', 'Cost'), number: true),
        ],
        if (kind == 'maintenance') ...[
          DropdownButton<String>(
            value: category,
            items: [
              for (final k in _categories.keys)
                DropdownMenuItem(value: k, child: Text(_categories[k]!)),
            ],
            onChanged: (s) => setState(() => category = s!),
          ),
          if (category == 'other') field('other', _t('نوع الصيانة الآخر', 'Other maintenance type')),
        ],
        if (['maintenance', 'fault', 'accident'].contains(kind))
          field('description', _t('التفاصيل', 'Details')),
        if (kind == 'review') field('response', _t('رد الإدارة', 'Admin reply')),
        if ([
          'new',
          'reading',
          'oil',
          'fault',
          'accident',
          'maintenance',
          'edit',
        ].contains(kind))
          OutlinedButton.icon(
            onPressed: pick,
            icon: const Icon(Icons.attach_file),
            label: Text(
              files.isNotEmpty
                  ? files.map((f) => f.name).join('، ')
                  : switch (kind) {
                      'new' || 'edit' => _t('عقد السيارة (اختياري)', 'Vehicle contract (optional)'),
                      'reading' => _t('صورة العداد', 'Odometer photo'),
                      'oil' => _t('فاتورة الزيت', 'Oil invoice'),
                      _ => _t('إرفاق صور', 'Attach photos'),
                    },
            ),
          ),
        FilledButton(
          onPressed: saving ? null : submit,
          child: Text(saving ? (Localizations.localeOf(c).languageCode == 'ar' ? 'جارٍ الحفظ…' : 'Saving…') : (Localizations.localeOf(c).languageCode == 'ar' ? 'حفظ' : 'Save')),
        ),
      ],
    ),
  );
  }
}

class VehiclePeople extends StatefulWidget {
  const VehiclePeople({super.key, required this.api});
  final Api api;
  @override
  State<VehiclePeople> createState() => _VehiclePeopleState();
}

class _VehiclePeopleState extends State<VehiclePeople> {
  late Future<dynamic> people;
  Future<dynamic> search(String q) =>
      widget.api.uncachedJson('vehicles/people', query: {'q': q});
  @override
  void initState() {
    super.initState();
    people = search('');
  }

  @override
  Widget build(BuildContext c) { return Column(
    children: [
      TextField(
        decoration: InputDecoration(labelText: _t('بحث بالاسم', 'Search by name')),
        onSubmitted: (q) => setState(() => people = search(q)),
      ),
      ListTile(
        title: Text(_t('بدون إسناد', 'Unassigned')),
        onTap: () => Navigator.pop(c, {'id': null, 'name': _t('بدون إسناد', 'Unassigned')}),
      ),
      Expanded(
        child: FutureBuilder<dynamic>(
          future: people,
          builder: (c, s) {
            if (s.hasError) return Text(issue(c, s.error!));
            if (!s.hasData)
              return const Center(child: CircularProgressIndicator());
            return ListView(
              children: [
                for (final p in s.data)
                  ListTile(
                    title: Text(p['name']),
                    onTap: () => Navigator.pop(c, p),
                  ),
              ],
            );
          },
        ),
      ),
    ],
  );
  }
}
