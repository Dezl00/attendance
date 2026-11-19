import 'package:flutter/material.dart';
import '../data/api.dart';
import '../data/session.dart';
import '../i18n.dart';
import 'common.dart';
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

class Devices extends StatefulWidget implements OwnPageHeader {
  const Devices({
    super.key,
    required this.session,
    this.employee,
    this.name,
    this.pick,
  });
  final Session session;
  final String? employee, name;
  final VoidCallback? pick;
  @override
  State<Devices> createState() => _DevicesState();
}

class _DevicesState extends State<Devices> {
  bool changing = false;
  Json? data;
  Object? error;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load({bool force = false}) async {
    final path = widget.employee == null
        ? 'me/devices'
        : 'employees/${widget.employee}/devices';
    try {
      final api = widget.session.api;
      final result = await (force ? api.refresh(path) : api.json(path)) as Json;
      if (mounted)
        setState(() {
          data = result;
          error = null;
        });
    } catch (e) {
      if (mounted) setState(() => error = e);
    }
  }

  Future<void> change(String action, {bool? allow}) async {
    if (changing) return;
    setState(() => changing = true);
    try {
      if (allow == null) {
        final reason = await reviewReason(
          context,
          action == 'revoke' ? 'Revoke session' : 'Replace device',
        );
        if (reason == null) return;
        await widget.session.api.json(
          'employees/${widget.employee}/$action',
          method: 'POST',
          body: {'reason': reason},
        );
      } else {
        if (!allow) {
          final confirmed = await showDialog<bool>(
            context: context,
            builder: (c) => AlertDialog(
              content: Text(t(c, 'Keep most recent device?')),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(c, false),
                  child: Text(t(c, 'Cancel')),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(c, true),
                  child: Text(t(c, 'Save')),
                ),
              ],
            ),
          );
          if (confirmed != true) return;
        }
        await widget.session.api.json(
          'employees/${widget.employee}/devices',
          method: 'PATCH',
          body: {'allow': allow},
        );
      }
      await load(force: true);
    } catch (e) {
      if (mounted) notify(context, issue(context, e));
    } finally {
      if (mounted) setState(() => changing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final employee = widget.employee != null;
    final devices = asRows(data?['devices'] ?? []);
    final deviceById = {for (final device in devices) device['id']: device};
    String model(Json session) {
      final label =
          deviceById[session['device_id']]?['label']?.toString().trim() ?? '';
      if (label.isEmpty ||
          const {
            'android',
            'ios',
            'beyond attendance android',
            'beyond attendance ios',
          }.contains(label.toLowerCase()))
        return t(context, 'Model unavailable');
      return label;
    }

    return Scaffold(
      appBar: pageHeader(
        context,
        'Devices and sessions',
        actions: [
          if (widget.pick != null)
            IconButton(
              tooltip: t(context, 'Select employee'),
              onPressed: widget.pick,
              icon: const Icon(Icons.filter_list),
            ),
          if (employee && data != null)
            PopupMenuButton<String>(
              enabled: !changing,
              onSelected: (action) => change(action),
              itemBuilder: (c) => [
                for (final action in ['revoke', 'unbind'])
                  PopupMenuItem(
                    value: action,
                    child: Text(
                      t(
                        c,
                        action == 'revoke'
                            ? 'Revoke session'
                            : 'Replace device',
                      ),
                    ),
                  ),
              ],
            ),
        ],
      ),
      body: Pane(
        onRefresh: () => load(force: true),
        children: [
          if (widget.name != null)
            Text(widget.name!, style: Theme.of(context).textTheme.titleLarge),
          if (error != null) Hint(error!, retry: () => load(force: true)),
          if (data == null && error == null)
            const SizedBox(height: 180, child: Skeleton(rows: 2)),
          if (data != null) ...[
            if (employee && data!['role'] == 'employee')
              Panel(
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    secondary: const Icon(Icons.devices_rounded),
                    title: Text(t(context, 'Allow multiple devices')),
                    value: data!['allow_multiple_devices'] == true,
                    onChanged: changing
                        ? null
                        : (v) => change('devices', allow: v),
                  ),
                ],
              ),
            Text(
              t(context, 'Devices'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            ResponsiveCards(
              children: [
                for (final device in devices)
                  Panel(
                    children: [
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: CircleAvatar(
                          child: Icon(
                            device['platform'] == 'web'
                                ? Icons.computer
                                : Icons.smartphone,
                          ),
                        ),
                        title: Text(device['label']),
                        subtitle: Text(
                          '${device['platform']} · ${device['version'] ?? ''}',
                        ),
                        trailing: Text(
                          t(
                            context,
                            device['unbound_at'] == null
                                ? 'Active'
                                : 'Inactive',
                          ),
                        ),
                      ),
                      detail(
                        context,
                        'Date linked',
                        stamp(device['linked_at']),
                      ),
                      detail(
                        context,
                        'Last activity',
                        stamp(device['last_seen']),
                      ),
                    ],
                  ),
              ],
            ),
            Text(
              t(context, 'Sessions'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            ResponsiveCards(
              children: [
                for (final row in asRows(data!['sessions']))
                  Panel(
                    children: [
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const CircleAvatar(
                          child: Icon(Icons.verified_user_outlined),
                        ),
                        title: Text(t(context, 'Last login')),
                        subtitle: Text(stamp(row['created_at'])),
                        trailing: Text(
                          t(
                            context,
                            row['active'] == true ? 'Active' : 'Inactive',
                          ),
                        ),
                      ),
                      detail(context, 'Expires', stamp(row['expires_at'])),
                      detail(context, 'Phone model', model(row)),
                    ],
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
