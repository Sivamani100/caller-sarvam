import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../core/app_config.dart';
import '../core/phone_utils.dart';
import '../core/theme.dart';
import '../models/assistant_config.dart';
import '../models/outbound_call.dart';
import '../services/assistant_repository.dart';
import '../services/contact_picker_service.dart';
import '../services/outbound_repository.dart';
import '../widgets/ui_kit.dart';

class OutboundScreen extends StatefulWidget {
  const OutboundScreen({
    super.key,
    required this.outboundRepo,
    required this.assistantRepo,
    this.onOpenSetup,
  });

  final OutboundRepository outboundRepo;
  final AssistantRepository assistantRepo;
  final VoidCallback? onOpenSetup;

  @override
  State<OutboundScreen> createState() => _OutboundScreenState();
}

class _OutboundScreenState extends State<OutboundScreen> {
  final _numbersCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final _purposeCtrl = TextEditingController();

  AssistantConfig? _assistant;
  StreamSubscription<AssistantConfig?>? _assistantSub;
  Timer? _statusTimer;
  bool _adding = false;
  bool _calling = false;
  bool _refreshing = false;
  String? _statusMessage;

  @override
  void initState() {
    super.initState();
    _loadAssistant();
    _assistantSub = widget.assistantRepo.watchAssistant().listen((cfg) {
      if (mounted && cfg != null) {
        setState(() => _assistant = cfg);
      }
    });
    _statusTimer = Timer.periodic(const Duration(seconds: 6), (_) {
      if (mounted && !_refreshing) {
        _quietRefreshIfDialing();
      }
    });
  }

  bool _hasDialingItems = false;

  Future<void> _quietRefreshIfDialing() async {
    if (!_hasDialingItems) return;
    try {
      await widget.outboundRepo.refreshStatuses();
    } catch (_) {}
  }

  Future<void> _loadAssistant() async {
    try {
      final cfg = await widget.assistantRepo.fetchAssistant();
      if (mounted) setState(() => _assistant = cfg);
    } catch (_) {}
  }

  Future<void> _pickContact() async {
    try {
      final picked = await ContactPickerService.pickPhoneContact();
      if (picked == null || !mounted) return;
      final normalized =
          PhoneUtils.normalizeIndianPhone(picked.number) ?? picked.number;
      final current = _numbersCtrl.text.trim();
      setState(() {
        _numbersCtrl.text =
            current.isEmpty ? normalized : '$current\n$normalized';
        if (_nameCtrl.text.trim().isEmpty && picked.name.trim().isNotEmpty) {
          _nameCtrl.text = picked.name.trim();
        }
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not pick contact: $e')),
        );
      }
    }
  }

