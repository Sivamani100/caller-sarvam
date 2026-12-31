import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/callback_time_parser.dart';
import '../firebase_options.dart';
import 'callback_alarm_service.dart';

Future<void> _scheduleAlarmFromRemoteData(Map<String, dynamic> data) async {
  final interactionId = (data['interaction_id'] as String?) ?? '';
  final rawCallbackAt = (data['callback_at'] as String?)?.trim();
  final rawCallbackTime = (data['callback_time'] as String?)?.trim();
  if ((rawCallbackAt == null || rawCallbackAt.isEmpty) &&
      (rawCallbackTime == null || rawCallbackTime.isEmpty)) {
    return;
  }

  final stored = rawCallbackAt != null && rawCallbackAt.isNotEmpty
      ? DateTime.tryParse(rawCallbackAt)
      : null;
  final meetingAt = CallbackTimeParser.resolveMeetingTime(
    storedCallbackAt: stored,
    callbackTime: rawCallbackTime,
    referenceTime: DateTime.now(),
  );
  if (meetingAt == null) return;

  final callerLabel = (data['caller_name'] as String?)?.trim().isNotEmpty == true
      ? (data['caller_name'] as String).trim()
      : ((data['caller_number'] as String?) ?? 'Caller');

  await CallbackAlarmService.instance.scheduleAdvanceAlarm(
    key: interactionId.isNotEmpty ? interactionId : 'remote_${meetingAt.millisecondsSinceEpoch}',
    interactionId: interactionId,
    callerLabel: callerLabel,
    meetingTime: meetingAt,
    reason: (data['body'] as String?),
  );
}

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
    }
    await CallbackAlarmService.instance.initialize();
    await _scheduleAlarmFromRemoteData(message.data);
  } catch (_) {}
}

class PushService {
  PushService(this._client);

  final SupabaseClient _client;
  final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();
  final StreamController<String> _openedInteractionController =
      StreamController<String>.broadcast();

  bool _initialized = false;
  bool _firebaseReady = false;
  String? _currentToken;
  String? _initError;

  bool get isFirebaseReady => _firebaseReady;
  String? get currentToken => _currentToken;
  String? get initError => _initError;
  Stream<String> get openedInteractionStream =>
      _openedInteractionController.stream;

  static const AndroidNotificationChannel urgentChannel =
      AndroidNotificationChannel(
    'urgent_calls',
    'Urgent AI Calls',
    description:
        'High-priority alerts when an AI-screened call is marked urgent',
    importance: Importance.max,
    playSound: true,
    enableVibration: true,
  );

  static const AndroidNotificationChannel summaryChannel =
      AndroidNotificationChannel(
    'call_summaries',
    'Call Summaries',
    description: 'Post-call summaries from your Telugu AI Call Assistant',
    importance: Importance.defaultImportance,
  );

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;

    const androidInit = AndroidInitializationSettings('ic_notification');
    const initSettings = InitializationSettings(android: androidInit);
    await _localNotifications.initialize(
      settings: initSettings,
      onDidReceiveNotificationResponse: (response) {
        final payload = response.payload;
        if (payload == null || payload.isEmpty) return;
        try {
          final map = jsonDecode(payload) as Map<String, dynamic>;
          final interactionId = map['interaction_id'] as String?;
          if (interactionId != null && interactionId.isNotEmpty) {
            _openedInteractionController.add(interactionId);
          }
        } catch (_) {}
      },
    );

    final androidPlugin = _localNotifications
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
    await androidPlugin?.createNotificationChannel(urgentChannel);
    await androidPlugin?.createNotificationChannel(summaryChannel);
    await androidPlugin?.createNotificationChannel(CallbackAlarmService.alarmChannel);
    await CallbackAlarmService.instance.initialize(plugin: _localNotifications);
    if (Platform.isAndroid) {
      await androidPlugin?.requestNotificationsPermission();
      await CallbackAlarmService.instance.requestExactAlarmsPermission();
    }

