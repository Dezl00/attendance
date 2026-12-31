import '../i18n.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:file_picker/file_picker.dart';
import 'package:uuid/uuid.dart';
import '../data/api.dart';
import '../data/session.dart';
import 'attachment_source.dart';
import 'attachment_viewer.dart';
import 'common.dart';
import 'interactive_page_route.dart';
import 'reports.dart' show PdfPreview;

Map<String, String> get _states => {
  'ok': _t('سليم', 'OK'),
  'near': _t('قرب', 'Near'),
  'late': _t('متأخر', 'Late'),
  'unknown': _t('تحتاج بيانات', 'Needs data'),
};
Map<String, String> get _actions => {
  'reading': _t('قراءة العداد', 'Odometer reading'),
  'maintenance': _t('طلب صيانة', 'Maintenance request'),
  'fault': _t('بلاغ عطل', 'Fault report'),
  'accident': _t('بلاغ حادث', 'Accident report'),
  'oil': _t('تغيير الزيت', 'Oil change'),
  'assignment': _t('إسناد السيارة', 'Assign vehicle'),
  'settings': _t('إعدادات السيارة', 'Vehicle settings'),
  'new': _t('إضافة سيارة', 'Add vehicle'),
  'review': _t('رد الإدارة', 'Admin reply'),
  'edit': _t('تعديل بيانات السيارة', 'Edit vehicle'),
  'delete': _t('حذف السيارة', 'Delete vehicle'),
  'mileage': _t('تصحيح العداد', 'Correct odometer'),
  'archive': _t('أرشفة السيارة', 'Archive vehicle'),
  'restore': _t('إلغاء الأرشفة', 'Unarchive'),
  'created': _t('تسجيل السيارة', 'Register vehicle'),
};
Map<String, String> get _categories => {
  'tires': _t('كفرات', 'Tires'),
  'battery': _t('بطارية', 'Battery'),
  'brakes': _t('فرامل', 'Brakes'),
  'oil': _t('زيت', 'Oil'),
  'other': _t('أخرى', 'Other'),
};
Color _color(String? s) => switch (s) {
  'ok' => const Color(0xff196c47),
  'near' => const Color(0xff985400),
  'late' => const Color(0xffab302e),
  _ => Colors.grey,
};

/// Status text/dot color: brighter variants in dark mode, where the
/// light-mode colors fall below readable contrast on dark soft fills.
Color _colorFor(BuildContext c, String? s) {
  if (Theme.of(c).brightness != Brightness.dark) return _color(s);
  return switch (s) {
    'ok' => const Color(0xff32d583),
    'near' => const Color(0xfffdb022),
    'late' => const Color(0xfff97066),
    _ => const Color(0xff98a2b3),
  };
}

Color _softColor(BuildContext c, String? s) {
  final dark = Theme.of(c).brightness == Brightness.dark;
  return switch (s) {
    'ok' => dark ? const Color(0xff17352a) : const Color(0xffe4f3ec),
    'near' => dark ? const Color(0xff3d2f14) : const Color(0xfffbf0dc),
    'late' => dark ? const Color(0xff3d1d1c) : const Color(0xfffbe7e6),
    _ => Theme.of(c).colorScheme.surfaceContainerHighest,
  };
}

bool _vAr = true;
// Single writer called from MaterialApp's builder on every frame
// with the session locale; build methods no longer assign it.
void setVehiclesArabic(bool arabic) => _vAr = arabic;
String _t(String ar, String en) => _vAr ? ar : en;
String _num(Object? v) {
  if (v is! num) return '${v ?? '—'}';
  final text = v.toInt().toString();
  final buffer = StringBuffer();
  for (var i = 0; i < text.length; i++) {
    if (i > 0 && (text.length - i) % 3 == 0) buffer.write(',');
    buffer.write(text[i]);
  }
  return buffer.toString();
}


class PlateBoxes extends StatelessWidget {
  const PlateBoxes(this.plate,{super.key,this.large=false});
  final Object? plate;
  final bool large;
  @override
  Widget build(BuildContext c) {
    final chars='${plate ?? ''}'.replaceAll(RegExp(r'\s+'),'').split('').where((e)=>e.isNotEmpty).toList();
    bool digit(String e)=>RegExp(r'[0-9٠-٩۰-۹]').hasMatch(e);
    final digits=chars.where(digit).toList(), letters=chars.where((e)=>!digit(e)).toList();
    final height=large?46.0:24.0, gap=large?6.0:2.0;
    Widget box(String ch)=>Expanded(child:Container(
      height:height,alignment:Alignment.center,
      decoration:BoxDecoration(color:Theme.of(c).colorScheme.surface,border:Border.all(color:Theme.of(c).brightness==Brightness.dark?Theme.of(c).colorScheme.outlineVariant:const Color(0xffd0d5dd)),borderRadius:BorderRadius.circular(large?12:5)),
      child:Padding(padding:const EdgeInsets.symmetric(horizontal:2),child:FittedBox(fit:BoxFit.scaleDown,child:Text(ch,maxLines:1,softWrap:false,style:TextStyle(fontSize:large?18:11,fontWeight:FontWeight.w700,height:1)))),
    ));
    final children=<Widget>[];
    void addGroup(List<String> group){for(final ch in group){if(children.isNotEmpty)children.add(SizedBox(width:gap));children.add(box(ch));}}
    addGroup(letters);
    if(digits.isNotEmpty&&letters.isNotEmpty){
      children.add(SizedBox(width:gap));
      children.add(Container(width:1,height:height-(large?16:10),color:Theme.of(c).brightness==Brightness.dark?Theme.of(c).colorScheme.outlineVariant:const Color(0xffd0d5dd)));
    }
    // The row is RTL (letters on the right), so digit boxes added in
    // natural order would read reversed left-to-right (5070 shown as
    // 0705). Add them reversed so they read 5-0-7-0 left-to-right in
    // both Arabic and English; letters keep their current order.
    addGroup(digits.reversed.toList());
    return Semantics(label:_t('رقم اللوحة','Plate number'),child:Directionality(textDirection:TextDirection.rtl,child:SizedBox(width:large?double.infinity:150,height:height,child:children.isEmpty?const SizedBox.shrink():Row(children:children))));
  }
}

/// Delete-confirmation plate entry: one empty box per letter and per
/// digit of the actual plate, letters group on the right and digits
/// on the left like the plate display. A letter box refuses digits
/// and a digit box refuses letters, typing advances to the next box,
/// backspace on an empty box returns to the previous one, and
/// [onChanged] reports the assembled value plus whether it matches
/// the plate exactly.
class PlateConfirmInput extends StatefulWidget {
  const PlateConfirmInput({
    super.key,
    required this.plate,
    required this.onChanged,
  });
  final String plate;
  final void Function(String value, bool matches) onChanged;
  @override
  State<PlateConfirmInput> createState() => _PlateConfirmInputState();
}

class _PlateConfirmInputState extends State<PlateConfirmInput> {
  late final List<String> _letters;
  late final List<String> _digits;
  late final List<TextEditingController> _controllers;
  late final List<FocusNode> _nodes;
  late final List<String> _values;

  static bool _isDigit(String e) => RegExp(r'[0-9٠-٩۰-۹]').hasMatch(e);
  static String _latinDigit(String e) {
    const arabic = '٠١٢٣٤٥٦٧٨٩', eastern = '۰۱۲۳۴۵۶۷۸۹';
    if (arabic.contains(e)) return '${arabic.indexOf(e)}';
    if (eastern.contains(e)) return '${eastern.indexOf(e)}';
    return e;
  }

  @override
  void initState() {
    super.initState();
    final chars = widget.plate
        .replaceAll(RegExp(r'\s+'), '')
        .split('')
        .where((e) => e.isNotEmpty)
        .toList();
    _letters = chars.where((e) => !_isDigit(e)).toList();
    _digits = chars.where(_isDigit).map(_latinDigit).toList();
    final count = _letters.length + _digits.length;
    _controllers = List.generate(count, (_) => TextEditingController());
    _nodes = List.generate(count, (_) => FocusNode());
    _values = List.filled(count, '');
  }

  @override
  void dispose() {
    for (final c in _controllers) c.dispose();
    for (final n in _nodes) n.dispose();
    super.dispose();
  }

