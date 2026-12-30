import 'number_config.dart';

class SarvamLineStatus {
  const SarvamLineStatus({
    required this.ready,
    required this.deploymentFound,
    this.deploymentId,
    required this.deploymentStatus,
    required this.appId,
    required this.appVersion,
    this.connectionId,
    this.assignedNumbers = const [],
    this.error,
  });

  final bool ready;
  final bool deploymentFound;
  final String? deploymentId;
  final String deploymentStatus;
  final String appId;
  final int appVersion;
  final String? connectionId;
  final List<String> assignedNumbers;
  final String? error;

  factory SarvamLineStatus.fromMap(Map<String, dynamic> map) {
    final numsRaw = map['assigned_numbers'];
    final nums = numsRaw is List
        ? numsRaw.map((e) => e.toString()).toList(growable: false)
        : const <String>[];
    return SarvamLineStatus(
      ready: (map['ready'] as bool?) ?? false,
      deploymentFound: (map['deployment_found'] as bool?) ?? false,
      deploymentId: map['deployment_id'] as String?,
      deploymentStatus: (map['deployment_status'] as String?) ?? 'missing',
      appId: (map['app_id'] as String?) ?? '',
      appVersion: (map['app_version'] as num?)?.toInt() ?? 2,
      connectionId: map['connection_id'] as String?,
      assignedNumbers: nums,
      error: map['error'] as String?,
    );
  }
}

class LatestAuditEvent {
  const LatestAuditEvent({
    required this.endpoint,
    required this.status,
    this.createdAt,
  });

  final String endpoint;
  final String status;
  final DateTime? createdAt;

  factory LatestAuditEvent.fromMap(Map<String, dynamic> map) {
    return LatestAuditEvent(
      endpoint: (map['endpoint'] as String?) ?? '',
      status: (map['status'] as String?) ?? '',
      createdAt: map['created_at'] != null
          ? DateTime.tryParse(map['created_at'] as String)
          : null,
    );
  }
}

class SetupDiagnostics {
  const SetupDiagnostics({
    this.number,
    required this.sarvam,
    this.latestAudit,
  });

  final NumberConfig? number;
  final SarvamLineStatus sarvam;
  final LatestAuditEvent? latestAudit;
}
