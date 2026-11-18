import 'package:flutter/material.dart';
import '../data/session.dart';
import '../i18n.dart';
import 'account.dart';
import 'common.dart';
import 'theme_reveal.dart';
import 'service_icon.dart';

import 'employee_services.dart';
import 'leave_notifications.dart';

const _blue = Color(0xff0860e8),
    _softBlue = Color(0xffedf3ff),
    _border = Color(0xffe3e7f0),
    _text = Color(0xff17191f),
    _muted = Color(0xff737b8d);

class AccountDetails extends StatefulWidget implements OwnPageHeader {
  const AccountDetails({super.key,required this.session});
  final Session session;
  @override State<AccountDetails> createState()=>_AccountDetailsState();
}
class _AccountDetailsState extends State<AccountDetails>{
  late final name=TextEditingController(text:widget.session.user?['name']);
  late final email=TextEditingController(text:widget.session.user?['email']);
  final form=GlobalKey<FormState>();
  bool editing=false,busy=false;
  @override void initState(){super.initState();load();}
  Future<void> load()async{
    try{final data=await widget.session.api.json('me');if(mounted&&!editing)setState((){name.text=data['name']??'';email.text=data['email']??'';});}
    catch(e){if(mounted)notify(context,issue(context,e));}
  }
  @override void dispose(){name.dispose();email.dispose();super.dispose();}
  Future<void> save()async{
    if(!editing){setState(()=>editing=true);return;}
    if(!form.currentState!.validate())return;
    setState(()=>busy=true);
    try{
      final updated=await widget.session.api.json('me/profile',method:'PATCH',body:{'name':name.text.trim(),'email':email.text.trim()});
      await widget.session.updateProfile(Map<String,dynamic>.from(updated));
      if(mounted)setState(()=>editing=false);
    }catch(e){if(mounted)notify(context,issue(context,e));}
    finally{if(mounted)setState(()=>busy=false);}
  }
  @override Widget build(BuildContext context){
    final ar=Localizations.localeOf(context).languageCode=='ar';
    return Scaffold(appBar:pageHeader(context,ar?'بيانات الحساب':'Account details',actions:[TextButton(onPressed:busy?null:save,child:Text(ar?(editing?'حفظ':'تعديل'):(editing?'Save':'Edit'),style:const TextStyle(color:Colors.white)))]),body:Pane(children:[
      Form(key:form,child:Panel(children:[
        TextFormField(controller:name,readOnly:!editing,decoration:InputDecoration(labelText:ar?'الاسم':'Name'),validator:(v)=>(v??'').trim().isEmpty?t(context,'Required'):null),const SizedBox(height:20),
        TextFormField(controller:email,readOnly:!editing,keyboardType:TextInputType.emailAddress,decoration:InputDecoration(labelText:ar?'البريد الإلكتروني':'Email'),validator:(v)=>v!=null&&v.isNotEmpty&&!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(v.trim())?(ar?'أدخل بريدًا إلكترونيًا صحيحًا':'Enter a valid email'):null),const SizedBox(height:20),
        TextFormField(initialValue:widget.session.user?['phone'],enabled:false,decoration:InputDecoration(labelText:ar?'رقم الهاتف':'Phone',helperText:ar?'يُعدّل بواسطة الإدارة فقط':'Only an administrator can change this',filled:true)),const SizedBox(height:20),
        detail(context,'Employee ID',widget.session.user?['employee_no']),
      ])),
    ]));
  }
}

class AccountScreen extends StatelessWidget {
  const AccountScreen({super.key, required this.session});
  final Session session;
  Future<void> _quick(BuildContext context, bool enabled) async {
    try {
      if (!enabled) {
        await session.disableQuickLogin();
        return;
      }
      await session.setQuickLogin();
    } catch (e) {
      if (context.mounted) notify(context, issue(context, e));
    }
  }

