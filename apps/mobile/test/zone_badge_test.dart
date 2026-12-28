import 'package:beyond_attendance/ui/zone_badge.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Riyadh-ish project centre; the far point is kilometres away.
  const nearLat = 24.7136, nearLng = 46.6753;
  const farLat = 24.8000, farLng = 46.8000;
  final smallSite = <String, dynamic>{
    'active': true,
    'latitude': nearLat,
    'longitude': nearLng,
    'radius': 200,
  };

  ZoneDecision decide({
    bool done = false,
    bool working = false,
    double? lat = farLat,
    double? lng = farLng,
    List<Map<String, dynamic>>? sites,
    String? role = 'employee',
    bool mobile = false,
    bool locating = false,
  }) => decideZone(
    done: done,
    working: working,
    locating: locating,
    latitude: lat,
    longitude: lng,
    sites: sites ?? [smallSite],
    role: role,
    mobileAttendance: mobile,
  );

  test('working but outside shows outside and locks check-out', () {
    final d = decide(working: true);
    expect(d.badge, ZoneBadge.outside);
    expect(d.slide, ZoneSlide.moveCloserToCheckOut);
    expect(d.slideEnabled, isFalse);
  });

  test('working and inside shows inside and allows check-out', () {
    final d = decide(working: true, lat: nearLat, lng: nearLng);
    expect(d.badge, ZoneBadge.inside);
    expect(d.slide, ZoneSlide.checkOut);
    expect(d.slideEnabled, isTrue);
  });

  test('before check-in outside locks, inside allows', () {
    final out = decide();
    expect(out.badge, ZoneBadge.outside);
    expect(out.slide, ZoneSlide.moveCloserToCheckIn);
    expect(out.slideEnabled, isFalse);
    final inside = decide(lat: nearLat, lng: nearLng);
    expect(inside.badge, ZoneBadge.inside);
    expect(inside.slide, ZoneSlide.checkIn);
    expect(inside.slideEnabled, isTrue);
  });

  test('anywhere only for an employee holding the permission', () {
    final employee = decide(working: true, mobile: true);
    expect(employee.badge, ZoneBadge.anywhere);
    expect(employee.slide, ZoneSlide.checkOut);
    expect(employee.slideEnabled, isTrue);
    for (final role in ['owner', 'admin']) {
      final d = decide(working: true, mobile: true, role: role);
      expect(d.badge, ZoneBadge.outside, reason: role);
      expect(d.slideEnabled, isFalse, reason: role);
    }
  });

  test('a farther project with a bigger radius still covers', () {
    // Nearest project is small and does not cover the point; a farther
    // project with a huge radius does, exactly like the server.
    final bigSite = <String, dynamic>{
      'active': true,
      'latitude': 24.7500,
      'longitude': 46.7500,
      'radius': 20000,
    };
    final d = decide(working: true, sites: [smallSite, bigSite]);
    expect(d.insideAnyProject, isTrue);
    expect(d.badge, ZoneBadge.inside);
    expect(d.slideEnabled, isTrue);
  });

  test('completed stays completed wherever the user is', () {
    final d = decide(done: true, working: true);
    expect(d.badge, ZoneBadge.completed);
    expect(d.slide, ZoneSlide.completed);
    expect(d.slideEnabled, isFalse);
  });

  test('no fix yet is locating, not inside', () {
    final d = decide(working: true, lat: null, lng: null, locating: true);
    expect(d.badge, ZoneBadge.locating);
    expect(d.slideEnabled, isFalse);
  });
}
