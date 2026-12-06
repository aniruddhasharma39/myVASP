import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'api_service.dart';

@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    await Firebase.initializeApp();
  } catch (_) {}
}

class PushNotificationService {
  static bool _initialized = false;
  static final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();

  static const AndroidNotificationChannel _delayedPunchChannel =
      AndroidNotificationChannel(
    'vasp_delayed_punches',
    'Delayed Check-In & Check-Out Alerts',
    description: 'Alerts when an employee check-in or check-out exceeds the configured punch time limit.',
    importance: Importance.high,
  );

  static Future<void> init() async {
    if (_initialized || kIsWeb) return;
    try {
      await Firebase.initializeApp();
      FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);

      const androidInit = AndroidInitializationSettings('@drawable/ic_stat_notification');
      await _localNotifications.initialize(
        const InitializationSettings(android: androidInit),
      );

      final androidPlugin = _localNotifications
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      await androidPlugin?.createNotificationChannel(_delayedPunchChannel);

      await FirebaseMessaging.instance.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );

      FirebaseMessaging.onMessage.listen((RemoteMessage message) {
        final notif = message.notification;
        if (notif == null) return;
        _localNotifications.show(
          notif.hashCode,
          notif.title ?? 'myVASP Alert',
          notif.body ?? '',
          NotificationDetails(
            android: AndroidNotificationDetails(
              _delayedPunchChannel.id,
              _delayedPunchChannel.name,
              channelDescription: _delayedPunchChannel.description,
              importance: Importance.high,
              priority: Priority.high,
              icon: '@drawable/ic_stat_notification',
            ),
          ),
        );
      });

      FirebaseMessaging.instance.onTokenRefresh.listen((token) {
        _sendTokenToBackend(token);
      });

      _initialized = true;
    } catch (e) {
      debugPrint('[PushNotificationService] Init skipped: $e');
    }
  }

  static Future<void> syncToken() async {
    if (kIsWeb) return;
    try {
      if (!_initialized) await init();
      if (!_initialized) return;
      final token = await FirebaseMessaging.instance.getToken();
      if (token != null && token.isNotEmpty) {
        await _sendTokenToBackend(token);
      }
    } catch (e) {
      debugPrint('[PushNotificationService] Token sync skipped: $e');
    }
  }

  static Future<void> _sendTokenToBackend(String token) async {
    try {
      await ApiService().registerFcmToken(token, platform: 'android');
    } catch (_) {}
  }
}