  bool _letterBox(int index) => index < _letters.length;

  void _report() {
    final value = _values.join();
    final target = [..._letters, ..._digits].join();
    widget.onChanged(
        value, value.toUpperCase() == target.toUpperCase());
  }

  void _onChanged(int index, String raw) {
    final letter = _letterBox(index);
    // Keep only the first character of the box's own kind; anything
    // else (a digit in a letter box, a letter in a digit box) is
    // refused and the box stays as it was.
    String? accepted;
    for (final ch in raw.split('')) {
      if (letter ? !_isDigit(ch) : _isDigit(ch)) {
        accepted = letter ? ch : _latinDigit(ch);
        break;
      }
    }
    final controller = _controllers[index];
    if (accepted == null) {
      if (raw.isEmpty && _values[index].isNotEmpty) {
        _values[index] = '';
        controller.clear();
        _report();
      } else if (raw.isNotEmpty) {
        // Refused character: restore the last accepted value.
        controller.value = TextEditingValue(
          text: _values[index],
          selection:
              TextSelection.collapsed(offset: _values[index].length),
        );
      }
      return;
    }
    _values[index] = accepted;
    controller.value = TextEditingValue(
      text: accepted,
      selection: const TextSelection.collapsed(offset: 1),
    );
    _report();
    if (index + 1 < _nodes.length) _nodes[index + 1].requestFocus();
  }

  Widget _box(BuildContext c, int index) {
    final dark = Theme.of(c).brightness == Brightness.dark;
    final letter = _letterBox(index);
    return Expanded(
      child: TextField(
        key: ValueKey('plate-box-$index'),
        controller: _controllers[index],
        focusNode: _nodes[index],
        textAlign: TextAlign.center,
        maxLength: 1,
        buildCounter: (_, {required currentLength, required isFocused, maxLength}) =>
            null,
        keyboardType: letter ? TextInputType.text : TextInputType.number,
        textCapitalization:
            letter ? TextCapitalization.characters : TextCapitalization.none,
        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
        decoration: InputDecoration(
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(vertical: 12),
          filled: true,
          fillColor: dark
              ? Theme.of(c).colorScheme.surfaceContainer
              : const Color(0xfff8f9fb),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(
              color: dark
                  ? Theme.of(c).colorScheme.outlineVariant
                  : const Color(0xffd0d5dd),
            ),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(
              color: dark
                  ? Theme.of(c).colorScheme.outlineVariant
                  : const Color(0xffd0d5dd),
            ),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Color(0xff0759ea), width: 1.6),
          ),
        ),
        onChanged: (v) => _onChanged(index, v),
        onTapOutside: (_) {},
      ),
    );
  }

  @override
  Widget build(BuildContext c) {
    final muted = Theme.of(c).brightness == Brightness.dark
        ? Theme.of(c).colorScheme.onSurfaceVariant
        : const Color(0xff667085);
    Widget groupLabel(String text) => Text(
          text,
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: muted),
        );
    final children = <Widget>[];
    void addBoxes(int from, int count, {bool reversed = false}) {
      // Digit boxes are added reversed: the row is RTL, so this makes
      // them read in natural order left-to-right (like PlateBoxes),
      // while typing still advances box by box in digit order.
      for (var i = 0; i < count; i++) {
        if (children.isNotEmpty) children.add(const SizedBox(width: 6));
        children.add(_box(c, from + (reversed ? count - 1 - i : i)));
      }
    }

    addBoxes(0, _letters.length);
    if (_letters.isNotEmpty && _digits.isNotEmpty) {
      children.add(const SizedBox(width: 6));
      children.add(Container(
        width: 1,
        height: 34,
        color: Theme.of(c).brightness == Brightness.dark
            ? Theme.of(c).colorScheme.outlineVariant
            : const Color(0xffd0d5dd),
      ));
    }
    addBoxes(_letters.length, _digits.length, reversed: true);
    return Semantics(
      label: _t('رقم اللوحة للتأكيد', 'Plate to confirm'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Group labels follow the plate layout: letters on the
          // right, digits on the left, in both languages.
          Directionality(
            textDirection: TextDirection.rtl,
            child: Row(
              children: [
                if (_letters.isNotEmpty)
                  Expanded(
                    flex: _letters.length,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: groupLabel(_t('الحروف', 'Letters')),
                    ),
                  ),
                if (_digits.isNotEmpty)
                  Expanded(
                    flex: _digits.length,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: groupLabel(_t('الأرقام', 'Digits')),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Directionality(
            textDirection: TextDirection.rtl,
            child: Focus(
              canRequestFocus: false,
              onKeyEvent: (node, event) {
                // Backspace in an empty box returns to the previous
                // box and clears it.
                if (event.logicalKey != LogicalKeyboardKey.backspace)
                  return KeyEventResult.ignored;
                final index = _nodes.indexWhere((n) => n.hasFocus);
                if (index > 0 && _values[index].isEmpty) {
                  _values[index - 1] = '';
                  _controllers[index - 1].clear();
                  _nodes[index - 1].requestFocus();
                  _report();
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              child: Row(children: children),
            ),
          ),
        ],
      ),
    );
  }
}

Widget _statusPill(BuildContext c, Json car) {
  final archived = car['archived_at'] != null;
  final key = archived ? 'archived' : '${car['state']}';
  return ConstrainedBox(
    constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(c).width * 0.45),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(color: _softColor(c, key), borderRadius: BorderRadius.circular(999)),
      child: Row(mainAxisSize:MainAxisSize.min,children:[Container(width:6,height:6,decoration:BoxDecoration(color:_colorFor(c,key),shape:BoxShape.circle)),const SizedBox(width:6),Flexible(child:Text(archived ? _t('مؤرشفة', 'Archived') : (_states[key] ?? key), maxLines: 1, overflow: TextOverflow.ellipsis,
          style: TextStyle(color: _colorFor(c,key), fontSize: 12, fontWeight: FontWeight.w600)))]),
    ),
  );
}

Widget _grayButton(BuildContext c, String label, VoidCallback onPressed, {IconData? icon}) {
  return FilledButton.tonalIcon(
    onPressed: onPressed,
    icon: icon == null ? const SizedBox.shrink() : Icon(icon, size: 17),
    label: Text(label, maxLines: 1, softWrap: false, style: const TextStyle(fontSize: 13)),
    style: FilledButton.styleFrom(
      backgroundColor: Theme.of(c).colorScheme.surfaceContainerHighest,
      foregroundColor: Theme.of(c).colorScheme.onSurface,
      elevation: 0,
      minimumSize: const Size(0, 44),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
    ),
  );
}



String _when12(Object? value) {
  final parsed = DateTime.tryParse('${value ?? ''}');
  if (parsed == null) return '${value ?? ''}';
  final local = parsed.toLocal();
  final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
  final period = local.hour >= 12 ? _t('مساءً', 'PM') : _t('صباحاً', 'AM');
  return '${local.year}-${local.month.toString().padLeft(2, '0')}-${local.day.toString().padLeft(2, '0')} · ${hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')} $period';
}

class Vehicles extends StatefulWidget implements OwnPageHeader {
  const Vehicles({super.key, required this.session});
  final Session session;
  @override
  State<Vehicles> createState() => _VehiclesState();
}

