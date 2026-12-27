import 'ui/vehicles.dart';
import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'brand_splash.dart';
import 'data/api.dart';
import 'data/local_store.dart';
import 'data/session.dart';
import 'data/push_notifications.dart';
import 'i18n.dart';
import 'ui/common.dart';
import 'ui/service_icon.dart';
import 'ui/theme_reveal.dart';
import 'ui/employee.dart';
import 'ui/reports.dart';
import 'ui/account.dart';
import 'ui/admin.dart';
import 'ui/leave_notifications.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Bound the decoded-image cache (map tiles, announcement images)
  // instead of Flutter's 100 MB default.
  PaintingBinding.instance.imageCache.maximumSizeBytes = 32 << 20;
  PaintingBinding.instance.imageCache.maximumSize = 200;
  runApp(const Startup());
}

class Startup extends StatefulWidget {
  const Startup({super.key});
  @override
  State<Startup> createState() => _StartupState();
}

class _StartupState extends State<Startup> {
  Session? session;
  Object? error;
  @override
  void initState() {
    super.initState();
    initialize();
  }

  Future<void> initialize() async {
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

  @override
  Widget build(BuildContext context) {
    return BrandSplash(
      ready: session != null || error != null,
      onFinished: () {
        final value = session;
        // Notification permission is asked in context: only for a
        // signed-in user, never on the sign-in screen at first run.
        if (value != null && value.user != null)
          unawaited(value.pushNotifications.requestFirstRunPermissions());
      },
      child: session != null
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
            ),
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
    switchTheme: SwitchThemeData(
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? const Color(0xff218552)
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
        Widget content = child!;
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
              if (!session.online || session.api.staleSince != null)
                Positioned(
                  top: 8,
                  left: 16,
                  right: 16,
                  child: SafeArea(
                    child: IgnorePointer(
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
                                  session.online ? Icons.history_rounded : Icons.wifi_off_rounded,
                                  size: 17,
                                  color: Color(0xffad3030),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  t(context, session.online ? 'Showing saved data' : 'Offline'),
                                  style: const TextStyle(
                                    color: Color(0xffad3030),
                                    fontSize: 12,
                                  ),
                                ),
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

class _ForceUpdateGateState extends State<_ForceUpdateGate> {
  static const _build = 45;
  String? storeUrl;
  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    try {
      final data = await widget.session.api.uncachedJson('app/version') as Json;
      final min = (data['min_android_build'] as num?)?.toInt() ?? 0;
      if (min > _build && mounted)
        setState(() => storeUrl = '${data['android_store_url'] ?? ''}');
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    if (storeUrl == null) return const SizedBox.shrink();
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
                    child: Text(ar ? 'تنزيل من Google Play' : 'Download from Google Play',
                        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                  ),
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
    final titles = s.admin
        ? [
            'Attendance',
            'Administration',
            'Employees',
            'Vehicles',
            'More',
            'Account',
          ]
        : ['Attendance', 'History', 'Reports', 'Account'];
    final icons = s.admin
        ? [
            Icons.fingerprint_rounded,
            Icons.admin_panel_settings_outlined,
            Icons.people_outline,
            Icons.directions_car_outlined,
            Icons.more_horiz,
            Icons.person_outline,
          ]
        : [
            Icons.fingerprint_rounded,
            Icons.history_rounded,
            Icons.description_outlined,
            Icons.person_outline,
          ];
    final isShellRouteCurrent = ModalRoute.of(context)?.isCurrent ?? true;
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
    final cars = s.admin || s.user?['has_vehicles'] == true;
    if (s.admin) {
      pages.insert(3, Vehicles(key: ValueKey(s.owner), session: s));
    } else if (cars) {
      titles.insert(3, 'Vehicles');
      icons.insert(3, Icons.directions_car_outlined);
      pages.insert(3, Vehicles(key: ValueKey(s.owner), session: s));
    }
    final accountIndex = s.admin ? 5 : (cars ? 4 : 3);
    if (selected >= pages.length) {
      selected = 0;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && pager.hasClients) pager.jumpToPage(0);
      });
    }

    void changed(int index) {
      setState(() {
        selected = index;
      });
    }

    void select(int index) {
      if (!pager.hasClients) return;
      pager.jumpToPage(index);
    }

    final ar = Localizations.localeOf(context).languageCode == 'ar';
    final notifications = IconTheme(
      data: const IconThemeData(color: Colors.white),
      child: NotificationMenu(session: s),
    );
    final accountPage = selected == accountIndex;
    final mainHeader = selected == 0;
    final compactHeader = !mainHeader &&
        !accountPage &&
        pages[selected] is! OwnPageHeader;
    final lightStatusBar = Theme.of(context).brightness == Brightness.dark;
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
                        if (!s.admin && selected != 2 && titles[selected] != 'السيارات' && titles[selected] != 'Vehicles')
                          HeaderAddButton(
                            label: 'Request correction',
                            onPressed: () => showFormDialog(context, 'Request correction', CorrectionForm(session: s, day: dayKey(riyadh()))),
                          ),
                      ],
                    ),
                  ),
                Expanded(
                  child: SafeArea(
                    top: accountPage,
                    bottom: false,
                    child: PageView.builder(
                      controller: pager,
                      physics: const NeverScrollableScrollPhysics(),
                      onPageChanged: changed,
                      itemCount: pages.length,
                      itemBuilder: (context, i) => _RetainedTab(
                        key: ValueKey(titles[i]),
                        child: TickerMode(enabled: i == selected, child: pages[i]),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            if (mainHeader)
              Positioned(top: 0, left: 0, right: 0, child: Container(
                width: double.infinity,
                decoration: const BoxDecoration(
                  color: dashboardBlue,
                  borderRadius: BorderRadius.vertical(bottom: Radius.circular(34)),
                ),
                child: SafeArea(
                  bottom: false,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 540),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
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
                                  Text(_headerDate(ar), style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w300)),
                                  Text(s.user?['name'] ?? '', overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w400)),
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
              )),
          ],
        ),
        bottomNavigationBar: SafeArea(
          top: false,
          child: Center(
            heightFactor: 1,
            child: Container(
              constraints: const BoxConstraints(maxWidth: 540),
              margin: const EdgeInsets.fromLTRB(13, 4, 13, 8),
              padding: const EdgeInsets.all(5),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface.withValues(alpha: .97),
                border: Border.all(color: dashboardBorder),
                borderRadius: BorderRadius.circular(27),
              ),
              child: Row(
                children: [
                  for (var i = 0; i < titles.length; i++)
                    Expanded(
                      child: Semantics(
                        selected: selected == i,
                        button: true,
                        child: Material(
                          color: selected == i
                              ? dashboardBlue
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(20),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(20),
                            onTap: () => select(i),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 9),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (s.admin && titles[i] == 'More')
                                    ServiceIcon(
                                      ServiceSymbol.more,
                                      size: 24,
                                      color: selected == i
                                          ? Colors.white
                                          : Theme.of(
                                              context,
                                            ).colorScheme.onSurface,
                                    )
                                  else
                                    Icon(
                                      icons[i],
                                      color: selected == i
                                          ? Colors.white
                                          : null,
                                    ),
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      t(context, titles[i]),
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w400,
                                        color: selected == i
                                            ? Colors.white
                                            : null,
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
                    const SizedBox(height: 24),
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
