class NumberConfig {
  const NumberConfig({
    required this.id,
    required this.userId,
    required this.aiNumber,
    this.ownNumber,
    this.carrier,
    required this.status,
    this.setupTestRequestedAt,
    this.forwardingVerifiedAt,
    this.lastTestCallerNumber,
    this.renewalDueAt,
  });

  final String id;
  final String userId;
  final String aiNumber;
  final String? ownNumber;
  final String? carrier;
  final String status;
  final DateTime? setupTestRequestedAt;
  final DateTime? forwardingVerifiedAt;
  final String? lastTestCallerNumber;
  final DateTime? renewalDueAt;

  bool get isVerified => forwardingVerifiedAt != null && status == 'active';

  factory NumberConfig.fromMap(Map<String, dynamic> map) {
    return NumberConfig(
      id: map['id'] as String,
      userId: map['user_id'] as String,
      aiNumber: map['ai_number'] as String,
      ownNumber: map['own_number'] as String?,
      carrier: map['carrier'] as String?,
      status: (map['status'] as String?) ?? 'pending_verification',
      setupTestRequestedAt: map['setup_test_requested_at'] != null
          ? DateTime.tryParse(map['setup_test_requested_at'] as String)
          : null,
      forwardingVerifiedAt: map['forwarding_verified_at'] != null
          ? DateTime.tryParse(map['forwarding_verified_at'] as String)
          : null,
      lastTestCallerNumber: map['last_test_caller_number'] as String?,
      renewalDueAt: map['renewal_due_at'] != null
          ? DateTime.tryParse(map['renewal_due_at'] as String)
          : null,
    );
  }
}
