import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/theme.dart';
import '../models/user_profile.dart';
import '../services/assistant_repository.dart';
import '../services/auth_service.dart';
import '../services/call_repository.dart';
import '../services/outbound_repository.dart';
import '../services/push_service.dart';
import '../widgets/ui_kit.dart';
import 'login_screen.dart';
import 'main_shell.dart';

class AuthGate extends StatefulWidget {
  const AuthGate({
    super.key,
    required this.authService,
    required this.assistantRepo,
    required this.callRepo,
    required this.pushService,
    this.outboundRepo,
  });

  final AuthService authService;
  final AssistantRepository assistantRepo;
  final CallRepository callRepo;
  final PushService pushService;
  final OutboundRepository? outboundRepo;

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  String? _lastSyncedUserId;
  Future<UserProfile?>? _profileFuture;

  void _ensureSessionBootstrap(Session? session) {
    final uid = session?.user.id;
    if (uid == null) {
      _lastSyncedUserId = null;
      _profileFuture = null;
      return;
    }

    if (_lastSyncedUserId != uid) {
      _lastSyncedUserId = uid;
      widget.pushService.syncCurrentUserToken();
      _profileFuture = widget.assistantRepo.fetchProfile();
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<AuthState>(
      stream: widget.authService.onAuthStateChange,
      initialData: AuthState(
        AuthChangeEvent.initialSession,
        widget.authService.currentSession,
      ),
      builder: (context, snapshot) {
        final session = snapshot.data?.session ?? widget.authService.currentSession;
        _ensureSessionBootstrap(session);

        if (session == null) {
          return LoginScreen(authService: widget.authService);
        }

        return FutureBuilder<UserProfile?>(
          future: _profileFuture,
          builder: (context, profSnap) {
            if (profSnap.connectionState == ConnectionState.waiting &&
                !profSnap.hasData) {
              return const Scaffold(
                body: Center(child: CircularProgressIndicator()),
              );
            }

            final profile = profSnap.data;
            if (profile == null || profile.dpdpConsentAcceptedAt == null) {
              return _DpdpConsentScreen(
                onAccept: () async {
                  await widget.authService.acceptDpdpConsent();
                  if (mounted) {
                    setState(() {
                      _profileFuture = widget.assistantRepo.fetchProfile();
                    });
                  }
                },
                onSignOut: () => widget.authService.signOut(
                  activeFcmToken: widget.pushService.currentToken,
                ),
              );
            }

            return MainShell(
              authService: widget.authService,
              assistantRepo: widget.assistantRepo,
              callRepo: widget.callRepo,
              outboundRepo: widget.outboundRepo,
              pushService: widget.pushService,
            );
          },
        );
      },
    );
  }
}

class _DpdpConsentScreen extends StatefulWidget {
  const _DpdpConsentScreen({
    required this.onAccept,
    required this.onSignOut,
  });

  final Future<void> Function() onAccept;
  final Future<void> Function() onSignOut;

  @override
  State<_DpdpConsentScreen> createState() => _DpdpConsentScreenState();
}

class _DpdpConsentScreenState extends State<_DpdpConsentScreen> {
  bool _saving = false;
  bool _checked = false;

  Future<void> _submit() async {
    setState(() => _saving = true);
    try {
      await widget.onAccept();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error saving consent: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Privacy & Call Notice'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: TextButton.icon(
              onPressed: _saving ? null : widget.onSignOut,
              icon: const Icon(LucideIcons.logOut, size: 16),
              label: const Text('Sign out'),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppCard(
                color: AppTheme.tealBg,
                borderColor: AppTheme.tealBorder,
                child: Row(
                  children: [
                    const AppIconBadge(
                      icon: LucideIcons.shieldCheck,
                      color: AppTheme.primaryTeal,
                      backgroundColor: AppTheme.cardSurface,
                      size: 46,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Before you start forwarding calls',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Transparent disclosure & user control',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              const AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _ConsentPoint(
                      icon: LucideIcons.mic,
                      color: AppTheme.primaryTeal,
                      text:
                          'Every caller hears an opening announcement in Telugu stating this is your AI assistant and that the call is recorded.',
                    ),
                    SizedBox(height: 14),
                    _ConsentPoint(
                      icon: LucideIcons.shieldCheck,
                      color: AppTheme.brandBlue,
                      text:
                          'Audio, transcripts, and caller details are processed by Sarvam AI Voice Agents and stored privately in your account.',
                    ),
                    SizedBox(height: 14),
                    _ConsentPoint(
                      icon: LucideIcons.alertCircle,
                      color: AppTheme.spamAmber,
                      text:
                          'Never place OTPs, PINs, passwords, or private bank details in your Allowed Info.',
                    ),
                    SizedBox(height: 14),
                    _ConsentPoint(
                      icon: LucideIcons.trash2,
                      color: AppTheme.urgentRed,
                      text:
                          'You can delete individual calls or erase your entire account anytime from Settings.',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              AppCard(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                radius: 20,
                onTap: () => setState(() => _checked = !_checked),
                child: Row(
                  children: [
                    Checkbox(
                      value: _checked,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(6),
                      ),
                      onChanged: (v) => setState(() => _checked = v ?? false),
                    ),
                    const SizedBox(width: 6),
                    const Expanded(
                      child: Text(
                        'I understand and consent to AI call screening, recording disclosure, and summary storage.',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 13.5,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: (!_checked || _saving) ? null : _submit,
                  icon: const Icon(LucideIcons.checkCircle2, size: 18),
                  label: Text(_saving ? 'Saving...' : 'Accept & Continue'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ConsentPoint extends StatelessWidget {
  const _ConsentPoint({
    required this.icon,
    required this.color,
    required this.text,
  });

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppIconBadge(icon: icon, color: color, size: 34, iconSize: 17, radius: 11),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(fontSize: 13.5, height: 1.4),
          ),
        ),
      ],
    );
  }
}