  Future<void> _preference(
    BuildContext context,
    String? locale,
    String? appearance,
  ) async {
    try {
      if(appearance!=null && appearance!=session.theme.name){
        final dark=appearance=='dark' || appearance=='system' && MediaQuery.platformBrightnessOf(context)==Brightness.dark;
        if(dark!=(Theme.of(context).brightness==Brightness.dark))ThemeReveal.start(context);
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
  void _settings(BuildContext context) => showPage(context,'Account settings',AccountDetails(session:session));
  void _language(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    constraints:BoxConstraints.tightFor(width:MediaQuery.sizeOf(context).width),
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
    constraints:BoxConstraints.tightFor(width:MediaQuery.sizeOf(context).width),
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
      child: Icon(icon, size: 24, color: _blue),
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
                child: CustomPaint(painter: _ShortcutPainter(shape)),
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
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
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
                      Positioned(
                        top: 22,
                        left: 22,
                        child: IconButton(
                          onPressed: () => _settings(context),
                          tooltip: t(context, 'Account settings'),
                          style: IconButton.styleFrom(
                            minimumSize: const Size(44, 44),
                            side: BorderSide(
                              color: Colors.white.withValues(alpha: .35),
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          icon: const Icon(
                            Icons.settings_outlined,
                            color: Colors.white,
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
                            Text(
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
                                session.locale=='ar'?({'owner':'المالك','admin':'مدير','employee':'موظف'}[user['role']]??'موظف'):(user['role']?.toString() ?? '').toUpperCase(),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w400,
                                ),
                              ),
                            ),
                            const SizedBox(height: 7),
                            Text(
                              (user['phone']?.toString() ?? '—').replaceFirst(RegExp(r'^\+966'), '0'),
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
                  row(
                    icon: Icons.fingerprint,
                    title: 'Quick sign-in',
                    subtitle: 'Use device security to sign in',
                    trailing: Switch.adaptive(
                      value: session.quickEnabled,
                      onChanged: session.quickAvailable || session.quickEnabled
                          ? (v) => _quick(context, v)
                          : null,
                      activeTrackColor: const Color(0xff08a32b),
                    ),
                  ),
                  row(
                    icon: Icons.language,
                    title: 'Language',
                    value: session.locale == 'ar' ? 'العربية' : 'English',
                    trailing: RotatedBox(quarterTurns:3,child:Icon(Icons.chevron_left,size:20,color:ink)),
                    onTap: () => _language(context),
                  ),
                  row(
                    icon: Icons.light_mode_outlined,
                    title: 'Appearance',
                    trailing:_AppearanceToggle(dark:dark,onSelect:(mode)=>_preference(context,null,mode)),
                    onTap: () => _appearance(context),
                  ),
                ]),
                const SizedBox(height: 16),
                card([
                  row(
                    icon: Icons.lock_outline,
                    title: 'Change password',
                    trailing: Icon(Icons.chevron_left, color: ink),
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
                      backgroundColor: dark?Theme.of(context).colorScheme.errorContainer:const Color(0xfffce1e4),
                      foregroundColor: dark?Theme.of(context).colorScheme.onErrorContainer:const Color(0xff991b1b),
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
  }
}

class _ShortcutPainter extends CustomPainter {
  const _ShortcutPainter(this.shape);
  final int shape;
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = _blue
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
  bool shouldRepaint(covariant _ShortcutPainter old) => old.shape != shape;
}

class _AppearanceToggle extends StatelessWidget {
  const _AppearanceToggle({required this.dark,required this.onSelect});
  final bool dark;
  final ValueChanged<String> onSelect;
  @override Widget build(BuildContext context){
    final track=dark?const Color(0xff192331):const Color(0xffe9eef6);
    final selected=dark?const Color(0xff354860):Colors.white;
    return Container(width:88,height:40,padding:const EdgeInsets.all(3),
      decoration:BoxDecoration(color:track,borderRadius:BorderRadius.circular(22)),
      child:Stack(children:[
        AnimatedAlign(alignment:dark?Alignment.centerRight:Alignment.centerLeft,
          duration:MediaQuery.disableAnimationsOf(context)?Duration.zero:const Duration(milliseconds:160),
          curve:Curves.easeOut,child:Container(width:40,height:34,decoration:BoxDecoration(color:selected,borderRadius:BorderRadius.circular(18)))),
        Row(textDirection:TextDirection.ltr,children:[
          for(final night in [false,true])Expanded(child:Semantics(selected:night==dark,
            child:IconButton(tooltip:t(context,night?'Dark':'Light'),padding:EdgeInsets.zero,
              onPressed:()=>onSelect(night?'dark':'light'),
              icon:ServiceIcon(night?ServiceSymbol.moon:ServiceSymbol.sun,size:20,
                color:night==dark?(dark?const Color(0xffc5ddff):const Color(0xff935e13)):Theme.of(context).colorScheme.onSurfaceVariant)))),
        ]),
      ]),
    );
  }
}