class _VehiclesState extends State<Vehicles> {
  int page = 1;
  String state = 'all';
  String insurance = 'all';
  String oil = 'all';
  bool archived = false;
  String term = '';
  Timer? searchTimer;
  final searchController = TextEditingController();
  late Future<dynamic> list;
  bool _refreshing = false;
  bool _printing = false;
  // Real staged print progress (same stages as reports): request
  // sent 10%, headers/server done 40%, bytes 40%->100%. The shown
  // number animates up to the real target, never past it.
  double _printTarget = 0;
  double _printShown = 0;
  Timer? _printTimer;
  void _setPrintTarget(double value) {
    final target = value.clamp(0.0, 1.0);
    if (target <= _printTarget) return;
    _printTarget = target;
    _printTimer ??= Timer.periodic(const Duration(milliseconds: 40), (_) {
      if (!mounted) return;
      if (_printShown >= _printTarget) {
        if (_printTarget >= 1) {
          _printTimer?.cancel();
          _printTimer = null;
        }
        return;
      }
      final step = (_printTarget - _printShown) * 0.22;
      setState(() => _printShown =
          (_printShown + (step < 0.004 ? 0.004 : step))
              .clamp(0.0, _printTarget));
    });
  }
  Map<String, String> get _query => {
    'page': '$page',
    'state': state,
    'insurance': insurance,
    'oil': oil,
    'archived': archived ? 'archived' : 'active',
    'q': term,
  };
  String get _queryKey => _query.entries.map((e) => '${e.key}=${e.value}').join('&');
  // Cache-first: show saved vehicles instantly, refresh in the
  // background only when stale, never blank the page with a loader.
  Future<dynamic> load({bool force = false}) async {
    final api = widget.session.api;
    final query = _query;
    final key = _queryKey;
    if (!force) {
      var cached = api.cached('vehicles', query: query);
      if (cached == null) {
        await api.restoreCache('vehicles', query: query);
        cached = api.cached('vehicles', query: query);
      }
      if (cached != null) {
        if (!api.isFresh('vehicles', query: query)) {
          unawaited(
            api
                .refresh('vehicles', query: query)
                .then((value) {
                  if (mounted && _queryKey == key)
                    setState(() => list = Future.value(value));
                })
                .catchError((Object _) {}),
          );
        }
        return cached;
      }
    }
    return api.refresh('vehicles', query: query);
  }
  @override
  void initState() {
    super.initState();
    list = load();
  }

