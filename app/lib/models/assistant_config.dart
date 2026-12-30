class AssistantConfig {
  const AssistantConfig({
    required this.id,
    required this.userId,
    required this.sarvamAppId,
    required this.sarvamAppVersion,
    this.sarvamDeploymentId,
    this.sarvamConnectionId,
    required this.ownerDisplayName,
    required this.greetingTemplate,
    required this.statusNote,
    this.statusExpiresAt,
    required this.allowedInfo,
    required this.preferredLanguage,
    required this.summaryLanguage,
    required this.isActive,
  });

  final String id;
  final String userId;
  final String sarvamAppId;
  final int sarvamAppVersion;
  final String? sarvamDeploymentId;
  final String? sarvamConnectionId;
  final String ownerDisplayName;
  final String greetingTemplate;
  final String statusNote;
  final DateTime? statusExpiresAt;
  final String allowedInfo;
  final String preferredLanguage;
  final String summaryLanguage;
  final bool isActive;

  bool get hasActiveStatus {
    if (statusNote.trim().isEmpty) return false;
    if (statusExpiresAt == null) return true;
    return statusExpiresAt!.isAfter(DateTime.now());
  }

  String get effectiveStatusNote => hasActiveStatus ? statusNote.trim() : '';

  factory AssistantConfig.fromMap(Map<String, dynamic> map) {
    return AssistantConfig(
      id: map['id'] as String,
      userId: map['user_id'] as String,
      sarvamAppId: (map['sarvam_app_id'] as String?) ?? '',
      sarvamAppVersion: (map['sarvam_app_version'] as num?)?.toInt() ?? 1,
      sarvamDeploymentId: map['sarvam_deployment_id'] as String?,
      sarvamConnectionId: map['sarvam_connection_id'] as String?,
      ownerDisplayName: (map['owner_display_name'] as String?) ?? '',
      greetingTemplate: (map['greeting_template'] as String?) ??
          'నమస్కారం! నేను {owner_name} గారి AI అసిస్టెంట్‌ని. ఈ కాల్ రికార్డ్ అవుతుంది. చెప్పండి, ఏ విషయం?',
      statusNote: (map['status_note'] as String?) ?? '',
      statusExpiresAt: map['status_expires_at'] != null
          ? DateTime.tryParse(map['status_expires_at'] as String)
          : null,
      allowedInfo: (map['allowed_info'] as String?) ?? '',
      preferredLanguage: (map['preferred_language'] as String?) ?? 'te-IN',
      summaryLanguage: (map['summary_language'] as String?) ?? 'en',
      isActive: (map['is_active'] as bool?) ?? true,
    );
  }
}
