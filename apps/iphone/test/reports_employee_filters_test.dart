import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('employee reports show only attendance and duration filters', () {
    final reports = File('lib/ui/reports.dart').readAsStringSync();
    final tabs = reports.substring(reports.indexOf('Widget _filterTabs'));
    final adminGate = tabs.indexOf('if (widget.session.admin) ...[');
    expect(adminGate, greaterThan(0));
    for (final label in ['Content', 'Category', 'Project', 'Report employees']) {
      expect(tabs.indexOf("t(context, '$label')"), greaterThan(adminGate),
          reason: '$label filter must be admin-only');
    }
    expect(reports, contains('!widget.session.admin ||'));
  });
}