  void reload({bool force = false}) {
    if (force) _refreshing = true;
    final future = load(force: force);
    setState(() => list = future);
    future.whenComplete(() {
      if (mounted && _refreshing) setState(() => _refreshing = false);
    }).ignore();
  }
  @override
  void dispose() {
    _printTimer?.cancel();
    searchTimer?.cancel();
    searchController.dispose();
    super.dispose();
  }
  final Set<String> expandedCards = {};
  Future<void> printPdf() async {
    if (_printing) return;
    setState(() {
      _printing = true;
      _printTarget = 0;
      _printShown = 0;
    });
    _setPrintTarget(0.1);
    try {
      final bytes = await widget.session.api.requestWithProgress('vehicles',
          query: {
            ..._query,
            'format': 'pdf',
            'locale': widget.session.locale,
          }..remove('page'),
          onStage: () => _setPrintTarget(0.4),
          onProgress: (received, total) {
            if (total > 0)
              _setPrintTarget(
                  0.4 + 0.6 * (received / total).clamp(0.0, 1.0));
          });
      _setPrintTarget(1);
      while (mounted && _printShown < 0.999) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      await Future<void>.delayed(const Duration(milliseconds: 400));
      if (!mounted) return;
      await Navigator.of(context).push(InteractivePageRoute(
        builder: (_) => PdfPreview(
            bytes: Uint8List.fromList(bytes), name: 'vehicles.pdf'),
      ));
    } catch (e) {
      if (mounted) notify(context, issue(context, e));
    } finally {
      _printTimer?.cancel();
      _printTimer = null;
      if (mounted)
        setState(() {
          _printing = false;
          _printTarget = 0;
          _printShown = 0;
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: pageHeader(context, 'Vehicles', actions: [
        Padding(
            padding: const EdgeInsetsDirectional.only(end: 12),
            child: Center(
              child: TextButton.icon(
                style: TextButton.styleFrom(
                  backgroundColor: const Color(0xffe7f1ff),
                  foregroundColor: const Color(0xff124984),
                  // Same colours while printing: the button stays
                  // visible with its percent, never faded out.
                  disabledBackgroundColor: const Color(0xffe7f1ff),
                  disabledForegroundColor: const Color(0xff124984),
                  minimumSize: const Size(0, 34),
                  padding: const EdgeInsets.symmetric(horizontal: 11),
                  shape: const StadiumBorder(),
                ),
                onPressed: _printing ? null : printPdf,
                icon: _printing
                    ? SizedBox(
                        width: 17,
                        height: 17,
                        child: CircularProgressIndicator(
                          value: _printShown,
                          strokeWidth: 2,
                          color: const Color(0xff124984),
                          backgroundColor: const Color(0x33124984),
                        ),
                      )
                    : const Icon(Icons.print_outlined, size: 17),
                label: Text(
                    _printing
                        ? latinDigits('${(_printShown * 100).round()}%')
                        : t(context, 'Print PDF'),
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w600)),
              ),
            ),
          ),
      ]),
      body: SafeArea(
        child: FutureBuilder<dynamic>(
    future: list,
    builder: (c, s) {
      if (!s.hasData && s.connectionState != ConnectionState.done)
        return const Padding(
          padding: EdgeInsets.all(16),
          child: Skeleton(rows: 3),
        );
      if (s.hasError)
        return Center(child: TextButton(onPressed: reload, child: Text(issue(c, s.error!))));
      final data = s.data as Json, rows = (data['rows'] as List).cast<Json>();
      final assignedTotal = (data['counts'] as Map? ?? const {}).values.fold<int>(0, (sum, n) => sum + ((n as num?)?.toInt() ?? 0));
      if (!widget.session.admin && assignedTotal == 1 && rows.length == 1)
        return VehicleDetail(session: widget.session, initial: rows.single);
      final theme = Theme.of(c), dark = theme.brightness == Brightness.dark;
      final muted = dark ? theme.colorScheme.onSurfaceVariant : const Color(0xff667085);
      final soft = dark ? theme.colorScheme.surfaceContainerHighest : const Color(0xfff2f4f7);
      final cardSoft = dark ? theme.colorScheme.surfaceContainer : const Color(0xfff8f9fb);
      final border = dark ? theme.colorScheme.outlineVariant : const Color(0xffeaecf0);
      void apply(void Function() change) => setState(() { page = 1; change(); list = load(); });
      Future<void> addVehicle() async {
        if (await showPage<bool>(c, _t('إضافة سيارة', 'Add vehicle'), VehicleForm(session: widget.session, kind: 'new')) == true && mounted) reload(force: true);
      }
      Widget filter(String title, String value, Map<String,String> choices, ValueChanged<String> changed, {String? shortLabel}) => Expanded(child: FilterTabButton(
        label: shortLabel ?? title,
        active: value != 'all',
        height: 46,
        fontSize: 13,
        fontWeight: FontWeight.w400,
        semanticLabel: '$title: ${choices[value] ?? _t('الكل','All')}',
        onTap: () async {
          final picked = await showFilterSheet<String>(c, title: title, options: [for (final e in choices.entries) (e.key, e.value)], selected: {value});
          if (picked != null && mounted) apply(() => changed(picked.isEmpty ? 'all' : picked.first));
        },
      ));
      Widget stat(String k) {
        final selected = k == 'archived' ? archived : (!archived && state == k);
        final late = k == 'late';
        // Brighter dark-mode variants: the light-mode near/late colors are
        // too dark on the dark card backgrounds.
        final accent = !dark ? null : k == 'near' ? const Color(0xfffdb022) : k == 'late' ? const Color(0xfff97066) : null;
        return Expanded(child: Material(
          color: late ? _softColor(c,k) : cardSoft,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(borderRadius: BorderRadius.circular(16), onTap: () => apply(() {
            if (k == 'archived') { archived = !archived; } else { archived = false; state = state == k ? 'all' : k; }
          }), child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: selected ? Border.all(color: _colorFor(c,k), width: 1.4) : null),
            child: Column(children: [
              Text('${k == 'archived' ? (data['archived_count'] ?? 0) : (data['counts'][k] ?? 0)}', maxLines: 1, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: late ? (accent ?? _color(k)) : null)),
              Text(k == 'archived' ? _t('المؤرشفة','Archived') : _states[k]!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, fontWeight: late ? FontWeight.w600 : FontWeight.w400, color: accent ?? (late ? _color(k) : (dark ? muted : const Color(0xff475467))))),
            ]),
          )),
        ));
      }
      Widget metric(String label, String value, bool danger) => Expanded(child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(color: danger ? _softColor(c,'late') : cardSoft, borderRadius: BorderRadius.circular(14)),
        child: Column(children: [
          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: danger ? _colorFor(c,'late') : muted)),
          Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: danger ? _colorFor(c,'late') : null)),
        ]),
      ));
      return RefreshIndicator(
        onRefresh: () async { reload(force: true); await list; },
        child: ListView(
          padding: EdgeInsets.fromLTRB(16, 16, 16, 130 + MediaQuery.paddingOf(c).bottom),
          children: [
            if (!widget.session.api.hasNetworkLink)
              Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(_t('لا يوجد اتصال — دي آخر بيانات محفوظة وممكن تكون قديمة','No connection — showing last saved data, which may be outdated'), textAlign: TextAlign.center)),
            if (widget.session.admin) ...[
              Row(children: [stat('ok'), const SizedBox(width: 8), stat('near'), const SizedBox(width: 8), stat('late'), const SizedBox(width: 8), stat('archived')]),
              const SizedBox(height: 14),
            ],
            Row(children: [
              Expanded(child: SizedBox(height: 48, child: TextField(
                controller: searchController,
                onChanged: (value) {
                  searchTimer?.cancel();
                  searchTimer = Timer(const Duration(milliseconds: 300), () {
                    if (mounted) setState(() { term = value.trim(); page = 1; list = load(); });
                  });
                },
                style: const TextStyle(fontSize: 13),
                decoration: InputDecoration(
                  hintText: _t('ابحث باللوحة أو السيارة أو الموظف','Search by plate, vehicle or employee'),
                  hintStyle: TextStyle(fontSize: 13, color: muted),
                  prefixIcon: Icon(Icons.search, size: 20, color: muted),
                  suffixIcon: term.isEmpty ? null : IconButton(tooltip: _t('مسح البحث','Clear search'), icon: const Icon(Icons.close, size: 18), onPressed: () => setState(() { searchController.clear(); term = ''; page = 1; list = load(); })),
                  filled: false,
                  contentPadding: EdgeInsets.zero,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: border)),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: border)),
                  focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Color(0xff0759ea))),
                ),
              ))),
              if (widget.session.admin) ...[
                const SizedBox(width: 8),
                SizedBox(height: 48, child: FilledButton(onPressed: addVehicle, style: FilledButton.styleFrom(backgroundColor: const Color(0xff0759ea), foregroundColor: Colors.white, elevation: 0, padding: const EdgeInsets.symmetric(horizontal: 20), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))), child: Text(_t('إضافة','Add'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)))),
              ],
            ]),
            if (widget.session.admin) ...[
              const SizedBox(height: 14),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                filter(_t('حالة السيارة','Vehicle status'), state, {'all':_t('الكل','All'),'ok':_t('سليم','OK'),'near':_t('قرب','Near'),'late':_t('متأخر','Late')}, (v) => state = v, shortLabel: _t('حالة السيارة','Status'),),
                const SizedBox(width: 8),
                filter(_t('التأمين','Insurance'), insurance, {'all':_t('الكل','All'),'expired':_t('منتهي','Expired'),'near':_t('قارب','Near'),'valid':_t('ساري','Valid')}, (v) => insurance = v,),
                const SizedBox(width: 8),
                filter(_t('تغيير الزيت','Oil change'), oil, {'all':_t('الكل','All'),'unknown':_t('غير محدد','Not set'),'late':_t('متأخر','Late'),'near':_t('قارب','Near'),'ok':_t('سليم','OK')}, (v) => oil = v, ),
              ]),
            ],
            const SizedBox(height: 14),
            if (_refreshing || s.connectionState != ConnectionState.done)
              const Padding(
                padding: EdgeInsets.only(bottom: 14),
                child: Skeleton(rows: 1),
              ),
            for (final car in rows) ...[
              Material(color: theme.colorScheme.surface, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: border)), child: InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: () async {
                  await showPage(c, widget.session.admin ? '${car['make']} ${car['model']}' : _t('سيارتي','My vehicle'), VehicleDetail(session: widget.session, initial: car, ownHeader: true));
                  if (mounted) reload();
                },
                child: Padding(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12), child: Column(children: [
                  Row(children: [
                    Expanded(child: Text('${car['make']} ${car['model']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700))),
                    const SizedBox(width: 8),
                    PlateBoxes(car['plate']),
                  ]),
                  const SizedBox(height: 10),
                  // The assignee follows the same vehicles-scope gate as
                  // the detail screen: employees (and admins without
                  // the scope) never see the name. Their row stays
                  // balanced with the status pill at the start and the
                  // expand button at the end.
                  Container(padding: const EdgeInsets.only(top: 10), decoration: BoxDecoration(border: Border(top: BorderSide(color: border))), child: Row(children: [
                    if (widget.session.hasScope('vehicles')) ...[
                      Container(width: 36, height: 36, decoration: BoxDecoration(color: soft, borderRadius: BorderRadius.circular(12)), child: Icon(Icons.person_outline, size: 20, color: dark ? theme.colorScheme.onSurfaceVariant : const Color(0xff475467))),
                      const SizedBox(width: 10),
                      Expanded(child: Text('${car['assignee_name'] ?? _t('بدون إسناد','Unassigned')}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500))),
                      const SizedBox(width: 8),
                      _statusPill(c, car),
                    ] else ...[
                      _statusPill(c, car),
                      const Spacer(),
                    ],
                    const SizedBox(width: 8),
                    SizedBox(width: 44, height: 44, child: Material(color: soft, borderRadius: BorderRadius.circular(12), child: InkWell(borderRadius: BorderRadius.circular(12), onTap: () => setState(() { final id = '${car['id']}'; if (!expandedCards.remove(id)) expandedCards.add(id); }), child: Icon(expandedCards.contains('${car['id']}') ? Icons.expand_less : Icons.expand_more, size: 18, color: dark ? theme.colorScheme.onSurface : const Color(0xff344054))))),
                  ])),
                  if (expandedCards.contains('${car['id']}')) ...[
                    const SizedBox(height: 10),
                    Row(children: [
                      metric(_t('العداد الحالي','Current odometer'), '${_num(car['km'])} ${_t('كم','km')}', false),
                      const SizedBox(width: 8),
                      metric(_t('تغيير الزيت القادم','Next oil change'), car['oil_km'] == null ? _t('غير محدد','Not set') : '${_num((car['oil_km'] as num) + (car['oil_interval'] as num))} ${_t('كم','km')}', car['state'] == 'late'),
                    ]),
                  ],
                ])),
              )),
              const SizedBox(height: 14),
            ],
            if (rows.isEmpty)
              Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(widget.session.admin ? _t('لا توجد سيارات مطابقة','No matching vehicles') : _t('لا توجد سيارة مسندة إليك','No vehicle assigned to you')))),
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              if (page > 1) TextButton(onPressed: () { page--; reload(); }, child: Text(_t('السابق','Previous'))),
              if (data['more'] == true) TextButton(onPressed: () { page++; reload(); }, child: Text(_t('التالي','Next'))),
            ]),
          ],
        ),
      );
    },
        ),
      ),
    );
  }
}

class VehicleDetail extends StatefulWidget implements OwnPageHeader {
  const VehicleDetail({
    super.key,
    required this.session,
    required this.initial,
    this.ownHeader = false,
  });
  final Session session;
  final Json initial;
  final bool ownHeader;
  @override
  State<VehicleDetail> createState() => _VehicleDetailState();
}

class _VehicleDetailState extends State<VehicleDetail> {
  late Json car;
  late Future<dynamic> events;
  bool _updating = false;
  int page = 1;
  final Set<String> expanded = {};
  Future<dynamic> load() => widget.session.api.json(
    "vehicles/${car['id']}/events",
    query: {'page': '$page'},
  );
  @override
  void initState() {
    super.initState();
    car = widget.initial;
    events = load();
    widget.session.addListener(_permission);
  }

  void _permission() {
    if (!widget.session.admin &&
        widget.session.user?['has_vehicles'] != true &&
        mounted)
      Navigator.of(context).popUntil((r) => r.isFirst);
  }

  @override
  void dispose() {
    widget.session.removeListener(_permission);
    super.dispose();
  }

