import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../core/phone_utils.dart';
import '../core/theme.dart';
import '../models/assistant_config.dart';
import '../models/call_record.dart';
import '../models/number_config.dart';
import '../services/assistant_repository.dart';
import '../services/call_repository.dart';
import '../widgets/ui_kit.dart';
import 'call_details_screen.dart';

enum _CallFilter { all, urgent, spam }

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.callRepo,
    required this.assistantRepo,
    required this.onOpenSetup,
    this.onOpenAssistant,
  });

  final CallRepository callRepo;
  final AssistantRepository assistantRepo;
  final VoidCallback onOpenSetup;
  final VoidCallback? onOpenAssistant;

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
              count > 0 ? 'Synced $count missed call(s).' : 'All caught up.',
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
                  DropdownMenuItem(
                    value: null,
                    child: Text('Keep until I clear it'),
                  ),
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
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  filled: false,
                  contentPadding: EdgeInsets.zero,
                ),
              )
            : Row(
                children: [
                  const Text('Call Assistant'),
                  if (widget.onOpenAssistant != null) ...[
                    const SizedBox(width: 10),
                    InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: widget.onOpenAssistant,
                      child: const StatusPill(
                        label: 'AI Voice',
                        icon: LucideIcons.bot,
                        color: AppTheme.violet,
                        backgroundColor: AppTheme.violetBg,
                        borderColor: AppTheme.violetBorder,
                      ),
                    ),
                  ],
                ],
              ),
        actions: [
          AppHeaderIconButton(
            icon: _searching ? LucideIcons.x : LucideIcons.search,
            tooltip: _searching ? 'Close search' : 'Search calls',
            onPressed: () {
              setState(() {
                _searching = !_searching;
                if (!_searching) _searchCtrl.clear();
              });
            },
          ),
          AppHeaderIconButton(
            icon: LucideIcons.checkCheck,
            tooltip: 'Mark all read',
            color: AppTheme.successGreen,
            onPressed: () async {
              await widget.callRepo.markAllRead();
            },
          ),
          AppHeaderIconButton(
            icon: LucideIcons.refreshCw,
            tooltip: 'Sync missed webhooks',
            color: AppTheme.brandBlue,
            loading: _syncing,
            onPressed: _syncMissed,
          ),
          const SizedBox(width: 4),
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
            final inboxCount = allCalls.where((c) => !c.isSpam).length;
            final unreadCount =
                allCalls.where((c) => !c.isRead && !c.isSpam).length;
            final spamCount = allCalls.where((c) => c.isSpam).length;
            final alarmsCount =
                allCalls.where((c) => c.fiveMinAlarmTime != null).length;

            final query = _searchCtrl.text.trim().toLowerCase();
            final urgentCalls =
                allCalls.where((c) => c.isUrgent).toList(growable: false);
            final urgentAttentionCalls = urgentCalls
                .where((c) => !c.isRead || c.isInProgress)
                .take(5)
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
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
              children: [
                if (_numberConfig == null || !_numberConfig!.isVerified) ...[
                  AppCard(
                    color: AppTheme.amberBg,
                    borderColor: AppTheme.amberBorder,
                    onTap: widget.onOpenSetup,
                    child: Row(
                      children: [
                        const AppIconBadge(
                          icon: LucideIcons.smartphone,
                          color: AppTheme.spamAmber,
                          backgroundColor: AppTheme.cardSurface,
                        ),
                        const SizedBox(width: 12),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Finish call forwarding setup',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14.5,
                                ),
                              ),
                              SizedBox(height: 2),
                              Text(
                                'Forward missed SIM calls to your Sarvam line and test once.',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: AppTheme.inkSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: AppTheme.btnAmber,
                            minimumSize: const Size(0, 38),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                          ),
                          onPressed: widget.onOpenSetup,
                          child: const Text('Setup'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                ],

                // Live Availability Status Card
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          AppIconBadge(
                            icon: activeStatus.isEmpty
                                ? LucideIcons.sparkles
                                : LucideIcons.clock,
                            color: activeStatus.isEmpty
                                ? AppTheme.primaryTeal
                                : AppTheme.brandBlue,
                            size: 38,
                            iconSize: 18,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  activeStatus.isEmpty
                                      ? 'Status: Standard unavailable note'
                                      : 'Status: $activeStatus',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 14.5,
                                  ),
                                ),
                                if (activeStatus.isNotEmpty &&
                                    expiresAt != null &&
                                    expiresAt.isAfter(now))
                                  Padding(
                                    padding: const EdgeInsets.only(top: 2),
                                    child: Text(
                                      'Auto-clears at ${DateFormat.jm().format(expiresAt)}',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: AppTheme.brandBlue,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          if (activeStatus.isNotEmpty)
                            TextButton(
                              onPressed: () => _applyQuickStatus('', null),
                              style: TextButton.styleFrom(
                                foregroundColor: AppTheme.urgentRed,
                                visualDensity: VisualDensity.compact,
                              ),
                              child: const Text('Clear'),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            _StatusChip(
                              label: 'Client Meeting (1h)',
                              color: AppTheme.brandBlue,
                              onTap: () => _applyQuickStatus(
                                'In a client meeting for 1 hour',
                                const Duration(hours: 1),
                              ),
                            ),
                            _StatusChip(
                              label: 'Dev Call Busy (2h)',
                              color: AppTheme.violet,
                              onTap: () => _applyQuickStatus(
                                'Our developer team is busy for 2 hours',
                                const Duration(hours: 2),
                              ),
                            ),
                            _StatusChip(
                              label: 'Project Demo (1h)',
                              color: AppTheme.spamAmber,
                              onTap: () => _applyQuickStatus(
                                'In a project demo right now',
                                const Duration(hours: 1),
                              ),
                            ),
                            _StatusChip(
                              label: 'Lunch / Break (1h)',
                              color: AppTheme.urgentRed,
                              onTap: () => _applyQuickStatus(
                                'Team is away for a short break, back in 1 hour',
                                const Duration(hours: 1),
                              ),
                            ),
                            _StatusChip(
                              label: 'Custom...',
                              color: AppTheme.primaryTeal,
                              onTap: _promptCustomStatus,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 14),

                // Live Overview Stats Strip
                Row(
                  children: [
                    Expanded(
                      child: _OverviewStatTile(
                        label: 'Unread',
                        value: '$unreadCount',
                        sublabel: urgentCalls.isNotEmpty
                            ? '${urgentCalls.length} urgent'
                            : 'inbox $inboxCount',
                        icon: LucideIcons.inbox,
                        color: unreadCount > 0
                            ? AppTheme.brandBlue
                            : AppTheme.inkMuted,
                        onTap: () => setState(() => _filter = _CallFilter.all),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _OverviewStatTile(
                        label: 'Alarms',
                        value: '$alarmsCount',
                        sublabel: alarmsCount > 0 ? '5m advance' : 'none due',
                        icon: LucideIcons.bellRing,
                        color: alarmsCount > 0
                            ? AppTheme.violet
                            : AppTheme.inkMuted,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _OverviewStatTile(
                        label: 'Month',
                        value: '${monthCalls.length}',
                        sublabel: '${monthMinutes}m · ₹$estUsageInr',
                        icon: LucideIcons.audioLines,
                        color: AppTheme.primaryTeal,
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 12),

                // Filter Tabs with live totals
                PillToggleBar<_CallFilter>(
                  options: [
                    PillToggleOption(
                      value: _CallFilter.all,
                      label: 'Inbox ($inboxCount)',
                      accentColor: AppTheme.primaryTeal,
                    ),
                    PillToggleOption(
                      value: _CallFilter.urgent,
                      label: 'Urgent (${urgentCalls.length})',
                      accentColor: AppTheme.urgentRed,
                    ),
                    PillToggleOption(
                      value: _CallFilter.spam,
                      label: 'Spam ($spamCount)',
                      accentColor: AppTheme.spamAmber,
                    ),
                  ],
                  selected: _filter,
                  onChanged: (next) => setState(() => _filter = next),
                ),

                const SizedBox(height: 16),

                if (snapshot.connectionState == ConnectionState.waiting &&
                    !snapshot.hasData)
                  const Padding(
                    padding: EdgeInsets.all(36),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (visibleCalls.isEmpty)
                  AppCard(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 34,
                    ),
                    child: Column(
                      children: [
                        AppIconBadge(
                          icon: _filter == _CallFilter.spam
                              ? LucideIcons.shieldCheck
                              : LucideIcons.phoneIncoming,
                          color: _filter == _CallFilter.spam
                              ? AppTheme.spamAmber
                              : AppTheme.primaryTeal,
                          size: 56,
                          iconSize: 26,
                          radius: 18,
                        ),
                        const SizedBox(height: 14),
                        Text(
                          _filter == _CallFilter.spam
                              ? 'No spam calls logged'
                              : 'No screened calls yet',
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 16,
                          ),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'When you miss or decline a call, your Telugu AI summary appears here in seconds.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: AppTheme.inkMuted,
                            fontSize: 13.5,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  )
                else ...[
                  if (_filter == _CallFilter.all &&
                      urgentAttentionCalls.isNotEmpty) ...[
                    _SectionTitle(
                      title: 'Urgent Attention (${urgentAttentionCalls.length})',
                      color: AppTheme.urgentRed,
                    ),
                    const SizedBox(height: 8),
                    for (final c in urgentAttentionCalls)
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
                    _SectionTitle(title: 'Today (${todayCalls.length})'),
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
                    _SectionTitle(title: 'Earlier (${earlierCalls.length})'),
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
  const _StatusChip({
    required this.label,
    required this.color,
    required this.onTap,
  });

  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
          decoration: ShapeDecoration(
            color: color.withValues(alpha: 0.09),
            shape: StadiumBorder(
              side: BorderSide(color: color.withValues(alpha: 0.22)),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 7),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title, this.color});

  final String title;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 13.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.2,
          color: color ?? AppTheme.inkMuted,
        ),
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

  Color _avatarAccent() {
    if (call.isUrgent || call.isInProgress) return AppTheme.urgentRed;
    if (call.isSpam) return AppTheme.spamAmber;
    const palette = [
      AppTheme.primaryTeal,
      AppTheme.brandBlue,
      AppTheme.violet,
      AppTheme.successGreen,
    ];
    return palette[call.displayTitle.hashCode.abs() % palette.length];
  }

  @override
  Widget build(BuildContext context) {
    final isUrgent = call.isUrgent;
    final accent = _avatarAccent();
    final initial = call.displayTitle.trim().isNotEmpty
        ? call.displayTitle.trim()[0].toUpperCase()
        : '?';

    return AppCard(
      color: isUrgent ? AppTheme.urgentBg : AppTheme.cardSurface,
      borderColor: isUrgent ? AppTheme.urgentBorder : AppTheme.borderLight,
      padding: const EdgeInsets.all(15),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.13),
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Text(
                  initial,
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                    color: accent,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (!call.isRead)
                          Container(
                            width: 8,
                            height: 8,
                            margin: const EdgeInsets.only(right: 6),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: isUrgent
                                  ? AppTheme.urgentRed
                                  : AppTheme.brandBlue,
                            ),
                          ),
                        Expanded(
                          child: Text(
                            call.displayTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 15.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      DateFormat.jm().format(call.startTime),
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppTheme.inkMuted,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _UrgencyPill(call: call),
            ],
          ),
          const SizedBox(height: 11),
          Text(
            call.displaySubtitle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: AppTheme.inkSecondary,
              fontSize: 13.5,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    if (call.callbackTime != null && call.callbackTime!.isNotEmpty)
                      StatusPill(
                        icon: LucideIcons.calendarClock,
                        color: AppTheme.violet,
                        backgroundColor: AppTheme.violetBg,
                        label: call.callbackTime!,
                      ),
                    if (call.fiveMinAlarmTime != null)
                      StatusPill(
                        icon: LucideIcons.bellRing,
                        color: AppTheme.brandBlue,
                        backgroundColor: AppTheme.brandBlueBg,
                        label:
                            'Alarm ${DateFormat.jm().format(call.fiveMinAlarmTime!)}',
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (call.isCalledBack)
                const Padding(
                  padding: EdgeInsets.only(right: 8),
                  child: StatusPill(
                    icon: LucideIcons.checkCircle2,
                    label: 'Called back',
                    color: AppTheme.successGreen,
                    backgroundColor: AppTheme.successBg,
                  ),
                ),
              if (call.callerNumber != null)
                FilledButton.tonalIcon(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 36),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 6,
                    ),
                    backgroundColor: AppTheme.successBg,
                    foregroundColor: AppTheme.successGreen,
                  ),
                  onPressed: onCallBack,
                  icon: const Icon(LucideIcons.phoneCall, size: 15),
                  label: const Text('Call back'),
                ),
            ],
          ),
        ],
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
      return const StatusPill(
        label: 'LIVE',
        color: AppTheme.urgentRed,
        backgroundColor: AppTheme.urgentBg,
        borderColor: AppTheme.urgentBorder,
        showDot: true,
      );
    }
    switch (call.urgency) {
      case 'urgent':
        return const StatusPill(
          label: 'URGENT',
          color: AppTheme.urgentRed,
          backgroundColor: AppTheme.urgentBg,
          borderColor: AppTheme.urgentBorder,
          showDot: true,
        );
      case 'spam':
        return const StatusPill(
          label: 'SPAM',
          color: AppTheme.spamAmber,
          backgroundColor: AppTheme.amberBg,
          borderColor: AppTheme.amberBorder,
        );
      case 'incomplete':
        return const StatusPill(
          label: 'SHORT',
          color: AppTheme.inkMuted,
          backgroundColor: AppTheme.subtleSurface,
        );
      default:
        return const SizedBox.shrink();
    }
  }
}

class _OverviewStatTile extends StatelessWidget {
  const _OverviewStatTile({
    required this.label,
    required this.value,
    required this.sublabel,
    required this.icon,
    required this.color,
    this.onTap,
  });

  final String label;
  final String value;
  final String sublabel;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 14, color: color),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.inkMuted,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: color,
              height: 1.1,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            sublabel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: AppTheme.inkSecondary,
            ),
          ),
        ],
      ),
    );
  }
}
