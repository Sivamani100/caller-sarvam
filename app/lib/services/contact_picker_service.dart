import 'dart:io';

import 'package:flutter/services.dart';

class PickedPhoneContact {
  const PickedPhoneContact({required this.name, required this.number});

  final String name;
  final String number;
}

class ContactPickerService {
  ContactPickerService._();

  static const MethodChannel _channel = MethodChannel(
    'com.caller.ai.telugu_call_assistant/contacts',
  );

  static Future<PickedPhoneContact?> pickPhoneContact() async {
    if (!Platform.isAndroid) return null;
    final res = await _channel.invokeMapMethod<String, dynamic>(
      'pickPhoneContact',
    );
    if (res == null) return null;
    final number = (res['number'] as String?)?.trim() ?? '';
    final name = (res['name'] as String?)?.trim() ?? '';
    if (number.isEmpty) return null;
    return PickedPhoneContact(name: name, number: number);
  }
}
