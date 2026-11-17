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
import 'ui/employee.dart';
import 'ui/reports.dart';
import 'ui/account.dart';
import 'ui/admin.dart';
import 'ui/leave_notifications.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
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
      setState(() => session = value);
      await value.pushNotifications.requestFirstRunPermissions();
      await value.initialize();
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
    if (session != null) return AttendanceApp(session: session!);
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: BrandSplash(
        ready: error != null,
        child: Scaffold(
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
  final accents = ColorScheme.fromSeed(seedColor: const Color(0xff1777de));
  final colors =
      ColorScheme.fromSeed(
        seedColor: const Color(0xff1777de),
        brightness: dark ? Brightness.dark : Brightness.light,
      ).copyWith(
        primary: const Color(0xff1777de),
        onPrimary: Colors.white,
        primaryContainer: accents.primaryContainer,
        onPrimaryContainer: accents.onPrimaryContainer,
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
        errorContainer: accents.errorContainer,
        onErrorContainer: accents.onErrorContainer,
        error: const Color(0xffb52c2c),
      );
  return ThemeData(
    useMaterial3: true,
    colorScheme: colors,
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
      debugShowCheckedModeBanner: false,
      title: 'Beyond Attendance',
      locale: Locale(session.locale),
      scaffoldMessengerKey: pushMessengerKey,
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: appTheme(false, session.locale),
      darkTheme: appTheme(true, session.locale),
      themeMode: session.theme,
      home: BrandSplash(
        ready: session.ready,
        child: session.user == null
            ? Login(session: session)
            : session.mustChange
            ? PasswordPage(session: session, requiredChange: true)
            : AppShell(key: ValueKey(session.owner), session: session),
      ),
    ),
  );
}

class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.session});
  final Session session;
  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  late int selected = widget.session.admin ? 0 : 1;
  late final visited = <int>{selected};
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _showQuickLoginPrompt(),
    );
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
                Icons.fingerprint_rounded,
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
        ? ['Administration', 'Account']
        : ['More', 'Attendance', 'Reports', 'Account'];
    final icons = s.admin
        ? [Icons.admin_panel_settings_outlined, Icons.person_outline]
        : [
            Icons.calendar_month_outlined,
            Icons.calendar_month_outlined,
            Icons.description_outlined,
            Icons.person_outline,
          ];
    final pages = <Widget>[
      if (s.admin) Admin(session: s),
      if (!s.admin)
        Pane(
          children: [
            for (final link in [
              ('History', History(session: s)),
              ('Queue and synchronization', QueuePage(session: s)),
              ('Weekly schedule', const SizedBox()),
            ])
              ListTile(
                title: Text(t(context, link.$1)),
                onTap: () => link.$1 == 'Weekly schedule'
                    ? weekly(context)
                    : showPage(context, link.$1, link.$2),
              ),
          ],
        ),
      if (!s.admin) Home(session: s),
      if (!s.admin) Reports(session: s),
      Account(session: s),
    ];
    final accountIndex = s.admin ? 1 : 3;
    if (selected >= pages.length) selected = 0;

    void select(int index) {
      setState(() {
        selected = index;
        visited.add(index);
      });
    }

    final ar = Localizations.localeOf(context).languageCode == 'ar';
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
      ),
      child: Scaffold(
        body: Column(
          children: [
            Container(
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
                        vertical: 23,
                      ),
                      child: Row(
                        children: [
                          IconButton.filled(
                            onPressed: () => select(accountIndex),
                            tooltip: t(context, 'Account'),
                            style: IconButton.styleFrom(
                              backgroundColor: const Color(0xffedf3ff),
                              foregroundColor: dashboardBlue,
                              fixedSize: const Size.square(52),
                            ),
                            icon: const Icon(Icons.person_outline, size: 30),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  ar ? 'أهلاً بك' : 'Welcome',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 16,
                                  ),
                                ),
                                Text(
                                  s.user?['name'] ?? '',
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 20,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconTheme(
                            data: const IconThemeData(color: Colors.white),
                            child: NotificationMenu(session: s),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (!s.online)
              TextButton(
                onPressed: s.resume,
                child: Text(t(context, 'Offline')),
              ),
            Expanded(
              child: IndexedStack(
                index: selected,
                children: [
                  for (var i = 0; i < pages.length; i++)
                    TickerMode(
                      enabled: i == selected,
                      child: visited.contains(i) ? pages[i] : const SizedBox(),
                    ),
                ],
              ),
            ),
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
                                  if (!s.admin && i == 0)
                                    SizedBox.square(
                                      dimension: 24,
                                      child: Wrap(
                                        spacing: 3,
                                        runSpacing: 3,
                                        children: List.generate(
                                          4,
                                          (_) => Container(
                                            width: 10,
                                            height: 10,
                                            decoration: BoxDecoration(
                                              borderRadius:
                                                  BorderRadius.circular(2),
                                              border: Border.all(
                                                color: selected == i
                                                    ? Colors.white
                                                    : Theme.of(
                                                        context,
                                                      ).colorScheme.onSurface,
                                                width: 1.7,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    )
                                  else
                                    Icon(
                                      icons[i],
                                      color: selected == i
                                          ? Colors.white
                                          : null,
                                    ),
                                  Text(
                                    titles[i] == 'More' && ar
                                        ? 'المزيد'
                                        : t(context, titles[i]),
                                    style: TextStyle(
                                      fontSize: 14,
                                      color: selected == i
                                          ? Colors.white
                                          : null,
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
  Widget _themeControl(BuildContext context) => IconButton(
    tooltip: t(
      context,
      widget.session.theme == ThemeMode.dark ? 'Light' : 'Dark',
    ),
    onPressed: () => widget.session.loginPreferences(
      appearance: widget.session.theme == ThemeMode.dark
          ? ThemeMode.light
          : ThemeMode.dark,
    ),
    icon: Icon(
      widget.session.theme == ThemeMode.dark
          ? Icons.light_mode_outlined
          : Icons.dark_mode_outlined,
    ),
  );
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
