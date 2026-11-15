import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import '../data/session.dart';
import 'common.dart';

class ProjectProximity extends StatefulWidget {
  const ProjectProximity({super.key,required this.session});
  final Session session;
  @override State<ProjectProximity> createState()=>_ProjectProximityState();
}
class _ProjectProximityState extends State<ProjectProximity> {
  Position? position;
  Object? error;
  bool loading=false;
  Future<void> locate() async {
    if(loading)return;
    setState(()=>loading=true);
    try {final fix=await widget.session.locate();if(mounted)setState((){position=fix;error=null;});}
    catch(e){if(mounted)setState(()=>error=e);}
    finally{if(mounted)setState(()=>loading=false);}
  }
  @override Widget build(BuildContext context) {
    final ar=Localizations.localeOf(context).languageCode=='ar';
    final fix=position;
    return Panel(children:[
      Row(children:[Expanded(child:Text(ar?'موقعك ونطاق الحضور':'Your location and attendance zone',style:Theme.of(context).textTheme.titleMedium)),
        IconButton(tooltip:ar?'تحديث الموقع':'Refresh location',onPressed:loading?null:locate,icon:loading?const SizedBox.square(dimension:20,child:CircularProgressIndicator(strokeWidth:2)):const Icon(Icons.my_location))]),
      if(error!=null)Hint(error!,retry:locate),
      if(fix==null)Text(ar?'اضغط لتحديد موقعك وقياس المسافة إلى مواقع العمل.':'Locate yourself to measure distance to work sites.'),
      if(fix!=null)...[
        Text(ar?'دقة القياس: ±${fix.accuracy.round()} متر':'Accuracy: ±${fix.accuracy.round()} m'),
        for(final project in widget.session.projects)Builder(builder:(context){
          final distance=Geolocator.distanceBetween(fix.latitude,fix.longitude,(project['latitude'] as num).toDouble(),(project['longitude'] as num).toDouble());
          final radius=(project['radius'] as num).toDouble();
          final uncertain=(distance-radius).abs()<=fix.accuracy;
          final inside=distance<=radius;
          final label=uncertain?(ar?'قرب حدود النطاق — يلزم قياس أدق':'Near boundary — more accuracy needed'):inside?(ar?'داخل النطاق':'Inside zone'):(ar?'خارج النطاق':'Outside zone');
          return ListTile(contentPadding:EdgeInsets.zero,title:Text(project['name']),subtitle:Text(label),
            leading:Icon(uncertain?Icons.location_searching:inside?Icons.check_circle_outline:Icons.location_off_outlined,color:uncertain?Colors.orange:inside?Colors.green:Colors.red),
            trailing:Text('${distance.round()} ${ar?"متر":"m"}'));
        }),
      ],
    ]);
  }
}
