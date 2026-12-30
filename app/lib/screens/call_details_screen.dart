import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:just_audio/just_audio.dart';

import '../core/phone_utils.dart';
import '../core/theme.dart';
import '../models/call_record.dart';
import '../services/assistant_repository.dart';
import '../services/call_repository.dart';

class CallDetailsScreen extends StatefulWidget {
  const CallDetailsScreen({
    super.key,
    required this.call,
    required this.callRepo,
    required this.assistantRepo,
  });

  final CallRecord call;
  final CallRepository callRepo;
  final AssistantRepository assistantRepo;

  @override
  State<CallDetailsScreen> createState() => _CallDetailsScreenState();
}

class _CallDetailsScreenState extends State<CallDetailsScreen> {
  late CallRecord _call;
  final AudioPlayer _player = AudioPlayer();
  StreamSubscription<CallRecord?>? _callSub;
  bool _loadingAudio = false;
  bool _audioLoaded = false;
  String? _audioError;
  double _speed = 1.0;

  @override
  void initState() {
    super.initState();
    _call = widget.call;
    if (!_call.isRead) {
      widget.callRepo.markRead(_call.id).catchError((_) {});
    }
    _callSub = widget.callRepo.watchCall(_call.id).listen((updated) {
      if (updated != null && mounted) {
        setState(() => _call = updated);
      }
    });
    _refreshLatest();
  }

  Future<void> _refreshLatest() async {
    try {
      final latest = await widget.callRepo.fetchById(_call.id);
      if (latest != null && mounted) {
        setState(() => _call = latest);
      }
    } catch (_) {}
  }

  Future<void> _loadAndPlayAudio() async {
    if (_audioLoaded) {
      if (_player.playing) {
        await _player.pause();
      } else {
        await _player.play();
      }
      return;
    }

    setState(() {
      _loadingAudio = true;
      _audioError = null;
    });

    try {
      final file = await widget.callRepo.downloadRecordingToCache(_call.id);
      await _player.setFilePath(file.path);
      await _player.setSpeed(_speed);
      _audioLoaded = true;
      await _player.play();
    } catch (e) {
      if (mounted) {
        setState(() {
          _audioError = e.toString().replaceFirst('Exception: ', '');
        });
      }
    } finally {
      if (mounted) {
        setState(() => _loadingAudio = false);
      }
    }
  }

  Future<void> _callBack() async {
    if (_call.callerNumber == null) return;
    final launched = await PhoneUtils.dialNumber(_call.callerNumber!);
    if (launched) {
      await widget.callRepo.markCalledBack(_call.id);
      await _refreshLatest();
    }
  }

  Future<void> _saveCaller() async {
    if (_call.callerNumber == null) return;
    final ctrl = TextEditingController(text: _call.callerName ?? '');
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Save Known Caller'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(PhoneUtils.formatDisplay(_call.callerNumber)),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              decoration: const InputDecoration(
                labelText: 'Polite name spoken by AI',
                hintText: 'e.g. Ramesh Courier',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );

