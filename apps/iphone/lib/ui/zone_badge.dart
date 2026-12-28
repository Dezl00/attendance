import 'package:geolocator/geolocator.dart';

/// What the home zone chip must say, from the real current position.
///
/// This mirrors the server exactly: registration is accepted inside the
/// radius of ANY active project, or from anywhere only for an employee
/// holding the mobile-attendance permission. Owner/admin accounts with
/// that flag are rejected by the server outside a project, so they must
/// see their real position, never "inside" or "anywhere".
enum ZoneBadge { inside, outside, anywhere, completed, locating }

enum ZoneSlide {
  checkIn,
  checkOut,
  moveCloserToCheckIn,
  moveCloserToCheckOut,
  completed,
}

class ZoneDecision {
  const ZoneDecision(this.badge, this.slide, this.insideAnyProject);

  final ZoneBadge badge;
  final ZoneSlide slide;

  /// True when the position is inside at least one active project.
  final bool insideAnyProject;

  bool get slideEnabled =>
      slide == ZoneSlide.checkIn || slide == ZoneSlide.checkOut;
}

/// Decides the chip and slide from the work state and real position.
///
/// [sites] are the active projects as JSON maps with latitude, longitude
/// and radius. A null [latitude]/[longitude] means no fix yet.
ZoneDecision decideZone({
  required bool done,
  required bool working,
  bool locating = false,
  required double? latitude,
  required double? longitude,
  required List<Map<String, dynamic>> sites,
  required String? role,
  required bool mobileAttendance,
}) {
  var insideAny = false;
  if (latitude != null && longitude != null) {
    for (final site in sites) {
      if (site['active'] == false) continue;
      final lat = site['latitude'] as num?;
      final lng = site['longitude'] as num?;
      final radius = site['radius'] as num?;
      if (lat == null || lng == null || radius == null) continue;
      final distance = Geolocator.distanceBetween(
        latitude,
        longitude,
        lat.toDouble(),
        lng.toDouble(),
      );
      if (distance <= radius) {
        insideAny = true;
        break;
      }
    }
  }
  if (done) {
    return ZoneDecision(ZoneBadge.completed, ZoneSlide.completed, insideAny);
  }
  final anywhereEligible = role == 'employee' && mobileAttendance;
  if (insideAny) {
    return ZoneDecision(
      ZoneBadge.inside,
      working ? ZoneSlide.checkOut : ZoneSlide.checkIn,
      true,
    );
  }
  if (anywhereEligible) {
    return ZoneDecision(
      ZoneBadge.anywhere,
      working ? ZoneSlide.checkOut : ZoneSlide.checkIn,
      false,
    );
  }
  final noFix = latitude == null || longitude == null;
  return ZoneDecision(
    noFix && locating ? ZoneBadge.locating : ZoneBadge.outside,
    working ? ZoneSlide.moveCloserToCheckOut : ZoneSlide.moveCloserToCheckIn,
    false,
  );
}
