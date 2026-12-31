import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../core/theme.dart';
import '../models/user_profile.dart';
import '../services/assistant_repository.dart';
import '../services/auth_service.dart';
import '../services/call_repository.dart';
import '../services/callback_alarm_service.dart';
import '../services/forwarding_service.dart';
import '../services/push_service.dart';
import '../widgets/ui_kit.dart';
import 'assistant_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.authService,
    required this.assistantRepo,
    required this.callRepo,
    required this.pushService,
    this.onOpenAssistant,
  });

  final AuthService authService;
  final AssistantRepository assistantRepo;
  final CallRepository callRepo;
  final PushService pushService;
  final VoidCallback? onOpenAssistant;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  UserProfile? _profile;
  bool _busy = false;
  bool _exactAlarmsReady = true;
  int _savedCallersCount = 0;
  bool? _aiActive;

  @override
  void initState() {
    super.initState();
    _loadProfile();
    _checkAlarmPermission();
  }

  Future<void> _checkAlarmPermission() async {
    final ok = await CallbackAlarmService.instance.canScheduleExactAlarms();
    if (mounted) setState(() => _exactAlarmsReady = ok);
  }

  Future<void> _loadProfile() async {
    try {
      final p = await widget.assistantRepo.fetchProfile();
      if (mounted) setState(() => _profile = p);
    } catch (_) {}
    try {
      final assistant = await widget.assistantRepo.fetchAssistant();
      if (mounted && assistant != null) {
        setState(() => _aiActive = assistant.isActive);
      }
    } catch (_) {}
    try {
      final callers = await widget.assistantRepo.fetchKnownCallers();
      if (mounted) setState(() => _savedCallersCount = callers.length);
    } catch (_) {}
  }

  void _openAssistant() {
    if (widget.onOpenAssistant != null) {
      widget.onOpenAssistant!();
      return;
    }
    Navigator.of(context)
        .push(
          MaterialPageRoute(
            builder: (_) =>
                AssistantScreen(assistantRepo: widget.assistantRepo),
          ),
        )
        .then((_) => _loadProfile());
  }

  Future<void> _signOut() async {
    setState(() => _busy = true);
    try {
      await widget.authService.signOut(
        activeFcmToken: widget.pushService.currentToken,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deleteAccount() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Account & All Data?'),
        content: const Text(
          'Turn OFF call forwarding on your SIM first so incoming calls do not route to a disconnected agent.\n\n'
          'This permanently deletes your profile, saved callers, call summaries, and transcripts from our database.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppTheme.urgentRed),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Erase Everything'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    setState(() => _busy = true);
    try {
      await widget.authService.deleteAccount();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Delete account failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showTurnOffForwardingSheet() {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(22, 22, 22, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const AppIconBadge(
                  icon: LucideIcons.phoneOff,
                  color: AppTheme.spamAmber,
                  size: 40,
                  iconSize: 18,
                ),
                const SizedBox(width: 12),
                Text(
                  'How to Turn Off Call Forwarding',
                  style: Theme.of(ctx).textTheme.titleMedium,
                ),
              ],
            ),
            const SizedBox(height: 14),
            const Text(
              '1. Open Call Settings below.\n'
              '2. Select your SIM -> Call Forwarding -> Voice.\n'
              '3. Turn OFF When busy, When unanswered, and When unreachable.\n\n'
              'Important: Always disable call forwarding before travelling internationally to avoid double roaming charges.',
              style: TextStyle(
                fontSize: 13.5,
                height: 1.45,
                color: AppTheme.inkSecondary,
              ),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  ForwardingService.openCallSettings();
                },
                icon: const Icon(LucideIcons.slidersHorizontal, size: 17),
                label: const Text('Open Call Settings'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = widget.authService.currentUser;
    final pushReady = widget.pushService.isFirebaseReady;

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          AppCard(
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: Image.asset(
                    'assets/images/app_logo.png',
                    width: 52,
                    height: 52,
                    fit: BoxFit.cover,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _profile?.fullName.isNotEmpty == true
                            ? _profile!.fullName
                            : (user?.email ?? 'Signed in user'),
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 16.5,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        user?.email ??
                            (_profile?.dpdpConsentAcceptedAt != null
                                ? 'Consent accepted ${DateFormat.yMMMd().format(_profile!.dpdpConsentAcceptedAt!)}'
                                : 'Telugu AI Call Assistant'),
                        style: const TextStyle(
                          fontSize: 13,
                          color: AppTheme.inkMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 12),

          // AI Voice & Saved Callers Entry (replaces removed 5th bottom tab cleanly)
          AppCard(
            color: AppTheme.tealBg,
            borderColor: AppTheme.tealBorder,
            onTap: _openAssistant,
            child: Row(
              children: [
                const AppIconBadge(
                  icon: LucideIcons.bot,
                  color: AppTheme.primaryTeal,
                  backgroundColor: AppTheme.cardSurface,
                  size: 46,
                  iconSize: 22,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'AI Voice & Saved Callers',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 15.5,
                          color: AppTheme.ink,
                        ),
                      ),
                      const SizedBox(height: 2),
                      const Text(
                        'Customize your name, Telugu greeting, allowed info & VIP callers',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: AppTheme.inkSecondary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          StatusPill(
                            icon: LucideIcons.users,
                            label: '$_savedCallersCount Saved Callers',
                            color: AppTheme.violet,
                            backgroundColor: AppTheme.violetBg,
                            borderColor: AppTheme.violetBorder,
                          ),
                          if (_aiActive != null)
                            StatusPill(
                              label: _aiActive! ? 'ACTIVE' : 'PAUSED',
                              color: _aiActive!
                                  ? AppTheme.successGreen
                                  : AppTheme.spamAmber,
                              backgroundColor: _aiActive!
                                  ? AppTheme.successBg
                                  : AppTheme.amberBg,
                              showDot: _aiActive!,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const Icon(
                  LucideIcons.chevronRight,
                  size: 20,
                  color: AppTheme.primaryTeal,
                ),
              ],
            ),
          ),

          const SizedBox(height: 12),

          // International Roaming Warning
          const AppCard(
            color: AppTheme.amberBg,
            borderColor: AppTheme.amberBorder,
            child: Row(
              children: [
                AppIconBadge(
                  icon: LucideIcons.plane,
                  color: AppTheme.spamAmber,
                  backgroundColor: AppTheme.cardSurface,
                ),
                SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'International Travel Warning',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 14.5,
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'Turn off conditional forwarding before flying abroad to avoid double roaming charges.',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: AppTheme.inkSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 12),

          AppCard(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              children: [
                ListTile(
                  leading: AppIconBadge(
                    icon: pushReady ? LucideIcons.bellRing : LucideIcons.bellOff,
                    color: pushReady
                        ? AppTheme.successGreen
                        : AppTheme.spamAmber,
                    size: 38,
                    iconSize: 18,
                  ),
                  title: const Text(
                    'Push Notifications',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
                  ),
                  subtitle: Text(
                    pushReady
                        ? 'Firebase Cloud Messaging connected'
                        : (widget.pushService.initError ?? 'Not configured'),
                    style: const TextStyle(fontSize: 12.5),
                  ),
                  trailing: TextButton(
                    onPressed: ForwardingService.openAppNotificationSettings,
                    child: const Text('Channels'),
                  ),
                ),
                const Divider(),
                ListTile(
                  leading: AppIconBadge(
                    icon: LucideIcons.clock,
                    color: _exactAlarmsReady
                        ? AppTheme.successGreen
                        : AppTheme.spamAmber,
                    size: 38,
                    iconSize: 18,
                  ),
                  title: const Text(
                    '5-Min Meeting Call Alarms',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
                  ),
                  subtitle: Text(
                    _exactAlarmsReady
                        ? 'Exact Android AlarmClock permission active'
                        : 'Allow exact alarms so 5-min meeting reminders ring on time',
                    style: const TextStyle(fontSize: 12.5),
                  ),
                  trailing: StatusPill(
                    label: _exactAlarmsReady ? 'ACTIVE' : 'ALLOW',
                    color: _exactAlarmsReady
                        ? AppTheme.successGreen
                        : AppTheme.spamAmber,
                  ),
                  onTap: () async {
                    await CallbackAlarmService.instance
                        .requestExactAlarmsPermission();
                    await _checkAlarmPermission();
                  },
                ),
                const Divider(),
                ListTile(
                  leading: const AppIconBadge(
                    icon: LucideIcons.batteryCharging,
                    color: AppTheme.brandBlue,
                    size: 38,
                    iconSize: 18,
                  ),
                  title: const Text(
                    'Keep Urgent Alerts Instant',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
                  ),
                  subtitle: const Text(
                    'Allow Unrestricted battery on Xiaomi, Vivo, Oppo & Samsung.',
                    style: TextStyle(fontSize: 12.5),
                  ),
                  trailing: const Icon(LucideIcons.chevronRight, size: 18),
                  onTap: ForwardingService.openBatteryOptimizationSettings,
                ),
                const Divider(),
                ListTile(
                  leading: const AppIconBadge(
                    icon: LucideIcons.phoneOff,
                    color: AppTheme.spamAmber,
                    size: 38,
                    iconSize: 18,
                  ),
                  title: const Text(
                    'How to Turn Off Call Forwarding',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
                  ),
                  trailing: const Icon(LucideIcons.chevronRight, size: 18),
                  onTap: _showTurnOffForwardingSheet,
                ),
                const Divider(),
                ListTile(
                  leading: const AppIconBadge(
                    icon: LucideIcons.eraser,
                    color: AppTheme.primaryTeal,
                    size: 38,
                    iconSize: 18,
                  ),
                  title: const Text(
                    'Clear Cached Call Audio',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
                  ),
                  subtitle: const Text(
                    'Removes temporary downloaded WAV files',
                    style: TextStyle(fontSize: 12.5),
                  ),
                  onTap: () async {
                    final removed = await widget.callRepo.clearAudioCache();
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('Cleared $removed cached recording(s).'),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),

          const SizedBox(height: 12),

          AppCard(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              children: [
                const ListTile(
                  leading: AppIconBadge(
                    icon: LucideIcons.shieldCheck,
                    color: AppTheme.violet,
                    size: 38,
                    iconSize: 18,
                  ),
                  title: Text(
                    'Privacy & Data Retention',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
                  ),
                  subtitle: Text(
                    'Callers hear an AI & recording disclosure. App data is isolated with Postgres Row-Level Security.',
                    style: TextStyle(fontSize: 12.5),
                  ),
                ),
                const Divider(),
                ListTile(
                  leading: const AppIconBadge(
                    icon: LucideIcons.logOut,
                    color: AppTheme.inkSecondary,
                    size: 38,
                    iconSize: 18,
                  ),
                  title: const Text(
                    'Sign Out',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
                  ),
                  onTap: _busy ? null : _signOut,
                ),
                const Divider(),
                ListTile(
                  leading: const AppIconBadge(
                    icon: LucideIcons.trash2,
                    color: AppTheme.urgentRed,
                    size: 38,
                    iconSize: 18,
                  ),
                  title: const Text(
                    'Delete Account & All Data',
                    style: TextStyle(
                      color: AppTheme.urgentRed,
                      fontWeight: FontWeight.w700,
                      fontSize: 14.5,
                    ),
                  ),
                  onTap: _busy ? null : _deleteAccount,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
