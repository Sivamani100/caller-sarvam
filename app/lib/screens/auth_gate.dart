import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/user_profile.dart';
import '../services/assistant_repository.dart';
import '../services/auth_service.dart';
import '../services/call_repository.dart';
import '../services/outbound_repository.dart';
import '../services/push_service.dart';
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
        title: const Text('Privacy & Call Recording Notice'),
        actions: [
          TextButton(
            onPressed: _saving ? null : widget.onSignOut,
            child: const Text('Sign out'),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Before you start forwarding calls',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      '• Every caller hears an opening announcement in Telugu stating this is your AI assistant and that the call is recorded.\n\n'
                      '• Audio, transcripts, and caller details are processed by Sarvam AI Voice Agents and stored in your private Supabase account (protected by row-level security).\n\n'
                      '• Never place OTPs, PINs, passwords, or private bank details in your Allowed Info.\n\n'
                      '• Under India’s DPDP framework, you can delete individual calls or erase your entire account anytime from Settings.',
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            CheckboxListTile(
              value: _checked,
              onChanged: (v) => setState(() => _checked = v ?? false),
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'I understand and consent to AI call screening, recording disclosure, and summary storage.',
              ),
            ),
            const Spacer(),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: (!_checked || _saving) ? null : _submit,
                child: Text(_saving ? 'Saving...' : 'Accept & Continue'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
