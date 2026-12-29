import 'dart:math' as math;

import 'package:flutter/cupertino.dart'
    show CupertinoPicker, FixedExtentScrollController;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart'
    show SpringDescription, SpringSimulation;
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:native_glass_navbar/native_glass_navbar.dart';

import '../data/api.dart';
import '../i18n.dart';
import 'interactive_page_route.dart';
import 'service_icon.dart';

String latinDigits(String value) => String.fromCharCodes(
  value.runes.map((rune) {
    if (rune >= 0x0660 && rune <= 0x0669) return rune - 0x0660 + 0x30;
    if (rune >= 0x06f0 && rune <= 0x06f9) return rune - 0x06f0 + 0x30;
    return rune;
  }),
);

/// A full-width row with a native glass switch; tapping the row
/// toggles it, like the SwitchListTile it replaces.
class GlassSwitchTile extends StatelessWidget {
  const GlassSwitchTile({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
  });
  final String title;
  final bool value;
  final ValueChanged<bool>? onChanged;
  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onChanged == null ? null : () => onChanged!(!value),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Row(
        children: [
          Expanded(
            child: onChanged == null
                ? Text(title)
                : ExcludeSemantics(child: Text(title)),
          ),
          GlassSwitch(value: value, onChanged: onChanged, semanticLabel: title),
        ],
      ),
    ),
  );
}

const _monthsAr = [
  'يناير',
  'فبراير',
  'مارس',
  'أبريل',
  'مايو',
  'يونيو',
  'يوليو',
  'أغسطس',
  'سبتمبر',
  'أكتوبر',
  'نوفمبر',
  'ديسمبر',
];
const _monthsEn = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];
const _daysAr = [
  'الاثنين',
  'الثلاثاء',
  'الأربعاء',
  'الخميس',
  'الجمعة',
  'السبت',
  'الأحد',
];
const _daysEn = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

Widget _wheelSheet(
  BuildContext context, {
  required String title,
  required Widget wheels,
  required String confirmLabel,
  required VoidCallback onConfirm,
}) {
  return SafeArea(
    top: false,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 44,
            height: 5,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.outlineVariant,
              borderRadius: BorderRadius.circular(999),
            ),
          ),
          const SizedBox(height: 18),
          Text(
            title,
            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          SizedBox(height: 250, child: wheels),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: onConfirm,
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xff0759ea),
                foregroundColor: Colors.white,
                elevation: 0,
                minimumSize: const Size(0, 56),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
              ),
              child: Text(
                confirmLabel,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

Widget _wheel(
  BuildContext context, {
  Key? key,
  required int count,
  required int initial,
  required String Function(int) label,
  required ValueChanged<int> onChanged,
  int flex = 1,
}) {
  return Expanded(
    key: key,
    flex: flex,
    child: CupertinoPicker(
      scrollController: FixedExtentScrollController(initialItem: initial),
      itemExtent: 46,
      magnification: 1.08,
      squeeze: 1.05,
      selectionOverlay: Container(
        margin: const EdgeInsets.symmetric(horizontal: 4),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest
              .withValues(alpha: .45),
          borderRadius: BorderRadius.circular(14),
        ),
      ),
      onSelectedItemChanged: onChanged,
      children: [
        for (var i = 0; i < count; i++)
          Center(
            child: Text(
              label(i),
              style: TextStyle(
                fontSize: 20,
                fontFamily: Theme.of(context).textTheme.bodyMedium?.fontFamily,
              ),
            ),
          ),
      ],
    ),
  );
}