  Future<void> form(String kind, [String? event]) async {
    final result = await showFormDialog<bool>(
      context,
      _actions[kind]!,
      VehicleForm(session: widget.session, kind: kind, car: car, event: event),
    );
    if (result != true || !mounted) return;
    setState(() => _updating = true);
    try {
      final updated = await widget.session.api.refresh(
        "vehicles/${car['id']}",
      );
      widget.session.api.updateCachedVehicleRow(
        Map<String, dynamic>.from(updated as Map),
      );
      if (mounted)
        setState(() {
          car = Map<String, dynamic>.from(updated);
          events = load();
          _updating = false;
        });
    } catch (_) {
      if (mounted) setState(() => _updating = false);
      if (mounted) Navigator.pop(context);
    }
  }

  Widget _dataCells(BuildContext c) {
    // VIN/insurance rows follow the server: vehicles-scope managers
    // only; an admin without the scope sees the employee view.
    final admin = widget.session.hasScope('vehicles');
    final theme = Theme.of(c), dark = theme.brightness == Brightness.dark;
    final muted = dark ? theme.colorScheme.onSurfaceVariant : const Color(0xff667085);
    final border = dark ? theme.colorScheme.outlineVariant : const Color(0xffeaecf0);
    final nextOil = car['oil_km'] == null ? null : (car['oil_km'] as num) + (car['oil_interval'] as num);
    final overdue = nextOil != null && car['km'] is num && (car['km'] as num) > nextOil;
    Widget metric(String label, String value, {bool danger = false, String? note}) => Expanded(child: Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: danger ? _softColor(c,'late') : (dark ? theme.colorScheme.surfaceContainer : const Color(0xfff8f9fb)), borderRadius: BorderRadius.circular(16)),
      child: Column(children: [
        Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: danger ? (dark ? _colorFor(c,'late') : const Color(0xff912018)) : muted)),
        Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: danger ? _colorFor(c,'late') : null)),
        if (note != null) Text(note, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: dark ? _colorFor(c,'late') : const Color(0xff912018))),
      ]),
    ));
    String? insuranceBadge() {
      final end = DateTime.tryParse('${car['insurance_end'] ?? ''}');
      if (end == null) return null;
      final now = DateTime.now();
      final days = DateTime(end.year,end.month,end.day).difference(DateTime(now.year,now.month,now.day)).inDays;
      if (days < 0) return _t('منتهي منذ ${-days} يوم','Expired ${-days} days ago');
      if (days == 0) return _t('ينتهي اليوم','Expires today');
      return _t('بعد $days أيام','In $days days');
    }
    final badge = insuranceBadge();
    final rows = <(String,String,String?)>[
      if (admin) ...[
        (_t('المسند إليه','Assignee'), '${car['assignee_name'] ?? _t('بدون إسناد','Unassigned')}', null),
        (_t('رقم الهيكل','VIN'), '${car['vin'] ?? '—'}', null),
        (_t('التأمين','Insurance'), '${car['insurer'] ?? '—'}', null),
        (_t('انتهاء التأمين','Insurance expiry'), '${car['insurance_end'] ?? '—'}', badge),
      ],
      (_t('لون السيارة','Vehicle color'), '${car['color'] ?? '—'}', null),
      (_t('موعد قراءة العداد','Odometer reading due'), '${car['reading_due'] ?? '—'}', null),
    ];
    return Column(children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        metric(_t('العداد الحالي','Current odometer'), '${_num(car['km'])} ${_t('كم','km')}'),
        const SizedBox(width: 8),
        metric(_t('تغيير الزيت القادم','Next oil change'), nextOil == null ? _t('غير محدد','Not set') : '${_num(nextOil)} ${_t('كم','km')}', danger: overdue, note: overdue ? _t('تجاوزه بـ ${_num((car['km'] as num) - nextOil)} كم','Overdue by ${_num((car['km'] as num) - nextOil)} km') : null),
      ]),
      const SizedBox(height: 10),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(border: Border.all(color: border), borderRadius: BorderRadius.circular(18)),
        child: Column(children: [
          for (var i = 0; i < rows.length; i++)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 11),
              decoration: BoxDecoration(border: i == rows.length - 1 ? null : Border(bottom: BorderSide(color: border))),
              child: LayoutBuilder(builder: (c, box) => Row(children: [
                ConstrainedBox(constraints: BoxConstraints(maxWidth: box.maxWidth * 0.45), child: Text(rows[i].$1, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: muted))),
                const SizedBox(width: 12),
                Expanded(child: LayoutBuilder(builder: (c, valueBox) => Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                  if (rows[i].$3 != null) ...[
                    Flexible(child: Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2), decoration: BoxDecoration(color: dark ? const Color(0xff3d2f14) : const Color(0xfffffaeb), borderRadius: BorderRadius.circular(99)), child: Text(rows[i].$3!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: dark ? const Color(0xfffdb022) : const Color(0xff93370d))))),
                    const SizedBox(width: 8),
                  ],
                  ConstrainedBox(constraints: BoxConstraints(maxWidth: rows[i].$3 == null ? valueBox.maxWidth : valueBox.maxWidth * 0.6), child: Text(rows[i].$2, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.end, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600))),
                ]))),
              ])),
            ),
        ]),
      ),
    ]);
  }


  /// Full details of one history record. The server already
  /// returns actor/reviewer names and the event details; the
  /// expanded row used to show only attachments and the admin
  /// reply, so records without either looked like they never
  /// opened.
  Widget _historyDetails(BuildContext c, Json r) {
    final theme = Theme.of(c), dark = theme.brightness == Brightness.dark;
    final muted = dark ? theme.colorScheme.onSurfaceVariant : const Color(0xff667085);
    final d = (r['details'] as Map?)?.cast<String, dynamic>() ?? const {};
    final labels = <String, String>{
      'make': _t('نوع السيارة', 'Make'),
      'model': _t('الموديل', 'Model'),
      'color': _t('لون السيارة', 'Vehicle color'),
      'plate': _t('رقم اللوحة', 'Plate number'),
      'vin': _t('رقم الهيكل', 'VIN'),
      'insurer': _t('شركة التأمين', 'Insurer'),
      'insurance_end': _t('انتهاء التأمين', 'Insurance expiry'),
      'oil_interval': _t('فترة تغيير الزيت (كم)', 'Oil change interval (km)'),
      'oil_notice': _t('تنبيه الزيت قبل (كم)', 'Oil alert before (km)'),
      'insurance_notice': _t('تنبيه التأمين قبل (أيام)', 'Insurance alert before (days)'),
      'km': _t('العداد', 'Odometer'),
      'oil_km': _t('عداد آخر تغيير زيت', 'Last oil change odometer'),
      'from_km': _t('العداد قبل التصحيح', 'Odometer before correction'),
      'from_oil_km': _t('عداد الزيت قبل التصحيح', 'Oil odometer before correction'),
      'category': _t('نوع الصيانة', 'Maintenance type'),
      'other': _t('نوع آخر', 'Other type'),
      'description': _t('التفاصيل', 'Details'),
      'oil_type': _t('نوع الزيت', 'Oil type'),
      'date': _t('التاريخ', 'Date'),
      'cost': _t('التكلفة', 'Cost'),
      'contract': _t('عقد مرفق', 'Contract attached'),
      'contract_replaced': _t('استبدال العقد', 'Contract replaced'),
    };
    String fmt(String key, Object? v) {
      if (v == null || '$v'.isEmpty) return '—';
      if (v is bool) return v ? _t('نعم', 'Yes') : _t('لا', 'No');
      if (key == 'category') return _categories[v] ?? '$v';
      if (const {'km', 'oil_km', 'from_km', 'from_oil_km'}.contains(key))
        return '${_num(v)} ${_t('كم', 'km')}';
      if (v is num) return _num(v);
      return '$v';
    }

    final rows = <(String, String)>[];
    void add(String label, Object? v) {
      if (v != null && '$v'.isNotEmpty) rows.add((label, '$v'));
    }

    add(_t('بواسطة', 'By'), r['actor_name']);
    add(_t('الوقت', 'Time'), _when12(r['created_at']));
    if (r['kind'] == 'assignment') {
      add(_t('من', 'From'), r['from_name'] ?? _t('بدون إسناد', 'Unassigned'));
      add(_t('إلى', 'To'), r['to_name'] ?? _t('بدون إسناد', 'Unassigned'));
    } else if (d['from'] is Map && d['to'] is Map) {
      final from = (d['from'] as Map).cast<String, dynamic>();
      final to = (d['to'] as Map).cast<String, dynamic>();
      for (final key in to.keys) {
        if ('${from[key]}' == '${to[key]}') continue;
        rows.add((
          labels[key] ?? key,
          '${_t('قبل', 'Before')}: ${fmt(key, from[key])} · ${_t('بعد', 'After')}: ${fmt(key, to[key])}',
        ));
      }
      for (final key in d.keys) {
        if (key == 'from' || key == 'to') continue;
        if (labels.containsKey(key)) rows.add((labels[key]!, fmt(key, d[key])));
      }
    } else {
      for (final key in labels.keys) {
        if (d.containsKey(key)) rows.add((labels[key]!, fmt(key, d[key])));
      }
    }
    add(_t('المسند إليه', 'Assignee'), r['assignee_name']);
    add(_t('رد بواسطة', 'Replied by'), r['reviewer_name']);
    if (r['reviewed_at'] != null)
      add(_t('وقت الرد', 'Reply time'), _when12(r['reviewed_at']));
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: dark ? theme.colorScheme.surfaceContainer : const Color(0xfff8f9fb),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          for (final row in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 130,
                    child: Text(row.$1, style: TextStyle(fontSize: 12.5, color: muted)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      row.$2,
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _history(BuildContext c) => FutureBuilder<dynamic>(
        future: events,
        builder: (ctx, s) {
          if (s.hasError && !s.hasData) return Text(issue(c, s.error!));
          if (!s.hasData) return const Skeleton(rows: 2);
          final rows = (s.data as List).cast<Json>();
          if (rows.isEmpty) return Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: Text(_t('لا توجد أحداث بعد', 'No events yet'))),
          );
          return Column(
            children: [
              for (final r in rows)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: Theme.of(c).colorScheme.outlineVariant)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      InkWell(
                        onTap: () => setState(() {
                          if (!expanded.remove('${r['id']}')) expanded.add('${r['id']}');
                        }),
                        child: Row(
                        children: [
                          Expanded(
                            child: Text(_actions[r['kind']] ?? '${r['kind']}',
                                style: const TextStyle(fontWeight: FontWeight.w700)),
                          ),
                          IconButton(
                            tooltip: expanded.contains('${r['id']}') ? _t('طي', 'Collapse') : _t('توسيع', 'Expand'),
                            icon: AnimatedRotation(
                              turns: expanded.contains('${r['id']}') ? .5 : 0,
                              duration: const Duration(milliseconds: 180),
                              child: const Icon(Icons.expand_more),
                            ),
                            onPressed: () => setState(() {
                              if (!expanded.remove('${r['id']}')) expanded.add('${r['id']}');
                            }),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                            decoration: BoxDecoration(
                              color: _softColor(c, r['status'] == 'open' ? 'near' : 'ok'),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(r['status'] == 'open' ? _t('مفتوح', 'Open') : _t('تم', 'Done'),
                                style: TextStyle(
                                    color: _colorFor(c, r['status'] == 'open' ? 'near' : 'ok'),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600)),
                          ),
                        ],
                        ),
                      ),
                      AnimatedSize(
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeInOut,
                        alignment: Alignment.topCenter,
                        child: expanded.contains('${r['id']}')
                            ? _historyDetails(c, r)
                            : const SizedBox(width: double.infinity),
                      ),
                      if (expanded.contains('${r['id']}'))
                        for (final file in (r['files'] as List? ?? const []))
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Builder(builder: (c) {
                            prefetchAppAttachment(widget.session.api, "vehicles/${car['id']}/files/$file");
                            return Align(
                            alignment: Alignment.centerLeft,
                            child: SizedBox(
                              height: 34,
                              child: FilledButton.tonal(
                                onPressed: () => openAppAttachment(
                              c,
                              widget.session.api,
                              "vehicles/${car['id']}/files/$file",
                              _t('المرفق', 'Attachment'),
                                ),
                                style: FilledButton.styleFrom(
                                  backgroundColor: Theme.of(c).colorScheme.surfaceContainerHighest,
                                  foregroundColor: Theme.of(c).colorScheme.onSurface,
                                  elevation: 0,
                                  padding: const EdgeInsets.symmetric(horizontal: 14),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
                                ),
                                child: Text(_t('عرض المرفق', 'View attachment'), style: TextStyle(fontSize: 12)),
                              ),
                            ),
                            );
                          }),
                        ),
                      Text(
                        [
                          _when12(r['created_at']),
                          _categories[r['details']?['category']],
                          r['details']?['other'],
                          r['details']?['description'],
                          if (r['details']?['km'] != null) '${_num(r['details']['km'])} ${_t('كم', 'km')}',
                          r['details']?['oil_type'],
                          if (r['details']?['cost'] != null) '${_t('التكلفة', 'Cost')} ${_num(r['details']['cost'])}',
                        ].where((v) => v != null && '$v'.isNotEmpty).join(' · '),
                      ),
                      if (expanded.contains('${r['id']}') && r['response'] != null)
                        Container(
                          width: double.infinity,
                          margin: const EdgeInsets.only(top: 8),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: _softColor(c, 'ok'),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text('${_t('رد الإدارة', 'Admin reply')}: ${r['response']}'),
                        ),
                      if (widget.session.admin && r['status'] == 'open')
                        _grayButton(c, _t('الرد وإغلاق الطلب', 'Reply and close request'), () => form('review', r['id'])),
                    ],
                  ),
                ),
              Row(
                children: [
                  if (page > 1)
                    TextButton(
                      onPressed: () => setState(() {
                        page--;
                        events = load();
                      }),
                      child: Text(_t('السابق', 'Previous')),
                    ),
                  if (rows.length == 30)
                    TextButton(
                      onPressed: () => setState(() {
                        page++;
                        events = load();
                      }),
                      child: Text(_t('التالي', 'Next')),
                    ),
                ],
              ),
            ],
          );
        },
      );

  int tab = 0;
  @override
  Widget build(BuildContext c) {
    final admin = widget.session.admin;
    final theme = Theme.of(c), dark = theme.brightness == Brightness.dark;
    final soft = dark ? theme.colorScheme.surfaceContainerHighest : const Color(0xfff2f4f7);
    final border = dark ? theme.colorScheme.outlineVariant : const Color(0xffeaecf0);
    final today = DateTime.now().toIso8601String().split('T').first;
    final readingLate = !admin && '${car['reading_due'] ?? ''}'.compareTo(today) <= 0;
    final actions = admin
        ? ['reading','maintenance','fault','accident','oil','assignment']
        : ['reading','maintenance','fault','accident','oil'];
    final icons = <String,IconData>{
      'reading': Icons.speed_outlined,
      'maintenance': Icons.build_outlined,
      'fault': Icons.warning_amber_outlined,
      'accident': Icons.car_crash_outlined,
      'oil': Icons.water_drop_outlined,
      'assignment': Icons.person_add_alt_outlined,
    };
    Widget grayIcon(IconData icon, String tip, VoidCallback press) => SizedBox(width: 44, height: 44, child: Material(color: soft, borderRadius: BorderRadius.circular(12), child: InkWell(borderRadius: BorderRadius.circular(12), onTap: press, child: Tooltip(message: tip, child: Icon(icon, size: 20, color: dark ? theme.colorScheme.onSurface : const Color(0xff344054))))));
    final body = ListView(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 130 + MediaQuery.paddingOf(c).bottom),
      children: [
        if (readingLate)
          Container(width: double.infinity, padding: const EdgeInsets.all(13), margin: const EdgeInsets.only(bottom: 14), decoration: BoxDecoration(color: _softColor(c,'late'), borderRadius: BorderRadius.circular(14)), child: Text('${_t('قراءة العداد مستحقة — كان موعدها','Odometer reading due — was due')} ${car['reading_due']}', style: TextStyle(color: _colorFor(c,'late'), fontWeight: FontWeight.w700))),
        Row(children: [
          Expanded(child: Text("${car['make']} ${car['model']}", maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700))),
          const SizedBox(width: 8),
          _statusPill(c, car),
        ]),
        const SizedBox(height: 12),
        PlateBoxes(car['plate'], large: true),
        if (admin) ...[
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: SizedBox(height: 44, child: FilledButton.tonalIcon(
              onPressed: () => form('edit'),
              icon: const Icon(Icons.edit_outlined, size: 18),
              label: Text(_t('تعديل','Edit'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              style: FilledButton.styleFrom(backgroundColor: soft, foregroundColor: dark ? theme.colorScheme.onSurface : const Color(0xff344054), elevation: 0, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
            ))),
            const SizedBox(width: 8),
            grayIcon(Icons.delete_outline, _t('حذف السيارة','Delete vehicle'), () => form('delete')),
            const SizedBox(width: 8),
            PopupMenuButton<String>(
              tooltip: _t('المزيد','More'),
              elevation: 0,
              color: theme.colorScheme.surface,
              surfaceTintColor: Colors.transparent,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              onSelected: (kind) => form(kind),
              itemBuilder: (context) => [
                PopupMenuItem(value: 'mileage', child: Text(_t('تصحيح العداد','Correct odometer'))),
                PopupMenuItem(value: 'archive', child: Text(car['archived_at'] != null ? _t('إلغاء الأرشفة','Unarchive') : _t('أرشفة السيارة','Archive vehicle'))),
              ],
              child: Container(width: 44, height: 44, decoration: BoxDecoration(color: soft, borderRadius: BorderRadius.circular(12)), child: Icon(Icons.more_horiz, size: 20, color: dark ? theme.colorScheme.onSurface : const Color(0xff344054))),
            ),
          ]),
        ],
        const SizedBox(height: 16),
        LayoutBuilder(builder: (context, box) {
          final tileWidth = (box.maxWidth - 16) / 3;
          return Wrap(spacing: 8, runSpacing: 8, children: [
            for (final action in actions)
              SizedBox(width: tileWidth, height: 80, child: Material(
                color: theme.colorScheme.surface,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: border)),
                child: InkWell(borderRadius: BorderRadius.circular(16), onTap: () => form(action), child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Container(width: 36, height: 36, decoration: BoxDecoration(color: soft, borderRadius: BorderRadius.circular(12)), child: Icon(icons[action], size: 20, color: dark ? theme.colorScheme.onSurfaceVariant : const Color(0xff475467))),
                  const SizedBox(height: 6),
                  Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: Text(action == 'assignment' ? _t('إسناد','Assign') : _actions[action]!, maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500))),
                ])),
              )),
          ]);
        }),
        const SizedBox(height: 16),
        Container(padding: const EdgeInsets.all(4), decoration: BoxDecoration(color: soft, borderRadius: BorderRadius.circular(14)), child: Row(children: [
          for (final item in [(0,_t('البيانات','Details')),(1,_t('السجل','History'))])
            Expanded(child: SizedBox(height: 35, child: FilledButton(
              onPressed: () => setState(() => tab = item.$1),
              style: FilledButton.styleFrom(backgroundColor: tab == item.$1 ? const Color(0xff0759ea) : Colors.transparent, foregroundColor: tab == item.$1 ? Colors.white : (dark ? theme.colorScheme.onSurfaceVariant : const Color(0xff475467)), elevation: 0, padding: EdgeInsets.zero, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11))),
              child: Text(item.$2, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            ))),
        ])),
        const SizedBox(height: 16),
        if (_updating) const Skeleton(rows: 1),
        if (tab == 0) ...[
          _dataCells(c),
          if (admin && car['contract_name'] != null)
            Builder(builder: (c) {
              prefetchAppAttachment(widget.session.api, "vehicles/${car['id']}/contract");
              return Align(alignment: AlignmentDirectional.centerStart, child: TextButton(onPressed: () => openAppAttachment(c, widget.session.api, "vehicles/${car['id']}/contract", car['contract_name']), child: Text(_t('عرض العقد','View contract'))));
            }),
        ] else
          _history(c),
      ],
    );
    if (!widget.ownHeader) return body;
    return Scaffold(
      appBar: pageHeader(c, admin ? '${car['make']} ${car['model']}' : _t('سيارتي','My vehicle'), actions: [
        if (admin) Padding(padding: const EdgeInsets.all(6), child: SizedBox(width: 44, height: 44, child: IconButton(tooltip: _t('إعدادات السيارة','Vehicle settings'), onPressed: () => form('settings'), icon: const Icon(Icons.settings_outlined, color: Colors.white)))),
      ]),
      body: SafeArea(child: body),
    );
  }
}

