import 'dart:convert';
import 'package:sqflite/sqflite.dart';
import 'api.dart';

class LocalStore {
  LocalStore(this.db);
  final Database db;
  static Future<LocalStore> open({DatabaseFactory? factory, String? path}) async {
    final engine = factory ?? databaseFactory;
    final file = path ?? '${await engine.getDatabasesPath()}/beyond_attendance.db';
    final db = await engine.openDatabase(file, options: OpenDatabaseOptions(version: 1, onCreate: (db, _) async {
      await db.execute('CREATE TABLE cache (owner TEXT NOT NULL, key TEXT NOT NULL, value TEXT NOT NULL, PRIMARY KEY(owner,key))');
      await db.execute('CREATE TABLE queue (seq INTEGER PRIMARY KEY AUTOINCREMENT, id TEXT UNIQUE NOT NULL, owner TEXT NOT NULL, payload TEXT, status TEXT NOT NULL, result TEXT)');
      await db.execute('CREATE INDEX owner_queue ON queue(owner,status,seq)');
    }));
    return LocalStore(db);
  }

  Future<void> save(String owner, String key, dynamic value) async {
    await db.insert('cache', {'owner':owner,'key':key,'value':jsonEncode(value)}, conflictAlgorithm: ConflictAlgorithm.replace);
  }
  Future<dynamic> read(String owner, String key) async {
    final rows = await db.query('cache', where:'owner=? AND key=?', whereArgs:[owner,key], limit:1);
    return rows.isEmpty ? null : jsonDecode(rows.first['value'] as String);
  }
  Future<void> enqueue(String owner, Json event) async {
    await db.insert('queue', {'id':event['id'], 'owner':owner, 'payload':jsonEncode(event),'status':'pending'});
  }
  Future<List<Json>> pending(String owner) async => (await db.query('queue',columns:['payload'],where:'owner=? AND status=?',whereArgs:[owner,'pending'],orderBy:'seq'))
      .map((r) => jsonDecode(r['payload'] as String) as Json).toList();
  Future<List<Json>> receipts(String owner) async {
    final rows = await db.query('queue',where:'owner=?',whereArgs:[owner],orderBy:'seq DESC',limit:60);
    return rows.map((r) {
      final data = jsonDecode((r['result'] ?? r['payload']) as String) as Json;
      return {'id':r['id'],'status':r['status'],'kind':data['kind'],'client_at':data['client_at'],'reason':data['reason']};
    }).toList();
  }
  Future<void> acknowledge(String owner, Json event, Json result) async {
    // Keep the receipt, discard locally stored GPS after the server accepts the submission.
    await db.transaction((tx) async {
      await tx.update('queue', {'payload':null,'status':result['status'],'result':jsonEncode({
        'kind':event['kind'],'client_at':event['client_at'],'reason':result['reason'],
      })},where:'owner=? AND id=?',whereArgs:[owner,event['id']]);
      await tx.rawDelete("DELETE FROM queue WHERE owner=? AND status!='pending' AND seq NOT IN (SELECT seq FROM queue WHERE owner=? ORDER BY seq DESC LIMIT 60)",[owner,owner]);
    });
  }
  Future<void> clearCache(String owner) => db.delete('cache',where:'owner=?',whereArgs:[owner]).then((_) {});
}
