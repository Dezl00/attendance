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
      actions: [
        HeaderAddButton(label: 'New notification', onPressed: compose),
      ],
    ),
    body: RemoteList(
      key: ValueKey(revision),
      api: widget.session.api,
      path: 'notifications/sent',
      responsiveCards: true,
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
    final legacy = row['legacy'] == true;
    final audience = switch (row['audience']) {
      'all' => 'All accounts',
      'selected' => 'Selected people',
      _ => 'Previous record',
    };
    return Panel(
      children: [
        Row(
          children: [
            CircleAvatar(
              backgroundColor: Theme.of(context).colorScheme.primaryContainer,
              foregroundColor: Theme.of(context).colorScheme.primary,
              child: const Icon(Icons.campaign_outlined),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                row['title']?.toString() ?? '',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Text(row['body']?.toString() ?? ''),
        if ((row['image_url'] as String?)?.isNotEmpty == true) ...[
          const SizedBox(height: 12),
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
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            Chip(
              avatar: const Icon(Icons.group_outlined, size: 17),
              label: Text(t(context, audience)),
            ),
            if (row['recipient_count'] != null)
              Chip(
                avatar: const Icon(Icons.people_alt_outlined, size: 17),
                label: Text(
                  '${t(context, 'Accounts')}: ${row['recipient_count'] ?? 0}',
                ),
              ),
            if (!legacy)
              Chip(
                avatar: const Icon(Icons.notifications_active_outlined, size: 17),
                label: Text(
                  '${t(context, 'Delivered devices')}: ${row['sent_devices'] ?? 0}',
                ),
              ),
            if (!legacy &&
                ((row['failed_devices'] as num? ?? 0) +
                        (row['removed_devices'] as num? ?? 0)) >
                    0)
              Chip(
                avatar: const Icon(Icons.error_outline_rounded, size: 17),
                label: Text(
                  '${t(context, 'Undelivered devices')}: ${(row['failed_devices'] as num? ?? 0) + (row['removed_devices'] as num? ?? 0)}',
                ),
              ),
            if (legacy) Chip(label: Text(t(context, 'Previous record'))),
          ],
        ),
        const Divider(height: 22),
        Row(
          children: [
            Icon(
              Icons.schedule_rounded,
              size: 17,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 7),
            Expanded(child: Text(stamp(row['created_at']))),
          ],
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
        final batch = asRows(await widget.session.api.json(
          'employees',
          query: {
            'role': 'employee',
            'active': 'true',
            'page': '$page',
          },
        ));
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
      builder: (_) => _RecipientPicker(
        people: people,
        initial: selected,
      ),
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
            validator: (value) => (value ?? '').trim().isEmpty
                ? t(context, 'Required')
                : null,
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
            validator: (value) => (value ?? '').trim().isEmpty
                ? t(context, 'Required')
                : null,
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
            label: Text(
              t(context, sending ? 'Sending' : 'Send notification'),
            ),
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
