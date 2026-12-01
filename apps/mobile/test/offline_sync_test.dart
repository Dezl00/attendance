import 'dart:io';
import 'package:beyond_attendance/data/api.dart';
import 'package:beyond_attendance/data/local_store.dart';
import 'package:beyond_attendance/data/session.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class TestApi extends Api {
  TestApi():super(apiOrigin);
  final sent = <Json>[];
  bool connected = false;
  @override
  Future<dynamic> json(String path,{String method='GET',Json? body,Map<String,String>? query}) async {
    if (!connected) throw const Failure('offline');
    if (path == 'attendance/events') {
      sent.add({...body!});
      return {'id':body['id'],'status':'approved'};
    }
    if (path == 'me') return {'id':'employee-a','role':'employee'};
    if (path == 'attendance/today') return {'max_accuracy':20,'record':null};
    return <Json>[];
  }
}

class TestSession extends Session {
  TestSession(super.api,super.local);
  @override
  Future<Position> locate() async => Position(latitude:24,longitude:46,
    accuracy:5,altitude:0,altitudeAccuracy:0,heading:0,headingAccuracy:0,
    speed:0,speedAccuracy:0,timestamp:DateTime.now());
}

void main(){
  TestWidgetsFlutterBinding.ensureInitialized();
  test('production API path preserves embedded filters and pagination',(){
    final api = Api(apiOrigin);
    expect(api.endpoint('events?review=1',{'page':'2'}).toString(),
        'https://be-gro.vercel.app/api/v1/events?review=1&page=2');
    api.transport.close();
  });
  test('offline check-in and checkout survive restart and synchronize once in order',() async {
    sqfliteFfiInit();
    FlutterSecureStorage.setMockInitialValues({});
    final dir=await Directory.systemTemp.createTemp('attendance-sync-');
    final path='${dir.path}/attendance.db';
    final api=TestApi()..token='fixture';
    var store=await LocalStore.open(factory:databaseFactoryFfi,path:path);
    TestSession sessionFor(LocalStore s)=>TestSession(api,s)
      ..user={'id':'employee-a'}..online=false..today={'max_accuracy':20}
      ..projects=[{'latitude':24,'longitude':46,'radius':100,'active':true}];
    try {
      final session=sessionFor(store);
      expect((await session.attend('in'))['status'],'pending');
      expect((await session.attend('out'))['status'],'pending');
      final pending=await store.pending('employee-a');
      expect(await store.pending('employee-b'),isEmpty);
      await expectLater(session.logout(),throwsA(isA<Failure>()));
      await store.db.close();
      store=await LocalStore.open(factory:databaseFactoryFfi,path:path);
      final restored=sessionFor(store);
      await restored.sync(); // Network is still unavailable.
      expect(await store.pending('employee-a'),hasLength(2));
      api.connected=true;
      await Future.wait([restored.sync(),restored.sync()]);
      expect(api.sent.map((e)=>e['kind']),['in','out']);
      expect(api.sent.map((e)=>e['id']),pending.map((e)=>e['id']));
      expect(api.sent.every((e)=>e['offline']==true),isTrue);
      expect(await store.pending('employee-a'),isEmpty);
      expect((await store.receipts('employee-a')).every((e)=>e['status']=='approved'),isTrue);
    }finally{
      await store.db.close();api.transport.close();await dir.delete(recursive:true);
    }
  });
}
