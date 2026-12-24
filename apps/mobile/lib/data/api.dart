import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'device_model.dart';

typedef Json = Map<String, dynamic>;
const apiOrigin = String.fromEnvironment('API_ORIGIN', defaultValue: 'https://be-gro.vercel.app');

List<Json> asRows(dynamic value) => (value as List).cast<Json>();
DateTime riyadh([DateTime? instant]) => (instant ?? DateTime.now()).toUtc().add(const Duration(hours: 3));
String dayKey(DateTime day) => day.toIso8601String().substring(0, 10);

class Failure implements Exception {
  const Failure(this.code, [this.status = 0]);
  final String code;
  final int status;
}

class Api {
  Api(this.origin, {HttpClient? transport}) : transport = transport ?? HttpClient() {
    this.transport.connectionTimeout = const Duration(seconds: 10);
  }
  final String origin;
  final HttpClient transport;
  String? token;
  String? installation;
  VoidCallback? expired;
  bool hasNetworkLink=true;
  String? cacheOwner;
  Future<dynamic> Function(String owner,String key)? readCache;
  Future<void> Function(String owner,String key,dynamic value)? writeCache;
  final _memory=<String,dynamic>{};
  final _cachedAt=<String,DateTime>{};
  final _pending=<String,Future<dynamic>>{};
  final _dirty=<String>{};
  int _cacheGeneration=0;

  void clearResponseCache(){
    _cacheGeneration++;
    _memory.clear(); _cachedAt.clear(); _pending.clear(); _dirty.clear();
  }

  void _invalidate(String owner,String path) {
    final group=Uri.parse(path).pathSegments.first;
    if (group=='push' || group=='auth' || path=='me/quick-login') return;
    final related=switch(group){
      'notifications'=>{'notifications'},
      'complaints' || 'salaries'=>{group,'notifications'},
      'leaves' || 'corrections'=>{group,'notifications','attendance','reports','dashboard','exceptions'},
      _=>null,
    };
    final base='$owner:response:';
    for(final key in {..._memory.keys,..._pending.keys}){
      if(!key.startsWith(base))continue;
      final path=Uri.parse(key.substring(base.length)).pathSegments;
      if(related!=null && (path.length<3 || !related.contains(path[2])))continue;
      _cachedAt.remove(key); _dirty.add(key); _pending.remove(key);
    }
  }

  bool isFresh(String path,{Map<String,String>? query,Duration age=const Duration(minutes:2)}){
    final seen=_cachedAt['$cacheOwner:response:${endpoint(path,query)}'];
    return seen!=null && DateTime.now().difference(seen)<age;
  }

  Future<void> restoreCache(String path,{Map<String,String>? query}) async {
    final owner=cacheOwner;
    if(owner==null)return;
    final key='response:${endpoint(path,query)}',memoryKey='$owner:$key';
    if(_memory.containsKey(memoryKey))return;
    final generation=_cacheGeneration;
    try{
      final saved=await readCache?.call(owner,key);
      if(saved!=null&&cacheOwner==owner&&generation==_cacheGeneration)_memory.putIfAbsent(memoryKey,()=>saved);
    }catch(_){}
  }

  dynamic cached(String path,{Map<String,String>? query}){
    final owner=cacheOwner;
    return owner==null?null:_memory['$owner:response:${endpoint(path,query)}'];
  }

  Uri endpoint(String path, Map<String, String>? query) {
    final base = Uri.tryParse(origin);
    if (base == null || !base.hasAuthority || base.userInfo.isNotEmpty ||
        (base.scheme != 'https' && (kReleaseMode || base.scheme != 'http'))) {
      throw const Failure('api_configuration');
    }
    final route = Uri.parse(path);
    return base.replace(path: '/api/v1/${route.path}', queryParameters: {...route.queryParameters, ...?query});
  }

