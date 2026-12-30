import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/theme.dart';
import '../models/number_config.dart';
import '../services/assistant_repository.dart';
import '../services/auth_service.dart';
import '../services/call_repository.dart';
import '../services/outbound_repository.dart';
import '../services/push_service.dart';
import 'assistant_screen.dart';
import 'call_details_screen.dart';
import 'home_screen.dart';
import 'outbound_screen.dart';
import 'settings_screen.dart';
import 'setup_screen.dart';

class MainShell extends StatefulWidget {
  const MainShell({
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
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _index = 0;
  late final OutboundRepository _outboundRepo;
  StreamSubscription<String>? _notifSub;
  StreamSubscription<NumberConfig?>? _numberSub;
  bool _setupVerified = true;

  @override
  void initState() {
    super.initState();
    _outboundRepo =
        widget.outboundRepo ?? OutboundRepository(Supabase.instance.client);
    widget.assistantRepo.ensureDefaultSetup().catchError((_) => null);
    _notifSub =
        widget.pushService.openedInteractionStream.listen(_openByInteraction);
    _numberSub = widget.assistantRepo.watchNumberConfig().listen((numCfg) {
      if (mounted) {
        setState(() {
          _setupVerified = numCfg?.isVerified ?? false;
        });
      }
    });
  }

  Future<void> _openByInteraction(String interactionId) async {
    try {
      final call = await widget.callRepo.fetchByInteractionId(interactionId);
      if (call != null && mounted) {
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
    } catch (_) {}
  }

  void _openAssistantScreen() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AssistantScreen(assistantRepo: widget.assistantRepo),
      ),
    );
  }

  @override
  void dispose() {
    _notifSub?.cancel();
    _numberSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      HomeScreen(
        callRepo: widget.callRepo,
        assistantRepo: widget.assistantRepo,
        onOpenSetup: () => setState(() => _index = 2),
        onOpenAssistant: _openAssistantScreen,
      ),
      OutboundScreen(
        outboundRepo: _outboundRepo,
        assistantRepo: widget.assistantRepo,
        onOpenSetup: () => setState(() => _index = 2),
      ),
      SetupScreen(assistantRepo: widget.assistantRepo),
      SettingsScreen(
        authService: widget.authService,
        assistantRepo: widget.assistantRepo,
        callRepo: widget.callRepo,
        pushService: widget.pushService,
        onOpenAssistant: _openAssistantScreen,
      ),
    ];

    final activeIndicatorColor = switch (_index) {
      0 => AppTheme.tealBg,
      1 => AppTheme.brandBlueBg,
      2 => _setupVerified ? AppTheme.successBg : AppTheme.amberBg,
      _ => AppTheme.violetBg,
    };

    return Scaffold(
      body: IndexedStack(index: _index, children: pages),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          border: Border(top: BorderSide(color: AppTheme.borderLight)),
        ),
        clipBehavior: Clip.antiAlias,
        child: NavigationBarTheme(
          data: Theme.of(context).navigationBarTheme.copyWith(
                indicatorColor: activeIndicatorColor,
              ),
          child: NavigationBar(
            selectedIndex: _index,
            onDestinationSelected: (i) => setState(() => _index = i),
            destinations: [
              const NavigationDestination(
                icon: Icon(LucideIcons.phoneIncoming, color: AppTheme.inkMuted),
                selectedIcon: Icon(
                  LucideIcons.phoneIncoming,
                  color: AppTheme.primaryTeal,
                ),
                label: 'Calls',
              ),
              const NavigationDestination(
                icon: Icon(LucideIcons.phoneOutgoing, color: AppTheme.inkMuted),
                selectedIcon: Icon(
                  LucideIcons.phoneOutgoing,
                  color: AppTheme.brandBlue,
                ),
                label: 'Dial AI',
              ),
              NavigationDestination(
                icon: Badge(
                  isLabelVisible: !_setupVerified,
                  backgroundColor: AppTheme.spamAmber,
                  child: const Icon(
                    LucideIcons.smartphone,
                    color: AppTheme.inkMuted,
                  ),
                ),
                selectedIcon: Badge(
                  isLabelVisible: !_setupVerified,
                  backgroundColor: AppTheme.spamAmber,
                  child: Icon(
                    LucideIcons.smartphone,
                    color: _setupVerified
                        ? AppTheme.successGreen
                        : AppTheme.spamAmber,
                  ),
                ),
                label: 'Setup',
              ),
              const NavigationDestination(
                icon: Icon(
                  LucideIcons.slidersHorizontal,
                  color: AppTheme.inkMuted,
                ),
                selectedIcon: Icon(
                  LucideIcons.slidersHorizontal,
                  color: AppTheme.violet,
                ),
                label: 'Settings',
              ),
            ],
          ),
        ),
      ),
    );
  }
}
