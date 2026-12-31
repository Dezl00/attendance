import 'ui/vehicles.dart';
import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:native_glass_navbar/native_glass_navbar.dart';
import 'brand_splash.dart';
import 'ramadan.dart';
import 'data/api.dart';
import 'data/app_version.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'data/local_store.dart';
import 'data/session.dart';
import 'data/push_notifications.dart';
import 'i18n.dart';
import 'ui/common.dart';
import 'ui/interactive_page_route.dart' show InteractivePageMotion;
import 'ui/theme_reveal.dart';
import 'ui/employee.dart';
import 'ui/reports.dart';
import 'ui/account.dart';
import 'ui/admin.dart';
import 'ui/leave_notifications.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Bound the decoded-image cache (map tiles, announcement images)
  // instead of Flutter's 100 MB default.
  PaintingBinding.instance.imageCache.maximumSizeBytes = 32 << 20;
  PaintingBinding.instance.imageCache.maximumSize = 200;
  // Decide the splash before the first frame: Ramadan replaces the
  // brand splash outright, it never plays in front of it.
  final ramadanSplash = await RamadanSync.cachedSplash();
  runApp(Startup(ramadanSplash: ramadanSplash));
}

class Startup extends StatefulWidget {
  const Startup({super.key, required this.ramadanSplash});
  final bool ramadanSplash;
  @override
  State<Startup> createState() => _StartupState();
}

class _StartupState extends State<Startup> {
  Session? session;
  Object? error;
  bool ramadanSplashFinished = false;
  @override
  void initState() {
    super.initState();
    initialize();
  }

  Future<void> initialize() async {
    RamadanSync.instance.start();
    try {
      final local = await LocalStore.open();
      final value = Session(Api(apiOrigin), local);
      if (!mounted) return;
      await value.initialize();
      if (!mounted) {
        value.dispose();
        return;
      }
      setState(() {
        session = value;
        error = null;
      });
    } catch (e) {
      if (mounted) setState(() => error = e);
    }
  }

  @override
  void dispose() {
    session?.dispose();
    super.dispose();
  }

  void _splashFinished() {
    final value = session;
    // Notification permission is asked in context: only for a
    // signed-in user, never on the sign-in screen at first run.
    if (value != null && value.user != null) {
      unawaited(value.pushNotifications.requestFirstRunPermissions());
    }
  }

  @override
  Widget build(BuildContext context) {
    final ready = session != null || error != null;
    final child = session != null
        ? AttendanceApp(session: session!)
        : MaterialApp(
            debugShowCheckedModeBanner: false,
            locale: const Locale('ar'),
            supportedLocales: const [Locale('ar'), Locale('en')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: Scaffold(
              body: Center(
                child: error == null
                    ? const SizedBox()
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text(
                            'تعذر فتح التخزين المحلي / Local storage unavailable',
                          ),
                          TextButton(
                            onPressed: initialize,
                            child: const Text('إعادة المحاولة / Retry'),
                          ),
                        ],
                      ),
              ),
            ),
          );
    // Exactly one splash: Ramadan when enabled, brand otherwise.
    // Finishing Ramadan goes straight to the app — the brand splash
    // must not mount afterwards and replay its own intro.
    if (widget.ramadanSplash) {
      if (ramadanSplashFinished) return child;
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        home: RamadanSplashScreen(
          ready: ready,
          onFinished: () {
            if (!mounted) return;
            setState(() => ramadanSplashFinished = true);
            _splashFinished();
          },
        ),
      );
    }
    return BrandSplash(
      ready: ready,
      onFinished: _splashFinished,
      child: child,
    );
  }
}

