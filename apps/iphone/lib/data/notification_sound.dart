import 'dart:async';
import 'package:flutter/services.dart';

const _notificationSound=MethodChannel('beyond/notification_sound');

void playNotificationSound(){
  unawaited(_notificationSound.invokeMethod<void>('play').catchError((Object _){}));
}
