import 'dart:math' as math;
import 'dart:io';
import 'dart:typed_data';
import 'package:sqflite/sqflite.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import '../data/api.dart';
import '../data/session.dart';
import 'service_icon.dart';

class ProjectProximity extends StatefulWidget {
  const ProjectProximity({super.key, required this.session});
  final Session session;
  @override
  State<ProjectProximity> createState() => _ProximityState();
}

class _ProximityState extends State<ProjectProximity> {
  Position? fix;
  Json? nearest(Position? position) {
    if(position==null)return null;
    final sites=widget.session.projects.where((p)=>p['active']!=false && p['latitude'] is num && p['longitude'] is num && p['radius'] is num).where((p)=>Geolocator.distanceBetween(position.latitude,position.longitude,(p['latitude'] as num).toDouble(),(p['longitude'] as num).toDouble())<=(p['radius'] as num)).toList()
      ..sort((a,b)=>Geolocator.distanceBetween(position.latitude,position.longitude,(a['latitude'] as num).toDouble(),(a['longitude'] as num).toDouble()).compareTo(Geolocator.distanceBetween(position.latitude,position.longitude,(b['latitude'] as num).toDouble(),(b['longitude'] as num).toDouble())));
    return sites.firstOrNull;
  }
  Future<void> open() async {
    var reading = widget.session.locate();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      elevation: 0,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      constraints: BoxConstraints.tightFor(
        width: MediaQuery.sizeOf(context).width,
      ),
      builder: (c) => StatefulBuilder(
        builder: (c, refresh) => FutureBuilder<Position>(
          future: reading,
          builder: (c, result) {
            final ar = Localizations.localeOf(c).languageCode == 'ar',
                p = result.data, site=nearest(result.data);
            final distance = p == null || site == null
                ? null
                : Geolocator.distanceBetween(
                    p.latitude,
                    p.longitude,
                    (site['latitude'] as num).toDouble(),
                    (site['longitude'] as num).toDouble(),
                  );
            final radius = (site?['radius'] as num?)?.toDouble() ?? 0;
            final siteAddress = site?['address']?.toString().trim();
            final locationLabel = siteAddress != null && siteAddress.isNotEmpty
                ? siteAddress
                : site?['name']?.toString() ?? (ar ? 'لا يوجد موقع عمل' : 'No active site');
            final nearBoundary = distance != null && p != null &&
                (distance - radius).abs() <= p.accuracy;
            final inside = distance != null && distance <= radius;
            final good = const Color(0xff23834d), warning = const Color(0xff9a6a08),
                errorColor = Theme.of(c).colorScheme.error;
            final statusColor = result.hasError ? errorColor : nearBoundary ? warning : inside ? good : errorColor;
            return SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child:_MapLabel(icon:ServiceSymbol.pin,text:site==null?(ar?'أقرب مشروع ضمن النطاق':'Nearest project in range'):locationLabel),
                    ),
                    const SizedBox(height: 14),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(20),
                      child: SizedBox(height: 230, child: ZoneMap(site: site, fix: p,showSiteLabel:true)),
                    ),
                    if (result.connectionState != ConnectionState.done)
                      const Padding(
                        padding: EdgeInsets.only(top: 10),
                        child: LinearProgressIndicator(minHeight: 2),
                      )
                    else if (result.hasError)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: _MapLabel(text:ar?'تعذر تحديد الموقع':'Location unavailable',icon:ServiceSymbol.alert,color:errorColor),
                        ),
                      ),
                    if (distance != null && p != null) ...[
                      const SizedBox(height: 12),
                      Wrap(spacing: 8, runSpacing: 8, children: [
                        _MapLabel(text:'${ar ? 'المسافة' : 'Distance'} · ${distance.round()} ${ar ? 'م' : 'm'}',icon:ServiceSymbol.distance),
                        _MapLabel(text:nearBoundary ? (ar ? 'قرب النطاق' : 'Near boundary') : inside ? (ar ? 'داخل النطاق' : 'Inside zone') : (ar ? 'خارج النطاق' : 'Outside zone'),
                          icon:nearBoundary || !inside?ServiceSymbol.alert:ServiceSymbol.check,color:statusColor),
                      ]),
                    ],
                    const SizedBox(height: 14),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: const Color(0xff0759ea), foregroundColor: Colors.white, minimumSize: const Size.fromHeight(46), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                      onPressed: result.connectionState != ConnectionState.done
                          ? null
                          : () => refresh(() => reading = widget.session.locate()),
                      icon: const Icon(Icons.my_location_outlined, size: 18),
                      label: Text(ar ? 'تحديث الموقع' : 'Refresh location'),
                    ),
                    if (result.hasError)
                      Align(alignment: Alignment.center, child: TextButton(onPressed: Geolocator.openAppSettings, child: Text(ar ? 'إعدادات الموقع' : 'Location settings'))),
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
                child: ZoneMap(fix: fix),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class ZoneMap extends StatefulWidget {
  const ZoneMap({super.key, this.site, this.fix,this.onPick,this.showSiteLabel=false,this.homeStyle=false,this.zoneColor=const Color(0xff0759ea),this.personName,this.expandable=false,this.fullScreen=false});
  final Json? site;
  final Position? fix;
  final bool showSiteLabel;
  final bool homeStyle;
  final Color zoneColor;
  final String? personName;
  final bool expandable;
  final bool fullScreen;
  final void Function(double latitude,double longitude)? onPick;
  @override State<ZoneMap> createState()=>_ZoneMapState();
}
class _ZoneMapCamera{
  const _ZoneMapCamera(this.center,this.zoom);
  final Offset center;
  final double zoom;
}
class _ZoneMapState extends State<ZoneMap>{
  bool _interacted=false;
  Offset _center=Offset.zero,_startCenter=Offset.zero,_startFocal=Offset.zero;
  double _zoom=16,_startZoom=16;
  int? _tileZoom;
  Offset _world(double lat,double lon){
    final radians=lat.clamp(-85.05,85.05).toDouble()*math.pi/180;
    final sine=math.sin(radians);
    return Offset((lon+180)/360,(1-math.log((1+sine)/(1-sine))/(2*math.pi))/2);
  }
  _ZoneMapCamera _fit(Size size){
    final site=widget.site;
    final fix=widget.fix;
    final siteLat=(site?['latitude'] as num?)?.toDouble();
    final siteLon=(site?['longitude'] as num?)?.toDouble();
    final points=<Offset>[
      if(siteLat!=null&&siteLon!=null)_world(siteLat,siteLon),
      if(fix!=null)_world(fix.latitude,fix.longitude),
    ];
    if(points.isEmpty)return _ZoneMapCamera(const Offset(.5,.5),13);
    final latitude=siteLat??fix?.latitude??24.7136;
    final radius=(site?['radius'] as num?)?.toDouble()??0;
    final radiusWorld=radius/(40075016.686*math.cos(latitude*math.pi/180));
    if(siteLat!=null && siteLon!=null){
      final center=_world(siteLat,siteLon),extent=Offset(radiusWorld,radiusWorld);
      points.addAll([center-extent,center+extent]);
    }
    final minX=points.map((p)=>p.dx).reduce((a,b)=>math.min(a,b).toDouble());
    final maxX=points.map((p)=>p.dx).reduce((a,b)=>math.max(a,b).toDouble());
    final minY=points.map((p)=>p.dy).reduce((a,b)=>math.min(a,b).toDouble());
    final maxY=points.map((p)=>p.dy).reduce((a,b)=>math.max(a,b).toDouble());
    final spanX=math.max(maxX-minX,radiusWorld*2).clamp(.00001,1.0).toDouble();
    final spanY=math.max(maxY-minY,radiusWorld*2).clamp(.00001,1.0).toDouble();
    final width=(size.width*.76)/(256*spanX),height=(size.height*.68)/(256*spanY);
    final zoom=(math.log(math.min(width,height))/math.ln2).clamp(3.0,18.0).toDouble();
    return _ZoneMapCamera(Offset((minX+maxX)/2,(minY+maxY)/2),zoom);
  }
  _ZoneMapCamera? _editorCamera;
  _ZoneMapCamera _camera(Size size){
    if(_interacted)return _ZoneMapCamera(_center,_zoom);
    if(widget.onPick!=null)return _editorCamera??=_fit(size);
    return _fit(size);
  }
  void _scaleStart(ScaleStartDetails details,Size size){
    final camera=_camera(size);
    _interacted=true;_startCenter=camera.center;_startZoom=camera.zoom;_startFocal=details.localFocalPoint;
    _center=camera.center;_zoom=camera.zoom;
  }
  void _scaleUpdate(ScaleUpdateDetails details,Size size){
    final zoom=(_startZoom+math.log(details.scale)/math.ln2).clamp(3.0,18.0).toDouble();
    final initialScale=256*math.pow(2,_startZoom).toDouble(),scale=256*math.pow(2,zoom).toDouble();
    final focalWorld=_startCenter+Offset((_startFocal.dx-size.width/2)/initialScale,(_startFocal.dy-size.height/2)/initialScale);
    final center=focalWorld-Offset((details.localFocalPoint.dx-size.width/2)/scale,(details.localFocalPoint.dy-size.height/2)/scale);
    setState((){_center=center;_zoom=zoom;});
  }
  @override
  Widget build(BuildContext context) {
    if(widget.site==null&&widget.fix==null&&!widget.homeStyle)
      return const Center(child: Icon(Icons.location_searching));
    final site=widget.site,fix=widget.fix;
    final ar=Localizations.localeOf(context).languageCode=='ar';
    return ClipRRect(borderRadius:BorderRadius.circular(widget.homeStyle?0:12),child:LayoutBuilder(builder:(context,box){
      final size=Size(box.maxWidth,box.maxHeight);
      final camera=_camera(size);
      final scale=256*math.pow(2,camera.zoom).toDouble();
      var zoom=(camera.zoom.floor()+1).clamp(3,19).toInt();
      // Keep one tile level during a gesture so layers do not rebuild
      // and jump; switch only after zooming well past the level.
      if(_tileZoom!=null && (camera.zoom+1-_tileZoom!).abs()<1.6)zoom=_tileZoom!;
      _tileZoom=zoom;
      final count=1<<zoom;
      final tileSize=scale/count;
      final origin=camera.center*scale-Offset(size.width/2,size.height/2);
      final firstX=(origin.dx/tileSize).floor()-2;
      final lastX=((origin.dx+size.width)/tileSize).floor()+2;
      final firstY=math.max(0,(origin.dy/tileSize).floor()-2).toInt();
      final lastY=math.min(count-1,((origin.dy+size.height)/tileSize).floor()+2).toInt();
      Offset pixel(double latitude,double longitude)=>_world(latitude,longitude)*scale-origin;
      final siteLat=(site?['latitude'] as num?)?.toDouble(),siteLon=(site?['longitude'] as num?)?.toDouble();
      final sitePoint=siteLat==null||siteLon==null?null:pixel(siteLat,siteLon);
      final userPoint=fix==null?null:pixel(fix.latitude,fix.longitude);
      final radius=(site?['radius'] as num?)?.toDouble()??0;
      final radiusPixels=siteLat==null?0.0:radius*scale/(40075016.686*math.cos(siteLat*math.pi/180));
      final diameter=(radius*2).round();
      return GestureDetector(
        behavior:HitTestBehavior.opaque,
        onTapUp:widget.onPick==null?null:(details){
          final world=(origin+details.localPosition)/scale;
          final n=math.pi*(1-2*world.dy.clamp(0,1));
          widget.onPick!(math.atan((math.exp(n)-math.exp(-n))/2)*180/math.pi,(world.dx*360)%360-180);
        },
        onScaleStart:(details)=>_scaleStart(details,size),
        onScaleUpdate:(details)=>_scaleUpdate(details,size),
        onDoubleTap:(){final current=_camera(size);setState((){_interacted=true;_center=current.center;_zoom=(current.zoom+.8).clamp(3.0,18.0).toDouble();});},
        child:ColorFiltered(colorFilter:const ColorFilter.matrix(<double>[
          0.62,0.30,0.10,0,58,
          0.18,0.72,0.12,0,62,
          0.10,0.28,0.86,0,78,
          0,0,0,1,0,
        ]),child:Stack(clipBehavior:Clip.hardEdge,children:[
          Positioned.fill(child:ColoredBox(color:Theme.of(context).colorScheme.surfaceContainerHighest)),
          // Parent-zoom tiles underneath, scaled up, so panning/zooming
          // never shows blank gaps while sharper tiles load.
          for(var x=(firstX/2).floor();x<=(lastX/2).floor();x++)for(var y=math.max(0,(firstY/2).floor());y<=math.min((count/2).ceil()-1,(lastY/2).floor());y++)Positioned(
            left:x*tileSize*2-origin.dx,top:y*tileSize*2-origin.dy,width:tileSize*2,height:tileSize*2,
            child:_TileImage(url:'https://tile.openstreetmap.org/${zoom-1}/${x%(count~/2)}/$y.png')),
          ),
          for(var x=firstX;x<=lastX;x++)for(var y=firstY;y<=lastY;y++)Positioned(
            left:x*tileSize-origin.dx,top:y*tileSize-origin.dy,width:tileSize,height:tileSize,
            child:_TileImage(url:'https://tile.openstreetmap.org/$zoom/${x%count}/$y.png')),
          ),
          if(sitePoint!=null&&radiusPixels>0)Positioned(left:sitePoint.dx-radiusPixels,top:sitePoint.dy-radiusPixels,width:radiusPixels*2,height:radiusPixels*2,
            child:widget.homeStyle?CustomPaint(painter:_DashedCirclePainter(widget.zoneColor)):const DecoratedBox(decoration:BoxDecoration(shape:BoxShape.circle,color:Color(0x40219c73)))),

          if(widget.homeStyle&&sitePoint!=null&&(site?['name']?.toString().trim().isNotEmpty??false))
            Positioned(left:sitePoint.dx,top:sitePoint.dy-radiusPixels-8,child:FractionalTranslation(translation:const Offset(-.5,-1),child:_MapBubble(text:site!['name'].toString().trim(),dark:true))),
          if(widget.homeStyle&&userPoint!=null&&(widget.personName?.trim().isNotEmpty??false))
            Positioned(left:userPoint.dx,top:userPoint.dy-58,child:FractionalTranslation(translation:const Offset(-.5,-1),child:_MapBubble(text:widget.personName!.trim().split(RegExp(r'\s+')).first))),
          if(userPoint!=null)Positioned(left:userPoint.dx-(widget.homeStyle?21:15),top:userPoint.dy-(widget.homeStyle?50:15),
            child:Semantics(label:ar?'موقعك':'Your location',child:widget.homeStyle?CustomPaint(size:const Size(42,50),painter:_PinPainter(widget.zoneColor)):Container(
              width:30,height:30,alignment:Alignment.center,
              decoration:BoxDecoration(color:const Color(0xff2164b8),shape:BoxShape.circle,border:Border.all(color:Colors.white,width:2)),
              child:const ServiceIcon(ServiceSymbol.person,color:Colors.white,size:23),
            ))),
          if(widget.showSiteLabel && sitePoint!=null)...[
            PositionedDirectional(start:8,top:8,end:8,child:Align(alignment:AlignmentDirectional.centerStart,
              child:_MapLabel(icon:ServiceSymbol.pin,text:site?['name']?.toString()??(ar?'موقع العمل':'Work site')))),
            PositionedDirectional(end:8,bottom:22,child:_MapLabel(icon:ServiceSymbol.diameter,text:ar?'قطر النطاق $diameter م':'Zone diameter $diameter m')),
          ],
          if(widget.expandable||widget.fullScreen)PositionedDirectional(start:12,top:widget.fullScreen?54:126,child:Material(
            color:Colors.white,borderRadius:BorderRadius.circular(12),
            child:InkWell(borderRadius:BorderRadius.circular(12),onTap:(){
              if(widget.fullScreen){Navigator.of(context).pop();}
              else{Navigator.of(context).push(MaterialPageRoute<void>(fullscreenDialog:true,builder:(c)=>Scaffold(body:ZoneMap(site:widget.site,fix:widget.fix,homeStyle:true,zoneColor:widget.zoneColor,personName:widget.personName,fullScreen:true))));}
            },child:SizedBox(width:42,height:42,child:Center(child:CustomPaint(size:const Size(20,20),painter:_ExpandIconPainter(close:widget.fullScreen))))),
          )),
          const Positioned(left:5,bottom:4,child:DecoratedBox(decoration:BoxDecoration(color:Color(0xeeffffff),borderRadius:BorderRadius.all(Radius.circular(4))),child:Padding(padding:EdgeInsets.symmetric(horizontal:5,vertical:2),child:Text('© OpenStreetMap ',style:TextStyle(color:Colors.black87,fontSize:9))))),
        ])),
      );
    }));
  }
}

