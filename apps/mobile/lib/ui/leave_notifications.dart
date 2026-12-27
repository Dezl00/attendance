import 'attachment_viewer.dart';
import 'vehicles.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../data/api.dart';
import '../data/session.dart';
import '../i18n.dart';
import 'attendance_home.dart';
import 'common.dart';
import 'service_icon.dart';
import 'dart:math' as math;
import 'employee.dart';
import 'employee_services.dart';

class LeaveRequestPage extends StatefulWidget implements OwnPageHeader {
  const LeaveRequestPage({super.key, required this.session});
  final Session session;
  @override
  State<LeaveRequestPage> createState() => _LeaveRequestPageState();
}

class _LeaveRequestPageState extends State<LeaveRequestPage> {
  final form = GlobalKey<FormState>(), reason = TextEditingController();
  String kind = 'ordinary';
  late DateTime start = DateUtils.dateOnly(riyadh()), end = start;
  PlatformFile? attachment;
  Uint8List? attachmentBytes;
  bool busy = false, formOpen = false;
  StateSetter? updateDialog;
  void updateForm(VoidCallback change) {
    setState(change);
    updateDialog?.call(() {});
  }

  int revision = 0;
  @override
  void dispose() {
    reason.dispose();
    super.dispose();
  }

  Future<void> pickAttachment() async {
    try {
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png'],
        withData: true,
      );
      if (result == null || result.files.isEmpty) return;
      final file = result.files.first;
      final length = file.size;
      if (length > 3 * 1024 * 1024) {
        if (mounted) notify(context, t(context, 'Attachment too large'));
        return;
      }
      final bytes = file.bytes;
      if (bytes == null) {
        if (mounted)
          notify(context, issue(context, const Failure('invalid_fields')));
        return;
      }
      if (mounted)
        updateForm(() {
          attachment = file;
          attachmentBytes = bytes;
        });
    } catch (e) {
      if (mounted) notify(context, issue(context, e));
    }
  }

  Future<void> submit() async {
    if (!form.currentState!.validate()) return;
    if (end.isBefore(start)) {
      notify(context, t(context, 'Choose a valid date range'));
      return;
    }
    if (kind == 'sick' && attachmentBytes == null) {
      notify(context, t(context, 'Medical proof is required'));
      return;
    }
    updateForm(() => busy = true);
    try {
      final file = kind == 'sick' ? attachment : null,
          bytes = kind == 'sick' ? attachmentBytes : null;
      await widget.session.api.json(
        'leaves',
        method: 'POST',
        body: {
          'kind': kind,
          'start_day': dayKey(start),
          'end_day': dayKey(end),
          'reason': reason.text.trim(),
          if (file != null && bytes != null) 'attachment_name': file.name,
          if (file != null && bytes != null)
            'attachment_type': _mime(file.name),
          if (file != null && bytes != null)
            'attachment_data':
                'data:${_mime(file.name)};base64,${base64Encode(bytes)}',
        },
      );
      if (!mounted) return;
      if (formOpen) Navigator.pop(context);
      reason.clear();
      setState(() {
        attachment = null;
        attachmentBytes = null;
        formOpen = false;
        revision++;
      });
      await showSuccessOverlay(context, title: Localizations.localeOf(context).languageCode == 'ar' ? 'تم إرسال طلب الإجازة' : 'Leave request sent');
    } catch (e) {
      if (mounted) notify(context, issue(context, e));
    } finally {
      if (mounted) updateForm(() => busy = false);
    }
  }

  String _mime(String name) {
    final ext = name.toLowerCase().split('.').last;
    return ext == 'pdf'
        ? 'application/pdf'
        : ext == 'png'
        ? 'image/png'
        : 'image/jpeg';
  }

  Future<void> chooseDate(bool isStart) async {
    final selected = await showLatinDatePicker(
      context,
      initialDate: isStart ? start : end,
      firstDate: DateTime(2020),
      lastDate: DateTime(riyadh().year + 3),
    );
    if (selected != null)
      updateForm(() => isStart ? start = selected : end = selected);
  }

  Widget dateChoice(String label, DateTime value, VoidCallback onTap) {
    final theme = Theme.of(context);
    return Expanded(
      child: Material(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: theme.dividerColor),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  t(context, label),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  latinDigits(dayKey(value)),
                  textDirection: TextDirection.ltr,
                  style: theme.textTheme.bodyMedium,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> openForm() async {
    setState(() => formOpen = true);
    await showFormDialog(
      context,
      'Request leave',
      StatefulBuilder(
        builder: (c, setDialog) {
          updateDialog = setDialog;
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Form(
              key: form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: kind,
                    isExpanded: true,
                    elevation: 0,
                    borderRadius: BorderRadius.circular(12),
                    dropdownColor: Theme.of(context).colorScheme.surface,
                    menuMaxHeight: 220,
                    decoration: InputDecoration(
                      labelText: t(context, 'Leave type'),
                    ),
                    items: [
                      DropdownMenuItem(
                        value: 'ordinary',
                        child: Text(t(context, 'Ordinary leave')),
                      ),
                      DropdownMenuItem(
                        value: 'sick',
                        child: Text(t(context, 'Sick leave')),
                      ),
                    ],
                    onChanged: (value) =>
                        updateForm(() => kind = value ?? 'ordinary'),
                  ),
                  const SizedBox(height: 9),
                  Row(
                    children: [
                      dateChoice('From', start, () => chooseDate(true)),
                      const SizedBox(width: 9),
                      dateChoice('To', end, () => chooseDate(false)),
                    ],
                  ),
                  if (kind == 'sick')
                    Padding(
                      padding: const EdgeInsets.only(top: 9, bottom: 4),
                      child: FlatActionButton(
                        icon: Icons.attach_file_rounded,
                        label:
                            attachment?.name ??
                            t(context, 'Attach medical proof'),
                        onPressed: busy ? null : pickAttachment,
                      ),
                    ),
                  const SizedBox(height: 6),
                  field(context, reason, 'Reason', lines: 2),
                  Submit(
                    label: 'Submit leave request',
                    enabled: !busy,
                    action: submit,
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    updateDialog = null;
    if (mounted) setState(() => formOpen = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: pageHeader(
      context,
      Localizations.localeOf(context).languageCode == 'ar'
          ? 'الإجازات'
          : 'Leaves',
      actions: [
        TextButton(
          onPressed: openForm,
          child: Text(
            t(context, 'Request leave'),
            style: const TextStyle(color: Colors.white),
          ),
        ),
      ],
    ),
    body: RemoteList(
      key: ValueKey(revision),
      api: widget.session.api,
      path: 'leaves',
      statusFilter: true,
      emptyTitle: 'No leave requests',
      builder: (c, row, _) => LeaveCard(
        row: row,
        name: widget.session.user?['name']?.toString() ?? '—',
        actions: [
          if (row['attachment_name'] != null)
            _proofButtons(c, widget.session, row),
        ],
      ),
    ),
  );
}

class LeaveCard extends StatelessWidget {
  const LeaveCard({
    super.key,
    required this.row,
    required this.name,
    this.actions = const [],
  });
  final Json row;
  final String name;
  final List<Widget> actions;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context),
        colors = theme.colorScheme,
        status = row['status']?.toString() ?? 'review',
        dark = theme.brightness == Brightness.dark;
    final approved = status == 'approved', rejected = status == 'rejected';
    final statusColor = approved
        ? (dark ? const Color(0xff95d2a8) : const Color(0xff287448))
        : rejected
        ? (dark ? const Color(0xffffa7a0) : const Color(0xffb64a46))
        : dark
        ? const Color(0xffe5c475)
        : const Color(0xff8b6b24);
    final statusFill = approved
        ? (dark ? const Color(0xff183226) : const Color(0xffe9f5ed))
        : rejected
        ? (dark ? const Color(0xff382321) : const Color(0xfffbeceb))
        : dark
        ? const Color(0xff332d1e)
        : const Color(0xfffff7e5);
    final statusIcon = approved
        ? Icons.check_rounded
        : rejected
        ? Icons.close_rounded
        : Icons.schedule_rounded;
    final kind = row['kind'] == 'sick' ? 'Sick leave' : 'Ordinary leave';
    final start = latinDigits(row['start_day']?.toString() ?? '—'),
        end = latinDigits(row['end_day']?.toString() ?? '—');
    return Panel(
      children: [
        Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: statusFill,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                Icons.event_available_outlined,
                color: statusColor,
                size: 20,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: theme.textTheme.titleSmall,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    t(context, kind),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
              decoration: BoxDecoration(
                color: statusFill,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(statusIcon, size: 15, color: statusColor),
                  const SizedBox(width: 4),
                  Text(
                    t(context, status == 'review' ? 'Pending' : status),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: statusColor,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 15),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              Icons.date_range_outlined,
              size: 18,
              color: colors.onSurfaceVariant,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Wrap(
                spacing: 6,
                runSpacing: 3,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    start,
                    textDirection: TextDirection.ltr,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  Text(
                    t(context, 'To'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  Text(
                    end,
                    textDirection: TextDirection.ltr,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        if ((row['reason']?.toString() ?? '').isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 11),
            child: Text(
              row['reason'].toString(),
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
                height: 1.35,
              ),
            ),
          ),
        if (row['response'] != null)
          Padding(
            padding: const EdgeInsets.only(top: 9),
            child: Text(
              '${t(context, 'Response')}: ${row['response']}',
              style: theme.textTheme.bodySmall,
            ),
          ),
        if (actions.isNotEmpty) ...[
          const SizedBox(height: 12),
          Divider(color: theme.dividerColor, height: 1),
          const SizedBox(height: 10),
          ...actions,
        ],
      ],
    );
  }
}

class LeaveReviewsPage extends StatelessWidget {
  const LeaveReviewsPage({super.key, required this.session});
  final Session session;
  @override
  Widget build(BuildContext context) => RemoteList(
    api: session.api,
    path: 'leaves?all=1',
    statusFilter: true,
    emptyTitle: 'No leave requests',
    builder: (c, row, reload) => LeaveCard(
      row: row,
      name: row['name']?.toString() ?? '—',
      actions: [
        if (row['attachment_name'] != null) _proofButtons(c, session, row),
        if (row['status'] == 'review')
          Wrap(
            spacing: 10,
            children: [
              _decision(c, row, reload, true),
              _decision(c, row, reload, false),
            ],
          ),
      ],
    ),
  );
  Widget _decision(
    BuildContext c,
    Json row,
    VoidCallback reload,
    bool approve,
  ) => FilledButton.icon(
    style: FilledButton.styleFrom(
      backgroundColor: approve
          ? (Theme.of(c).brightness == Brightness.dark
                ? const Color(0xff11281b)
                : const Color(0xffe7f4eb))
          : (Theme.of(c).brightness == Brightness.dark
                ? const Color(0xff301615)
                : const Color(0xfffbeae8)),
      foregroundColor: approve
          ? (Theme.of(c).brightness == Brightness.dark
                ? const Color(0xff8cdbab)
                : const Color(0xff21613a))
          : (Theme.of(c).brightness == Brightness.dark
                ? const Color(0xffffaaa2)
                : const Color(0xff9d302b)),
    ),
    onPressed: () async {
      final confirmed = await showDialog<bool>(
        context: c,
        builder: (context) => AlertDialog(
          icon: Icon(
            approve ? Icons.check_circle_outline : Icons.cancel_outlined,
            color: approve ? const Color(0xff21613a) : const Color(0xff9d302b),
          ),
          title: Text(
            t(
              context,
              approve ? 'Approve leave request?' : 'Reject leave request?',
            ),
          ),
          content: Text(
            '${row['name']} · ${row['start_day']} — ${row['end_day']}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(t(context, 'Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(t(context, 'Confirm')),
            ),
          ],
        ),
      );
      if (confirmed != true || !c.mounted) return;
      try {
        await session.api.json(
          'leaves/${row['id']}/review',
          method: 'POST',
          body: {
            'approve': approve,
            'response': t(c, approve ? 'Approved' : 'Rejected'),
          },
        );
        reload();
        if (c.mounted) notify(c, t(c, 'Decision saved'), error: false);
      } catch (e) {
        if (c.mounted) notify(c, issue(c, e));
      }
    },
    icon: Icon(approve ? Icons.check : Icons.close),
    label: Text(t(c, approve ? 'Approve' : 'Reject')),
  );
}

Widget _proofButtons(BuildContext c, Session session, Json row) => Wrap(
  children: [
    for (final save in [false, true])
      TextButton.icon(
        onPressed: () => openAppAttachment(
          c,
          session.api,
          "leaves/${row['id']}/file",
          row['attachment_name'],
          save: save,
        ),
        icon: Icon(save ? Icons.download : Icons.visibility_outlined),
        label: Text(save ? 'تحميل' : 'عرض المرفق'),
      ),
  ],
);

Future<void> openNotification(
  BuildContext context,
  Session session,
  Json row,
) async {
  final id = row['id'] as String?;
  if (id != null && row['read_at'] == null) {
    unawaited(
      session.inbox.change(id: id).catchError((Object e) {
        if (context.mounted) notify(context, issue(context, e));
      }),
    );
  }
  switch (row['destination']) {
    case 'vehicles':
      await session.refresh();
      if (context.mounted &&
          (session.admin || session.user?['has_vehicles'] == true))
        await showPage(context, 'السيارات', Vehicles(session: session));
    case 'leaves':
      await showPage(
        context,
        'Leave requests',
        session.admin
            ? LeaveReviewsPage(session: session)
            : LeaveRequestPage(session: session),
      );
    case 'corrections':
      await showPage(
        context,
        'Corrections',
        Corrections(session: session, all: session.admin),
      );
    case 'complaints':
      await showPage(context, 'Complaints', ComplaintsPage(session: session));
    case 'salaries':
      await showPage(context, 'Salary', SalariesPage(session: session));
    case 'attendance':
      await showPage(context, 'Attendance', Home(session: session));
    default:
      if (row['title'] == null) {
        await showPage(
          context,
          'Notifications',
          NotificationList(session: session),
        );
      } else {
        await showDialog<void>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text(row['title']),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(row['body'] ?? ''),
                  if (row['image_url'] != null)
                    Image.network(
                      row['image_url'],
                      cacheWidth: 1200,
                      errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c),
                child: Text(t(c, 'Close')),
              ),
            ],
          ),
        );
      }
  }
}

class _InboxHeader extends StatelessWidget {
  const _InboxHeader(this.session, {this.showTitle = true});
  final Session session;
  final bool showTitle;
  @override
  Widget build(BuildContext context) {
    final count = session.inbox.unread;
    final readButton = TextButton.icon(
      onPressed: count == 0
          ? null
          : () async {
              try {
                await session.inbox.change();
              } catch (e) {
                if (context.mounted) notify(context, issue(context, e));
              }
            },
      style: TextButton.styleFrom(
        backgroundColor: const Color(0xffe8f2ff),
        foregroundColor: const Color(0xff215b9d),
        disabledForegroundColor: const Color(0xff677c91),
        minimumSize: const Size(0, 30),
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        shape: const StadiumBorder(),
      ),
      icon: ServiceIcon(
        ServiceSymbol.readAll,
        color: count > 0 ? const Color(0xff215b9d) : const Color(0xff677c91),
        size: 16,
      ),
      label: Text(
        t(context, 'Read all'),
        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
      ),
    );
    final title = Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        if (showTitle)
          Flexible(
            child: Text(
              t(context, 'Notifications'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ),
        if (count > 0)
          Badge(
            label: Text('$count'),
            backgroundColor: accountBlue,
            textColor: Colors.white,
          ),
      ],
    );
    if (!showTitle)
      return Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [title, readButton],
      );
    return Row(
      textDirection: TextDirection.ltr,
      children: [
        readButton,
        const SizedBox(width: 8),
        Expanded(
          child: Align(alignment: Alignment.centerRight, child: title),
        ),
      ],
    );
  }
}

class _NoticeTile extends StatelessWidget {
  const _NoticeTile(
    this.row, {
    required this.open,
    this.remove,
    this.compact = false,
  });
  final Json row;
  final VoidCallback open;
  final VoidCallback? remove;
  final bool compact;
  @override
  Widget build(BuildContext context) {
    final unread = row['read_at'] == null;
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final accent = dark ? const Color(0xffa8cdff) : const Color(0xff346ea6);
    final symbol = switch (row['destination']) {
      'leaves' => ServiceSymbol.leave,
      'complaints' => ServiceSymbol.complaint,
      'corrections' => ServiceSymbol.correction,
      'salaries' => ServiceSymbol.wallet,
      'attendance' => ServiceSymbol.clock,
      _ => ServiceSymbol.bell,
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: unread
            ? (dark ? const Color(0xff202d3c) : const Color(0xfff0f6fd))
            : (dark ? const Color(0xff26292d) : const Color(0xfff5f6f7)),
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: open,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: 10,
              vertical: compact ? 8 : 12,
            ),
            child: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: .11),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: ServiceIcon(symbol, color: accent, size: 19),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        row['title'],
                        maxLines: compact ? 1 : 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: unread
                              ? FontWeight.w600
                              : FontWeight.w400,
                        ),
                      ),
                      if ((row['body'] ?? '').toString().isNotEmpty)
                        Text(
                          row['body'],
                          maxLines: compact ? 1 : 3,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      if (!compact)
                        Text(
                          stamp(row['created_at']),
                          style: theme.textTheme.labelSmall,
                        ),
                    ],
                  ),
                ),
                if (remove != null)
                  IconButton(
                    tooltip: t(context, 'Delete notification'),
                    onPressed: remove,
                    icon: const Icon(Icons.delete_outline_rounded, size: 19),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class NotificationMenu extends StatefulWidget {
  const NotificationMenu({super.key, required this.session, this.showBadge = true});
  final Session session;
  final bool showBadge;
  @override
  State<NotificationMenu> createState() => _NotificationMenuState();
}

class _NotificationMenuState extends State<NotificationMenu> {
  Session get session => widget.session;
  @override
  void initState() {
    super.initState();
    unawaited(session.inbox.load());
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: session.inbox,
    builder: (_, __) => IconButton(
      style: IconButton.styleFrom(
        padding: EdgeInsets.zero,
        minimumSize: const Size(36, 36),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      tooltip: t(context, 'Notifications'),
      icon: Badge.count(
        count: session.inbox.unread,
        isLabelVisible: widget.showBadge && session.inbox.unread > 0,
        child: const Icon(Icons.notifications_none_rounded),
      ),
      onPressed: () => showDialog<void>(
        context: context,
        barrierColor: Colors.black12,
        builder: (dialogContext) => SafeArea(
          child: Align(
            alignment: AlignmentDirectional.topEnd,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 60, 12, 12),
              child: Material(
                borderRadius: BorderRadius.circular(18),
                clipBehavior: Clip.antiAlias,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: 310,
                    maxHeight: math.min(
                      350,
                      MediaQuery.sizeOf(dialogContext).height * .53,
                    ),
                  ),
                  child: ListenableBuilder(
                    listenable: session.inbox,
                    builder: (_, __) => Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 5, 12, 2),
                          child: _InboxHeader(session),
                        ),
                        Flexible(
                          child: ListView(
                            shrinkWrap: true,
                            padding: const EdgeInsets.symmetric(horizontal: 9),
                            children: [
                              if (session.inbox.error != null)
                                Hint(
                                  session.inbox.error!,
                                  retry: session.inbox.load,
                                )
                              else if (session.inbox.page > 0 &&
                                  session.inbox.rows.isEmpty)
                                EmptyState(
                                  title: t(context, 'No notifications'),
                                  height: 100,
                                ),
                              for (final row in session.inbox.rows.take(3))
                                _NoticeTile(
                                  row,
                                  compact: true,
                                  open: () {
                                    Navigator.pop(dialogContext);
                                    openNotification(context, session, row);
                                  },
                                ),
                            ],
                          ),
                        ),
                        const Divider(height: 1),
                        TextButton(
                          onPressed: () {
                            Navigator.pop(dialogContext);
                            showPage(
                              context,
                              'Notifications',
                              NotificationList(session: session),
                            );
                          },
                          child: Text(t(context, 'View all')),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class NotificationList extends StatefulWidget implements OwnPageHeader {
  const NotificationList({super.key, required this.session});
  final Session session;
  @override
  State<NotificationList> createState() => _NotificationListState();
}

class _NotificationListState extends State<NotificationList> {
  Session get session => widget.session;
  @override
  void initState() {
    super.initState();
    unawaited(session.inbox.load());
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: session.inbox,
    builder: (_, __) => Scaffold(
      appBar: pageHeader(
        context,
        'Notifications',
        actions: [
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 12),
            child: _InboxHeader(session, showTitle: false),
          ),
        ],
      ),
      body: Pane.builder(
        emptyTitle: session.inbox.page > 0 && session.inbox.rows.isEmpty
            ? t(context, 'No notifications')
            : null,
        onRefresh: () => session.inbox.load(force: true),
        itemCount: (session.inbox.error != null ? 1 : 0) +
            session.inbox.rows.length +
            (session.inbox.hasMore ? 1 : 0),
        itemBuilder: (context, index) {
          if (session.inbox.error != null) {
            if (index == 0) return Hint(session.inbox.error!, retry: session.inbox.load);
            index--;
          }
          if (index >= session.inbox.rows.length) {
            return TextButton(
              onPressed: () => session.inbox.load(more: true),
              child: Text(t(context, 'Load more')),
            );
          }
          final row = session.inbox.rows[index];
          return _NoticeTile(
            row,
            open: () => openNotification(context, session, row),
            remove: () async {
              try {
                await session.inbox.change(
                  id: row['id'] as String,
                  delete: true,
                );
              } catch (e) {
                if (context.mounted) notify(context, issue(context, e));
              }
            },
          );
        },
      ),
    ),
  );
}
