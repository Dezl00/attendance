part of 'employee.dart';

const dashboardBlue = Color(0xff0759ea), dashboardBorder = Color(0xffd5dff1);

enum _HomeState { beforeCheckIn, working, completed, outsideZone }

class Home extends StatefulWidget {
  const Home({super.key, required this.session, this.active = true});
  final Session session;
  // False while another tab (or a pushed route) covers Home: the
  // clock ticker and GPS relocation stop instead of running unseen.
  final bool active;
  @override
  State<Home> createState() => _HomeStateState();
}

class _HomeStateState extends State<Home> with WidgetsBindingObserver {
  Position? _fix;
  bool _locating = true;
  bool _busy = false;
  Timer? _ticker;
  StreamSubscription<Position>? _positionSub;
  // Mirrors _fix and the zone colour so the fullscreen map, pushed as
  // a separate route, keeps moving and recolouring with the person.
  final _fixNotifier = ValueNotifier<Position?>(null);
  final _zoneColorNotifier = ValueNotifier<Color>(HomeColors.primaryBright);
  bool _foreground = true;
  // True while the fullscreen map route is open. Pushing that route
  // makes the shell route non-current, so widget.active goes false;
  // without this flag _syncTimers cancelled the GPS stream and the
  // fullscreen pin froze at the opening fix.
  bool _fullscreenMapOpen = false;
  bool get _visible => (widget.active || _fullscreenMapOpen) && _foreground;

  void _setFullscreenMapOpen(bool open) {
    if (_fullscreenMapOpen == open) return;
    _fullscreenMapOpen = open;
    _syncTimers();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _syncTimers();
  }

