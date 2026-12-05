import 'dart:async';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'notification_sound.dart';

final pushMessengerKey = GlobalKey<ScaffoldMessengerState>();

class PushNotifications {
  final opened=ValueNotifier<Map<String,dynamic>?>(null);
  VoidCallback? onReceived;
  VoidCallback? onVehicleChange;
  StreamSubscription<RemoteMessage>? _openedSubscription;
  void _open(RemoteMessage message){
    if(_owner==null || (message.data['recipient']!=null && message.data['recipient']!=_owner))return;
    opened.value={
      'recipient':_owner,'id':message.data['notification_id'],'destination':message.data['destination'],
      'title':message.notification?.title,'body':message.notification?.body,
    };
  }
  StreamSubscription<String>? _refresh;
  StreamSubscription<RemoteMessage>? _foreground;
  Completer<String>? _registrationEvent;
  String? _registeredToken;
  bool _ready = false;
  Future<void>? _registerTask;
  Future<void> Function(String)? _saveToken;
  String? _owner;
  String? _savedToken;

  Future<void> _save(String token) async {
    _registeredToken = token;
    final save = _saveToken, owner = _owner;
    if (save == null || token == _savedToken) return;
    try {
      await save(token);
      if (_owner == owner) _savedToken = token;
    } catch (error) {
      // Leave unsaved so the next session resume retries registration.
      debugPrint('Push registration could not be saved; will retry: $error');
    }
  }

  Future<void> _handleRegistered(String token) async {
    await _save(token);
    final event = _registrationEvent;
    if (event != null && !event.isCompleted) event.complete(token);
  }

  void clearSession() {
    opened.value=null;
    _owner = null;
    _saveToken = null;
    _savedToken = null;
  }

  Future<void> requestFirstRunPermissions() async {
    if (!Platform.isAndroid) return;
    try {
      if (await Geolocator.checkPermission() == LocationPermission.denied) {
        await Geolocator.requestPermission();
      }
    } catch (_) {}
    try {
      if (!_ready) {
        await Firebase.initializeApp();
        _ready = true;
      }
      final settings = await FirebaseMessaging.instance.getNotificationSettings();
      if (settings.authorizationStatus == AuthorizationStatus.notDetermined) {
        await FirebaseMessaging.instance.requestPermission(alert:true,badge:true,sound:true);
      }
    } catch (_) {}
  }

  String? get registeredToken => _registeredToken;

  Future<void> register(String owner, Future<void> Function(String token) saveToken) {
    if (_owner != owner) _savedToken = null;
    _owner = owner;
    _saveToken = saveToken;
    return _registerTask ??= _register().whenComplete(() => _registerTask = null);
  }

  Future<void> _register() async {
    if (!Platform.isIOS && !Platform.isAndroid) return;
    try {
      if (!_ready) {
        await Firebase.initializeApp();
        _ready = true;
      }
      if (_refresh == null) {
        if (Platform.isIOS) {
          await FirebaseMessaging.instance
              .setForegroundNotificationPresentationOptions(sound: true);
        }
        _refresh = FirebaseMessaging.instance.onRegistered.listen((token) {
          unawaited(_handleRegistered(token));
        }, onError: (Object error) { debugPrint('Push registration event failed: $error'); });
        _openedSubscription=FirebaseMessaging.onMessageOpenedApp.listen(_open);
        final initial=await FirebaseMessaging.instance.getInitialMessage();
        if(initial!=null)_open(initial);
        _foreground = FirebaseMessaging.onMessage.listen((message) {
          final title = message.notification?.title,
              body = message.notification?.body;
          if (_owner == null || (message.data['recipient']!=null && message.data['recipient']!=_owner) || (title == null && body == null)) return;
          final recipient=_owner;
          if(message.data['destination']=='vehicles')onVehicleChange?.call();
          onReceived?.call();
          if (Platform.isAndroid) playNotificationSound();
          pushMessengerKey.currentState?.showSnackBar(
            SnackBar(
              action:SnackBarAction(label:Localizations.localeOf(pushMessengerKey.currentContext!).languageCode=='ar'?'فتح':'Open',onPressed:(){if(_owner==recipient)_open(message);}),
              content: Text(
                [title, body]
                    .whereType<String>()
                    .where((value) => value.isNotEmpty)
                    .join("\n"),
              ),
            ),
          );
        });
      }
      var settings = await FirebaseMessaging.instance.getNotificationSettings();
      if (settings.authorizationStatus == AuthorizationStatus.notDetermined) {
        settings = await FirebaseMessaging.instance.requestPermission(
          alert: true,
          badge: true,
          sound: true,
        );
      }
      if (settings.authorizationStatus != AuthorizationStatus.authorized &&
          settings.authorizationStatus != AuthorizationStatus.provisional)
        return;
      if (_registeredToken != null) {
        await _save(_registeredToken!);
        return;
      }
      if (_savedToken == null) {
        if (Platform.isIOS) {
          // Permission can arrive before APNs finishes registering this installation.
          final messaging = FirebaseMessaging.instance;
          for (var attempt = 0; await messaging.getAPNSToken() == null; attempt++) {
            if (attempt == 10) {
              debugPrint('APNs registration is pending; will retry on resume.');
              return;
            }
            await Future<void>.delayed(const Duration(seconds: 1));
          }
        }
        if (_owner == null) return;
        final event = Completer<String>();
        _registrationEvent = event;
        try {
          await FirebaseMessaging.instance
              .register()
              .timeout(const Duration(seconds: 20));
          final token = await event.future.timeout(const Duration(seconds: 20));
          if (_savedToken == null) await _save(token);
        } finally {
          if (identical(_registrationEvent, event)) _registrationEvent = null;
        }
      }
    } catch (error, stackTrace) {
      // Push setup must never block login or attendance.
      debugPrint('Push setup failed: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  Future<void> dispose() async {
    clearSession();
    await _refresh?.cancel();
    await _foreground?.cancel();
    await _openedSubscription?.cancel();
    opened.dispose();
  }
}
