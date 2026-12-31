import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/app_config.dart';
import '../models/call_record.dart';
import 'callback_alarm_service.dart';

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
    if (calledBack) {
      await CallbackAlarmService.instance.cancelAlarm(callId);
    }
  }

  Future<void> updateCallbackSchedule({
    required String callId,
    required DateTime? callbackAt,
    required String? callbackTime,
  }) async {
    await _client
        .from('calls')
        .update({
          'callback_at': callbackAt?.toUtc().toIso8601String(),
          'callback_time': callbackTime,
        })
        .eq('id', callId)
        .eq('user_id', _userId);
    if (callbackAt == null) {
      await CallbackAlarmService.instance.cancelAlarm(callId);
    }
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

  bool _isValidAudioBytes(List<int> bytes) {
    if (bytes.length <= 44) return false;
    // Standard WAV starts with 'RIFF', MP3 starts with 'ID3' or 0xFF 0xFB
    final isRiff =
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46;
    final isJsonOrHtml = bytes[0] == 0x7B || bytes[0] == 0x3C; // '{' or '<'
    return isRiff || !isJsonOrHtml;
  }

  Future<File> downloadRecordingToCache(String callId) async {
    final tempDir = await getTemporaryDirectory();
    final file = File('${tempDir.path}/call_recording_$callId.wav');
    if (await file.exists()) {
      final bytes = await file.readAsBytes();
      if (_isValidAudioBytes(bytes)) {
        return file;
      }
      await file.delete();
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

    if (res.statusCode == 409 || res.statusCode == 202) {
      throw Exception(
        'Recording is still preparing on Sarvam — tap Play again in a few seconds.',
      );
    }
    if (res.statusCode == 410) {
      throw Exception(
        'Recording expired or no longer available from Sarvam.',
      );
    }
    if (res.statusCode >= 400) {
      throw Exception('Failed to load audio (HTTP ${res.statusCode})');
    }

    final ct = (res.headers['content-type'] ?? '').toLowerCase();
    if (ct.contains('application/json') || !_isValidAudioBytes(res.bodyBytes)) {
      throw Exception('Recording file is still syncing — please tap Play again.');
    }

    await file.writeAsBytes(res.bodyBytes, flush: true);
    return file;
  }

  Future<void> clearSingleCachedRecording(String callId) async {
    try {
      await CallbackAlarmService.instance.cancelAlarm(callId);
      final tempDir = await getTemporaryDirectory();
      final cachedFile = File('${tempDir.path}/call_recording_$callId.wav');
      if (await cachedFile.exists()) {
        await cachedFile.delete();
      }
    } catch (_) {}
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
      await CallbackAlarmService.instance.cancelAlarm(callId);
      final tempDir = await getTemporaryDirectory();
      final cachedFile = File('${tempDir.path}/call_recording_$callId.wav');
      if (await cachedFile.exists()) {
        await cachedFile.delete();
      }
    } catch (_) {}

    return res.data?['retention_notice'] as String?;
  }
}
