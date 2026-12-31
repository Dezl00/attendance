import 'dart:math' as math;
import 'package:maplibre_gl/maplibre_gl.dart';
import 'dart:async';
import 'package:flutter/foundation.dart';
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
    StreamSubscription<Position>? live;
    void Function(void Function())? refreshSheet;
    // After the first fix, keep the sheet's pin and distance live
    // while it is open; cancelled when the sheet closes.
    reading.then((_) {
      live = widget.session.positionStream().listen((fix) {
        if (fix.isMocked) return;
        refreshSheet?.call(() => reading = Future.value(fix));
      }, onError: (_) {});
    }, onError: (_) {});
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
        builder: (c, refresh) {
          refreshSheet = refresh;
          return FutureBuilder<Position>(
          future: reading,
          builder: (c, result) {
            final ar = Localizations.localeOf(c).languageCode == 'ar',
                roaming=widget.session.user?['mobile_attendance']==true,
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
            final statusColor = result.hasError ? errorColor : roaming&&site==null ? good : nearBoundary ? warning : inside ? good : errorColor;
            return SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child:_MapLabel(icon:ServiceSymbol.pin,text:site==null?(roaming?(ar?'الحضور متاح دون نطاق مشروع':'Attendance is enabled outside project zones'):(ar?'أقرب مشروع ضمن النطاق':'Nearest project in range')):locationLabel),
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
                    if (roaming && site == null && result.connectionState == ConnectionState.done && !result.hasError)
                      Padding(padding:const EdgeInsets.only(top:10),child:_MapLabel(text:ar?'سيُحفظ موقعك عند تسجيل الحضور':'Your location is saved when you clock in',icon:ServiceSymbol.check,color:good)),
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
          );
        },
      ),
    );
    await live?.cancel();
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
  const ZoneMap({super.key, this.site, this.sites, this.fix,this.fixListenable,this.zoneColorListenable,this.onPick,this.showSiteLabel=false,this.homeStyle=false,this.zoneColor=const Color(0xff0759ea),this.personName,this.expandable=false,this.fullScreen=false,this.onFullscreenChanged});
  final Json? site;
  // All active sites, shown together (admins with attendance
  // tracking). Null keeps the single-site behaviour for everyone
  // else. Each circle is blue when the person is inside its zone
  // and red when outside, exactly the current colours.
  final List<Json>? sites;
  final Position? fix;
  // When given, the pin follows these live fixes (home + fullscreen)
  // and the pin/circle colour follows the live zone colour.
  final ValueListenable<Position?>? fixListenable;
  final ValueListenable<Color>? zoneColorListenable;
  final bool showSiteLabel;
  final bool homeStyle;
  final Color zoneColor;
  final String? personName;
  final bool expandable;
  final bool fullScreen;
  // Lets Home keep its live GPS stream running while the fullscreen
  // route covers it, so the fullscreen pin keeps moving.
  final void Function(bool open)? onFullscreenChanged;
  final void Function(double latitude,double longitude)? onPick;
  @override State<ZoneMap> createState()=>_ZoneMapState();
}

