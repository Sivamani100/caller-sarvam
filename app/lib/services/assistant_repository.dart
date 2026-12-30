import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/phone_utils.dart';
import '../models/assistant_config.dart';
import '../models/known_caller.dart';
import '../models/number_config.dart';
import '../models/setup_status.dart';
import '../models/user_profile.dart';

class AssistantRepository {
  AssistantRepository(this._client);

  final SupabaseClient _client;

  String get _userId {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) throw StateError('Not signed in');
    return uid;
  }

  Future<UserProfile?> fetchProfile() async {
    final data = await _client
        .from('profiles')
        .select()
        .eq('id', _userId)
        .maybeSingle();
    if (data == null) return null;
    return UserProfile.fromMap(data);
  }

  Future<AssistantConfig?> fetchAssistant() async {
    final data = await _client
        .from('assistants')
        .select()
        .eq('user_id', _userId)
        .maybeSingle();
    if (data == null) return null;
    return AssistantConfig.fromMap(data);
  }

  Stream<AssistantConfig?> watchAssistant() {
    return _client
        .from('assistants')
        .stream(primaryKey: ['id'])
        .eq('user_id', _userId)
        .map((rows) {
          if (rows.isEmpty) return null;
          return AssistantConfig.fromMap(rows.first);
        });
  }

  Future<NumberConfig?> fetchNumberConfig() async {
    final data = await _client
        .from('numbers')
        .select()
        .eq('user_id', _userId)
        .maybeSingle();
    if (data == null) return null;
    return NumberConfig.fromMap(data);
  }

  Future<NumberConfig?> ensureDefaultSetup() async {
    final res = await _client.functions.invoke(
      'setup-assistant',
      body: {'action': 'ensure_default'},
    );
    final map = res.data as Map<String, dynamic>?;
    if (res.status >= 400 || map == null || map['number'] == null) {
      return null;
    }
    return NumberConfig.fromMap(Map<String, dynamic>.from(map['number'] as Map));
  }

  Future<SetupDiagnostics> checkSetupStatus() async {
    final res = await _client.functions.invoke(
      'setup-assistant',
      body: {'action': 'check_status'},
    );
    final map = res.data as Map<String, dynamic>?;
    if (res.status >= 400 || map == null) {
      throw Exception(map?['error'] ?? 'Failed to check Sarvam line status');
    }

    return SetupDiagnostics(
      number: map['number'] is Map
          ? NumberConfig.fromMap(Map<String, dynamic>.from(map['number'] as Map))
          : null,
      sarvam: SarvamLineStatus.fromMap(
        map['sarvam'] is Map
            ? Map<String, dynamic>.from(map['sarvam'] as Map)
            : const {},
      ),
      latestAudit: map['latest_audit'] is Map
          ? LatestAuditEvent.fromMap(
              Map<String, dynamic>.from(map['latest_audit'] as Map),
            )
          : null,
    );
  }

  Future<SarvamLineStatus> activateSarvamDeployment({
    required String connectionId,
    required int appVersion,
    String? aiNumber,
  }) async {
    final body = <String, dynamic>{
      'action': 'activate_deployment',
      'sarvam_connection_id': connectionId.trim(),
      'sarvam_app_version': appVersion,
    };
    if (aiNumber != null && aiNumber.trim().isNotEmpty) {
      body['ai_number'] = aiNumber.trim();
    }

    final res = await _client.functions.invoke('setup-assistant', body: body);
    final map = res.data as Map<String, dynamic>?;
    if (res.status >= 400 || map == null) {
      throw Exception(map?['error'] ?? 'Failed to activate deployment on Sarvam');
    }

    return SarvamLineStatus.fromMap(
      map['sarvam'] is Map
          ? Map<String, dynamic>.from(map['sarvam'] as Map)
          : const {},
    );
  }

  Stream<NumberConfig?> watchNumberConfig() {
    return _client
        .from('numbers')
        .stream(primaryKey: ['id'])
        .eq('user_id', _userId)
        .map((rows) {
          if (rows.isEmpty) return null;
          return NumberConfig.fromMap(rows.first);
        });
  }

  Future<void> updateStatus({
    required String statusNote,
    DateTime? expiresAt,
  }) async {
    await _client
        .from('assistants')
        .update({
          'status_note': statusNote.trim(),
          'status_expires_at': expiresAt?.toUtc().toIso8601String(),
        })
        .eq('user_id', _userId);
  }

  Future<void> updateAssistantSettings({
    required String ownerDisplayName,
    required String greetingTemplate,
    required String allowedInfo,
    required String preferredLanguage,
    required String summaryLanguage,
    required bool isActive,
  }) async {
    await _client
        .from('assistants')
        .update({
          'owner_display_name': ownerDisplayName.trim(),
          'greeting_template': greetingTemplate.trim(),
          'allowed_info': allowedInfo.trim(),
          'preferred_language': preferredLanguage,
          'summary_language': summaryLanguage,
          'is_active': isActive,
        })
        .eq('user_id', _userId);
  }

  Future<NumberConfig> configureSetup({
    required String aiNumber,
    String? ownNumber,
    required String carrier,
    String? sarvamAppId,
    String? sarvamConnectionId,
    int? sarvamAppVersion,
  }) async {
    final trimmedAppId = sarvamAppId?.trim();
    final trimmedConn = sarvamConnectionId?.trim();
    final body = <String, dynamic>{
      'action': 'configure',
      'ai_number': aiNumber.trim(),
      'own_number': ownNumber?.trim(),
      'carrier': carrier,
    };
    if (trimmedAppId != null && trimmedAppId.isNotEmpty) {
      body['sarvam_app_id'] = trimmedAppId;
    }
    if (trimmedConn != null && trimmedConn.isNotEmpty) {
      body['sarvam_connection_id'] = trimmedConn;
    }
    if (sarvamAppVersion != null && sarvamAppVersion > 0) {
      body['sarvam_app_version'] = sarvamAppVersion;
    }

    final res = await _client.functions.invoke('setup-assistant', body: body);

    final map = res.data as Map<String, dynamic>?;
    if (res.status >= 400 || map == null || map['number'] == null) {
      throw Exception(map?['error'] ?? 'Failed to save setup');
    }
    return NumberConfig.fromMap(Map<String, dynamic>.from(map['number'] as Map));
  }

  Future<SetupDiagnostics> startForwardingTest({
    String? aiNumber,
    String? ownNumber,
    String? carrier,
  }) async {
    final body = <String, dynamic>{'action': 'start_test'};
    if (aiNumber != null && aiNumber.trim().isNotEmpty) {
      body['ai_number'] = aiNumber.trim();
    }
    final trimmedOwn = ownNumber?.trim();
    if (trimmedOwn != null && trimmedOwn.isNotEmpty) {
      body['own_number'] = trimmedOwn;
    }
    if (carrier != null) {
      body['carrier'] = carrier;
    }

    final res = await _client.functions.invoke('setup-assistant', body: body);
    final map = res.data as Map<String, dynamic>?;
    if (res.status >= 400 || map == null || map['number'] == null) {
      throw Exception(map?['error'] ?? 'Failed to start test');
    }
    return SetupDiagnostics(
      number: NumberConfig.fromMap(Map<String, dynamic>.from(map['number'] as Map)),
      sarvam: SarvamLineStatus.fromMap(
        map['sarvam'] is Map
            ? Map<String, dynamic>.from(map['sarvam'] as Map)
            : const {},
      ),
    );
  }

  Future<List<KnownCaller>> fetchKnownCallers() async {
    final rows = await _client
        .from('known_callers')
        .select()
        .eq('user_id', _userId)
        .order('name', ascending: true);
    return rows.map((e) => KnownCaller.fromMap(e)).toList();
  }

  Future<void> upsertKnownCaller({
    required String phoneNumber,
    required String name,
    String? notes,
  }) async {
    final normalized = PhoneUtils.normalizeIndianPhone(phoneNumber);
    if (normalized == null) {
      throw ArgumentError('Enter a valid phone number (e.g. 9876543210)');
    }
    await _client.from('known_callers').upsert(
      {
        'user_id': _userId,
        'phone_number': normalized,
        'name': name.trim(),
        'notes': notes?.trim().isEmpty == true ? null : notes?.trim(),
      },
      onConflict: 'user_id,phone_number',
    );
  }

  Future<void> deleteKnownCaller(String id) async {
    await _client
        .from('known_callers')
        .delete()
        .eq('id', id)
        .eq('user_id', _userId);
  }
}
