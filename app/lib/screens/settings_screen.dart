import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../core/theme.dart';
import '../models/user_profile.dart';
import '../services/assistant_repository.dart';
import '../services/auth_service.dart';
import '../services/call_repository.dart';
import '../services/forwarding_service.dart';
import '../services/push_service.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.authService,
    required this.assistantRepo,
    required this.callRepo,
    required this.pushService,
  });

  final AuthService authService;
  final AssistantRepository assistantRepo;
  final CallRepository callRepo;
  final PushService pushService;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  UserProfile? _profile;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  Future<void> _loadProfile() async {
    try {
      final p = await widget.assistantRepo.fetchProfile();
      if (mounted) setState(() => _profile = p);
    } catch (_) {}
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
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'How to Turn Off Call Forwarding',
              style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: 12),
            const Text(
              '1. Open Call Settings (button below).\n'
              '2. Select your SIM → Call Forwarding → Voice.\n'
              '3. Turn OFF When busy, When unanswered, and When unreachable.\n\n'
              'Important: Always disable call forwarding BEFORE travelling internationally to avoid double roaming charges.',
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () {
                Navigator.pop(ctx);
                ForwardingService.openCallSettings();
              },
              icon: const Icon(Icons.settings_phone_rounded),
              label: const Text('Open Call Settings'),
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
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
        children: [
          Card(
            child: ListTile(
              leading: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.asset(
                  'assets/images/app_logo.png',
                  width: 44,
                  height: 44,
                  fit: BoxFit.cover,
                ),
              ),
              title: Text(
                _profile?.fullName.isNotEmpty == true
                    ? _profile!.fullName
                    : (user?.email ?? 'Signed in user'),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                user?.email ??
                    (_profile?.dpdpConsentAcceptedAt != null
                        ? 'Consent accepted ${DateFormat.yMMMd().format(_profile!.dpdpConsentAcceptedAt!)}'
                        : 'Telugu AI Call Assistant'),
              ),
            ),
          ),

          const SizedBox(height: 12),

          // International Roaming Warning
          Card(
            color: Colors.orange.shade50,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: Colors.orange.shade200),
            ),
            child: const ListTile(
              leading: Icon(Icons.flight_takeoff_rounded, color: Colors.deepOrange),
              title: Text(
                'International Travel Warning',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                'Turn off conditional call forwarding before flying abroad so Indian carriers do not bill double roaming legs.',
              ),
            ),
          ),

          const SizedBox(height: 12),

          Card(
            child: Column(
              children: [
                ListTile(
                  leading: Icon(
                    pushReady
                        ? Icons.notifications_active_rounded
                        : Icons.notifications_off_outlined,
                    color: pushReady ? Colors.green : Colors.orange,
                  ),
                  title: const Text('Push Notifications'),
                  subtitle: Text(
                    pushReady
                        ? 'Firebase Cloud Messaging connected'
                        : (widget.pushService.initError ?? 'Not configured'),
                  ),
                  trailing: TextButton(
                    onPressed: ForwardingService.openAppNotificationSettings,
                    child: const Text('Channels'),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.battery_saver_rounded),
                  title: const Text('Keep Urgent Alerts Instant'),
                  subtitle: const Text(
                    'On Xiaomi, Vivo, Oppo & Samsung phones, allow Unrestricted battery so alerts are not delayed.',
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: ForwardingService.openBatteryOptimizationSettings,
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.phone_disabled_rounded),
                  title: const Text('How to Turn Off Call Forwarding'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: _showTurnOffForwardingSheet,
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.cleaning_services_outlined),
                  title: const Text('Clear Cached Call Audio'),
                  subtitle: const Text('Removes temporary downloaded WAV files'),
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

          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.privacy_tip_outlined),
                  title: const Text('Privacy & Data Retention'),
                  subtitle: const Text(
                    'Callers hear an AI & recording disclosure. App data is isolated with Postgres Row-Level Security; Sarvam retention follows workspace settings.',
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.logout_rounded),
                  title: const Text('Sign Out'),
                  onTap: _busy ? null : _signOut,
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(
                    Icons.delete_forever_rounded,
                    color: AppTheme.urgentRed,
                  ),
                  title: const Text(
                    'Delete Account & All Data',
                    style: TextStyle(
                      color: AppTheme.urgentRed,
                      fontWeight: FontWeight.w600,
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
