import 'package:flutter_test/flutter_test.dart';
import 'package:beyond_attendance/data/api.dart';

void main() {
  test('Riyadh calendar date follows the shared business zone', () {
    expect(dayKey(DateTime.utc(2026, 11, 11)), '2026-11-11');
    expect(riyadh(DateTime.utc(2026, 11, 10, 22)).hour, 1);
  });
}