  @override
  void didUpdateWidget(Home oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) {
      _syncTimers();
      if (_visible &&
          (_fix == null ||
              DateTime.now().difference(_fix!.timestamp) >
                  const Duration(seconds: 60))) {
        _locate();
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (foreground == _foreground) return;
    _foreground = foreground;
    _syncTimers();
    if (_visible) _locate();
  }

  void _syncTimers() {
    _ticker?.cancel();
    _ticker = null;
    if (!_visible) {
      _positionSub?.cancel();
      _positionSub = null;
      return;
    }
    _watchPosition();
    // The clock and duration show minutes, so tick on the minute
    // boundary instead of rebuilding every second.
    final now = DateTime.now();
    _ticker = Timer(Duration(seconds: 61 - now.second), () {
      if (!mounted) return;
      setState(() {});
      _ticker = Timer.periodic(const Duration(minutes: 1), (_) {
        if (mounted) setState(() {});
      });
    });
  }

  // Live fixes while Home is the visible tab in the foreground: the
  // pin, bubble, zone badge and slide update as the person walks
  // (every 5 metres), instead of the old one-shot fix refreshed only
  // every two minutes. Cancelled the moment Home is covered.
  void _watchPosition() {
    if (_positionSub != null) return;
    _positionSub = widget.session.positionStream().listen(
      (fix) {
        if (!mounted || !_visible || fix.isMocked) return;
        setState(() => _applyFix(fix));
      },
      onError: (_) {
        if (mounted) setState(() => _locating = false);
      },
    );
  }

  void _applyFix(Position fix) {
    _fix = fix;
    _locating = false;
    _fixNotifier.value = fix;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker?.cancel();
    _positionSub?.cancel();
    _fixNotifier.dispose();
    _zoneColorNotifier.dispose();
    super.dispose();
  }

  Future<void> _locate() async {
    try {
      final fix = await widget.session.locate();
      if (mounted) setState(() => _applyFix(fix));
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
            : (ar
                  ? 'تم الحفظ وسيُرسل عند عودة الاتصال'
                  : 'Saved, will send when connection returns'),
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
    final record = cached?['work_day'] == day || cached?['out_at'] == null
        ? cached
        : null;
    final recordedStart = DateTime.tryParse(record?['in_at'] ?? '');
    final outstanding =
        s.queue.where((r) {
          final captured = DateTime.tryParse(r['client_at'] ?? '');
          return ['pending', 'review'].contains(r['status']) &&
              captured != null &&
              (dayKey(riyadh(captured)) == day ||
                  (recordedStart != null &&
                      record?['out_at'] == null &&
                      !captured.isBefore(recordedStart)));
        }).toList()..sort(
          (a, b) =>
              DateTime.parse(b['client_at'])
                  .compareTo(DateTime.parse(a['client_at'])),
        );
    final pending = outstanding.firstOrNull;
    final localIn = outstanding.where((r) => r['kind'] == 'in').firstOrNull;
    final start =
        recordedStart ?? DateTime.tryParse(localIn?['client_at'] ?? '');
    final localOut = outstanding
        .where(
          (r) =>
              r['kind'] == 'out' &&
              (start == null ||
                  !DateTime.parse(r['client_at']).isBefore(start)),
        )
        .firstOrNull;
    final end = DateTime.tryParse(
      record?['out_at'] ?? localOut?['client_at'] ?? '',
    );
    final done = end != null || pending?['kind'] == 'out';
    final kind = start != null || pending?['kind'] == 'in' ? 'out' : 'in';
    final canRegister =
        s.user?['attendance_enabled'] != false ||
        (kind == 'out' && !done && recordedStart != null);

    Json? site;
    double? distance;
    if (_fix != null) {
      for (final candidate in sites) {
        // A project without coordinates must never crash Home.
        final lat = candidate['latitude'] as num?;
        final lng = candidate['longitude'] as num?;
        if (lat == null || lng == null) continue;
        final d = Geolocator.distanceBetween(
          _fix!.latitude,
          _fix!.longitude,
          lat.toDouble(),
          lng.toDouble(),
        );
        if (distance == null || d < distance) {
          distance = d;
          site = candidate;
        }
      }
    }
    site ??= sites.firstOrNull;
    // The chip and slide follow the real position, like the server:
    // inside ANY active project, or anywhere only for an employee
    // holding the permission. Working state never masks the zone.
    final zone = decideZone(
      done: done,
      working: start != null || pending?['kind'] == 'in',
      locating: _locating,
      latitude: _fix?.latitude,
      longitude: _fix?.longitude,
      sites: sites,
      role: s.user?['role']?.toString(),
      mobileAttendance: s.user?['mobile_attendance'] == true,
    );
    final state = switch (zone.slide) {
      ZoneSlide.completed => _HomeState.completed,
      ZoneSlide.checkOut => _HomeState.working,
      ZoneSlide.checkIn => _HomeState.beforeCheckIn,
      _ => _HomeState.outsideZone,
    };
    final zoneColor = zone.badge == ZoneBadge.outside ||
            zone.badge == ZoneBadge.locating
        ? const Color(0xffdc2626)
        : HomeColors.primaryBright;
    if (_zoneColorNotifier.value != zoneColor) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _zoneColorNotifier.value = zoneColor;
      });
    }

    final (chipText, chipBg, chipFg) = switch (zone.badge) {
      ZoneBadge.completed => (
        ar ? 'اكتمل دوام اليوم' : 'Workday completed',
        dark ? colors.primaryContainer : HomeColors.primaryTint,
        dark ? colors.onPrimaryContainer : HomeColors.primary,
      ),
      ZoneBadge.outside => (
        ar ? 'أنت خارج نطاق العمل' : 'You are outside the work zone',
        dark ? const Color(0xff3d1d1c) : const Color(0xfffbe7e6),
        dark ? const Color(0xffffb4ab) : const Color(0xffb3261e),
      ),
      ZoneBadge.locating => (
        ar ? 'جارٍ تحديد الموقع' : 'Locating…',
        dark ? const Color(0xff3d1d1c) : const Color(0xfffbe7e6),
        dark ? const Color(0xffffb4ab) : const Color(0xffb3261e),
      ),
      ZoneBadge.anywhere => (
        ar ? 'الحضور متاح من أي مكان' : 'Attendance available anywhere',
        dark ? const Color(0xff17304d) : const Color(0xffe3efff),
        dark ? const Color(0xffa8ceff) : const Color(0xff0759ea),
      ),
      ZoneBadge.inside => (
        ar ? 'أنت داخل نطاق العمل' : 'You are inside the work zone',
        dark ? const Color(0xff17352a) : const Color(0xffe4f3ec),
        dark ? const Color(0xff7cd6a5) : const Color(0xff196c47),
      ),
    };

