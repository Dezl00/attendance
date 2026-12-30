import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:geolocator/geolocator.dart';
import 'package:uuid/uuid.dart';
import 'api.dart';
import 'app_version.dart';
import 'device_model.dart';
import 'local_store.dart';
import 'inbox.dart';
import 'push_notifications.dart';

class Session extends ChangeNotifier with WidgetsBindingObserver {
  Session(this.api, this.local, {FlutterSecureStorage? secure}) : secure = secure ?? const FlutterSecureStorage();
  final Api api;
  final LocalStore local;
  final FlutterSecureStorage secure;
  final PushNotifications pushNotifications = PushNotifications();
  late final inbox = Inbox(api);
  bool get _hasLink => api.hasNetworkLink;
  Future<void>? _warming;
  Json? user;
  Json? today;
  List<Json> projects = [];
  List<Json> history = [];
  List<Json> queue = [];
  bool ready = false;
  bool online = true;
  bool syncing = false;
  Object? error;
  String locale = 'ar';
  ThemeMode theme = ThemeMode.system;
  Json? _pendingPreferences;
  Future<void>? _savingPreferences;
  int _preferenceRevision=0;
  int revision = 0;
  StreamSubscription<List<ConnectivityResult>>? _connection;
  Timer? _retry;
  Future<void>? _syncTask;
  Future<void>? _refreshTask;
  bool _capturing = false;
  bool _foreground = true;

