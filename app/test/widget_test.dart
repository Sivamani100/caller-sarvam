import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:telugu_call_assistant/core/callback_time_parser.dart';
import 'package:telugu_call_assistant/core/phone_utils.dart';
import 'package:telugu_call_assistant/core/theme.dart';
import 'package:telugu_call_assistant/models/assistant_config.dart';
import 'package:telugu_call_assistant/models/call_record.dart';
import 'package:telugu_call_assistant/models/known_caller.dart';
import 'package:telugu_call_assistant/models/number_config.dart';
import 'package:telugu_call_assistant/models/outbound_call.dart';
import 'package:telugu_call_assistant/models/setup_status.dart';
import 'package:telugu_call_assistant/models/user_profile.dart';
import 'package:telugu_call_assistant/screens/assistant_screen.dart';
import 'package:telugu_call_assistant/screens/home_screen.dart';
import 'package:telugu_call_assistant/screens/main_shell.dart';
import 'package:telugu_call_assistant/screens/outbound_screen.dart';
import 'package:telugu_call_assistant/screens/settings_screen.dart';
import 'package:telugu_call_assistant/screens/setup_screen.dart';
import 'package:telugu_call_assistant/services/assistant_repository.dart';
import 'package:telugu_call_assistant/services/auth_service.dart';
import 'package:telugu_call_assistant/services/call_repository.dart';
import 'package:telugu_call_assistant/services/outbound_repository.dart';
import 'package:telugu_call_assistant/services/push_service.dart';

class _FakeAssistantRepo extends AssistantRepository {
  _FakeAssistantRepo({
    this.throwOnLoad = false,
    this.carrier = 'jio',
    this.sarvamReady = false,
    this.connectionId,
  }) : super(
          SupabaseClient(
            'https://example.supabase.co',
            'anon-key',
            authOptions: const AuthClientOptions(autoRefreshToken: false),
          ),
        );

  final bool throwOnLoad;
  final String? carrier;
  final bool sarvamReady;
  final String? connectionId;

  @override
  Future<NumberConfig?> fetchNumberConfig() async {
    if (throwOnLoad) {
      throw Exception('Simulated offline error');
    }
    return NumberConfig(
      id: 'n1',
      userId: 'u1',
      aiNumber: '+917965865618',
      ownNumber: '+919876543210',
      carrier: carrier,
      status: 'pending_verification',
    );
  }

  @override
  Future<NumberConfig?> ensureDefaultSetup() async => fetchNumberConfig();

  @override
  Future<SetupDiagnostics> checkSetupStatus() async {
    return SetupDiagnostics(
      number: await fetchNumberConfig(),
      sarvam: SarvamLineStatus(
        ready: sarvamReady,
        deploymentFound: sarvamReady,
        deploymentStatus: sarvamReady ? 'active' : 'missing',
        appId: 'Conversatio-136ac491-e406',
        appVersion: 2,
        connectionId: connectionId,
      ),
    );
  }

  @override
  Stream<NumberConfig?> watchNumberConfig() => const Stream.empty();

  @override
  Future<AssistantConfig?> fetchAssistant() async {
    return AssistantConfig(
      id: 'a1',
      userId: 'u1',
      sarvamAppId: 'Conversatio-136ac491-e406',
      sarvamAppVersion: 2,
      sarvamConnectionId: connectionId,
      ownerDisplayName: 'Siva',
      greetingTemplate: 'నమస్కారం! నేను {owner_name} గారి AI అసిస్టెంట్‌ని.',
      statusNote: 'In class till 4',
      allowedInfo: '',
      preferredLanguage: 'te-IN',
      summaryLanguage: 'en',
      isActive: true,
    );
  }

  @override
  Stream<AssistantConfig?> watchAssistant() => const Stream.empty();

  @override
  Future<List<KnownCaller>> fetchKnownCallers() async => const [];

  @override
  Future<UserProfile?> fetchProfile() async => const UserProfile(
        id: 'u1',
        fullName: 'Siva',
        email: 'siva@example.com',
      );
}

