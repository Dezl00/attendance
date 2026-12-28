import 'package:flutter/material.dart';
import 'package:native_glass_navbar/native_glass_navbar.dart';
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

  /// Requested multiple-devices value while the confirmation dialog
  /// or the save is in flight. Cleared when the change finishes, so
  /// cancelling or failing returns the switch to the stored value
  /// instead of snapping back immediately and then on again.
  bool? pendingAllow;
  Json? data;
  Object? error;
  bool showingSaved = false;
  String get path => widget.employee == null
      ? 'me/devices'
      : 'employees/${widget.employee}/devices';

  @override
  void initState() {
    super.initState();
    load();
  }

  /// Cache-first like employees/vehicles: saved devices & sessions
  /// show instantly in one frame, a fresh cache (< 2 minutes)
  /// makes no request on re-entry, an older cache refreshes in the
  /// background and swaps in once, data older than 15 minutes is
  /// labelled saved, and the skeleton only appears with no cache.
  Future<void> load({bool force = false}) async {
    final api = widget.session.api;
    try {
      if (!force) {
        var cached = api.cached(path);
        if (cached == null) {
          await api.restoreCache(path);
          if (!mounted) return;
          cached = api.cached(path);
        }
        if (cached is Map) {
          final age = api.cacheAge(path);
          setState(() {
            data = Map<String, dynamic>.from(cached);
            error = null;
            showingSaved =
                age != null && age >= const Duration(minutes: 15);
          });
          if (!api.isDirty(path) && api.isFresh(path)) return;
          // Background refresh; the cached page stays on screen.
          api.refresh(path).then((result) {
            if (mounted)
              setState(() {
                data = Map<String, dynamic>.from(result as Map);
                showingSaved = false;
                error = null;
              });
          }).catchError((Object _) {});
          return;
        }
      }
      final result = await api.refresh(path) as Json;
      if (mounted)
        setState(() {
          data = result;
          error = null;
          showingSaved = false;
        });
    } catch (e) {
      if (mounted && data == null) setState(() => error = e);
    }
  }

  Future<void> change(String action, {bool? allow}) async {
    if (changing) return;
    setState(() {
      changing = true;
      pendingAllow = allow;
    });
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
        // Local update from the confirmed value; no reload request.
        widget.session.api.updateCachedMap(path, {
          'allow_multiple_devices': allow,
        });
        if (mounted)
          setState(() => data = {...?data, 'allow_multiple_devices': allow});
        return;
      }
      await load(force: true);
    } catch (e) {
      if (mounted) notify(context, issue(context, e));
    } finally {
      if (mounted)
        setState(() {
          changing = false;
          pendingAllow = null;
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final employee = widget.employee != null;
    final devices = asRows(data?['devices'] ?? []);
    final sessions = asRows(data?['sessions'] ?? []);
    final activeDevices =
        devices.where((device) => device['unbound_at'] == null).toList();
    final inactiveDevices =
        devices.where((device) => device['unbound_at'] != null).toList();
    final deviceById = {for (final device in devices) device['id']: device};
    final border = dark ? theme.dividerColor : const Color(0xffeaecf0);
    final muted = theme.colorScheme.onSurfaceVariant;
    final blue = dark ? theme.colorScheme.primary : const Color(0xff2759e0);
    final arabic = Localizations.localeOf(context).languageCode == 'ar';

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

    BoxDecoration card({bool highlighted = false}) => BoxDecoration(
          color: theme.colorScheme.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: highlighted
                ? blue.withValues(alpha: dark ? .55 : .38)
                : border,
            width: highlighted ? 1.5 : 1,
          ),
        );

    Widget iconTile(IconData icon, {bool filled = false, bool gray = false}) =>
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: filled
                ? blue
                : gray
                    ? theme.colorScheme.surfaceContainerHighest
                    : blue.withValues(alpha: dark ? .18 : .08),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Icon(
            icon,
            size: 22,
            color: filled ? Colors.white : gray ? muted : blue,
          ),
        );

    Widget statusPill(bool active) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
          decoration: BoxDecoration(
            color: active
                ? const Color(0xff12b76a).withValues(alpha: dark ? .18 : .1)
                : theme.colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(99),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: active
                      ? const Color(0xff12b76a)
                      : const Color(0xff98a2b3),
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                t(context, active ? 'Active' : 'Inactive'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: active
                      ? dark
                          ? const Color(0xff32d583)
                          : const Color(0xff067647)
                      : muted,
                ),
              ),
            ],
          ),
        );

    Widget sectionTitle(String title, {int? count}) => Row(
          children: [
            Text(t(context, title), style: theme.textTheme.titleMedium),
            if (count != null) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  '$count',
                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
                ),
              ),
            ],
          ],
        );

    Widget headingRow({
      required IconData icon,
      required String title,
      required String subtitle,
      required Widget trailing,
      bool filledIcon = false,
      bool grayIcon = false,
      TextDirection? textDirection,
      int subtitleLines = 1,
      // For the switch row the switch carries the one screen-reader
      // name (title + subtitle); the visible text is then excluded
      // so VoiceOver does not read the name twice.
      bool excludeTextSemantics = false,
    }) =>
        Row(
          children: [
            iconTile(icon, filled: filledIcon, gray: grayIcon),
            const SizedBox(width: 12),
            Expanded(
              child: ExcludeSemantics(
                excluding: excludeTextSemantics,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textDirection: textDirection,
                      style: theme.textTheme.bodyMedium?.copyWith(fontSize: 15),
                    ),
                    Text(
                      subtitle,
                      maxLines: subtitleLines,
                      overflow: TextOverflow.ellipsis,
                      textDirection: textDirection,
                      style: theme.textTheme.bodySmall?.copyWith(color: muted),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
            trailing,
          ],
        );

    Widget infoBox(String label, dynamic value) {
      final parts = stamp(value, arabic: arabic).split(RegExp(r'\s{2,}'));
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: dark
              ? theme.colorScheme.surfaceContainerHighest
              : const Color(0xfff8f9fb),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              t(context, label),
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 11,
                color: muted,
              ),
            ),
            Text(
              parts.first,
              textDirection: TextDirection.ltr,
              style: theme.textTheme.bodyMedium?.copyWith(fontSize: 13),
            ),
            if (parts.length > 1)
              Text(
                parts.sublist(1).join(' '),
                style: theme.textTheme.bodySmall?.copyWith(color: muted),
              ),
          ],
        ),
      );
    }

    Widget detailRow(String label, String value) => Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Row(
            children: [
              Text(
                t(context, label),
                style: theme.textTheme.bodySmall?.copyWith(color: muted),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  value,
                  textAlign: TextAlign.end,
                  style: theme.textTheme.bodySmall,
                ),
              ),
            ],
          ),
        );

    Widget deviceHeading(Json device, bool active) => headingRow(
          icon: device['platform'] == 'web'
              ? Icons.computer_outlined
              : Icons.smartphone_outlined,
          title: device['label']?.toString() ?? '—',
          subtitle:
              '${device['platform'] ?? ''} · ${device['version'] ?? ''}',
          trailing: statusPill(active),
          filledIcon: active,
          grayIcon: !active,
          textDirection: TextDirection.ltr,
        );

    final bottomInset = MediaQuery.paddingOf(context).bottom;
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
              icon: const Icon(Icons.more_horiz),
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
      body: RefreshIndicator(
        onRefresh: () => load(force: true),
        child: ListView(
          primary: false,
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(16, 20, 16, 20 + bottomInset),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 960),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.name != null) ...[
                      Text(
                        widget.name!,
                        style: theme.textTheme.titleLarge,
                      ),
                      const SizedBox(height: 16),
                    ],
                    if (error != null)
                      Hint(error!, retry: () => load(force: true)),
                    if (showingSaved && data != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Text(
                          t(context, 'Showing saved data'),
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 12, color: muted),
                        ),
                      ),
                    if (data == null && error == null)
                      const Skeleton(rows: 4),
                    if (data != null) ...[
                      if (employee && data!['role'] == 'employee') ...[
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: card(),
                          child: headingRow(
                            icon: Icons.devices_outlined,
                            title: t(context, 'Multiple devices'),
                            subtitle: t(
                              context,
                              'Allow using the account on more than one device',
                            ),
                            subtitleLines: 2,
                            // One screen-reader name: the switch
                            // carries title + subtitle. While a change
                            // is in flight the switch is disabled and
                            // excluded from semantics, so the row text
                            // stays readable instead.
                            excludeTextSemantics: !changing,
                            trailing: GlassSwitch(
                              value: pendingAllow ??
                                  (data!['allow_multiple_devices'] == true),
                              semanticLabel:
                                  '${t(context, 'Multiple devices')}. ${t(context, 'Allow using the account on more than one device')}',
                              onChanged: changing
                                  ? null
                                  : (v) => change('devices', allow: v),
                            ),
                          ),
                        ),
                        const SizedBox(height: 24),
                      ],
                      sectionTitle('Devices', count: devices.length),
                      const SizedBox(height: 10),
                      for (final device in activeDevices) ...[
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: card(highlighted: true),
                          child: Column(
                            children: [
                              deviceHeading(device, true),
                              const SizedBox(height: 12),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: infoBox(
                                      'Date linked',
                                      device['linked_at'],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: infoBox(
                                      'Last activity',
                                      device['last_seen'],
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                      ],
                      if (inactiveDevices.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          decoration: card(),
                          child: Column(
                            children: [
                              for (var i = 0;
                                  i < inactiveDevices.length;
                                  i++) ...[
                                Padding(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 14),
                                  child: Column(
                                    children: [
                                      deviceHeading(inactiveDevices[i], false),
                                      const SizedBox(height: 10),
                                      detailRow(
                                        'Date linked',
                                        stamp(inactiveDevices[i]['linked_at'], arabic: arabic),
                                      ),
                                      detailRow(
                                        'Last activity',
                                        stamp(inactiveDevices[i]['last_seen'], arabic: arabic),
                                      ),
                                    ],
                                  ),
                                ),
                                if (i != inactiveDevices.length - 1)
                                  Divider(height: 1, color: border),
                              ],
                            ],
                          ),
                        ),
                      const SizedBox(height: 24),
                      sectionTitle('Sessions'),
                      const SizedBox(height: 10),
                      for (var i = 0; i < sessions.length; i++) ...[
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: card(),
                          child: Column(
                            children: [
                              headingRow(
                                icon: Icons.verified_user_outlined,
                                title: t(context, 'Last login'),
                                subtitle: stamp(sessions[i]['created_at'], arabic: arabic),
                                trailing:
                                    statusPill(sessions[i]['active'] == true),
                              ),
                              const SizedBox(height: 10),
                              detailRow(
                                'Expires',
                                stamp(sessions[i]['expires_at'], arabic: arabic),
                              ),
                              detailRow('Phone model', model(sessions[i])),
                            ],
                          ),
                        ),
                        if (i != sessions.length - 1)
                          const SizedBox(height: 10),
                      ],
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