    if (saved == true && ctrl.text.trim().isNotEmpty) {
      try {
        await widget.assistantRepo.upsertKnownCaller(
          phoneNumber: _call.callerNumber!,
          name: ctrl.text.trim(),
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Saved caller for future greetings.')),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Failed to save caller: $e')),
          );
        }
      }
    }
    ctrl.dispose();
  }

  Future<void> _deleteCall() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Call Record?'),
        content: const Text(
          'This permanently removes the summary, transcript, and cached recording from your app database.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppTheme.urgentRed),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    try {
      final notice = await widget.callRepo.deleteCall(_call.id);
      if (mounted) {
        Navigator.pop(context);
        if (notice != null) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(notice)),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Delete failed: $e')),
        );
      }
    }
  }

  @override
  void dispose() {
    _callSub?.cancel();
    _player.dispose();
    super.dispose();
  }

  String _fmtDuration(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_call.displayTitle),
        actions: [
          IconButton(
            tooltip: 'Delete call',
            onPressed: _deleteCall,
            icon: const Icon(Icons.delete_outline_rounded),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Summary Card
          Card(
            color: _call.isUrgent ? AppTheme.urgentBg : Colors.white,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          PhoneUtils.formatDisplay(_call.callerNumber),
                          style: TextStyle(
                            color: Colors.grey.shade700,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Chip(
                        label: Text(_call.urgency.toUpperCase()),
                        visualDensity: VisualDensity.compact,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _call.displaySubtitle,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 12,
                    runSpacing: 6,
                    children: [
                      _MetaText(
                        icon: Icons.access_time_rounded,
                        label: DateFormat('dd MMM, h:mm a').format(_call.startTime),
                      ),
                      _MetaText(
                        icon: Icons.timer_outlined,
                        label:
                            '${_call.durationSeconds.round()}s (${_call.billedMinutes} billed min)',
                      ),
                      if (_call.callbackTime != null &&
                          _call.callbackTime!.isNotEmpty)
                        _MetaText(
                          icon: Icons.event_available_rounded,
                          label: 'Callback: ${_call.callbackTime}',
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 12),

          // Actions Row
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: _call.callerNumber == null ? null : _callBack,
                  icon: const Icon(Icons.call_rounded),
                  label: Text(_call.isCalledBack ? 'Call Again' : 'Call Back'),
                ),
              ),
              const SizedBox(width: 10),
              OutlinedButton.icon(
                onPressed: _call.callerNumber == null ? null : _saveCaller,
                icon: const Icon(Icons.person_add_alt_1_rounded),
                label: const Text('Save'),
              ),
            ],
          ),

          const SizedBox(height: 16),

          // Audio Recording Card
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.graphic_eq_rounded, size: 20),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'Call Recording',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      SegmentedButton<double>(
                        style: const ButtonStyle(
                          visualDensity: VisualDensity.compact,
                        ),
                        segments: const [
                          ButtonSegment(value: 1.0, label: Text('1x')),
                          ButtonSegment(value: 1.25, label: Text('1.25x')),
                          ButtonSegment(value: 1.5, label: Text('1.5x')),
                        ],
                        selected: {_speed},
                        onSelectionChanged: (s) async {
                          final next = s.first;
                          setState(() => _speed = next);
                          await _player.setSpeed(next);
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (!_call.recordingAvailable)
                    Text(
                      'Recording unavailable for this call.',
                      style: TextStyle(color: Colors.grey.shade600),
                    )
                  else ...[
                    if (_audioError != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          _audioError!,
                          style: TextStyle(color: Colors.red.shade700),
                        ),
                      ),
                    StreamBuilder<PlayerState>(
                      stream: _player.playerStateStream,
                      builder: (context, stateSnap) {
                        final playing = stateSnap.data?.playing ?? false;
                        return Row(
                          children: [
                            IconButton.filled(
                              onPressed: _loadingAudio ? null : _loadAndPlayAudio,
                              icon: _loadingAudio
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : Icon(
                                      playing
                                          ? Icons.pause_rounded
                                          : Icons.play_arrow_rounded,
                                    ),
                            ),
                            Expanded(
                              child: StreamBuilder<Duration>(
                                stream: _player.positionStream,
                                builder: (context, posSnap) {
                                  final pos = posSnap.data ?? Duration.zero;
                                  final dur = _player.duration ?? Duration.zero;
                                  final maxMs = dur.inMilliseconds > 0
                                      ? dur.inMilliseconds.toDouble()
                                      : 1.0;
                                  final valMs = pos.inMilliseconds
                                      .clamp(0, maxMs.toInt())
                                      .toDouble();
                                  return Column(
                                    children: [
                                      Slider(
                                        value: valMs,
                                        max: maxMs,
                                        onChanged: _audioLoaded
                                            ? (v) => _player.seek(
                                                  Duration(
                                                    milliseconds: v.round(),
                                                  ),
                                                )
                                            : null,
                                      ),
                                      Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                        ),
                                        child: Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.spaceBetween,
                                          children: [
                                            Text(
                                              _fmtDuration(pos),
                                              style: const TextStyle(fontSize: 12),
                                            ),
                                            Text(
                                              _fmtDuration(dur),
                                              style: const TextStyle(fontSize: 12),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  );
                                },
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ],
                ],
              ),
            ),
          ),

          const SizedBox(height: 16),

          // Transcript Card
          Text(
            'Transcript',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
          ),
          const SizedBox(height: 8),
          if (_call.transcript.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  _call.isInProgress
                      ? 'Call is still in progress. Full transcript will appear as soon as the call finishes.'
                      : 'No transcript turns recorded for this call.',
                  style: TextStyle(color: Colors.grey.shade600),
                ),
              ),
            )
          else
            for (final turn in _call.transcript)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Align(
                  alignment: turn.isAgent
                      ? Alignment.centerRight
                      : Alignment.centerLeft,
                  child: Container(
                    constraints: BoxConstraints(
                      maxWidth: MediaQuery.of(context).size.width * 0.82,
                    ),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: turn.isAgent
                          ? Theme.of(context).colorScheme.primaryContainer
                          : Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: turn.isAgent
                          ? null
                          : Border.all(color: Colors.grey.shade200),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          turn.isAgent ? 'AI Assistant' : 'Caller',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: Colors.grey.shade700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(turn.text, style: const TextStyle(height: 1.35)),
                        if (turn.enText != null &&
                            turn.enText!.isNotEmpty &&
                            turn.enText != turn.text) ...[
                          const SizedBox(height: 6),
                          Text(
                            turn.enText!,
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.grey.shade700,
                              fontStyle: FontStyle.italic,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
        ],
      ),
    );
  }
}

class _MetaText extends StatelessWidget {
  const _MetaText({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: Colors.grey.shade600),
        const SizedBox(width: 4),
        Text(
          label,
          style: TextStyle(fontSize: 13, color: Colors.grey.shade700),
        ),
      ],
    );
  }
}
