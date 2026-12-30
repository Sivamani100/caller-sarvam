class OutboundCallRecord {
  const OutboundCallRecord({
    required this.id,
    required this.userId,
    required this.phoneNumber,
    this.contactName,
    required this.purpose,
    required this.status,
    this.sarvamAttemptId,
    this.sarvamInteractionId,
    this.failureReason,
    this.errorMessage,
    this.durationSeconds,
    this.startedAt,
    this.endedAt,
    required this.createdAt,
  });

  final String id;
  final String userId;
  final String phoneNumber;
  final String? contactName;
  final String purpose;
  final String status;
  final String? sarvamAttemptId;
  final String? sarvamInteractionId;
  final String? failureReason;
  final String? errorMessage;
  final double? durationSeconds;
  final DateTime? startedAt;
  final DateTime? endedAt;
  final DateTime createdAt;

  bool get isQueued => status == 'queued';
  bool get isDialing => status == 'dialing';
  bool get isCompleted => status == 'completed';
  bool get isFailed => status == 'failed';

  factory OutboundCallRecord.fromMap(Map<String, dynamic> map) {
    return OutboundCallRecord(
      id: map['id'] as String,
      userId: map['user_id'] as String,
      phoneNumber: map['phone_number'] as String,
      contactName: map['contact_name'] as String?,
      purpose: (map['purpose'] as String?) ?? '',
      status: (map['status'] as String?) ?? 'queued',
      sarvamAttemptId: map['sarvam_attempt_id'] as String?,
      sarvamInteractionId: map['sarvam_interaction_id'] as String?,
      failureReason: map['failure_reason'] as String?,
      errorMessage: map['error_message'] as String?,
      durationSeconds: (map['duration_seconds'] as num?)?.toDouble(),
      startedAt: map['started_at'] != null
          ? DateTime.tryParse(map['started_at'] as String)
          : null,
      endedAt: map['ended_at'] != null
          ? DateTime.tryParse(map['ended_at'] as String)
          : null,
      createdAt: map['created_at'] != null
          ? DateTime.parse(map['created_at'] as String)
          : DateTime.now(),
    );
  }
}
