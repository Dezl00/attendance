import 'package:flutter/material.dart';
import '../data/api.dart';
import '../data/session.dart';
import '../i18n.dart';
import 'common.dart';
import 'employee.dart';
import 'account_screen.dart';

class Account extends StatelessWidget {
  const Account({super.key, required this.session});
  final Session session;
  @override
  Widget build(BuildContext context) => AccountScreen(session: session);
}

class PasswordPage extends StatefulWidget {
  const PasswordPage({
    super.key,
    required this.session,
    this.requiredChange = false,
  });
  final Session session;
  final bool requiredChange;
  @override
  State<PasswordPage> createState() => _PasswordPageState();
}

class _PasswordPageState extends State<PasswordPage> {
  final old = TextEditingController(),
      password = TextEditingController(),
      form = GlobalKey<FormState>();
  @override
  void dispose() {
    old.dispose();
    password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final content = Pane(
      children: [
        Form(
          key: form,
          child: Panel(
            children: [
              if (widget.requiredChange) ...[
                Text(t(context, 'Choose a new password to continue.')),
                const SizedBox(height: 16),
              ],
              field(context, old, 'Current password', secret: true),
              TextFormField(
                controller: password,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  labelText: t(context, 'New password'),
                ),
                validator: (v) => (v?.length ?? 0) < 10
                    ? t(context, 'Enter at least 10 characters')
                    : null,
              ),
              const SizedBox(height: 20),
              Submit(
                label: 'Change password',
                action: () async {
                  if (!form.currentState!.validate()) return;
                  await widget.session.password(old.text, password.text);
                  if (!context.mounted) return;
                  if (!widget.requiredChange) Navigator.pop(context);
                },
              ),
            ],
          ),
        ),
      ],
    );
    return widget.requiredChange
        ? Scaffold(
            appBar: AppBar(title: const Text('Beyond Attendance')),
            body: SafeArea(child: content),
          )
        : content;
  }
}

class Devices extends StatefulWidget {
  const Devices({super.key, required this.session, this.employee});
  final Session session;
  final String? employee;
  @override
  State<Devices> createState() => _DevicesState();
}

class _DevicesState extends State<Devices> {
  Json? data;
  Object? error;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final result =
          await widget.session.api.json(
                widget.employee == null
                    ? 'me/devices'
                    : 'employees/${widget.employee}/devices',
              )
              as Json;
      if (mounted)
        setState(() {
          data = result;
          error = null;
        });
    } catch (e) {
      if (mounted) setState(() => error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (data == null && error == null) return const Skeleton();
    return Pane(
      onRefresh: load,
      children: [
        if (error != null) Hint(error!, retry: load),
        if (widget.employee != null)
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final action in ['revoke', 'unbind'])
                Submit(
                  label: action == 'revoke'
                      ? 'Revoke session'
                      : 'Replace device',
                  action: () async {
                    final confirmed = await reviewReason(
                      context,
                      action == 'revoke' ? 'Revoke session' : 'Replace device',
                    );
                    if (confirmed == null) return;
                    await widget.session.api.json(
                      'employees/${widget.employee}/$action',
                      method: 'POST',
                      body: {'reason': confirmed},
                    );
                    await load();
                  },
                ),
            ],
          ),
        const SizedBox(height: 16),
        Text(
          t(context, 'Devices'),
          style: Theme.of(context).textTheme.titleLarge,
        ),
        for (final device in data?['devices'] ?? [])
          Panel(
            children: [
              Text(device['label']),
              detail(context, 'Platform', device['platform']),
              detail(context, 'Version', device['version']),
              detail(context, 'Date linked', stamp(device['linked_at'])),
              detail(context, 'Last activity', stamp(device['last_seen'])),
              detail(
                context,
                'Status',
                t(
                  context,
                  device['unbound_at'] == null ? 'Active' : 'Inactive',
                ),
              ),
            ],
          ),
        Text(
          t(context, 'Sessions'),
          style: Theme.of(context).textTheme.titleLarge,
        ),
        for (final row in data?['sessions'] ?? [])
          Panel(
            children: [
              detail(context, 'Last login', stamp(row['created_at'])),
              detail(context, 'Expires', stamp(row['expires_at'])),
              detail(
                context,
                'Status',
                t(context, row['active'] ? 'Active' : 'Inactive'),
              ),
            ],
          ),
      ],
    );
  }
}