class _MapLabel extends StatelessWidget {
  const _MapLabel({required this.icon,required this.text,this.color});
  final ServiceSymbol icon;
  final String text;
  final Color? color;
  @override Widget build(BuildContext context){
    final theme=Theme.of(context);
    final accent=color??(theme.brightness==Brightness.dark?const Color(0xffa8ceff):const Color(0xff255d91));
    return DecoratedBox(decoration:BoxDecoration(
      color:theme.colorScheme.surface,border:Border.all(color:theme.dividerColor.withValues(alpha:.22)),borderRadius:BorderRadius.circular(12)),
      child:Padding(padding:const EdgeInsetsDirectional.fromSTEB(4,3,9,3),child:Row(mainAxisSize:MainAxisSize.min,children:[
        Container(width:24,height:24,alignment:Alignment.center,decoration:BoxDecoration(
          color:accent.withValues(alpha:.12),borderRadius:BorderRadius.circular(8)),
          child:ServiceIcon(icon,color:accent,size:16)),
        const SizedBox(width:6),
        Flexible(child:Text(text,maxLines:1,overflow:TextOverflow.ellipsis,style:theme.textTheme.labelMedium?.copyWith(fontWeight:FontWeight.w600))),
      ])),
    );
  }
}


/// Geofence circle: 18% fill with a 3px dashed stroke (8 on, 7 off).
class _DashedCirclePainter extends CustomPainter {
  const _DashedCirclePainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2 - 1.5;
    if (radius <= 0) return;
    canvas.drawCircle(
      center,
      radius,
      Paint()..color = color.withValues(alpha: 0.18),
    );
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;
    final circumference = 2 * math.pi * radius;
    const dash = 8.0, gap = 7.0;
    var travelled = 0.0;
    while (travelled < circumference) {
      final sweep = math.min(dash, circumference - travelled) / radius;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        travelled / radius,
        sweep,
        false,
        stroke,
      );
      travelled += dash + gap;
    }
  }

  @override
  bool shouldRepaint(_DashedCirclePainter old) => old.color != color;
}


