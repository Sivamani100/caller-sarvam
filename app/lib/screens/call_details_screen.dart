import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:just_audio/just_audio.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../core/phone_utils.dart';
import '../core/theme.dart';
import '../models/call_record.dart';
import '../services/assistant_repository.dart';
import '../services/call_repository.dart';
import '../services/callback_alarm_service.dart';
import '../widgets/ui_kit.dart';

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
      await widget.callRepo.clearSingleCachedRecording(_call.id);
      _audioLoaded = false;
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

  Future<void> _pickMeetingAlarm() async {
    final now = DateTime.now();
    final initial = _call.effectiveMeetingTime ?? now.add(const Duration(minutes: 30));
    final firstDate = DateTime(now.year, now.month, now.day);
    final initialDate = initial.isBefore(firstDate) ? firstDate : initial;

    final pickedDate = await showDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: firstDate,
      lastDate: now.add(const Duration(days: 90)),
    );
    if (pickedDate == null || !mounted) return;

    final pickedTime = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
    );
    if (pickedTime == null || !mounted) return;

    final meetingTime = DateTime(
      pickedDate.year,
      pickedDate.month,
      pickedDate.day,
      pickedTime.hour,
      pickedTime.minute,
    );
    if (!meetingTime.isAfter(now)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Pick a future meeting time.')),
        );
      }
      return;
    }

    final formattedLabel = DateFormat('dd MMM, h:mm a').format(meetingTime);
    try {
      await widget.callRepo.updateCallbackSchedule(
        callId: _call.id,
        callbackAt: meetingTime,
        callbackTime: formattedLabel,
      );
      final alarmAt = await CallbackAlarmService.instance.scheduleAdvanceAlarm(
        key: _call.id,
        interactionId: _call.interactionId,
        callerLabel: _call.displayTitle,
        meetingTime: meetingTime,
        reason: _call.reason ?? _call.displaySubtitle,
      );
      await _refreshLatest();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              alarmAt != null
                  ? '5-min advance alarm set for ${DateFormat('dd MMM, h:mm a').format(alarmAt)}.'
                  : 'Meeting time saved.',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not set alarm: $e')),
        );
      }
    }
  }

  Future<void> _clearMeetingAlarm() async {
    try {
      await widget.callRepo.updateCallbackSchedule(
        callId: _call.id,
        callbackAt: null,
        callbackTime: null,
      );
      await _refreshLatest();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Call alarm cancelled.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to clear alarm: $e')),
        );
      }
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
    final urgencyColor = switch (_call.urgency) {
      'urgent' => AppTheme.urgentRed,
      'spam' => AppTheme.spamAmber,
      _ => AppTheme.primaryTeal,
    };

    return Scaffold(
      appBar: AppBar(
        title: Text(_call.displayTitle),
        actions: [
          AppHeaderIconButton(
            icon: LucideIcons.trash2,
            tooltip: 'Delete call',
            color: AppTheme.urgentRed,
            onPressed: _deleteCall,
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          // Summary Card
          AppCard(
            color: _call.isUrgent ? AppTheme.urgentBg : AppTheme.cardSurface,
            borderColor:
                _call.isUrgent ? AppTheme.urgentBorder : AppTheme.borderLight,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        PhoneUtils.formatDisplay(_call.callerNumber),
                        style: const TextStyle(
                          color: AppTheme.inkSecondary,
                          fontWeight: FontWeight.w700,
                          fontSize: 13.5,
                        ),
                      ),
                    ),
                    StatusPill(
                      label: _call.urgency.toUpperCase(),
                      color: urgencyColor,
                      backgroundColor: AppTheme.subtleSurface,
                      borderColor: urgencyColor.withValues(alpha: 0.35),
                      showDot: _call.isUrgent,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  _call.displaySubtitle,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    height: 1.4,
                    color: AppTheme.ink,
                  ),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    StatusPill(
                      icon: LucideIcons.clock,
                      color: AppTheme.inkSecondary,
                      backgroundColor: AppTheme.subtleSurface,
                      label: DateFormat('dd MMM, h:mm a').format(_call.startTime),
                    ),
                    StatusPill(
                      icon: LucideIcons.audioLines,
                      color: AppTheme.brandBlue,
                      backgroundColor: AppTheme.brandBlueBg,
                      label:
                          '${_call.durationSeconds.round()}s (${_call.billedMinutes} billed min)',
                    ),
                    if (_call.callbackTime != null &&
                        _call.callbackTime!.isNotEmpty)
                      StatusPill(
                        icon: LucideIcons.calendarClock,
                        color: AppTheme.violet,
                        backgroundColor: AppTheme.violetBg,
                        label: 'Callback: ${_call.callbackTime}',
                      ),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 12),

          // Actions Row
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppTheme.btnGreen,
                  ),
                  onPressed: _call.callerNumber == null ? null : _callBack,
                  icon: const Icon(LucideIcons.phoneCall, size: 17),
                  label: Text(_call.isCalledBack ? 'Call Again' : 'Call Back'),
                ),
              ),
              const SizedBox(width: 10),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  backgroundColor: AppTheme.cardSurface,
                  foregroundColor: AppTheme.violet,
                  side: const BorderSide(color: AppTheme.violetBorder),
                ),
                onPressed: _call.callerNumber == null ? null : _saveCaller,
                icon: const Icon(LucideIcons.userPlus, size: 17),
                label: const Text('Save'),
              ),
            ],
          ),

          const SizedBox(height: 16),

          // 5-Minute Advance Meeting / Callback Alarm Card
          Builder(
            builder: (context) {
              final meetingAt = _call.effectiveMeetingTime;
              final alarmAt = _call.fiveMinAlarmTime;
              final hasAlarm = alarmAt != null && meetingAt != null;

              return AppCard(
                color: hasAlarm ? AppTheme.brandBlueBg : AppTheme.cardSurface,
                borderColor:
                    hasAlarm ? AppTheme.brandBlueBorder : AppTheme.borderLight,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        AppIconBadge(
                          icon: hasAlarm
                              ? LucideIcons.bellRing
                              : LucideIcons.calendarClock,
                          color: hasAlarm
                              ? AppTheme.brandBlue
                              : AppTheme.violet,
                          backgroundColor: hasAlarm
                              ? AppTheme.cardSurface
                              : AppTheme.violetBg,
                          size: 38,
                          iconSize: 18,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                '5-Minute Call Alarm',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 15,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                hasAlarm
                                    ? 'Alarm rings at ${DateFormat('h:mm a').format(alarmAt)} (5m before ${DateFormat('dd MMM, h:mm a').format(meetingAt)})'
                                    : (meetingAt != null
                                        ? 'Meeting time (${DateFormat('dd MMM, h:mm a').format(meetingAt)}) already passed'
                                        : 'Set a meeting time to trigger an alarm 5 minutes earlier'),
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  color: AppTheme.inkSecondary,
                                  height: 1.35,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton.tonalIcon(
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 38),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            backgroundColor: hasAlarm
                                ? AppTheme.cardSurface
                                : AppTheme.violetBg,
                            foregroundColor:
                                hasAlarm ? AppTheme.brandBlue : AppTheme.violet,
                          ),
                          onPressed: _pickMeetingAlarm,
                          icon: const Icon(LucideIcons.clock, size: 15),
                          label: Text(
                            hasAlarm ? 'Change Time' : 'Set Meeting Time',
                          ),
                        ),
                        if (hasAlarm) ...[
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 38),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 8,
                              ),
                              backgroundColor: AppTheme.cardSurface,
                            ),
                            onPressed: () =>
                                CallbackAlarmService.instance.openSystemClockAlarm(
                              callerLabel: _call.displayTitle,
                              meetingTime: meetingAt,
                            ),
                            icon: const Icon(LucideIcons.bell, size: 15),
                            label: const Text('Phone Clock'),
                          ),
                          TextButton(
                            style: TextButton.styleFrom(
                              foregroundColor: AppTheme.urgentRed,
                              minimumSize: const Size(0, 38),
                            ),
                            onPressed: _clearMeetingAlarm,
                            child: const Text('Clear'),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              );
            },
          ),

          const SizedBox(height: 14),

          // Audio Recording Card
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const AppIconBadge(
                      icon: LucideIcons.audioLines,
                      color: AppTheme.primaryTeal,
                      size: 36,
                      iconSize: 18,
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'Call Recording',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 15.5,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 165,
                      child: PillToggleBar<double>(
                        options: const [
                          PillToggleOption(value: 1.0, label: '1x'),
                          PillToggleOption(value: 1.25, label: '1.25x'),
                          PillToggleOption(value: 1.5, label: '1.5x'),
                        ],
                        selected: _speed,
                        onChanged: (next) async {
                          setState(() => _speed = next);
                          await _player.setSpeed(next);
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (!_call.recordingAvailable && _call.durationSeconds < 1)
                  const Text(
                    'No audio recorded (caller hung up immediately).',
                    style: TextStyle(color: AppTheme.inkMuted),
                  )
                else ...[
                  if (_audioError != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              _audioError!,
                              style: const TextStyle(
                                color: AppTheme.urgentRed,
                                fontSize: 13,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: _loadingAudio ? null : _loadAndPlayAudio,
                            child: const Text('Retry'),
                          ),
                        ],
                      ),
                    ),
                  StreamBuilder<PlayerState>(
                    stream: _player.playerStateStream,
                    builder: (context, stateSnap) {
                      final playing = stateSnap.data?.playing ?? false;
                      return Row(
                        children: [
                          IconButton.filled(
                            style: IconButton.styleFrom(
                              backgroundColor: AppTheme.btnTeal,
                              minimumSize: const Size(46, 46),
                            ),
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
                                        ? LucideIcons.pause
                                        : LucideIcons.play,
                                    size: 20,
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
                                      activeColor: AppTheme.primaryTeal,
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
                                        horizontal: 14,
                                      ),
                                      child: Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
                                        children: [
                                          Text(
                                            _fmtDuration(pos),
                                            style: const TextStyle(
                                              fontSize: 12,
                                              color: AppTheme.inkMuted,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          Text(
                                            _fmtDuration(dur),
                                            style: const TextStyle(
                                              fontSize: 12,
                                              color: AppTheme.inkMuted,
                                              fontWeight: FontWeight.w600,
                                            ),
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

          const SizedBox(height: 18),

          // Transcript Section
          Padding(
            padding: const EdgeInsets.only(left: 4),
            child: Text(
              'Transcript',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          const SizedBox(height: 10),
          if (_call.transcript.isEmpty)
            AppCard(
              child: Text(
                _call.isInProgress
                    ? 'Call is still in progress. Full transcript will appear as soon as the call finishes.'
                    : 'No transcript turns recorded for this call.',
                style: const TextStyle(color: AppTheme.inkMuted),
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
                      maxWidth: MediaQuery.of(context).size.width * 0.84,
                    ),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: turn.isAgent
                          ? AppTheme.tealBg
                          : AppTheme.subtleSurface,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: turn.isAgent
                            ? AppTheme.tealBorder
                            : AppTheme.borderLight,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          turn.isAgent ? 'AI Assistant' : 'Caller',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: turn.isAgent
                                ? AppTheme.primaryTeal
                                : AppTheme.violet,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          turn.text,
                          style: const TextStyle(
                            height: 1.4,
                            color: AppTheme.ink,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        if (turn.enText != null &&
                            turn.enText!.isNotEmpty &&
                            turn.enText != turn.text) ...[
                          const SizedBox(height: 6),
                          Text(
                            turn.enText!,
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: AppTheme.inkMuted,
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
