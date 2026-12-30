import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../core/app_config.dart';
import '../core/phone_utils.dart';
import '../core/theme.dart';
import '../models/assistant_config.dart';
import '../models/outbound_call.dart';
import '../services/assistant_repository.dart';
import '../services/contact_picker_service.dart';
import '../services/outbound_repository.dart';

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
      final normalized = PhoneUtils.normalizeIndianPhone(picked.number) ?? picked.number;
      final current = _numbersCtrl.text.trim();
      setState(() {
        _numbersCtrl.text = current.isEmpty ? normalized : '$current\n$normalized';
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
          SnackBar(content: Text(e.toString().replaceFirst('ArgumentError: ', ''))),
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
    final cs = Theme.of(context).colorScheme;
    final hasConnectionId =
        (_assistant?.sarvamConnectionId?.trim().isNotEmpty ?? false);

    return Scaffold(
      appBar: AppBar(
        title: const Text('AI Outbound Calls'),
        actions: [
          IconButton(
            tooltip: 'Refresh outcomes',
            onPressed: _refreshing ? null : _refreshOutcomes,
            icon: _refreshing
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.sync_rounded),
          ),
        ],
      ),
      body: StreamBuilder<List<OutboundCallRecord>>(
        stream: widget.outboundRepo.watchQueue(),
        builder: (context, snapshot) {
          final queue = snapshot.data ?? const <OutboundCallRecord>[];
          _hasDialingItems = queue.any((c) => c.isDialing);
          final queuedCount = queue.where((c) => c.isQueued).length;
          final finishedCount =
              queue.where((c) => c.isCompleted || c.isFailed).length;

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
            children: [
              if (!hasConnectionId) ...[
                Card(
                  color: Colors.amber.shade50,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(color: Colors.amber.shade300),
                  ),
                  child: ListTile(
                    leading: Icon(
                      Icons.link_off_rounded,
                      color: Colors.amber.shade900,
                    ),
                    title: const Text(
                      'Connect Sarvam Vobiz Line First',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: const Text(
                      'Save your connection_id in Setup once so outbound calls can dial from ${AppConfig.defaultAiNumber}.',
                    ),
                    trailing: widget.onOpenSetup != null
                        ? TextButton(
                            onPressed: widget.onOpenSetup,
                            child: const Text('Setup'),
                          )
                        : null,
                  ),
                ),
                const SizedBox(height: 12),
              ],

              // Add Number(s) Card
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
                              'Add Numbers to Call',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 16,
                              ),
                            ),
                          ),
                          OutlinedButton.icon(
                            onPressed: _pickContact,
                            icon: const Icon(Icons.contacts_rounded, size: 18),
                            label: const Text('Contact'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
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
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _nameCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Person Name (optional, single number)',
                          hintText: 'e.g. Ramesh',
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _purposeCtrl,
                        maxLines: 2,
                        decoration: const InputDecoration(
                          labelText: 'What should AI say first? (optional)',
                          hintText:
                              'e.g. నమస్కారం, పార్సెల్ డెలివరీ గురించి కాల్ చేశాను.',
                        ),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.tonalIcon(
                          onPressed: _adding ? null : _addToQueue,
                          icon: const Icon(Icons.playlist_add_rounded),
                          label: Text(
                            _adding ? 'Adding...' : 'Add Number(s) to Queue',
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 12),

              // Start Calling Action Card
              Card(
                color: cs.primaryContainer.withValues(alpha: 0.35),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Callers see ${AppConfig.defaultAiNumber}. Only call contacts who expect or consented to automated AI calls (TRAI rules).',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: Colors.grey.shade800,
                        ),
                      ),
                      if (_statusMessage != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          _statusMessage!,
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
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
                              : const Icon(Icons.call_made_rounded),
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
              ),

              const SizedBox(height: 16),

              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Call Queue (${queue.length})',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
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
              const SizedBox(height: 8),

              if (queue.isEmpty)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text(
                      'No numbers queued yet. Add a phone number above and tap Start Calling.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.grey.shade600),
                    ),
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
    final color = switch (item.status) {
      'completed' => Colors.green.shade700,
      'dialing' => Theme.of(context).colorScheme.primary,
      'failed' => AppTheme.urgentRed,
      _ => Colors.amber.shade900,
    };

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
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
                        DateFormat('dd MMM, h:mm a').format(item.createdAt.toLocal()),
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.grey.shade600,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Text(
                    item.status.toUpperCase(),
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: color,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Remove',
                  onPressed: onDelete,
                  icon: const Icon(Icons.delete_outline_rounded, size: 20),
                ),
              ],
            ),
            if (item.purpose.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                item.purpose,
                style: TextStyle(fontSize: 13, color: Colors.grey.shade800),
              ),
            ],
            if (item.errorMessage != null && item.errorMessage!.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                item.errorMessage!,
                style: const TextStyle(
                  fontSize: 12,
                  color: AppTheme.urgentRed,
                ),
              ),
            ],
            if (item.durationSeconds != null && item.durationSeconds! > 0) ...[
              const SizedBox(height: 6),
              Text(
                'Duration: ${item.durationSeconds!.round()}s',
                style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
              ),
            ],
            if (onRetry != null) ...[
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh_rounded, size: 16),
                  label: const Text('Retry Call'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
