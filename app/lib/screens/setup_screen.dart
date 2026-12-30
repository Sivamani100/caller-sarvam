import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../core/app_config.dart';
import '../core/phone_utils.dart';
import '../models/number_config.dart';
import '../models/setup_status.dart';
import '../services/assistant_repository.dart';
import '../services/forwarding_service.dart';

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
          _aiNumberCtrl.text = resolvedNum?.aiNumber ?? AppConfig.defaultAiNumber;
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
        setState(() => _loadError = e.toString().replaceFirst('Exception: ', ''));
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
            'Enter your connection_id from indus.sarvam.ai (Deploy → Phone Numbers → Sarvam Vobiz).',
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
            'Could not open Call Settings directly. Open Phone app → Settings → Call Forwarding.',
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
    final cs = Theme.of(context).colorScheme;
    final verified = _numberConfig?.isVerified ?? false;
    final sarvamReady = _sarvamStatus?.ready ?? false;

    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Call Forwarding Setup'),
        actions: [
          IconButton(
            tooltip: 'Check status now',
            onPressed: _checking ? null : _checkStatusNow,
            icon: _checking
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
        children: [
          if (_loadError != null) ...[
            Card(
              color: Colors.red.shade50,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(color: Colors.red.shade200),
              ),
              child: ListTile(
                leading: Icon(Icons.cloud_off_rounded, color: Colors.red.shade700),
                title: const Text(
                  'Could not sync saved setup',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(_loadError!),
                trailing: TextButton(
                  onPressed: _loadInitial,
                  child: const Text('Retry'),
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],

          // Instant Live Status Overview (Sarvam Line + Forwarding)
          Card(
            color: verified && sarvamReady
                ? Colors.green.shade50
                : (_sarvamStatus != null && !sarvamReady)
                    ? Colors.red.shade50
                    : Colors.amber.shade50,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(
                color: verified && sarvamReady
                    ? Colors.green.shade300
                    : (_sarvamStatus != null && !sarvamReady)
                        ? Colors.red.shade300
                        : Colors.amber.shade300,
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        verified && sarvamReady
                            ? Icons.verified_rounded
                            : (_sarvamStatus != null && !sarvamReady)
                                ? Icons.error_outline_rounded
                                : Icons.pending_actions_rounded,
                        color: verified && sarvamReady
                            ? Colors.green.shade800
                            : (_sarvamStatus != null && !sarvamReady)
                                ? Colors.red.shade800
                                : Colors.amber.shade900,
                        size: 26,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          verified && sarvamReady
                              ? 'AI Line & Forwarding Active'
                              : (_sarvamStatus != null && !sarvamReady)
                                  ? 'AI Line Not Deployed on Sarvam Yet'
                                  : 'Forwarding Not Verified Yet',
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: _checking ? null : _checkStatusNow,
                        child: Text(_checking ? 'Checking...' : 'Check Now'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      Chip(
                        visualDensity: VisualDensity.compact,
                        avatar: Icon(
                          sarvamReady
                              ? Icons.check_circle_rounded
                              : Icons.cancel_rounded,
                          size: 16,
                          color: sarvamReady
                              ? Colors.green.shade700
                              : Colors.red.shade700,
                        ),
                        label: Text(
                          _sarvamStatus == null
                              ? 'Sarvam Line: Unknown'
                              : sarvamReady
                                  ? 'Sarvam Line: ACTIVE (v${_sarvamStatus!.appVersion})'
                                  : 'Sarvam Line: NOT DEPLOYED',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                      Chip(
                        visualDensity: VisualDensity.compact,
                        avatar: Icon(
                          verified
                              ? Icons.check_circle_rounded
                              : Icons.schedule_rounded,
                          size: 16,
                          color: verified
                              ? Colors.green.shade700
                              : Colors.amber.shade900,
                        ),
                        label: Text(
                          verified
                              ? 'SIM Forwarding: VERIFIED'
                              : 'SIM Forwarding: NOT VERIFIED',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    (_sarvamStatus != null && !sarvamReady)
                        ? 'Calls to $_effectiveAiNumber fail as "Customer is busy" until an Inbound Deployment is active on Sarvam. Activate below or in indus.sarvam.ai.'
                        : verified && _numberConfig?.forwardingVerifiedAt != null
                            ? 'Verified on ${DateFormat('dd MMM, h:mm a').format(_numberConfig!.forwardingVerifiedAt!.toLocal())}.'
                            : 'Copy $_effectiveAiNumber, enable conditional forwarding in Call Settings, and tap Test My Setup.',
                    style: TextStyle(fontSize: 13, color: Colors.grey.shade800),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: _dialAiDirectly,
                    icon: const Icon(Icons.call_outlined, size: 18),
                    label: Text('Dial $_effectiveAiNumber Directly to Test AI'),
                  ),
                ],
              ),
            ),
          ),

          if (_showActivateSarvam || (_sarvamStatus != null && !sarvamReady)) ...[
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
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
                            icon: const Icon(Icons.close_rounded, size: 18),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Copy your connection_id from indus.sarvam.ai → Deploy → Phone Numbers → Sarvam Vobiz, and enter your committed Telugu Agent Version.',
                      style: TextStyle(fontSize: 12.5, color: Colors.grey.shade700),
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
                        icon: const Icon(Icons.rocket_launch_rounded),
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
            ),
          ],

          const SizedBox(height: 16),

          // Step 1: Ready AI Number + Personal SIM
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '1. Your AI Assistant Number',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: cs.primaryContainer.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Forward missed calls to:',
                                style: TextStyle(fontSize: 12),
                              ),
                              const SizedBox(height: 2),
                              SelectableText(
                                _effectiveAiNumber,
                                style: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.4,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.tonalIcon(
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 40),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                          ),
                          onPressed: _copyAiNumber,
                          icon: const Icon(Icons.copy_rounded, size: 18),
                          label: const Text('Copy'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _ownNumberCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                      labelText: 'Your Personal SIM Number (optional)',
                      hintText: '+9198XXXXXXXX',
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    key: ValueKey('carrier-$_carrier'),
                    initialValue: _carrier,
                    decoration: const InputDecoration(labelText: 'SIM Carrier'),
                    items: const [
                      DropdownMenuItem(value: 'jio', child: Text('Reliance Jio')),
                      DropdownMenuItem(value: 'airtel', child: Text('Bharti Airtel')),
                      DropdownMenuItem(value: 'vi', child: Text('Vi (Vodafone Idea)')),
                      DropdownMenuItem(value: 'bsnl', child: Text('BSNL')),
                      DropdownMenuItem(value: 'other', child: Text('Other')),
                    ],
                    onChanged: (v) => setState(() => _carrier = normalizeCarrier(v)),
                  ),
                  Wrap(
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
                  if (_showCustomAiNumber) ...[
                    TextField(
                      controller: _aiNumberCtrl,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(
                        labelText: 'Custom AI Number',
                        hintText: '+917965865618',
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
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
          ),

          const SizedBox(height: 16),

          // Step 2: Android Call Forwarding Settings
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '2. Enable Conditional Forwarding',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Paste $_effectiveAiNumber with +91 in front (079/080 landline numbers may fail without +91). DoT suspended *401# USSD codes in April 2024, so configure it in Android Call Settings:',
                    style: TextStyle(color: Colors.grey.shade700, fontSize: 13),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    '• When busy → ON (+91...)\n'
                    '• When unanswered → ON (+91...)\n'
                    '• When unreachable → ON (+91...)\n'
                    '• Always forward → Keep OFF (so your phone rings normally first!)',
                    style: TextStyle(height: 1.45, fontWeight: FontWeight.w500),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: cs.primaryContainer.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      ForwardingService.carrierMenuHint(_carrier),
                      style: const TextStyle(fontSize: 12.5, height: 1.35),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _copyAiNumber,
                          icon: const Icon(Icons.copy_rounded),
                          label: const Text('Copy +91'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: _openCallSettings,
                          icon: const Icon(Icons.settings_phone_rounded),
                          label: const Text('Open Call Settings'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: const Text(
                      'Device Menu Guide (Xiaomi / Samsung / OnePlus / Pixel)',
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                    ),
                    children: [
                      Text(
                        '• Pixel / Nothing (Google Phone): Phone → 3-dots → Settings → Calling accounts → Select SIM → Call forwarding.\n'
                        '• Samsung (One UI): Phone → 3-dots → Settings → Supplementary services → Call forwarding.\n'
                        '• Xiaomi / Redmi / POCO: Phone → Settings → Call forwarding settings → Select SIM → Voice.\n'
                        '• OnePlus / Oppo / Realme: Phone → Settings → Carrier call settings → Call forwarding.',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: Colors.grey.shade700,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 16),

          // Step 3: Live Test Handshake (fast 2s poll + 45s timeout)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '3. Test My Setup',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Tap Test My Setup, then dial your own personal SIM number from another phone and decline or ignore it.',
                    style: TextStyle(color: Colors.grey.shade700, fontSize: 13),
                  ),
                  const SizedBox(height: 12),
                  if (_testNotice != null) ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: verified ? Colors.green.shade50 : Colors.orange.shade50,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: verified ? Colors.green.shade200 : Colors.orange.shade300,
                        ),
                      ),
                      child: Text(
                        _testNotice!,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: verified ? Colors.green.shade900 : Colors.orange.shade900,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (_testing) ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.blue.shade50,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.blue.shade200),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  'Listening for forwarded call... (${_testSecondsLeft}s left)',
                                  style: const TextStyle(fontWeight: FontWeight.w600),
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
                      onPressed: _testing ? null : _startVerificationTest,
                      icon: const Icon(Icons.network_check_rounded),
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
          ),
        ],
      ),
    );
  }
}
