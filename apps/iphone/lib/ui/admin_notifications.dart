import 'dart:async';

import 'package:flutter/material.dart';

import '../data/api.dart';
import '../data/session.dart';
import '../i18n.dart';
import 'common.dart';

class AdminNotifications extends StatefulWidget implements OwnPageHeader {
  const AdminNotifications({super.key, required this.session});
  final Session session;
  @override
  State<AdminNotifications> createState() => _AdminNotificationsState();
}

class _AdminNotificationsState extends State<AdminNotifications> {
  int revision = 0;

  Future<void> compose() async {
    final sent = await showFormDialog<Json>(
      context,
      'New notification',
      _NotificationComposer(session: widget.session),
    );
    if (sent == null || !mounted) return;
    setState(() => revision++);
    final accepted = (sent['recipients'] as num?)?.toInt() ?? 0;
    final failed = (sent['failed'] as num?)?.toInt() ?? 0;
    final removed = (sent['removed'] as num?)?.toInt() ?? 0;
    final accounts = (sent['recipientCount'] as num?)?.toInt() ?? 0;
    final devices = (sent['deviceCount'] as num?)?.toInt() ?? 0;
    final message = failed + removed > 0
        ? '${t(context, 'Notification sent with failures')}: $accepted · ${failed + removed}'
        : devices == 0
        ? '${t(context, 'Notification saved')} · $accounts'
        : '${t(context, 'Notification sent')}: $accepted';
    notify(context, message, error: failed > 0);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: pageHeader(
      context,
      'Notification history',
      actions: [HeaderAddButton(label: 'New notification', onPressed: compose)],
    ),
    body: RemoteList(
      key: ValueKey(revision),
      api: widget.session.api,
      path: 'notifications/sent',
      listPadding: const EdgeInsets.all(16),
      emptyTitle: 'No notifications sent',
      builder: (context, row, reload) => _AnnouncementCard(row: row),
    ),
  );
}

