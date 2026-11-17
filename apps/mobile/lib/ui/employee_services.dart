import 'package:flutter/material.dart';
import '../data/api.dart';
import '../data/session.dart';
import '../i18n.dart';
import 'common.dart';

class ComplaintsPage extends StatefulWidget {
  const ComplaintsPage({super.key, required this.session});
  final Session session;
  @override
  State<ComplaintsPage> createState() => _ComplaintsPageState();
}

class _ComplaintsPageState extends State<ComplaintsPage> {
  final form = GlobalKey<FormState>(),
      subject = TextEditingController(),
      message = TextEditingController();
  int revision = 0;
  @override
  void dispose() {
    subject.dispose();
    message.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RemoteList(
    key: ValueKey(revision),
    api: widget.session.api,
    path: widget.session.admin ? 'complaints?all=1' : 'complaints',
    header: widget.session.admin
        ? []
        : [
            Panel(
              children: [
                Form(
                  key: form,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        t(context, 'New complaint'),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 12),
                      field(context, subject, 'Subject'),
                      field(context, message, 'Complaint details', lines: 4),
                      Submit(
                        label: 'Send complaint',
                        action: () async {
                          if (!form.currentState!.validate()) return;
                          await widget.session.api.json(
                            'complaints',
                            method: 'POST',
                            body: {
                              'subject': subject.text.trim(),
                              'message': message.text.trim(),
                            },
                          );
                          subject.clear();
                          message.clear();
                          if (mounted) {
                            setState(() => revision++);
                            notify(
                              context,
                              t(context, 'Complaint sent'),
                              error: false,
                            );
                          }
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
    builder: (context, row, reload) => Panel(
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                row['subject']?.toString() ?? '—',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            Status(row['status']?.toString() ?? 'review'),
          ],
        ),
        if (widget.session.admin)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(row['name']?.toString() ?? '—'),
          ),
        const SizedBox(height: 10),
        Text(row['message']?.toString() ?? ''),
        if (row['response'] != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text('${t(context, 'Response')}: ${row['response']}'),
          ),
        if (widget.session.admin && row['status'] == 'review')
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: OutlinedButton(
              onPressed: () async {
                final response = await reviewReason(context, 'Response');
                if (response == null || !context.mounted) return;
                final resolve = await showDialog<bool>(
                  context: context,
                  builder: (c) => AlertDialog(
                    title: Text(t(c, 'Review complaint')),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(c, false),
                        child: Text(t(c, 'Reject')),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(c, true),
                        child: Text(t(c, 'Resolve')),
                      ),
                    ],
                  ),
                );
                if (resolve == null) return;
                try {
                  await widget.session.api.json(
                    'complaints/${row['id']}/review',
                    method: 'POST',
                    body: {'resolve': resolve, 'response': response},
                  );
                  reload();
                } catch (e) {
                  if (context.mounted) notify(context, issue(context, e));
                }
              },
              child: Text(t(context, 'Review complaint')),
            ),
          ),
      ],
    ),
  );
}

class SalariesPage extends StatefulWidget {
  const SalariesPage({super.key, required this.session});
  final Session session;
  @override
  State<SalariesPage> createState() => _SalariesPageState();
}

class _SalariesPageState extends State<SalariesPage> {
  final form = GlobalKey<FormState>(),
      amount = TextEditingController(),
      note = TextEditingController(),
      employeeSearch = TextEditingController();
  List<Json> employees = [];
  String? employee;
  DateTime period = DateTime(riyadh().year, riyadh().month);
  int revision = 0;
  @override
  void initState() {
    super.initState();
    if (widget.session.admin) loadEmployees();
  }

  Future<void> loadEmployees() async {
    try {
      final data = asRows(
        await widget.session.api.json(
          'employees',
          query: {'q': employeeSearch.text.trim()},
        ),
      );
      if (mounted)
        setState(() {
          employees = data.where((r) => r['role'] == 'employee').toList();
          if (!employees.any((person) => person['id'] == employee))
            employee = null;
        });
    } catch (e) {
      if (mounted) notify(context, issue(context, e));
    }
  }

  @override
  void dispose() {
    amount.dispose();
    note.dispose();
    employeeSearch.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RemoteList(
    key: ValueKey(revision),
    api: widget.session.api,
    path: widget.session.admin ? 'salaries?all=1' : 'salaries',
    header: widget.session.admin
        ? [
            Panel(
              children: [
                Form(
                  key: form,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        t(context, 'Record salary'),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: employeeSearch,
                              decoration: InputDecoration(
                                labelText: t(context, 'Search employee'),
                              ),
                              onSubmitted: (_) => loadEmployees(),
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton(
                            onPressed: loadEmployees,
                            tooltip: t(context, 'Search employee'),
                          icon: const Icon(Icons.person_outline),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      DropdownButtonFormField<String>(
                        key: ValueKey(
                          employees.map((person) => person['id']).join(','),
                        ),
                        initialValue: employee,
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: t(context, 'Employee'),
                        ),
                        items: [
                          for (final person in employees)
                            DropdownMenuItem(
                              value: person['id']?.toString(),
                              child: Text(person['name']?.toString() ?? '—'),
                            ),
                        ],
                        onChanged: (value) => setState(() => employee = value),
                        validator: (value) =>
                            value == null ? t(context, 'Required') : null,
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: () async {
                          final result = await showLatinDatePicker(
                            context,
                            initialDate: period,
                            firstDate: DateTime(2020),
                            lastDate: DateTime(riyadh().year + 3),
                          );
                          if (result != null)
                            setState(
                              () =>
                                  period = DateTime(result.year, result.month),
                            );
                        },
                        icon: const Icon(Icons.calendar_month_outlined),
                        label: Text(
                          '${t(context, 'Period')}: ${period.year}-${period.month.toString().padLeft(2, '0')}',
                        ),
                      ),
                      const SizedBox(height: 10),
                      field(
                        context,
                        amount,
                        'Amount (SAR)',
                        keyboard: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                      ),
                      field(context, note, 'Note', required: false, lines: 2),
                      Submit(
                        label: 'Record salary',
                        action: () async {
                          if (!form.currentState!.validate()) return;
                          await widget.session.api.json(
                            'salaries',
                            method: 'POST',
                            body: {
                              'user_id': employee,
                              'period':
                                  '${period.year}-${period.month.toString().padLeft(2, '0')}',
                              'amount': amount.text.trim(),
                              'note': note.text.trim(),
                            },
                          );
                          amount.clear();
                          note.clear();
                          if (mounted) {
                            setState(() => revision++);
                            notify(
                              context,
                              t(context, 'Salary saved'),
                              error: false,
                            );
                          }
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ]
        : [],
    builder: (context, row, _) => Panel(
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                (row['period']?.toString() ?? '—').substring(0, 7),
                textDirection: TextDirection.ltr,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            Text(
              '${row['amount']} ${row['currency']}',
              textDirection: TextDirection.ltr,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ],
        ),
        if (widget.session.admin)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(row['name']?.toString() ?? '—'),
          ),
        if ((row['note']?.toString() ?? '').isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(row['note'].toString()),
          ),
      ],
    ),
  );
}