ThemeData appTheme(bool dark, String locale) {
  final surface = dark ? const Color(0xff080808) : Colors.white;
  final border = dark ? const Color(0xff292929) : const Color(0xffe7eaee);
  final accents = ColorScheme.fromSeed(seedColor: const Color(0xff0759ea));
  final colors =
      ColorScheme.fromSeed(
        seedColor: const Color(0xff0759ea),
        brightness: dark ? Brightness.dark : Brightness.light,
      ).copyWith(
        primary: const Color(0xff0759ea),
        onPrimary: Colors.white,
        primaryContainer: dark
            ? const Color(0xff1b2b40)
            : accents.primaryContainer,
        onPrimaryContainer: dark
            ? const Color(0xffb5d6ff)
            : accents.onPrimaryContainer,
        secondary: accents.secondary,
        onSecondary: accents.onSecondary,
        secondaryContainer: accents.secondaryContainer,
        onSecondaryContainer: accents.onSecondaryContainer,
        tertiary: accents.tertiary,
        onTertiary: accents.onTertiary,
        tertiaryContainer: accents.tertiaryContainer,
        onTertiaryContainer: accents.onTertiaryContainer,
        surface: surface,
        surfaceContainer: surface,
        surfaceContainerHigh: surface,
        surfaceContainerHighest: dark
            ? const Color(0xff202020)
            : const Color(0xfff1f3f6),
        onError: Colors.white,
        errorContainer: dark ? const Color(0xff382328) : accents.errorContainer,
        onErrorContainer: dark
            ? const Color(0xffffb8bb)
            : accents.onErrorContainer,
        error: const Color(0xffb52c2c),
      );
  return ThemeData(
    useMaterial3: true,
    colorScheme: colors,
    // Beyond Track page motion for every route, including the home
    // route underneath: without this the home page keeps the default
    // direction-aware transition and moves against the pushed page,
    // exposing a black strip between them.
    pageTransitionsTheme: PageTransitionsTheme(
      builders: {
        ...const PageTransitionsTheme().builders,
        TargetPlatform.android: const InteractivePageMotion(),
        TargetPlatform.iOS: const InteractivePageMotion(),
      },
    ),
    switchTheme: SwitchThemeData(
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? const Color(0xff34c759)
            : null,
      ),
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? Colors.white : null,
      ),
    ),
    fontFamily: locale == 'ar' ? 'IBM Plex Sans Arabic' : 'IBM Plex Sans',
    scaffoldBackgroundColor: dark ? Colors.black : Colors.white,
    dividerColor: border,
    appBarTheme: AppBarTheme(
      backgroundColor: surface,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: surface,
      elevation: 0,
      indicatorColor: const Color(0xffedf5fe),
      height: 72,
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: surface,
      indicatorColor: const Color(0xffedf5fe),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: surface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: border),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: surface,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(9),
        borderSide: BorderSide(color: border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(9),
        borderSide: BorderSide(color: border),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 48),
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(minimumSize: const Size(48, 44)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: surface,
      elevation: 0,
      modalElevation: 0,
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: border),
      ),
    ),
  );
}