class _FakeCallRepo extends CallRepository {
  _FakeCallRepo({this.calls = const []})
      : super(
          SupabaseClient(
            'https://example.supabase.co',
            'anon-key',
            authOptions: const AuthClientOptions(autoRefreshToken: false),
          ),
        );

  final List<CallRecord> calls;

  @override
  Stream<List<CallRecord>> watchRecentCalls({int limit = 50}) =>
      Stream.value(calls);
}

class _FakeAuthService extends AuthService {
  _FakeAuthService()
      : super(
          SupabaseClient(
            'https://example.supabase.co',
            'anon-key',
            authOptions: const AuthClientOptions(autoRefreshToken: false),
          ),
        );

  @override
  User? get currentUser => null;
}

class _FakePushService extends PushService {
  _FakePushService()
      : super(
          SupabaseClient(
            'https://example.supabase.co',
            'anon-key',
            authOptions: const AuthClientOptions(autoRefreshToken: false),
          ),
        );
}

class _FakeOutboundRepo extends OutboundRepository {
  _FakeOutboundRepo()
    : super(
        SupabaseClient(
          'https://example.supabase.co',
          'anon-key',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        ),
      );

  @override
  Stream<List<OutboundCallRecord>> watchQueue() {
    return Stream.value([
      OutboundCallRecord(
        id: 'o1',
        userId: 'u1',
        phoneNumber: '+919876543210',
        contactName: 'Ramesh',
        purpose: 'Confirm parcel',
        status: 'queued',
        createdAt: DateTime.now(),
      ),
    ]);
  }
}

