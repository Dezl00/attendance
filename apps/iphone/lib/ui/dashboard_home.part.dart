part of 'employee.dart';

const dashboardBlue = Color(0xff0759ea), dashboardBorder = Color(0xffd5dff1);

enum _HomeState { beforeCheckIn, working, completed, outsideZone }

class Home extends StatefulWidget {
  const Home({super.key, required this.session});
  final Session session;
  @override
  State<Home> createState() => _HomeStateState();
}

class _HomeStateState extends State<Home> {
  Position? _fix;
  bool _locating = true;
  bool _busy = false;
  Timer? _ticker;
  Timer? _relocate;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
    _relocate = Timer.periodic(const Duration(seconds: 60), (_) => _locate());
    _locate();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _relocate?.cancel();
    super.dispose();
  }

  Future<void> _locate() async {
    try {
      final fix = await widget.session.locate();
      if (mounted) {
        setState(() {
          _fix = fix;
          _locating = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _locating = false);
    }
  }

  String _clock(BuildContext context, DateTime? instant) {
    if (instant == null) return '--:--';
    final d = riyadh(instant);
    final hour = d.hour % 12 == 0 ? 12 : d.hour % 12;
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    final period = ar ? (d.hour < 12 ? 'ص' : 'م') : (d.hour < 12 ? 'AM' : 'PM');
    return '$hour:${d.minute.toString().padLeft(2, '0')} $period';
  }

  String _duration(DateTime? start, DateTime? end) {
    if (start == null) return '--:--';
    final elapsed = (end ?? DateTime.now()).difference(start);
    final minutes = math.max(0, elapsed.inMinutes);
    return '${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}';
  }

  String _dateLabel(BuildContext context) {
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    final date = riyadh();
    const weekdaysAr = ['الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد'];
    const monthsAr = ['يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو', 'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر'];
    const weekdaysEn = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
    const monthsEn = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
    return ar
        ? '${weekdaysAr[date.weekday - 1]}، ${date.day} ${monthsAr[date.month - 1]}'
        : '${weekdaysEn[date.weekday - 1]}, ${date.day} ${monthsEn[date.month - 1]}';
  }

  Future<bool> _register(String kind, DateTime? start) async {
    if (_busy) return false;
    setState(() => _busy = true);
    try {
      final result = await widget.session.attend(kind);
      if (!mounted) return false;
      final ar = Localizations.localeOf(context).languageCode == 'ar';
      if (result['status'] == 'approved') {
        final now = DateTime.now();
        await showSuccessOverlay(
          context,
          title: ar
              ? (kind == 'in' ? 'تم تسجيل الحضور' : 'تم تسجيل الانصراف')
              : (kind == 'in' ? 'Check-in recorded' : 'Check-out recorded'),
          subtitle: kind == 'in'
              ? _clock(context, now)
              : '${_clock(context, now)} · ${_duration(start, now)}',
        );
        _locate();
        return true;
      }
      notify(
        context,
        result['status'] == 'rejected'
            ? issue(context, Failure(result['reason']))
            : (ar ? 'تم الحفظ وسيُرسل عند عودة الاتصال' : 'Saved, will send when connection returns'),
        error: result['status'] == 'rejected',
      );
      return result['status'] != 'rejected';
    } catch (e) {
      if (mounted) notify(context, issue(context, e));
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.session;
    final sites = s.projects.where((p) => p['active'] != false).toList();
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    final dark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;

    final day = dayKey(riyadh());
    final cached = s.today?['record'] as Json?;
    final record = cached?['work_day'] == day || cached?['out_at'] == null ? cached : null;
    final recordedStart = DateTime.tryParse(record?['in_at'] ?? '');
    final outstanding = s.queue.where((r) {
      final captured = DateTime.tryParse(r['client_at'] ?? '');
      return ['pending', 'review'].contains(r['status']) &&
          captured != null &&
          (dayKey(riyadh(captured)) == day ||
              (recordedStart != null && record?['out_at'] == null && !captured.isBefore(recordedStart)));
    }).toList()
      ..sort((a, b) => DateTime.parse(b['client_at']).compareTo(DateTime.parse(a['client_at'])));
    final pending = outstanding.firstOrNull;
    final localIn = outstanding.where((r) => r['kind'] == 'in').firstOrNull;
    final start = recordedStart ?? DateTime.tryParse(localIn?['client_at'] ?? '');
    final localOut = outstanding
        .where((r) => r['kind'] == 'out' && (start == null || !DateTime.parse(r['client_at']).isBefore(start)))
        .firstOrNull;
    final end = DateTime.tryParse(record?['out_at'] ?? localOut?['client_at'] ?? '');
    final done = end != null || pending?['kind'] == 'out';
    final kind = start != null || pending?['kind'] == 'in' ? 'out' : 'in';
    final canRegister = s.user?['attendance_enabled'] != false ||
        (kind == 'out' && !done && recordedStart != null);

    Json? site;
    double? distance;
    if (_fix != null) {
      for (final candidate in sites) {
        final d = Geolocator.distanceBetween(
          _fix!.latitude,
          _fix!.longitude,
          (candidate['latitude'] as num).toDouble(),
          (candidate['longitude'] as num).toDouble(),
        );
        if (distance == null || d < distance) {
          distance = d;
          site = candidate;
        }
      }
    }
    site ??= sites.firstOrNull;
    final radius = (site?['radius'] as num?)?.toDouble() ?? 0;
    final inside = distance != null && distance <= radius;

    final state = done
        ? _HomeState.completed
        : start != null || pending?['kind'] == 'in'
            ? _HomeState.working
            : inside
                ? _HomeState.beforeCheckIn
                : _HomeState.outsideZone;
    final zoneColor = state == _HomeState.outsideZone ? HomeColors.warning : HomeColors.primaryBright;

    final (chipText, chipBg, chipFg) = switch (state) {
      _HomeState.completed => (
          ar ? 'اكتمل دوام اليوم' : 'Workday completed',
          dark ? colors.primaryContainer : HomeColors.primaryTint,
          dark ? colors.onPrimaryContainer : HomeColors.primary,
        ),
      _HomeState.outsideZone => (
          _locating
              ? (ar ? 'جارٍ تحديد الموقع' : 'Locating…')
              : (ar ? 'أنت خارج نطاق العمل' : 'You are outside the work zone'),
          dark ? const Color(0xff3d1d1c) : const Color(0xfffbe7e6),
          dark ? const Color(0xffffb4ab) : const Color(0xffb3261e),
        ),
      _ => (
          ar ? 'أنت داخل نطاق العمل' : 'You are inside the work zone',
          dark ? const Color(0xff17352a) : const Color(0xffe4f3ec),
          dark ? const Color(0xff7cd6a5) : const Color(0xff196c47),
        ),
    };

    final slideEnabled = canRegister &&
        sites.isNotEmpty &&
        s.today != null &&
        (state == _HomeState.beforeCheckIn || state == _HomeState.working);
    final (slideLabel, trackColor, labelColor, knobColor, lockedCheck) = switch (state) {
      _HomeState.beforeCheckIn => (
          ar ? 'اسحب لتسجيل الحضور' : 'Slide to check in',
          HomeColors.primary,
          Colors.white,
          Colors.white,
          false,
        ),
      _HomeState.working => (
          ar ? 'اسحب لتسجيل الانصراف' : 'Slide to check out',
          HomeColors.navy,
          Colors.white,
          HomeColors.knobBlue,
          false,
        ),
      _HomeState.completed => (
          ar ? 'تم تسجيل الانصراف' : 'Check-out recorded',
          dark ? colors.primaryContainer : HomeColors.primaryTint,
          dark ? colors.onPrimaryContainer : HomeColors.primary,
          Colors.white,
          true,
        ),
      _HomeState.outsideZone => (
          ar ? 'اقترب من موقع العمل' : 'Move closer to the work site',
          dark ? colors.surfaceContainerHighest : HomeColors.disabledBg,
          HomeColors.textMuted,
          Colors.white,
          false,
        ),
    };

    final actions = [
      (ar ? 'جدول الأسبوع' : 'Weekly schedule', 'assets/brand/home-weekly.png', () => weekly(context, sites)),
      (ar ? 'طلب إجازة' : 'Request leave', 'assets/brand/home-leave.png',
          () => showPage(context, 'Request leave', LeaveRequestPage(session: s))),
      (
        ar ? 'ساعات العمل' : 'Working hours',
        'assets/brand/home-hours.png',
        () => showPage(
          context,
          'Working hours',
          RemoteList(
            api: s.api,
            path: 'attendance/history',
            builder: (c, r, _) => Panel(
              children: [
                Text(r['work_day'] ?? '—', textDirection: TextDirection.ltr),
                detail(c, 'Check in', stamp(r['in_at'])),
                detail(c, 'Check out', stamp(r['out_at'])),
                detail(c, 'Net minutes', r['net_minutes']),
              ],
            ),
          ),
        ),
      ),
      (ar ? 'طلبات التصحيح' : 'Corrections', 'assets/brand/home-corrections.png',
          () => showPage(context, 'Corrections', Corrections(session: s))),
    ];

    Widget valueBox(String label, String value) => Expanded(
          child: Container(
            decoration: BoxDecoration(
              color: dark ? colors.surfaceContainerHighest : HomeColors.surfaceGrey,
              borderRadius: BorderRadius.circular(16),
            ),
            padding: const EdgeInsets.all(8),
            child: Column(
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11,
                    color: dark ? colors.onSurfaceVariant : HomeColors.textMuted,
                  ),
                ),
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    value,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: dark ? colors.onSurface : HomeColors.navy,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );

    final screenHeight = MediaQuery.sizeOf(context).height;
    final mapHeight = math.min(500.0, screenHeight * 0.59);

    return Stack(
      children: [
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: mapHeight,
          child: ColoredBox(
            color: HomeColors.mapBg,
            child: ZoneMap(site: site, fix: _fix, homeStyle: true, zoneColor: zoneColor),
          ),
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                math.max(6.0, MediaQuery.paddingOf(context).top - 18),
                20,
                12,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.88),
                        borderRadius: BorderRadius.circular(22),
                      ),
                      child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _dateLabel(context),
                          style: const TextStyle(fontSize: 12, color: HomeColors.dateText),
                        ),
                        Text(
                          s.user?['name'] ?? '',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: HomeColors.navy,
                          ),
                        ),
                      ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Container(
                    height: 44,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(22),
                    ),
                    child: ListenableBuilder(
                      listenable: s.inbox,
                      builder: (context, _) => Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconTheme(
                            data: const IconThemeData(color: HomeColors.navy, size: 20),
                            child: NotificationMenu(session: s),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
          ),
        ),
        Align(
          alignment: Alignment.bottomCenter,
          child: Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: dark ? colors.surface : Colors.white,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
            ),
            padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.paddingOf(context).bottom + 84),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                  decoration: BoxDecoration(color: chipBg, borderRadius: BorderRadius.circular(20)),
                  child: Text(
                    chipText,
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: chipFg),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    valueBox(ar ? 'الحضور' : 'Check in', _clock(context, start)),
                    const SizedBox(width: 8),
                    valueBox(ar ? 'الانصراف' : 'Check out', _clock(context, end)),
                    const SizedBox(width: 8),
                    valueBox(ar ? 'المدة' : 'Duration', _duration(start, end)),
                  ],
                ),
                const SizedBox(height: 12),
                SlideToConfirm(
                  key: ValueKey(state),
                  label: slideLabel,
                  trackColor: trackColor,
                  labelColor: labelColor,
                  knobColor: knobColor,
                  enabled: slideEnabled,
                  lockedCheck: lockedCheck,
                  busy: _busy,
                  onConfirm: () => _register(kind, start),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    for (var i = 0; i < actions.length; i++) ...[
                      if (i > 0) const SizedBox(width: 8),
                      Expanded(
                        child: Material(
                          color: Colors.transparent,
                          borderRadius: BorderRadius.circular(18),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: actions[i].$3,
                            child: Container(
                              height: 108,
                              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                              decoration: BoxDecoration(
                                border: Border.all(
                                  color: dark ? colors.outlineVariant : const Color(0xffd5dff1),
                                  width: 1.4,
                                ),
                                borderRadius: BorderRadius.circular(18),
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Image.asset(actions[i].$2, height: 54, fit: BoxFit.contain),
                                  const SizedBox(height: 6),
                                  Text(
                                    actions[i].$1,
                                    textAlign: TextAlign.center,
                                    maxLines: 2,
                                    style: TextStyle(
                                      fontSize: 12,
                                      height: 1.15,
                                      fontWeight: FontWeight.w600,
                                      color: dark ? colors.onSurface : HomeColors.navy,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                if (s.error != null) ...[
                  const SizedBox(height: 12),
                  Hint(s.error!, retry: s.resume),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}