class VehicleForm extends StatefulWidget {
  const VehicleForm({
    super.key,
    required this.session,
    required this.kind,
    this.car,
    this.event,
  });
  final Session session;
  final String kind;
  final Json? car;
  final String? event;
  @override
  State<VehicleForm> createState() => _VehicleFormState();
}

class _VehicleFormState extends State<VehicleForm> {
  final formKey = GlobalKey<FormState>(), requestId = const Uuid().v4();
  final Json values = {};
  final Map<String, TextEditingController> _dateControllers = {};
  String get kind => widget.kind;
  List<PlatformFile> files = [];
  bool saving = false;
  late String category;
  String? assignee;
  bool _confirmMatches = false;
  String assigneeLabel = _t('بدون إسناد', 'Unassigned');
  @override
  void initState() {
    super.initState();
    category = 'tires';
    assignee = widget.car?['assignee'];
    assigneeLabel = widget.car?['assignee_name'] ?? assigneeLabel;
  }

  @override
  void dispose() {
    for (final controller in _dateControllers.values) controller.dispose();
    super.dispose();
  }
  Widget field(
    String key,
    String title, {
    bool number = false,
    bool required = true,
    Object? initial,
    bool date = false,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: TextFormField(
      key: ValueKey(key),
      controller: date ? _dateControllers.putIfAbsent(key, () => TextEditingController(text: initial?.toString() ?? '')) : null,
      initialValue: date ? null : initial?.toString(),
      readOnly: date,
      onTap: date
          ? () async {
              final controller = _dateControllers[key]!;
              final current = DateTime.tryParse(controller.text) ?? DateTime.now();
              final picked = await showLatinDatePicker(
                context,
                initialDate: current,
                firstDate: DateTime(2000),
                lastDate: DateTime(2100),
              );
              if (picked != null)
                controller.text =
                    '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
            }
          : null,
      decoration: InputDecoration(labelText: title),
      keyboardType: number
          ? const TextInputType.numberWithOptions(decimal: true)
          : null,
      validator: (v) {
        if ((v ?? '').trim().isEmpty) return required ? _t('مطلوب', 'Required') : null;
        if (number && num.tryParse(v!) == null) return _t('أدخل رقمًا', 'Enter a number');
        return null;
      },
      onSaved: (v) => values[key] = number ? num.tryParse(v ?? '') : v?.trim(),
    ),
  );
  Future<void> pick() async {
    final picked = await pickAttachmentFiles(
      context,
      allowMultiple: ['fault', 'accident'].contains(kind),
      extensions: [
        'jpg',
        'jpeg',
        'png',
        'webp',
        if (['new', 'oil'].contains(kind)) 'pdf',
      ],
    );
    if (picked != null && mounted) {
      if (picked.length > 4 ||
          picked.fold<int>(0, (a, f) => a + f.size) > 3200000) {
        notify(context, _t('أقصى حجم إجمالي 3.2 ميجابايت', 'Max total size 3.2 MB'));
        return;
      }
      setState(() => files = picked);
    }
  }

  Future<void> person() async {
    final p = await showPage<Json>(
      context,
      _t('اختيار المسند إليه', 'Select assignee'),
      VehiclePeople(api: widget.session.api),
    );
    if (p != null && mounted)
      setState(() {
        assignee = p['id'];
        assigneeLabel = p['name'];
      });
  }

  Future<void> submit() async {
    if (saving || !formKey.currentState!.validate()) return;
    formKey.currentState!.save();
    if (['reading', 'oil'].contains(kind) && files.isEmpty) {
      notify(context, _t('أرفق صورة العداد أو الفاتورة', 'Attach odometer photo or invoice'));
      return;
    }
    setState(() => saving = true);
    try {
      final attachments = files.map((f) {
        final mime = switch (f.extension?.toLowerCase()) {
          'pdf' => 'application/pdf',
          'webp' => 'image/webp',
          'png' => 'image/png',
          _ => 'image/jpeg',
        };
        return {
          'name': f.name,
          'mime': mime,
          'data': 'data:$mime;base64,${base64Encode(f.bytes!)}',
        };
      }).toList();
      final base = "vehicles/${widget.car?['id']}",
          path = switch (kind) {
            'new' => 'vehicles',
            'assignment' || 'review' || 'settings' || 'edit' || 'delete' || 'mileage' || 'archive' => '$base/$kind',
            _ => '$base/events',
          };
      final payload = <String, dynamic>{
        ...values,
        'id': requestId,
        'kind': kind,
        'assignee': assignee,
        'event': widget.event,
        if (kind == 'maintenance') 'category': category,
        'files': attachments,
        if (['new', 'edit'].contains(kind) && attachments.isNotEmpty)
          'contract': attachments.first,
        if (kind == 'archive') 'archived': widget.car?['archived_at'] == null,
      };
      await widget.session.api.json(path, method: 'POST', body: payload);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) notify(context, issue(context, e));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext c) { return Form(
    key: formKey,
    child: ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        if (kind == 'edit') ...[
          field('make', _t('نوع السيارة', 'Make'), initial: widget.car?['make']),
          field('model', _t('الموديل', 'Model'), initial: widget.car?['model']),
          field('color', _t('لون السيارة', 'Vehicle color'), required: false, initial: widget.car?['color']),
          field('plate', _t('رقم اللوحة', 'Plate number'), initial: widget.car?['plate']),
          field('vin', _t('رقم الهيكل', 'VIN'), initial: widget.car?['vin']),
        ],
        if (kind == 'mileage') ...[
          field('km', _t('قراءة العداد الصحيحة', 'Correct odometer reading'), number: true, initial: widget.car?['km']),
          field('oil_km', _t('عداد آخر تغيير زيت', 'Odometer at last oil change'), number: true, required: false, initial: widget.car?['oil_km']),
        ],
        if (kind == 'delete') ...[
          Text(_t('حذف نهائي لا يمكن التراجع عنه، وسيُحذف سجل السيارة ومرفقاتها. اكتب رقم اللوحة في المربعات للتأكيد.', 'Permanent deletion cannot be undone; history and attachments will be deleted. Type the plate in the boxes to confirm.')),
          SizedBox(height: 12),
          PlateConfirmInput(
            plate: '${widget.car?['plate'] ?? ''}',
            onChanged: (value, matches) {
              values['confirm_plate'] = value;
              if (matches != _confirmMatches)
                setState(() => _confirmMatches = matches);
            },
          ),
          SizedBox(height: 10),
        ],
        if (kind == 'archive')
          Text(widget.car?['archived_at'] != null
              ? _t('إلغاء أرشفة السيارة وإعادتها للقوائم؟', 'Unarchive this vehicle and return it to lists?')
              : _t('أرشفة السيارة وإخفاؤها من القوائم والتنبيهات؟', 'Archive this vehicle and hide it from lists and alerts?')),
        if (kind == 'new') ...[
          field('make', _t('نوع السيارة', 'Make')),
          field('model', _t('الموديل', 'Model')),
          field('color', _t('لون السيارة', 'Vehicle color'), required: false),
          field('plate', _t('رقم اللوحة', 'Plate number')),
          field('vin', _t('رقم الهيكل', 'VIN')),
          field('km', _t('العداد الحالي', 'Current odometer'), number: true),
          field(
            'oil_km',
            _t('عداد آخر تغيير معروف', 'Last known change odometer'),
            number: true,
            required: false,
          ),
        ],
        if (['new', 'settings'].contains(kind)) ...[
          field('insurer', _t('شركة التأمين', 'Insurer'), initial: widget.car?['insurer']),
          field(
            'insurance_end',
            _t('انتهاء التأمين', 'Insurance expiry'),
            date: true,
            initial: widget.car?['insurance_end'],
          ),
          field(
            'oil_interval',
            _t('فترة تغيير الزيت بالكيلومتر', 'Oil change interval (km)'),
            number: true,
            initial: widget.car?['oil_interval'] ?? 5000,
          ),
        ],
        if (['new', 'settings'].contains(kind)) ...[
          field(
            'oil_notice',
            _t('تنبيه الزيت قبل (كم)', 'Oil alert before (km)'),
            number: true,
            initial: widget.car?['oil_notice'] ?? 200,
          ),
          field(
            'insurance_notice',
            _t('تنبيه التأمين قبل (أيام)', 'Insurance alert before (days)'),
            number: true,
            initial: widget.car?['insurance_notice'] ?? 30,
          ),
        ],
        if (['assignment', 'new'].contains(kind))
          ListTile(
            title: Text(_t('المسند إليه', 'Assignee')),
            subtitle: Text(assigneeLabel),
            trailing: const Icon(Icons.person_search),
            onTap: person,
          ),
        if (['reading', 'oil'].contains(kind))
          field('km', _t('العداد', 'Odometer'), number: true),
        if (kind == 'oil') ...[
          field('date', _t('تاريخ التغيير', 'Change date'), date: true, initial: DateTime.now().toIso8601String().split('T').first),
          field('oil_type', _t('نوع الزيت', 'Oil type')),
          field('cost', _t('التكلفة', 'Cost'), number: true),
        ],
        if (kind == 'maintenance') ...[
          DropdownButton<String>(
            value: category,
            items: [
              for (final k in _categories.keys)
                DropdownMenuItem(value: k, child: Text(_categories[k]!)),
            ],
            onChanged: (s) => setState(() => category = s!),
          ),
          if (category == 'other') field('other', _t('نوع الصيانة الآخر', 'Other maintenance type')),
        ],
        if (['maintenance', 'fault', 'accident'].contains(kind))
          field('description', _t('التفاصيل', 'Details')),
        if (kind == 'review') field('response', _t('رد الإدارة', 'Admin reply')),
        if ([
          'new',
          'reading',
          'oil',
          'fault',
          'accident',
          'maintenance',
          'edit',
        ].contains(kind))
          OutlinedButton.icon(
            onPressed: pick,
            icon: const Icon(Icons.attach_file),
            label: Text(
              files.isNotEmpty
                  ? files.map((f) => f.name).join('، ')
                  : switch (kind) {
                      'new' || 'edit' => _t('عقد السيارة (اختياري)', 'Vehicle contract (optional)'),
                      'reading' => _t('صورة العداد', 'Odometer photo'),
                      'oil' => _t('فاتورة الزيت', 'Oil invoice'),
                      _ => _t('إرفاق صور', 'Attach photos'),
                    },
            ),
          ),
        FilledButton(
          onPressed: saving || (kind == 'delete' && !_confirmMatches) ? null : submit,
          child: Text(saving ? (Localizations.localeOf(c).languageCode == 'ar' ? 'جارٍ الحفظ…' : 'Saving…') : (Localizations.localeOf(c).languageCode == 'ar' ? 'حفظ' : 'Save')),
        ),
      ],
    ),
  );
  }
}