  Future<void> _addToQueue() async {
    setState(() {
      _adding = true;
      _statusMessage = null;
    });
    try {
      final count = await widget.outboundRepo.addNumbers(
        rawNumbers: _numbersCtrl.text,
        contactName: _nameCtrl.text,
        purpose: _purposeCtrl.text,
      );
      if (!mounted) return;
      _numbersCtrl.clear();
      _nameCtrl.clear();
      setState(() {
        _statusMessage = 'Added $count number(s) to AI call queue.';
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.toString().replaceFirst('ArgumentError: ', '')),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  Future<void> _startCalling({List<String>? queueIds}) async {
    setState(() {
      _calling = true;
      _statusMessage = null;
    });
    try {
      final res = await widget.outboundRepo.startCalling(queueIds: queueIds);
      if (!mounted) return;
      if (res.errorMessage != null) {
        setState(() => _statusMessage = res.errorMessage);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(res.errorMessage!)),
        );
      } else {
        setState(() {
          _statusMessage =
              'AI started calling ${res.started} number(s)${res.failed > 0 ? ' (${res.failed} failed)' : ''}.';
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    } finally {
      if (mounted) setState(() => _calling = false);
    }
  }

  Future<void> _refreshOutcomes() async {
    setState(() => _refreshing = true);
    try {
      final updated = await widget.outboundRepo.refreshStatuses();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            updated > 0
                ? 'Updated $updated call outcome(s).'
                : 'No new call completions yet.',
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
      if (mounted) setState(() => _refreshing = false);
    }
  }

  @override
  void dispose() {
    _statusTimer?.cancel();
    _assistantSub?.cancel();
    _numbersCtrl.dispose();
    _nameCtrl.dispose();
    _purposeCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hasConnectionId =
        (_assistant?.sarvamConnectionId?.trim().isNotEmpty ?? false);

    return Scaffold(
      appBar: AppBar(
        title: const Text('AI Outbound Calls'),
        actions: [
          AppHeaderIconButton(
            icon: LucideIcons.refreshCw,
            tooltip: 'Refresh outcomes',
            color: AppTheme.brandBlue,
            loading: _refreshing,
            onPressed: _refreshOutcomes,
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: StreamBuilder<List<OutboundCallRecord>>(
        stream: widget.outboundRepo.watchQueue(),
        builder: (context, snapshot) {
          final queue = snapshot.data ?? const <OutboundCallRecord>[];
          _hasDialingItems = queue.any((c) => c.isDialing);
          final queuedCount = queue.where((c) => c.isQueued).length;
          final dialingCount = queue.where((c) => c.isDialing).length;
          final doneCount = queue.where((c) => c.isCompleted).length;
          final failedCount = queue.where((c) => c.isFailed).length;
          final finishedCount = doneCount + failedCount;

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
            children: [
              if (!hasConnectionId) ...[
                AppCard(
                  color: AppTheme.amberBg,
                  borderColor: AppTheme.amberBorder,
                  child: Row(
                    children: [
                      const AppIconBadge(
                        icon: LucideIcons.alertTriangle,
                        color: AppTheme.spamAmber,
                        backgroundColor: AppTheme.cardSurface,
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Connect Sarvam Vobiz Line First',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                            SizedBox(height: 2),
                            Text(
                              'Check Setup once so outbound calls dial from ${AppConfig.defaultAiNumber}.',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: AppTheme.inkSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (widget.onOpenSetup != null)
                        TextButton(
                          onPressed: widget.onOpenSetup,
                          child: const Text('Setup'),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],

              // Add Number(s) Card
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const AppIconBadge(
                          icon: LucideIcons.phoneOutgoing,
                          color: AppTheme.brandBlue,
                          size: 38,
                          iconSize: 18,
                        ),
                        const SizedBox(width: 12),
                        const Expanded(
                          child: Text(
                            'Add Numbers to Call',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 16,
                            ),
                          ),
                        ),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 40),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            backgroundColor: AppTheme.violetBg,
                            foregroundColor: AppTheme.violet,
                            side: const BorderSide(color: AppTheme.violetBorder),
                          ),
                          onPressed: _pickContact,
                          icon: const Icon(LucideIcons.users, size: 16),
                          label: const Text('Contact'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _numbersCtrl,
                      keyboardType: TextInputType.multiline,
                      minLines: 2,
                      maxLines: 4,
                      decoration: const InputDecoration(
                        labelText: 'Phone Number(s)',
                        hintText: '9876543210, 9123456789 (one or many)',
                        helperText:
                            'Separate multiple numbers with commas or new lines.',
                        prefixIcon: Icon(LucideIcons.phone, size: 18),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Person Name (optional, single number)',
                        hintText: 'e.g. Ramesh',
                        prefixIcon: Icon(LucideIcons.user, size: 18),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _purposeCtrl,
                      maxLines: 3,
                      decoration: const InputDecoration(
                        labelText: 'Call Instructions for Aparna (optional)',
                        hintText:
                            'e.g. Ask about their business website/software needs & book a developer callback.',
                        helperText:
                            'Aparna combines these instructions with Gateway Software Solutions details.',
                        helperMaxLines: 2,
                        prefixIcon:
                            Icon(LucideIcons.messageSquareText, size: 18),
                      ),
                    ),
                    const SizedBox(height: 10),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          _QuickInstructionChip(
                            label: 'Website & SEO Intro',
                            onTap: () => setState(() {
                              _purposeCtrl.text =
                                  'Introduce Gateway Software Solutions website and SEO services politely, ask if their business needs a new or upgraded website, and schedule a developer callback.';
                            }),
                          ),
                          _QuickInstructionChip(
                            label: 'Custom Software Lead',
                            onTap: () => setState(() {
                              _purposeCtrl.text =
                                  'Explain that Gateway Software Solutions builds custom business software and mobile apps to make businesses stand out, understand their requirement, and book a developer call time.';
                            }),
                          ),
                          _QuickInstructionChip(
                            label: 'Project Follow-up',
                            onTap: () => setState(() {
                              _purposeCtrl.text =
                                  'Follow up politely on their software/website inquiry with Gateway Software Solutions and check what time our developer should speak with them.';
                            }),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.tonalIcon(
                        style: FilledButton.styleFrom(
                          backgroundColor: AppTheme.brandBlueBg,
                          foregroundColor: AppTheme.brandBlue,
                        ),
                        onPressed: _adding ? null : _addToQueue,
                        icon: const Icon(LucideIcons.plus, size: 18),
                        label: Text(
                          _adding ? 'Adding...' : 'Add Number(s) to Queue',
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 12),

              // Start Calling Action Card
              AppCard(
                color: AppTheme.brandBlueBg,
                borderColor: AppTheme.brandBlueBorder,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const StatusPill(
                          icon: LucideIcons.radio,
                          label: 'Caller ID: ${AppConfig.defaultAiNumber}',
                          color: AppTheme.brandBlue,
                          backgroundColor: AppTheme.cardSurface,
                          borderColor: AppTheme.brandBlueBorder,
                        ),
                        const Spacer(),
                        if (queuedCount > 0)
                          StatusPill(
                            label: '$queuedCount Ready',
                            color: AppTheme.successGreen,
                            backgroundColor: AppTheme.successBg,
                            showDot: true,
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'Only call contacts who expect or consented to AI calls (TRAI compliant).',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: AppTheme.inkSecondary,
                        height: 1.35,
                      ),
                    ),
                    if (_statusMessage != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.cardSurface,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: AppTheme.brandBlueBorder),
                        ),
                        child: Text(
                          _statusMessage!,
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                            color: AppTheme.ink,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: AppTheme.btnBlue,
                        ),
                        onPressed: (_calling || queuedCount == 0)
                            ? null
                            : () => _startCalling(),
                        icon: _calling
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(LucideIcons.phoneOutgoing, size: 18),
                        label: Text(
                          _calling
                              ? 'Starting AI Calls...'
                              : queuedCount > 0
                                  ? 'Start Calling ($queuedCount)'
                                  : 'Add Numbers Above to Start Calling',
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 18),

              Row(
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(left: 4),
                      child: Text(
                        'Call Queue (${queue.length})',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.ink,
                        ),
                      ),
                    ),
                  ),
                  if (finishedCount > 0)
                    TextButton(
                      onPressed: () => widget.outboundRepo.clearFinished(),
                      child: const Text('Clear Finished'),
                    ),
                ],
              ),
              if (queue.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    StatusPill(
                      label: 'Queued: $queuedCount',
                      color: AppTheme.spamAmber,
                      backgroundColor: AppTheme.amberBg,
                      borderColor: AppTheme.amberBorder,
                    ),
                    StatusPill(
                      label: 'Dialing: $dialingCount',
                      color: AppTheme.brandBlue,
                      backgroundColor: AppTheme.brandBlueBg,
                      borderColor: AppTheme.brandBlueBorder,
                      showDot: dialingCount > 0,
                    ),
                    StatusPill(
                      label: 'Done: $doneCount',
                      color: AppTheme.successGreen,
                      backgroundColor: AppTheme.successBg,
                      borderColor: AppTheme.successBorder,
                    ),
                    if (failedCount > 0)
                      StatusPill(
                        label: 'Failed: $failedCount',
                        color: AppTheme.urgentRed,
                        backgroundColor: AppTheme.urgentBg,
                        borderColor: AppTheme.urgentBorder,
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 10),

              if (queue.isEmpty)
                const AppCard(
                  padding: EdgeInsets.symmetric(horizontal: 20, vertical: 28),
                  child: Column(
                    children: [
                      AppIconBadge(
                        icon: LucideIcons.phoneOutgoing,
                        color: AppTheme.brandBlue,
                        size: 50,
                        iconSize: 22,
                        radius: 16,
                      ),
                      SizedBox(height: 12),
                      Text(
                        'No numbers queued yet',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                        ),
                      ),
                      SizedBox(height: 4),
                      Text(
                        'Add a phone number above and tap Start Calling.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: AppTheme.inkMuted),
                      ),
                    ],
                  ),
                )
              else
                for (final item in queue) ...[
                  _OutboundItemCard(
                    item: item,
                    onRetry: item.isFailed
                        ? () => _startCalling(queueIds: [item.id])
                        : null,
                    onDelete: () => widget.outboundRepo.removeItem(item.id),
                  ),
                  const SizedBox(height: 10),
                ],
            ],
          );
        },
      ),
    );
  }
}

class _OutboundItemCard extends StatelessWidget {
  const _OutboundItemCard({
    required this.item,
    required this.onDelete,
    this.onRetry,
  });

  final OutboundCallRecord item;
  final VoidCallback onDelete;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final (color, bg, icon) = switch (item.status) {
      'completed' => (
          AppTheme.successGreen,
          AppTheme.successBg,
          LucideIcons.checkCircle2,
        ),
      'dialing' => (
          AppTheme.brandBlue,
          AppTheme.brandBlueBg,
          LucideIcons.phoneOutgoing,
        ),
      'failed' => (
          AppTheme.urgentRed,
          AppTheme.urgentBg,
          LucideIcons.alertCircle,
        ),
      _ => (AppTheme.spamAmber, AppTheme.amberBg, LucideIcons.clock),
    };

    return AppCard(
      padding: const EdgeInsets.all(15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AppIconBadge(
                icon: icon,
                color: color,
                backgroundColor: bg,
                size: 40,
                iconSize: 18,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.contactName?.isNotEmpty == true
                          ? '${item.contactName} (${PhoneUtils.formatDisplay(item.phoneNumber)})'
                          : PhoneUtils.formatDisplay(item.phoneNumber),
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      DateFormat('dd MMM, h:mm a')
                          .format(item.createdAt.toLocal()),
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppTheme.inkMuted,
                      ),
                    ),
                  ],
                ),
              ),
              StatusPill(
                label: item.status.toUpperCase(),
                color: color,
                backgroundColor: bg,
                showDot: item.isDialing,
              ),
              IconButton(
                tooltip: 'Remove',
                onPressed: onDelete,
                icon: const Icon(
                  LucideIcons.trash2,
                  size: 18,
                  color: AppTheme.inkMuted,
                ),
              ),
            ],
          ),
          if (item.purpose.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              item.purpose,
              style: const TextStyle(
                fontSize: 13.5,
                color: AppTheme.inkSecondary,
              ),
            ),
          ],
          if (item.errorMessage != null && item.errorMessage!.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: AppTheme.urgentBg,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppTheme.urgentBorder),
              ),
              child: Text(
                item.errorMessage!,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.urgentRed,
                ),
              ),
            ),
          ],
          if ((item.durationSeconds != null && item.durationSeconds! > 0) ||
              onRetry != null) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                if (item.durationSeconds != null && item.durationSeconds! > 0)
                  StatusPill(
                    icon: LucideIcons.clock,
                    label: '${item.durationSeconds!.round()}s',
                    color: AppTheme.inkSecondary,
                    backgroundColor: AppTheme.subtleSurface,
                  ),
                const Spacer(),
                if (onRetry != null)
                  FilledButton.tonalIcon(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 36),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 6,
                      ),
                      backgroundColor: AppTheme.brandBlueBg,
                      foregroundColor: AppTheme.brandBlue,
                    ),
                    onPressed: onRetry,
                    icon: const Icon(LucideIcons.refreshCw, size: 14),
                    label: const Text('Retry Call'),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _QuickInstructionChip extends StatelessWidget {
  const _QuickInstructionChip({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: const ShapeDecoration(
            color: AppTheme.tealBg,
            shape: StadiumBorder(
              side: BorderSide(color: AppTheme.tealBorder),
            ),
          ),
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AppTheme.primaryTeal,
            ),
          ),
        ),
      ),
    );
  }
}
