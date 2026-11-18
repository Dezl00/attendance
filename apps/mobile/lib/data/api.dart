import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';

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
  String? cacheOwner;
  Future<dynamic> Function(String owner,String key)? readCache;
  Future<void> Function(String owner,String key,dynamic value)? writeCache;
  final _memory=<String,dynamic>{};
  final _cachedAt=<String,DateTime>{};
  final _pending=<String,Future<dynamic>>{};
  final _invalidatedOwners=<String>{};
  void clearResponseCache(){_memory.clear();_cachedAt.clear();}

  Future<void> restoreCache(String path,{Map<String,String>? query}) async {
    final owner=cacheOwner;
    if(owner==null||_invalidatedOwners.contains(owner))return;
    final key='response:${endpoint(path,query)}',memoryKey='$owner:$key';
    if(_memory.containsKey(memoryKey))return;
    try{
      final saved=await readCache?.call(owner,key);
      if(saved!=null&&cacheOwner==owner)_memory[memoryKey]=saved;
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
    final suppliedToken = token;
    HttpClientRequest? opened;
    try {
      final request = await transport.openUrl(method, endpoint(path, query)).timeout(const Duration(seconds: 12));
      opened = request;
      request.followRedirects = false;
      if (installation != null) request.headers.set('x-installation', installation!);
      if (suppliedToken != null) request.headers.set('authorization', 'Bearer $suppliedToken');
      if (body != null) {
        request.headers.contentType = ContentType.json;
        request.add(utf8.encode(jsonEncode(body)));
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
      if(method!='GET'){clearResponseCache();if(owner!=null)_invalidatedOwners.add(owner);}
      return result;
    }
    final key='response:${endpoint(path,query)}',memoryKey='$owner:$key';
    Future<dynamic> fetch()=>_fetch(owner,key,memoryKey,path,query);
    dynamic saved=_memory[memoryKey];
    if(saved==null){try{saved=await readCache?.call(owner,key);}catch(_){} }
    if(cacheOwner!=owner)throw const Failure('login_required');
    if(_invalidatedOwners.contains(owner)&&!_memory.containsKey(memoryKey)){
      try{return await fetch();}on Failure catch(e){if(e.code!='offline'||saved==null)rethrow;return saved;}
    }
    if(saved!=null){
      _memory[memoryKey]=saved;
      if(DateTime.now().difference(_cachedAt[memoryKey]??DateTime(2000))>const Duration(seconds:30)){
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

  Future<dynamic> _fetch(String owner,String key,String memoryKey,String path,Map<String,String>? query)=>_pending.putIfAbsent(memoryKey,()=>()async{
    try{
      final value=jsonDecode(utf8.decode(await request(path,query:query)));
      if(cacheOwner!=owner)throw const Failure('login_required');
      if(cacheOwner==owner){_memory[memoryKey]=value;_cachedAt[memoryKey]=DateTime.now();try{await writeCache?.call(owner,key,value);}catch(_){}}
      return value;
    }finally{_pending.remove(memoryKey);}
  }());
}
