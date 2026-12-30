import 'package:url_launcher/url_launcher.dart';

class PhoneUtils {
  PhoneUtils._();

  static String? normalizeIndianPhone(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    final lower = trimmed.toLowerCase();
    if (lower == 'unknown' ||
        lower == 'anonymous' ||
        lower == 'private' ||
        lower == 'restricted' ||
        lower == 'withheld') {
      return null;
    }

    final hasPlus = trimmed.startsWith('+');
    final digits = trimmed.replaceAll(RegExp(r'\D'), '');
    if (digits.length < 7 || digits.length > 15) return null;

    if (hasPlus) return '+$digits';

    if (digits.length == 10 && RegExp(r'^[6-9]').hasMatch(digits)) {
      return '+91$digits';
    }
    if (digits.length == 11 && digits.startsWith('0')) {
      return '+91${digits.substring(1)}';
    }
    if (digits.length == 12 && digits.startsWith('91')) {
      return '+$digits';
    }
    if (digits.length == 10) {
      return '+91$digits';
    }
    return '+$digits';
  }

  static String formatDisplay(String? e164) {
    if (e164 == null || e164.isEmpty) return 'Unknown number';
    if (e164.startsWith('+91') && e164.length == 13) {
      final n = e164.substring(3);
      return '+91 ${n.substring(0, 5)} ${n.substring(5)}';
    }
    return e164;
  }

  static Future<bool> dialNumber(String phoneNumber) async {
    final normalized = normalizeIndianPhone(phoneNumber) ?? phoneNumber.trim();
    final uri = Uri(scheme: 'tel', path: normalized);
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}