    // Check-in closes 3 hours after shift start (server enforces the
    // same rule); past that the day is absent and the slide shuts.
    final shiftStartText = s.today?['shift_start']?.toString() ?? '';
    final shiftStartParts = shiftStartText.split(':');
    final nowRiyadh = riyadh();
    final checkinClosed = kind == 'in' &&
        start == null &&
        shiftStartParts.length >= 2 &&
        nowRiyadh.hour * 60 + nowRiyadh.minute >
            (int.tryParse(shiftStartParts[0]) ?? 6) * 60 +
                (int.tryParse(shiftStartParts[1]) ?? 0) +
                180;
    final slideEnabled = canRegister &&
        sites.isNotEmpty &&
        s.today != null &&
        zone.slideEnabled &&
        !checkinClosed;
    final (
      slideLabel,
      trackColor,
      labelColor,
      knobColor,
      lockedCheck,
    ) = switch (zone.slide) {
      ZoneSlide.checkIn => (
        checkinClosed
            ? (ar
                ? 'انتهى وقت تسجيل الحضور'
                : 'Check-in time has ended')
            : (ar ? 'اسحب لتسجيل الحضور' : 'Slide to check in'),
        checkinClosed
            ? (dark
                ? colors.surfaceContainerHighest
                : HomeColors.disabledBg)
            : HomeColors.primary,
        checkinClosed ? HomeColors.textMuted : Colors.white,
        Colors.white,
        false,
      ),
      ZoneSlide.checkOut => (
        ar ? 'اسحب لتسجيل الانصراف' : 'Slide to check out',
        HomeColors.navy,
        Colors.white,
        HomeColors.knobBlue,
        false,
      ),
      ZoneSlide.completed => (
        ar ? 'تم تسجيل الانصراف' : 'Check-out recorded',
        dark ? colors.primaryContainer : HomeColors.primaryTint,
        dark ? colors.onPrimaryContainer : HomeColors.primary,
        Colors.white,
        true,
      ),
      ZoneSlide.moveCloserToCheckIn => (
        ar
            ? 'اقترب من موقع العمل لتسجيل الحضور'
            : 'Move closer to the work site to check in',
        dark ? colors.surfaceContainerHighest : HomeColors.disabledBg,
        HomeColors.textMuted,
        Colors.white,
        false,
      ),
      ZoneSlide.moveCloserToCheckOut => (
        ar
            ? 'اقترب من موقع العمل لتسجيل الانصراف'
            : 'Move closer to the work site to check out',
        dark ? colors.surfaceContainerHighest : HomeColors.disabledBg,
        HomeColors.textMuted,
        Colors.white,
        false,
      ),
    };

