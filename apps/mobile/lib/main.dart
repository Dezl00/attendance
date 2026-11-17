import 'dart:async';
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
  int selected = 0;
  final visited = <int>{0};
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
    final password = TextEditingController();
    final value = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(t(dialogContext, 'Confirm password')),
        content: TextField(
          controller: password,
          autofocus: true,
          obscureText: true,
          decoration: InputDecoration(labelText: t(dialogContext, 'Password')),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(t(dialogContext, 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, password.text),
            child: Text(t(dialogContext, 'Confirm')),
          ),
        ],
      ),
    );
    if (value != null && value.isNotEmpty && mounted) {
      try {
        await widget.session.setQuickLogin(value);
      } catch (e) {
        if (mounted) notify(context, issue(context, e));
      }
    }
    password.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.session;
    final titles = s.admin
        ? ['Administration', 'Account']
        : ['Today', 'History', 'Reports', 'Account'];
    final icons = s.admin
        ? [Icons.admin_panel_settings_outlined, Icons.person_outline]
        : [
            Icons.fingerprint,
            Icons.calendar_month_outlined,
            Icons.description_outlined,
            Icons.person_outline,
          ];
    final pages = <Widget>[
      if (s.admin) Admin(session: s),
      if (!s.admin) Home(session: s),
      if (!s.admin) History(session: s),
      if (!s.admin) Reports(session: s),
      Account(session: s),
    ];
    final accountIndex = s.admin ? 1 : 3;
    if (selected >= pages.length) selected = 0;
    final wide = MediaQuery.sizeOf(context).width >= 760;
    void select(int index) {
      setState(() {
        selected = index;
        visited.add(index);
      });
    }

    return Scaffold(
      appBar: selected == accountIndex
          ? null
          : AppBar(
              title: Row(
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: accountGradient,
                      borderRadius: BorderRadius.circular(17),
                    ),
                    child: IconButton(
                      iconSize: 34,
                      icon: const Icon(
                        Icons.person_outline_rounded,
                        color: accountBlue,
                      ),
                      tooltip: t(context, 'Account'),
                      onPressed: () => select(accountIndex),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          t(context, 'Hello'),
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Text(
                          (s.user?['name'] as String? ?? '')
                              .trim()
                              .split(RegExp(r'\s+'))
                              .first,
                          style: Theme.of(context).textTheme.bodySmall,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  Text(
                    dayKey(riyadh()),
                    textDirection: TextDirection.ltr,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  NotificationMenu(session: s),
                ],
              ),
            ),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            if (!s.online)
              Material(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                child: ListTile(
                  dense: true,
                  leading: const Icon(Icons.cloud_off_outlined),
                  title: Text(t(context, 'Offline')),
                  trailing: TextButton(
                    onPressed: s.resume,
                    child: Text(t(context, 'Retry')),
                  ),
                ),
              ),
            Expanded(
              child: Row(
                children: [
                  if (wide && selected != accountIndex)
                    NavigationRail(
                      selectedIndex: selected,
                      onDestinationSelected: select,
                      labelType: NavigationRailLabelType.all,
                      destinations: [
                        for (var i = 0; i < titles.length; i++)
                          NavigationRailDestination(
                            icon: Icon(icons[i]),
                            label: Text(t(context, titles[i])),
                          ),
                      ],
                    ),
                  Expanded(
                    child: IndexedStack(
                      index: selected,
                      children: [
                        for (var i = 0; i < pages.length; i++)
                          TickerMode(
                            enabled: i == selected,
                            child: visited.contains(i)
                                ? pages[i]
                                : const SizedBox(),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: selected == accountIndex
          ? SafeArea(
              top: false,
              child: Center(
                heightFactor: 1,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: Container(
                    height: 78,
                    margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.surface,
                      border: Border.all(
                        color: Theme.of(context).brightness == Brightness.dark
                            ? const Color(0xff364256)
                            : const Color(0xffe3e7f0),
                      ),
                      borderRadius: BorderRadius.circular(28),
                    ),
                    child: Row(
                      children: [
                        for (final item in [
                          (
                            0,
                            s.admin ? 'Administration' : 'Today',
                            s.admin
                                ? Icons.admin_panel_settings_outlined
                                : Icons.fingerprint,
                          ),
                          (accountIndex, 'Account', Icons.person_outline),
                        ])
                          Expanded(
                            child: InkWell(
                              onTap: () => select(item.$1),
                              borderRadius: BorderRadius.circular(24),
                              child: Container(
                                decoration: BoxDecoration(
                                  color: item.$1 == selected
                                      ? const Color(0xffdfe9ff)
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(24),
                                ),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      item.$3,
                                      color: item.$1 == selected
                                          ? const Color(0xff0860e8)
                                          : const Color(0xff737b8d),
                                      size: 24,
                                    ),
                                    Text(
                                      t(context, item.$2),
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w300,
                                        color: item.$1 == selected
                                            ? const Color(0xff0860e8)
                                            : const Color(0xff737b8d),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            )
          : wide
          ? null
          : SafeArea(
              child: Container(
                margin: const EdgeInsets.fromLTRB(14, 4, 14, 8),
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(28),
                  border: Border.all(color: Theme.of(context).dividerColor),
                ),
                child: NavigationBar(
                  selectedIndex: selected,
                  onDestinationSelected: select,
                  destinations: [
                    for (var i = 0; i < titles.length; i++)
                      NavigationDestination(
                        icon: Icon(icons[i]),
                        label: t(context, titles[i]),
                      ),
                  ],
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
