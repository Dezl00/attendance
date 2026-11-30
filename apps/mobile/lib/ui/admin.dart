import 'vehicles.dart';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import '../data/api.dart';
import '../data/session.dart';
import '../i18n.dart';
import 'account.dart';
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

class Admin extends StatelessWidget {
  const Admin({super.key, required this.session});
  final Session session;
  @override
  Widget build(BuildContext context) => Pane(
    onRefresh: session.refresh,
    children: [
      _Dashboard(session: session),
      Text(
        t(context, 'Quick actions'),
        style: Theme.of(context).textTheme.titleMedium,
      ),
      const SizedBox(height: 12),
      Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          FilledButton.icon(
            onPressed: () => showPage(
              context,
              'Leave requests',
              LeaveReviewsPage(session: session),
            ),
            icon: const Icon(Icons.event_note_outlined),
            label: Text(t(context, 'Leave requests')),
          ),
          FilledButton.tonalIcon(
            onPressed: () =>
                showPage(context, 'Employees', Directory(session: session)),
            icon: const Icon(Icons.people_outline),
            label: Text(t(context, 'Employees')),
          ),
          FilledButton.tonalIcon(
            onPressed: () =>
                showPage(context, 'Projects', Projects(session: session)),
            icon: const Icon(Icons.apartment_outlined),
            label: Text(t(context, 'Projects')),
          ),
          FilledButton.tonalIcon(
            onPressed: () =>
                showPage(context, 'Reports', Reports(session: session)),
            icon: const Icon(Icons.bar_chart_rounded),
            label: Text(t(context, 'Reports')),
          ),
        ],
      ),
      const SizedBox(height: 20),
    ],
  );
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
              'Administrators',
              Icons.admin_panel_settings_outlined,
              Directory(session: session, administrators: true),
            ),
            _go(
              context,
              'السيارات',
              Icons.directions_car_outlined,
              Vehicles(session: session),
            ),
            _go(
              context,
              'Projects',
              Icons.apartment_outlined,
              Projects(session: session),
            ),
            _go(
              context,
              'Pending reviews',
              Icons.rule_folder_outlined,
              Reviews(session: session),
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
    final stats = <String>[
      'employees',
      'checked_in',
      'absent',
      'pending',
      if (s['late'] != null) 'late',
    ];
    final colors = [
      const Color(0xff1765ad),
      const Color(0xff167548),
      const Color(0xff7054b5),
      const Color(0xffb86d16),
    ];
    final allTrend = (data!['trend'] as List).cast<Json>();
    final trend = allTrend
        .skip(allTrend.length > 7 ? allTrend.length - 7 : 0)
        .toList();
    final peak = trend
        .map((row) => (row['count'] as num?)?.toInt() ?? 0)
        .fold<int>(1, (max, count) => count > max ? count : max);
    double fraction(String stat) {
      final total =
          (s[stat == 'pending'
                  ? 'total_events'
                  : stat == 'late'
                  ? 'checked_in'
                  : stat == 'employees'
                  ? 'employees'
                  : 'active']
              as num?) ??
          0;
      return total == 0
          ? 0
          : (((s[stat == 'employees' ? 'active' : stat] as num?) ?? 0) / total)
                .clamp(0, 1)
                .toDouble();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(
            latinDigits(MaterialLocalizations.of(c).formatFullDate(riyadh())),
            textAlign: TextAlign.start,
            style: Theme.of(c).textTheme.titleMedium,
          ),
        ),
        LayoutBuilder(
          builder: (c, constraints) {
            final columns = constraints.maxWidth > 600 ? 4 : 2;
            final width = (constraints.maxWidth - 12 * (columns - 1)) / columns;
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (var i = 0; i < stats.length; i++)
                  Container(
                    width: width,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: colors[i % colors.length].withValues(alpha: .09),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          t(
                            c,
                            stats[i] == 'checked_in'
                                ? 'Check in'
                                : stats[i] == 'pending'
                                ? 'Pending reviews'
                                : stats[i] == 'late'
                                ? 'Late employees'
                                : stats[i],
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '${s[stats[i]] ?? 0}',
                          style: Theme.of(c).textTheme.headlineMedium?.copyWith(
                            color: colors[i % colors.length],
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 6),
                        LinearProgressIndicator(
                          value: fraction(stats[i]),
                          color: colors[i % colors.length],
                          borderRadius: BorderRadius.circular(4),
                        ),
                        Text(
                          '${(fraction(stats[i]) * 100).round()}% ${stats[i] == 'employees' ? t(c, 'Active') : ''}',
                          style: Theme.of(c).textTheme.labelSmall,
                        ),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 16),
        Panel(
          children: [
            Text(
              t(c, 'Attendance trend'),
              style: Theme.of(c).textTheme.titleMedium,
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 112,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final row in trend)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            Text(
                              '${row['count'] ?? 0}',
                              style: Theme.of(c).textTheme.labelSmall,
                            ),
                            const SizedBox(height: 4),
                            Expanded(
                              child: Align(
                                alignment: Alignment.bottomCenter,
                                child: FractionallySizedBox(
                                  widthFactor: .65,
                                  heightFactor:
                                      (((row['count'] as num?)?.toDouble() ??
                                                  0) /
                                              peak)
                                          .clamp(.025, 1.0),
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: Theme.of(c).colorScheme.primary,
                                      borderRadius: BorderRadius.circular(5),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              (row['day'] as String).substring(8),
                              style: Theme.of(c).textTheme.labelSmall,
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
        Panel(
          children: [
            Text(
              t(c, 'Attendance overview'),
              style: Theme.of(c).textTheme.titleMedium,
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                SizedBox.square(
                  dimension: 90,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      SizedBox.expand(
                        child: CircularProgressIndicator(
                          value:
                              ((s['checked_in'] as num) /
                                      ((s['active'] as num) > 0
                                          ? s['active']
                                          : 1))
                                  .clamp(0, 1)
                                  .toDouble(),
                          strokeWidth: 9,
                          backgroundColor: Theme.of(
                            c,
                          ).colorScheme.surfaceContainerHighest,
                          color: const Color(0xff167548),
                        ),
                      ),
                      Text(
                        '${((s['checked_in'] as num) / ((s['active'] as num) > 0 ? s['active'] : 1) * 100).clamp(0, 100).round()}%',
                        style: Theme.of(c).textTheme.titleLarge,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 24),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        t(c, 'Attendance rate'),
                        style: Theme.of(c).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '${s['checked_in']} / ${s['active']} ${t(c, 'Employees')}',
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
        Panel(
          children: [
            Text(t(c, 'Projects'), style: Theme.of(c).textTheme.titleMedium),
            for (final row in (data!['projects'] as List).cast<Json>())
              detail(c, row['name'].toString(), row['count']),
          ],
        ),
      ],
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
  });
  final Session session;
  final String path, summary;
  final Json row;
  final IconData icon;
  final VoidCallback edit, reload;
  final bool editable, protected;
  final bool trackAttendance;
  @override
  State<_ManagementCard> createState() => _ManagementCardState();
}

class _ManagementCardState extends State<_ManagementCard> {
  bool busy = false;
  bool? pendingActive;
  bool? pendingAttendance;
  Future<void> change({bool? active,bool? attendanceEnabled}) async {
    if (busy) return;
    setState(() {
      busy = true;
      pendingActive = active;
      pendingAttendance = attendanceEnabled;
    });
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
      await widget.session.api.json(
        '${widget.path}/${widget.row['id']}',
        method: active == null && attendanceEnabled == null ? 'DELETE' : 'PATCH',
        body: active != null ? {'active': active} : attendanceEnabled != null ? {'attendance_enabled': attendanceEnabled} : {},
      );
      if (mounted) {
        if (active != null) widget.row['active'] = active;
        if (attendanceEnabled != null) widget.row['attendance_enabled'] = attendanceEnabled;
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
  Widget build(BuildContext c) => Panel(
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
          Semantics(label: t(c, 'Login access'), child: Switch(
            value: pendingActive ?? (widget.row['active'] == true),
            onChanged: busy || widget.protected || widget.row['account_ready'] != true ? null : (v) => change(active: v),
          )),
          if (widget.trackAttendance) Semantics(label:t(c,'Attendance tracking'),child:Switch(
            value:pendingAttendance??(widget.row['attendance_enabled']!=false),
            onChanged:busy||widget.protected?null:(v)=>change(attendanceEnabled:v),
          )),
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
  int revision = 0;
  String search = '', job = '';
  bool withoutLogin = false;
  Session get session => widget.session;
  @override
  Widget build(BuildContext c) {
    final label = widget.administrators ? 'Administrators' : 'Employees';
    void edit([Json? row]) => showPage(
      c,
      row == null
          ? (widget.administrators ? 'Add administrator' : 'Add employee')
          : 'Edit',
      PersonEditor(
        session: session,
        adminRole: widget.administrators,
        person: row,
        reload: () {
          if (mounted) setState(() => revision++);
        },
      ),
    );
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
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 960),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        decoration: InputDecoration(
                          hintText: t(c, 'Name or phone number'),
                          prefixIcon: const Icon(Icons.search),
                        ),
                        onChanged: (s) => setState(() => search = s),
                      ),
                    ),
                    const SizedBox(width: 8),
                    DropdownButton<String>(
                      value: job,
                      items: [
                        for (final value in [
                          '',
                          'worker',
                          'supervisor',
                          'engineer',
                          'administrative',
                        ])
                          DropdownMenuItem(
                            value: value,
                            child: Text(
                              t(c, value.isEmpty ? 'All job types' : value),
                              style: Theme.of(c).textTheme.bodyMedium,
                            ),
                          ),
                      ],
                      onChanged: (value) => setState(() => job = value ?? ''),
                    ),
                    if (!widget.administrators) ...[
                      const SizedBox(width: 6),
                      FilterChip(selected:withoutLogin,label:Text(t(c,'Accounts without login')),onSelected:(value)=>setState(()=>withoutLogin=value)),
                    ],
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            child: RemoteList(
              key: ValueKey(revision),
              api: session.api,
              path: 'employees',
              loadAllPages: true,
              responsiveCards: true,
              matches: (row) =>
                  (job.isEmpty || row['employee_type'] == job) &&
                  (!withoutLogin || row['account_ready'] != true) &&
                  matchesEmployee(row, search),
              query: {'role': widget.administrators ? 'admin' : 'employee'},
              builder: (c, row, reload) => _ManagementCard(
                key: ValueKey(row['id']),
                session: session,
                path: 'employees',
                row: row,
                summary: [
                  if (row['employee_type'] != null) t(c, row['employee_type']),
                  if (row['phone'] != null)
                    row['phone']
                  else if (row['account_ready'] != true)
                    t(c, 'No login account'),
                ].whereType<String>().join(' · '),
                icon: widget.administrators
                    ? Icons.admin_panel_settings_outlined
                    : Icons.person_outline,
                protected: row['role'] == 'owner' || row['id'] == session.owner,
                trackAttendance: !widget.administrators,
                editable: row['role'] != 'owner' || row['id'] == session.owner,
                edit: () => edit(row),
                reload: reload,
              ),
            ),
          ),
        ],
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
    await widget.session.api.json(
      widget.person == null ? 'employees' : 'employees/${widget.person!['id']}',
      method: widget.person == null ? 'POST' : 'PATCH',
      body: body,
    );
    widget.reload();
    if (c.mounted) Navigator.pop(c);
  }

  Future<void> attachContract() async {
    if (widget.person == null) return;
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pdf', 'doc', 'docx'],
      withData: true,
    );
    if (result == null || result.files.isEmpty) return;
    final file = result.files.single,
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
      'docx' =>
        'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      _ => '',
    };
    if (mime.isEmpty) return;
    await widget.session.api.json(
      'employees/${widget.person!['id']}/contract',
      method: 'POST',
      body: {
        'file_name': file.name,
        'file_type': mime,
        'file_data': 'data:$mime;base64,${base64Encode(bytes)}',
      },
    );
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
    body: Pane(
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
                        RegExp(
                          r'^\+?[0-9 ()-]{8,34}$',
                        ).hasMatch((value ?? '').trim())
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
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: active,
                title: Text(t(c, 'Active')),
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
                  label: Text(
                    widget.person!['contract_file_name'] ??
                        t(c, 'Attach contract'),
                  ),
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
        responsiveCards: true,
        paginate: false,
        builder: (c, row, reload) => _ManagementCard(
          key: ValueKey(row['id']),
          session: session,
          path: 'projects',
          row: row,
          summary: "${row['code']} · ${row['region']}",
          icon: Icons.apartment_outlined,
          edit: () => edit(row),
          reload: reload,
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
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: active,
                title: Text(t(c, 'Active')),
                onChanged: (x) => setState(() => active = x),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class Reviews extends StatelessWidget {
  const Reviews({super.key, required this.session});
  final Session session;
  @override
  Widget build(BuildContext c) => RemoteList(
    api: session.api,
    path: 'events?review=1',
    builder: (c, row, reload) => Panel(
      children: [
        Text(
          '${t(c, row['kind'])} · ${row['name']}',
          style: Theme.of(c).textTheme.titleMedium,
        ),
        Status(row['status']),
        detail(c, 'Location accuracy', row['accuracy']),
        detail(c, 'Reason', row['reason']),
        if (row['status'] == 'review')
          Wrap(
            spacing: 10,
            children: [
              for (final approve in [true, false])
                Submit(
                  label: approve ? 'Approve' : 'Reject',
                  action: () async {
                    final reason = await reviewReason(
                      c,
                      approve ? 'Approve' : 'Reject',
                    );
                    if (reason == null) return;
                    await session.api.json(
                      'events/${row['id']}/review',
                      method: 'POST',
                      body: {'approve': approve, 'reason': reason},
                    );
                    reload();
                    await session.refresh();
                  },
                ),
            ],
          ),
      ],
    ),
  );
}

class DeviceDirectory extends StatefulWidget implements OwnPageHeader {
  const DeviceDirectory({super.key, required this.session});
  final Session session;
  @override
  State<DeviceDirectory> createState() => _DeviceDirectoryState();
}

class _DeviceDirectoryState extends State<DeviceDirectory> {
  Json? person;
  Future<void> pick() async {
    final row = await pickRow(
      context,
      widget.session,
      'employees',
      'Employee',
      (r) => "${r['name']}",
      query: const {'role': 'employee'},
    );
    if (mounted && row != null) setState(() => person = row);
  }

  @override
  Widget build(BuildContext c) => person != null
      ? Devices(
          key: ValueKey(person!['id']),
          session: widget.session,
          employee: person!['id'],
          name: person!['name'],
          pick: pick,
        )
      : Scaffold(
          appBar: pageHeader(
            c,
            'Devices and sessions',
            actions: [
              IconButton(
                tooltip: t(c, 'Select employee'),
                onPressed: pick,
                icon: const Icon(Icons.filter_list),
              ),
            ],
          ),
          body: RemoteList(
            api: widget.session.api,
            path: 'employees',
            responsiveCards: true,
            query: const {'role': 'employee'},
            builder: (ctx, row, _) => Panel(
              children: [
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const CircleAvatar(
                    child: Icon(Icons.person_outline),
                  ),
                  title: Text(row['name']),
                  subtitle: Text(row['phone'] ?? ''),
                  trailing: const Icon(Icons.devices_outlined),
                  onTap: () => setState(() => person = row),
                ),
              ],
            ),
          ),
        );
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
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: p[item.$1] as bool,
                    title: Text(t(c, item.$2)),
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
        ],
      ),
    );
  }
}
