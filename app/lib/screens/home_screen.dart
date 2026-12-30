import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../core/phone_utils.dart';
import '../core/theme.dart';
import '../models/assistant_config.dart';
import '../models/call_record.dart';
import '../models/number_config.dart';
import '../services/assistant_repository.dart';
import '../services/call_repository.dart';
import 'call_details_screen.dart';

enum _CallFilter { all, urgent, spam }

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.callRepo,
    required this.assistantRepo,
    required this.onOpenSetup,
  });

  final CallRepository callRepo;
  final AssistantRepository assistantRepo;
  final VoidCallback onOpenSetup;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  _CallFilter _filter = _CallFilter.all;
  AssistantConfig? _assistant;
  NumberConfig? _numberConfig;
  bool _syncing = false;
  bool _searching = false;
  final TextEditingController _searchCtrl = TextEditingController();
  StreamSubscription<NumberConfig?>? _numberSub;
  StreamSubscription<AssistantConfig?>? _assistantSub;

  @override
  void initState() {
    super.initState();
    _loadHeaderState();
    _numberSub = widget.assistantRepo.watchNumberConfig().listen((cfg) {
      if (mounted) setState(() => _numberConfig = cfg);
    });
    _assistantSub = widget.assistantRepo.watchAssistant().listen((cfg) {
      if (mounted) setState(() => _assistant = cfg);
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _numberSub?.cancel();
    _assistantSub?.cancel();
    super.dispose();
  }

  Future<void> _loadHeaderState() async {
    try {
      final results = await Future.wait([
        widget.assistantRepo.fetchAssistant(),
        widget.assistantRepo.fetchNumberConfig(),
      ]);
      if (mounted) {
        setState(() {
          _assistant = results[0] as AssistantConfig?;
          _numberConfig = results[1] as NumberConfig?;
        });
      }
    } catch (_) {}
  }

  Future<void> _syncMissed() async {
    setState(() => _syncing = true);
    try {
      final count = await widget.callRepo.syncMissedCalls();
      await _loadHeaderState();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              count > 0
                  ? 'Synced $count missed call(s).'
                  : 'All caught up.',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Sync failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  Future<void> _applyQuickStatus(String note, Duration? duration) async {
    final expiresAt = duration == null ? null : DateTime.now().add(duration);
    try {
      await widget.assistantRepo.updateStatus(
        statusNote: note,
        expiresAt: expiresAt,
      );
      await _loadHeaderState();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to update status: $e')),
        );
      }
    }
  }

  Future<void> _promptCustomStatus() async {
    final noteCtrl = TextEditingController(
      text: _assistant?.effectiveStatusNote ?? '',
    );
    int? hours = 2;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Set Status Note'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: noteCtrl,
                decoration: const InputDecoration(
                  labelText: 'What should the AI tell callers?',
                  hintText: 'e.g. In class till 4 PM',
                ),
                maxLength: 80,
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<int?>(
                initialValue: hours,
                decoration: const InputDecoration(labelText: 'Auto-clear after'),
                items: const [
                  DropdownMenuItem(value: 1, child: Text('1 hour')),
                  DropdownMenuItem(value: 2, child: Text('2 hours')),
                  DropdownMenuItem(value: 4, child: Text('4 hours')),
                  DropdownMenuItem(value: null, child: Text('Keep until I clear it')),
                ],
                onChanged: (v) => setDialogState(() => hours = v),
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
      ),
    );

    if (saved == true) {
      await _applyQuickStatus(
        noteCtrl.text,
        hours == null ? null : Duration(hours: hours!),
      );
    }
    noteCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final activeStatus = _assistant?.effectiveStatusNote ?? '';
    final expiresAt = _assistant?.statusExpiresAt;

    return Scaffold(
      appBar: AppBar(
        title: _searching
            ? TextField(
                controller: _searchCtrl,
                autofocus: true,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  hintText: 'Search name, number, or reason...',
                  border: InputBorder.none,
                  filled: false,
                  contentPadding: EdgeInsets.zero,
                ),
              )
            : const Text('Call Assistant'),
        actions: [
          IconButton(
            tooltip: _searching ? 'Close search' : 'Search calls',
            onPressed: () {
              setState(() {
                _searching = !_searching;
                if (!_searching) _searchCtrl.clear();
              });
            },
            icon: Icon(_searching ? Icons.close_rounded : Icons.search_rounded),
          ),
          IconButton(
            tooltip: 'Mark all read',
            onPressed: () async {
              await widget.callRepo.markAllRead();
            },
            icon: const Icon(Icons.done_all_rounded),
          ),
          IconButton(
            tooltip: 'Sync missed webhooks',
            onPressed: _syncing ? null : _syncMissed,
            icon: _syncing
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.sync_rounded),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _syncMissed,
        child: StreamBuilder<List<CallRecord>>(
          stream: widget.callRepo.watchRecentCalls(limit: 100),
          builder: (context, snapshot) {
            final allCalls = snapshot.data ?? [];
            final now = DateTime.now();
            final monthCalls = allCalls.where(
              (c) =>
                  c.startTime.year == now.year &&
                  c.startTime.month == now.month,
            );
            final monthMinutes = monthCalls.fold<int>(
              0,
              (sum, c) => sum + c.billedMinutes,
            );
            final estUsageInr = (monthMinutes * 3.90 * 1.18).round();

            final query = _searchCtrl.text.trim().toLowerCase();
            final urgentCalls = allCalls
                .where((c) => c.isUrgent)
                .toList(growable: false);
            final visibleCalls = allCalls.where((c) {
              final matchesFilter = switch (_filter) {
                _CallFilter.urgent => c.isUrgent,
                _CallFilter.spam => c.isSpam,
                _CallFilter.all => !c.isSpam,
              };
              if (!matchesFilter) return false;
              if (query.isEmpty) return true;
              final haystack = [
                c.callerName ?? '',
                c.callerNumber ?? '',
                c.reason ?? '',
                c.summary ?? '',
              ].join(' ').toLowerCase();
              return haystack.contains(query);
            }).toList(growable: false);

            final todayCalls = visibleCalls
                .where(
                  (c) =>
                      c.startTime.year == now.year &&
                      c.startTime.month == now.month &&
                      c.startTime.day == now.day,
                )
                .toList(growable: false);
            final earlierCalls = visibleCalls
                .where(
                  (c) =>
                      c.startTime.year != now.year ||
                      c.startTime.month != now.month ||
                      c.startTime.day != now.day,
                )
                .toList(growable: false);

            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              children: [
                if (_numberConfig == null || !_numberConfig!.isVerified)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Card(
                      color: Colors.amber.shade50,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: BorderSide(color: Colors.amber.shade300),
                      ),
                      child: ListTile(
                        leading: Icon(
                          Icons.phonelink_setup_rounded,
                          color: Colors.amber.shade900,
                        ),
                        title: const Text(
                          'Finish call forwarding setup',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: const Text(
                          'Add your Sarvam AI number and run a quick test call.',
                        ),
                        trailing: TextButton(
                          onPressed: widget.onOpenSetup,
                          child: const Text('Setup'),
                        ),
                      ),
                    ),
                  ),

                // Status Card
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.schedule_rounded, size: 18, color: cs.primary),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                activeStatus.isEmpty
                                    ? 'Status: Standard unavailable note'
                                    : 'Status: $activeStatus',
                                style: const TextStyle(fontWeight: FontWeight.w700),
                              ),
                            ),
                            if (activeStatus.isNotEmpty)
                              TextButton(
                                onPressed: () => _applyQuickStatus('', null),
                                child: const Text('Clear'),
                              ),
                          ],
                        ),
                        if (activeStatus.isNotEmpty &&
                            expiresAt != null &&
                            expiresAt.isAfter(now))
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Text(
                              'Auto-clears at ${DateFormat.jm().format(expiresAt)}',
                              style: TextStyle(
                                fontSize: 12,
                                color: Colors.grey.shade600,
                              ),
                            ),
                          ),
                        const SizedBox(height: 6),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              _StatusChip(
                                label: 'In class (1h)',
                                onTap: () => _applyQuickStatus(
                                  'In class for 1 hour',
                                  const Duration(hours: 1),
                                ),
                              ),
                              _StatusChip(
                                label: 'In class (2h)',
                                onTap: () => _applyQuickStatus(
                                  'In class for 2 hours',
                                  const Duration(hours: 2),
                                ),
                              ),
                              _StatusChip(
                                label: 'Driving (30m)',
                                onTap: () => _applyQuickStatus(
                                  'Driving right now',
                                  const Duration(minutes: 30),
                                ),
                              ),
                              _StatusChip(
                                label: 'Busy (1h)',
                                onTap: () => _applyQuickStatus(
                                  'Busy right now, call later',
                                  const Duration(hours: 1),
                                ),
                              ),
                              _StatusChip(
                                label: 'Custom...',
                                onTap: _promptCustomStatus,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 14),

                // Filter chips
                SegmentedButton<_CallFilter>(
                  segments: [
                    const ButtonSegment(
                      value: _CallFilter.all,
                      label: Text('Inbox'),
                    ),
                    ButtonSegment(
                      value: _CallFilter.urgent,
                      label: Text('Urgent (${urgentCalls.length})'),
                    ),
                    const ButtonSegment(
                      value: _CallFilter.spam,
                      label: Text('Spam'),
                    ),
                  ],
                  selected: {_filter},
                  onSelectionChanged: (set) => setState(() => _filter = set.first),
                ),

                if (monthMinutes > 0) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Icon(
                        Icons.analytics_outlined,
                        size: 15,
                        color: Colors.grey.shade600,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'This month: ${monthCalls.length} calls · $monthMinutes billed min (~₹$estUsageInr usage)',
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.grey.shade700,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ],

                const SizedBox(height: 16),

                if (snapshot.connectionState == ConnectionState.waiting &&
                    !snapshot.hasData)
                  const Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (visibleCalls.isEmpty)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(28),
                      child: Column(
                        children: [
                          Icon(
                            Icons.mark_email_read_outlined,
                            size: 40,
                            color: Colors.grey.shade400,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            _filter == _CallFilter.spam
                                ? 'No spam calls logged'
                                : 'No screened calls yet',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'When you miss or decline a call, the AI summary will appear here in seconds.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.grey.shade600),
                          ),
                        ],
                      ),
                    ),
                  )
                else ...[
                  if (_filter == _CallFilter.all &&
                      urgentCalls.any((c) => !c.isRead || c.isInProgress)) ...[
                    _SectionTitle(
                      title: 'Urgent Attention',
                      color: AppTheme.urgentRed,
                    ),
                    const SizedBox(height: 8),
                    for (final c in urgentCalls
                        .where((c) => !c.isRead || c.isInProgress)
                        .take(5))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _CallCard(
                          call: c,
                          onTap: () => _openDetails(c),
                          onCallBack: () => _quickCallBack(c),
                        ),
                      ),
                    const SizedBox(height: 8),
                  ],
                  if (todayCalls.isNotEmpty) ...[
                    const _SectionTitle(title: 'Today'),
                    const SizedBox(height: 8),
                    for (final c in todayCalls)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _CallCard(
                          call: c,
                          onTap: () => _openDetails(c),
                          onCallBack: () => _quickCallBack(c),
                        ),
                      ),
                  ],
                  if (earlierCalls.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    const _SectionTitle(title: 'Earlier'),
                    const SizedBox(height: 8),
                    for (final c in earlierCalls)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _CallCard(
                          call: c,
                          onTap: () => _openDetails(c),
                          onCallBack: () => _quickCallBack(c),
                        ),
                      ),
                  ],
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  Future<void> _quickCallBack(CallRecord call) async {
    if (call.callerNumber == null) return;
    final launched = await PhoneUtils.dialNumber(call.callerNumber!);
    if (launched) {
      await widget.callRepo.markCalledBack(call.id);
    }
  }

  void _openDetails(CallRecord call) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => CallDetailsScreen(
          call: call,
          callRepo: widget.callRepo,
          assistantRepo: widget.assistantRepo,
        ),
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ActionChip(label: Text(label), onPressed: onTap),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title, this.color});

  final String title;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Text(
      title,
      style: Theme.of(context).textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
            color: color ?? Colors.grey.shade700,
          ),
    );
  }
}