/// MapLibre vector map (OpenFreeMap styles) with the app's own overlays:
/// pin, name bubbles, dashed geofence circle and expand button are Flutter
/// widgets projected with the same Web-Mercator math MapLibre renders with,
/// so they track pan/zoom frame by frame. Positron in light theme, Fiord
/// in dark theme.
class _ZoneMapState extends State<ZoneMap> with SingleTickerProviderStateMixin{
  MapLibreMapController? _controller;
  CameraPosition? _camera;
  Size? _size;
  bool _interacted=false;
  Position? _liveFix;
  Color? _liveZoneColor;
  bool _framed=false;
  // Pulsing ring around the pin, coloured like the pin itself
  // (blue inside the zone, red outside).
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  )..repeat();

  Position? get _effectiveFix => _liveFix ?? widget.fix;
  Color get _effectiveZoneColor => _liveZoneColor ?? widget.zoneColor;

  @override
  void initState(){
    super.initState();
    _liveFix = widget.fixListenable?.value;
    _liveZoneColor = widget.zoneColorListenable?.value;
    _framed = _effectiveFix != null;
    widget.fixListenable?.addListener(_onLiveFix);
    widget.zoneColorListenable?.addListener(_onLiveZoneColor);
  }

  @override
  void dispose(){
    _pulse.dispose();
    widget.fixListenable?.removeListener(_onLiveFix);
    widget.zoneColorListenable?.removeListener(_onLiveZoneColor);
    super.dispose();
  }

  void _onLiveZoneColor(){
    if(!mounted)return;
    setState(()=>_liveZoneColor = widget.zoneColorListenable?.value);
  }

  void _onLiveFix(){
    final fix = widget.fixListenable?.value;
    if(!mounted||fix==null)return;
    setState(()=>_liveFix = fix);
    _followOrFrame();
  }

  // First fix frames the opening scene; later fixes glide the camera
  // after the person at the current zoom, until a manual pan/zoom.
  void _followOrFrame(){
    if(_interacted)return;
    if(!_framed){
      _framed = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if(mounted&&!_interacted)setState(_refit);
      });
      return;
    }
    final size=_size, fix=_effectiveFix, camera=_camera;
    if(size==null||size.isEmpty||fix==null||camera==null)return;
    final target=_shifted(
      CameraPosition(target:LatLng(fix.latitude,fix.longitude),zoom:camera.zoom),
      size,
    );
    _camera=target;
    _controller?.animateCamera(CameraUpdate.newCameraPosition(target));
  }

  Offset _world(double lat,double lon){
    final radians=lat.clamp(-85.05,85.05).toDouble()*math.pi/180;
    final sine=math.sin(radians);
    return Offset((lon+180)/360,(1-math.log((1+sine)/(1-sine))/(2*math.pi))/2);
  }
  double _latOf(double worldY){
    final n=math.pi*(1-2*worldY.clamp(0,1));
    return math.atan((math.exp(n)-math.exp(-n))/2)*180/math.pi;
  }
  // On the home screen the map widget extends under the header and the
  // bottom card, so its geometric centre sits low in the visible strip.
  // Shift the camera target south by 11% of the widget height (the
  // home map is min(760, 0.86*screenHeight)+36 tall on Android too)
  // so the pin centres in the visible
  // strip between header and card. Fullscreen is untouched.
  CameraPosition _shifted(CameraPosition camera,Size size){
    if(!widget.homeStyle||widget.fullScreen)return camera;
    final dyWorld=(size.height*.11)/(512*math.pow(2,camera.zoom));
    final world=_world(camera.target.latitude,camera.target.longitude);
    return CameraPosition(
      target:LatLng(_latOf(world.dy+dyWorld),camera.target.longitude),
      zoom:camera.zoom,
    );
  }
  CameraPosition _fit(Size size){
    final site=widget.site;
    final fix=_effectiveFix;
    final siteLat=(site?['latitude'] as num?)?.toDouble();
    final siteLon=(site?['longitude'] as num?)?.toDouble();
    final points=<Offset>[
      if(siteLat!=null&&siteLon!=null)_world(siteLat,siteLon),
      if(fix!=null)_world(fix.latitude,fix.longitude),
    ];
    if(points.isEmpty){
      return _shifted(const CameraPosition(target:LatLng(24.7136,46.6753),zoom:12),size);
    }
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
    // MapLibre zoom counts a 512px world at zoom 0.
    final width=(size.width*.56)/(512*spanX),height=(size.height*.46)/(512*spanY);
    final fitZoom=(math.log(math.min(width,height))/math.ln2).clamp(2.0,18.0).toDouble();
    // Opening scene is the person's location, moderately zoomed out so
    // the pin and name bubble are visible. When the project is close,
    // frame person + whole circle; when it is far, stay on the person
    // instead of shrinking both into a wide shot.
    if(fix!=null){
      if(fitZoom<14.5){
        return _shifted(CameraPosition(target:LatLng(fix.latitude,fix.longitude),zoom:14.8),size);
      }
      return _shifted(CameraPosition(
        target:LatLng(_latOf((minY+maxY)/2),(minX+maxX)/2*360-180),
        zoom:math.min(fitZoom,15.2),
      ),size);
    }
    return _shifted(CameraPosition(
      target:LatLng(_latOf((minY+maxY)/2),(minX+maxX)/2*360-180),
      zoom:fitZoom,
    ),size);
  }
  void _refit(){
    final size=_size;
    if(size==null||size.isEmpty)return;
    final target=_fit(size);
    _camera=target;
    final controller=_controller;
    if(controller!=null){
      controller.moveCamera(CameraUpdate.newCameraPosition(target));
    }
  }
  @override
  void didUpdateWidget(ZoneMap old){
    super.didUpdateWidget(old);
    if(old.fixListenable!=widget.fixListenable){
      old.fixListenable?.removeListener(_onLiveFix);
      widget.fixListenable?.addListener(_onLiveFix);
      _liveFix = widget.fixListenable?.value;
    }
    if(old.zoneColorListenable!=widget.zoneColorListenable){
      old.zoneColorListenable?.removeListener(_onLiveZoneColor);
      widget.zoneColorListenable?.addListener(_onLiveZoneColor);
      _liveZoneColor = widget.zoneColorListenable?.value;
    }
    // Live fixes arrive through the listener; plain fix/site changes
    // (sheet, admin pick) frame once, then follow gently.
    if(widget.fixListenable==null&&!_interacted&&(old.site!=widget.site||old.fix!=widget.fix)){
      if(old.fix==null&&widget.fix!=null)_framed=false;
      _followOrFrame();
    }
  }
  // Every active site projected to screen space with its own
  // inside/outside state against the live fix.
  List<({Offset point,double radiusPixels,bool inside,String name})>
      _siteEntries(Offset Function(double,double) pixel){
    final fix=_effectiveFix;
    final entries=<({Offset point,double radiusPixels,bool inside,String name})>[];
    for(final entry in widget.sites??const <Json>[]){
      final lat=(entry['latitude'] as num?)?.toDouble();
      final lon=(entry['longitude'] as num?)?.toDouble();
      final radius=(entry['radius'] as num?)?.toDouble()??0;
      if(lat==null||lon==null||radius<=0)continue;
      final scale=512*math.pow(2,(_camera?.zoom??12)).toDouble();
      final radiusPixels=radius*scale/(40075016.686*math.cos(lat*math.pi/180));
      final inside=fix!=null&&Geolocator.distanceBetween(
              fix.latitude,fix.longitude,lat,lon)<=radius;
      entries.add((point:pixel(lat,lon),radiusPixels:radiusPixels,
          inside:inside,name:entry['name']?.toString().trim()??''));
    }
    // Outside zones first so the inside (blue) zone draws on top.
    entries.sort((a,b)=>(a.inside?1:0).compareTo(b.inside?1:0));
    return entries;
  }
  @override
  Widget build(BuildContext context) {
    if(widget.site==null&&_effectiveFix==null&&!widget.homeStyle){
      return const Center(child: Icon(Icons.location_searching));
    }
    final site=widget.site,fix=_effectiveFix;
    final ar=Localizations.localeOf(context).languageCode=='ar';
    final dark=Theme.of(context).brightness==Brightness.dark;
    final style=dark
        ? 'https://be-gro.vercel.app/map-styles/fiord.json'
        : 'https://be-gro.vercel.app/map-styles/positron.json';
    // The mini preview inside a tappable card must not eat the card's tap.
    final interactive=widget.homeStyle||widget.showSiteLabel||widget.onPick!=null;
    return ClipRRect(borderRadius:BorderRadius.circular(widget.homeStyle?0:12),child:LayoutBuilder(builder:(context,box){
      final size=Size(box.maxWidth,box.maxHeight);
      _size=size;
      final camera=_camera??=_fit(size);
      final scale=512*math.pow(2,camera.zoom).toDouble();
      final origin=_world(camera.target.latitude,camera.target.longitude)*scale
          -Offset(size.width/2,size.height/2);
      Offset pixel(double latitude,double longitude)=>_world(latitude,longitude)*scale-origin;
      final siteLat=(site?['latitude'] as num?)?.toDouble(),siteLon=(site?['longitude'] as num?)?.toDouble();
      final sitePoint=siteLat==null||siteLon==null?null:pixel(siteLat,siteLon);
      final userPoint=fix==null?null:pixel(fix.latitude,fix.longitude);
      final radius=(site?['radius'] as num?)?.toDouble()??0;
      final radiusPixels=siteLat==null?0.0:radius*scale/(40075016.686*math.cos(siteLat*math.pi/180));
      final diameter=(radius*2).round();
      return Stack(clipBehavior:Clip.hardEdge,children:[
        Positioned.fill(child:MapLibreMap(
          key:ValueKey(style),
          styleString:style,
          initialCameraPosition:camera,
          trackCameraPosition:true,
          compassEnabled:false,
          rotateGesturesEnabled:false,
          tiltGesturesEnabled:false,
          scrollGesturesEnabled:interactive,
          zoomGesturesEnabled:interactive,
          dragEnabled:interactive,
          minMaxZoomPreference:const MinMaxZoomPreference(2,18),
          onMapCreated:(controller)=>_controller=controller,
          onCameraMoveStarted:(reason){
            if(reason==CameraMoveReason.gesture)_interacted=true;
          },
          onCameraMove:(position){
            if(mounted)setState(()=>_camera=position);
          },
          onMapClick:widget.onPick==null?null:(_,latLng)=>
              widget.onPick!(latLng.latitude,latLng.longitude),
        )),
        if(widget.sites!=null)
          for(final entry in _siteEntries(pixel)) ...[
            Positioned(left:entry.point.dx-entry.radiusPixels,top:entry.point.dy-entry.radiusPixels,width:entry.radiusPixels*2,height:entry.radiusPixels*2,
              child:IgnorePointer(child:CustomPaint(painter:_DashedCirclePainter(entry.inside?const Color(0xff0759ea):const Color(0xffdc2626))))),
            if(widget.homeStyle&&entry.name.isNotEmpty)
              Positioned(left:entry.point.dx,top:entry.point.dy-entry.radiusPixels-8,child:IgnorePointer(child:FractionalTranslation(translation:const Offset(-.5,-1),child:_MapBubble(text:entry.name,dark:true)))),
          ]
        else ...[
          if(sitePoint!=null&&radiusPixels>0)Positioned(left:sitePoint.dx-radiusPixels,top:sitePoint.dy-radiusPixels,width:radiusPixels*2,height:radiusPixels*2,
            child:IgnorePointer(child:widget.homeStyle?CustomPaint(painter:_DashedCirclePainter(_effectiveZoneColor)):const DecoratedBox(decoration:BoxDecoration(shape:BoxShape.circle,color:Color(0x40219c73))))),
          if(widget.homeStyle&&sitePoint!=null&&(site?['name']?.toString().trim().isNotEmpty??false))
            Positioned(left:sitePoint.dx,top:sitePoint.dy-radiusPixels-8,child:IgnorePointer(child:FractionalTranslation(translation:const Offset(-.5,-1),child:_MapBubble(text:site!['name'].toString().trim(),dark:true)))),
        ],
        if(widget.homeStyle&&userPoint!=null&&(widget.personName?.trim().isNotEmpty??false))
          Positioned(left:userPoint.dx,top:userPoint.dy-66,child:IgnorePointer(child:FractionalTranslation(translation:const Offset(-.5,-1),child:_MapBubble(text:widget.personName!.trim().split(RegExp(r'\s+')).first,dark:true)))),
        if(widget.homeStyle&&userPoint!=null)Positioned(left:userPoint.dx-28,top:userPoint.dy-28,width:56,height:56,child:IgnorePointer(child:AnimatedBuilder(animation:_pulse,builder:(context,child){
          final t=_pulse.value;
          return CustomPaint(painter:_PulseRingPainter(_effectiveZoneColor,t));
        }))),
        if(userPoint!=null)Positioned(left:userPoint.dx-(widget.homeStyle?21:15),top:userPoint.dy-(widget.homeStyle?50:15),
          child:IgnorePointer(child:Semantics(label:ar?'موقعك':'Your location',child:widget.homeStyle?CustomPaint(size:const Size(42,50),painter:_PinPainter(_effectiveZoneColor)):Container(
            width:30,height:30,alignment:Alignment.center,
            decoration:BoxDecoration(color:const Color(0xff2164b8),shape:BoxShape.circle,border:Border.all(color:Colors.white,width:2)),
            child:const ServiceIcon(ServiceSymbol.person,color:Colors.white,size:23),
          )))),
        if(widget.showSiteLabel && sitePoint!=null)...[
          PositionedDirectional(start:8,top:8,end:8,child:Align(alignment:AlignmentDirectional.centerStart,
            child:_MapLabel(icon:ServiceSymbol.pin,text:site?['name']?.toString()??(ar?'موقع العمل':'Work site')))),
          PositionedDirectional(end:8,bottom:22,child:_MapLabel(icon:ServiceSymbol.diameter,text:ar?'قطر النطاق $diameter م':'Zone diameter $diameter m')),
        ],
        if(widget.expandable||widget.fullScreen)PositionedDirectional(start:12,top:widget.fullScreen?46:114,child:Material(
          color:Colors.white,borderRadius:BorderRadius.circular(12),
          child:InkWell(borderRadius:BorderRadius.circular(12),onTap:()async{
            if(widget.fullScreen){Navigator.of(context).pop();}
            else{
              final notify=widget.onFullscreenChanged;
              notify?.call(true);
              await Navigator.of(context).push(MaterialPageRoute<void>(fullscreenDialog:true,builder:(c)=>Scaffold(body:ZoneMap(site:widget.site,sites:widget.sites,fix:_effectiveFix,fixListenable:widget.fixListenable,zoneColorListenable:widget.zoneColorListenable,homeStyle:true,zoneColor:_effectiveZoneColor,personName:widget.personName,fullScreen:true))));
              notify?.call(false);
            }
          },child:SizedBox(width:42,height:42,child:Center(child:CustomPaint(size:const Size(20,20),painter:_ExpandIconPainter(close:widget.fullScreen))))),
        )),
        if((widget.expandable||widget.fullScreen)&&fix!=null)PositionedDirectional(start:12,top:widget.fullScreen?96:164,child:Material(
          color:Colors.white,borderRadius:BorderRadius.circular(12),
          child:InkWell(borderRadius:BorderRadius.circular(12),onTap:(){
            final controller=_controller;if(controller==null)return;
            _interacted=false;
            // Gentle zoom: only up to 15.5, never a big jump, and never
            // zoom back out if the user is already closer than that.
            final zoom=camera.zoom<15.5?15.5:camera.zoom;
            controller.animateCamera(CameraUpdate.newCameraPosition(
              _shifted(CameraPosition(target:LatLng(fix.latitude,fix.longitude),zoom:zoom),_size??size),
            ));
          },child:SizedBox(width:42,height:42,child:Center(child:CustomPaint(size:const Size(22,22),painter:_LocateIconPainter())))),
        )),
      ]);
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

class _PulseRingPainter extends CustomPainter {
  const _PulseRingPainter(this.color, this.t);
  final Color color;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = 12 + 14 * t;
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = color.withValues(alpha: 0.55 * (1 - t))
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_PulseRingPainter old) =>
      old.color != color || old.t != t;
}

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
    // Person and project bubbles share the same dark fill in both modes.
    final bg = dark ? const Color(0xff12233d) : Colors.white;
    final darkMode = Theme.of(context).brightness==Brightness.dark;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis,
            style: TextStyle(color: dark ? (darkMode ? const Color(0xffe8eef7) : Colors.white) : const Color(0xff12233d), fontSize: 15, fontWeight: FontWeight.w700, shadows: const [])),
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


/// Locate-me glyph (ring, centre dot, ticks) drawn by hand so no new
/// icon font asset is added.
class _LocateIconPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final ring = Paint()
      ..color = const Color(0xff0759ea)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2;
    canvas.drawCircle(center, size.width * .30, ring);
    canvas.drawCircle(center, 3.2, Paint()..color = const Color(0xff0759ea));
    final tick = Paint()
      ..color = const Color(0xff0759ea)
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(center.dx, 1), Offset(center.dx, 5), tick);
    canvas.drawLine(Offset(center.dx, size.height - 5), Offset(center.dx, size.height - 1), tick);
    canvas.drawLine(Offset(1, center.dy), Offset(5, center.dy), tick);
    canvas.drawLine(Offset(size.width - 5, center.dy), Offset(size.width - 1, center.dy), tick);
  }
  @override
  bool shouldRepaint(_LocateIconPainter old) => false;
}