/// Modern map pin: teardrop with a white centre, no shadow.
class _PinPainter extends CustomPainter {
  const _PinPainter(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(size.width / 2, size.height)
      ..cubicTo(size.width * .18, size.height * .72, 0, size.height * .55, 0, size.height * .36)
      ..arcToPoint(Offset(size.width, size.height * .36),
          radius: Radius.circular(size.width / 2), clockwise: true)
      ..cubicTo(size.width, size.height * .55, size.width * .82, size.height * .72, size.width / 2, size.height)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
    canvas.drawCircle(Offset(size.width / 2, size.height * .36), size.width * .19, Paint()..color = Colors.white);
  }
  @override
  bool shouldRepaint(_PinPainter old) => old.color != color;
}

/// Simple modern text bubble with a small downward arrow, no shadow.
class _MapBubble extends StatelessWidget {
  const _MapBubble({required this.text, this.dark = false});
  final String text;
  final bool dark;
  @override
  Widget build(BuildContext context) {
    final bg = dark ? const Color(0xff12233d) : Colors.white;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 4),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: dark ? bg : const Color(0xffe2e8f0)),
        ),
        child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis,
            style: TextStyle(color: dark ? Colors.white : const Color(0xff12233d), fontSize: 12, fontWeight: FontWeight.w700)),
      ),
      CustomPaint(size: const Size(12, 6), painter: _BubbleArrowPainter(bg)),
    ]);
  }
}