class _AnnouncementCard extends StatelessWidget {
  const _AnnouncementCard({required this.row});
  final Json row;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final legacy = row['legacy'] == true;
    final audience = switch (row['audience']) {
      'all' => 'All accounts',
      'selected' => 'Selected people',
      _ => 'Previous record',
    };
    final failed =
        (row['failed_devices'] as num? ?? 0).toInt() +
        (row['removed_devices'] as num? ?? 0).toInt();
    final created = DateTime.tryParse(row['created_at']?.toString() ?? '');
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    String dateText = '—', timeText = '';
    if (created != null) {
      final d = riyadh(created);
      dateText = latinDigits(dayKey(d));
      final hour = d.hour % 12 == 0 ? 12 : d.hour % 12;
      timeText = latinDigits(
        '$hour:${d.minute.toString().padLeft(2, '0')} ${ar ? (d.hour < 12 ? 'ص' : 'م') : (d.hour < 12 ? 'AM' : 'PM')}',
      );
    }
    Widget pill(String text) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: designSoft(context),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: dark ? const Color(0xffc3cad4) : const Color(0xff475467),
        ),
      ),
    );
    Widget cell(dynamic value, String label, {bool red = false}) => Expanded(
      child: Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: red
              ? (dark ? const Color(0xff55160c) : const Color(0xfffef3f2))
              : designCell(context),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: [
            Text(
              latinDigits('${value ?? 0}'),
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: red
                    ? (dark ? const Color(0xfffda29b) : const Color(0xffb42318))
                    : null,
              ),
            ),
            Text(
              t(context, label),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                color: red
                    ? (dark ? const Color(0xfffda29b) : const Color(0xffb42318))
                    : designMuted(context),
              ),
            ),
          ],
        ),
      ),
    );
    return DesignCard(
      padding: const EdgeInsets.all(14),
      children: [
        Text(
          row['title']?.toString() ?? '',
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
        ),
        if ((row['body']?.toString() ?? '').isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              row['body'].toString(),
              style: TextStyle(
                fontSize: 13,
                height: 1.6,
                color: dark ? const Color(0xffc3cad4) : const Color(0xff475467),
              ),
            ),
          ),
        if ((row['image_url'] as String?)?.isNotEmpty == true) ...[
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Image.network(
              row['image_url'],
              cacheWidth: 1200,
              height: 140,
              width: double.infinity,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => const SizedBox.shrink(),
            ),
          ),
        ],
        const SizedBox(height: 10),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            pill(t(context, audience)),
            if (row['recipient_count'] != null)
              pill(
                '${t(context, 'Accounts')}: ${latinDigits('${row['recipient_count']}')}',
              ),
          ],
        ),
        if (!legacy) ...[
          const SizedBox(height: 10),
          Row(
            children: [
              cell(row['sent_devices'], 'Devices received'),
              const SizedBox(width: 8),
              cell(failed, 'Did not receive', red: failed > 0),
            ],
          ),
        ],
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.only(top: 8),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: designBorder(context))),
          ),
          child: Row(
            children: [
              Icon(
                Icons.schedule_rounded,
                size: 14,
                color: designMuted(context),
              ),
              const SizedBox(width: 6),
              Text(
                dateText,
                textDirection: TextDirection.ltr,
                style: TextStyle(fontSize: 11, color: designMuted(context)),
              ),
              if (timeText.isNotEmpty) ...[
                const SizedBox(width: 6),
                Text(
                  timeText,
                  style: TextStyle(fontSize: 11, color: designMuted(context)),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _NotificationComposer extends StatefulWidget {
  const _NotificationComposer({required this.session});
  final Session session;
  @override
  State<_NotificationComposer> createState() => _NotificationComposerState();
}

class _NotificationComposerState extends State<_NotificationComposer> {
  final form = GlobalKey<FormState>();
  final title = TextEditingController();
  final body = TextEditingController();
  final imageUrl = TextEditingController();
  List<Json> people = [];
  Set<String> selected = {};
  String audience = 'all';
  Object? peopleError;
  String? sendError;
  bool loadingPeople = false;
  bool sending = false;

  @override
  void initState() {
    super.initState();
    unawaited(loadPeople());
  }

  @override
  void dispose() {
    title.dispose();
    body.dispose();
    imageUrl.dispose();
    super.dispose();
  }

  Future<void> loadPeople() async {
    if (loadingPeople) return;
    setState(() {
      loadingPeople = true;
      peopleError = null;
    });
    try {
      final loaded = <Json>[];
      for (var page = 1; page <= 100000; page++) {
        final batch = asRows(
          await widget.session.api.json(
            'employees',
            query: {'role': 'employee', 'active': 'true', 'page': '$page'},
          ),
        );
        loaded.addAll(batch);
        if (batch.length < 80) break;
      }
      if (mounted) setState(() => people = loaded);
    } catch (error) {
      if (mounted) setState(() => peopleError = error);
    } finally {
      if (mounted) setState(() => loadingPeople = false);
    }
  }

  Future<void> choosePeople() async {
    if (people.isEmpty || !mounted) return;
    final result = await showModalBottomSheet<Set<String>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (_) => _RecipientPicker(people: people, initial: selected),
    );
    if (result != null && mounted) setState(() => selected = result);
  }

  Future<void> send() async {
    if (sending || !form.currentState!.validate()) return;
    if (audience == 'selected' && selected.isEmpty) {
      setState(() => sendError = t(context, 'Select at least one person'));
      return;
    }
    setState(() {
      sending = true;
      sendError = null;
    });
    try {
      final response = await widget.session.api.json(
        'notifications/send',
        method: 'POST',
        body: {
          'audience': audience,
          if (audience == 'selected') 'recipientIds': selected.toList(),
          'title': title.text.trim(),
          'body': body.text.trim(),
          'imageUrl': imageUrl.text.trim(),
        },
      );
      final result = Map<String, dynamic>.from(response as Map);
      if (mounted) Navigator.pop(context, result);
    } catch (error) {
      if (mounted) setState(() => sendError = issue(context, error));
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  @override
  Widget build(BuildContext context) => Form(
    key: form,
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            t(context, 'Audience'),
            style: Theme.of(context).textTheme.labelLarge,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                avatar: const Icon(Icons.campaign_outlined, size: 18),
                label: Text(t(context, 'All accounts')),
                selected: audience == 'all',
                onSelected: (_) => setState(() {
                  audience = 'all';
                  sendError = null;
                }),
              ),
              ChoiceChip(
                avatar: const Icon(Icons.group_outlined, size: 18),
                label: Text(t(context, 'Selected people')),
                selected: audience == 'selected',
                onSelected: (_) => setState(() {
                  audience = 'selected';
                  sendError = null;
                }),
              ),
            ],
          ),
          if (audience == 'selected') ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: loadingPeople || people.isEmpty ? null : choosePeople,
              icon: loadingPeople
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.person_search_outlined),
              label: Text(
                '${t(context, 'Choose people')} · ${selected.length}',
              ),
            ),
            if (peopleError != null)
              TextButton.icon(
                onPressed: loadPeople,
                icon: const Icon(Icons.refresh_rounded),
                label: Text(t(context, 'Could not load employees · retry')),
              ),
          ],
          const SizedBox(height: 12),
          TextFormField(
            controller: title,
            maxLength: 120,
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(
              labelText: t(context, 'Title'),
              border: const OutlineInputBorder(),
            ),
            validator: (value) =>
                (value ?? '').trim().isEmpty ? t(context, 'Required') : null,
          ),
          const SizedBox(height: 8),
          TextFormField(
            controller: body,
            minLines: 3,
            maxLines: 6,
            maxLength: 1000,
            decoration: InputDecoration(
              labelText: t(context, 'Message'),
              alignLabelWithHint: true,
              border: const OutlineInputBorder(),
            ),
            validator: (value) =>
                (value ?? '').trim().isEmpty ? t(context, 'Required') : null,
          ),
          const SizedBox(height: 8),
          TextFormField(
            controller: imageUrl,
            keyboardType: TextInputType.url,
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(
              labelText: t(context, 'Image URL (optional)'),
              border: const OutlineInputBorder(),
            ),
            validator: (value) {
              final text = (value ?? '').trim();
              if (text.isEmpty) return null;
              final uri = Uri.tryParse(text);
              return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty
                  ? null
                  : t(context, 'Use a valid HTTPS image URL');
            },
          ),
          if (sendError != null) ...[
            const SizedBox(height: 8),
            Text(
              sendError!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: sending ? null : send,
            icon: sending
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.send_rounded),
            label: Text(t(context, sending ? 'Sending' : 'Send notification')),
          ),
        ],
      ),
    ),
  );
}

