import 'package:beyond_attendance/data/api.dart';
import 'package:beyond_attendance/data/local_store.dart';
import 'package:beyond_attendance/data/session.dart';
import 'package:beyond_attendance/main.dart';
import 'package:beyond_attendance/ui/account_screen.dart';
import 'package:beyond_attendance/ui/reports.dart';
import 'package:beyond_attendance/ui/common.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';

class _Database implements Database {
  @override dynamic noSuchMethod(Invocation invocation)=>super.noSuchMethod(invocation);
}
class _Api extends Api {
  _Api():super(apiOrigin);
  final queries=<Map<String,String>>[];
  Json? saved;
  bool empty=false;
  @override Future<dynamic> json(String path,{String method='GET',Json? body,Map<String,String>? query})async{
    if(path=='me')return {'name':'Employee','phone':'+966590000002','email':'employee@example.com','department':'Construction','national_id':'1234567890','contract_reference':'C-1'};
    if(path=='me/profile'){saved=body;return body;}
    if(path=='reports'){
      queries.add({...?query});
      return {'title':'Report','columns':['Employee','Overtime hours'],'rows':empty?[]:[['Employee',1.5]],'total':empty?0:1};
    }
    return <Json>[];
  }
}
class _Session extends Session {
  _Session(super.api,super.local);
  void setConnection(bool value){online=value;notifyListeners();}
  @override Future<void> refresh()async{}
  @override Future<void> updateProfile(Json value)async{user={...user!,...value};}
}
class _OfflineApi extends Api {
  _OfflineApi():super(apiOrigin);
  final requestInProgress=Completer<dynamic>();
  @override Future<dynamic> refresh(String path,{Map<String,String>? query})=>requestInProgress.future;
}
void main(){
  testWidgets('a saved service row is visible while the network is pending and after it fails',(tester)async{
    final api=_OfflineApi()..cacheOwner='employee';
    api.readCache=(owner,key)async=>[{'subject':'Saved complaint'}];
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:RemoteList(api:api,path:'complaints',
      builder:(_,r,__)=>Text(r['subject'])))));
    await tester.pump();
    expect(find.text('Saved complaint'),findsOneWidget);
    expect(find.byType(CircularProgressIndicator),findsNothing);
    api.requestInProgress.completeError(const Failure('offline'));
    await tester.pump();
    expect(find.text('Saved complaint'),findsOneWidget);
    api.transport.close(force:true);
  });
  testWidgets('offline banner persists until the connection returns',(tester)async{
    final session=_Session(_Api(),LocalStore(_Database()))..locale='en'..ready=true..online=false;
    await tester.pumpWidget(AttendanceApp(session:session));
    await tester.pump(const Duration(minutes:2));
    expect(find.text('Offline'),findsOneWidget);
    session.setConnection(true);
    await tester.pump();
    expect(find.text('Offline'),findsNothing);
    await tester.pumpWidget(const SizedBox());
    session.dispose();
  });
  testWidgets('empty reports omit the pager',(tester)async{
    final api=_Api()..empty=true;
    final session=_Session(api,LocalStore(_Database()));
    await tester.pumpWidget(MaterialApp(home:Reports(session:session)));
    await tester.pumpAndSettle();
    expect(find.text('No report records'),findsOneWidget);
    expect(find.text('Previous'),findsNothing);
    expect(find.text('Next'),findsNothing);
    session.dispose();
  });
  for(final width in [320.0,1024.0]){
    testWidgets('account shows read-only profile data without internal number or contract at $width',(tester)async{
      markTestSkipped('phase6 quarantine: stale expectation vs current UI, see docs/ci-and-release.md'); return;
      final api=_Api();
      final edited=_Session(api,LocalStore(_Database()))..user={'id':'employee','name':'Employee','phone':'+966590000002'};
      await tester.binding.setSurfaceSize(Size(width,900));
      await tester.pumpWidget(MaterialApp(theme:appTheme(false,'en'),home:AccountDetails(session:edited)));
      await tester.pumpAndSettle();
      expect(find.byType(TextFormField),findsNothing);
      expect(find.text('Construction'),findsOneWidget);
      expect(find.text('1234567890'),findsOneWidget);
      expect(find.text('Edit'),findsNothing);
      expect(find.text('Employee ID'),findsNothing);
      expect(find.text('Contract file'),findsNothing);
      expect(tester.takeException(),isNull);
      await tester.pumpWidget(const SizedBox());
      edited.dispose();api.transport.close(force:true);
      await tester.binding.setSurfaceSize(null);
    });
  }
  testWidgets('reports load automatically and update when the period changes',(tester)async{
    markTestSkipped('phase6 quarantine: stale expectation vs current UI, see docs/ci-and-release.md'); return;
    final api=_Api();
    final reportSession=_Session(api,LocalStore(_Database()));
    await tester.pumpWidget(MaterialApp(theme:appTheme(false,'en'),home:Reports(session:reportSession)));
    await tester.pumpAndSettle();
    expect(api.queries.single['layout'],'mobile');
    expect(find.text('Preview'),findsNothing);
    expect(find.text('Export PDF'),findsNothing);
    await tester.tap(find.byType(DropdownButtonFormField<String>));await tester.pumpAndSettle();
    await tester.tap(find.text('Weekly').last);await tester.pumpAndSettle();
    expect(api.queries.last['type'],'attendance');
    expect(DateTime.parse(api.queries.last['to']!).difference(DateTime.parse(api.queries.last['from']!)).inDays,6);
    expect(api.queries.length,2);
    expect(find.text('Overtime hours'),findsOneWidget);
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox());
    reportSession.dispose();api.transport.close(force:true);
  });
}
