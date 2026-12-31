import 'dart:convert';
import 'dart:io';

import 'package:android_intent_plus/android_intent.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:intl/intl.dart';
import 'package:timezone/data/latest_10y.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../core/callback_time_parser.dart';
import '../models/call_record.dart';

class CallbackAlarmService {
  CallbackAlarmService._();

  static final CallbackAlarmService instance = CallbackAlarmService._();

  static const String alarmChannelId = 'callback_alarms';
  static const String alarmChannelName = '5-Min Pre-Call Alarms';
  static const String alarmChannelDescription =
      'Loud exact alarms firing 5 minutes before a scheduled customer or developer callback';

  FlutterLocalNotificationsPlugin? _plugin;
  bool _tzInitialized = false;
  bool _channelInitialized = false;

  static final AndroidNotificationChannel alarmChannel =
      AndroidNotificationChannel(
    alarmChannelId,
    alarmChannelName,
    description: alarmChannelDescription,
    importance: Importance.max,
    playSound: true,
    enableVibration: true,
    vibrationPattern: Int64List.fromList([0, 700, 350, 700, 350, 700]),
    audioAttributesUsage: AudioAttributesUsage.alarm,
  );

  void _ensureTimezoneInitialized() {
    if (_tzInitialized) return;
    tz_data.initializeTimeZones();
    _tzInitialized = true;
  }

  static int alarmIdForKey(String key) {
    final positiveHash = 'alarm:$key'.hashCode & 0x7FFFFFFF;
    return 100000 + (positiveHash % 2000000000);
  }

  Future<void> initialize({
    FlutterLocalNotificationsPlugin? plugin,
    void Function(NotificationResponse)? onDidReceiveNotificationResponse,
  }) async {
    _ensureTimezoneInitialized();
    _plugin = plugin ?? _plugin ?? FlutterLocalNotificationsPlugin();

    if (_channelInitialized || kIsWeb || !Platform.isAndroid) {
      return;
    }

    const androidInit = AndroidInitializationSettings('ic_notification');
    const initSettings = InitializationSettings(android: androidInit);
    try {
      if (onDidReceiveNotificationResponse != null) {
        await _plugin!.initialize(
          settings: initSettings,
          onDidReceiveNotificationResponse: onDidReceiveNotificationResponse,
        );
      } else if (plugin == null) {
        await _plugin!.initialize(settings: initSettings);
      }

      final androidPlugin = _plugin!
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();
      await androidPlugin?.createNotificationChannel(alarmChannel);
      _channelInitialized = true;
    } catch (e) {
      debugPrint('[CallbackAlarmService] init error: $e');
    }
  }

