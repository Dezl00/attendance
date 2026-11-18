part of 'employee.dart';

const dashboardBlue = Color(0xff0759ea), dashboardBorder = Color(0xffd5dff1);

class Home extends StatefulWidget {
  const Home({super.key, required this.session});
  final Session session;
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  String? projectId;
  @override
  Widget build(BuildContext context) {
    final s = widget.session,
        sites = s.projects.where((p) => p['active'] != false).toList();
    final project =
        sites.where((p) => p['id'] == projectId).firstOrNull ??
        sites.firstOrNull;
    final colors=Theme.of(context).colorScheme;
    final dark=colors.brightness==Brightness.dark;
    final actions = [
      ('Weekly schedule', Icons.calendar_month_outlined, () => weekly(context)),
      (
        'Request leave',
        Icons.event_note_outlined,
        () => showPage(context, 'Request leave', LeaveRequestPage(session: s)),
      ),
      (
        'Working hours',
        Icons.access_time_rounded,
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
      (
        'Corrections',
        Icons.edit_calendar_outlined,
        () => showPage(context, 'Corrections', Corrections(session: s)),
      ),
    ];
    Widget tile(int i) => Expanded(
      child: Material(
        color: dark ? colors.primaryContainer : const Color(0xffeaf4ff),
        borderRadius: BorderRadius.circular(21),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: actions[i].$3,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 89),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(actions[i].$2, color: dark ? colors.onPrimaryContainer : dashboardBlue, size: 30),
                const SizedBox(height: 6),
                Text(
                  t(context, actions[i].$1),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w400,
                    color: colors.onSurface,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return RefreshIndicator(
      onRefresh: s.resume,
      child: ListView(
        padding: const EdgeInsets.all(13),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1100),
              child: Column(
                children: [
                  ShiftCard(
                    session: s,
                    project: project,
                    sites: sites,
                    onProject: (id) => setState(() => projectId = id),
                  ),
                  for (final i in [0, 2])
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Row(
                        children: [
                          tile(i),
                          const SizedBox(width: 10),
                          tile(i + 1),
                        ],
                      ),
                    ),
                  const SizedBox(height: 14),
                  ProjectProximity(session: s, project: project),
                  if (s.error != null) Hint(s.error!, retry: s.resume),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