class _RecipientPicker extends StatefulWidget {
  const _RecipientPicker({required this.people, required this.initial});
  final List<Json> people;
  final Set<String> initial;
  @override
  State<_RecipientPicker> createState() => _RecipientPickerState();
}

class _RecipientPickerState extends State<_RecipientPicker> {
  final search = TextEditingController();
  late Set<String> selected = {...widget.initial};

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final filtered = widget.people
        .where((person) => matchesEmployee(person, search.text))
        .toList();
    return AnimatedPadding(
      duration: const Duration(milliseconds: 160),
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: FractionallySizedBox(
          heightFactor: .92,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${t(context, 'Choose people')} · ${selected.length}',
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
                const SizedBox(height: 8),
                TextField(
                  controller: search,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: t(context, 'Search employee'),
                    prefixIcon: const Icon(Icons.search_rounded),
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: filtered.isEmpty
                      ? Center(child: Text(t(context, 'No matching employees')))
                      : ListView.builder(
                          itemCount: filtered.length,
                          itemBuilder: (context, index) {
                            final person = filtered[index];
                            final id = person['id'].toString();
                            return CheckboxListTile(
                              value: selected.contains(id),
                              controlAffinity: ListTileControlAffinity.leading,
                              title: Text(person['name']?.toString() ?? ''),
                              subtitle: Text(person['phone']?.toString() ?? ''),
                              onChanged: (value) => setState(() {
                                if (value == true) {
                                  if (selected.length < 500) {
                                    selected.add(id);
                                  } else {
                                    notify(
                                      context,
                                      t(context, 'Maximum 500 people'),
                                    );
                                  }
                                } else {
                                  selected.remove(id);
                                }
                              }),
                            );
                          },
                        ),
                ),
                const SizedBox(height: 8),
                FilledButton.icon(
                  onPressed: () => Navigator.pop(context, selected),
                  icon: const Icon(Icons.check_rounded),
                  label: Text(t(context, 'Confirm selection')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
