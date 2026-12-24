import '../i18n.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:uuid/uuid.dart';
import '../data/api.dart';
import '../data/session.dart';
import 'attachment_viewer.dart';
import 'common.dart';

const _states = {
  'ok': 'سليم',
  'near': 'قرب',
  'late': 'متأخر',
  'unknown': 'تحتاج بيانات',
};
const _actions = {
  'reading': 'قراءة العداد',
  'maintenance': 'طلب صيانة',
  'fault': 'بلاغ عطل',
  'accident': 'بلاغ حادث',
  'oil': 'تغيير الزيت',
  'assignment': 'إسناد السيارة',
  'settings': 'إعدادات السيارة',
  'new': 'إضافة سيارة',
  'review': 'رد الإدارة',
};
const _categories = {
  'tires': 'كفرات',
  'battery': 'بطارية',
  'brakes': 'فرامل',
  'oil': 'زيت',
  'other': 'أخرى',
};
Color _color(String? s) => switch (s) {
  'ok' => const Color(0xff196c47),
  'near' => const Color(0xff985400),
  'late' => const Color(0xffab302e),
  _ => Colors.grey,
};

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
  late Future<dynamic> list;
  Future<dynamic> load() => widget.session.api.uncachedJson(
    'vehicles',
    query: {
      'page': '$page',
      'state': state,
      'insurance': insurance,
      'oil': oil,
    },
  );
  @override
  void initState() {
    super.initState();
    list = load();
  }

  void reload() => setState(() => list = load());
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
          padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.paddingOf(c).bottom),
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (widget.session.admin)
                  IconButton(
                    tooltip: 'إضافة سيارة',
                    icon: const Icon(Icons.add),
                    onPressed: () async {
                      if (await showPage<bool>(
                                c,
                                'إضافة سيارة',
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
                  for (final k in ['ok', 'near', 'late'])
                    Expanded(
                      child: Container(
                        height: 58,
                        margin: const EdgeInsetsDirectional.only(end: 7),
                        decoration: BoxDecoration(
                          color: _color(k),
                          borderRadius: BorderRadius.circular(15),
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                _states[k]!,
                                maxLines: 1,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                            Text(
                              '${data['counts'][k] ?? 0}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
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
                                    choices[value] ?? 'الكل',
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
                        'حالة السيارة',
                        state,
                        Icons.directions_car_outlined,
                        const {
                          'all': 'الكل',
                          'ok': 'سليم',
                          'near': 'قرب',
                          'late': 'متأخر',
                        },
                        (value) => apply(() => state = value),
                      ),
                      const SizedBox(width: 6),
                      menu(
                        'التأمين',
                        insurance,
                        Icons.verified_user_outlined,
                        const {
                          'all': 'الكل',
                          'expired': 'منتهي',
                          'near': 'قارب',
                          'valid': 'ساري',
                        },
                        (value) => apply(() => insurance = value),
                      ),
                      const SizedBox(width: 6),
                      menu(
                        'تغيير الزيت',
                        oil,
                        Icons.oil_barrel_outlined,
                        const {
                          'all': 'الكل',
                          'unknown': 'غير محدد',
                          'late': 'متأخر',
                          'near': 'قارب',
                          'ok': 'سليم',
                        },
                        (value) => apply(() => oil = value),
                      ),
                    ],
                  );
                },
              ),
            ],
            for (final car in rows)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.directions_car_outlined),
                  title: Text('${car['make']} ${car['model']}'),
                  subtitle: Text(
                    '${car['plate']} · ${car['assignee_name'] ?? 'بدون إسناد'}',
                  ),
                  trailing: Chip(
                    label: Text(
                      _states[car['state']] ?? '',
                      style: TextStyle(color: _color(car['state'])),
                    ),
                  ),
                  onTap: () async {
                    await showPage(
                      c,
                      car['plate'],
                      VehicleDetail(session: widget.session, initial: car),
                    );
                    if (mounted) reload();
                  },
                ),
              ),
            if (rows.isEmpty)
              const Center(child: Text('لا توجد سيارات مطابقة')),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                if (page > 1)
                  TextButton(
                    onPressed: () {
                      page--;
                      reload();
                    },
                    child: const Text('السابق'),
                  ),
                if (data['more'] == true)
                  TextButton(
                    onPressed: () {
                      page++;
                      reload();
                    },
                    child: const Text('التالي'),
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
  Future<dynamic> load() => widget.session.api.uncachedJson(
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
    final result = await showPage<bool>(
      context,
      _actions[kind]!,
      VehicleForm(session: widget.session, kind: kind, car: car, event: event),
    );
    if (result != true || !mounted) return;
    try {
      final updated = await widget.session.api.uncachedJson(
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

  @override
  Widget build(BuildContext c) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      Text(
        "${car['make']} ${car['model']}",
        style: Theme.of(c).textTheme.headlineSmall,
      ),
      Text(
        "رقم الهيكل · ${car['vin']}\nالتأمين · ${car['insurer']} · ${car['insurance_end']}\nالعداد · ${car['km']} كم\nتغيير الزيت القادم · ${car['oil_km'] == null ? '—' : car['oil_km'] + car['oil_interval']}\nالقراءة القادمة · ${car['reading_due']}",
      ),
      if (widget.session.admin && car['contract_name'] != null)
        TextButton(
          onPressed: () => openAppAttachment(
            c,
            widget.session.api,
            "vehicles/${car['id']}/contract",
            car['contract_name'],
          ),
          child: const Text('عرض العقد'),
        ),
      Wrap(
        spacing: 6,
        children: [
          for (final k in [
            'reading',
            'maintenance',
            'fault',
            'accident',
            if (widget.session.admin) ...['oil', 'assignment', 'settings'],
          ])
            OutlinedButton(onPressed: () => form(k), child: Text(_actions[k]!)),
        ],
      ),
      FutureBuilder<dynamic>(
        future: events,
        builder: (ctx, s) {
          if (s.hasError) return Text(issue(c, s.error!));
          if (!s.hasData) return const LinearProgressIndicator();
          final rows = (s.data as List).cast<Json>();
          return Column(
            children: [
              for (final r in rows)
                Card(
                  child: ListTile(
                    title: Text(_actions[r['kind']] ?? ''),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          [
                            r['created_at'].toString().split('T').first,
                            _categories[r['details']['category']],
                            r['details']['other'],
                            r['details']['description'],
                            r['details']['km'],
                            r['details']['oil_type'],
                            r['details']['cost'],
                            r['response'],
                          ].where((v) => v != null).join(' · '),
                        ),
                        for (final file in r['files'])
                          TextButton(
                            onPressed: () => openAppAttachment(
                              c,
                              widget.session.api,
                              "vehicles/${car['id']}/files/$file",
                              'المرفق',
                            ),
                            child: const Text('عرض المرفق'),
                          ),
                        if (widget.session.admin && r['status'] == 'open')
                          TextButton(
                            onPressed: () => form('review', r['id']),
                            child: const Text('الرد وإغلاق الطلب'),
                          ),
                      ],
                    ),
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
                      child: const Text('السابق'),
                    ),
                  if (rows.length == 30)
                    TextButton(
                      onPressed: () => setState(() {
                        page++;
                        events = load();
                      }),
                      child: const Text('التالي'),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    ],
  );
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
  String get kind => widget.kind;
  List<PlatformFile> files = [];
  bool saving = false;
  late String category;
  String? assignee;
  String assigneeLabel = 'بدون إسناد';
  @override
  void initState() {
    super.initState();
    category = 'tires';
    assignee = widget.car?['assignee'];
    assigneeLabel = widget.car?['assignee_name'] ?? assigneeLabel;
  }

  Widget field(
    String key,
    String title, {
    bool number = false,
    bool required = true,
    Object? initial,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: TextFormField(
      key: ValueKey(key),
      initialValue: initial?.toString(),
      decoration: InputDecoration(labelText: title),
      keyboardType: number
          ? const TextInputType.numberWithOptions(decimal: true)
          : null,
      validator: (v) {
        if ((v ?? '').trim().isEmpty) return required ? 'مطلوب' : null;
        if (number && num.tryParse(v!) == null) return 'أدخل رقمًا';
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
        notify(context, 'أقصى حجم إجمالي 3.2 ميجابايت');
        return;
      }
      setState(() => files = p.files);
    }
  }

  Future<void> person() async {
    final p = await showPage<Json>(
      context,
      'اختيار المسند إليه',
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
      notify(context, 'أرفق صورة العداد أو الفاتورة');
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
            'assignment' || 'review' || 'settings' => '$base/$kind',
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
        if (kind == 'new' && attachments.isNotEmpty)
          'contract': attachments.first,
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
  Widget build(BuildContext c) => Form(
    key: formKey,
    child: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (kind == 'new') ...[
          field('make', 'نوع السيارة'),
          field('model', 'الموديل'),
          field('plate', 'رقم اللوحة'),
          field('vin', 'رقم الهيكل'),
          field('km', 'العداد الحالي', number: true),
          field(
            'oil_km',
            'عداد آخر تغيير معروف',
            number: true,
            required: false,
          ),
        ],
        if (['new', 'settings'].contains(kind)) ...[
          field('insurer', 'شركة التأمين', initial: widget.car?['insurer']),
          field(
            'insurance_end',
            'انتهاء التأمين (YYYY-MM-DD)',
            initial: widget.car?['insurance_end'],
          ),
          field(
            'oil_interval',
            'فترة تغيير الزيت بالكيلومتر',
            number: true,
            initial: widget.car?['oil_interval'] ?? 5000,
          ),
        ],
        if (['new', 'settings'].contains(kind)) ...[
          field(
            'oil_notice',
            'تنبيه الزيت قبل (كم)',
            number: true,
            initial: widget.car?['oil_notice'] ?? 200,
          ),
          field(
            'insurance_notice',
            'تنبيه التأمين قبل (أيام)',
            number: true,
            initial: widget.car?['insurance_notice'] ?? 30,
          ),
        ],
        if (['assignment', 'new'].contains(kind))
          ListTile(
            title: const Text('المسند إليه'),
            subtitle: Text(assigneeLabel),
            trailing: const Icon(Icons.person_search),
            onTap: person,
          ),
        if (['reading', 'oil'].contains(kind))
          field('km', 'العداد', number: true),
        if (kind == 'oil') ...[
          field('date', 'تاريخ التغيير (YYYY-MM-DD)'),
          field('oil_type', 'نوع الزيت'),
          field('cost', 'التكلفة', number: true),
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
          if (category == 'other') field('other', 'نوع الصيانة الآخر'),
        ],
        if (['maintenance', 'fault', 'accident'].contains(kind))
          field('description', 'التفاصيل'),
        if (kind == 'review') field('response', 'رد الإدارة'),
        if ([
          'new',
          'reading',
          'oil',
          'fault',
          'accident',
          'maintenance',
        ].contains(kind))
          OutlinedButton.icon(
            onPressed: pick,
            icon: const Icon(Icons.attach_file),
            label: Text(
              files.isNotEmpty
                  ? files.map((f) => f.name).join('، ')
                  : switch (kind) {
                      'new' => 'عقد السيارة (اختياري)',
                      'reading' => 'صورة العداد',
                      'oil' => 'فاتورة الزيت',
                      _ => 'إرفاق صور',
                    },
            ),
          ),
        FilledButton(
          onPressed: saving ? null : submit,
          child: Text(saving ? 'جارٍ الحفظ…' : 'حفظ'),
        ),
      ],
    ),
  );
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
  Widget build(BuildContext c) => Column(
    children: [
      TextField(
        decoration: const InputDecoration(labelText: 'بحث بالاسم'),
        onSubmitted: (q) => setState(() => people = search(q)),
      ),
      ListTile(
        title: const Text('بدون إسناد'),
        onTap: () => Navigator.pop(c, {'id': null, 'name': 'بدون إسناد'}),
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