void main() {
  group('PhoneUtils', () {
    test('normalizes 10-digit Indian mobile numbers to E.164', () {
      expect(PhoneUtils.normalizeIndianPhone('9876543210'), '+919876543210');
      expect(PhoneUtils.normalizeIndianPhone('09876543210'), '+919876543210');
      expect(PhoneUtils.normalizeIndianPhone('919876543210'), '+919876543210');
      expect(
        PhoneUtils.normalizeIndianPhone('+91 98765-43210'),
        '+919876543210',
      );
    });

    test('normalizes 080 / 079 landline DIDs', () {
      expect(PhoneUtils.normalizeIndianPhone('08041234567'), '+918041234567');
      expect(PhoneUtils.normalizeIndianPhone('+918041234567'), '+918041234567');
    });

    test('formats E.164 Indian numbers for display', () {
      expect(PhoneUtils.formatDisplay('+919876543210'), '+91 98765 43210');
      expect(PhoneUtils.formatDisplay(null), 'Unknown number');
    });

    test('returns null for withheld or invalid numbers', () {
      expect(PhoneUtils.normalizeIndianPhone('Anonymous'), isNull);
      expect(PhoneUtils.normalizeIndianPhone('unknown'), isNull);
      expect(PhoneUtils.normalizeIndianPhone('123'), isNull);
      expect(PhoneUtils.normalizeIndianPhone(''), isNull);
    });
  });

  group('Models', () {
    test('NumberConfig tracks verification state', () {
      final unverified = NumberConfig.fromMap({
        'id': 'n1',
        'user_id': 'u1',
        'ai_number': '+918040000000',
        'status': 'pending_verification',
      });
      expect(unverified.isVerified, isFalse);

      final verified = NumberConfig.fromMap({
        'id': 'n1',
        'user_id': 'u1',
        'ai_number': '+918040000000',
        'status': 'active',
        'forwarding_verified_at': '2026-12-30T10:00:00Z',
      });
      expect(verified.isVerified, isTrue);
    });
    test('AssistantConfig expires status_note when statusExpiresAt is past', () {
      final expired = AssistantConfig.fromMap({
        'id': '1',
        'user_id': 'u1',
        'status_note': 'In class till 4',
        'status_expires_at':
            DateTime.now().subtract(const Duration(minutes: 5)).toIso8601String(),
      });
      expect(expired.hasActiveStatus, isFalse);
      expect(expired.effectiveStatusNote, isEmpty);

      final active = AssistantConfig.fromMap({
        'id': '1',
        'user_id': 'u1',
        'status_note': 'In class till 4',
        'status_expires_at':
            DateTime.now().add(const Duration(minutes: 30)).toIso8601String(),
      });
      expect(active.hasActiveStatus, isTrue);
      expect(active.effectiveStatusNote, 'In class till 4');
    });

    test('CallRecord parses transcript turns and display properties', () {
      final record = CallRecord.fromMap({
        'id': 'c1',
        'user_id': 'u1',
        'interaction_id': '20261230/abc',
        'agent_id': 'agent-1',
        'caller_number': '+919876543210',
        'caller_name': 'Courier',
        'start_time': '2026-12-30T10:00:00Z',
        'duration_seconds': 42,
        'billed_minutes': 1,
        'urgency': 'urgent',
        'summary': 'Parcel delivery at gate before 5 PM.',
        'transcript': [
          {
            'role': 'agent',
            'text': 'నమస్కారం! చెప్పండి ఏ విషయం?',
            'en_text': 'Hello! What is this about?',
          },
          {
            'role': 'caller',
            'text': 'Parcel undi gate daggara.',
          },
        ],
      });

      expect(record.isUrgent, isTrue);
      expect(record.displayTitle, 'Courier');
      expect(record.transcript.length, 2);
      expect(record.transcript.first.isAgent, isTrue);
      expect(record.transcript.last.isAgent, isFalse);

      final unknownNamed = CallRecord.fromMap({
        'id': 'c2',
        'user_id': 'u1',
        'interaction_id': '20261230/def',
        'agent_id': 'agent-1',
        'caller_number': '+918309522465',
        'caller_name': 'Unknown',
        'start_time': '2026-12-30T10:00:00Z',
        'duration_seconds': 21,
        'urgency': 'normal',
      });
      expect(unknownNamed.displayTitle, '+91 83095 22465');
    });
  });

  group('CallbackTimeParser', () {
    test('parses natural callback phrases into future meeting times and 5-min alarms', () {
      final ref = DateTime(2026, 12, 30, 18, 0);

      final tomorrow11am = CallbackTimeParser.resolveMeetingTime(
        callbackTime: 'Tomorrow 11 AM',
        referenceTime: ref,
      );
      expect(tomorrow11am, DateTime(2026, 12, 31, 11, 0));
      final alarm11am = CallbackTimeParser.computeAlarmTime(
        tomorrow11am!,
        now: ref,
      );
      expect(alarm11am, DateTime(2026, 12, 31, 10, 55));

      final rel = CallbackTimeParser.resolveMeetingTime(
        callbackTime: 'In 30 minutes',
        referenceTime: ref,
      );
      expect(rel, DateTime(2026, 12, 30, 18, 30));
      expect(
        CallbackTimeParser.computeAlarmTime(rel!, now: ref),
        DateTime(2026, 12, 30, 18, 25),
      );

      final urgentSoon = DateTime(2026, 12, 30, 18, 3);
      final graceAlarm = CallbackTimeParser.computeAlarmTime(
        urgentSoon,
        now: ref,
      );
      expect(graceAlarm, isNotNull);
      expect(graceAlarm!.isAfter(ref), isTrue);

      final pastMeeting = DateTime(2026, 12, 30, 17, 45);
      expect(
        CallbackTimeParser.computeAlarmTime(pastMeeting, now: ref),
        isNull,
      );
    });
  });

  group('Screen layout regression tests', () {
    testWidgets('SetupScreen renders completely with AppTheme.light without layout errors', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: SetupScreen(
            assistantRepo: _FakeAssistantRepo(carrier: 'unexpected_value'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Call Forwarding Setup'), findsOneWidget);
      expect(find.text('Sarvam Line: NOT DEPLOYED'), findsOneWidget);
      expect(find.text('Check Now'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('+917965865618'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('+917965865618'), findsOneWidget);
      expect(find.text('Copy'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Open Call Settings'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Open Call Settings'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Test My Setup'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Test My Setup'), findsOneWidget);
    });

    testWidgets('SetupScreen stays usable and never goes blank when load throws', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: SetupScreen(
            assistantRepo: _FakeAssistantRepo(throwOnLoad: true),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Could not sync saved setup'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('+917965865618'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('+917965865618'), findsOneWidget);
    });

    testWidgets('OutboundScreen renders queue and Start Calling CTA cleanly', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: OutboundScreen(
            outboundRepo: _FakeOutboundRepo(),
            assistantRepo: _FakeAssistantRepo(
              sarvamReady: true,
              connectionId: 'conn-123',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('AI Outbound Calls'), findsOneWidget);
      expect(find.text('Add Number(s) to Queue'), findsOneWidget);
      expect(find.text('Start Calling (1)'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Ramesh (+91 98765 43210)'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Ramesh (+91 98765 43210)'), findsOneWidget);
    });

    testWidgets('AssistantScreen renders completely without Row button crash', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: AssistantScreen(assistantRepo: _FakeAssistantRepo()),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('AI Assistant'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Save Assistant Settings'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Save Assistant Settings'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Add'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Add'), findsOneWidget);
    });

    testWidgets('SettingsScreen renders cleanly without Material or layout errors', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: SettingsScreen(
            authService: _FakeAuthService(),
            assistantRepo: _FakeAssistantRepo(),
            callRepo: _FakeCallRepo(),
            pushService: _FakePushService(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Settings'), findsOneWidget);
      expect(find.text('AI Voice & Saved Callers'), findsOneWidget);
    });

    testWidgets('MainShell shows only 4 bottom nav destinations without Assistant tab', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: MainShell(
            authService: _FakeAuthService(),
            assistantRepo: _FakeAssistantRepo(),
            callRepo: _FakeCallRepo(),
            outboundRepo: _FakeOutboundRepo(),
            pushService: _FakePushService(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final navFinder = find.byType(NavigationBar);
      expect(navFinder, findsOneWidget);
      final nav = tester.widget<NavigationBar>(navFinder);
      expect(nav.destinations.length, 4);
      expect(
        find.descendant(of: navFinder, matching: find.text('Calls')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: navFinder, matching: find.text('Dial AI')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: navFinder, matching: find.text('Setup')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: navFinder, matching: find.text('Settings')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: navFinder, matching: find.text('Assistant')),
        findsNothing,
      );
      expect(find.text('AI Voice'), findsOneWidget);
    });

    testWidgets('HomeScreen renders dark stats strip and live filter counts', (
      tester,
    ) async {
      final futureCallback = DateTime.now().add(const Duration(hours: 2));
      final sampleCalls = [
        CallRecord.fromMap({
          'id': 'c-urgent',
          'user_id': 'u1',
          'interaction_id': '20261230/u1',
          'agent_id': 'agent-1',
          'caller_number': '+919876543210',
          'caller_name': 'Kiran',
          'start_time': DateTime.now().toIso8601String(),
          'duration_seconds': 55,
          'billed_minutes': 1,
          'urgency': 'urgent',
          'reason': 'Needs custom billing software',
          'callback_time': 'In 2 hours',
          'callback_at': futureCallback.toUtc().toIso8601String(),
          'summary': 'Kiran asked for billing software callback.',
          'is_read': false,
        }),
        CallRecord.fromMap({
          'id': 'c-spam',
          'user_id': 'u1',
          'interaction_id': '20261230/u2',
          'agent_id': 'agent-1',
          'caller_number': '+919111122222',
          'start_time': DateTime.now().toIso8601String(),
          'duration_seconds': 18,
          'billed_minutes': 1,
          'urgency': 'spam',
          'summary': 'Credit card promo',
          'is_read': true,
        }),
      ];

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: HomeScreen(
            callRepo: _FakeCallRepo(calls: sampleCalls),
            assistantRepo: _FakeAssistantRepo(sarvamReady: true),
            onOpenSetup: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Unread'), findsOneWidget);
      expect(find.text('Alarms'), findsOneWidget);
      expect(find.text('Month'), findsOneWidget);
      expect(find.text('Inbox (1)'), findsOneWidget);
      expect(find.text('Urgent (1)'), findsOneWidget);
      expect(find.text('Spam (1)'), findsOneWidget);
      expect(find.text('Urgent Attention (1)'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Today (1)'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Today (1)'), findsOneWidget);
      expect(find.text('Kiran'), findsAtLeastNWidgets(1));
    });
  });
}
