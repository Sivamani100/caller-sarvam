import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/app_config.dart';
import 'core/theme.dart';
import 'screens/auth_gate.dart';
import 'services/assistant_repository.dart';
import 'services/auth_service.dart';
import 'services/call_repository.dart';
import 'services/outbound_repository.dart';
import 'services/push_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Supabase.initialize(
    url: AppConfig.supabaseUrl,
    publishableKey: AppConfig.supabasePublishableKey,
  );

  final client = Supabase.instance.client;
  final pushService = PushService(client);
  await pushService.initialize();

  runApp(
    TeluguCallAssistantApp(
      authService: AuthService(client),
      assistantRepo: AssistantRepository(client),
      callRepo: CallRepository(client),
      outboundRepo: OutboundRepository(client),
      pushService: pushService,
    ),
  );
}

class TeluguCallAssistantApp extends StatelessWidget {
  const TeluguCallAssistantApp({
    super.key,
    required this.authService,
    required this.assistantRepo,
    required this.callRepo,
    required this.outboundRepo,
    required this.pushService,
  });

  final AuthService authService;
  final AssistantRepository assistantRepo;
  final CallRepository callRepo;
  final OutboundRepository outboundRepo;
  final PushService pushService;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Telugu AI Call Assistant',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark(),
      darkTheme: AppTheme.dark(),
      themeMode: ThemeMode.dark,
      home: AuthGate(
        authService: authService,
        assistantRepo: assistantRepo,
        callRepo: callRepo,
        outboundRepo: outboundRepo,
        pushService: pushService,
      ),
    );
  }
}
