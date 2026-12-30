import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/phone_utils.dart';
import '../models/outbound_call.dart';

class OutboundStartResult {
  const OutboundStartResult({
    required this.started,
    required this.failed,
    this.errorMessage,
    this.errorCode,
  });

  final int started;
  final int failed;
  final String? errorMessage;
  final String? errorCode;
}

class OutboundRepository {
  OutboundRepository(this._client);

  final SupabaseClient _client;

  String get _userId {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) throw StateError('Not signed in');
    return uid;
  }

  Stream<List<OutboundCallRecord>> watchQueue() {
    return _client
        .from('outbound_calls')
        .stream(primaryKey: ['id'])
        .eq('user_id', _userId)
        .order('created_at', ascending: false)
        .limit(100)
        .map(
          (rows) => rows.map((e) => OutboundCallRecord.fromMap(e)).toList(),
        );
  }

  Future<List<OutboundCallRecord>> fetchQueue() async {
    final rows = await _client
        .from('outbound_calls')
        .select()
        .eq('user_id', _userId)
        .order('created_at', ascending: false)
        .limit(100);
    return rows.map((e) => OutboundCallRecord.fromMap(e)).toList();
  }

  /// Splits raw single or multi-number input (comma / newline / semicolon)
  /// and inserts valid normalized Indian phone targets into the user's queue.
  Future<int> addNumbers({
    required String rawNumbers,
    String? contactName,
    String? purpose,
  }) async {
    final parts = rawNumbers
        .split(RegExp(r'[\n,;]+'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty);

    final normalizedSet = <String>{};
    for (final raw in parts) {
      final norm = PhoneUtils.normalizeIndianPhone(raw);
      if (norm != null) {
        normalizedSet.add(norm);
      }
    }

    if (normalizedSet.isEmpty) {
      throw ArgumentError(
        'Enter at least one valid 10-digit Indian phone number.',
      );
    }

    final cleanName = contactName?.trim();
    final cleanPurpose = purpose?.trim() ?? '';
    final inserts = normalizedSet
        .map(
          (phone) => {
            'user_id': _userId,
            'phone_number': phone,
            'contact_name':
                normalizedSet.length == 1 && cleanName != null && cleanName.isNotEmpty
                    ? cleanName
                    : null,
            'purpose': cleanPurpose,
            'status': 'queued',
          },
        )
        .toList(growable: false);

    await _client.from('outbound_calls').insert(inserts);
    return inserts.length;
  }

  Future<void> removeItem(String id) async {
    await _client
        .from('outbound_calls')
        .delete()
        .eq('id', id)
        .eq('user_id', _userId);
  }

  Future<void> clearFinished() async {
    await _client
        .from('outbound_calls')
        .delete()
        .eq('user_id', _userId)
        .inFilter('status', ['completed', 'failed', 'cancelled']);
  }

  Future<OutboundStartResult> startCalling({List<String>? queueIds}) async {
    final body = <String, dynamic>{'action': 'start_calling'};
    if (queueIds != null && queueIds.isNotEmpty) {
      body['queue_ids'] = queueIds;
    }

    final res = await _client.functions.invoke('outbound-call', body: body);
    final map = res.data is Map ? Map<String, dynamic>.from(res.data as Map) : null;
    if (res.status >= 400) {
      return OutboundStartResult(
        started: 0,
        failed: 0,
        errorMessage:
            (map?['error'] as String?) ?? 'Failed to start outbound calls',
        errorCode: map?['code'] as String?,
      );
    }

    return OutboundStartResult(
      started: (map?['started'] as num?)?.toInt() ?? 0,
      failed: (map?['failed'] as num?)?.toInt() ?? 0,
    );
  }

  Future<int> refreshStatuses() async {
    final res = await _client.functions.invoke(
      'outbound-call',
      body: {'action': 'refresh_status'},
    );
    final map = res.data is Map ? Map<String, dynamic>.from(res.data as Map) : null;
    if (res.status >= 400) {
      throw Exception(map?['error'] ?? 'Failed to refresh outbound calls');
    }
    return (map?['updated'] as num?)?.toInt() ?? 0;
  }
}
