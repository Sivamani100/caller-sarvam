import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/app_config.dart';
import '../models/call_record.dart';

class CallRepository {
  CallRepository(this._client);

  final SupabaseClient _client;

  String get _userId {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) throw StateError('Not signed in');
    return uid;
  }

  Future<List<CallRecord>> fetchCalls({
    int limit = 40,
    DateTime? beforeStartTime,
  }) async {
    var query = _client.from('calls').select().eq('user_id', _userId);
    if (beforeStartTime != null) {
      query = query.lt('start_time', beforeStartTime.toUtc().toIso8601String());
    }
    final rows = await query
        .order('start_time', ascending: false)
        .order('id', ascending: false)
        .limit(limit);

    return rows.map((e) => CallRecord.fromMap(e)).toList();
  }

  Future<CallRecord?> fetchByInteractionId(String interactionId) async {
    final data = await _client
        .from('calls')
        .select()
        .eq('user_id', _userId)
        .eq('interaction_id', interactionId)
        .maybeSingle();
    if (data == null) return null;
    return CallRecord.fromMap(data);
  }

  Future<CallRecord?> fetchById(String callId) async {
    final data = await _client
        .from('calls')
        .select()
        .eq('user_id', _userId)
        .eq('id', callId)
        .maybeSingle();
    if (data == null) return null;
    return CallRecord.fromMap(data);
  }

  Stream<List<CallRecord>> watchRecentCalls({int limit = 50}) {
    return _client
        .from('calls')
        .stream(primaryKey: ['id'])
        .eq('user_id', _userId)
        .order('start_time', ascending: false)
        .limit(limit)
        .map((rows) => rows.map((e) => CallRecord.fromMap(e)).toList());
  }

  Stream<CallRecord?> watchCall(String callId) {
    return _client
        .from('calls')
        .stream(primaryKey: ['id'])
        .eq('id', callId)
        .map((rows) => rows.isEmpty ? null : CallRecord.fromMap(rows.first));
  }

  Future<void> markRead(String callId) async {
    await _client
        .from('calls')
        .update({'is_read': true})
        .eq('id', callId)
        .eq('user_id', _userId);
  }

  Future<void> markAllRead() async {
    await _client
        .from('calls')
        .update({'is_read': true})
        .eq('user_id', _userId)
        .eq('is_read', false);
  }

  Future<void> markCalledBack(String callId, {bool calledBack = true}) async {
    await _client
        .from('calls')
        .update({'is_called_back': calledBack, 'is_read': true})
        .eq('id', callId)
        .eq('user_id', _userId);
  }

  Future<int> clearAudioCache() async {
    final tempDir = await getTemporaryDirectory();
    var removed = 0;
    await for (final entity in tempDir.list()) {
      if (entity is File && entity.path.contains('call_recording_')) {
        await entity.delete();
        removed++;
      }
    }
    return removed;
  }

  Future<int> syncMissedCalls() async {
    final res = await _client.functions.invoke('sync-calls', body: {});
    if (res.status >= 400) {
      throw Exception(res.data?['error'] ?? 'Failed to sync calls');
    }
    return (res.data?['inserted'] as num?)?.toInt() ?? 0;
  }

  Future<File> downloadRecordingToCache(String callId) async {
    final tempDir = await getTemporaryDirectory();
    final file = File('${tempDir.path}/call_recording_$callId.wav');
    if (await file.exists() && await file.length() > 100) {
      return file;
    }

    final accessToken = _client.auth.currentSession?.accessToken;
    if (accessToken == null) {
      throw StateError('Missing session token');
    }

    final uri = Uri.parse(
      '${AppConfig.supabaseUrl}/functions/v1/recording?call_id=${Uri.encodeQueryComponent(callId)}',
    );
    final res = await http.get(
      uri,
      headers: {
        'Authorization': 'Bearer $accessToken',
        'apikey': AppConfig.supabasePublishableKey,
      },
    );

    if (res.statusCode == 410) {
      throw Exception(
        'Recording expired or no longer available from Sarvam.',
      );
    }
    if (res.statusCode >= 400) {
      throw Exception('Failed to load audio (HTTP ${res.statusCode})');
    }

    await file.writeAsBytes(res.bodyBytes, flush: true);
    return file;
  }

  Future<String?> deleteCall(String callId) async {
    final res = await _client.functions.invoke(
      'delete-call',
      body: {'call_id': callId},
    );
    if (res.status >= 400) {
      throw Exception(res.data?['error'] ?? 'Failed to delete call');
    }

    try {
      final tempDir = await getTemporaryDirectory();
      final cachedFile = File('${tempDir.path}/call_recording_$callId.wav');
      if (await cachedFile.exists()) {
        await cachedFile.delete();
      }
    } catch (_) {}

    return res.data?['retention_notice'] as String?;
  }
}
