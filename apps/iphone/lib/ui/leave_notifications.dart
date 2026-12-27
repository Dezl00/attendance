import 'attachment_viewer.dart';
import 'vehicles.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;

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
      await showSuccessOverlay(
        context,
        title: Localizations.localeOf(context).languageCode == 'ar'
            ? 'تم إرسال طلب الإجازة'
            : 'Leave request sent',
      );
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
      listPadding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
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
    final dark = Theme.of(context).brightness == Brightness.dark;
    final status = row['status']?.toString() ?? 'review';
    final kind = row['kind'] == 'sick' ? 'Sick leave' : 'Ordinary leave';
    final start = latinDigits(row['start_day']?.toString() ?? '—'),
        end = latinDigits(row['end_day']?.toString() ?? '—');
    final reason = row['reason']?.toString() ?? '';
    final reply = row['response']?.toString();
    return DesignCard(
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            const SizedBox(width: 8),
            SoftStatusBadge(status: status),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 1),
              decoration: BoxDecoration(
                color: dark ? const Color(0xff102a56) : designBlueSoft,
                borderRadius: BorderRadius.circular(99),
              ),
              child: Text(
                t(context, kind),
                style: TextStyle(
                  fontSize: 12,
                  color: dark ? const Color(0xff84adff) : designBlueDeep,
                ),
              ),
            ),
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: '${t(context, 'From')} '),
                  TextSpan(
                    text: start,
                    style: const TextStyle(
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  TextSpan(text: ' ${t(context, 'To')} '),
                  TextSpan(
                    text: end,
                    style: const TextStyle(
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              style: TextStyle(
                fontSize: 12,
                color: dark ? const Color(0xffc3cad4) : const Color(0xff475467),
              ),
            ),
          ],
        ),
        if (reason.isNotEmpty || (reply != null && reply.isNotEmpty)) ...[
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: designCell(context),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text.rich(
              TextSpan(
                children: [
                  if (reason.isNotEmpty) ...[
                    TextSpan(
                      text: '${t(context, 'Note')}: ',
                      style: TextStyle(color: designMuted(context)),
                    ),
                    TextSpan(text: reason),
                  ],
                  if (reason.isNotEmpty && reply != null && reply.isNotEmpty)
                    const TextSpan(text: '\n'),
                  if (reply != null && reply.isNotEmpty) ...[
                    TextSpan(
                      text: '${t(context, 'Response')}: ',
                      style: TextStyle(color: designMuted(context)),
                    ),
                    TextSpan(text: reply),
                  ],
                ],
              ),
              style: const TextStyle(fontSize: 12, height: 1.8),
            ),
          ),
        ],
        if (actions.isNotEmpty) ...[
          const SizedBox(height: 8),
          for (var i = 0; i < actions.length; i++) ...[
            if (i > 0) const SizedBox(height: 8),
            actions[i],
          ],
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
    listPadding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
    emptyTitle: 'No leave requests',
    builder: (c, row, reload) => LeaveCard(
      row: row,
      name: row['name']?.toString() ?? '—',
      actions: [
        if (row['attachment_name'] != null) _proofButtons(c, session, row),
        if (row['status'] == 'review')
          Row(
            children: [
              Expanded(child: _decision(c, row, reload, true)),
              const SizedBox(width: 8),
              Expanded(child: _decision(c, row, reload, false)),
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
  ) => SizedBox(
    height: 44,
    child: FilledButton(
      style: FilledButton.styleFrom(
        elevation: 0,
        backgroundColor: approve ? designBlue : designSoft(c),
        foregroundColor: approve
            ? Colors.white
            : (Theme.of(c).brightness == Brightness.dark
                  ? const Color(0xffc3cad4)
                  : const Color(0xff344054)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: const TextStyle(fontSize: 13),
      ),
      onPressed: () async {
        final confirmed = await showDialog<bool>(
          context: c,
          builder: (context) => AlertDialog(
            icon: Icon(
              approve ? Icons.check_circle_outline : Icons.cancel_outlined,
              color: approve
                  ? const Color(0xff21613a)
                  : const Color(0xff9d302b),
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
      child: Text(t(c, approve ? 'Approve' : 'Reject')),
    ),
  );
}

Widget _proofButtons(BuildContext c, Session session, Json row) => Row(
  children: [
    for (final save in [false, true]) ...[
      if (save) const SizedBox(width: 8),
      Expanded(
        child: SizedBox(
          height: 44,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: FilledButton(
              style: FilledButton.styleFrom(
                elevation: 0,
                backgroundColor: designSoft(c),
                foregroundColor: Theme.of(c).brightness == Brightness.dark
                    ? const Color(0xffc3cad4)
                    : const Color(0xff344054),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                textStyle: const TextStyle(fontSize: 12),
              ),
              onPressed: () => openAppAttachment(
                c,
                session.api,
                "leaves/${row['id']}/file",
                row['attachment_name'],
                save: save,
              ),
              child: Text(t(c, save ? 'Download' : 'View attachment')),
            ),
          ),
        ),
      ),
    ],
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
    final readButton = TextButton(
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
        backgroundColor: const Color(0xffe8effd),
        foregroundColor: const Color(0xff1e4589),
        disabledForegroundColor: const Color(0xff677c91),
        minimumSize: const Size(0, 44),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        shape: const StadiumBorder(),
      ),
      child: Text(
        t(context, 'Read all'),
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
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
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
          decoration: BoxDecoration(
            color: const Color(0xff1e47b8),
            borderRadius: BorderRadius.circular(99),
          ),
          child: Text(
            latinDigits('$count'),
            style: const TextStyle(fontSize: 12, color: Colors.white),
          ),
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
  const _NoticeTile(this.row, {required this.open, this.compact = false});
  final Json row;
  final VoidCallback open;
  final bool compact;
  @override
  Widget build(BuildContext context) {
    final unread = row['read_at'] == null;
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final symbol = switch (row['destination']) {
      'leaves' => ServiceSymbol.leave,
      'complaints' => ServiceSymbol.complaint,
      'corrections' => ServiceSymbol.correction,
      'salaries' => ServiceSymbol.wallet,
      'attendance' => ServiceSymbol.clock,
      _ => ServiceSymbol.bell,
    };
    final created = DateTime.tryParse(row['created_at']?.toString() ?? '');
    var timeText = stamp(row['created_at']);
    if (created != null) {
      final d = riyadh(created);
      final ar = Localizations.localeOf(context).languageCode == 'ar';
      final hour = d.hour % 12 == 0 ? 12 : d.hour % 12;
      timeText = latinDigits(
        '${dayKey(d)} · $hour:${d.minute.toString().padLeft(2, '0')} ${ar ? (d.hour < 12 ? 'ص' : 'م') : (d.hour < 12 ? 'AM' : 'PM')}',
      );
    }
    return Material(
      color: theme.colorScheme.surface,
      child: InkWell(
        onTap: open,
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 10 : 16,
            vertical: compact ? 8 : 12,
          ),
          decoration: compact
              ? null
              : BoxDecoration(
                  border: Border(
                    bottom: BorderSide(color: designBorder(context)),
                  ),
                ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: designSoft(context),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: ServiceIcon(
                  symbol,
                  color: dark
                      ? const Color(0xffc3cad4)
                      : const Color(0xff475467),
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            row['title']?.toString() ?? '',
                            maxLines: compact ? 1 : 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: unread
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: unread ? designBlue : Colors.transparent,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ],
                    ),
                    if ((row['body'] ?? '').toString().isNotEmpty)
                      Text(
                        row['body'].toString(),
                        maxLines: compact ? 1 : 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.7,
                          color: dark
                              ? const Color(0xffc3cad4)
                              : const Color(0xff475467),
                        ),
                      ),
                    if (!compact)
                      Text(
                        timeText,
                        style: TextStyle(
                          fontSize: 11,
                          color: designMuted(context),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Swipe-to-delete from the Inbox design: a short swipe (left-to-right
/// in Arabic, mirrored in English) reveals an 84px red delete button;
/// a long swipe past 200px deletes on release. Deletion is two-stage:
/// the red first expands across the whole row (240ms), then the row
/// collapses (360ms) while the rows below rise gently.
class _SwipeNotice extends StatefulWidget {
  const _SwipeNotice({
    super.key,
    required this.row,
    required this.open,
    required this.isOpen,
    required this.onOpenChanged,
    required this.remove,
  });
  final Json row;
  final VoidCallback open;
  final bool isOpen;
  final ValueChanged<bool> onOpenChanged;
  final Future<void> Function() remove;
  @override
  State<_SwipeNotice> createState() => _SwipeNoticeState();
}

class _SwipeNoticeState extends State<_SwipeNotice>
    with SingleTickerProviderStateMixin {
  static const _openWidth = 84.0;
  static const _fullThreshold = 200.0;
  double _offset = 0;
  bool _dragging = false;
  bool _leaving = false;
  bool _collapsed = false;
  late final AnimationController _anim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 300),
  );
  Animation<double>? _tween;

  @override
  void didUpdateWidget(_SwipeNotice old) {
    super.didUpdateWidget(old);
    if (!_dragging && !_leaving && old.isOpen != widget.isOpen) {
      _animateTo(widget.isOpen ? _openWidth : 0);
    }
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  void _animateTo(double target, {Duration? duration, VoidCallback? done}) {
    if (MediaQuery.disableAnimationsOf(context)) {
      setState(() => _offset = target);
      done?.call();
      return;
    }
    _anim.duration = duration ?? const Duration(milliseconds: 300);
    _tween =
        Tween(begin: _offset, end: target).animate(
          CurvedAnimation(parent: _anim, curve: const Cubic(0.32, 0.72, 0, 1)),
        )..addListener(() {
          if (mounted) setState(() => _offset = _tween!.value);
        });
    _anim.forward(from: 0).whenComplete(() {
      if (mounted) done?.call();
    });
  }

  Future<void> _delete(double width) async {
    if (_leaving) return;
    setState(() => _leaving = true);
    widget.onOpenChanged(false);
    // Stage 1: red expands across the full row.
    await Future<void>.delayed(Duration.zero);
    if (!mounted) return;
    final reduced = MediaQuery.disableAnimationsOf(context);
    if (!reduced) {
      _animateTo(width, duration: const Duration(milliseconds: 240));
      await Future<void>.delayed(const Duration(milliseconds: 240));
      if (!mounted) return;
      // Stage 2: row collapses, rows below rise.
      setState(() => _collapsed = true);
      await Future<void>.delayed(const Duration(milliseconds: 360));
      if (!mounted) return;
    }
    try {
      await widget.remove();
    } catch (_) {
      // remove() already notified; restore the row.
      if (mounted) {
        setState(() {
          _leaving = false;
          _collapsed = false;
          _offset = 0;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final sign = rtl ? 1.0 : -1.0;
    final reduced = MediaQuery.disableAnimationsOf(context);
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth;
        return AnimatedSize(
          duration: reduced ? Duration.zero : const Duration(milliseconds: 360),
          curve: const Cubic(0.32, 0.72, 0, 1),
          alignment: Alignment.topCenter,
          child: AnimatedOpacity(
            duration: reduced
                ? Duration.zero
                : const Duration(milliseconds: 360),
            opacity: _collapsed ? 0 : 1,
            child: _collapsed
                ? const SizedBox(width: double.infinity, height: 0)
                : Semantics(
                    customSemanticsActions: {
                      CustomSemanticsAction(
                        label: t(context, 'Delete notification'),
                      ): () =>
                          _delete(width),
                    },
                    child: Stack(
                      children: [
                        if (_offset > 0)
                          Positioned(
                            top: 0,
                            bottom: 0,
                            left: rtl ? 0 : null,
                            right: rtl ? null : 0,
                            width: _offset,
                            child: Material(
                              color: const Color(0xffe5484d),
                              child: InkWell(
                                onTap: () => _delete(width),
                                child: Center(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        Icons.delete_outline,
                                        size: 22,
                                        color: Colors.white,
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        t(context, 'Delete'),
                                        maxLines: 1,
                                        overflow: TextOverflow.clip,
                                        style: const TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        Transform.translate(
                          offset: Offset(sign * _offset, 0),
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onHorizontalDragStart: _leaving
                                ? null
                                : (_) {
                                    _anim.stop();
                                    setState(() => _dragging = true);
                                  },
                            onHorizontalDragUpdate: _leaving
                                ? null
                                : (details) => setState(() {
                                    _offset =
                                        (_offset + sign * details.delta.dx)
                                            .clamp(0.0, width);
                                  }),
                            onHorizontalDragEnd: _leaving
                                ? null
                                : (_) {
                                    setState(() => _dragging = false);
                                    if (_offset >= _fullThreshold) {
                                      _delete(width);
                                    } else if (_offset > 40) {
                                      widget.onOpenChanged(true);
                                      _animateTo(_openWidth);
                                    } else {
                                      widget.onOpenChanged(false);
                                      _animateTo(0);
                                    }
                                  },
                            onHorizontalDragCancel: _leaving
                                ? null
                                : () {
                                    setState(() => _dragging = false);
                                    _animateTo(widget.isOpen ? _openWidth : 0);
                                  },
                            child: _NoticeTile(
                              widget.row,
                              open: () {
                                if (_offset > 0) {
                                  widget.onOpenChanged(false);
                                  _animateTo(0);
                                } else {
                                  widget.open();
                                }
                              },
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        );
      },
    );
  }
}

class NotificationMenu extends StatefulWidget {
  const NotificationMenu({
    super.key,
    required this.session,
    this.showBadge = true,
  });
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
  String? _openId;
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
        padding: const EdgeInsets.symmetric(vertical: 4),
        emptyTitle: session.inbox.page > 0 && session.inbox.rows.isEmpty
            ? t(context, 'No notifications')
            : null,
        onRefresh: () => session.inbox.load(force: true),
        itemCount:
            (session.inbox.error != null ? 1 : 0) +
            session.inbox.rows.length +
            (session.inbox.hasMore ? 1 : 0),
        itemBuilder: (context, index) {
          if (session.inbox.error != null) {
            if (index == 0)
              return Hint(session.inbox.error!, retry: session.inbox.load);
            index--;
          }
          if (index >= session.inbox.rows.length) {
            return TextButton(
              onPressed: () => session.inbox.load(more: true),
              child: Text(t(context, 'Load more')),
            );
          }
          final row = session.inbox.rows[index];
          final id = row['id']?.toString() ?? '$index';
          return _SwipeNotice(
            key: ValueKey(id),
            row: row,
            isOpen: _openId == id,
            onOpenChanged: (open) => setState(() => _openId = open ? id : null),
            open: () => openNotification(context, session, row),
            remove: () async {
              try {
                await session.inbox.change(
                  id: row['id'] as String,
                  delete: true,
                );
              } catch (e) {
                if (context.mounted) notify(context, issue(context, e));
                rethrow;
              }
            },
          );
        },
      ),
    ),
  );
}