class _BubbleArrowPainter extends CustomPainter {
  const _BubbleArrowPainter(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width / 2, size.height)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }
  @override
  bool shouldRepaint(_BubbleArrowPainter old) => old.color != color;
}


/// Expand / close glyph drawn by hand so no new icon font asset is added.
class _ExpandIconPainter extends CustomPainter {
  const _ExpandIconPainter({required this.close});
  final bool close;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xff12233d)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round;
    if (close) {
      canvas.drawLine(const Offset(4, 4), Offset(size.width - 4, size.height - 4), paint);
      canvas.drawLine(Offset(size.width - 4, 4), Offset(4, size.height - 4), paint);
      return;
    }
    const arm = 6.0;
    for (final (x, y, dx, dy) in [(2.0, 2.0, 1.0, 1.0), (size.width - 2, 2.0, -1.0, 1.0), (2.0, size.height - 2, 1.0, -1.0), (size.width - 2, size.height - 2, -1.0, -1.0)]) {
      canvas.drawLine(Offset(x, y + dy * arm), Offset(x, y), paint);
      canvas.drawLine(Offset(x, y), Offset(x + dx * arm, y), paint);
    }
  }
  @override
  bool shouldRepaint(_ExpandIconPainter old) => old.close != close;
}


/// Map tile with a persistent on-disk cache (SQLite) plus an in-memory
/// LRU, so tiles load once and panning/zooming stays smooth offline too.
class _TileImage extends StatefulWidget {
  const _TileImage({required this.url});
  final String url;
  @override
  State<_TileImage> createState() => _TileImageState();
}

