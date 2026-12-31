import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../core/phone_utils.dart';
import '../core/theme.dart';
import '../models/assistant_config.dart';
import '../models/known_caller.dart';
import '../services/assistant_repository.dart';
import '../services/contact_picker_service.dart';
import '../widgets/ui_kit.dart';

class AssistantScreen extends StatefulWidget {
  const AssistantScreen({super.key, required this.assistantRepo});

  final AssistantRepository assistantRepo;

  @override
  State<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends State<AssistantScreen> {
  final _nameCtrl = TextEditingController();
  final _greetingCtrl = TextEditingController();
  final _allowedInfoCtrl = TextEditingController();

  bool _loading = true;
  bool _saving = false;
  bool _isActive = true;
  String _preferredLanguage = 'te-IN';
  String _summaryLanguage = 'en';
  List<KnownCaller> _knownCallers = [];

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  static const List<String> _validPreferredLangs = ['te-IN', 'auto', 'en-IN'];
  static const List<String> _validSummaryLangs = ['en', 'te'];

  Future<void> _loadData() async {
    setState(() => _loading = true);
    try {
      final results = await Future.wait([
        widget.assistantRepo.fetchAssistant(),
        widget.assistantRepo.fetchKnownCallers(),
      ]);
      final cfg = results[0] as AssistantConfig?;
      final callers = results[1] as List<KnownCaller>;

      if (mounted) {
        setState(() {
          if (cfg != null) {
            _nameCtrl.text = cfg.ownerDisplayName;
            _greetingCtrl.text = cfg.greetingTemplate;
            _allowedInfoCtrl.text = cfg.allowedInfo;
            _preferredLanguage =
                _validPreferredLangs.contains(cfg.preferredLanguage)
                    ? cfg.preferredLanguage
                    : 'te-IN';
            _summaryLanguage = _validSummaryLangs.contains(cfg.summaryLanguage)
                ? cfg.summaryLanguage
                : 'en';
            _isActive = cfg.isActive;
          }
          _knownCallers = callers;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _saveAssistant() async {
    setState(() => _saving = true);
    try {
      await widget.assistantRepo.updateAssistantSettings(
        ownerDisplayName: _nameCtrl.text,
        greetingTemplate: _greetingCtrl.text,
        allowedInfo: _allowedInfoCtrl.text,
        preferredLanguage: _preferredLanguage,
        summaryLanguage: _summaryLanguage,
        isActive: _isActive,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Assistant settings saved.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Save failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _showAddCallerDialog([KnownCaller? existing]) async {
    final phoneCtrl = TextEditingController(text: existing?.phoneNumber ?? '');
    final nameCtrl = TextEditingController(text: existing?.name ?? '');

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null ? 'Add Saved Caller' : 'Edit Saved Caller'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (existing == null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      try {
                        final picked =
                            await ContactPickerService.pickPhoneContact();
                        if (picked != null) {
                          phoneCtrl.text =
                              PhoneUtils.normalizeIndianPhone(picked.number) ??
                                  picked.number;
                          if (nameCtrl.text.trim().isEmpty) {
                            nameCtrl.text = picked.name;
                          }
                        }
                      } catch (_) {}
                    },
                    icon: const Icon(LucideIcons.users, size: 17),
                    label: const Text('Pick from Phone Contacts'),
                  ),
                ),
              ),
            TextField(
              controller: phoneCtrl,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'Phone Number',
                hintText: '9876543210',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(
                labelText: 'Spoken Name',
                hintText: 'e.g. Amma, Ramesh Garu',
                helperText: 'AI speaks this exact name aloud.',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );

    if (saved == true &&
        phoneCtrl.text.trim().isNotEmpty &&
        nameCtrl.text.trim().isNotEmpty) {
      try {
        await widget.assistantRepo.upsertKnownCaller(
          phoneNumber: phoneCtrl.text,
          name: nameCtrl.text,
        );
        await _loadData();
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('$e')),
          );
        }
      }
    }
    phoneCtrl.dispose();
    nameCtrl.dispose();
  }

  Future<void> _deleteCaller(KnownCaller caller) async {
    await widget.assistantRepo.deleteKnownCaller(caller.id);
    await _loadData();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _greetingCtrl.dispose();
    _allowedInfoCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    return Scaffold(
      appBar: AppBar(title: const Text('AI Assistant')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          AppCard(
            color: _isActive ? AppTheme.successBg : AppTheme.subtleSurface,
            borderColor:
                _isActive ? AppTheme.successBorder : AppTheme.borderLight,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              secondary: AppIconBadge(
                icon: LucideIcons.bot,
                color: _isActive ? AppTheme.successGreen : AppTheme.inkMuted,
                backgroundColor: AppTheme.cardSurface,
              ),
              title: const Text(
                'Answer Forwarded Calls',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: const Text(
                'Turn off temporarily if you want AI to say only unavailable.',
                style: TextStyle(fontSize: 12.5),
              ),
              value: _isActive,
              onChanged: (v) => setState(() => _isActive = v),
            ),
          ),

          const SizedBox(height: 12),

          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: _nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Company / Lead Owner Name',
                    hintText: 'Gateway Software Solutions',
                    prefixIcon: Icon(LucideIcons.user, size: 18),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _greetingCtrl,
                  maxLines: 3,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Opening Greeting ({owner_name} placeholder)',
                    prefixIcon: Icon(LucideIcons.messageSquareText, size: 18),
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(13),
                  decoration: BoxDecoration(
                    color: AppTheme.tealBg,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppTheme.tealBorder),
                  ),
                  child: Text(
                    'Preview: ${_greetingCtrl.text.replaceAll('{owner_name}', _nameCtrl.text.trim().isEmpty ? 'Owner' : _nameCtrl.text.trim())}',
                    style: const TextStyle(
                      fontSize: 13,
                      color: AppTheme.primaryTeal,
                      fontWeight: FontWeight.w600,
                      height: 1.4,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _allowedInfoCtrl,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Extra Company Notes to Share',
                    hintText:
                        'e.g. Our website is gatewaywebs.com. Free consultations available tomorrow 10 AM - 6 PM.',
                    helperText:
                        'Warning: Any caller hears this aloud. Never enter OTPs, PINs, or private codes.',
                    helperMaxLines: 2,
                    prefixIcon: Icon(LucideIcons.shieldCheck, size: 18),
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  key: ValueKey('pref-lang-$_preferredLanguage'),
                  initialValue: _preferredLanguage,
                  decoration: const InputDecoration(
                    labelText: 'Spoken Call Language',
                    prefixIcon: Icon(LucideIcons.languages, size: 18),
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: 'te-IN',
                      child: Text('Telugu (switches to English if needed)'),
                    ),
                    DropdownMenuItem(
                      value: 'auto',
                      child: Text('Auto-detect (Telugu / English mix)'),
                    ),
                    DropdownMenuItem(
                      value: 'en-IN',
                      child: Text('Indian English'),
                    ),
                  ],
                  onChanged: (v) =>
                      setState(() => _preferredLanguage = v ?? 'te-IN'),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  key: ValueKey('sum-lang-$_summaryLanguage'),
                  initialValue: _summaryLanguage,
                  decoration: const InputDecoration(
                    labelText: 'Notification Summary Language',
                    prefixIcon: Icon(LucideIcons.sparkles, size: 18),
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: 'en',
                      child: Text('Crisp English (best for 5-second scan)'),
                    ),
                    DropdownMenuItem(
                      value: 'te',
                      child: Text('Telugu'),
                    ),
                  ],
                  onChanged: (v) =>
                      setState(() => _summaryLanguage = v ?? 'en'),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _saving ? null : _saveAssistant,
                    child: Text(
                      _saving ? 'Saving...' : 'Save Assistant Settings',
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
                    'Saved Callers (${_knownCallers.length})',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ),
              FilledButton.tonalIcon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 40),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  backgroundColor: AppTheme.violetBg,
                  foregroundColor: AppTheme.violet,
                ),
                onPressed: () => _showAddCallerDialog(),
                icon: const Icon(LucideIcons.plus, size: 16),
                label: const Text('Add'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (_knownCallers.isEmpty)
            const AppCard(
              padding: EdgeInsets.all(20),
              child: Text(
                'Add family, regular couriers, or professors so the AI greets them by name.',
                style: TextStyle(color: AppTheme.inkMuted),
              ),
            )
          else
            AppCard(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                children: [
                  for (var i = 0; i < _knownCallers.length; i++) ...[
                    if (i > 0) const Divider(),
                    ListTile(
                      leading: AppIconBadge(
                        icon: LucideIcons.user,
                        color: AppTheme.violet,
                        backgroundColor: AppTheme.violetBg,
                        size: 38,
                        iconSize: 18,
                      ),
                      title: Text(
                        _knownCallers[i].name,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        PhoneUtils.formatDisplay(_knownCallers[i].phoneNumber),
                      ),
                      onTap: () => _showAddCallerDialog(_knownCallers[i]),
                      trailing: IconButton(
                        icon: const Icon(
                          LucideIcons.trash2,
                          size: 18,
                          color: AppTheme.inkMuted,
                        ),
                        onPressed: () => _deleteCaller(_knownCallers[i]),
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}
