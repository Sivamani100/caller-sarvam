import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../core/app_config.dart';
import '../core/phone_utils.dart';
import '../core/theme.dart';
import '../models/number_config.dart';
import '../models/setup_status.dart';
import '../services/assistant_repository.dart';
import '../services/forwarding_service.dart';
import '../widgets/ui_kit.dart';

class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key, required this.assistantRepo});

  final AssistantRepository assistantRepo;

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  final _aiNumberCtrl = TextEditingController(text: AppConfig.defaultAiNumber);
  final _ownNumberCtrl = TextEditingController();
  final _connectionIdCtrl = TextEditingController();
  final _appVersionCtrl = TextEditingController(text: '3');

  static const List<String> _validCarriers = [
    'jio',
    'airtel',
    'vi',
    'bsnl',
    'other',
  ];

  static String normalizeCarrier(String? raw) {
    final cleaned = raw?.trim().toLowerCase() ?? 'jio';
    return _validCarriers.contains(cleaned) ? cleaned : 'jio';
  }

  String _carrier = 'jio';
  bool _loading = true;
  bool _checking = false;
  bool _saving = false;
  bool _activatingSarvam = false;
  bool _testing = false;
  bool _showCustomAiNumber = false;
  bool _showActivateSarvam = false;
  int _testSecondsLeft = 0;

  String? _loadError;
  String? _testNotice;
  NumberConfig? _numberConfig;
  SarvamLineStatus? _sarvamStatus;
  StreamSubscription<NumberConfig?>? _numberSub;
  Timer? _pollTimer;

  @override
  void initState() {
    super.initState();
    _loadInitial();
    _numberSub = widget.assistantRepo.watchNumberConfig().listen((cfg) {
      if (mounted && cfg != null) {
        setState(() {
          _numberConfig = cfg;
          _aiNumberCtrl.text = cfg.aiNumber;
          _carrier = normalizeCarrier(cfg.carrier);
          _loadError = null;
          if (cfg.isVerified && _testing) {
            _stopTesting(
              notice: 'Forwarding verified! Incoming calls route to your AI.',
            );
          }
        });
      }
    });
  }

  Future<void> _loadInitial() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _loadError = null;
      });
    }
    try {
      var numCfg = await widget.assistantRepo.fetchNumberConfig();
      numCfg ??= await widget.assistantRepo.ensureDefaultSetup();

      SetupDiagnostics? diag;
      try {
        diag = await widget.assistantRepo.checkSetupStatus();
      } catch (_) {}

      final resolvedNum = diag?.number ?? numCfg;
      if (mounted) {
        setState(() {
          _numberConfig = resolvedNum;
          _aiNumberCtrl.text =
              resolvedNum?.aiNumber ?? AppConfig.defaultAiNumber;
          _ownNumberCtrl.text = resolvedNum?.ownNumber ?? '';
          _carrier = normalizeCarrier(resolvedNum?.carrier);
          _sarvamStatus = diag?.sarvam;
          if (diag?.sarvam.connectionId != null &&
              diag!.sarvam.connectionId!.isNotEmpty) {
            _connectionIdCtrl.text = diag.sarvam.connectionId!;
          }
          if (diag != null) {
            _appVersionCtrl.text = '${diag.sarvam.appVersion}';
            _showActivateSarvam = !diag.sarvam.ready;
          }
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loadError = e.toString().replaceFirst('Exception: ', '');
          _loading = false;
        });
      }
    }
  }

  Future<void> _checkStatusNow() async {
    setState(() {
      _checking = true;
      _loadError = null;
    });
    try {
      final diag = await widget.assistantRepo.checkSetupStatus();
      if (!mounted) return;
      setState(() {
        if (diag.number != null) {
          _numberConfig = diag.number;
          _aiNumberCtrl.text = diag.number!.aiNumber;
          _carrier = normalizeCarrier(diag.number!.carrier);
        }
        _sarvamStatus = diag.sarvam;
        if (diag.sarvam.connectionId != null &&
            diag.sarvam.connectionId!.isNotEmpty) {
          _connectionIdCtrl.text = diag.sarvam.connectionId!;
        }
        if (diag.latestAudit?.status == 'test_rejected_direct_dial') {
          _testNotice =
              'Direct call to AI number detected. Dial your personal SIM (${_ownNumberCtrl.text.isEmpty ? "your mobile" : _ownNumberCtrl.text}) instead to test forwarding.';
        }
        if (diag.number?.isVerified == true && _testing) {
          _stopTesting(
            notice: 'Forwarding verified! Incoming calls route to your AI.',
          );
        }
      });
    } catch (e) {
      if (mounted) {
        setState(
          () => _loadError = e.toString().replaceFirst('Exception: ', ''),
        );
      }
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  String get _effectiveAiNumber =>
      PhoneUtils.normalizeIndianPhone(_aiNumberCtrl.text) ??
      _numberConfig?.aiNumber ??
      AppConfig.defaultAiNumber;

  Future<void> _saveNumbers() async {
    setState(() => _saving = true);
    try {
      final saved = await widget.assistantRepo.configureSetup(
        aiNumber: _effectiveAiNumber,
        ownNumber: _ownNumberCtrl.text,
        carrier: _carrier,
        sarvamConnectionId: _connectionIdCtrl.text.trim().isNotEmpty
            ? _connectionIdCtrl.text.trim()
            : null,
        sarvamAppVersion: int.tryParse(_appVersionCtrl.text.trim()),
      );
      if (mounted) {
        setState(() {
          _numberConfig = saved;
          _aiNumberCtrl.text = saved.aiNumber;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('SIM & Sarvam settings saved.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _activateSarvamDeployment() async {
    final connId = _connectionIdCtrl.text.trim();
    if (connId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Enter your connection_id from indus.sarvam.ai (Deploy -> Phone Numbers -> Sarvam Vobiz).',
          ),
        ),
      );
      return;
    }

    final version = int.tryParse(_appVersionCtrl.text.trim()) ?? 3;
    setState(() => _activatingSarvam = true);
    try {
      final status = await widget.assistantRepo.activateSarvamDeployment(
        connectionId: connId,
        appVersion: version < 1 ? 2 : version,
        aiNumber: _effectiveAiNumber,
      );
      if (!mounted) return;
      setState(() {
        _sarvamStatus = status;
        _showActivateSarvam = !status.ready;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            status.ready
                ? 'Sarvam AI Line is now ACTIVE 24/7 for $_effectiveAiNumber!'
                : 'Deployment saved (status: ${status.deploymentStatus}).',
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    } finally {
      if (mounted) setState(() => _activatingSarvam = false);
    }
  }

  Future<void> _copyAiNumber() async {
    final number = _effectiveAiNumber;
    await Clipboard.setData(ClipboardData(text: number));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Copied $number (with +91 prefix)')),
      );
    }
  }

  Future<void> _dialAiDirectly() async {
    final ok = await PhoneUtils.dialNumber(_effectiveAiNumber);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open Phone dialer.')),
      );
    }
  }

  Future<void> _openCallSettings() async {
    final opened = await ForwardingService.openCallSettings();
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Could not open Call Settings directly. Open Phone app -> Settings -> Call Forwarding.',
          ),
        ),
      );
    }
  }

  void _stopTesting({String? notice}) {
    _pollTimer?.cancel();
    _pollTimer = null;
    if (mounted) {
      setState(() {
        _testing = false;
        _testSecondsLeft = 0;
        if (notice != null) _testNotice = notice;
      });
    }
  }

  Future<void> _startVerificationTest() async {
    _pollTimer?.cancel();
    setState(() {
      _testing = true;
      _testSecondsLeft = 45;
      _testNotice = null;
    });

    try {
      final diag = await widget.assistantRepo.startForwardingTest(
        aiNumber: _effectiveAiNumber,
        ownNumber: _ownNumberCtrl.text,
        carrier: _carrier,
      );
      if (!mounted) return;
      setState(() {
        if (diag.number != null) {
          _numberConfig = diag.number;
        }
        _sarvamStatus = diag.sarvam;
      });

      if (!diag.sarvam.ready) {
        _stopTesting(
          notice:
              'Sarvam Inbound Deployment is NOT active for $_effectiveAiNumber yet. Activate the Sarvam AI line above first, otherwise forwarded calls say "Customer is busy".',
        );
        return;
      }

      if (diag.number?.isVerified == true) {
        _stopTesting(
          notice: 'Forwarding verified! Incoming calls route to your AI.',
        );
        return;
      }

      _pollTimer = Timer.periodic(const Duration(seconds: 2), (timer) async {
        if (!mounted) {
          timer.cancel();
          return;
        }
        final nextSec = _testSecondsLeft - 2;
        if (nextSec <= 0) {
          _stopTesting(
            notice:
                'No forwarded call arrived within 45s. Check: (1) Busy/Unanswered/Unreachable saved with +91, (2) Always Forward is OFF, (3) dial $_effectiveAiNumber directly first to verify voice.',
          );
          return;
        }
        setState(() => _testSecondsLeft = nextSec);

        try {
          final check = await widget.assistantRepo.checkSetupStatus();
          if (!mounted) return;
          if (check.number != null) {
            setState(() => _numberConfig = check.number);
          }
          if (check.latestAudit?.status == 'test_rejected_direct_dial') {
            _stopTesting(
              notice:
                  'You dialed $_effectiveAiNumber directly. To test forwarding, call your own SIM number from another phone and decline or miss it.',
            );
            return;
          }
          if (check.number?.isVerified == true) {
            _stopTesting(
              notice: 'Forwarding verified! Incoming calls route to your AI.',
            );
          }
        } catch (_) {}
      });
    } catch (e) {
      if (mounted) {
        _stopTesting();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _numberSub?.cancel();
    _aiNumberCtrl.dispose();
    _ownNumberCtrl.dispose();
    _connectionIdCtrl.dispose();
    _appVersionCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final verified = _numberConfig?.isVerified ?? false;
    final sarvamReady = _sarvamStatus?.ready ?? false;

    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final (heroBg, heroBorder, heroColor, heroIcon, heroTitle) =
        verified && sarvamReady
            ? (
                AppTheme.successBg,
                AppTheme.successBorder,
                AppTheme.successGreen,
                LucideIcons.checkCircle2,
                'AI Line & Forwarding Active',
              )
            : (_sarvamStatus != null && !sarvamReady)
                ? (
                    AppTheme.urgentBg,
                    AppTheme.urgentBorder,
                    AppTheme.urgentRed,
                    LucideIcons.alertCircle,
                    'AI Line Not Deployed on Sarvam Yet',
                  )
                : (
                    AppTheme.amberBg,
                    AppTheme.amberBorder,
                    AppTheme.spamAmber,
                    LucideIcons.clock,
                    'Forwarding Not Verified Yet',
                  );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Call Forwarding Setup'),
        actions: [
          AppHeaderIconButton(
            icon: LucideIcons.refreshCw,
            tooltip: 'Check status now',
            color: AppTheme.primaryTeal,
            loading: _checking,
            onPressed: _checkStatusNow,
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          if (_loadError != null) ...[
            AppCard(
              color: AppTheme.urgentBg,
              borderColor: AppTheme.urgentBorder,
              child: Row(
                children: [
                  const AppIconBadge(
                    icon: LucideIcons.alertCircle,
                    color: AppTheme.urgentRed,
                    backgroundColor: AppTheme.cardSurface,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Could not sync saved setup',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _loadError!,
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: AppTheme.inkSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: _loadInitial,
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],

          // Hero Status Overview Card
          AppCard(
            color: heroBg,
            borderColor: heroBorder,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    AppIconBadge(
                      icon: heroIcon,
                      color: heroColor,
                      backgroundColor: AppTheme.cardSurface,
                      size: 42,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        heroTitle,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 15.5,
                        ),
                      ),
                    ),
                    FilledButton.tonal(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 36),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 6,
                        ),
                        backgroundColor: AppTheme.cardSurface,
                        foregroundColor: heroColor,
                      ),
                      onPressed: _checking ? null : _checkStatusNow,
                      child: Text(_checking ? 'Checking...' : 'Check Now'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    StatusPill(
                      icon: sarvamReady
                          ? LucideIcons.checkCircle2
                          : LucideIcons.alertCircle,
                      color: _sarvamStatus == null
                          ? AppTheme.inkMuted
                          : sarvamReady
                              ? AppTheme.successGreen
                              : AppTheme.urgentRed,
                      backgroundColor: AppTheme.cardSurface,
                      borderColor: heroBorder,
                      label: _sarvamStatus == null
                          ? 'Sarvam Line: Unknown'
                          : sarvamReady
                              ? 'Sarvam Line: ACTIVE (v${_sarvamStatus!.appVersion})'
                              : 'Sarvam Line: NOT DEPLOYED',
                    ),
                    StatusPill(
                      icon: verified
                          ? LucideIcons.shieldCheck
                          : LucideIcons.clock,
                      color: verified
                          ? AppTheme.successGreen
                          : AppTheme.spamAmber,
                      backgroundColor: AppTheme.cardSurface,
                      borderColor: heroBorder,
                      label: verified
                          ? 'SIM Forwarding: VERIFIED'
                          : 'SIM Forwarding: NOT VERIFIED',
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  (_sarvamStatus != null && !sarvamReady)
                      ? 'Calls to $_effectiveAiNumber say "Customer is busy" until an Inbound Deployment is active on Sarvam.'
                      : verified && _numberConfig?.forwardingVerifiedAt != null
                          ? 'Verified on ${DateFormat('dd MMM, h:mm a').format(_numberConfig!.forwardingVerifiedAt!.toLocal())}.'
                          : 'Copy $_effectiveAiNumber, enable conditional forwarding in Call Settings, and test once from another phone.',
                  style: const TextStyle(
                    fontSize: 13,
                    color: AppTheme.inkSecondary,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      backgroundColor: AppTheme.cardSurface,
                      side: BorderSide(color: heroBorder),
                    ),
                    onPressed: _dialAiDirectly,
                    icon: const Icon(LucideIcons.phoneCall, size: 17),
                    label: Text('Dial $_effectiveAiNumber Directly to Test AI'),
                  ),
                ),
              ],
            ),
          ),

          if (_showActivateSarvam || (_sarvamStatus != null && !sarvamReady)) ...[
            const SizedBox(height: 12),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const AppIconBadge(
                        icon: LucideIcons.radio,
                        color: AppTheme.brandBlue,
                        size: 36,
                        iconSize: 17,
                      ),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'Activate AI Line on Sarvam (24/7)',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                          ),
                        ),
                      ),
                      if (sarvamReady)
                        IconButton(
                          onPressed: () =>
                              setState(() => _showActivateSarvam = false),
                          icon: const Icon(LucideIcons.x, size: 18),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Enter your Sarvam Vobiz connection ID and committed Telugu Agent version.',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: AppTheme.inkMuted,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _connectionIdCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Sarvam Vobiz Connection ID',
                      hintText: 'e.g. Sarvam-Vo-xxxxxxxx-xxxx',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _appVersionCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Committed Agent Version',
                      hintText: '3',
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed:
                          _activatingSarvam ? null : _activateSarvamDeployment,
                      icon: const Icon(LucideIcons.sparkles, size: 18),
                      label: Text(
                        _activatingSarvam
                            ? 'Activating...'
                            : 'Activate $_effectiveAiNumber on Sarvam',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 14),

          // Step 1: AI Assistant Number + SIM Details
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    StepNumberBadge(step: 1, color: AppTheme.primaryTeal),
                    SizedBox(width: 10),
                    Text(
                      'Your AI Assistant Number',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.tealBg,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: AppTheme.tealBorder),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Forward missed calls to:',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: AppTheme.primaryTeal,
                              ),
                            ),
                            const SizedBox(height: 3),
                            SelectableText(
                              _effectiveAiNumber,
                              style: const TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.2,
                                color: AppTheme.ink,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 42),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 10,
                          ),
                        ),
                        onPressed: _copyAiNumber,
                        icon: const Icon(LucideIcons.copy, size: 16),
                        label: const Text('Copy'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _ownNumberCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Your Personal SIM Number',
                    hintText: '+9198XXXXXXXX',
                    prefixIcon: Icon(LucideIcons.phone, size: 18),
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  key: ValueKey('carrier-$_carrier'),
                  initialValue: _carrier,
                  decoration: const InputDecoration(
                    labelText: 'SIM Carrier',
                    prefixIcon: Icon(LucideIcons.radio, size: 18),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'jio', child: Text('Reliance Jio')),
                    DropdownMenuItem(
                      value: 'airtel',
                      child: Text('Bharti Airtel'),
                    ),
                    DropdownMenuItem(
                      value: 'vi',
                      child: Text('Vi (Vodafone Idea)'),
                    ),
                    DropdownMenuItem(value: 'bsnl', child: Text('BSNL')),
                    DropdownMenuItem(value: 'other', child: Text('Other')),
                  ],
                  onChanged: (v) =>
                      setState(() => _carrier = normalizeCarrier(v)),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _saving ? null : _saveNumbers,
                    child: Text(_saving ? 'Saving...' : 'Save SIM Details'),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 14),

          // Step 2: Conditional Call Forwarding Checklist
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    StepNumberBadge(step: 2, color: AppTheme.brandBlue),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Enable Conditional Forwarding',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  'Paste $_effectiveAiNumber with +91 in Android Call Settings:',
                  style: const TextStyle(
                    color: AppTheme.inkSecondary,
                    fontSize: 13.5,
                  ),
                ),
                const SizedBox(height: 12),
                const _ForwardingRuleRow(
                  label: 'When busy',
                  badge: 'ON',
                  isOn: true,
                ),
                const SizedBox(height: 8),
                const _ForwardingRuleRow(
                  label: 'When unanswered',
                  badge: 'ON',
                  isOn: true,
                ),
                const SizedBox(height: 8),
                const _ForwardingRuleRow(
                  label: 'When unreachable',
                  badge: 'ON',
                  isOn: true,
                ),
                const SizedBox(height: 8),
                const _ForwardingRuleRow(
                  label: 'Always forward',
                  badge: 'KEEP OFF',
                  isOn: false,
                ),
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.brandBlueBg,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppTheme.brandBlueBorder),
                  ),
                  child: Text(
                    ForwardingService.carrierMenuHint(_carrier),
                    style: const TextStyle(
                      fontSize: 12.5,
                      height: 1.4,
                      color: AppTheme.ink,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _copyAiNumber,
                        icon: const Icon(LucideIcons.copy, size: 16),
                        label: const Text('Copy +91'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: AppTheme.btnBlue,
                        ),
                        onPressed: _openCallSettings,
                        icon: const Icon(LucideIcons.slidersHorizontal, size: 16),
                        label: const Text('Open Call Settings'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  shape: const Border(),
                  title: const Text(
                    'Phone Brand Menu Guide',
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                  ),
                  children: const [
                    Padding(
                      padding: EdgeInsets.only(bottom: 8),
                      child: Text(
                        '• Pixel / Nothing: Phone -> 3-dots -> Settings -> Calling accounts -> SIM -> Call forwarding.\n'
                        '• Samsung: Phone -> 3-dots -> Settings -> Supplementary services -> Call forwarding.\n'
                        '• Xiaomi / Redmi / POCO: Phone -> Settings -> Call forwarding settings -> SIM -> Voice.\n'
                        '• OnePlus / Oppo / Realme: Phone -> Settings -> Carrier call settings -> Call forwarding.',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: AppTheme.inkSecondary,
                          height: 1.45,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 14),

          // Step 3: Live Verification Test
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    StepNumberBadge(step: 3, color: AppTheme.violet),
                    SizedBox(width: 10),
                    Text(
                      'Test Forwarding Live',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const Text(
                  'Tap Test My Setup below, then call your personal SIM from a second phone and decline or let it ring out.',
                  style: TextStyle(
                    color: AppTheme.inkSecondary,
                    fontSize: 13.5,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 12),
                if (_testNotice != null) ...[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(13),
                    decoration: BoxDecoration(
                      color: verified ? AppTheme.successBg : AppTheme.amberBg,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: verified
                            ? AppTheme.successBorder
                            : AppTheme.amberBorder,
                      ),
                    ),
                    child: Text(
                      _testNotice!,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: verified
                            ? AppTheme.successGreen
                            : AppTheme.spamAmber,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                if (_testing) ...[
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppTheme.brandBlueBg,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppTheme.brandBlueBorder),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: AppTheme.brandBlue,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                'Listening for forwarded call... (${_testSecondsLeft}s left)',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: AppTheme.brandBlue,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            TextButton(
                              onPressed: _checkStatusNow,
                              child: const Text('Check Now'),
                            ),
                            TextButton(
                              onPressed: () => _stopTesting(),
                              child: const Text('Stop'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: verified
                          ? AppTheme.btnGreen
                          : AppTheme.btnViolet,
                    ),
                    onPressed: _testing ? null : _startVerificationTest,
                    icon: const Icon(LucideIcons.shieldCheck, size: 18),
                    label: Text(
                      _testing
                          ? 'Checking (${_testSecondsLeft}s)...'
                          : (verified ? 'Re-test Forwarding' : 'Test My Setup'),
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 14),

          // Quiet Advanced Controls tucked out of the way
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              shape: const Border(),
              title: const Text(
                'Advanced Line Options',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.inkMuted,
                ),
              ),
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: Wrap(
                    spacing: 8,
                    children: [
                      TextButton(
                        onPressed: () => setState(
                          () => _showCustomAiNumber = !_showCustomAiNumber,
                        ),
                        child: Text(
                          _showCustomAiNumber
                              ? 'Hide custom AI number'
                              : 'Using a different AI number?',
                        ),
                      ),
                      if (!_showActivateSarvam && sarvamReady)
                        TextButton(
                          onPressed: () =>
                              setState(() => _showActivateSarvam = true),
                          child: const Text('Sarvam Connection Settings'),
                        ),
                    ],
                  ),
                ),
                if (_showCustomAiNumber) ...[
                  const SizedBox(height: 6),
                  TextField(
                    controller: _aiNumberCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                      labelText: 'Custom AI Number',
                      hintText: '+917965865618',
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: _saving ? null : _saveNumbers,
                      child: const Text('Save Custom AI Number'),
                    ),
                  ),
                ],
                const SizedBox(height: 8),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ForwardingRuleRow extends StatelessWidget {
  const _ForwardingRuleRow({
    required this.label,
    required this.badge,
    required this.isOn,
  });

  final String label;
  final String badge;
  final bool isOn;

  @override
  Widget build(BuildContext context) {
    final color = isOn ? AppTheme.successGreen : AppTheme.urgentRed;
    final bg = isOn ? AppTheme.successBg : AppTheme.urgentBg;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppTheme.surfaceBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.borderLight),
      ),
      child: Row(
        children: [
          Icon(
            isOn ? LucideIcons.checkCircle2 : LucideIcons.phoneOff,
            size: 16,
            color: color,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
            ),
          ),
          StatusPill(label: badge, color: color, backgroundColor: bg),
        ],
      ),
    );
  }
}
