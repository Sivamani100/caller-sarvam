import 'dart:io';

import 'package:android_intent_plus/android_intent.dart';

class ForwardingService {
  ForwardingService._();

  static Future<bool> openCallSettings() async {
    if (!Platform.isAndroid) return false;

    const actions = [
      'android.settings.CALL_SETTINGS',
      'android.settings.NETWORK_OPERATOR_SETTINGS',
      'android.settings.SETTINGS',
    ];

    for (final action in actions) {
      try {
        final intent = AndroidIntent(action: action);
        await intent.launch();
        return true;
      } catch (_) {
        continue;
      }
    }
    return false;
  }

  static Future<bool> openBatteryOptimizationSettings() async {
    if (!Platform.isAndroid) return false;
    try {
      const intent = AndroidIntent(
        action: 'android.settings.IGNORE_BATTERY_OPTIMIZATION_SETTINGS',
      );
      await intent.launch();
      return true;
    } catch (_) {
      return openAppNotificationSettings();
    }
  }

  static Future<bool> openAppNotificationSettings() async {
    if (!Platform.isAndroid) return false;
    try {
      const intent = AndroidIntent(
        action: 'android.settings.APP_NOTIFICATION_SETTINGS',
        arguments: <String, dynamic>{
          'android.provider.extra.APP_PACKAGE':
              'com.caller.ai.telugu_call_assistant',
        },
      );
      await intent.launch();
      return true;
    } catch (_) {
      return false;
    }
  }

  static String carrierMenuHint(String carrier) {
    switch (carrier) {
      case 'jio':
        return 'Phone App → Settings → Calling Accounts → Jio SIM → Call Forwarding → Voice. '
            'Make sure mobile data/VoLTE is ON while saving. Jio supports forwarding to 080/079 landlines with +91, not BSNL numbers.';
      case 'airtel':
        return 'Phone App → Settings → Calling Accounts → Airtel SIM → Call Forwarding → Voice. '
            'If Airtel Missed Call Alert occupies a slot, replace it with your +91 AI number.';
      case 'vi':
        return 'Phone App → Settings → Calling Accounts → Vi SIM → Call Forwarding → Voice. '
            'Set Busy, Unanswered, and Unreachable using the +91 prefix.';
      case 'bsnl':
        return 'Phone App → Settings → Calling Accounts → BSNL SIM → Call Forwarding. '
            'If VoLTE UT fails on BSNL, switch SIM network temporarily to 3G/2G or use the MyBSNL portal to save the +91 number.';
      default:
        return 'Phone App → Settings → Calling Accounts → Select your SIM → Call Forwarding → '
            'Set When Busy, When Unanswered, and When Unreachable to your +91 AI number.';
    }
  }
}