    try {
      final launchDetails =
          await _localNotifications.getNotificationAppLaunchDetails();
      final launchPayload = launchDetails?.notificationResponse?.payload;
      if (launchDetails?.didNotificationLaunchApp == true &&
          launchPayload != null &&
          launchPayload.isNotEmpty) {
        final map = jsonDecode(launchPayload) as Map<String, dynamic>;
        final interactionId = map['interaction_id'] as String?;
        if (interactionId != null && interactionId.isNotEmpty) {
          _openedInteractionController.add(interactionId);
        }
      }
    } catch (_) {}

    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(
          options: DefaultFirebaseOptions.currentPlatform,
        );
      }
      _firebaseReady = true;
    } catch (e) {
      // Allows local dev/APK builds even before google-services.json is placed
      _firebaseReady = false;
      _initError = 'Firebase not configured yet (add google-services.json)';
      debugPrint('[PushService] Firebase unavailable: $e');
      return;
    }

    FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);

    final messaging = FirebaseMessaging.instance;
    await messaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );

    // Standard FCM registration token API (FID registration is off by default on Android)
    // ignore: deprecated_member_use
    _currentToken = await messaging.getToken();
    if (_currentToken != null && _client.auth.currentUser != null) {
      await syncTokenToBackend(_currentToken!);
    }

    // ignore: deprecated_member_use
    messaging.onTokenRefresh.listen((newToken) async {
      _currentToken = newToken;
      if (_client.auth.currentUser != null) {
        await syncTokenToBackend(newToken);
      }
    });

    FirebaseMessaging.onMessage.listen(_handleForegroundMessage);
    FirebaseMessaging.onMessageOpenedApp.listen(_handleOpenedRemoteMessage);

    final initial = await messaging.getInitialMessage();
    if (initial != null) {
      _handleOpenedRemoteMessage(initial);
    }
  }

  Future<void> syncCurrentUserToken() async {
    if (!_firebaseReady) return;
    // ignore: deprecated_member_use
    _currentToken ??= await FirebaseMessaging.instance.getToken();
    if (_currentToken != null) {
      await syncTokenToBackend(_currentToken!);
    }
  }

  Future<void> syncTokenToBackend(String token) async {
    try {
      await _client.functions.invoke(
        'register-device',
        body: {
          'fcm_token': token,
          'platform': Platform.isIOS ? 'ios' : 'android',
          'device_label': Platform.operatingSystem,
        },
      );
    } catch (e) {
      debugPrint('[PushService] Failed to register token: $e');
    }
  }

  Future<void> _handleForegroundMessage(RemoteMessage message) async {
    await _scheduleAlarmFromRemoteData(message.data);
    final notification = message.notification;
    final data = message.data;
    final title = notification?.title ?? data['title'] as String? ?? 'AI Call Update';
    final body = notification?.body ?? data['body'] as String? ?? '';
    final type = (data['type'] as String?) ?? '';
    final interactionId = (data['interaction_id'] as String?) ?? '';
    final isUrgent = type.contains('urgent');

    final channel = isUrgent ? urgentChannel : summaryChannel;
    final androidDetails = AndroidNotificationDetails(
      channel.id,
      channel.name,
      channelDescription: channel.description,
      importance: channel.importance,
      priority: isUrgent ? Priority.max : Priority.defaultPriority,
      tag: interactionId.isNotEmpty ? interactionId : null,
    );

    await _localNotifications.show(
      id: interactionId.isNotEmpty
          ? interactionId.hashCode
          : DateTime.now().millisecondsSinceEpoch.remainder(100000),
      title: title,
      body: body,
      notificationDetails: NotificationDetails(android: androidDetails),
      payload: jsonEncode(data),
    );
  }

  void _handleOpenedRemoteMessage(RemoteMessage message) {
    final interactionId = message.data['interaction_id'] as String?;
    if (interactionId != null && interactionId.isNotEmpty) {
      _openedInteractionController.add(interactionId);
    }
  }

  void dispose() {
    _openedInteractionController.close();
  }
}