class _TileImageState extends State<_TileImage> {
  static final _memory = <String, Uint8List>{};
  static Database? _db;
  static Future<Database> _database() async {
    if (_db != null) return _db!;
    _db = await openDatabase('map_tiles.db', version: 1,
        onCreate: (db, _) => db.execute(
            'CREATE TABLE tiles(url TEXT PRIMARY KEY, bytes BLOB, at INTEGER)'));
    return _db!;
  }

  Uint8List? _bytes;
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(_TileImage old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url) _load();
  }

  Future<void> _load() async {
    final url = widget.url;
    final hit = _memory[url];
    if (hit != null) {
      if (mounted) setState(() => _bytes = hit);
      return;
    }
    try {
      final db = await _database();
      final rows = await db.query('tiles', where: 'url = ?', whereArgs: [url], limit: 1);
      if (rows.isNotEmpty) {
        final bytes = rows.first['bytes'] as Uint8List;
        _remember(url, bytes);
        if (mounted && widget.url == url) setState(() => _bytes = bytes);
        return;
      }
      final client = HttpClient();
      final request = await client.getUrl(Uri.parse(url));
      request.headers.set(HttpHeaders.userAgentHeader, 'com.beyondtrack.attendance/1.0');
      final response = await request.close();
      final builder = BytesBuilder();
      await for (final chunk in response) {
        builder.add(chunk);
      }
      client.close();
      final bytes = builder.toBytes();
      if (response.statusCode == 200 && bytes.isNotEmpty) {
        _remember(url, bytes);
        await db.insert('tiles',
            {'url': url, 'bytes': bytes, 'at': DateTime.now().millisecondsSinceEpoch},
            conflictAlgorithm: ConflictAlgorithm.replace);
        // Keep the cache bounded: drop the oldest beyond 4000 tiles.
        await db.execute(
            'DELETE FROM tiles WHERE url IN (SELECT url FROM tiles ORDER BY at DESC LIMIT -1 OFFSET 4000)');
        if (mounted && widget.url == url) setState(() => _bytes = bytes);
      }
    } catch (_) {}
  }

  static void _remember(String url, Uint8List bytes) {
    _memory[url] = bytes;
    if (_memory.length > 600) _memory.remove(_memory.keys.first);
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes ?? _memory[widget.url];
    if (bytes == null) return const SizedBox.expand();
    return Image.memory(bytes, fit: BoxFit.cover, gaplessPlayback: true,
        filterQuality: FilterQuality.high);
  }
}
