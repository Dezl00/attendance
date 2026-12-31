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
  Future<void> Function(String owner,String key)? deleteCache;
  final _memory=<String,dynamic>{};
  final _cachedAt=<String,DateTime>{};
  final _pending=<String,Future<dynamic>>{};
  final _dirty=<String>{};
  int _cacheGeneration=0;
  // Bounded cache: at most 120 responses in memory (least recently
  // used evicted first), nothing older than 7 days is ever served,
  // and data older than 15 minutes is flagged so the UI can say it
  // is showing saved data instead of presenting it as live.
  static const _maxCacheEntries=120;
  static const _maxCacheAge=Duration(days:7);
  static const _staleNoticeAge=Duration(minutes:15);
  DateTime? staleSince;
  String? _staleKey;
  VoidCallback? onStaleChanged;
  void _setStale(DateTime? value,[String? key]){
    if(value==null&&key!=null&&_staleKey!=key)return;
    if(staleSince==value&&_staleKey==key)return;
    staleSince=value;
    _staleKey=value==null?null:key;
    onStaleChanged?.call();
  }
  void _storeMemory(String key,dynamic value){
    _memory.remove(key);
    _memory[key]=value;
    while(_memory.length>_maxCacheEntries){
      final oldest=_memory.keys.first;
      _memory.remove(oldest); _cachedAt.remove(oldest); _dirty.remove(oldest);
    }
  }
  dynamic _touchMemory(String key){
    final value=_memory.remove(key);
    if(value!=null)_memory[key]=value;
    return value;
  }

  void clearResponseCache(){
    _cacheGeneration++;
    _memory.clear(); _cachedAt.clear(); _pending.clear(); _dirty.clear();
    _setStale(null);
  }

  void _invalidate(String owner,String path) {
    final group=Uri.parse(path).pathSegments.first;
    if (group=='push' || group=='auth' || path=='me/quick-login') return;
    final related=switch(group){
      'notifications'=>{'notifications'},
      'vehicles'=>{'vehicles'},
      'employees'=>{'employees'},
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

  /// Replaces one vehicle row inside every cached vehicles list, so
  /// returning from an edit shows the new data with zero requests.
  void updateCachedVehicleRow(Map<String,dynamic> car){
    final owner=cacheOwner; if(owner==null)return;
    for(final key in _memory.keys.toList()){
      if(!key.startsWith('$owner:response:'))continue;
      final uri=Uri.parse(key.substring(owner.length+10));
      if(uri.pathSegments.length<3||uri.pathSegments[2]!='vehicles')continue;
      final value=_memory[key];
      if(value is Map && value['rows'] is List){
        final rows=(value['rows'] as List).map((r)=>r is Map && '${r['id']}'=='${car['id']}' ? car : r).toList();
        final updated={...value.cast<String,dynamic>(),'rows':rows};
        _storeMemory(key,updated);
        _cachedAt[key]=DateTime.now();
        _dirty.remove(key);
        final cacheKey='response:${key.substring(owner.length+10)}';
        unawaited(writeCache?.call(owner,cacheKey,updated).catchError((Object _){}) ?? Future.value());
      }
    }
  }


  // Employee detail carries sensitive HR fields (bank, identity,
  // passport, address, birth date). It may live in memory for the
  // session so re-entering an employee is instant, but it is never
  // written to or read from the disk cache. The employees list is
  // already stripped of those fields by the server, so it persists.
  bool _persistable(String path){
    final parts=Uri.parse(path).pathSegments;
    // Devices & sessions persist only after _sanitizeForCache has
    // stripped the device IP, which the screen never displays.
    if(parts.length>=3 && parts.first=='employees' && parts[2]=='devices')return true;
    return !(parts.length>=2 && parts.first=='employees' && parts[1]!='bulk');
  }

  dynamic _sanitizeForCache(String path,dynamic value){
    final parts=Uri.parse(path).pathSegments;
    final devices=(parts.length==2 && parts.first=='me' && parts[1]=='devices')||
        (parts.length>=3 && parts.first=='employees' && parts[2]=='devices');
    if(!devices || value is! Map)return value;
    final copy={...value.cast<String,dynamic>()};
    final rows=copy['devices'];
    if(rows is List){
      copy['devices']=[
        for(final row in rows)
          if(row is Map){...row.cast<String,dynamic>()}..remove('ip') else row,
      ];
    }
    return copy;
  }

  /// Merges a patch into a cached map response (devices & sessions
  /// allow-multiple-devices) so the screen updates locally with no
  /// reload request.
  void updateCachedMap(String path,Map<String,dynamic> patch){
    final owner=cacheOwner; if(owner==null)return;
    final key='response:${endpoint(path,null)}',memoryKey='$owner:$key';
    final current=_memory[memoryKey];
    final updated={
      if(current is Map)...current.cast<String,dynamic>(),
      ...patch,
    };
    _storeMemory(memoryKey,updated);
    _cachedAt[memoryKey]=DateTime.now();
    _dirty.remove(memoryKey);
    if(_persistable(path)){
      unawaited(writeCache?.call(owner,key,updated).catchError((Object _){}) ?? Future.value());
    }
  }

  Duration? cacheAge(String path,{Map<String,String>? query}){
    final seen=_cachedAt['$cacheOwner:response:${endpoint(path,query)}'];
    return seen==null?null:DateTime.now().difference(seen);
  }

  bool isDirty(String path,{Map<String,String>? query}) =>
      _dirty.contains('$cacheOwner:response:${endpoint(path,query)}');

  static const _employeeListFields={
    'id','employee_no','name','role','phone','employee_type','active',
    'attendance_enabled','mobile_attendance','account_ready','department',
    'job_title','allow_multiple_devices','admin_permissions',
  };

  /// Applies one saved employee to every cached employees list (and
  /// the in-memory detail) so returning from an edit, toggle or
  /// delete shows the new row with zero requests. Lists are rebuilt
  /// across their cached pages and re-chunked at the server page
  /// size, so an added employee lands in name order without a
  /// partial page appearing first. Only list-safe fields enter the
  /// persisted lists; sensitive HR fields stay in memory only.
  void updateCachedEmployeeRow(Map<String,dynamic> person,{bool remove=false}){
    final owner=cacheOwner; if(owner==null)return;
    final id='${person['id']}';
    final safe=<String,dynamic>{
      for(final field in _employeeListFields)
        if(person.containsKey(field))field:person[field],
    };
    // Group cached list pages by their query without the page number.
    final groups=<String,List<(int,String,List)>>{};
    for(final key in _memory.keys.toList()){
      if(!key.startsWith('$owner:response:'))continue;
      final uri=Uri.parse(key.substring(owner.length+10));
      if(uri.pathSegments.length!=3||uri.pathSegments[2]!='employees')continue;
      final value=_memory[key];
      if(value is! List)continue;
      final page=int.tryParse(uri.queryParameters['page']??'1')??1;
      final rest={...uri.queryParameters}..remove('page');
      final group=rest.entries.map((e)=>'${e.key}=${e.value}').join('&');
      (groups[group]??=[]).add((page,key,value));
    }
    for(final entry in groups.entries){
      final pages=entry.value..sort((a,b)=>a.$1.compareTo(b.$1));
      if(pages.first.$1!=1)continue;
      final query=Uri.splitQueryString(entry.key);
      final role=query['role'];
      final matchesRole=role==null||
          (role=='admin'
              ? person['role']=='admin'||person['role']=='owner'
              : person['role']==role);
      var rows=<dynamic>[
        for(final page in pages)
          for(final row in page.$3)
            if(row is Map && '${row['id']}'==id) ...[
              if(!remove && matchesRole)
                {...row.cast<String,dynamic>(),...safe},
            ] else
              row,
      ];
      final present=pages.any((page)=>page.$3.any(
          (row)=>row is Map && '${row['id']}'==id));
      if(!present && !remove && matchesRole && safe.containsKey('name')){
        rows=[...rows,safe]..sort((a,b){
          final byName='${(a as Map)['name']}'.compareTo('${(b as Map)['name']}');
          return byName!=0?byName:'${a['id']}'.compareTo('${b['id']}');
        });
      }
      // Re-chunk at the server page size (80).
      final chunks=<List<dynamic>>[
        for(var i=0;i<rows.length||i==0;i+=80)
          rows.sublist(i,i+80>rows.length?rows.length:i+80),
      ];
      for(var i=0;i<chunks.length;i++){
        final key=i<pages.length
            ? pages[i].$2
            : '$owner:response:${endpoint('employees',{...query,'page':'${i+1}'})}';
        _storeMemory(key,chunks[i]);
        _cachedAt[key]=DateTime.now();
        _dirty.remove(key);
        final cacheKey='response:${key.substring(owner.length+10)}';
        unawaited(writeCache?.call(owner,cacheKey,chunks[i]).catchError((Object _){}) ?? Future.value());
      }
      // Pages beyond the new chunk count are stale leftovers.
      for(var i=chunks.length;i<pages.length;i++){
        _memory.remove(pages[i].$2);
        _cachedAt.remove(pages[i].$2);
        _dirty.remove(pages[i].$2);
      }
    }
    // In-memory detail only; never persisted (see _persistable).
    final detailKey='$owner:response:${endpoint('employees/$id',null)}';
    if(remove){
      _memory.remove(detailKey);_cachedAt.remove(detailKey);_dirty.remove(detailKey);
    }else{
      final current=_memory[detailKey];
      _storeMemory(detailKey,{
        if(current is Map)...current.cast<String,dynamic>(),
        ...person,
      });
      _cachedAt[detailKey]=DateTime.now();
      _dirty.remove(detailKey);
    }
  }

  bool isFresh(String path,{Map<String,String>? query,Duration age=const Duration(minutes:2)}){
    final seen=_cachedAt['$cacheOwner:response:${endpoint(path,query)}'];
    return seen!=null && DateTime.now().difference(seen)<age;
  }

  Future<void> restoreCache(String path,{Map<String,String>? query}) async {
    final owner=cacheOwner;
    if(owner==null||!_persistable(path))return;
    final key='response:${endpoint(path,query)}',memoryKey='$owner:$key';
    if(_memory.containsKey(memoryKey))return;
    final generation=_cacheGeneration;
    try{
      final saved=await readCache?.call(owner,key);
      if(saved!=null&&cacheOwner==owner&&generation==_cacheGeneration&&!_memory.containsKey(memoryKey)){
        _storeMemory(memoryKey,saved);
        // Restored from disk: age unknown, treat as stale until the
        // background refresh replaces it.
        _cachedAt.putIfAbsent(memoryKey,()=>DateTime.now().subtract(_staleNoticeAge));
      }
    }catch(_){}
  }

  dynamic cached(String path,{Map<String,String>? query}){
    final owner=cacheOwner;
    return owner==null?null:_touchMemory('$owner:response:${endpoint(path,query)}');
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
      if (path.startsWith('auth/password-reset/')) request.headers.set('x-app-platform', Platform.operatingSystem);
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
  /// Like [request] but reports downloaded bytes / total (total is
  /// -1 when the server sends no Content-Length), for print progress.
  Future<Uint8List> requestWithProgress(String path,{Map<String,String>? query,void Function(int received,int total)? onProgress,void Function()? onStage}) async {
    if(!hasNetworkLink)throw const Failure('offline');
    final suppliedToken=token;
    HttpClientRequest? opened;
    try{
      final request=await transport.openUrl('GET',endpoint(path,query)).timeout(const Duration(seconds:12));
      opened=request;
      request.followRedirects=false;
      if(installation!=null)request.headers.set('x-installation',installation!);
      if(suppliedToken!=null)request.headers.set('authorization','Bearer $suppliedToken');
      final response=await request.close().timeout(const Duration(seconds:45));
      final total=response.contentLength;
      // Headers arrived: the server finished generating the file
      // and the download itself is starting (real progress stage).
      onStage?.call();
      final chunks=<int>[];
      await for(final chunk in response.timeout(const Duration(seconds:60))){
        chunks.addAll(chunk);
        onProgress?.call(chunks.length,total);
      }
      final bytes=Uint8List.fromList(chunks);
      if(response.statusCode<200||response.statusCode>=300){
        String code='service_unavailable';
        try{code=(jsonDecode(utf8.decode(bytes)) as Json)['error'] as String? ?? code;}on FormatException{}
        if(response.statusCode==401&&code=='login_required'&&token==suppliedToken)expired?.call();
        throw Failure(code,response.statusCode);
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
          _storeMemory(memoryKey,result);
          _cachedAt[memoryKey]=DateTime.now();
          _dirty.remove(memoryKey);
          try{await writeCache?.call(owner,key,result);}catch(_){}
        }
      }
      return result;
    }
    final key='response:${endpoint(path,query)}',memoryKey='$owner:$key';
    Future<dynamic> fetch()=>_fetch(owner,key,memoryKey,path,query);
    dynamic saved=_touchMemory(memoryKey);
    if(saved==null){
      if(_persistable(path)){try{saved=await readCache?.call(owner,key);}catch(_){}}
      if(saved!=null)_cachedAt.putIfAbsent(memoryKey,()=>DateTime.now().subtract(_staleNoticeAge));
    }
    final savedAt=_cachedAt[memoryKey];
    if(saved!=null&&savedAt!=null&&DateTime.now().difference(savedAt)>_maxCacheAge){
      // Past the hard TTL: never serve it, even offline.
      saved=null; _memory.remove(memoryKey); _cachedAt.remove(memoryKey);
    }
    if(cacheOwner!=owner)throw const Failure('login_required');
    if(_dirty.contains(memoryKey)){
      try{return await fetch();}on Failure catch(e){if(e.code!='offline'||saved==null)rethrow;return saved;}
    }
    if(saved!=null){
      _storeMemory(memoryKey,saved);
      if(savedAt!=null&&DateTime.now().difference(savedAt)>=_staleNoticeAge)_setStale(savedAt,memoryKey);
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
      final value=_sanitizeForCache(path,await (load == null ? uncachedJson(path,query:query) : load()));
      if(cacheOwner!=owner || generation!=_cacheGeneration)throw const Failure('login_required');
      if(identical(_pending[memoryKey],task)){
        _storeMemory(memoryKey,value); _cachedAt[memoryKey]=DateTime.now(); _dirty.remove(memoryKey);
        _setStale(null,memoryKey);
        if(_persistable(path)){try{await writeCache?.call(owner,key,value);}catch(_){}}
      }
      return value;
    }().whenComplete((){if(identical(_pending[memoryKey],task))_pending.remove(memoryKey);});
    return _pending[memoryKey]=task;
  }
}
