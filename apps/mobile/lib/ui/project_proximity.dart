import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import '../data/api.dart';
import '../data/session.dart';
import 'common.dart';

class ProjectProximity extends StatefulWidget {
  const ProjectProximity({super.key, required this.session, this.project});
  final Session session;
  final Json? project;
  @override
  State<ProjectProximity> createState() => _ProximityState();
}

class _ProximityState extends State<ProjectProximity> {
  Position? fix;
  Future<void> open() async {
    final site = widget.project;
    var reading = widget.session.locate();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      constraints: BoxConstraints.tightFor(
        width: MediaQuery.sizeOf(context).width,
      ),
      builder: (c) => StatefulBuilder(
        builder: (c, refresh) => FutureBuilder<Position>(
          future: reading,
          builder: (c, result) {
            final ar = Localizations.localeOf(c).languageCode == 'ar',
                p = result.data;
            final distance = p == null || site == null
                ? null
                : Geolocator.distanceBetween(
                    p.latitude,
                    p.longitude,
                    (site['latitude'] as num).toDouble(),
                    (site['longitude'] as num).toDouble(),
                  );
            final radius = (site?['radius'] as num?)?.toDouble() ?? 0;
            return SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      site?['name'] ??
                          (ar ? 'لا يوجد موقع عمل' : 'No active site'),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 230,
                      child: ZoneMap(site: site, fix: p),
                    ),
                    if (result.connectionState != ConnectionState.done)
                      const LinearProgressIndicator()
                    else if (result.hasError)
                      Hint(result.error!)
                    else if (distance != null && p != null)
                      Text(
                        ((distance - radius).abs() <= p.accuracy
                                ? (ar ? 'قرب حدود النطاق' : 'Near boundary')
                                : distance <= radius
                                ? (ar ? 'داخل النطاق' : 'Inside zone')
                                : (ar ? 'خارج النطاق' : 'Outside zone')) +
                            ' · ' +
                            (ar
                                ? 'المسافة إلى مركز المشروع'
                                : 'Distance to site centre') +
                            ' ≈ ' +
                            distance.round().toString() +
                            ' m',
                      ),
                    if (p != null)
                      Text(
                        (ar ? 'دقة الموقع ±' : 'Location accuracy ±') +
                            p.accuracy.round().toString() +
                            ' m',
                      ),
                    TextButton(
                      onPressed: result.connectionState != ConnectionState.done
                          ? null
                          : () {
                              refresh(() => reading = widget.session.locate());
                            },
                      child: Text(ar ? 'تحديث الموقع' : 'Refresh location'),
                    ),
                    if (result.hasError)
                      TextButton(
                        onPressed: Geolocator.openAppSettings,
                        child: Text(
                          ar ? 'إعدادات الموقع' : 'Location settings',
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
    try {
      final current = await reading;
      if (mounted) setState(() => fix = current);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: const BorderSide(color: Color(0xffd5dff1)),
      ),
      child: InkWell(
        onTap: open,
        borderRadius: BorderRadius.circular(22),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              const Icon(Icons.location_on_outlined, color: Color(0xff0860e8)),
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(ar ? 'موقعك ونطاق الحضور' : 'Your attendance zone'),
                    Text(
                      ar
                          ? 'اضغط لتحديد موقعك وقياس المسافة'
                          : 'Tap to locate and measure distance',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              SizedBox(
                width: 106,
                height: 70,
                child: ZoneMap(site: widget.project, fix: fix),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class ZoneMap extends StatelessWidget {
  const ZoneMap({super.key, this.site, this.fix});
  final Json? site;
  final Position? fix;
  Offset world(double lat, double lon) {
    final s = math.sin(lat.clamp(-85.05, 85.05) * math.pi / 180);
    return Offset(
      (lon + 180) / 360,
      (1 - math.log((1 + s) / (1 - s)) / (2 * math.pi)) / 2,
    );
  }

  @override
  Widget build(BuildContext context) {
    final lat = (site?['latitude'] as num?)?.toDouble() ?? fix?.latitude,
        lon = (site?['longitude'] as num?)?.toDouble() ?? fix?.longitude;
    if (lat == null || lon == null)
      return const Center(child: Icon(Icons.location_searching));
    final a = world(lat, lon),
        b = fix == null ? a : world(fix!.latitude, fix!.longitude);
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: LayoutBuilder(
        builder: (c, box) {
          final radius = (site?['radius'] as num?)?.toDouble() ?? 0,
              unit = radius / (40075017 * math.cos(lat * math.pi / 180));
          int z = 17;
          while (z > 1 &&
              (math.max((a.dx - b.dx).abs(), unit * 2) * 256 * (1 << z) >
                      box.maxWidth * .75 ||
                  math.max((a.dy - b.dy).abs(), unit * 2) * 256 * (1 << z) >
                      box.maxHeight * .7)) {
            z--;
          }
          final n = 1 << z,
              scale = n * 256.0,
              origin =
                  (a + b) * (scale / 2) -
                  Offset(box.maxWidth / 2, box.maxHeight / 2),
              center = a * scale - origin,
              user = b * scale - origin,
              r = unit * scale;
          return Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              for (
                int x = (origin.dx / 256).floor();
                x <= ((origin.dx + box.maxWidth) / 256).floor();
                x++
              )
                for (
                  int y = (origin.dy / 256).floor();
                  y <= ((origin.dy + box.maxHeight) / 256).floor();
                  y++
                )
                  Positioned(
                    left: x * 256 - origin.dx,
                    top: y * 256 - origin.dy,
                    width: 256,
                    height: 256,
                    child: Image.network(
                      'https://tile.openstreetmap.org/$z/${x % n}/$y.png',
                      headers: const {'User-Agent': 'BeyondAttendance/1.0'},
                      errorBuilder: (_, __, ___) => ColoredBox(
                        color: const Color(0xffedf3fa),
                        child: Center(
                          child: Text(
                            Localizations.localeOf(context).languageCode == 'ar'
                                ? 'تعذّر تحميل الخريطة'
                                : 'Map unavailable',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Colors.black54,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              if (site != null)
                Positioned(
                  left: center.dx - r,
                  top: center.dy - r,
                  width: 2 * r,
                  height: 2 * r,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: const Color(0x330860e8),
                      border: Border.all(color: Colors.blue),
                    ),
                  ),
                ),
              if (site != null)
                Positioned(
                  left: center.dx - 9,
                  top: center.dy - 17,
                  child: const Icon(Icons.location_on_outlined, size: 18),
                ),
              if (fix != null)
                Positioned(
                  left: user.dx - 5,
                  top: user.dy - 5,
                  child: const CircleAvatar(
                    radius: 5,
                    backgroundColor: Colors.blue,
                  ),
                ),
              const Positioned(
                bottom: 0,
                left: 0,
                child: ColoredBox(
                  color: Colors.white,
                  child: Text(
                    '© OpenStreetMap',
                    style: TextStyle(color: Colors.black, fontSize: 9),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