class AttendanceApp extends StatelessWidget {
  const AttendanceApp({super.key, required this.session});
  final Session session;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: session,
    builder: (_, __) => MaterialApp(
      key: ValueKey(session.owner),
      debugShowCheckedModeBanner: false,
      title: 'Beyond Attendance',
      locale: Locale(session.locale),
      scaffoldMessengerKey: pushMessengerKey,
      navigatorObservers: [GlassScope.observer],
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: appTheme(false, session.locale),
      darkTheme: appTheme(true, session.locale),
      themeMode: session.theme,
      themeAnimationDuration: Duration.zero,
      builder: (context, child) {
        // One writer for the vehicles language flag, before any
        // child builds, so async callbacks never read a stale value.
        setVehiclesArabic(session.locale == 'ar');
        final media = MediaQuery.of(context);
        // Clamp extreme accessibility font scaling so fixed rows
        // (chips, plate boxes, buttons) do not clip; 1.3 still
        // honours large-text users. Wide screens (iPad/landscape)
        // get a centered readable column instead of stretched rows.
        final scaler = media.textScaler.clamp(
            minScaleFactor: 0.85, maxScaleFactor: 1.3);
        Widget content = GlassScope(child: child!);
        if (media.size.width > 720 && !session.admin) {
          content = Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: content,
            ),
          );
        }
        return MediaQuery(
          data: media.copyWith(textScaler: scaler),
          child: AdminLayout(
        enabled: session.admin,
        child: ThemeReveal(
          child: Stack(
            children: [
              content,
              _ForceUpdateGate(session: session),
              // Keyboard action bar: a Done button riding directly
              // above the keyboard so it can always be dismissed.
              if (media.viewInsets.bottom > 0)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: media.viewInsets.bottom,
                  child: Material(
                    color: Theme.of(context).colorScheme.surface,
                    child: Container(
                      height: 44,
                      decoration: BoxDecoration(
                        border: Border(
                          top: BorderSide(
                            color: Theme.of(context).dividerColor,
                          ),
                        ),
                      ),
                      padding:
                          const EdgeInsets.symmetric(horizontal: 8),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          TextButton(
                            onPressed: () =>
                                FocusManager.instance.primaryFocus
                                    ?.unfocus(),
                            child: Text(
                              session.locale == 'ar' ? 'تم' : 'Done',
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              if (!session.online)
                Positioned(
                  top: 8,
                  left: 16,
                  right: 16,
                  child: SafeArea(
                    child: Center(
                        child: Material(
                          color: Theme.of(context).brightness == Brightness.dark
                                ? const Color(0xe64a1f1f)
                                : const Color(0xe6ffe3e3),
                          borderRadius: BorderRadius.circular(18),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.wifi_off_rounded,
                                  size: 17,
                                  color: Color(0xffad3030),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  t(context, 'Offline'),
                                  style: const TextStyle(
                                    color: Color(0xffad3030),
                                    fontSize: 12,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                // Manual refresh while offline: retries
                                // the connection and syncs pending events.
                                InkWell(
                                  onTap: () => session.resume(),
                                  borderRadius: BorderRadius.circular(999),
                                  child: Container(
                                    width: 24,
                                    height: 24,
                                    decoration: const BoxDecoration(
                                      color: Colors.white,
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(
                                      Icons.refresh_rounded,
                                      size: 16,
                                      color: Color(0xffad3030),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ),
            ],
          ),
        ),
          ),
        );
      },
      home: session.user == null
          ? Login(session: session)
          : session.mustChange
          ? PasswordPage(session: session, requiredChange: true)
          : AppShell(key: ValueKey(session.owner), session: session),
    ),
  );
}


class _ForceUpdateGate extends StatefulWidget {
  const _ForceUpdateGate({required this.session});
  final Session session;
  @override
  State<_ForceUpdateGate> createState() => _ForceUpdateGateState();
}

class _ForceUpdateGateState extends State<_ForceUpdateGate>
    with WidgetsBindingObserver {
  // The last minimum the server told us is remembered on device, so a
  // known forced update still blocks offline. A failed check never
  // fails open for good: it retries every minute and on every resume
  // until the server answers, then rechecks every 6 hours.
  static const _cacheKey = 'beyond:min-ios-build';
  final _storage = const FlutterSecureStorage();
  bool _blocked = false;
  String? storeUrl;
  Timer? _retry;
  DateTime? _lastCheck;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _restore();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _retry?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  Future<void> _restore() async {
    try {
      final cached = await _storage.read(key: _cacheKey);
      if (cached != null) {
        final parts = cached.split('|');
        _apply(int.tryParse(parts.first) ?? 0,
            parts.length > 1 ? parts.sublist(1).join('|') : '');
      }
    } catch (_) {}
    _check();
  }

  void _apply(int min, String url) {
    if (!mounted) return;
    final validUrl = url.startsWith('https://') ? url : null;
    setState(() {
      _blocked = min > appBuild;
      storeUrl = validUrl;
    });
  }

  Future<void> _check() async {
    final now = DateTime.now();
    if (_lastCheck != null && now.difference(_lastCheck!).inSeconds < 30) {
      return;
    }
    _lastCheck = now;
    _retry?.cancel();
    try {
      final data =
          await widget.session.api.uncachedJson('app/version') as Json;
      final min = (data['min_ios_build'] as num?)?.toInt() ?? 0;
      final url = '${data['ios_store_url'] ?? ''}';
      _apply(min, url);
      try {
        await _storage.write(key: _cacheKey, value: '$min|$url');
      } catch (_) {}
      _retry = Timer(const Duration(hours: 6), _check);
    } catch (_) {
      // Offline or server error: keep the last known answer (blocked
      // stays blocked) and keep retrying instead of opening forever.
      _retry = Timer(const Duration(minutes: 1), _check);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_blocked) return const SizedBox.shrink();
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    return Positioned.fill(
      child: PopScope(
        canPop: false,
        child: Material(
          color: Theme.of(context).colorScheme.surface,
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Icon(Icons.system_update_rounded, size: 72, color: Color(0xff0759ea)),
                  const SizedBox(height: 28),
                  Text(ar ? 'يتوفر إصدار جديد' : 'A new version is available',
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 14),
                  Text(
                    ar
                        ? 'أضفنا تحسينات مهمة إلى بيوند اتندانس لتجربة أفضل. يرجى التحديث إلى أحدث إصدار لمواصلة الاستخدام.'
                        : 'We added important improvements to Beyond Attendance. Please update to the latest version to continue.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 16, height: 1.6),
                  ),
                  if (storeUrl != null) ...[
                    const SizedBox(height: 36),
                    FilledButton(
                      onPressed: () => const MethodChannel('beyond/open_url')
                          .invokeMethod('open', {'url': storeUrl}),
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.black,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        minimumSize: const Size(0, 58),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
                      ),
                      child: Text(ar ? 'تنزيل من App Store' : 'Download from App Store',
                          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.session});
  final Session session;
  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  final pager = PageController();
  int selected = 0;

  @override
  void initState() {
    super.initState();
    widget.session.pushNotifications.opened.addListener(_openPush);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _openPush();
      _showQuickLoginPrompt();
    });
  }

  void _openPush() {
    final source = widget.session.pushNotifications.opened;
    final row = source.value;
    if (!mounted || row == null || row['recipient'] != widget.session.owner)
      return;
    source.value = null;
    Navigator.of(context).popUntil((route) => route.isFirst);
    openNotification(context, widget.session, row);
  }

  @override
  void dispose() {
    pager.dispose();
    widget.session.pushNotifications.opened.removeListener(_openPush);
    super.dispose();
  }

  Future<void> _showQuickLoginPrompt() async {
    if (!mounted || !widget.session.quickPromptPending) return;
    widget.session.quickPromptPending = false;
    await showModalBottomSheet<void>(
      context: context,
      constraints: BoxConstraints.tightFor(
        width: MediaQuery.sizeOf(context).width,
      ),
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.access_time_rounded,
                size: 44,
                color: Color(0xff102b55),
              ),
              const SizedBox(height: 12),
              Text(
                t(sheetContext, 'Enable quick sign-in'),
                style: Theme.of(sheetContext).textTheme.titleLarge,
              ),
              const SizedBox(height: 6),
              Text(
                t(sheetContext, 'Use device security to sign in'),
                textAlign: TextAlign.center,
                style: Theme.of(sheetContext).textTheme.bodyMedium,
              ),
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: () {
                  Navigator.pop(sheetContext);
                  _enableQuickLogin();
                },
                icon: const Icon(Icons.fingerprint),
                label: Text(t(sheetContext, 'Enable quick sign-in')),
              ),
              TextButton(
                onPressed: () => Navigator.pop(sheetContext),
                style: TextButton.styleFrom(
                  minimumSize: const Size(48, 36),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  visualDensity: VisualDensity.compact,
                ),
                child: Text(
                  t(sheetContext, 'Activate later'),
                  style: Theme.of(sheetContext).textTheme.bodySmall,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _enableQuickLogin() async {
    try {
      await widget.session.setQuickLogin();
    } catch (e) {
      if (mounted) notify(context, issue(context, e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.session;
    final isShellRouteCurrent = ModalRoute.of(context)?.isCurrent ?? true;
    final titles = s.admin
        ? [
            'Attendance',
            'Administration',
            'Employees',
            'More',
            'Account',
          ]
        : ['Attendance', 'History', 'Reports', 'Account'];
    final pages = <Widget>[
      if (s.admin) ...[
        Home(session: s, active: selected == 0 && isShellRouteCurrent),
        Admin(session: s),
        Directory(session: s),
        AdminMore(session: s),
      ],
      if (!s.admin) Home(session: s, active: selected == 0 && isShellRouteCurrent),
      if (!s.admin) History(session: s),
      if (!s.admin) Reports(session: s),
      Account(session: s),
    ];
    final cars = s.user?['has_vehicles'] == true;
    if (!s.admin && cars) {
      titles.insert(3, 'Vehicles');
      pages.insert(3, Vehicles(key: ValueKey(s.owner), session: s));
    }
    final accountIndex = s.admin ? 4 : (cars ? 4 : 3);
    if (selected >= pages.length) {
      selected = 0;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && pager.hasClients) pager.jumpToPage(0);
      });
    }

    void changed(int index) {
      if (selected == index) return;
      setState(() {
        selected = index;
      });
    }

    void select(int index) {
      if (!pager.hasClients || index == selected) return;
      setState(() => selected = index);
      pager.jumpToPage(index);
    }

    final ar = Localizations.localeOf(context).languageCode == 'ar';
    final notifications = IconTheme(
      data: const IconThemeData(color: Colors.white),
      child: NotificationMenu(session: s),
    );
    final accountPage = selected == accountIndex;
    final mainHeader = selected == 0 && !accountPage;
    final compactHeader =
        selected != 0 && !mainHeader && !accountPage && pages[selected] is! OwnPageHeader;
    final lightStatusBar = Theme.of(context).brightness == Brightness.dark;
    final navSelectedColor = dashboardBlue;
    final glassTabs = [
      for (final title in titles)
        NativeGlassNavBarItem(
          label: t(context, title),
          symbol: switch (title) {
            'Attendance' => 'clock',
            'Administration' => 'gearshape',
            'Employees' => 'person.3',
            'Vehicles' || 'السيارات' => 'car',
            'More' => 'ellipsis.circle',
            'Account' => 'person.crop.circle',
            'History' => 'arrow.counterclockwise.circle',
            'Reports' => 'doc.text',
            _ => 'square.grid.2x2',
          },
          selectedSymbol: switch (title) {
            'Attendance' => 'clock.fill',
            'Administration' => 'gearshape.fill',
            'Employees' => 'person.3.fill',
            'Vehicles' || 'السيارات' => 'car.fill',
            'More' => 'ellipsis.circle.fill',
            'Account' => 'person.crop.circle.fill',
            'History' => 'arrow.counterclockwise.circle.fill',
            'Reports' => 'doc.text.fill',
            _ => 'square.grid.2x2.fill',
          },
        ),
    ];
    const fallbackIcons = {
      'Attendance': (Icons.watch_later_outlined, Icons.watch_later),
      'Administration': (Icons.admin_panel_settings_outlined, Icons.admin_panel_settings),
      'Employees': (Icons.group_outlined, Icons.group),
      'More': (Icons.pending_outlined, Icons.pending),
      'Account': (Icons.person_outline, Icons.person),
      'History': (Icons.restore_page_outlined, Icons.restore_page),
      'Reports': (Icons.description_outlined, Icons.description),
      'Vehicles': (Icons.directions_car_outlined, Icons.directions_car),
    };
    // Same height as the native bar (49 + safe area) on a native
    // system-material surface; no Flutter-drawn blur.
    final fallbackBar = SizedBox(
      height: 49 + MediaQuery.paddingOf(context).bottom,
      child: GlassSurface(
        cornerRadius: 40,
        child: SafeArea(
          top: false,
          child: NavigationBar(
            height: 49,
            backgroundColor: Colors.transparent,
            surfaceTintColor: Colors.transparent,
            elevation: 0,
            selectedIndex: selected,
            onDestinationSelected: select,
            destinations: [
              for (final title in titles)
                NavigationDestination(
                  icon: Icon(fallbackIcons[title]!.$1),
                  selectedIcon: Icon(fallbackIcons[title]!.$2),
                  label: t(context, title),
                ),
            ],
          ),
        ),
      ),
    );
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value:
          (accountPage && !lightStatusBar
                  ? SystemUiOverlayStyle.dark
                  : SystemUiOverlayStyle.light)
              .copyWith(statusBarColor: Colors.transparent),
      child: Scaffold(
        extendBody: true,
        body: Stack(
          children: [
            Column(
              children: [
            if (mainHeader)
              SizedBox(height: MediaQuery.paddingOf(context).top + 38),
            if (compactHeader)
              SizedBox(
                height: 64 + MediaQuery.paddingOf(context).top,
                child: pageHeader(
                  context,
                  titles[selected],
                  actions: [
                    if (s.admin && titles[selected] == 'Administration')
                      Padding(
                        padding: const EdgeInsetsDirectional.only(end: 16),
                        child: Center(
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth:
                                  MediaQuery.sizeOf(context).width * 0.52,
                            ),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                latinDigits(
                                  MaterialLocalizations.of(
                                    context,
                                  ).formatFullDate(riyadh()),
                                ),
                                maxLines: 1,
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize:
                                      MediaQuery.sizeOf(context).width < 340
                                      ? 12
                                      : 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (!s.admin && selected != 2 && titles[selected] != 'السيارات' && titles[selected] != 'Vehicles')
                      HeaderAddButton(
                        label: 'Request correction',
                        onPressed: () => showFormDialog(
                          context,
                          'Request correction',
                          CorrectionForm(session: s, day: dayKey(riyadh())),
                        ),
                      ),
                  ],
                ),
              ),
            Expanded(
              child: SafeArea(
                top: accountPage,
                // The scroll views consume the bar inset after their last item.
                bottom: false,
                child: PageView.builder(
                  controller: pager,
                  physics: const NeverScrollableScrollPhysics(),
                  onPageChanged: changed,
                  itemCount: pages.length,
                  itemBuilder: (context, i) => _RetainedTab(
                    key: ValueKey(titles[i]),
                    child: TickerMode(
                      enabled: i == selected && isShellRouteCurrent,
                      child: pages[i],
                    ),
                  ),
                ),
              ),
            ),
              ],
            ),
            if (mainHeader)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: Container(
                width: double.infinity,
                decoration: const BoxDecoration(
                  color: dashboardBlue,
                  borderRadius: BorderRadius.vertical(
                    bottom: Radius.circular(34),
                  ),
                ),
                child: SafeArea(
                  bottom: false,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 540),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        child: Row(
                          children: [
                            IconButton.filled(
                              onPressed: () => select(accountIndex),
                              tooltip: t(context, 'Account'),
                              style: IconButton.styleFrom(
                                backgroundColor: const Color(0xffedf3ff),
                                foregroundColor: dashboardBlue,
                                fixedSize: const Size.square(44),
                              ),
                              icon: const Icon(Icons.person_outline, size: 30),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _headerDate(ar),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w300,
                                    ),
                                  ),
                                  Text(
                                    s.user?['name'] ?? '',
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w400,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            notifications,
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              ),
          ],
        ),
        bottomNavigationBar: Center(
          heightFactor: 1,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: NativeGlassNavBar(
                tabs: glassTabs,
                currentIndex: selected,
                onTap: select,
                tintColor: navSelectedColor,
                fallback: fallbackBar,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class Login extends StatefulWidget {
  const Login({super.key, required this.session});
  final Session session;
  @override
  State<Login> createState() => _LoginState();
}

class _LoginState extends State<Login> {
  final form = GlobalKey<FormState>(),
      phone = TextEditingController(),
      password = TextEditingController();
  bool visible = false, quickBusy = false;
  @override
  void dispose() {
    phone.dispose();
    password.dispose();
    super.dispose();
  }

  Widget _languageControl() => IconButton(
    tooltip: widget.session.locale == 'ar' ? 'English' : 'العربية',
    onPressed: () => widget.session.loginPreferences(
      language: widget.session.locale == 'ar' ? 'en' : 'ar',
    ),
    icon: const Icon(Icons.language),
  );
  Widget _themeControl(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return IconButton(
      tooltip: t(context, dark ? 'Light' : 'Dark'),
      onPressed: () {
        ThemeReveal.start(context);
        widget.session.loginPreferences(
          appearance: dark ? ThemeMode.light : ThemeMode.dark,
        );
      },
      icon: Icon(dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: _languageControl(),
      actions: [_themeControl(context)],
    ),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 28),
            child: AutofillGroup(
              child: Form(
                key: form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Center(child: BeyondLogo(width: 112)),
                    const SizedBox(height: 32),
                    Text(
                      t(context, 'Sign in'),
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: phone,
                      keyboardType: TextInputType.phone,
                      textDirection: TextDirection.ltr,
                      autofillHints: const [AutofillHints.telephoneNumber],
                      decoration: InputDecoration(
                        labelText: t(context, 'Mobile number'),
                      ),
                      validator: (v) => v == null || v.trim().isEmpty
                          ? t(context, 'Required')
                          : null,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: password,
                      obscureText: !visible,
                      autofillHints: const [AutofillHints.password],
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: InputDecoration(
                        labelText: t(context, 'Password'),
                        suffixIcon: IconButton(
                          tooltip: t(context, 'Password'),
                          onPressed: () => setState(() => visible = !visible),
                          icon: Icon(
                            visible
                                ? Icons.visibility_off_outlined
                                : Icons.visibility_outlined,
                          ),
                        ),
                      ),
                      validator: (v) => v == null || v.isEmpty
                          ? t(context, 'Required')
                          : null,
                    ),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton(
                        onPressed: () => showModalBottomSheet<void>(
                          context: context,
                          isScrollControlled: true,
                          showDragHandle: true,
                          builder: (_) => _ForgotPasswordSheet(
                            session: widget.session,
                            initialPhone: phone.text,
                          ),
                        ),
                        child: Text(t(context, 'Forgot password?')),
                      ),
                    ),
                    const SizedBox(height: 12),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final side = (constraints.maxWidth * .15)
                            .clamp(44.0, 72.0)
                            .toDouble();
                        return SizedBox(
                          height: side,
                          child: Row(
                            children: [
                              Expanded(
                                child: SizedBox.expand(
                                  child: Submit(
                                    label: 'Sign in',
                                    radius: BorderRadius.circular(9),
                                    action: () async {
                                      if (form.currentState!.validate())
                                        await widget.session.login(
                                          phone.text,
                                          password.text,
                                        );
                                    },
                                  ),
                                ),
                              ),
                              const SizedBox(width: 9),
                              SizedBox.square(
                                dimension: side,
                                child: Tooltip(
                                  message: t(context, 'Quick sign-in'),
                                  child: FilledButton(
                                    onPressed:
                                        widget.session.quickEnabled &&
                                            widget.session.quickAvailable &&
                                            !quickBusy
                                        ? () async {
                                            setState(() => quickBusy = true);
                                            try {
                                              await widget.session.quickLogin();
                                            } catch (e) {
                                              if (context.mounted)
                                                notify(
                                                  context,
                                                  issue(context, e),
                                                );
                                            } finally {
                                              if (mounted)
                                                setState(
                                                  () => quickBusy = false,
                                                );
                                            }
                                          }
                                        : null,
                                    style: FilledButton.styleFrom(
                                      minimumSize: Size.zero,
                                      padding: EdgeInsets.zero,
                                      backgroundColor: const Color(0xff102b55),
                                      foregroundColor: Colors.white,
                                      disabledBackgroundColor: const Color(
                                        0xff102b55,
                                      ).withValues(alpha: .38),
                                      disabledForegroundColor: Colors.white
                                          .withValues(alpha: .68),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(9),
                                      ),
                                    ),
                                    child: quickBusy
                                        ? const SizedBox.square(
                                            dimension: 19,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              color: Colors.white,
                                            ),
                                          )
                                        : const Icon(
                                            Icons.fingerprint,
                                            size: 22,
                                          ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                    if (widget.session.error != null)
                      Hint(widget.session.error!),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _ForgotPasswordSheet extends StatefulWidget {
  const _ForgotPasswordSheet({required this.session, required this.initialPhone});
  final Session session;
  final String initialPhone;
  @override
  State<_ForgotPasswordSheet> createState() => _ForgotPasswordSheetState();
}

class _ForgotPasswordSheetState extends State<_ForgotPasswordSheet> {
  late final phone = TextEditingController(
    text: widget.initialPhone
        .replaceAll(RegExp(r'\D'), '')
        .replaceFirst(RegExp(r'^(966|0)'), ''),
  );
  final codeBoxes = List.generate(6, (_) => TextEditingController());
  final codeFocus = List.generate(6, (_) => FocusNode());
  final password = TextEditingController();
  final confirm = TextEditingController();
  // Three fully separate steps: 0 phone, 1 code only, 2 new password only.
  int step = 0;
  String? resetToken;
  final codePrev = List.filled(6, '');
  int resendIn = 0;
  bool busy = false;
  bool visible = false;
  Timer? timer;

  @override
  void dispose() {
    timer?.cancel();
    phone.dispose();
    for (final c in codeBoxes) {
      c.dispose();
    }
    for (final f in codeFocus) {
      f.dispose();
    }
    password.dispose();
    confirm.dispose();
    super.dispose();
  }

  void _countdown() {
    timer?.cancel();
    setState(() => resendIn = 60);
    timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted || resendIn <= 1) {
        t.cancel();
        if (mounted) setState(() => resendIn = 0);
      } else {
        setState(() => resendIn--);
      }
    });
  }

  Future<void> _run(Future<void> Function() action) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await action();
    } catch (e) {
      if (mounted) notify(context, issue(context, e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String get _canonicalPhone {
    var digits = phone.text.replaceAll(RegExp(r'\D'), '');
    if (digits.startsWith('00966')) digits = digits.substring(5);
    if (digits.startsWith('966') && digits.length > 9) digits = digits.substring(3);
    if (digits.startsWith('0')) digits = digits.substring(1);
    return '+966$digits';
  }

  Future<void> _request() => _run(() async {
        if (phone.text.replaceAll(RegExp(r'\D'), '').length < 9) {
          notify(context, t(context, 'Required'));
          return;
        }
        await widget.session.api.json(
          'auth/password-reset/request',
          method: 'POST',
          body: {
            'phone': _canonicalPhone,
            'locale': widget.session.locale,
          },
        );
        if (!mounted) return;
        // A fresh code invalidates any earlier verification.
        resetToken = null;
        for (var i = 0; i < 6; i++) {
          codeBoxes[i].clear();
          codePrev[i] = '';
        }
        setState(() => step = 1);
        _countdown();
        codeFocus[0].requestFocus();
      });

  Future<void> _verify() => _run(() async {
        final digits = codeBoxes.map((c) => c.text).join();
        if (digits.length < 6) {
          notify(context, t(context, 'Enter the code from the message'));
          return;
        }
        final result = await widget.session.api.json(
          'auth/password-reset/verify',
          method: 'POST',
          body: {'phone': _canonicalPhone, 'code': digits},
        );
        if (!mounted) return;
        resetToken = (result as Map)['reset_token']?.toString();
        if (resetToken == null || resetToken!.isEmpty) {
          notify(context, t(context, 'Enter the code from the message'));
          return;
        }
        setState(() => step = 2);
      });

  Future<void> _confirm() => _run(() async {
        if (resetToken == null) {
          setState(() => step = 1);
          return;
        }
        if (password.text.length < 10) {
          notify(context, t(context, 'Enter at least 10 characters'));
          return;
        }
        if (password.text != confirm.text) {
          notify(context, t(context, 'Passwords do not match'));
          return;
        }
        await widget.session.api.json(
          'auth/password-reset/confirm',
          method: 'POST',
          body: {
            'phone': _canonicalPhone,
            'reset_token': resetToken,
            'password': password.text,
          },
        );
        if (!mounted) return;
        notify(context, t(context, 'Password changed. Sign in now.'),
            error: false);
        Navigator.of(context).pop();
      });

  void _setBox(int index, String digit) {
    codeBoxes[index].text = digit;
    codePrev[index] = digit;
    if (digit.isNotEmpty) {
      codeBoxes[index].selection =
          TextSelection(baseOffset: 0, extentOffset: digit.length);
    }
  }

  void _codeChanged(int index, String value) {
    final digits = value.replaceAll(RegExp(r'\D'), '');
    final previous = codePrev[index];
    if (digits.isEmpty) {
      // The system deleted this box's digit (soft keyboard path): step
      // back to the previous box automatically.
      codePrev[index] = '';
      if (previous.isNotEmpty && index > 0) {
        codeFocus[index - 1].requestFocus();
      }
      return;
    }
    if (digits.length == 1) {
      _setBox(index, digits);
      if (index < 5) {
        codeFocus[index + 1].requestFocus();
      } else {
        _codeComplete();
      }
      return;
    }
    // Typing over a filled box produces two digits: the new keystroke is
    // the one that is not the previous digit. Anything longer is a paste
    // or SMS autofill and spreads across the boxes.
    if (digits.length == 2 && previous.isNotEmpty) {
      final typed = digits[0] == previous ? digits[1] : digits[0];
      _setBox(index, typed);
      if (index < 5) {
        codeFocus[index + 1].requestFocus();
      } else {
        _codeComplete();
      }
      return;
    }
    final start = digits.length >= 6 ? 0 : index;
    var filled = start;
    for (var i = 0; i < digits.length && start + i < 6; i++) {
      _setBox(start + i, digits[i]);
      filled = start + i + 1;
    }
    if (codeBoxes.every((c) => c.text.isNotEmpty)) {
      _codeComplete();
    } else if (filled < 6) {
      codeFocus[filled].requestFocus();
    }
  }

  void _codeComplete() {
    if (step == 1 && !busy) _verify();
  }

  Widget _codeBox(int index) => Focus(
        onKeyEvent: (node, event) {
          if ((event is KeyDownEvent || event is KeyRepeatEvent) &&
              event.logicalKey == LogicalKeyboardKey.backspace) {
            // Deleting always steps back: with a digit here, delete it and
            // move to the previous box; empty here, delete the previous
            // box's digit and move to it.
            if (codeBoxes[index].text.isNotEmpty) {
              _setBox(index, '');
              if (index > 0) codeFocus[index - 1].requestFocus();
            } else if (index > 0) {
              _setBox(index - 1, '');
              codeFocus[index - 1].requestFocus();
            }
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: TextField(
          controller: codeBoxes[index],
          focusNode: codeFocus[index],
          keyboardType: TextInputType.number,
          textAlign: TextAlign.center,
          autofillHints:
              index == 0 ? const [AutofillHints.oneTimeCode] : null,
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
          decoration: InputDecoration(
            counterText: '',
            filled: false,
            contentPadding: const EdgeInsets.symmetric(vertical: 14),
            border:
                OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: Color(0xff0759ea), width: 2),
            ),
          ),
          onTap: () {
            if (codeBoxes[index].text.isNotEmpty) {
              codeBoxes[index].selection = TextSelection(
                  baseOffset: 0, extentOffset: codeBoxes[index].text.length);
            }
          },
          onChanged: (value) => _codeChanged(index, value),
        ),
      );

  Widget _primary(String label, VoidCallback? onPressed) => SizedBox(
        height: 54,
        child: FilledButton(
          onPressed: busy ? null : onPressed,
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xff0759ea),
            foregroundColor: Colors.white,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          child: busy
              ? const SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: Colors.white),
                )
              : Text(label, style: const TextStyle(fontSize: 16)),
        ),
      );

  InputDecoration _decoration(String label) => InputDecoration(
        labelText: label,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      );

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottom),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                t(context, 'Forgot password?'),
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              Text(
                t(
                  context,
                  step == 0
                      ? 'Enter your registered mobile number and we will send a code by SMS.'
                      : step == 1
                          ? 'Enter the code sent by SMS.'
                          : 'Choose a new password.',
                ),
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: 20),
              if (step == 0) ...[
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Container(
                    height: 58,
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: Theme.of(context).brightness == Brightness.dark
                            ? const Color(0xff48484a)
                            : const Color(0xffd9d9de),
                      ),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      children: [
                        const SizedBox(width: 14),
                        const _SaudiFlag(),
                        const SizedBox(width: 8),
                        const Text(
                          '+966',
                          style: TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: TextField(
                            controller: phone,
                            keyboardType: TextInputType.phone,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            textDirection: TextDirection.ltr,
                            autofillHints: const [
                              AutofillHints.telephoneNumber
                            ],
                            style: const TextStyle(fontSize: 17),
                            decoration: const InputDecoration(
                              hintText: '05',
                              hintStyle: TextStyle(color: Color(0xffb6b6bc)),
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              filled: false,
                              contentPadding:
                                  EdgeInsets.symmetric(horizontal: 14),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                _primary(t(context, 'Send code'), _request),
              ] else if (step == 1) ...[
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Row(
                    children: [
                      for (var i = 0; i < 6; i++) ...[
                        if (i > 0) const SizedBox(width: 8),
                        Expanded(child: _codeBox(i)),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                _primary(t(context, 'Verify code'), _verify),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: busy || resendIn > 0 ? null : _request,
                  child: Text(
                    resendIn > 0
                        ? '${t(context, 'Resend code')} ($resendIn)'
                        : t(context, 'Resend code'),
                  ),
                ),
                TextButton(
                  onPressed: busy
                      ? null
                      : () => setState(() {
                            step = 0;
                            resetToken = null;
                          }),
                  child: Text(t(context, 'Change number')),
                ),
              ] else ...[
                TextField(
                  controller: password,
                  obscureText: !visible,
                  autocorrect: false,
                  enableSuggestions: false,
                  autofillHints: const [AutofillHints.newPassword],
                  decoration: _decoration(t(context, 'New password')).copyWith(
                    suffixIcon: IconButton(
                      onPressed: () => setState(() => visible = !visible),
                      icon: Icon(visible
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: confirm,
                  obscureText: !visible,
                  autocorrect: false,
                  enableSuggestions: false,
                  autofillHints: const [AutofillHints.newPassword],
                  decoration:
                      _decoration(t(context, 'Confirm new password')),
                ),
                const SizedBox(height: 20),
                _primary(t(context, 'Change password'), _confirm),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SaudiFlag extends StatelessWidget {
  const _SaudiFlag();
  @override
  Widget build(BuildContext context) => Container(
        width: 28,
        height: 19,
        decoration: BoxDecoration(
          color: const Color(0xff165d31),
          borderRadius: BorderRadius.circular(3),
        ),
        child: CustomPaint(painter: _SaudiFlagPainter()),
      );
}

class _SaudiFlagPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final white = Paint()
      ..color = Colors.white
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    // Shahada line and sword, kept abstract and flat at this size.
    canvas.drawLine(Offset(size.width * .22, size.height * .38),
        Offset(size.width * .78, size.height * .38), white);
    canvas.drawLine(Offset(size.width * .28, size.height * .68),
        Offset(size.width * .72, size.height * .68), white);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _RetainedTab extends StatefulWidget {
  const _RetainedTab({super.key, required this.child});
  final Widget child;
  @override
  State<_RetainedTab> createState() => _RetainedTabState();
}

class _RetainedTabState extends State<_RetainedTab>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  @override
  Widget build(BuildContext c) {
    super.build(c);
    return widget.child;
  }
}

String _headerDate(bool ar) {
  final now = riyadh();
  if (!ar) {
    const days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
    const months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
    return '${days[now.weekday - 1]}, ${now.day} ${months[now.month - 1]}';
  }
  const days = ['الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد'];
  const months = ['يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو', 'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر'];
  return '${days[now.weekday - 1]}، ${now.day} ${months[now.month - 1]}';
}
