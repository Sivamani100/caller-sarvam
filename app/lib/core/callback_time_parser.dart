class CallbackTimeParser {
  CallbackTimeParser._();

  static const Duration istOffset = Duration(hours: 5, minutes: 30);

  /// Parses an explicit ISO timestamp ([callbackAtRaw]) or falls back to
  /// natural callback phrases like "Tomorrow 11 AM", "Today 5:30 PM",
  /// "In 30 minutes" anchored to [referenceTime] in local/IST wall time.
  static DateTime? resolveMeetingTime({
    DateTime? storedCallbackAt,
    String? callbackTime,
    required DateTime referenceTime,
  }) {
    if (storedCallbackAt != null) {
      return storedCallbackAt.toLocal();
    }

    final rawText = callbackTime?.trim() ?? '';
    if (rawText.isEmpty) return null;

    final lower = rawText.toLowerCase();
    if (lower == 'not specified' ||
        lower == 'none' ||
        lower == 'n/a' ||
        lower == 'unknown') {
      return null;
    }

    final directIso = DateTime.tryParse(rawText);
    if (directIso != null) {
      return directIso.toLocal();
    }

    final ref = referenceTime.toLocal();

    final relMatch = RegExp(
      r'\b(?:in|after)?\s*(\d{1,3})\s*(min|mins|minute|minutes|hr|hrs|hour|hours)\b',
    ).firstMatch(lower);
    if (relMatch != null) {
      final amount = int.tryParse(relMatch.group(1) ?? '');
      final unit = relMatch.group(2) ?? '';
      if (amount != null && amount > 0 && amount <= 1440) {
        return unit.startsWith('hr') || unit.startsWith('hour')
            ? ref.add(Duration(hours: amount))
            : ref.add(Duration(minutes: amount));
      }
    }

    if (lower == 'now' || lower == 'asap' || lower.contains('immediately')) {
      return ref.add(const Duration(minutes: 10));
    }

    var dayOffset = 0;
    var explicitDayWord = false;
    if (lower.contains('day after tomorrow')) {
      dayOffset = 2;
      explicitDayWord = true;
    } else if (lower.contains('tomorrow') || lower.contains('repu')) {
      dayOffset = 1;
      explicitDayWord = true;
    } else if (lower.contains('today')) {
      dayOffset = 0;
      explicitDayWord = true;
    }

    int? hour;
    var minute = 0;

    final clockMatch = RegExp(
      r'\b(\d{1,2})(?:[:.](\d{2}))?\s*(am|pm|a\.m\.|p\.m\.)\b',
    ).firstMatch(lower);
    final twentyFourMatch =
        RegExp(r'\b([01]?\d|2[0-3]):([0-5]\d)\b').firstMatch(lower);
    final oClockMatch =
        RegExp(r"\b(\d{1,2})\s*(?:o'?clock|hrs)\b").firstMatch(lower);

    if (clockMatch != null) {
      var h = int.tryParse(clockMatch.group(1) ?? '') ?? 0;
      final m = int.tryParse(clockMatch.group(2) ?? '') ?? 0;
      final meridiem = (clockMatch.group(3) ?? '').replaceAll('.', '');
      if (h >= 1 && h <= 12 && m >= 0 && m <= 59) {
        if (meridiem == 'pm' && h < 12) h += 12;
        if (meridiem == 'am' && h == 12) h = 0;
        hour = h;
        minute = m;
      }
    } else if (twentyFourMatch != null) {
      hour = int.tryParse(twentyFourMatch.group(1) ?? '');
      minute = int.tryParse(twentyFourMatch.group(2) ?? '') ?? 0;
    } else if (oClockMatch != null) {
      final h = int.tryParse(oClockMatch.group(1) ?? '');
      if (h != null && h >= 1 && h <= 12) {
        hour = (lower.contains('morning') || h >= 8) ? h : h + 12;
      }
    } else if (lower.contains('morning')) {
      hour = 10;
    } else if (lower.contains('afternoon') || lower.contains('lunch')) {
      hour = 14;
      minute = 30;
    } else if (lower.contains('evening')) {
      hour = 17;
      minute = 30;
    } else if (lower.contains('night')) {
      hour = 20;
      minute = 30;
    }

    if (hour == null) return null;

    var candidate = DateTime(
      ref.year,
      ref.month,
      ref.day + dayOffset,
      hour,
      minute,
    );

    if (!explicitDayWord && !candidate.isAfter(ref)) {
      candidate = DateTime(
        ref.year,
        ref.month,
        ref.day + 1,
        hour,
        minute,
      );
    }

    return candidate;
  }

  /// Computes when the 5-minute advance alarm should fire.
  /// Returns null only if [meetingTime] has already passed beyond [gracePast].
  static DateTime? computeAlarmTime(
    DateTime meetingTime, {
    int leadMinutes = 5,
    DateTime? now,
    Duration gracePast = const Duration(minutes: 2),
  }) {
    final current = (now ?? DateTime.now()).toLocal();
    final localMeeting = meetingTime.toLocal();
    if (localMeeting.isBefore(current.subtract(gracePast))) {
      return null;
    }

    final advanceTime = localMeeting.subtract(Duration(minutes: leadMinutes));
    if (advanceTime.isAfter(current.add(const Duration(seconds: 5)))) {
      return advanceTime;
    }

    // Meeting is within the next 5 minutes right now -> ring in 8 seconds!
    return current.add(const Duration(seconds: 8));
  }
}
