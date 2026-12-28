import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:native_glass_navbar/native_glass_navbar.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/session.dart';
import '../i18n.dart';
import '../ramadan.dart';
import 'account.dart';
import 'common.dart';
import 'theme_reveal.dart';
import 'service_icon.dart';

import 'employee_services.dart';
import 'leave_notifications.dart';
import 'beyond_bot.dart';

const _blue = Color(0xff0860e8),
    _softBlue = Color(0xffedf3ff),
    _border = Color(0xffe3e7f0),
    _text = Color(0xff17191f),
    _muted = Color(0xff737b8d);

class AccountDetails extends StatefulWidget implements OwnPageHeader {
  const AccountDetails({super.key, required this.session});
  final Session session;
  @override
  State<AccountDetails> createState() => _AccountDetailsState();
}

class _AccountDetailsState extends State<AccountDetails> {
  Map<String, dynamic> details = {};
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final data = await widget.session.api.json('me/details');
      if (mounted) setState(() => details = Map<String, dynamic>.from(data));
    } catch (e) {
      if (mounted) notify(context, issue(context, e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    final values = details.isEmpty
        ? widget.session.user ?? <String, dynamic>{}
        : details;
    return Scaffold(
      appBar: pageHeader(context, ar ? 'بيانات الحساب' : 'Account details'),
      body: Pane(
        children: [
          for (final (path, title, icon) in [
            (
              '/privacy',
              ar ? 'سياسة الخصوصية' : 'Privacy policy',
              Icons.privacy_tip_outlined,
            ),
            (
              '/terms',
              ar ? 'شروط الاستخدام' : 'Terms of use',
              Icons.description_outlined,
            ),
          ])
            ListTile(
              leading: Icon(icon),
              title: Text(title),
              onTap: () async {
                final url = Uri.parse(widget.session.api.origin).resolve(path);
                try {
                  if (await launchUrl(
                    url,
                    mode: LaunchMode.externalApplication,
                  ))
                    return;
                } catch (_) {}
                if (context.mounted)
                  notify(
                    context,
                    ar ? 'تعذر فتح الرابط' : 'Could not open link',
                  );
              },
            ),
          Panel(
            children: [
              for (final entry in _profileFields.entries)
                detail(context, entry.value, values[entry.key]),
            ],
          ),
        ],
      ),
    );
  }
}

const _profileFields = {
  'name': 'Name',
  'phone': 'Mobile number',
  'email': 'Work email',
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

class AccountScreen extends StatelessWidget {
  const AccountScreen({super.key, required this.session});
  final Session session;

  Future<void> _preference(
    BuildContext context,
    String? locale,
    String? appearance,
  ) async {
    try {
      if (appearance != null && appearance != session.theme.name) {
        final dark =
            appearance == 'dark' ||
            appearance == 'system' &&
                MediaQuery.platformBrightnessOf(context) == Brightness.dark;
        if (dark != (Theme.of(context).brightness == Brightness.dark))
          ThemeReveal.start(context);
      }
      await session.preferences(
        locale ?? session.locale,
        appearance ?? session.theme.name,
      );
    } catch (e) {
      if (context.mounted) notify(context, issue(context, e));
    }
  }

  Future<void> _logout(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(t(c, 'Sign out')),
        content: Text(t(c, 'Log out confirmation')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(t(c, 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(t(c, 'Sign out')),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await session.logout();
    } catch (e) {
      if (context.mounted) notify(context, issue(context, e));
    }
  }

  void _open(BuildContext context, String title, Widget page) =>
      showPage(context, title, page);
  void _settings(BuildContext context) =>
      showPage(context, 'Account settings', AccountDetails(session: session));
  void _language(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    constraints: BoxConstraints.tightFor(
      width: MediaQuery.sizeOf(context).width,
    ),
    builder: (c) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final language in const ['ar', 'en'])
            ListTile(
              title: Text(language == 'ar' ? 'العربية' : 'English'),
              trailing: session.locale == language
                  ? const Icon(Icons.check, color: _blue)
                  : null,
              onTap: () {
                Navigator.pop(c);
                _preference(context, language, null);
              },
            ),
        ],
      ),
    ),
  );
  void _appearance(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    constraints: BoxConstraints.tightFor(
      width: MediaQuery.sizeOf(context).width,
    ),
    builder: (c) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final mode in const ['light', 'dark', 'system'])
            ListTile(
              title: Text(t(c, mode)),
              trailing: session.theme.name == mode
                  ? const Icon(Icons.check, color: _blue)
                  : null,
              onTap: () {
                Navigator.pop(c);
                _preference(context, null, mode);
              },
            ),
        ],
      ),
    ),
  );
  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark,
        ink = dark ? Colors.white : _text,
        muted = dark ? const Color(0xffaeb8c8) : _muted,
        border = dark ? const Color(0xff364256) : _border,
        surface = Theme.of(context).colorScheme.surface;
    final user = session.user!;
    Widget iconBox(IconData icon) => Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: dark ? const Color(0xff203651) : _softBlue,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Icon(
        icon,
        size: 24,
        color: dark ? const Color(0xff7fb2ff) : _blue,
      ),
    );
    Widget card(List<Widget> rows) => Container(
      decoration: BoxDecoration(
        color: surface,
        border: Border.all(color: border),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            rows[i],
            if (i < rows.length - 1)
              Divider(height: 1, indent: 16, endIndent: 16, color: border),
          ],
        ],
      ),
    );
    Widget row({
      required IconData icon,
      required String title,
      String? subtitle,
      String? value,
      Widget? trailing,
      VoidCallback? onTap,
      // For switch rows the switch itself carries the one
      // screen-reader name (title + subtitle); the visible text is
      // then excluded so VoiceOver does not read the name twice.
      bool excludeTextSemantics = false,
    }) => InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            iconBox(icon),
            const SizedBox(width: 12),
            Expanded(
              child: ExcludeSemantics(
                excluding: excludeTextSemantics,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      t(context, title),
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w300,
                        color: ink,
                      ),
                    ),
                    if (subtitle != null)
                      Text(
                        t(context, subtitle),
                        style: TextStyle(
                          fontSize: 12,
                          color: muted,
                          fontWeight: FontWeight.w300,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (value != null)
              Text(
                value,
                style: TextStyle(
                  fontSize: 15,
                  color: muted,
                  fontWeight: FontWeight.w300,
                ),
              ),
            if (trailing != null) ...[const SizedBox(width: 6), trailing],
          ],
        ),
      ),
    );
    Widget shortcut(String label, int shape, VoidCallback onTap) => Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: Container(
          height: 104,
          decoration: BoxDecoration(
            color: dark ? const Color(0xff203651) : _softBlue,
            borderRadius: BorderRadius.circular(22),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SizedBox(
                width: 34,
                height: 34,
                child: CustomPaint(
                  painter: _ShortcutPainter(shape, dark: dark),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                t(context, label),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w300,
                  color: ink,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final list = ListView(
      padding: EdgeInsets.fromLTRB(
        16,
        0,
        16,
        // Admin extra clears the floating Beyond Bot column at full
        // scroll: nav 49 + gap 12 + balloon ~40 + tail 12 + icon 110
        // + gap 12, less the 24 base padding below.
        24 + MediaQuery.paddingOf(context).bottom + (session.admin ? 212 : 0),
      ),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1100),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  height: 232,
                  decoration: BoxDecoration(
                    color: _blue,
                    borderRadius: BorderRadius.circular(28),
                  ),
                  child: Stack(
                    children: [
                      PositionedDirectional(
                        top: 22,
                        end: 22,
                        child: SizedBox(
                          width: 44,
                          height: 44,
                          // Plain button, no Liquid Glass: the native
                          // glass press state drew an ugly pale square
                          // on long press (same fix as the vehicle gear).
                          child: IconButton(
                            tooltip: t(context, 'Account settings'),
                            onPressed: () => _settings(context),
                            style: IconButton.styleFrom(
                              backgroundColor: Colors.white.withValues(
                                alpha: 0.18,
                              ),
                              foregroundColor: Colors.white,
                              shape: const CircleBorder(),
                            ),
                            icon: const Icon(Icons.settings, size: 24),
                          ),
                        ),
                      ),
                      Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 76,
                              height: 76,
                              decoration: BoxDecoration(
                                color: _softBlue,
                                borderRadius: BorderRadius.circular(22),
                              ),
                              child: const Icon(
                                Icons.person_outline_rounded,
                                color: _blue,
                                size: 48,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: Text(
                                    user['name']?.toString() ?? '—',
                                    textAlign: TextAlign.center,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 22,
                                      fontWeight: FontWeight.w300,
                                    ),
                                  ),
                                ),
                                if (session.admin) ...[
                                  const SizedBox(width: 6),
                                  const Text(
                                    '★',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 18,
                                      height: 1,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: .2),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                (user['job_title']
                                            ?.toString()
                                            .trim()
                                            .isNotEmpty ??
                                        false)
                                    ? user['job_title'].toString()
                                    : t(
                                        context,
                                        user['employee_type']?.toString() ??
                                            'worker',
                                      ),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w400,
                                ),
                              ),
                            ),
                            const SizedBox(height: 7),
                            Text(
                              (user['phone']?.toString() ?? '—').replaceFirst(
                                RegExp(r'^\+966'),
                                '0',
                              ),
                              textDirection: TextDirection.ltr,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 17,
                                fontWeight: FontWeight.w300,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    shortcut(
                      'Leave requests',
                      0,
                      () => _open(
                        context,
                        session.admin ? 'Leave requests' : 'Request leave',
                        session.admin
                            ? LeaveReviewsPage(session: session)
                            : LeaveRequestPage(session: session),
                      ),
                    ),
                    const SizedBox(width: 10),
                    shortcut(
                      'Complaints',
                      1,
                      () => _open(
                        context,
                        'Complaints',
                        ComplaintsPage(session: session),
                      ),
                    ),
                    const SizedBox(width: 10),
                    shortcut(
                      'Salary',
                      2,
                      () => _open(
                        context,
                        'Salary',
                        SalariesPage(session: session),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                Text(
                  t(context, 'Preferences'),
                  style: TextStyle(
                    fontSize: 19,
                    color: ink,
                    fontWeight: FontWeight.w400,
                  ),
                ),
                const SizedBox(height: 10),
                card([
                  _QuickSignInSwitch(
                    session: session,
                    builder: (value, onChanged) => row(
                      icon: Icons.fingerprint,
                      title: 'Quick sign-in',
                      subtitle: 'Use device security to sign in',
                      // One screen-reader name: the switch carries
                      // title + subtitle. When the switch is disabled
                      // it is excluded from semantics, so the row text
                      // stays readable instead.
                      excludeTextSemantics: onChanged != null,
                      trailing: GlassSwitch(
                        value: value,
                        semanticLabel:
                            '${t(context, 'Quick sign-in')}. ${t(context, 'Use device security to sign in')}',
                        onChanged: onChanged,
                      ),
                    ),
                  ),
                  row(
                    icon: Icons.language,
                    title: 'Language',
                    value: session.locale == 'ar' ? 'العربية' : 'English',
                    trailing: RotatedBox(
                      quarterTurns: 3,
                      child: Icon(Icons.chevron_left, size: 20, color: ink),
                    ),
                    onTap: () => _language(context),
                  ),
                  row(
                    icon: Icons.light_mode_outlined,
                    title: 'Appearance',
                    trailing: _AppearanceToggle(
                      dark: dark,
                      onSelect: (mode) => _preference(context, null, mode),
                    ),
                    onTap: () => _appearance(context),
                  ),
                ]),
                if (user['role'] == 'owner') ...[
                  const SizedBox(height: 16),
                  card([RamadanOwnerToggles(session: session)]),
                ],
                const SizedBox(height: 16),
                card([
                  row(
                    icon: Icons.lock_outline,
                    title: 'Change password',
                    trailing: Icon(
                      Directionality.of(context) == TextDirection.rtl
                          ? Icons.chevron_left
                          : Icons.chevron_right,
                      color: ink,
                    ),
                    onTap: () => _open(
                      context,
                      'Change password',
                      PasswordPage(session: session),
                    ),
                  ),
                ]),
                const SizedBox(height: 20),
                SizedBox(
                  height: 56,
                  child: TextButton.icon(
                    onPressed: () => _logout(context),
                    style: TextButton.styleFrom(
                      backgroundColor: dark
                          ? Theme.of(context).colorScheme.errorContainer
                          : const Color(0xfffce1e4),
                      foregroundColor: dark
                          ? Theme.of(context).colorScheme.onErrorContainer
                          : const Color(0xff991b1b),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20),
                      ),
                    ),
                    icon: const Icon(Icons.logout),
                    label: Text(
                      t(context, 'Sign out'),
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w300,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
    if (!session.admin) return list;
    // Floating Beyond Bot entry above the nav bar, on the start side
    // (right in Arabic, left in English),
    // with its speech bubble. The animated 3D icon is the confirmed
    // beyond-bot-3d-256.webp (48-frame loop, transparent), stored as
    // a base64 asset because the GitHub connector only pushes UTF-8
    // snapshots and cannot carry the binary .webp itself.
    return Stack(
      children: [
        list,
        PositionedDirectional(
          start: 16,
          bottom: 49 + MediaQuery.paddingOf(context).bottom + 12,
          child: Semantics(
            button: true,
            label: t(context, 'I am Beyond Bot, ask me!'),
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              splashFactory: NoSplash.splashFactory,
              highlightColor: Colors.transparent,
              onTap: () =>
                  _open(context, 'Beyond Bot', BeyondBotPage(session: session)),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    constraints: const BoxConstraints(maxWidth: 212),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14.4,
                      vertical: 9.6,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xff0759ea),
                      borderRadius: BorderRadius.circular(16.8),
                    ),
                    child: Text(
                      t(context, 'I am Beyond Bot, ask me!'),
                      style: const TextStyle(fontSize: 15, color: Colors.white),
                    ),
                  ),
                  Padding(
                    // Tail centered over the 110 icon (center 55).
                    padding: const EdgeInsetsDirectional.only(start: 49),
                    child: Transform.rotate(
                      angle: 0.7853981633974483,
                      child: Container(
                        width: 12,
                        height: 12,
                        decoration: const BoxDecoration(
                          color: Color(0xff0759ea),
                        ),
                      ),
                    ),
                  ),
                  _BeyondBotFloatingIcon(
                    semanticLabel: t(context, 'Beyond Bot'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Quick sign-in switch with a pending value.
///
/// The native switch moves as soon as it is tapped, but enabling or
/// disabling quick sign-in is async (device-security prompt, server
/// call) and can fail or be cancelled without [Session] notifying.
/// Holding the requested value here and clearing it in `finally`
/// rebuilds the switch with the session's real value, so a failure
/// or cancellation visibly returns the switch instead of leaving it
/// showing the opposite of the actual state.
class _QuickSignInSwitch extends StatefulWidget {
  const _QuickSignInSwitch({required this.session, required this.builder});
  final Session session;
  final Widget Function(bool value, ValueChanged<bool>? onChanged) builder;
  @override
  State<_QuickSignInSwitch> createState() => _QuickSignInSwitchState();
}

class _QuickSignInSwitchState extends State<_QuickSignInSwitch> {
  bool? _pendingValue;
  bool _busy = false;

  Future<void> _toggle(bool enabled) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _pendingValue = enabled;
    });
    try {
      if (enabled) {
        await widget.session.setQuickLogin();
      } else {
        await widget.session.disableQuickLogin();
      }
    } catch (e) {
      if (mounted) notify(context, issue(context, e));
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _pendingValue = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    return widget.builder(
      _pendingValue ?? session.quickEnabled,
      session.quickAvailable || session.quickEnabled ? _toggle : null,
    );
  }
}

class _ShortcutPainter extends CustomPainter {
  const _ShortcutPainter(this.shape, {this.dark = false});
  final int shape;
  final bool dark;
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = dark ? const Color(0xff7fb2ff) : _blue
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final w = size.width, h = size.height;
    if (shape == 0) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(3, 5, w - 6, h - 8),
          const Radius.circular(4),
        ),
        p,
      );
      canvas.drawLine(Offset(3, 13), Offset(w - 3, 13), p);
      for (final x in [10.0, 23.0])
        for (final y in [20.0, 27.0]) canvas.drawCircle(Offset(x, y), 1, p);
      canvas.drawLine(const Offset(11, 2), const Offset(11, 9), p);
      canvas.drawLine(Offset(w - 11, 2), Offset(w - 11, 9), p);
    } else if (shape == 1) {
      final path = Path()
        ..moveTo(6, 5)
        ..quadraticBezierTo(17, -1, 28, 5)
        ..quadraticBezierTo(36, 11, 30, 22)
        ..quadraticBezierTo(24, 30, 13, 27)
        ..lineTo(4, 32)
        ..lineTo(7, 23)
        ..quadraticBezierTo(0, 13, 6, 5);
      canvas.drawPath(path, p);
      for (final x in [12.0, 18.0, 24.0])
        canvas.drawCircle(Offset(x, 15), 1, p);
    } else {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(3, 9, w - 6, h - 13),
          const Radius.circular(4),
        ),
        p,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(18, 15, 12, 8),
          const Radius.circular(2),
        ),
        p,
      );
      canvas.drawLine(const Offset(7, 9), const Offset(25, 4), p);
    }
  }

  @override
  bool shouldRepaint(covariant _ShortcutPainter old) =>
      old.shape != shape || old.dark != dark;
}

class _AppearanceToggle extends StatelessWidget {
  const _AppearanceToggle({required this.dark, required this.onSelect});
  final bool dark;
  final ValueChanged<String> onSelect;
  @override
  Widget build(BuildContext context) {
    final track = dark ? const Color(0xff192331) : const Color(0xffe9eef6);
    final selected = dark ? const Color(0xff354860) : Colors.white;
    return Container(
      width: 88,
      height: 40,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: track,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Stack(
        children: [
          AnimatedAlign(
            alignment: dark ? Alignment.centerRight : Alignment.centerLeft,
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 160),
            curve: Curves.easeOut,
            child: Container(
              width: 40,
              height: 34,
              decoration: BoxDecoration(
                color: selected,
                borderRadius: BorderRadius.circular(18),
              ),
            ),
          ),
          Row(
            textDirection: TextDirection.ltr,
            children: [
              for (final night in [false, true])
                Expanded(
                  child: Semantics(
                    selected: night == dark,
                    child: IconButton(
                      tooltip: t(context, night ? 'Dark' : 'Light'),
                      padding: EdgeInsets.zero,
                      onPressed: () => onSelect(night ? 'dark' : 'light'),
                      icon: ServiceIcon(
                        night ? ServiceSymbol.moon : ServiceSymbol.sun,
                        size: 20,
                        color: night == dark
                            ? (dark
                                  ? const Color(0xffc5ddff)
                                  : const Color(0xff935e13))
                            : Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The confirmed animated Beyond Bot icon (beyond-bot-3d-256.webp,
/// 256px, 48 frames, transparent). Its exact bytes ship as a base64
/// asset and are decoded once; no extra package is involved.
class _BeyondBotFloatingIcon extends StatefulWidget {
  const _BeyondBotFloatingIcon({required this.semanticLabel});
  final String semanticLabel;
  @override
  State<_BeyondBotFloatingIcon> createState() => _BeyondBotFloatingIconState();
}

class _BeyondBotFloatingIconState extends State<_BeyondBotFloatingIcon> {
  static Uint8List? _bytes;
  Uint8List? bytes = _bytes;

  @override
  void initState() {
    super.initState();
    if (bytes == null) {
      rootBundle
          .loadString('assets/brand/beyond-bot-3d-256.webp.b64')
          .then((encoded) {
            _bytes = base64Decode(encoded.replaceAll(RegExp(r'\s'), ''));
            if (mounted) setState(() => bytes = _bytes);
          })
          .catchError((Object _) {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = bytes;
    if (data == null) {
      // While decoding (or if the asset ever fails) show the company
      // mark instead of an empty 110x110 hole.
      return Image.asset(
        'assets/brand/mark.png',
        width: 110,
        height: 110,
        fit: BoxFit.contain,
        semanticLabel: widget.semanticLabel,
      );
    }
    return Image.memory(
      data,
      width: 110,
      height: 110,
      fit: BoxFit.contain,
      gaplessPlayback: true,
      semanticLabel: widget.semanticLabel,
    );
  }
}
