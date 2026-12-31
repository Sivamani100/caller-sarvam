import '../core/callback_time_parser.dart';
import '../core/phone_utils.dart';

class TranscriptTurn {
  const TranscriptTurn({
    required this.role,
    required this.text,
    this.enText,
    this.teText,
    this.timestamp,
  });

  final String role; // 'agent' | 'caller'
  final String text;
  final String? enText;
  final String? teText;
  final String? timestamp;

  bool get isAgent => role == 'agent';

  factory TranscriptTurn.fromMap(Map<String, dynamic> map) {
    final text = (map['text'] as String?) ??
        (map['te_text'] as String?) ??
        (map['en_text'] as String?) ??
        '';
    return TranscriptTurn(
      role: (map['role'] as String?) ?? 'caller',
      text: text,
      enText: map['en_text'] as String?,
      teText: map['te_text'] as String?,
      timestamp: map['timestamp'] as String?,
    );
  }
}

class CallRecord {
  const CallRecord({
    required this.id,
    required this.userId,
    required this.interactionId,
    required this.agentId,
    this.deploymentId,
    this.callerNumber,
    this.callerName,
    required this.startTime,
    this.endTime,
    required this.durationSeconds,
    required this.billedMinutes,
    this.reason,
    this.callbackTime,
    this.callbackAt,
    required this.urgency,
    this.summary,
    required this.transcript,
    required this.recordingAvailable,
    this.urgentAlertedAt,
    required this.isRead,
    required this.isCalledBack,
    required this.source,
  });

  final String id;
  final String userId;
  final String interactionId;
  final String agentId;
  final String? deploymentId;
  final String? callerNumber;
  final String? callerName;
  final DateTime startTime;
  final DateTime? endTime;
  final double durationSeconds;
  final int billedMinutes;
  final String? reason;
  final String? callbackTime;
  final DateTime? callbackAt;
  final String urgency; // urgent | normal | spam | in_progress | incomplete
  final String? summary;
  final List<TranscriptTurn> transcript;
  final bool recordingAvailable;
  final DateTime? urgentAlertedAt;
  final bool isRead;
  final bool isCalledBack;
  final String source;

  bool get isUrgent => urgency == 'urgent' || urgency == 'in_progress';
  bool get isSpam => urgency == 'spam';
  bool get isInProgress => source == 'urgent_tool' && endTime == null;

  DateTime? get effectiveMeetingTime => CallbackTimeParser.resolveMeetingTime(
        storedCallbackAt: callbackAt,
        callbackTime: callbackTime,
        referenceTime: startTime,
      );

  DateTime? get fiveMinAlarmTime {
    if (isSpam || isCalledBack) return null;
    final meeting = effectiveMeetingTime;
    if (meeting == null) return null;
    return CallbackTimeParser.computeAlarmTime(meeting);
  }

  String get displayTitle {
    final cleaned = callerName?.trim() ?? '';
    final lower = cleaned.toLowerCase();
    if (cleaned.isNotEmpty &&
        lower != 'unknown' &&
        lower != 'none' &&
        lower != 'n/a' &&
        lower != 'null' &&
        lower != 'anonymous') {
      return cleaned;
    }
    return PhoneUtils.formatDisplay(callerNumber);
  }

  String get displaySubtitle {
    if (summary != null && summary!.trim().isNotEmpty) {
      return summary!.trim();
    }
    if (reason != null && reason!.trim().isNotEmpty) {
      return reason!.trim();
    }
    return 'Screened call';
  }

  factory CallRecord.fromMap(Map<String, dynamic> map) {
    final rawTranscript = map['transcript'];
    final turns = <TranscriptTurn>[];
    if (rawTranscript is List) {
      for (final item in rawTranscript) {
        if (item is Map<String, dynamic>) {
          turns.add(TranscriptTurn.fromMap(item));
        } else if (item is Map) {
          turns.add(TranscriptTurn.fromMap(Map<String, dynamic>.from(item)));
        }
      }
    }

    return CallRecord(
      id: map['id'] as String,
      userId: map['user_id'] as String,
      interactionId: map['interaction_id'] as String,
      agentId: (map['agent_id'] as String?) ?? '',
      deploymentId: map['deployment_id'] as String?,
      callerNumber: map['caller_number'] as String?,
      callerName: map['caller_name'] as String?,
      startTime: DateTime.parse(map['start_time'] as String).toLocal(),
      endTime: map['end_time'] != null
          ? DateTime.tryParse(map['end_time'] as String)?.toLocal()
          : null,
      durationSeconds: (map['duration_seconds'] as num?)?.toDouble() ?? 0,
      billedMinutes: (map['billed_minutes'] as num?)?.toInt() ?? 0,
      reason: map['reason'] as String?,
      callbackTime: map['callback_time'] as String?,
      callbackAt: map['callback_at'] != null
          ? DateTime.tryParse(map['callback_at'] as String)?.toLocal()
          : null,
      urgency: (map['urgency'] as String?) ?? 'normal',
      summary: map['summary'] as String?,
      transcript: turns,
      recordingAvailable: (map['recording_available'] as bool?) ?? true,
      urgentAlertedAt: map['urgent_alerted_at'] != null
          ? DateTime.tryParse(map['urgent_alerted_at'] as String)?.toLocal()
          : null,
      isRead: (map['is_read'] as bool?) ?? false,
      isCalledBack: (map['is_called_back'] as bool?) ?? false,
      source: (map['source'] as String?) ?? 'webhook',
    );
  }
}
