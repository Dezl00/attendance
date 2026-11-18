import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import '../data/api.dart';
import '../data/session.dart';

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
            Widget badge(String text, IconData icon, {Color? color, Color? fill}) =>
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                  decoration: BoxDecoration(
                    color: fill ?? Theme.of(c).colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(icon, size: 15, color: color ?? Theme.of(c).colorScheme.onSurfaceVariant),
                    const SizedBox(width: 5),
                    Flexible(child:Text(text,maxLines:1,overflow:TextOverflow.ellipsis,style:TextStyle(fontSize:12,fontWeight:FontWeight.w600,color:color ?? Theme.of(c).colorScheme.onSurfaceVariant))),
                  ]),
                );
            return SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: badge(
                        locationLabel,
                        Icons.location_on_outlined,
                        color: Theme.of(c).colorScheme.onSurface,
                      ),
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
                          child: badge(ar ? 'تعذر تحديد الموقع' : 'Location unavailable', Icons.warning_amber_rounded, color: errorColor),
                        ),
                      ),
                    if (distance != null && p != null) ...[
                      const SizedBox(height: 12),
                      Wrap(spacing: 8, runSpacing: 8, children: [
                        badge('${ar ? 'المسافة' : 'Distance'} · ${distance.round()} ${ar ? 'م' : 'm'}', Icons.near_me_outlined, color: const Color(0xff175da6)),
                        badge(nearBoundary ? (ar ? 'قرب النطاق' : 'Near boundary') : inside ? (ar ? 'داخل النطاق' : 'Inside zone') : (ar ? 'خارج النطاق' : 'Outside zone'),
                          nearBoundary ? Icons.warning_amber_rounded : inside ? Icons.check_circle_outline : Icons.location_off_outlined,
                          color: statusColor, fill: statusColor.withValues(alpha:.10)),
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
                child: ZoneMap(site: widget.project, fix: fix),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class ZoneMap extends StatefulWidget {
  const ZoneMap({super.key, this.site, this.fix,this.showSiteLabel=false});
  final Json? site;
  final Position? fix;
  final bool showSiteLabel;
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
  static const _tileBase='https://tile.openstreetmap.org';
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
  _ZoneMapCamera _camera(Size size)=>_interacted?_ZoneMapCamera(_center,_zoom):_fit(size);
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
    if(widget.site==null&&widget.fix==null)
      return const Center(child: Icon(Icons.location_searching));
    final site=widget.site,fix=widget.fix;
    final ar=Localizations.localeOf(context).languageCode=='ar';
    return ClipRRect(borderRadius:BorderRadius.circular(12),child:LayoutBuilder(builder:(context,box){
      final size=Size(box.maxWidth,box.maxHeight);
      final camera=_camera(size);
      final scale=256*math.pow(2,camera.zoom).toDouble();
      final zoom=camera.zoom.floor().clamp(3,18).toInt();
      final count=1<<zoom;
      final tileSize=scale/count;
      final origin=camera.center*scale-Offset(size.width/2,size.height/2);
      final firstX=(origin.dx/tileSize).floor();
      final lastX=((origin.dx+size.width)/tileSize).floor();
      final firstY=math.max(0,(origin.dy/tileSize).floor()).toInt();
      final lastY=math.min(count-1,((origin.dy+size.height)/tileSize).floor()).toInt();
      Offset pixel(double latitude,double longitude)=>_world(latitude,longitude)*scale-origin;
      final siteLat=(site?['latitude'] as num?)?.toDouble(),siteLon=(site?['longitude'] as num?)?.toDouble();
      final sitePoint=siteLat==null||siteLon==null?null:pixel(siteLat,siteLon);
      final userPoint=fix==null?null:pixel(fix.latitude,fix.longitude);
      final radius=(site?['radius'] as num?)?.toDouble()??0;
      final radiusPixels=siteLat==null?0.0:radius*scale/(40075016.686*math.cos(siteLat*math.pi/180));
      final diameter=(radius*2).round();
      return GestureDetector(
        behavior:HitTestBehavior.opaque,
        onScaleStart:(details)=>_scaleStart(details,size),
        onScaleUpdate:(details)=>_scaleUpdate(details,size),
        onDoubleTap:(){final current=_camera(size);setState((){_interacted=true;_center=current.center;_zoom=(current.zoom+.8).clamp(3.0,18.0).toDouble();});},
        child:Stack(clipBehavior:Clip.hardEdge,children:[
          Positioned.fill(child:ColoredBox(color:Theme.of(context).colorScheme.surfaceContainerHighest)),
          for(var x=firstX;x<=lastX;x++)for(var y=firstY;y<=lastY;y++)Positioned(
            left:x*tileSize-origin.dx,top:y*tileSize-origin.dy,width:tileSize,height:tileSize,
            child:Image.network('$_tileBase/$zoom/${x%count}/$y.png',fit:BoxFit.cover,
              headers:const {'User-Agent':'com.beyondtrack.attendance/1.0'},
              errorBuilder:(_,__,___)=>ColoredBox(color:Theme.of(context).colorScheme.surfaceContainerHighest)),
          ),
          if(sitePoint!=null&&radiusPixels>0)Positioned(left:sitePoint.dx-radiusPixels,top:sitePoint.dy-radiusPixels,width:radiusPixels*2,height:radiusPixels*2,
            child:DecoratedBox(decoration:BoxDecoration(shape:BoxShape.circle,color:const Color(0x202a8f86),border:Border.all(color:const Color(0xff268779),width:2)))),
          if(sitePoint!=null)Positioned(left:sitePoint.dx-12,top:sitePoint.dy-12,
            child:_MapMarker(label:site?['name']?.toString()??(ar?'موقع العمل':'Work site'),icon:Icons.business_rounded,color:const Color(0xff126c61),size:24)),
          if(userPoint!=null)Positioned(left:userPoint.dx-16,top:userPoint.dy-37,
            child:Column(children:[
              _MapMarker(label:ar?'موقعك':'Your location',icon:Icons.person_rounded,color:const Color(0xff165cc5),size:32),
              Container(width:6,height:6,decoration:const BoxDecoration(color:Color(0xff165cc5),shape:BoxShape.circle)),
            ])),
          if(widget.showSiteLabel && sitePoint!=null)...[
            PositionedDirectional(start:8,top:8,end:8,child:Align(alignment:AlignmentDirectional.centerStart,
              child:_MapLabel(icon:Icons.business_rounded,text:site?['name']?.toString()??(ar?'موقع العمل':'Work site')))),
            PositionedDirectional(end:8,bottom:22,child:_MapLabel(icon:Icons.straighten_rounded,text:ar?'قطر النطاق $diameter م':'Zone diameter $diameter m')),
          ],
          const Positioned(left:5,bottom:4,child:DecoratedBox(decoration:BoxDecoration(color:Color(0xeeffffff),borderRadius:BorderRadius.all(Radius.circular(4))),child:Padding(padding:EdgeInsets.symmetric(horizontal:5,vertical:2),child:Text('© OpenStreetMap',style:TextStyle(color:Colors.black87,fontSize:9))))),
        ]),
      );
    }));
  }
}

class _MapMarker extends StatelessWidget {
  const _MapMarker({required this.label,required this.icon,required this.color,required this.size});
  final String label;
  final IconData icon;
  final Color color;
  final double size;
  @override Widget build(BuildContext context)=>Semantics(label:label,child:Container(
    width:size,height:size,
    decoration:BoxDecoration(color:color,shape:BoxShape.circle,border:Border.all(color:Colors.white,width:2),
      boxShadow:const [BoxShadow(color:Color(0x40000000),blurRadius:5,offset:Offset(0,2))]),
    child:Icon(icon,color:Colors.white,size:size*.6),
  ));
}

class _MapLabel extends StatelessWidget {
  const _MapLabel({required this.icon,required this.text});
  final IconData icon;
  final String text;
  @override Widget build(BuildContext context)=>Material(color:Theme.of(context).colorScheme.surface,
    elevation:2,shadowColor:Colors.black26,borderRadius:BorderRadius.circular(16),child:Padding(
      padding:const EdgeInsets.symmetric(horizontal:10,vertical:5),child:Row(mainAxisSize:MainAxisSize.min,children:[
        Icon(icon,size:15,color:Theme.of(context).colorScheme.primary),
        const SizedBox(width:5),
        Flexible(child:Text(text,maxLines:1,overflow:TextOverflow.ellipsis,style:Theme.of(context).textTheme.labelMedium)),
      ]),
    ));
}
