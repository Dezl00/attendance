import 'package:beyond_attendance/data/api.dart';
import 'package:beyond_attendance/data/local_store.dart';
import 'package:beyond_attendance/data/session.dart';
import 'package:beyond_attendance/main.dart';
import 'package:beyond_attendance/ui/account_screen.dart';
import 'package:beyond_attendance/ui/reports.dart';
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
  @override Future<dynamic> json(String path,{String method='GET',Json? body,Map<String,String>? query})async{
    if(path=='me')return {'name':'Employee','email':'employee@example.com'};
    if(path=='me/profile'){saved=body;return body;}
    if(path=='reports'){
      queries.add({...?query});
      return {'title':'Report','columns':['Employee','Overtime hours'],'rows':[['Employee',1.5]],'total':1};
    }
    return <Json>[];
  }
}
class _Session extends Session {
  _Session(super.api,super.local);
  @override Future<void> refresh()async{}
  @override Future<void> updateProfile(Json value)async{user={...user!,...value};}
}
void main(){
  for(final width in [320.0,1024.0]){
    testWidgets('account edits inline without changing phone at $width',(tester)async{
      final api=_Api();
      final edited=_Session(api,LocalStore(_Database()))..user={'id':'employee','name':'Employee','phone':'+966590000002'};
      await tester.binding.setSurfaceSize(Size(width,900));
      await tester.pumpWidget(MaterialApp(theme:appTheme(false,'en'),home:AccountDetails(session:edited)));
      await tester.pumpAndSettle();
      expect(tester.widget<TextFormField>(find.byType(TextFormField).last).enabled,isFalse);
      await tester.tap(find.text('Edit'));await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first,'Updated employee');
      await tester.tap(find.text('Save'));await tester.pumpAndSettle();
      expect(api.saved,{'name':'Updated employee','email':'employee@example.com'});
      expect(find.text('Edit'),findsOneWidget);
      expect(tester.takeException(),isNull);
      await tester.pumpWidget(const SizedBox());
      edited.dispose();api.transport.close(force:true);
      await tester.binding.setSurfaceSize(null);
    });
  }
  testWidgets('reports load automatically and reload when the period changes',(tester)async{
    final api=_Api();
    final reportSession=_Session(api,LocalStore(_Database()));
    await tester.pumpWidget(MaterialApp(theme:appTheme(false,'en'),home:Reports(session:reportSession)));
    await tester.pumpAndSettle();
    expect(api.queries.single['layout'],'mobile');
    expect(find.text('Preview'),findsNothing);
    expect(find.text('Export PDF'),findsNothing);
    await tester.tap(find.text('Last month'));await tester.pumpAndSettle();
    await tester.tap(find.text('Last week'));await tester.pumpAndSettle();
    expect(api.queries.last['type'],'weekly');
    expect(api.queries.length,2);
    expect(find.text('Overtime hours'),findsOneWidget);
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox());
    reportSession.dispose();api.transport.close(force:true);
  });
}