class _CallCard extends StatelessWidget {
  const _CallCard({
    required this.call,
    required this.onTap,
    required this.onCallBack,
  });

  final CallRecord call;
  final VoidCallback onTap;
  final VoidCallback onCallBack;

  @override
  Widget build(BuildContext context) {
    final isUrgent = call.isUrgent;
    final bgColor = isUrgent ? AppTheme.urgentBg : Colors.white;
    final borderColor =
        isUrgent ? AppTheme.urgentRed.withValues(alpha: 0.35) : Colors.grey.shade200;

    return Card(
      color: bgColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: borderColor),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (!call.isRead)
                    Container(
                      width: 8,
                      height: 8,
                      margin: const EdgeInsets.only(right: 8),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: isUrgent
                            ? AppTheme.urgentRed
                            : Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  Expanded(
                    child: Text(
                      call.displayTitle,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                      ),
                    ),
                  ),
                  _UrgencyPill(call: call),
                  const SizedBox(width: 8),
                  Text(
                    DateFormat.jm().format(call.startTime),
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                call.displaySubtitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: Colors.grey.shade800, height: 1.35),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  if (call.callbackTime != null && call.callbackTime!.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.05),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        'Callback: ${call.callbackTime}',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  const Spacer(),
                  if (call.isCalledBack)
                    const Padding(
                      padding: EdgeInsets.only(right: 8),
                      child: Text(
                        'Called back',
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.green,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  if (call.callerNumber != null)
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: onCallBack,
                      icon: const Icon(Icons.call_rounded, size: 16),
                      label: const Text('Call back'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _UrgencyPill extends StatelessWidget {
  const _UrgencyPill({required this.call});

  final CallRecord call;

  @override
  Widget build(BuildContext context) {
    if (call.isInProgress) {
      return _pill('LIVE', AppTheme.urgentRed);
    }
    switch (call.urgency) {
      case 'urgent':
        return _pill('URGENT', AppTheme.urgentRed);
      case 'spam':
        return _pill('SPAM', AppTheme.spamAmber);
      case 'incomplete':
        return _pill('SHORT', Colors.grey.shade600);
      default:
        return const SizedBox.shrink();
    }
  }

  Widget _pill(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w800,
          color: color,
        ),
      ),
    );
  }
}