Future<DateTime?> showLatinDatePicker(
  BuildContext context, {
  required DateTime initialDate,
  required DateTime firstDate,
  required DateTime lastDate,
}) {
  var selected = initialDate.isBefore(firstDate)
      ? firstDate
      : (initialDate.isAfter(lastDate) ? lastDate : initialDate);
  return showModalBottomSheet<DateTime>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (sheetContext) => StatefulBuilder(
      builder: (context, setState) {
        final ar = Localizations.localeOf(context).languageCode == 'ar';
        final months = ar ? _monthsAr : _monthsEn;
        final weekdays = ar ? _daysAr : _daysEn;
        final years = [for (var y = firstDate.year; y <= lastDate.year; y++) y];
        final daysInMonth = DateTime(selected.year, selected.month + 1, 0).day;
        void update(DateTime value) {
          var next = value;
          if (next.isBefore(firstDate)) next = firstDate;
          if (next.isAfter(lastDate)) next = lastDate;
          setState(() => selected = next);
        }

        return _wheelSheet(
          context,
          title:
              '${weekdays[selected.weekday - 1]}، ${selected.day} ${months[selected.month - 1]}',
          confirmLabel: ar ? 'اختيار التاريخ' : 'Select date',
          onConfirm: () => Navigator.pop(sheetContext, selected),
          wheels: Directionality(
            textDirection: TextDirection.ltr,
            child: Row(
              children: [
                _wheel(
                  context,
                  count: years.length,
                  initial: years.indexOf(selected.year),
                  label: (i) => '${years[i]}',
                  onChanged: (i) => update(
                    DateTime(
                      years[i],
                      selected.month,
                      selected.day >
                              DateTime(years[i], selected.month + 1, 0).day
                          ? DateTime(years[i], selected.month + 1, 0).day
                          : selected.day,
                    ),
                  ),
                ),
                _wheel(
                  context,
                  count: 12,
                  initial: selected.month - 1,
                  flex: 2,
                  label: (i) => months[i],
                  onChanged: (i) => update(
                    DateTime(
                      selected.year,
                      i + 1,
                      selected.day > DateTime(selected.year, i + 2, 0).day
                          ? DateTime(selected.year, i + 2, 0).day
                          : selected.day,
                    ),
                  ),
                ),
                _wheel(
                  context,
                  count: daysInMonth,
                  initial: selected.day - 1,
                  label: (i) => '${i + 1}',
                  onChanged: (i) =>
                      update(DateTime(selected.year, selected.month, i + 1)),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

Future<DateTimeRange?> showLatinDateRangePicker(
  BuildContext context, {
  required DateTimeRange initialDateRange,
  required DateTime firstDate,
  required DateTime lastDate,
}) async {
  final start = await showLatinDatePicker(
    context,
    initialDate: initialDateRange.start,
    firstDate: firstDate,
    lastDate: lastDate,
  );
  if (start == null || !context.mounted) return null;
  final end = await showLatinDatePicker(
    context,
    initialDate: initialDateRange.end.isBefore(start)
        ? start
        : initialDateRange.end,
    firstDate: start,
    lastDate: lastDate,
  );
  if (end == null) return null;
  return DateTimeRange(start: start, end: end);
}

Future<TimeOfDay?> showLatinTimePicker(
  BuildContext context, {
  required TimeOfDay initialTime,
}) {
  var hour12 = initialTime.hour % 12 == 0 ? 12 : initialTime.hour % 12;
  var minute = initialTime.minute;
  var pm = initialTime.hour >= 12;
  return showModalBottomSheet<TimeOfDay>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (sheetContext) => StatefulBuilder(
      builder: (context, setState) {
        final ar = Localizations.localeOf(context).languageCode == 'ar';
        final label =
            '${hour12.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')} ${ar ? (pm ? 'مساءً' : 'صباحاً') : (pm ? 'PM' : 'AM')}';
        return _wheelSheet(
          context,
          title: label,
          confirmLabel: ar ? 'اختيار الوقت' : 'Select time',
          onConfirm: () => Navigator.pop(
            sheetContext,
            TimeOfDay(
              hour: pm ? hour12 % 12 + 12 : hour12 % 12,
              minute: minute,
            ),
          ),
          wheels: Directionality(
            textDirection: TextDirection.ltr,
            child: Row(
              children: [
                if (ar)
                  _wheel(
                    context,
                    count: 2,
                    initial: pm ? 1 : 0,
                    label: (i) => i == 0 ? 'صباحاً' : 'مساءً',
                    onChanged: (i) => setState(() => pm = i == 1),
                  ),
                _wheel(
                  context,
                  count: 12,
                  initial: hour12 - 1,
                  label: (i) => (i + 1).toString().padLeft(2, '0'),
                  onChanged: (i) => setState(() => hour12 = i + 1),
                ),
                const Text(
                  ':',
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
                ),
                _wheel(
                  context,
                  count: 60,
                  initial: minute,
                  label: (i) => i.toString().padLeft(2, '0'),
                  onChanged: (i) => setState(() => minute = i),
                ),
                if (!ar)
                  _wheel(
                    context,
                    count: 2,
                    initial: pm ? 1 : 0,
                    label: (i) => i == 0 ? 'AM' : 'PM',
                    onChanged: (i) => setState(() => pm = i == 1),
                  ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

Future<DateTime?> showMonthYearPicker(
  BuildContext context, {
  required DateTime initial,
  required DateTime first,
  required DateTime last,
}) {
  var selected = DateTime(initial.year, initial.month);
  if (selected.isAfter(DateTime(last.year, last.month)))
    selected = DateTime(last.year, last.month);
  if (selected.isBefore(DateTime(first.year, first.month)))
    selected = DateTime(first.year, first.month);
  return showModalBottomSheet<DateTime>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (sheetContext) => StatefulBuilder(
      builder: (context, setState) {
        final ar = Localizations.localeOf(context).languageCode == 'ar';
        final months = ar ? _monthsAr : _monthsEn;
        final years = [for (var y = first.year; y <= last.year; y++) y];
        final maxMonth = selected.year == last.year ? last.month : 12;
        final minMonth = selected.year == first.year ? first.month : 1;
        void update(int year, int month) {
          var m = month;
          if (year == last.year && m > last.month) m = last.month;
          if (year == first.year && m < first.month) m = first.month;
          setState(() => selected = DateTime(year, m));
        }

        return _wheelSheet(
          context,
          title: '${months[selected.month - 1]} ${selected.year}',
          confirmLabel: ar ? 'اختيار الشهر' : 'Select month',
          onConfirm: () => Navigator.pop(sheetContext, selected),
          wheels: Directionality(
            textDirection: TextDirection.ltr,
            child: Row(
              children: [
                _wheel(
                  context,
                  count: years.length,
                  initial: years.indexOf(selected.year),
                  label: (i) => '${years[i]}',
                  onChanged: (i) => update(years[i], selected.month),
                ),
                _wheel(
                  context,
                  key: ValueKey(selected.year),
                  count: maxMonth - minMonth + 1,
                  initial: selected.month - minMonth,
                  flex: 2,
                  label: (i) => months[minMonth + i - 1],
                  onChanged: (i) => update(selected.year, minMonth + i),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

abstract interface class OwnPageHeader {}

class AdminLayout extends InheritedWidget {
  const AdminLayout({super.key, required this.enabled, required super.child});
  final bool enabled;
  @override
  bool updateShouldNotify(AdminLayout oldWidget) =>
      oldWidget.enabled != enabled;
}

PreferredSizeWidget pageHeader(
  BuildContext context,
  String title, {
  List<Widget> actions = const [],
}) {
  final admin =
      context.dependOnInheritedWidgetOfExactType<AdminLayout>()?.enabled ??
      false;
  final actionsBeforeTitle =
      admin &&
      Directionality.of(context) == TextDirection.ltr &&
      actions.isNotEmpty;
  final heading = Text(
    t(context, title),
    textAlign: TextAlign.start,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
  );
  return AppBar(
    title: actionsBeforeTitle
        ? Row(
            children: [
              ...actions,
              Expanded(child: heading),
            ],
          )
        : heading,
    actions: actionsBeforeTitle ? null : actions,
    toolbarHeight: 64,
    titleTextStyle: TextStyle(
      fontFamily: Theme.of(context).textTheme.bodyMedium?.fontFamily,
      fontSize: 16,
      fontWeight: FontWeight.w400,
      color: Colors.white,
    ),
    backgroundColor: const Color(0xff0759ea),
    foregroundColor: Colors.white,
    elevation: 0,
    scrolledUnderElevation: 0,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
    ),
  );
}

Future<T?> showFormDialog<T>(
  BuildContext context,
  String title,
  Widget child,
) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
  ),
  builder: (c) {
    // Keyboard-aware: the sheet shrinks to the visible area
    // above the keyboard instead of sliding under it.
    final height = math
        .min(
          620.0,
          (MediaQuery.sizeOf(c).height - MediaQuery.viewInsetsOf(c).bottom) *
              .92,
        )
        .clamp(240.0, 620.0)
        .toDouble();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(c).bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: height),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 44,
              height: 5,
              decoration: BoxDecoration(
                color: Theme.of(c).colorScheme.outlineVariant,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(18, 10, 8, 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      t(c, title),
                      style: Theme.of(c).textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: () => Navigator.pop(c),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            Flexible(fit: FlexFit.loose, child: child),
          ],
        ),
      ),
    );
  },
);

Future<Set<T>?> showFilterSheet<T>(
  BuildContext context, {
  required String title,
  required List<(T, String)> options,
  required Set<T> selected,
  bool multiple = false,
}) => showModalBottomSheet<Set<T>>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
  ),
  builder: (c) {
    var temp = {...selected};
    return StatefulBuilder(
      builder: (c, setSheet) {
        final screen = MediaQuery.sizeOf(c).height;
        final content = 150.0 + options.length * 52;
        // Sized to content (Mohamed): a 2-option sheet no longer
        // reserves 40% of the screen of empty space.
        final height = content.clamp(240.0, screen * .85).toDouble();
        final theme = Theme.of(c);
        return SizedBox(
          height: height,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
            child: Column(
              children: [
                Container(
                  width: 44,
                  height: 5,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.outlineVariant,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        t(c, title),
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: () => Navigator.pop(c),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Expanded(
                  child: ListView.builder(
                    itemCount: options.length,
                    itemBuilder: (c, index) {
                      final option = options[index];
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Material(
                          color: temp.contains(option.$1)
                              ? theme.colorScheme.surfaceContainerHighest
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(12),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () => setSheet(() {
                              if (multiple) {
                                if (!temp.remove(option.$1))
                                  temp.add(option.$1);
                              } else
                                temp = {option.$1};
                            }),
                            child: SizedBox(
                              height: 48,
                              child: Row(
                                children: [
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      option.$2,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 14),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Icon(
                                    multiple
                                        ? (temp.contains(option.$1)
                                              ? Icons.check_box
                                              : Icons.check_box_outline_blank)
                                        : (temp.contains(option.$1)
                                              ? Icons.radio_button_checked
                                              : Icons.radio_button_unchecked),
                                    size: 20,
                                    color: temp.contains(option.$1)
                                        ? (theme.brightness == Brightness.dark
                                              ? const Color(0xff84adff)
                                              : const Color(0xff0759ea))
                                        : theme.colorScheme.onSurfaceVariant,
                                  ),
                                  const SizedBox(width: 12),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.tonal(
                        onPressed: () => setSheet(() => temp = {}),
                        style: resetButtonStyle(c),
                        child: Text(t(c, 'Reset')),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton(
                        onPressed: () => Navigator.pop(c, temp),
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xff0759ea),
                          foregroundColor: Colors.white,
                          elevation: 0,
                          minimumSize: const Size(0, 48),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: Text(t(c, 'Apply')),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  },
);

/// Filter tab button: outlined with the title inside by default; filled
/// blue with a white count badge when a filter is active.
class FilterTabButton extends StatelessWidget {
  const FilterTabButton({
    super.key,
    required this.label,
    required this.active,
    required this.onTap,
    this.count,
    this.icon,
    this.height = 44,
    this.fontSize = 12,
    this.fontWeight = FontWeight.w600,
    this.semanticLabel,
  });
  final String label;
  final bool active;
  final VoidCallback onTap;
  final int? count;
  final IconData? icon;
  final double height, fontSize;
  final FontWeight fontWeight;
  final String? semanticLabel;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), dark = theme.brightness == Brightness.dark;
    final fg = active
        ? Colors.white
        : (dark ? theme.colorScheme.onSurface : const Color(0xff344054));
    return Semantics(
      button: true,
      label: semanticLabel ?? label,
      child: Material(
        color: active ? const Color(0xff0759ea) : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: active
                ? const Color(0xff0759ea)
                : (dark
                      ? theme.colorScheme.outlineVariant
                      : const Color(0xffd0d5dd)),
            width: 1.0,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: LayoutBuilder(
            builder: (context, constraints) => SizedBox(
              height: height,
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: height > 44 ? 10 : 12,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (icon != null) ...[
                      Icon(icon, size: 18, color: fg),
                      const SizedBox(width: 6),
                    ],
                    if (constraints.hasBoundedWidth)
                      Flexible(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: fontSize,
                            fontWeight: fontWeight,
                            color: fg,
                          ),
                        ),
                      )
                    else
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 220),
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: fontSize,
                            fontWeight: fontWeight,
                            color: fg,
                          ),
                        ),
                      ),
                    if (active && count != null && count! > 0) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          latinDigits('$count'),
                          maxLines: 1,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: Color(0xff0759ea),
                            height: 1.5,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(width: 6),
                    Icon(Icons.expand_more, size: 14, color: fg),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class FlatActionButton extends StatelessWidget {
  const FlatActionButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
  });
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(13),
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(13),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 19, color: theme.colorScheme.primary),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.title, this.height = 220});
  final String title;
  final double? height;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      height: height,
      child: Center(
        heightFactor: 1,
        child: Semantics(
          label: title,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: (height ?? 200) <= 146 ? 52 : 80,
                child: FittedBox(
                  child: SizedBox(
                    width: 100,
                    height: 94,
                    child: CustomPaint(
                      painter: _EmptyStatePainter(
                        theme.brightness == Brightness.dark,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                title,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant.withValues(
                    alpha: .72,
                  ),
                  fontWeight: FontWeight.w400,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyStatePainter extends CustomPainter {
  const _EmptyStatePainter(this.dark);
  final bool dark;
  @override
  void paint(Canvas canvas, Size size) {
    final outline = dark ? const Color(0xff505860) : const Color(0xffd9dfe4);
    final fill = dark ? const Color(0xff282d32) : const Color(0xfff7f8f9);
    final line = dark ? const Color(0xff3c4349) : const Color(0xffe6eaed);
    final page = RRect.fromRectAndRadius(
      const Rect.fromLTWH(18, 7, 54, 69),
      const Radius.circular(9),
    );
    canvas.drawRRect(page, Paint()..color = fill);
    canvas.drawRRect(
      page,
      Paint()
        ..color = outline
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    final strokes = Paint()
      ..color = line
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(const Offset(28, 23), const Offset(59, 23), strokes);
    canvas.drawLine(const Offset(28, 32), const Offset(54, 32), strokes);
    canvas.drawLine(const Offset(28, 41), const Offset(48, 41), strokes);
    final glass = Paint()
      ..color = dark ? const Color(0xff30363c) : const Color(0xffeef1f3);
    final glassOutline = Paint()
      ..color = outline
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4;
    canvas.drawCircle(const Offset(63, 57), 16, glass);
    canvas.drawCircle(const Offset(63, 57), 16, glassOutline);
    canvas.drawLine(
      const Offset(74, 69),
      const Offset(85, 80),
      Paint()
        ..color = outline
        ..strokeWidth = 6
        ..strokeCap = StrokeCap.round,
    );
    final mark = TextPainter(
      text: TextSpan(
        text: '?',
        style: TextStyle(
          color: dark ? const Color(0xff8e979f) : const Color(0xffaeb7bf),
          fontSize: 19,
          fontWeight: FontWeight.w600,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    mark.paint(canvas, const Offset(57, 46));
  }

  @override
  bool shouldRepaint(covariant _EmptyStatePainter oldDelegate) =>
      oldDelegate.dark != dark;
}

Future<T?> showPage<T>(BuildContext context, String title, Widget child) =>
    Navigator.of(context).push<T>(
      InteractivePageRoute<T>(
        builder: (routeContext) => child is OwnPageHeader
            ? child
            : Scaffold(
                appBar: pageHeader(routeContext, title),
                body: SafeArea(child: child),
              ),
      ),
    );

class Panel extends StatelessWidget {
  const Panel({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Material(
      color: Theme.of(context).colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: Theme.of(context).dividerColor),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    ),
  );
}

class HeaderAddButton extends StatelessWidget {
  const HeaderAddButton({
    super.key,
    required this.label,
    required this.onPressed,
  });
  final String label;
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.only(end: 12),
    child: Center(
      child: TextButton.icon(
        style: TextButton.styleFrom(
          backgroundColor: const Color(0xffe7f1ff),
          foregroundColor: const Color(0xff124984),
          minimumSize: const Size(0, 34),
          padding: const EdgeInsets.symmetric(horizontal: 11),
          shape: const StadiumBorder(),
        ),
        onPressed: onPressed,
        icon: const ServiceIcon(
          ServiceSymbol.plus,
          color: Color(0xff124984),
          size: 16,
        ),
        label: Text(
          t(context, label),
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
      ),
    ),
  );
}

class Pane extends StatelessWidget {
  const Pane({
    super.key,
    required this.children,
    this.onRefresh,
    this.emptyTitle,
    this.padding,
  }) : itemCount = null,
       itemBuilder = null;
  // Lazy variant for long lists: rows build only as they scroll
  // into view instead of the whole list up front.
  const Pane.builder({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    this.onRefresh,
    this.emptyTitle,
    this.padding,
  }) : children = const [];
  final EdgeInsets? padding;
  final String? emptyTitle;
  final List<Widget> children;
  final int? itemCount;
  final Widget Function(BuildContext, int)? itemBuilder;
  final Future<void> Function()? onRefresh;
  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final count = itemCount ?? children.length;
    Widget item(BuildContext context, int index, double maxWidth) => Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: SizedBox(
          width: double.infinity,
          child: itemBuilder?.call(context, index) ?? children[index],
        ),
      ),
    );
    // One scroll-view structure whether or not the list is empty.
    // Switching between ListView and CustomScrollView when a filter
    // emptied the list destroyed the header state (the Liquid tabs
    // pill jumped to «قيد المراجعة» with no motion) and ghosted the
    // old rows over the empty state.
    final scroll = CustomScrollView(
      primary: false,
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverPadding(
          padding:
              (padding ?? const EdgeInsets.fromLTRB(20, 20, 20, 20)) +
              EdgeInsets.only(bottom: bottomInset),
          sliver: SliverList.builder(
            itemCount: count,
            itemBuilder: (context, index) => item(context, index, 960),
          ),
        ),
        if (emptyTitle != null)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Padding(
              padding: EdgeInsets.only(bottom: bottomInset),
              child: Align(
                alignment: const Alignment(0, -.32),
                child: EmptyState(title: emptyTitle!, height: null),
              ),
            ),
          ),
      ],
    );
    return onRefresh == null
        ? scroll
        : RefreshIndicator(onRefresh: onRefresh!, child: scroll);
  }
}

class Skeleton extends StatefulWidget {
  const Skeleton({super.key, this.rows = 4});
  final int rows;
  @override
  State<Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<Skeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController animation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      animation.stop();
    } else {
      animation.repeat();
    }
  }

  @override
  void dispose() {
    animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: animation,
    builder: (context, _) {
      final theme = Theme.of(context),
          dark = theme.brightness == Brightness.dark;
      final base = dark ? const Color(0xff202020) : const Color(0xffeff1f3),
          highlight = dark ? const Color(0xff292929) : const Color(0xfffafbfc);
      Widget block(double height, {double? width, double radius = 7}) =>
          SizedBox(
            width: width,
            height: height,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(radius),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ColoredBox(color: base),
                  Positioned(
                    top: (height + 56) * animation.value - 56,
                    left: 0,
                    right: 0,
                    height: 56,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [base, highlight, base],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
      // A natural-height column, never a scroll view: nesting the
      // old Pane (a CustomScrollView) inside another list with a
      // fixed height cropped the second card and left the rest of
      // the page empty (devices & sessions, build 77).
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < widget.rows; i++)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: theme.colorScheme.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: theme.dividerColor),
              ),
              child: Row(
                children: [
                  block(44, width: 44, radius: 14),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        block(10, width: 140),
                        const SizedBox(height: 10),
                        block(10, width: 210),
                        const SizedBox(height: 10),
                        block(10, width: 90),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      );
    },
  );
}

class Hint extends StatelessWidget {
  const Hint(this.error, {super.key, this.retry});
  final Object error;
  final VoidCallback? retry;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          issue(context, error),
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
        if (retry != null)
          TextButton(onPressed: retry, child: Text(t(context, 'Retry'))),
      ],
    ),
  );
}

const accountGradient = LinearGradient(
  colors: [Color(0xffe9f4ff), Color(0xffb9dcff)],
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
);
const accountBlue = Color(0xff1765ad);

OverlayEntry? _currentNotice;
void notify(BuildContext context, String text, {bool error = true}) {
  final overlay = Overlay.of(context, rootOverlay: true);
  _currentNotice?.remove();
  final foreground = error ? const Color(0xff861b26) : accountBlue;
  final entry = OverlayEntry(
    builder: (context) => Positioned(
      top: 0,
      left: 16,
      right: 16,
      child: SafeArea(
        child: IgnorePointer(
          child: Align(
            alignment: Alignment.topCenter,
            child: Padding(
              padding: const EdgeInsets.only(top: 10),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 400),
                child: Material(
                  color: Colors.transparent,
                  child: Semantics(
                    liveRegion: true,
                    child: Container(
                      decoration: BoxDecoration(
                        color: error
                            ? const Color(0xf5ffe1e4)
                            : const Color(0xf5e8f4ff),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            error ? Icons.error_outline : Icons.info_outline,
                            color: foreground,
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              text,
                              style: TextStyle(
                                color: foreground,
                                fontWeight: FontWeight.w600,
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
          ),
        ),
      ),
    ),
  );
  _currentNotice = entry;
  overlay.insert(entry);
  Future<void>.delayed(const Duration(seconds: 3), () {
    if (_currentNotice == entry) {
      entry.remove();
      _currentNotice = null;
    }
  });
}

class Submit extends StatefulWidget {
  const Submit({
    super.key,
    required this.label,
    required this.action,
    this.enabled = true,
    this.icon,
    this.radius,
  });
  final String label;
  final Future<void> Function() action;
  final bool enabled;
  final IconData? icon;
  final BorderRadiusGeometry? radius;
  @override
  State<Submit> createState() => _SubmitState();
}

class _SubmitState extends State<Submit> {
  bool busy = false;
  @override
  Widget build(BuildContext context) => FilledButton(
    style: widget.radius == null
        ? null
        : FilledButton.styleFrom(
            shape: RoundedRectangleBorder(borderRadius: widget.radius!),
          ),
    onPressed: busy || !widget.enabled
        ? null
        : () async {
            setState(() => busy = true);
            try {
              await widget.action();
            } catch (e) {
              if (context.mounted) notify(context, issue(context, e));
            } finally {
              if (mounted) setState(() => busy = false);
            }
          },
    child: busy
        ? SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              semanticsLabel: t(context, 'Synchronizing'),
            ),
          )
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.icon != null) ...[
                Icon(widget.icon, size: 20),
                const SizedBox(width: 8),
              ],
              Flexible(
                child: Text(
                  t(context, widget.label),
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          ),
  );
}

Widget field(
  BuildContext context,
  TextEditingController controller,
  String label, {
  bool secret = false,
  bool required = true,
  TextInputType? keyboard,
  int lines = 1,
}) => Padding(
  padding: const EdgeInsets.only(bottom: 16),
  child: TextFormField(
    controller: controller,
    obscureText: secret,
    minLines: lines,
    maxLines: secret ? 1 : lines,
    keyboardType: keyboard,
    autocorrect: !secret,
    enableSuggestions: !secret,
    decoration: InputDecoration(labelText: t(context, label)),
    validator: (value) => required && (value ?? '').trim().isEmpty
        ? t(context, 'Required')
        : null,
  ),
);
Widget detail(BuildContext context, String label, dynamic value) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 7),
  child: Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(
        child: Text(
          t(context, label),
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ),
      const SizedBox(width: 14),
      Flexible(child: Text(value?.toString() ?? '—', textAlign: TextAlign.end)),
    ],
  ),
);
String stamp(dynamic value, {bool arabic = true}) {
  if (value == null) return '—';
  final date = DateTime.tryParse(value.toString());
  if (date == null) return latinDigits(value.toString());
  final d = riyadh(date);
  final hour = d.hour % 12 == 0 ? 12 : d.hour % 12;
  final period = arabic
      ? (d.hour < 12 ? 'ص' : 'م')
      : (d.hour < 12 ? 'AM' : 'PM');
  return latinDigits(
    '${dayKey(d)}  $hour:${d.minute.toString().padLeft(2, '0')} $period',
  );
}

class Status extends StatelessWidget {
  const Status(this.status, {super.key});
  final String status;
  @override
  Widget build(BuildContext context) {
    final color = switch (status) {
      'approved' || 'Completed' || 'resolved' => const Color(0xff23834d),
      'rejected' => const Color(0xffc23e3e),
      _ => const Color(0xff947000),
    };
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        decoration: BoxDecoration(
          color: color.withValues(alpha: .10),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          t(context, status),
          style: TextStyle(color: color, fontWeight: FontWeight.w500),
        ),
      ),
    );
  }
}

Future<String?> reviewReason(BuildContext context, String title) async {
  final controller = TextEditingController();
  final form = GlobalKey<FormState>();
  final result = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(t(context, title)),
      content: Form(
        key: form,
        child: field(context, controller, 'Reason', lines: 3),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(t(context, 'Cancel')),
        ),
        FilledButton(
          onPressed: () {
            if (form.currentState!.validate())
              Navigator.pop(context, controller.text.trim());
          },
          child: Text(t(context, 'Confirm')),
        ),
      ],
    ),
  );
  controller.dispose();
  return result;
}

class RemoteList extends StatefulWidget {
  const RemoteList({
    super.key,
    required this.api,
    required this.path,
    required this.builder,
    this.query = const {},
    this.paginate = true,
    this.header = const [],
    this.statusFilter = false,
    this.emptyTitle = 'No records',
    this.loadAllPages = false,
    this.responsiveCards = false,
    this.loadingPlaceholder,
    this.matches,
    this.listPadding,
  });
  final Api api;
  final String path;
  final Map<String, String> query;
  final Widget Function(BuildContext, Json, VoidCallback) builder;
  final bool paginate;
  final bool loadAllPages, responsiveCards;
  final Widget? loadingPlaceholder;
  final bool Function(Json)? matches;
  final EdgeInsets? listPadding;
  final List<Widget> header;
  final bool statusFilter;
  final String emptyTitle;
  @override
  State<RemoteList> createState() => RemoteListState();
}

class RemoteListState extends State<RemoteList> {
  List<Json>? rows;
  Object? error;
  bool loading = false;
  int page = 1;
  bool more = true;
  bool refreshQueued = false;
  String selectedStatus = 'all';

  // Rows filtered out by search/filters are parked offstage instead
  // of being destroyed, so their native switches (UiKitView) are not
  // recreated — and do not redraw with a jump — when they return in
  // the next search result. Capped; oldest parked rows are dropped.
  final _builtRowIds = <Object>{};
  final _rowKeys = <Object, GlobalKey>{};
  static const _maxParkedRows = 60;
  @override
  void initState() {
    super.initState();
    load();
  }

  /// Re-displays the complete cached set without any request. Used
  /// after a local edit/toggle/delete already updated the cache, so
  /// the row changes in place instead of reloading the whole list.
  void syncFromCache() {
    if (!widget.loadAllPages) {
      if (mounted) setState(() {});
      return;
    }
    final all = _cachedAllPages();
    if (all != null && mounted) {
      setState(() {
        rows = all;
        more = false;
        page = (all.length + 79) ~/ 80;
        if (page < 1) page = 1;
        error = null;
      });
    } else if (mounted) {
      setState(() {});
    }
  }

  /// Every cached page as one list, or null when the cached set is
  /// incomplete (a full page whose next page is not cached). A
  /// partial set is never displayed: showing page 1 and appending
  /// page 2 a moment later is the sudden-appearance jump.
  List<Json>? _cachedAllPages() {
    final api = widget.api;
    final all = <Json>[];
    for (var p = 1;; p++) {
      final query = {...widget.query, 'page': '$p'};
      final cached = api.cached(widget.path, query: query);
      if (cached == null) return null;
      final pageRows = asRows(cached);
      all.addAll(pageRows);
      if (pageRows.length < 80) return all;
    }
  }

  Future<List<Json>?> _restoredAllPages() async {
    final api = widget.api;
    for (var p = 1;; p++) {
      final query = {...widget.query, 'page': '$p'};
      if (api.cached(widget.path, query: query) == null) {
        await api.restoreCache(widget.path, query: query);
        if (!mounted) return null;
      }
      final cached = api.cached(widget.path, query: query);
      if (cached == null) return null;
      if (asRows(cached).length < 80) break;
    }
    return _cachedAllPages();
  }

  Future<List<Json>> _fetchAllPages() async {
    final api = widget.api;
    final all = <Json>[];
    for (var p = 1;; p++) {
      final query = {...widget.query, 'page': '$p'};
      final pageRows = asRows(await api.refresh(widget.path, query: query));
      all.addAll(pageRows);
      if (pageRows.length < 80) return all;
    }
  }

  void _displayAll(List<Json> all) {
    if (!mounted) return;
    setState(() {
      rows = all;
      more = false;
      page = (all.length + 79) ~/ 80;
      if (page < 1) page = 1;
      error = null;
    });
  }

  /// Cache-first for complete lists (employees): the whole cached
  /// set shows instantly in one frame, a fresh cache (< 2 minutes)
  /// makes no request at all on re-entry, an older cache refreshes
  /// in the background and swaps in once, and the skeleton only
  /// appears when there is no cache at all.
  Future<void> _loadAll({bool force = false}) async {
    final api = widget.api;
    final firstQuery = {...widget.query, 'page': '1'};
    final cached = await _restoredAllPages();
    if (!mounted) return;
    if (cached != null) {
      _displayAll(cached);
      final fresh = !force &&
          !api.isDirty(widget.path, query: firstQuery) &&
          api.isFresh(widget.path, query: firstQuery);
      if (fresh) return;
      final refresh = _fetchAllPages().then((all) {
        _displayAll(all);
      }).catchError((Object e) {
        if (mounted && force) setState(() => error = e);
      });
      if (force) await refresh;
      return;
    }
    // No complete cache: fetch every page, then display once. The
    // skeleton (loadingPlaceholder) covers this first load only.
    final all = await _fetchAllPages();
    _displayAll(all);
  }

  Future<void> load({bool append = false, bool force = false}) async {
    if (loading) {
      if (force) refreshQueued = true;
      return;
    }
    final query = {...widget.query, 'page': '${append ? page + 1 : 1}'};
    final api = widget.api;
    void display(dynamic value) {
      final result = asRows(value);
      setState(() {
        rows = append ? [...?rows, ...result] : result;
        more = result.length == 80;
        if (append)
          page++;
        else
          page = 1;
        error = null;
      });
    }

    setState(() => loading = true);
    try {
      if (widget.loadAllPages && !append) {
        await _loadAll(force: force);
        return;
      }
      if (!append) {
        if (api.cached(widget.path, query: query) == null)
          await api.restoreCache(widget.path, query: query);
        if (!mounted) return;
        final cached = api.cached(widget.path, query: query);
        if (cached != null) {
          display(cached);
          if (!force && api.isFresh(widget.path, query: query)) return;
        }
      }
      final value =
          force ||
              (!append && api.cached(widget.path, query: query) != null)
          ? await api.refresh(widget.path, query: query)
          : await api.json(widget.path, query: query);
      if (!mounted) return;
      display(value);
    } catch (e) {
      if (mounted && (rows == null || append || force))
        setState(() => error = e);
    } finally {
      if (mounted) {
        setState(() => loading = false);
        if (refreshQueued) {
          refreshQueued = false;
          await load(force: true);
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final Iterable<Json> byStatus = widget.statusFilter
        ? (rows ?? <Json>[]).where(
            (row) => selectedStatus == 'all' || row['status'] == selectedStatus,
          )
        : (rows ?? <Json>[]);

    final shown = widget.matches == null
        ? byStatus
        : byStatus.where(widget.matches!);
    final shownList = shown.toList();
    final prefix = <Widget>[
      ...widget.header,
      if (rows == null && loading && widget.loadingPlaceholder != null)
        widget.loadingPlaceholder!,
      if (widget.statusFilter)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: LiquidStatusTabs(
            key: const ValueKey('liquid-status-tabs'),
            labels: [
              t(context, 'All'),
              t(context, 'Pending'),
              t(context, 'Approved'),
              t(context, 'Rejected'),
            ],
            selected: const [
              'all',
              'review',
              'approved',
              'rejected',
            ].indexOf(selectedStatus),
            onChanged: (i) => setState(
              () => selectedStatus = const [
                'all',
                'review',
                'approved',
                'rejected',
              ][i],
            ),
          ),
        ),
      if (error != null) Hint(error!, retry: load),
    ];
    // Rows build lazily through Pane.builder; responsive cards are
    // chunked two per item so the two-column wrap still applies.
    final rowItems = widget.responsiveCards
        ? (shownList.length + 1) ~/ 2
        : shownList.length;
    final showMore =
        widget.paginate && !widget.loadAllPages && more && rows != null;
    final shownIds = <Object>{
      for (final row in shownList)
        if (row['id'] != null) row['id'] as Object,
    };
    final parked = <Json>[
      for (final row in rows ?? const <Json>[])
        if (row['id'] != null &&
            !shownIds.contains(row['id']) &&
            _builtRowIds.contains(row['id']))
          row,
    ];
    if (parked.length > _maxParkedRows) {
      parked.removeRange(0, parked.length - _maxParkedRows);
    }
    Widget keyedRow(Json row, VoidCallback reload) {
      final id = row['id'];
      if (id == null) return widget.builder(context, row, reload);
      _builtRowIds.add(id as Object);
      return KeyedSubtree(
        key: _rowKeys.putIfAbsent(id, GlobalKey.new),
        child: widget.builder(context, row, reload),
      );
    }

    final pane = Pane.builder(
      padding: widget.listPadding,
      emptyTitle: rows != null && shownList.isEmpty
          ? t(context, widget.emptyTitle)
          : null,
      onRefresh: () => load(force: true),
      itemCount: prefix.length + rowItems + (showMore ? 1 : 0),
      itemBuilder: (context, index) {
        if (index < prefix.length) return prefix[index];
        final rowIndex = index - prefix.length;
        if (rowIndex >= rowItems) {
          return TextButton(
            onPressed: loading ? null : () => load(append: true),
            child: Text(t(context, 'Load more')),
          );
        }
        if (widget.responsiveCards) {
          final first = rowIndex * 2;
          return ResponsiveCards(
            children: [
              for (var i = first; i < first + 2 && i < shownList.length; i++)
                widget.builder(context, shownList[i], () => load(force: true)),
            ],
          );
        }
        return keyedRow(shownList[rowIndex], () => load(force: true));
      },
    );
    if (parked.isEmpty) return pane;
    return Stack(
      children: [
        pane,
        Offstage(
          child: Column(
            children: [
              for (final row in parked) keyedRow(row, () => load(force: true)),
            ],
          ),
        ),
      ],
    );
  }
}

class ResponsiveCards extends StatelessWidget {
  const ResponsiveCards({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final double width =
          MediaQuery.sizeOf(context).shortestSide >= 600 && box.maxWidth >= 530
          ? (box.maxWidth - 16) / 2
          : box.maxWidth;
      return Wrap(
        spacing: 16,
        children: [
          for (final child in children)
            SizedBox(key: child.key, width: width, child: child),
        ],
      );
    },
  );
}

bool matchesEmployee(Json person, String query) {
  final text = latinDigits(query.trim()).toLowerCase();
  if (text.isEmpty || person['name'].toString().toLowerCase().contains(text))
    return true;
  final number = text.replaceAll(RegExp(r'[\s()+-]'), '');
  if (number.isEmpty || !RegExp(r'^\d+$').hasMatch(number)) return false;
  final phone = latinDigits(person['phone']?.toString() ?? '')
      .replaceAll(RegExp(r'\D'), '');
  return phone.contains(number) ||
      (phone.startsWith('966') && ('0' + phone.substring(3)).contains(number));
}

/// Exact design tokens from Mohamed's attached .dc.html screens.
/// Light values are literal; dark values keep the same hue family.
Color designBorder(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? const Color(0xff2c3138)
    : const Color(0xffeaecf0);
Color designMuted(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? const Color(0xffa6b0bf)
    : const Color(0xff667085);
Color designSoft(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? const Color(0xff20242a)
    : const Color(0xfff2f4f7);
Color designCell(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? const Color(0xff1d2127)
    : const Color(0xfff8f9fb);
const designBlue = Color(0xff0759ea);
const designBlueDeep = Color(0xff1c46b8);
const designBlueSoft = Color(0xffeef3fe);

/// Reset buttons are light gray everywhere (Mohamed), never the
/// light-blue tonal default.
ButtonStyle resetButtonStyle(BuildContext context,
    {double height = 48, double radius = 14}) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return FilledButton.styleFrom(
    elevation: 0,
    backgroundColor: dark ? const Color(0xff20242a) : const Color(0xfff2f4f7),
    foregroundColor: dark ? const Color(0xffc3cad4) : const Color(0xff344054),
    minimumSize: Size(0, height),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)),
  );
}

/// One shared soft action button for approve/reject and attachment
/// view/download: same font (13), same height (44) everywhere.
///
/// The text style names the theme font family explicitly: a bare
/// `TextStyle(fontSize: 13)` in `styleFrom` replaces the button's
/// default label style wholesale, dropping the IBM Plex family (and
/// weight) the theme carries, so these buttons rendered in the
/// system font while the rest of the app did not (build 72).
class SoftActionButton extends StatelessWidget {
  const SoftActionButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.approve,
  });
  final String label;
  final VoidCallback? onPressed;

  /// True: soft green, false: soft red (badge colours), null: gray.
  final bool? approve;
  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final (bg, fg) = switch (approve) {
      true => dark
          ? (const Color(0xff053321), const Color(0xff6ce9a6))
          : (const Color(0xffecfdf3), const Color(0xff067647)),
      false => dark
          ? (const Color(0xff55160c), const Color(0xfffda29b))
          : (const Color(0xfffef3f2), const Color(0xffb42318)),
      null => (
          designSoft(context),
          dark ? const Color(0xffc3cad4) : const Color(0xff344054)
        ),
    };
    return SizedBox(
      height: 44,
      child: FilledButton(
        style: FilledButton.styleFrom(
          elevation: 0,
          backgroundColor: bg,
          foregroundColor: fg,
          padding: EdgeInsets.zero,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: TextStyle(
            fontFamily:
                Theme.of(context).textTheme.labelLarge?.fontFamily ??
                Theme.of(context).textTheme.bodyMedium?.fontFamily,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
        onPressed: onPressed,
        child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
    );
  }
}

/// A note/response with its label separated from the text, and the
/// text laid out in its own language direction so English notes in
/// the Arabic UI keep their punctuation at the right end.
class NoteText extends StatelessWidget {
  const NoteText({super.key, required this.label, required this.text});
  final String label;
  final String text;
  @override
  Widget build(BuildContext context) {
    final latin = RegExp(r'[A-Za-z]').hasMatch(text) &&
        !RegExp(r'[\u0600-\u06FF]').hasMatch(
            text.substring(0, text.length.clamp(0, 12)));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('$label:',
            style: TextStyle(fontSize: 12, color: designMuted(context))),
        Text(
          text,
          textDirection: latin ? TextDirection.ltr : TextDirection.rtl,
          textAlign: latin ? TextAlign.left : TextAlign.right,
          style: const TextStyle(fontSize: 12, height: 1.8),
        ),
      ],
    );
  }
}


/// Card from the attached designs: 1px #EAECF0 border, radius 18,
/// padding 12, 10px below. No shadow, no gradient.
class DesignCard extends StatelessWidget {
  const DesignCard({
    super.key,
    required this.children,
    this.padding = const EdgeInsets.all(12),
    this.radius = 18,
    this.gap = 10,
  });
  final List<Widget> children;
  final EdgeInsets padding;
  final double radius, gap;
  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: gap),
    child: Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: Border.all(color: designBorder(context)),
        borderRadius: BorderRadius.circular(radius),
      ),
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ),
  );
}

/// Soft status badge from the designs: dot 6, radius 99, padding 2x10,
/// font 12. Approved green, rejected red, review amber.
class SoftStatusBadge extends StatelessWidget {
  const SoftStatusBadge({super.key, required this.status});
  final String status;
  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final (fg, bg) = switch (status) {
      'approved' =>
        dark
            ? (const Color(0xff6ce9a6), const Color(0xff053321))
            : (const Color(0xff067647), const Color(0xffecfdf3)),
      'rejected' =>
        dark
            ? (const Color(0xfffda29b), const Color(0xff55160c))
            : (const Color(0xffb42318), const Color(0xfffef3f2)),
      _ =>
        dark
            ? (const Color(0xfffdb022), const Color(0xff4e1d09))
            : (const Color(0xff93370d), const Color(0xfffffaeb)),
    };
    final label = status == 'review'
        ? 'Pending'
        : status == 'approved'
        ? 'Approved'
        : status == 'rejected'
        ? 'Rejected'
        : status;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: fg, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            t(context, label),
            maxLines: 1,
            style: TextStyle(fontSize: 12, color: fg),
          ),
        ],
      ),
    );
  }
}

/// Liquid tab bar from the designs (Leaves/Fixes): one track, radius 32,
/// padding 4, gap 4, tab height 44, pill radius 30 in header blue.
/// Grid columns are 1fr 1.6fr 1fr 1fr. The blue pill stretches toward
/// the chosen tab: the leading edge runs fast (.28s), the trailing edge
/// follows slow (.5s + .04s delay), both cubic-bezier(.3,1.25,.5,1).
/// No splash/highlight flicker, and the label colour change is delayed
/// .1s over .18s so text never turns white before the pill arrives.
class LiquidStatusTabs extends StatefulWidget {
  const LiquidStatusTabs({
    super.key,
    required this.labels,
    required this.selected,
    required this.onChanged,
  });
  final List<String> labels;
  final int selected;
  final ValueChanged<int> onChanged;
  @override
  State<LiquidStatusTabs> createState() => _LiquidStatusTabsState();
}

class _LiquidStatusTabsState extends State<LiquidStatusTabs>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 540),
  );
  int _from = 0;
  // Pill edges as fractions of the track width, captured when a new
  // selection interrupts a running animation so the pill continues
  // from where it actually is instead of jumping back to the
  // previously selected tab (the pending tab looked unanimated).
  double? _fromLeftFrac;
  double? _fromRightFrac;
  List<(double, double)>? _lastRects;
  double _lastWidth = 0;
  static const _curve = Cubic(0.3, 1.25, 0.5, 1);

  @override
  void initState() {
    super.initState();
    _from = widget.selected;
    _controller.value = 1;
  }

  @override
  void didUpdateWidget(LiquidStatusTabs old) {
    super.didUpdateWidget(old);
    if (old.selected != widget.selected) {
      final rects = _lastRects;
      if (rects != null && _lastWidth > 0 && _controller.value < 1) {
        final elapsed = _controller.value * 540;
        final fromRect = _fromLeftFrac != null
            ? (_fromLeftFrac! * _lastWidth,
                (_fromRightFrac! - _fromLeftFrac!) * _lastWidth)
            : rects[_from];
        final toRect = rects[old.selected];
        final movingRight =
            toRect.$1 + toRect.$2 / 2 >= fromRect.$1 + fromRect.$2 / 2;
        _fromLeftFrac =
            _edge(fromRect.$1, toRect.$1, elapsed, !movingRight) / _lastWidth;
        _fromRightFrac = _edge(fromRect.$1 + fromRect.$2,
                toRect.$1 + toRect.$2, elapsed, movingRight) /
            _lastWidth;
      } else {
        _fromLeftFrac = null;
        _fromRightFrac = null;
      }
      _from = old.selected;
      if (MediaQuery.disableAnimationsOf(context)) {
        _controller.value = 1;
      } else {
        _controller.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// Physical rects (left,width) for each tab inside [width].
  List<(double, double)> _rects(double width, bool rtl) {
    final inner = width - 8; // track padding 4 each side
    final unit = (inner - 12) / 4.6; // gaps 4x3, columns 1/1.6/1/1
    final widths = [unit, unit * 1.6, unit, unit];
    final rects = <(double, double)>[];
    var x = 4.0;
    for (final w in widths) {
      rects.add((x, w));
      x += w + 4;
    }
    if (!rtl) return rects;
    return [for (final r in rects) (width - r.$1 - r.$2, r.$2)];
  }

  double _edge(double from, double to, double elapsedMs, bool fast) {
    final raw = fast ? elapsedMs / 280 : (elapsedMs - 40) / 500;
    final p = _curve.transform(raw.clamp(0.0, 1.0));
    return from + (to - from) * p;
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth;
        final rects = _rects(width, rtl);
        _lastRects = rects;
        _lastWidth = width;
        return Container(
          height: 52,
          decoration: BoxDecoration(
            color: dark ? const Color(0xff20242a) : const Color(0xfff2f4f7),
            borderRadius: BorderRadius.circular(32),
          ),
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              final elapsed = _controller.value * 540;
              final fromRect = _fromLeftFrac != null
                  ? (
                      _fromLeftFrac! * width,
                      (_fromRightFrac! - _fromLeftFrac!) * width
                    )
                  : rects[_from];
              final toRect = rects[widget.selected];
              final movingRight =
                  toRect.$1 + toRect.$2 / 2 >= fromRect.$1 + fromRect.$2 / 2;
              final left = _edge(fromRect.$1, toRect.$1, elapsed, !movingRight);
              final right = _edge(
                fromRect.$1 + fromRect.$2,
                toRect.$1 + toRect.$2,
                elapsed,
                movingRight,
              );
              Color labelColor(int i) {
                final base = dark
                    ? const Color(0xffc3cad4)
                    : const Color(0xff475467);
                // Colour follows how much of the tab the pill actually
                // covers, so the label turns white exactly as the
                // blue arrives under it and never sits grey-on-blue
                // (the old fixed 100ms delay made it vanish mid-move).
                final tabLeft = rects[i].$1;
                final tabRight = tabLeft + rects[i].$2;
                final covered =
                    (math.min(right, tabRight) - math.max(left, tabLeft))
                        .clamp(0.0, rects[i].$2) /
                    rects[i].$2;
                final p = Curves.ease.transform(covered.clamp(0.0, 1.0));
                return Color.lerp(base, Colors.white, p)!;
              }

              return Stack(
                children: [
                  Positioned(
                    left: left,
                    width: math.max(0, right - left),
                    top: 4,
                    bottom: 4,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: designBlue,
                        borderRadius: BorderRadius.circular(30),
                      ),
                    ),
                  ),
                  for (var i = 0; i < widget.labels.length; i++)
                    Positioned(
                      left: rects[i].$1,
                      width: rects[i].$2,
                      top: 4,
                      bottom: 4,
                      child: Semantics(
                        button: true,
                        selected: i == widget.selected,
                        label: widget.labels[i],
                        child: Material(
                          color: Colors.transparent,
                          borderRadius: BorderRadius.circular(30),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(30),
                            splashFactory: NoSplash.splashFactory,
                            highlightColor: Colors.transparent,
                            hoverColor: Colors.transparent,
                            focusColor: Colors.transparent,
                            onTap: () => widget.onChanged(i),
                            child: Center(
                              child: AnimatedScale(
                                scale: i == widget.selected ? 1.05 : 1,
                                duration:
                                    MediaQuery.disableAnimationsOf(context)
                                    ? Duration.zero
                                    : const Duration(milliseconds: 280),
                                curve: _curve,
                                child: Text(
                                  widget.labels[i],
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: labelColor(i),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        );
      },
    );
  }
}

/// One secondary swipe action (for example pin) shown before the
/// delete button on a short swipe.
class SwipeRowAction {
  const SwipeRowAction({
    required this.label,
    required this.icon,
    required this.background,
    required this.foreground,
    required this.onTap,
  });
  final String label;
  final IconData icon;
  final Color background;
  final Color foreground;
  final VoidCallback onTap;
}

/// Professional swipe-to-delete row shared by notifications and the
/// Beyond Bot conversation history.
///
/// A short swipe (left-to-right in Arabic, mirrored in English)
/// reveals the optional secondary action first, beside the row, then
/// the 84px red delete button outside it. A long swipe past 200px
/// expands delete smoothly and deletes on release. Deletion is
/// two-stage: the red first expands across the whole row (240ms),
/// then the row collapses (360ms) while the rows below rise gently.
/// Buttons fade and scale in with the drag, the row settles with a
/// spring, and a light haptic marks opening and crossing the delete
/// threshold. Reduced Motion removes the gradients, spring and
/// haptics. The builder receives whether the actions are revealed
/// and a close callback, so a tap on an open row closes it instead
/// of opening the row.
class SwipeDeleteRow extends StatefulWidget {
  const SwipeDeleteRow({
    super.key,
    required this.builder,
    required this.isOpen,
    required this.onOpenChanged,
    required this.onDelete,
    required this.deleteSemanticsLabel,
    this.secondaryAction,
    this.borderRadius = 0,
  });
  final Widget Function(BuildContext context, bool revealed, VoidCallback close)
  builder;
  final bool isOpen;
  final ValueChanged<bool> onOpenChanged;

  /// Performs the real (server) deletion. Throwing restores the row;
  /// the caller is responsible for notifying the user.
  final Future<void> Function() onDelete;
  final String deleteSemanticsLabel;
  final SwipeRowAction? secondaryAction;
  final double borderRadius;

  @override
  State<SwipeDeleteRow> createState() => _SwipeDeleteRowState();
}

class _SwipeDeleteRowState extends State<SwipeDeleteRow>
    with SingleTickerProviderStateMixin {
  static const _buttonWidth = 84.0;
  static const _fullThreshold = 200.0;
  double _offset = 0;
  bool _dragging = false;
  bool _leaving = false;
  bool _collapsed = false;
  bool _openHapticDone = false;
  bool _deleteHapticDone = false;
  late final AnimationController _anim = AnimationController.unbounded(
    vsync: this,
  );

  double get _openWidth =>
      _buttonWidth * (widget.secondaryAction == null ? 1 : 2);

  @override
  void initState() {
    super.initState();
    _anim.addListener(() {
      if (mounted) setState(() => _offset = _anim.value);
    });
  }

  @override
  void didUpdateWidget(SwipeDeleteRow old) {
    super.didUpdateWidget(old);
    if (!_dragging && !_leaving && old.isOpen != widget.isOpen) {
      _animateTo(widget.isOpen ? _openWidth : 0);
    }
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  bool get _reduced => MediaQuery.disableAnimationsOf(context);

  void _animateTo(
    double target, {
    double velocity = 0,
    Duration? duration,
    VoidCallback? done,
  }) {
    _anim.stop();
    if (_reduced) {
      setState(() => _offset = target);
      done?.call();
      return;
    }
    if (duration != null) {
      // Timed stage (delete expansion): a smooth ease, no spring.
      _anim
          .animateTo(
            target,
            duration: duration,
            curve: const Cubic(0.32, 0.72, 0, 1),
          )
          .whenComplete(() {
            if (mounted) done?.call();
          });
      return;
    }
    // Physical settle: a critically damped-ish spring carrying the
    // finger velocity, like professional iOS list actions.
    final simulation = SpringSimulation(
      const SpringDescription(mass: 1, stiffness: 340, damping: 32),
      _offset,
      target,
      velocity,
    );
    _anim.animateWith(simulation).whenComplete(() {
      if (mounted) done?.call();
    });
  }

  void _close() {
    widget.onOpenChanged(false);
    _animateTo(0);
  }

  Future<void> _delete(double width) async {
    if (_leaving) return;
    setState(() => _leaving = true);
    widget.onOpenChanged(false);
    // Stage 1: red expands across the full row.
    await Future<void>.delayed(Duration.zero);
    if (!mounted) return;
    if (!_reduced) {
      _animateTo(width, duration: const Duration(milliseconds: 240));
      await Future<void>.delayed(const Duration(milliseconds: 240));
      if (!mounted) return;
      // Stage 2: row collapses, rows below rise.
      setState(() => _collapsed = true);
      await Future<void>.delayed(const Duration(milliseconds: 360));
      if (!mounted) return;
    }
    try {
      await widget.onDelete();
    } catch (_) {
      // onDelete already notified; restore the row.
      if (mounted) {
        setState(() {
          _leaving = false;
          _collapsed = false;
          _offset = 0;
        });
      }
    }
  }

  Widget _actionButton({
    required double width,
    required Color background,
    required Color foreground,
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    final progress = (width / _buttonWidth).clamp(0.0, 1.0);
    return Material(
      color: background,
      child: InkWell(
        onTap: onTap,
        child: Center(
          child: Opacity(
            opacity: _reduced ? 1 : progress,
            child: Transform.scale(
              scale: _reduced ? 1 : 0.8 + 0.2 * progress,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 22, color: foreground),
                    const SizedBox(height: 4),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.clip,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: foreground,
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
    );
  }

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final sign = rtl ? 1.0 : -1.0;
    final reduced = _reduced;
    // Horizontal swipe row: its pointers must not start the
    // interactive back swipe.
    return BackSwipeExclusion(
      child: LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth;
        final offset = _offset.clamp(0.0, width);
        final secondary = widget.secondaryAction;
        // The secondary action reveals first, beside the row; delete
        // grows outside it and takes over on a long swipe.
        final secondaryWidth = secondary == null
            ? 0.0
            : offset <= _buttonWidth
            ? offset
            : offset <= _openWidth
            ? _buttonWidth
            : math.max(0.0, _openWidth + _buttonWidth - offset);
        final deleteWidth = math.max(0.0, offset - secondaryWidth);
        return AnimatedSize(
          duration: reduced ? Duration.zero : const Duration(milliseconds: 360),
          curve: const Cubic(0.32, 0.72, 0, 1),
          alignment: Alignment.topCenter,
          child: AnimatedOpacity(
            duration: reduced
                ? Duration.zero
                : const Duration(milliseconds: 360),
            opacity: _collapsed ? 0 : 1,
            child: _collapsed
                ? const SizedBox(width: double.infinity, height: 0)
                : ClipRRect(
                    borderRadius: BorderRadius.circular(widget.borderRadius),
                    child: Semantics(
                      customSemanticsActions: {
                        CustomSemanticsAction(
                          label: widget.deleteSemanticsLabel,
                        ): () =>
                            _delete(width),
                        if (secondary != null)
                          CustomSemanticsAction(label: secondary.label): () {
                            _close();
                            secondary.onTap();
                          },
                      },
                      child: Stack(
                        children: [
                          if (deleteWidth > 0)
                            Positioned(
                              top: 0,
                              bottom: 0,
                              left: rtl ? 0 : null,
                              right: rtl ? null : 0,
                              width: deleteWidth,
                              child: _actionButton(
                                width: deleteWidth,
                                background: const Color(0xffe5484d),
                                foreground: Colors.white,
                                icon: Icons.delete_outline,
                                label: t(context, 'Delete'),
                                onTap: () => _delete(width),
                              ),
                            ),
                          if (secondary != null && secondaryWidth > 0)
                            Positioned(
                              top: 0,
                              bottom: 0,
                              left: rtl ? deleteWidth : null,
                              right: rtl ? null : deleteWidth,
                              width: secondaryWidth,
                              child: _actionButton(
                                width: secondaryWidth,
                                background: secondary.background,
                                foreground: secondary.foreground,
                                icon: secondary.icon,
                                label: secondary.label,
                                onTap: () {
                                  _close();
                                  secondary.onTap();
                                },
                              ),
                            ),
                          Transform.translate(
                            offset: Offset(sign * offset, 0),
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onHorizontalDragStart: _leaving
                                  ? null
                                  : (_) {
                                      _anim.stop();
                                      _openHapticDone = offset > 40;
                                      _deleteHapticDone =
                                          offset >= _fullThreshold;
                                      setState(() => _dragging = true);
                                    },
                              onHorizontalDragUpdate: _leaving
                                  ? null
                                  : (details) {
                                      final next =
                                          (_offset + sign * details.delta.dx)
                                              .clamp(0.0, width);
                                      if (!reduced) {
                                        if (!_openHapticDone && next > 40) {
                                          _openHapticDone = true;
                                          HapticFeedback.selectionClick();
                                        }
                                        if (!_deleteHapticDone &&
                                            next >= _fullThreshold) {
                                          _deleteHapticDone = true;
                                          HapticFeedback.mediumImpact();
                                        }
                                      }
                                      if (next <= 40) _openHapticDone = false;
                                      if (next < _fullThreshold) {
                                        _deleteHapticDone = false;
                                      }
                                      setState(() => _offset = next);
                                    },
                              onHorizontalDragEnd: _leaving
                                  ? null
                                  : (details) {
                                      setState(() => _dragging = false);
                                      final velocity =
                                          sign * details.primaryVelocity!;
                                      if (_offset >= _fullThreshold) {
                                        _delete(width);
                                      } else if (velocity < -700) {
                                        widget.onOpenChanged(false);
                                        _animateTo(0, velocity: velocity);
                                      } else if (_offset > 40 ||
                                          velocity > 700) {
                                        widget.onOpenChanged(true);
                                        _animateTo(
                                          _openWidth,
                                          velocity: velocity,
                                        );
                                      } else {
                                        widget.onOpenChanged(false);
                                        _animateTo(0, velocity: velocity);
                                      }
                                    },
                              onHorizontalDragCancel: _leaving
                                  ? null
                                  : () {
                                      setState(() => _dragging = false);
                                      _animateTo(
                                        widget.isOpen ? _openWidth : 0,
                                      );
                                    },
                              child: widget.builder(
                                context,
                                offset > 0,
                                _close,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
          ),
        );
      },
      ),
    );
  }
}