  Future<bool> canScheduleExactAlarms() async {
    if (kIsWeb || !Platform.isAndroid) return true;
    await initialize();
    try {
      final androidPlugin = _plugin!
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();
      return (await androidPlugin?.canScheduleExactNotifications()) ?? true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> requestExactAlarmsPermission() async {
    if (kIsWeb || !Platform.isAndroid) return true;
    await initialize();
    try {
      final androidPlugin = _plugin!
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();
      final already = await androidPlugin?.canScheduleExactNotifications();
      if (already == true) return true;
      await androidPlugin?.requestFullScreenIntentPermission();
      return (await androidPlugin?.requestExactAlarmsPermission()) ?? false;
    } catch (e) {
      debugPrint('[CallbackAlarmService] permission check failed: $e');
      return false;
    }
  }

  NotificationDetails _alarmDetails({required String tag}) {
    final androidDetails = AndroidNotificationDetails(
      alarmChannelId,
      alarmChannelName,
      channelDescription: alarmChannelDescription,
      importance: Importance.max,
      priority: Priority.max,
      category: AndroidNotificationCategory.alarm,
      audioAttributesUsage: AudioAttributesUsage.alarm,
      fullScreenIntent: true,
      visibility: NotificationVisibility.public,
      playSound: true,
      enableVibration: true,
      vibrationPattern: Int64List.fromList([0, 700, 350, 700, 350, 700]),
      additionalFlags: Int32List.fromList([4]), // FLAG_INSISTENT alarm loop
      tag: tag,
    );
    return NotificationDetails(android: androidDetails);
  }

  Future<DateTime?> scheduleAdvanceAlarm({
    required String key,
    required String interactionId,
    required String callerLabel,
    required DateTime meetingTime,
    String? reason,
    int leadMinutes = 5,
  }) async {
    final alarmAt = CallbackTimeParser.computeAlarmTime(
      meetingTime,
      leadMinutes: leadMinutes,
    );
    if (alarmAt == null) {
      await cancelAlarm(key);
      return null;
    }

    if (kIsWeb || !Platform.isAndroid) {
      return alarmAt;
    }

    await initialize();
    final location = tz.getLocation('Asia/Kolkata');
    final scheduledTz = tz.TZDateTime.fromMillisecondsSinceEpoch(
      location,
      alarmAt.toUtc().millisecondsSinceEpoch,
    );

    final meetingText = DateFormat('h:mm a').format(meetingTime.toLocal());
    final cleanReason = reason?.trim() ?? '';
    final title = 'Call in $leadMinutes min: $callerLabel';
    final body = cleanReason.isNotEmpty
        ? 'Scheduled at $meetingText · $cleanReason'
        : 'Callback / meeting scheduled at $meetingText';
    final payload = jsonEncode({
      'type': 'callback_alarm',
      'interaction_id': interactionId,
      'call_key': key,
    });
    final id = alarmIdForKey(key);
    final details = _alarmDetails(tag: 'alarm_$key');

    try {
      await _plugin!.zonedSchedule(
        id: id,
        scheduledDate: scheduledTz,
        notificationDetails: details,
        androidScheduleMode: AndroidScheduleMode.alarmClock,
        title: title,
        body: body,
        payload: payload,
      );
      return alarmAt;
    } catch (e) {
      debugPrint('[CallbackAlarmService] alarmClock failed, trying exact: $e');
      try {
        await _plugin!.zonedSchedule(
          id: id,
          scheduledDate: scheduledTz,
          notificationDetails: details,
          androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
          title: title,
          body: body,
          payload: payload,
        );
        return alarmAt;
      } catch (fallbackErr) {
        debugPrint('[CallbackAlarmService] exact fallback failed: $fallbackErr');
        try {
          await _plugin!.zonedSchedule(
            id: id,
            scheduledDate: scheduledTz,
            notificationDetails: details,
            androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
            title: title,
            body: body,
            payload: payload,
          );
          return alarmAt;
        } catch (_) {
          return null;
        }
      }
    }
  }

  Future<void> cancelAlarm(String key) async {
    if (kIsWeb || !Platform.isAndroid) return;
    await initialize();
    try {
      await _plugin?.cancel(id: alarmIdForKey(key));
    } catch (_) {}
  }

  Future<void> syncAlarmsForCalls(List<CallRecord> calls) async {
    if (kIsWeb || !Platform.isAndroid) return;
    await initialize();

    final desiredIds = <int>{};
    for (final call in calls) {
      if (call.isSpam || call.isCalledBack) continue;
      final meetingAt = call.effectiveMeetingTime;
      if (meetingAt == null) continue;
      final alarmAt = CallbackTimeParser.computeAlarmTime(meetingAt);
      if (alarmAt == null) continue;

      desiredIds.add(alarmIdForKey(call.id));
      await scheduleAdvanceAlarm(
        key: call.id,
        interactionId: call.interactionId,
        callerLabel: call.displayTitle,
        meetingTime: meetingAt,
        reason: call.reason ?? call.displaySubtitle,
      );
    }

    try {
      final pending = await _plugin?.pendingNotificationRequests() ?? const [];
      for (final req in pending) {
        if (req.id >= 100000 && !desiredIds.contains(req.id)) {
          await _plugin?.cancel(id: req.id);
        }
      }
    } catch (_) {}
  }

  Future<bool> openSystemClockAlarm({
    required String callerLabel,
    required DateTime meetingTime,
    int leadMinutes = 5,
  }) async {
    if (kIsWeb || !Platform.isAndroid) return false;
    final target = meetingTime.toLocal().subtract(Duration(minutes: leadMinutes));
    try {
      final intent = AndroidIntent(
        action: 'android.intent.action.SET_ALARM',
        arguments: <String, dynamic>{
          'android.intent.extra.alarm.HOUR': target.hour,
          'android.intent.extra.alarm.MINUTES': target.minute,
          'android.intent.extra.alarm.MESSAGE':
              'Gateway Call: $callerLabel (in ${leadMinutes}m)',
          'android.intent.extra.alarm.SKIP_UI': false,
        },
      );
      await intent.launch();
      return true;
    } catch (e) {
      debugPrint('[CallbackAlarmService] SET_ALARM failed: $e');
      return false;
    }
  }
}