  String? get owner => user?['id'] as String?;
  bool get admin => user != null && user!['role'] != 'employee';
  // Granular admin scopes from the server. The owner holds all of them.
  // A cached profile from before scopes existed has no key yet and is
  // treated as full until the next refresh replaces it.
  bool hasScope(String scope) {
    if (user == null) return false;
    if (user!['role'] == 'owner') return true;
    if (user!['role'] != 'admin') return false;
    final granted = user!['admin_permissions'];
    if (granted is! List) return true;
    return granted.contains(scope);
  }
  bool get mustChange => user?['change_required'] == true;
  String get _key => 'beyond:${api.origin}';
  final _quickVault = const FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError:false,storageNamespace:'attendance_quick_login'),
    iOptions: IOSOptions(accountName:'attendance_quick_login',accessibility:KeychainAccessibility.passcode,
      accessControlFlags:[AccessControlFlag.userPresence]),
  );
  String? _quickOwner;
  bool quickAvailable=false;
  bool quickPromptPending=false;
  Future<bool> _hasDeviceSecurity() async {
    if (!Platform.isAndroid && !Platform.isIOS) return false;
    try {
      return await const MethodChannel('beyond/device_security').invokeMethod<bool>('available') ?? false;
    } on PlatformException { return false; } on MissingPluginException { return false; }
  }
  bool get quickEnabled => _quickOwner != null;
  Future<void> _verifyAndroidUser() async {
    if(!Platform.isAndroid)return;
    try {
      final verified=await const MethodChannel('beyond/device_security').invokeMethod<bool>('authenticate',
        {'title':locale=='ar'?'تأكيد الدخول السريع':'Confirm quick sign-in'});
      if(verified!=true)throw const Failure('device_auth');
    } on PlatformException {throw const Failure('device_auth');} on MissingPluginException {throw const Failure('device_auth');}
  }
  Future<void> setQuickLogin() async {
    if (!await _hasDeviceSecurity()) throw const Failure('device_auth');
    final account = owner;
    await _verifyAndroidUser();
    try {
      final saved=await api.json('me/quick-login',method:'POST');
      if(account!=owner || account==null)throw const Failure('login_required');
      await _quickVault.write(key:_key,value:jsonEncode(saved));
      await secure.write(key:'$_key:quickOwner',value:owner!);
      _quickOwner=owner;
      notifyListeners();
    } on Failure { rethrow; } on PlatformException { throw const Failure('device_auth'); }
  }
  Future<void> disableQuickLogin() async {
    if(owner!=null && _quickOwner==owner)await api.json('me/quick-login',method:'DELETE');
    await _quickVault.delete(key:_key);
    await secure.delete(key:'$_key:quickOwner');
    _quickOwner=null;
    notifyListeners();
  }
  Future<void> quickLogin() async {
    if (!quickEnabled || !await _hasDeviceSecurity()) throw const Failure('device_auth');
    late final Json saved;
    await _verifyAndroidUser();
    try {
      final raw=await _quickVault.read(key:_key);
      if(raw==null) throw const Failure('device_auth');
      saved=jsonDecode(raw) as Json;
    } catch (_) { throw const Failure('device_auth'); }
    try{
      if(saved['credential'] is String){
        final data=await api.json('auth/quick',method:'POST',body:{'credential':saved['credential']}) as Json;
        await _acceptLogin(data,false);
      }else if(saved['phone'] is String && saved['password'] is String){
        await login(saved['phone'],saved['password'],offerQuickLogin:false);
      }else{
        throw const Failure('device_auth');
      }
    }on Failure catch(e){
      if(e.code=='invalid_login'){
        await disableQuickLogin();
        throw const Failure('quick_expired');
      }
      rethrow;
    }
  }
  static const _guestLocaleKey = 'beyond:guest-locale';
  static const _guestThemeKey = 'beyond:guest-theme';

  Future<void> initialize() async {
    try {
      final saved = await secure.read(key:_key);
      _quickOwner=await secure.read(key:'$_key:quickOwner');
      quickAvailable=await _hasDeviceSecurity();
      locale = await secure.read(key:_guestLocaleKey) ?? locale;
      theme = switch(await secure.read(key:_guestThemeKey)) {'dark'=>ThemeMode.dark,'light'=>ThemeMode.light,_=>theme};
      if (saved != null) {
        final data = jsonDecode(saved) as Json;
        api.token = data['token']; api.installation = data['installation']; user = data['user'];
        _pendingPreferences=data['pendingPreferences'] as Json?;
        _applyPreferences();
      }
      if (owner != null) await _loadLocal();
      api.expired = () { unawaited(_expire()); };
      WidgetsBinding.instance.addObserver(this);
      _connection = Connectivity().onConnectivityChanged.listen((links) {
        api.hasNetworkLink = links.any((link)=>link!=ConnectivityResult.none);
        if (!_hasLink) { online = false; notifyListeners(); }
        else if(owner==null){online=true;notifyListeners();}
        else { unawaited(resume()); }
      });
      final initialLinks=await Connectivity().checkConnectivity();
      api.hasNetworkLink=initialLinks.any((link)=>link!=ConnectivityResult.none);
      if(!_hasLink)online=false;
      api.onStaleChanged = notifyListeners;
      // Poll every 2 minutes and only in the foreground; returning
      // to the app or regaining connectivity refreshes immediately.
      _retry = Timer.periodic(const Duration(minutes:2), (_) {
        if (_foreground) unawaited(resume());
      });
    } catch (e) { error = e; }
    ready = true;
    notifyListeners();
    if (owner != null) unawaited(_registerPush());
    // Notification permission in context, right after sign-in.
    unawaited(pushNotifications.requestFirstRunPermissions());
    unawaited(resume());
  }

  Future<void> _persist() => secure.write(key:_key,value:jsonEncode({'token':api.token,'installation':api.installation,'user':user,if(_pendingPreferences!=null)'pendingPreferences':_pendingPreferences}));
  void _applyPreferences() {
    final preferences=_pendingPreferences??user;
    locale = preferences?['locale'] ?? 'ar';
    theme = switch(preferences?['theme']) { 'dark' => ThemeMode.dark, 'light' => ThemeMode.light, _ => ThemeMode.system };
  }
  Map<String,String> get _monthlyReport {
    final end=DateUtils.dateOnly(riyadh());
    return {'type':'monthly','from':dayKey(end.subtract(const Duration(days:29))),
      'to':dayKey(end),'locale':locale,'layout':'mobile','page':'1'};
  }

  Future<void> _loadLocal() async {
    api.cacheOwner=owner;api.readCache=local.read;api.writeCache=local.save;api.deleteCache=local.deleteCacheKey;
    final id = owner!;
    today = await local.read(id,'today');
    projects = ((await local.read(id,'projects')) as List?)?.cast<Json>() ?? [];
    history = ((await local.read(id,'history')) as List?)?.cast<Json>() ?? [];
    queue = await local.receipts(id);
    final firstPage={'page':'1'},allPage={'all':'1','page':'1'};
    await Future.wait([
      for(final path in ['leaves','complaints','salaries','corrections'])
        api.restoreCache(path,query:admin?allPage:firstPage),
      if(admin)api.restoreCache('policy'),
      if(admin)api.restoreCache('employees',query:{'role':'employee','page':'1'}),
      if(admin)api.restoreCache('employees',query:{'role':'admin','page':'1'}),
      api.restoreCache('attendance/history',query:firstPage),
      api.restoreCache('notifications',query:{'inbox':'1','page':'1'}),
      api.restoreCache('notifications'),
      api.restoreCache('notifications',query:firstPage),
      api.restoreCache('reports',query:_monthlyReport),
    ]);
  }
  Future<void> login(String phone,String password,{bool offerQuickLogin=true}) async {
    final data = await api.json('auth/mobile',method:'POST',body:{
      'phone':phone,'password':password,'label':deviceModel??Platform.operatingSystem,'version':appVersion,
    }) as Json;
    await _acceptLogin(data,offerQuickLogin);
  }
  Future<void> _acceptLogin(Json data,bool offerQuickLogin) async {
    final previousOwner=owner;
    api.token=data['token'];api.installation=data['installation'];user=data['user'];
    if(previousOwner!=null && previousOwner!=owner){
      api.clearResponseCache();
      await local.clearCache(previousOwner);
    }
    _applyPreferences();
    await _persist();
    await _loadLocal();
    if(quickEnabled && _quickOwner!=owner) await disableQuickLogin();
    quickPromptPending=offerQuickLogin&&quickAvailable&&!quickEnabled;
    error = null; online = _hasLink; notifyListeners();
    unawaited(_registerPush());
    unawaited(resume());
  }
  Future<void> _registerPush() async {
    if (owner == null || api.token == null || mustChange || !online) return;
    final id = owner;
    pushNotifications.onVehicleChange=()=>unawaited(refresh());
    pushNotifications.onReceived=()=>unawaited(inbox.load(force:true));
    await pushNotifications.register(id!, (token) async {
      if (owner != id || api.token == null || mustChange) throw const Failure('login_required');
      await api.json('push/token',method:'POST',body:{'token':token,'platform':Platform.isIOS ? 'ios' : 'android'});
    });
  }
  Future<void> _expire() async {
    _pendingPreferences=null; _preferenceRevision++;
    inbox.reset();
    pushNotifications.clearSession();
    api.cacheOwner=null;api.clearResponseCache();
    api.token = null;
    user = null; today = null; projects = []; history = []; queue = [];
    await _persist();
    notifyListeners();
  }
  Future<void> logout() async {
    if (_capturing || syncing || (owner != null && (await local.pending(owner!)).isNotEmpty)) {
      throw const Failure('queue_before_logout');
    }
    // The installation credential survives sign-out for the same approved installation.
    final pushToken=pushNotifications.registeredToken;
    if(pushToken!=null)try{await api.json('push/token',method:'DELETE',body:{'token':pushToken});}catch(_){/* Sign-out must still work if push cleanup is unavailable. */}
    await api.json('auth/logout',method:'POST',body:{});
    if (owner != null) await local.clearCache(owner!);
    await _expire();
  }
  Future<void> password(String old,String password) async {
    final result = await api.json('me/password',method:'POST',body:{'old':old,'password':password}) as Json;
    api.token = result['token']; user = {...user!,'change_required':false};
    if(quickEnabled) await disableQuickLogin();
    quickPromptPending=quickAvailable&&!quickEnabled;
    await _persist(); notifyListeners(); unawaited(resume());
  }
  Future<void> updateProfile(Json value)async {
    user={...user!,...value};notifyListeners();await _persist();
  }
  Future<void> preferences(String language,String appearance) async {
    if(owner==null)return;
    _pendingPreferences={'locale':language,'theme':appearance};
    user={...user!,..._pendingPreferences!};
    _preferenceRevision++;
    _applyPreferences();
    notifyListeners();
    await _persist();
    if(online && _hasLink)unawaited(_savePreferences());
  }

  Future<void> _savePreferences()=>_savingPreferences??=_flushPreferences().whenComplete(()=>_savingPreferences=null);

  Future<void> _flushPreferences() async {
    final account=owner;
    while(account!=null && owner==account && _pendingPreferences!=null){
      final choice=_pendingPreferences!;
      try{
        await api.json('preferences',method:'PATCH',body:choice);
      }on Failure {
        // Keep the local choice until a later refresh can sync it.
        return;
      }
      if(owner!=account)return;
      user={...user!,...(_pendingPreferences??choice)};
      _preferenceRevision++;
      if(identical(choice,_pendingPreferences))_pendingPreferences=null;
      await _persist();
    }
  }
  Future<void> loginPreferences({String? language,ThemeMode? appearance}) async {
    if(language!=null)locale=language;
    if(appearance!=null)theme=appearance;
    notifyListeners();
    await secure.write(key:_guestLocaleKey,value:locale);
    await secure.write(key:_guestThemeKey,value:switch(theme){ThemeMode.dark=>'dark',ThemeMode.light=>'light',_=>'system'});
  }

  Future<void> refresh() => _refreshTask ??= _refresh().whenComplete(() => _refreshTask = null);
  Future<void> _refresh() async {
    final id = owner;
    if (id == null || api.token == null || mustChange || !_hasLink) return;
    try {
      if(_pendingPreferences!=null)await _savePreferences();
      final prefRevision=_preferenceRevision;
      final overview = await api.refreshOverview();
      final profile = overview['me'] as Json;
      if (owner != id) return;
      final legacyReceipts = queue.where((row) => row['status'] == 'review').toList();
      if (legacyReceipts.isNotEmpty) {
        for (final receipt in legacyReceipts) {
          final result = await api.json('events/'+receipt['id'].toString()) as Json;
          if (owner != id) return;
          await local.acknowledge(id, receipt, result);
        }
        queue = await local.receipts(id);
        if (owner != id) return;
      }
      if(prefRevision!=_preferenceRevision){profile['locale']=user?['locale'];profile['theme']=user?['theme'];}
      user = profile; _applyPreferences();
      today = overview['attendance/today'] as Json; projects = asRows(overview['projects']); history = asRows(overview['attendance/history']);
      await Future.wait([local.save(id,'today',today),local.save(id,'projects',projects),local.save(id,'history',history),_persist()]);
      online = _hasLink; error = null; revision++;
      if(online && owner==id){
        unawaited(inbox.load());
        _warming ??= _warmServices(id).whenComplete(()=>_warming=null);
      }
    } catch (e) { if(owner!=id)return; error = e; if (e is Failure && e.code == 'offline') online = false; }
    notifyListeners();
  }
  Future<void> _warmServices(String account) async {
    Future<void> pages(String path) async {
      try {
        for(var page=1;page<=5 && owner==account && online && _hasLink;page++){
          final query={if(admin && path!='attendance/history')'all':'1','page':'$page'};
          final cached=api.cached(path,query:query);
          final data=cached!=null && api.isFresh(path,query:query,age:const Duration(minutes:5))
              ? cached : await api.refresh(path,query:query);
          if(asRows(data).length<80)break;
        }
      }catch(_){/* Keep the last successful copy for this account. */}
    }
    Future<void> warmPolicy() async {
      if(!admin || api.isFresh('policy',age:const Duration(minutes:10)))return;
      try{await api.refresh('policy');}catch(_){/* Preserve the last saved settings offline. */}
    }
    await Future.wait([warmPolicy(),...['leaves','complaints','salaries','corrections','attendance/history'].map(pages)]);
    if(owner!=account || !_hasLink || !online)return;
    final filters=_monthlyReport;
    try{
      for(int page=1;page<=3 && owner==account && _hasLink && online;page++){
        final query={...filters,'page':'$page'};
        final report=api.isFresh('reports',query:query,age:const Duration(minutes:10))
            ? api.cached('reports',query:query) : await api.refresh('reports',query:query);
        if(report is! Json || (report['rows'] as List).length<80 || page*80>=report['total'])break;
      }
    }catch(_){/* Keep the last report available offline. */}
  }

  Future<void> resume() async {
    await refresh();
    if (online) { unawaited(_registerPush()); await sync(); }
  }
  Future<void> sync() => _capturing ? Future.value() : _syncTask ??= _sync().whenComplete(() => _syncTask = null);
  Future<void> _sync() async {
    final id = owner;
    if (id == null || api.token == null || mustChange) return;
    syncing = true; notifyListeners();
    var submitted = false;
    try {
      for (final event in await local.pending(id)) {
        if (owner != id || api.token == null) break;
        try {
          final result = await api.json('attendance/events',method:'POST',body:{...event,'offline':true}) as Json;
          await local.acknowledge(id,event,result); submitted = true; online = _hasLink;
        } on Failure catch (e) {
          if (e.code == 'event_conflict' || e.code == 'invalid_fields') {
            await local.acknowledge(id,event,{'status':'rejected','reason':e.code});
            continue;
          }
          rethrow;
        }
      }
    } catch (e) { error = e; if (e is Failure && e.code == 'offline') online = false; }
    finally {
      if (owner == id) queue = await local.receipts(id);
      syncing = false; notifyListeners();
    }
    if (submitted) await refresh();
  }

  Future<void> _ensureLocationPermission() async {
    if (!await Geolocator.isLocationServiceEnabled()) throw const Failure('location_disabled');
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
    if (permission == LocationPermission.deniedForever) throw const Failure('location_permanent');
    if (permission == LocationPermission.denied) throw const Failure('location_denied');
  }

  /// Live position while the caller keeps the subscription: a new fix
  /// every 5 metres of movement, so the home pin, zone badge and slide
  /// track the person walking instead of freezing at the opening fix.
  /// Callers cancel when their screen is covered or backgrounded, so
  /// GPS never runs unseen.
  Stream<Position> positionStream() async* {
    await _ensureLocationPermission();
    yield* Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 2,
      ),
    );
  }

  Future<Position> locate() async {
    await _ensureLocationPermission();
    try {
      return await Geolocator.getCurrentPosition(locationSettings:const LocationSettings(accuracy:LocationAccuracy.high,timeLimit:Duration(seconds:20)));
    } on TimeoutException { throw const Failure('location_timeout'); }
  }
  Future<Json> attend(String kind,{Json? project}) async {
    if (_capturing) throw const Failure('capture_busy');
    _capturing = true;
    try {
      await _syncTask;
      return await _capture(kind,project);
    } finally {
      _capturing = false;
    }
  }
  Future<Json> _capture(String kind,Json? project) async {
    final id = owner!;
    final position = await locate();
    if (owner != id) throw const Failure('login_required');
    // A mocked/simulated fix (Android mock-location apps, iOS
    // simulated location) never becomes attendance evidence, online
    // or offline. The server rejects a reported mock as well.
    if (position.isMocked) throw const Failure('mock_location');
    if (position.accuracy <= 0) throw const Failure('poor_accuracy');
    // Approximate-only permission cannot meet the accuracy policy;
    // say so plainly instead of a generic weak-GPS error.
    try {
      if (await Geolocator.getLocationAccuracy() ==
          LocationAccuracyStatus.reduced) {
        throw const Failure('location_reduced');
      }
    } on Failure {
      rethrow;
    } catch (_) {
      // Accuracy-status is advisory; the fix itself is still checked
      // against the policy limit below and on the server.
    }
    final projectLat=project?['latitude'] as num?,projectLng=project?['longitude'] as num?,projectRadius=project?['radius'] as num?;
    if(projectLat!=null && projectLng!=null && projectRadius!=null && Geolocator.distanceBetween(position.latitude,position.longitude,projectLat.toDouble(),projectLng.toDouble())>projectRadius)throw const Failure('outside_project');
    final backlog = (await local.pending(id)).isNotEmpty;
    final offline = !online || backlog;
    if (offline) {
      final limit = today?['max_accuracy'] as num?;
      final mobileAttendance=user?['mobile_attendance']==true;
      if (limit == null || (projects.isEmpty&&!mobileAttendance)) throw const Failure('missing_field_cache');
      if (position.accuracy <= 0 || position.accuracy > limit) throw const Failure('poor_accuracy');
      if (!mobileAttendance && !projects.any((p) => p['active'] != false && p['latitude'] is num && p['longitude'] is num && p['radius'] is num && Geolocator.distanceBetween(position.latitude, position.longitude,
          (p['latitude'] as num).toDouble(), (p['longitude'] as num).toDouble()) <= (p['radius'] as num))) {
        throw const Failure('outside_project');
      }
    }
    final evidence = <String,dynamic>{'id':const Uuid().v4(),'kind':kind,'client_at':DateTime.now().toUtc().toIso8601String(),
      'latitude':position.latitude,'longitude':position.longitude,'accuracy':position.accuracy,if(project!=null)'project_id':project['id'],'offline':offline};
    // Persist before delivery. A lost response is safely retried using this same event ID.
    await local.enqueue(id,evidence);
    Json? result;
    try {
      if (online && !backlog) {
        result = await api.json('attendance/events',method:'POST',body:evidence) as Json;
        await local.acknowledge(id,evidence,result);
        await refresh();
      }
    } on Failure catch(e) {
      if (e.code != 'offline' && e.status < 500 && e.status != 401) {
        await local.acknowledge(id,evidence,{'status':'rejected','reason':e.code});
        rethrow;
      }
      if (e.code == 'offline') online = false;
    } finally {
      if (owner == id) queue = await local.receipts(id);
      notifyListeners();
    }
    return result ?? {'status':'pending'};
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) unawaited(resume());
  }
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this); _retry?.cancel(); _connection?.cancel();
    unawaited(pushNotifications.dispose());
    inbox.dispose(); api.transport.close(); super.dispose();
  }
}
