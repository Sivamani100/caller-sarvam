import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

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
    _notifSub = widget.pushService.openedInteractionStream.listen(_openByInteraction);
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
        onOpenSetup: () => setState(() => _index = 3),
      ),
      OutboundScreen(
        outboundRepo: _outboundRepo,
        assistantRepo: widget.assistantRepo,
        onOpenSetup: () => setState(() => _index = 3),
      ),
      AssistantScreen(assistantRepo: widget.assistantRepo),
      SetupScreen(assistantRepo: widget.assistantRepo),
      SettingsScreen(
        authService: widget.authService,
        assistantRepo: widget.assistantRepo,
        callRepo: widget.callRepo,
        pushService: widget.pushService,
      ),
    ];

    return Scaffold(
      body: IndexedStack(index: _index, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.call_received_outlined),
            selectedIcon: Icon(Icons.call_received_rounded),
            label: 'Calls',
          ),
          const NavigationDestination(
            icon: Icon(Icons.outbound_outlined),
            selectedIcon: Icon(Icons.outbound_rounded),
            label: 'Dial AI',
          ),
          const NavigationDestination(
            icon: Icon(Icons.smart_toy_outlined),
            selectedIcon: Icon(Icons.smart_toy_rounded),
            label: 'Assistant',
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: !_setupVerified,
              child: const Icon(Icons.phonelink_setup_outlined),
            ),
            selectedIcon: const Icon(Icons.phonelink_setup_rounded),
            label: 'Setup',
          ),
          const NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings_rounded),
            label: 'Settings',
          ),
        ],
      ),
    );
  }
}
