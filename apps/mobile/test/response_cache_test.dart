import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:beyond_attendance/data/api.dart';
import 'package:flutter_test/flutter_test.dart';

class CachedApi extends Api {
  CachedApi():super(apiOrigin);
  bool offline=false;
  int calls=0;
  @override Future<Uint8List> request(String path,{String method='GET',Json? body,Map<String,String>? query})async{
    calls++;
    if(offline)throw const Failure('offline');
    return Uint8List.fromList(utf8.encode(jsonEncode({'owner':cacheOwner,'path':path,'value':calls})));
  }
}
void main(){
  test('device enrollment and removal send JSON with the installation credential',() async {
    final server=await HttpServer.bind(InternetAddress.loopbackIPv4,0);
    final api=Api('http://127.0.0.1:${server.port}')..installation='installation'..token='session';
    final received=<String>[];
    server.listen((req) async {
      received.add(req.method);
      expect(req.headers.contentType?.mimeType,'application/json');
      expect(req.headers.value('x-installation'),'installation');
      expect(jsonDecode(await utf8.decoder.bind(req).join()),{});
      req.response.write('{}');
      await req.response.close();
    });
    try{
      await api.json('me/quick-login',method:'POST');
      await api.json('me/quick-login',method:'DELETE');
      expect(received,['POST','DELETE']);
    }finally{api.transport.close(force:true);await server.close(force:true);}
  });

  test('responses persist offline and cannot cross account boundaries',()async{
    final disk=<String,dynamic>{};
    final api=CachedApi()..cacheOwner='alice';
    api.readCache=(owner,key)async=>disk['$owner:$key'];
    api.writeCache=(owner,key,value)async{disk['$owner:$key']=value;};
    final first=await api.json('salaries');
    expect((await api.json('salaries'))['value'],first['value']);
    expect(api.calls,1);
    api.clearResponseCache();api.offline=true;
    expect((await api.json('salaries'))['owner'],'alice');
    api.cacheOwner='bob';
    await expectLater(api.json('salaries'),throwsA(isA<Failure>()));
    api.transport.close(force:true);
  });
  test('successful writes reload cached data instead of showing a stale result',()async{
    final api=CachedApi()..cacheOwner='alice';
    final first=await api.json('leaves');
    await api.json('leaves',method:'POST',body:{});
    final next=await api.json('leaves');
    expect(next['value'],greaterThan(first['value'] as int));
    api.transport.close(force:true);
  });
}