  Future<Uint8List> request(String path, {String method = 'GET', Json? body, Map<String, String>? query}) async {
    if(!hasNetworkLink)throw const Failure('offline');
    final suppliedToken = token;
    HttpClientRequest? opened;
    try {
      final request = await transport.openUrl(method, endpoint(path, query)).timeout(const Duration(seconds: 12));
      opened = request;
      request.followRedirects = false;
      if (installation != null) request.headers.set('x-installation', installation!);
      if (suppliedToken != null) request.headers.set('authorization', 'Bearer $suppliedToken');
      if((path=='me' || path=='session/overview') && method=='GET' && suppliedToken!=null && deviceModel!=null){
        request.headers.set('x-device-model',Uri.encodeComponent(deviceModel!));
      }
      if (body != null || method != 'GET') {
        request.headers.contentType = ContentType.json;
        request.add(utf8.encode(jsonEncode(body ?? const {})));
      }
      final response = await request.close().timeout(const Duration(seconds: 45));
      final bytes = await consolidateHttpClientResponseBytes(response).timeout(const Duration(seconds: 60));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        String code = 'service_unavailable';
        try { code = (jsonDecode(utf8.decode(bytes)) as Json)['error'] as String? ?? code; } on FormatException { /* Server or proxy returned HTML. */ }
        if (response.statusCode == 401 && code == 'login_required' && token == suppliedToken) expired?.call();
        throw Failure(code, response.statusCode);
      }
      return bytes;
    } on TimeoutException { opened?.abort(); throw const Failure('offline'); }
      on SocketException { throw const Failure('offline'); }
      on HttpException { throw const Failure('offline'); }
      on HandshakeException { throw const Failure('tls'); }
  }
  Future<dynamic> uncachedJson(String path,{Map<String,String>? query})async=>
      jsonDecode(utf8.decode(await request(path,query:query)));
  Future<dynamic> json(String path, {String method = 'GET', Json? body, Map<String,String>? query}) async {
    final owner=cacheOwner;
    if(method!='GET'||owner==null){
      final result=jsonDecode(utf8.decode(await request(path,method:method,body:body,query:query)));
      if(method!='GET' && owner!=null && cacheOwner==owner){
        _invalidate(owner,path);
        if(path=='policy' && method=='PATCH' && result is Json){
          final key='response:${endpoint(path,null)}',memoryKey='$owner:$key';
          _memory[memoryKey]=result;
          _cachedAt[memoryKey]=DateTime.now();
          _dirty.remove(memoryKey);
          try{await writeCache?.call(owner,key,result);}catch(_){}
        }
      }
      return result;
    }
    final key='response:${endpoint(path,query)}',memoryKey='$owner:$key';
    Future<dynamic> fetch()=>_fetch(owner,key,memoryKey,path,query);
    dynamic saved=_memory[memoryKey];
    if(saved==null){try{saved=await readCache?.call(owner,key);}catch(_){} }
    if(cacheOwner!=owner)throw const Failure('login_required');
    if(_dirty.contains(memoryKey)){
      try{return await fetch();}on Failure catch(e){if(e.code!='offline'||saved==null)rethrow;return saved;}
    }
    if(saved!=null){
      _memory[memoryKey]=saved;
      if(!isFresh(path,query:query)){
        unawaited(fetch().catchError((Object _)=>saved));
      }
      return saved;
    }
    return fetch();
  }

  Future<dynamic> refresh(String path,{Map<String,String>? query})async{
    final owner=cacheOwner;
    if(owner==null)return json(path,query:query);
    final key='response:${endpoint(path,query)}',memoryKey='$owner:$key';
    return _fetch(owner,key,memoryKey,path,query);
  }

  Future<Json> refreshOverview() async {
    final owner = cacheOwner;
    const paths = ['me', 'attendance/today', 'projects', 'attendance/history'];
    Future<Json>? overview;
    Future<Json> load() async => await uncachedJson('session/overview') as Json;
    final entries = await Future.wait(paths.map((path) async {
      final query = path == 'attendance/history' ? {'page': '1'} : null;
      if (owner == null) return MapEntry(path, await refresh(path, query: query));
      final key = 'response:${endpoint(path, query)}';
      final value = await _fetch(owner, key, '$owner:$key', path, query, load: () async {
        try {
          final data = await (overview ??= load());
          return data[path];
        } on Failure catch (error) {
          if (error.status != 404) rethrow;
          return uncachedJson(path, query: query);
        }
      });
      return MapEntry(path, value);
    }));
    unawaited(refresh('vehicles', query: const {
      'page': '1', 'state': 'all', 'insurance': 'all', 'oil': 'all',
      'archived': 'active', 'q': '',
    }).catchError((Object _) => null));
    return Map.fromEntries(entries);
  }

  Future<dynamic> _fetch(String owner,String key,String memoryKey,String path,Map<String,String>? query, {Future<dynamic> Function()? load}) {
    final pending=_pending[memoryKey];
    if(pending!=null)return pending;
    final generation=_cacheGeneration;
    late Future<dynamic> task;
    task=() async {
      final value=await (load == null ? uncachedJson(path,query:query) : load());
      if(cacheOwner!=owner || generation!=_cacheGeneration)throw const Failure('login_required');
      if(identical(_pending[memoryKey],task)){
        _memory[memoryKey]=value; _cachedAt[memoryKey]=DateTime.now(); _dirty.remove(memoryKey);
        try{await writeCache?.call(owner,key,value);}catch(_){}
      }
      return value;
    }().whenComplete((){if(identical(_pending[memoryKey],task))_pending.remove(memoryKey);});
    return _pending[memoryKey]=task;
  }
}
