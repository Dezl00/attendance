import 'package:flutter/material.dart';
import '../data/api.dart';
import '../data/session.dart';
import '../i18n.dart';
import 'common.dart';
import 'employee.dart';

Future<Json?> pickRow(
  BuildContext context,
  Session session,
  String path,
  String title,
  String Function(Json) caption, {
  Map<String, String> query = const {},
}) {
  return showPage<Json>(
    context,
    title,
    RemoteList(
      api: session.api,
      path: path,
      query: query,
      loadAllPages: path == 'employees',
      loadingPlaceholder:
          path == 'employees' ? const Skeleton(rows: 4) : null,
      builder: (c, row, _) => ListTile(
        title: Text(caption(row)),
        onTap: () => Navigator.pop(c, row),
      ),
    ),
  );
}

class AdminRecords extends StatefulWidget implements OwnPageHeader {
  const AdminRecords({
    super.key,
    required this.session,
    required this.exceptions,
  });
  final Session session;
  final bool exceptions;
  @override
  State<AdminRecords> createState() => _AdminRecordsState();
}

class _AdminRecordsState extends State<AdminRecords> {
  int revision = 0;
  Future<void> add() async {
    final saved = await showPage<bool>(
      context,
      widget.exceptions ? 'Add exception' : 'Add adjustment',
      RecordEditor(session: widget.session, exceptions: widget.exceptions),
    );
    if (saved == true && mounted) setState(() => revision++);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: pageHeader(
      context,
      widget.exceptions ? 'Exceptions' : 'Adjustments',
      actions: [
        HeaderAddButton(
          label: widget.exceptions ? 'Add exception' : 'Add adjustment',
          onPressed: add,
        ),
      ],
    ),
    body: RemoteList(
      key: ValueKey(revision),
      api: widget.session.api,
      path: widget.exceptions ? 'exceptions' : 'adjustments',
      builder: (c, row, reload) => Panel(
        children: [
          Text(row['name'], style: Theme.of(c).textTheme.titleMedium),
          detail(c, 'Type', t(c, row['kind'])),
          detail(
            c,
            'Date',
            row['work_day']?.toString().split('T').first ??
                stamp(row['created_at']),
          ),
          if (!widget.exceptions) ...[
            detail(c, 'Amount', row['amount']),
            Status(row['status']),
          ],
          Text(row['reason']),
          if (row['status'] == 'review')
            ReviewActions(
              session: widget.session,
              path: 'adjustments/${row['id']}/review',
              reload: reload,
            ),
        ],
      ),
    ),
  );
}

class RecordEditor extends StatefulWidget implements OwnPageHeader {
  const RecordEditor({
    super.key,
    required this.session,
    required this.exceptions,
  });
  final Session session;
  final bool exceptions;
  @override
  State<RecordEditor> createState() => _RecordEditorState();
}

class _RecordEditorState extends State<RecordEditor> {
  final reason = TextEditingController(),
      amount = TextEditingController(text: '0'),
      form = GlobalKey<FormState>();
  Json? employee, record;
  DateTime date = riyadh();
  late String kind = widget.exceptions ? 'leave' : 'overtime';
  @override
  void dispose() {
    reason.dispose();
    amount.dispose();
    super.dispose();
  }

  Future<void> chooseEmployee() async {
    final row = await pickRow(
      context,
      widget.session,
      'employees',
      'Employees',
      (r) => "${r['name']}",
    );
    if (row != null && mounted)
      setState(() {
        employee = row;
        record = null;
      });
  }

  Future<void> chooseRecord() async {
    final row = await pickRow(
      context,
      widget.session,
      'attendance/history',
      'Attendance',
      (r) => "${r['work_day']} · ${stamp(r['in_at'])}",
      query: {'employee': employee!['id']},
    );
    if (row != null && mounted) setState(() => record = row);
  }

  Future<void> save() async {
    if (!form.currentState!.validate()) return;
    final body = <String, dynamic>{'kind': kind, 'reason': reason.text.trim()};
    if (widget.exceptions) {
      body.addAll({'user_id': employee!['id'], 'work_day': dayKey(date)});
    } else {
      final value = double.tryParse(amount.text);
      if (value == null || !value.isFinite || value < 0)
        throw const Failure('invalid_fields');
      body.addAll({'record_id': record!['id'], 'amount': value});
    }
    await widget.session.api.json(
      widget.exceptions ? 'exceptions' : 'adjustments',
      method: 'POST',
      body: body,
    );
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext c) => Scaffold(
    appBar: pageHeader(
      c,
      widget.exceptions ? 'Add exception' : 'Add adjustment',
      actions: [
        Submit(
          label: 'Save',
          enabled: employee != null && (widget.exceptions || record != null),
          action: save,
        ),
      ],
    ),
    body: Pane(
      children: [
        Form(
          key: form,
          child: Panel(
            children: [
              ListTile(
                title: Text(t(c, 'Employee')),
                subtitle: Text(employee?['name'] ?? '—'),
                onTap: chooseEmployee,
              ),
              if (widget.exceptions)
                ListTile(
                  title: Text(t(c, 'Date')),
                  subtitle: Text(
                    latinDigits(dayKey(date)),
                    textDirection: TextDirection.ltr,
                  ),
                  onTap: () async {
                    final next = await showLatinDatePicker(
                      c,
                      initialDate: date,
                      firstDate: DateTime(2020),
                      lastDate: DateTime(riyadh().year + 3),
                    );
                    if (next != null && mounted) setState(() => date = next);
                  },
                )
              else
                ListTile(
                  title: Text(t(c, 'Attendance')),
                  subtitle: Text(record?['work_day'] ?? '—'),
                  onTap: employee == null ? null : chooseRecord,
                ),
              DropdownButtonFormField(
                initialValue: kind,
                decoration: InputDecoration(labelText: t(c, 'Type')),
                items: [
                  for (final key
                      in widget.exceptions
                          ? ['leave', 'friday_work']
                          : ['overtime', 'deduction', 'warning'])
                    DropdownMenuItem(value: key, child: Text(t(c, key))),
                ],
                onChanged: (v) => setState(() => kind = v!),
              ),
              if (!widget.exceptions)
                field(
                  c,
                  amount,
                  'Amount',
                  keyboard: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                ),
              field(c, reason, 'Reason', lines: 3),
            ],
          ),
        ),
      ],
    ),
  );
}