class VehiclePeople extends StatefulWidget {
  const VehiclePeople({super.key, required this.api});
  final Api api;
  @override
  State<VehiclePeople> createState() => _VehiclePeopleState();
}

class _VehiclePeopleState extends State<VehiclePeople> {
  late Future<dynamic> people;
  Future<dynamic> search(String q) =>
      widget.api.uncachedJson('vehicles/people', query: {'q': q});
  @override
  void initState() {
    super.initState();
    people = search('');
  }

  @override
  Widget build(BuildContext c) { return Column(
    children: [
      TextField(
        decoration: InputDecoration(labelText: _t('بحث بالاسم', 'Search by name')),
        onSubmitted: (q) => setState(() => people = search(q)),
      ),
      ListTile(
        title: Text(_t('بدون إسناد', 'Unassigned')),
        onTap: () => Navigator.pop(c, {'id': null, 'name': _t('بدون إسناد', 'Unassigned')}),
      ),
      Expanded(
        child: FutureBuilder<dynamic>(
          future: people,
          builder: (c, s) {
            if (s.hasError) return Text(issue(c, s.error!));
            if (!s.hasData)
              return const Center(child: CircularProgressIndicator());
            return ListView(
              children: [
                for (final p in s.data)
                  ListTile(
                    title: Text(p['name']),
                    onTap: () => Navigator.pop(c, p),
                  ),
              ],
            );
          },
        ),
      ),
    ],
  );
  }
}
