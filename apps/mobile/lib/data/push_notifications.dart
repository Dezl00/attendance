import 'dart:async';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

final pushMessengerKey = GlobalKey<ScaffoldMessengerState>();

class PushNotifications {
  StreamSubscription<String>? _refresh;
  StreamSubscription<RemoteMessage>? _foreground;
  String? _registeredToken;
  bool _ready = false;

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

  Future<void> register(Future<void> Function(String token) saveToken) async {
    if (!Platform.isAndroid) return;
    try {
      if (!_ready) {
        await Firebase.initializeApp();
        _ready = true;
        _refresh = FirebaseMessaging.instance.onRegistered.listen((token) {
          _registeredToken = token;
          unawaited(saveToken(token).catchError((_) {}));
        });
        _foreground = FirebaseMessaging.onMessage.listen((message) {
          final title = message.notification?.title,
              body = message.notification?.body;
          if (title == null && body == null) return;
          pushMessengerKey.currentState?.showSnackBar(
            SnackBar(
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
      await FirebaseMessaging.instance.register();
    } catch (_) {
      // Push setup must never block login or attendance.
    }
  }

  Future<void> dispose() async {
    await _refresh?.cancel();
    await _foreground?.cancel();
  }
}