    final actions = [
      (
        ar ? 'جدول الأسبوع' : 'Weekly schedule',
        weeklyIcon,
        () => weekly(context, sites),
      ),
      (
        ar ? 'طلب إجازة' : 'Request leave',
        leaveIcon,
        () => showPage(context, 'Request leave', LeaveRequestPage(session: s)),
      ),
      (
        ar ? 'ساعات العمل' : 'Working hours',
        hoursIcon,
        () => showPage(
          context,
          'Working hours',
          RemoteList(
            api: s.api,
            path: 'attendance/history',
            listPadding: const EdgeInsets.all(16),
            builder: (c, r, _) => _WorkingHoursCard(row: r),
          ),
        ),
      ),
      (
        ar ? 'طلبات التصحيح' : 'Corrections',
        correctionsIcon,
        () => showPage(context, 'Corrections', Corrections(session: s)),
      ),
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
    final mapHeight = math.min(760.0, screenHeight * 0.86);

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          // Slide under the header so its rounded corners show map, not gap.
          top: -36,
          left: 0,
          right: 0,
          height: mapHeight + 36,
          child: ColoredBox(
            color: HomeColors.mapBg,
            child: ZoneMap(
              site: site,
              // Admins with attendance tracking see every active
              // site at once; everyone else keeps the nearest site.
              sites: s.admin &&
                      s.user?['attendance_enabled'] == true
                  ? sites
                  : null,
              fix: _fix,
              fixListenable: _fixNotifier,
              zoneColorListenable: _zoneColorNotifier,
              homeStyle: true,
              zoneColor: zoneColor,
              personName: widget.session.user?['name']?.toString(),
              expandable: true,
              onFullscreenChanged: _setFullscreenMapOpen,
            ),
          ),
        ),
        Align(
          alignment: Alignment.bottomCenter,
          child: Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: dark ? colors.surface : Colors.white,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(32),
              ),
            ),
            padding: EdgeInsets.fromLTRB(
              16,
              16,
              16,
              MediaQuery.paddingOf(context).bottom + 40,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: chipBg,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    chipText,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: chipFg,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    valueBox(
                      ar ? 'الحضور' : 'Check in',
                      _clock(context, start),
                    ),
                    const SizedBox(width: 8),
                    valueBox(
                      ar ? 'الانصراف' : 'Check out',
                      _clock(context, end),
                    ),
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
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                border: Border.all(
                                  color: dark
                                      ? colors.outlineVariant
                                      : const Color(0xffd5dff1),
                                  width: 1.4,
                                ),
                                borderRadius: BorderRadius.circular(18),
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Image.memory(
                                    actions[i].$2,
                                    height: 54,
                                    fit: BoxFit.contain,
                                  ),
                                  const SizedBox(height: 6),
                                  SizedBox(
                                    // English labels reserve two lines on every
                                    // tile so all four stay visually balanced.
                                    height: ar ? null : 28,
                                    child: Text(
                                      actions[i].$1,
                                      textAlign: TextAlign.center,
                                      maxLines: 2,
                                      style: TextStyle(
                                        fontSize: 12,
                                        height: 1.15,
                                        fontWeight: FontWeight.w600,
                                        color: dark
                                            ? colors.onSurface
                                            : HomeColors.navy,
                                      ),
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
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Working-hours card from the attached Hours design: weekday beside
/// the date, soft-blue net-minutes badge, check-in/out cells.
class _WorkingHoursCard extends StatelessWidget {
  const _WorkingHoursCard({required this.row});
  final Json row;

  String _time(BuildContext context, dynamic value) {
    if (value == null) return '—';
    final parsed = DateTime.tryParse(value.toString());
    if (parsed == null) return latinDigits(value.toString());
    final d = riyadh(parsed), hour = d.hour % 12 == 0 ? 12 : d.hour % 12;
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    return latinDigits(
      '$hour:${d.minute.toString().padLeft(2, '0')} ${ar ? (d.hour < 12 ? 'ص' : 'م') : (d.hour < 12 ? 'AM' : 'PM')}',
    );
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    final day = DateTime.tryParse(row['work_day']?.toString() ?? '');
    final weekdays = ar
        ? [
            'الاثنين',
            'الثلاثاء',
            'الأربعاء',
            'الخميس',
            'الجمعة',
            'السبت',
            'الأحد',
          ]
        : [
            'Monday',
            'Tuesday',
            'Wednesday',
            'Thursday',
            'Friday',
            'Saturday',
            'Sunday',
          ];
    Widget cell(String label, dynamic value) => Expanded(
      child: Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: designCell(context),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: [
            Text(
              t(context, label),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: designMuted(context)),
            ),
            Text(
              _time(context, value),
              textDirection: TextDirection.ltr,
              style: const TextStyle(fontSize: 15),
            ),
          ],
        ),
      ),
    );
    return DesignCard(
      children: [
        Row(
          children: [
            Expanded(
              child: Row(
                children: [
                  if (day != null) ...[
                    Flexible(
                      child: Text(
                        weekdays[day.weekday - 1],
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 14),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Text(
                    latinDigits(row['work_day']?.toString() ?? '—'),
                    textDirection: TextDirection.ltr,
                    style: TextStyle(
                      fontSize: 14,
                      color: dark
                          ? const Color(0xffc3cad4)
                          : const Color(0xff475467),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              decoration: BoxDecoration(
                color: dark ? const Color(0xff102a56) : designBlueSoft,
                borderRadius: BorderRadius.circular(99),
              ),
              child: Text(
                '${t(context, 'Net')} ${latinDigits('${row['net_minutes'] ?? 0}')} ${t(context, 'minutes')}',
                maxLines: 1,
                style: TextStyle(
                  fontSize: 12,
                  color: dark ? const Color(0xff84adff) : designBlueDeep,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            cell('Check in', row['in_at']),
            const SizedBox(width: 8),
            cell('Check out', row['out_at']),
          ],
        ),
      ],
    );
  }
}
