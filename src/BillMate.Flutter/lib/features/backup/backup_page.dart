import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../core/constants/design_tokens.dart';
import '../../core/network/api_error.dart';
import '../../core/network/billmate_api.dart';
import '../../core/network/models.dart';
import '../../core/network/session_state.dart';
import '../../core/offline/offline_sync_coordinator.dart';
import '../../core/platform/thermal_printer_service.dart';
import '../../core/utils/indian_retail_helpers.dart';
import '../../shared/theme/app_theme.dart';
import '../../shared/widgets/app_animations.dart';
import '../../shared/widgets/saas_components.dart';
import '../../shared/widgets/state_views.dart';

class BackupPage extends ConsumerStatefulWidget {
  const BackupPage({super.key});

  @override
  ConsumerState<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends ConsumerState<BackupPage> {
  final _printerIpCtrl = TextEditingController(text: '192.168.1.100');
  final _printerPortCtrl = TextEditingController(text: '9100');
  bool _printingTest = false;
  bool _syncing = false;
  bool _loadingStaff = false;
  List<ShopUserDto> _staff = const [];

  @override
  void initState() {
    super.initState();
    _loadStaff();
  }

  @override
  void dispose() {
    _printerIpCtrl.dispose();
    _printerPortCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadStaff() async {
    setState(() => _loadingStaff = true);
    try {
      final list = await ref.read(billMateApiProvider).getShopUsers();
      if (mounted) setState(() => _staff = list);
    } catch (_) {
      // Ignore if offline
    } finally {
      if (mounted) setState(() => _loadingStaff = false);
    }
  }

  Future<void> _showStaffSheet({ShopUserDto? existing}) async {
    final nameCtrl = TextEditingController(text: existing?.fullName ?? '');
    final emailCtrl = TextEditingController(text: existing?.email ?? '');
    final pinCtrl = TextEditingController();
    String role = existing?.role.toUpperCase() == 'MANAGER' ? 'MANAGER' : 'CASHIER';
    bool saving = false;

    final ok = await showAppBottomSheet<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              existing == null ? 'Add Staff Member' : 'Edit Staff — ${existing.fullName}',
              style: Theme.of(ctx).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(labelText: 'Full Name *'),
            ),
            const SizedBox(height: 12),
            if (existing == null) ...[
              TextField(
                controller: emailCtrl,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: 'Email *'),
              ),
              const SizedBox(height: 12),
            ],
            DropdownButtonFormField<String>(
              value: role,
              decoration: const InputDecoration(labelText: 'Role'),
              items: const [
                DropdownMenuItem(value: 'CASHIER', child: Text('Cashier (Billing & Stock Add)')),
                DropdownMenuItem(value: 'MANAGER', child: Text('Manager (Full Access)')),
              ],
              onChanged: (v) {
                if (v != null) setModalState(() => role = v);
              },
            ),
            const SizedBox(height: 12),
            TextField(
              controller: pinCtrl,
              keyboardType: TextInputType.number,
              maxLength: 6,
              obscureText: true,
              decoration: InputDecoration(
                labelText: existing == null
                    ? '4–6 Digit Quick PIN *'
                    : 'New PIN (leave blank to keep current)',
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 48,
              child: ElevatedButton(
                onPressed: saving
                    ? null
                    : () async {
                        final name = nameCtrl.text.trim();
                        final pin = pinCtrl.text.trim();
                        if (name.isEmpty) {
                          AppToast.showError(ctx, 'Enter staff name.');
                          return;
                        }
                        if (existing == null &&
                            (emailCtrl.text.trim().isEmpty || pin.length < 4)) {
                          AppToast.showError(ctx, 'Enter valid email and 4–6 digit PIN.');
                          return;
                        }
                        setModalState(() => saving = true);
                        try {
                          final api = ref.read(billMateApiProvider);
                          if (existing == null) {
                            await api.createStaff(
                              fullName: name,
                              email: emailCtrl.text.trim(),
                              roleName: role,
                              pin: pin,
                            );
                          } else {
                            await api.updateStaff(
                              id: existing.id,
                              fullName: name,
                              roleName: role,
                              isActive: existing.isActive,
                              pin: pin.isEmpty ? null : pin,
                            );
                          }
                          if (ctx.mounted) Navigator.pop(ctx, true);
                        } catch (e) {
                          setModalState(() => saving = false);
                          if (ctx.mounted) {
                            AppToast.showError(ctx, ApiErrorMapper.message(e));
                          }
                        }
                      },
                child: Text(saving ? 'Saving...' : 'Save Staff'),
              ),
            ),
          ],
        ),
      ),
    );
    if (ok == true) {
      if (mounted) AppToast.showSuccess(context, 'Staff saved!');
      _loadStaff();
    }
  }

  Future<void> _payStaffSalary(ShopUserDto staff) async {
    final amtCtrl = TextEditingController();
    final noteCtrl = TextEditingController(text: 'Salary / Payout — ${staff.fullName}');
    String mode = 'Cash';
    bool saving = false;

    final ok = await showAppBottomSheet<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Pay Staff — ${staff.fullName}', style: Theme.of(ctx).textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(
              'Recorded automatically under Expenses (Staff Salary).',
              style: Theme.of(ctx).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: amtCtrl,
              autofocus: true,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Payout Amount (₹) *'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: noteCtrl,
              decoration: const InputDecoration(labelText: 'Payment Details / Month'),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                for (final m in ['Cash', 'UPI', 'BankTransfer'])
                  ChoiceChip(
                    selected: mode == m,
                    label: Text(m),
                    onSelected: (_) => setModalState(() => mode = m),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 48,
              child: ElevatedButton.icon(
                onPressed: saving
                    ? null
                    : () async {
                        final amt = double.tryParse(amtCtrl.text.trim()) ?? 0;
                        if (amt <= 0) {
                          AppToast.showError(ctx, 'Enter a valid payout amount.');
                          return;
                        }
                        setModalState(() => saving = true);
                        try {
                          final api = ref.read(billMateApiProvider);
                          final cats = await api.getExpenseCategories();
                          String? salaryCatId;
                          for (final c in cats) {
                            final n = (c['name'] ?? '').toString().toLowerCase();
                            if (n.contains('salary') || n.contains('staff')) {
                              salaryCatId = c['id']?.toString();
                              break;
                            }
                          }
                          if (salaryCatId == null) {
                            final created = await api.createExpenseCategory(
                              name: 'Staff Salary',
                              description: 'Staff wages & payouts',
                            );
                            salaryCatId = created['id']?.toString();
                          }
                          if (salaryCatId == null || salaryCatId.isEmpty) {
                            throw Exception('Could not resolve Staff Salary category.');
                          }
                          await api.createExpense({
                            'expenseCategoryId': salaryCatId,
                            'amount': amt,
                            'paymentMode': mode,
                            'description': noteCtrl.text.trim().isEmpty
                                ? 'Salary — ${staff.fullName} (${staff.role})'
                                : noteCtrl.text.trim(),
                          });
                          if (ctx.mounted) Navigator.pop(ctx, true);
                        } catch (e) {
                          setModalState(() => saving = false);
                          if (ctx.mounted) {
                            AppToast.showError(ctx, ApiErrorMapper.message(e));
                          }
                        }
                      },
                icon: const Icon(Icons.payments_outlined),
                label: Text(saving ? 'Recording...' : 'Record Salary Expense'),
              ),
            ),
          ],
        ),
      ),
    );
    if (ok == true && mounted) {
      AppToast.showSuccess(
        context,
        'Recorded ${formatInr(double.tryParse(amtCtrl.text.trim()) ?? 0)} salary expense for ${staff.fullName}!',
      );
    }
  }

  Future<void> _testPrint() async {
    final host = _printerIpCtrl.text.trim();
    if (host.isEmpty) {
      AppToast.showError(context, 'Please enter printer IP address.');
      return;
    }
    setState(() => _printingTest = true);
    final session = ref.read(sessionProvider);
    try {
      await ThermalPrinterService.sendTestPrint(
        host: host,
        port: int.tryParse(_printerPortCtrl.text.trim()) ?? 9100,
        shopName: session.businessName,
      );
      if (mounted) {
        AppToast.showSuccess(context, 'Test print sent to thermal printer!');
      }
    } catch (e) {
      if (mounted) {
        AppToast.showError(context, 'Thermal print failed: $e');
      }
    } finally {
      if (mounted) setState(() => _printingTest = false);
    }
  }

  Future<void> _syncNow() async {
    setState(() => _syncing = true);
    try {
      await ref.read(syncStatusProvider.notifier).flushPending();
      if (mounted) {
        final sync = ref.read(syncStatusProvider);
        if (sync.pendingCount == 0) {
          AppToast.showSuccess(context, 'All offline data is synced with server!');
        } else {
          AppToast.showInfo(context, '${sync.pendingCount} items still pending sync.');
        }
      }
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    final sync = ref.watch(syncStatusProvider);
    final offlineSupported = ref.read(offlineStoreProvider).isSupported;
    final bm = context.bm;
    final primary = Theme.of(context).colorScheme.primary;

    return ListView(
      padding: const EdgeInsets.all(DesignTokens.spaceLG),
      children: [
        const SaasPageHeader(
          title: 'Settings, Staff & Backup',
          subtitle: 'Manage staff & salary payouts, offline sync, and optional LAN hardware',
        ),
        const SizedBox(height: DesignTokens.spaceLG),

        if (session.isManagerOrOwner) ...[
          FadeSlideIn(
            child: SaasCard(
              padding: const EdgeInsets.all(DesignTokens.spaceLG),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Staff & Payroll', style: Theme.of(context).textTheme.titleMedium),
                          const SizedBox(height: 2),
                          Text(
                            'Configure Cashier/Manager PINs and record salary payouts as shop expenses.',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                      ElevatedButton.icon(
                        onPressed: () => _showStaffSheet(),
                        icon: const Icon(Icons.person_add_outlined, size: 17),
                        label: const Text('Add Staff'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  if (_loadingStaff)
                    const SkeletonListView(itemCount: 2, itemHeight: 60)
                  else if (_staff.isEmpty)
                    Text('No staff loaded.', style: Theme.of(context).textTheme.bodySmall)
                  else
                    ListView.separated(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: _staff.length,
                      separatorBuilder: (_, __) => Divider(height: 1, color: bm.borderSubtle),
                      itemBuilder: (_, i) {
                        final u = _staff[i];
                        final initial = u.fullName.isNotEmpty ? u.fullName[0].toUpperCase() : '?';
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Row(
                            children: [
                              CircleAvatar(
                                radius: 18,
                                backgroundColor: bm.primarySoft,
                                child: Text(
                                  initial,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: primary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      u.fullName,
                                      style: TextStyle(fontWeight: FontWeight.w600, color: bm.textPrimary),
                                    ),
                                    Text(
                                      '${u.email} • ${u.role}',
                                      style: TextStyle(fontSize: 12, color: bm.textMuted),
                                    ),
                                  ],
                                ),
                              ),
                              OutlinedButton.icon(
                                onPressed: () => _payStaffSalary(u),
                                icon: const Icon(Icons.payments_outlined, size: 16, color: DesignTokens.success),
                                label: const Text('Pay Salary'),
                              ),
                              const SizedBox(width: 8),
                              IconButton(
                                tooltip: 'Edit Staff / Reset PIN',
                                icon: const Icon(Icons.edit_outlined, size: 19),
                                onPressed: () => _showStaffSheet(existing: u),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: DesignTokens.spaceLG),
        ],

        if (offlineSupported) ...[
          FadeSlideIn(
            child: SaasCard(
              padding: const EdgeInsets.all(DesignTokens.spaceLG),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Offline Queue & Server Sync', style: Theme.of(context).textTheme.titleMedium),
                        const SizedBox(height: 6),
                        StatusPill(
                          label: sync.pendingCount == 0
                              ? 'All bills synced with server'
                              : '${sync.pendingCount} offline bills waiting to sync',
                          color: sync.pendingCount == 0 ? DesignTokens.success : DesignTokens.warning,
                          backgroundColor: sync.pendingCount == 0 ? DesignTokens.successBg : DesignTokens.warningBg,
                          icon: sync.pendingCount == 0 ? Icons.cloud_done_rounded : Icons.cloud_upload_rounded,
                        ),
                      ],
                    ),
                  ),
                  ElevatedButton.icon(
                    onPressed: _syncing ? null : _syncNow,
                    icon: _syncing
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(Icons.sync_rounded),
                    label: Text(_syncing ? 'Syncing...' : 'Sync Now'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: DesignTokens.spaceLG),
        ],

        Text(
          'Optional: LAN Printer & Multi-Device Sync',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 4),
        Text(
          'Single-device and cloud billing work without LAN. Only configure below if you use a Wi-Fi thermal printer or secondary mobile terminals on the same network.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: DesignTokens.spaceMD),

        FadeSlideIn(
          child: SaasCard(
            padding: const EdgeInsets.all(DesignTokens.spaceLG),
            child: Row(
              children: [
                QrImageView(
                  data: session.serverBaseUrl,
                  size: 88,
                  backgroundColor: Colors.white,
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Optional Multi-Device LAN QR',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Shop: ${session.businessName}${session.shopCode.isNotEmpty ? ' (${session.shopCode})' : ''}',
                        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Secondary phones on the same Wi-Fi can scan this QR instead of typing ${session.serverBaseUrl}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: DesignTokens.spaceMD),

        FadeSlideIn(
          child: SaasCard(
            padding: const EdgeInsets.all(DesignTokens.spaceLG),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Optional 80mm LAN Thermal Printer', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 4),
                Text(
                  'Connect a network ESC/POS receipt printer on the same Wi-Fi/LAN. Standard PDF printing works without this.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    SizedBox(
                      width: 210,
                      child: TextField(
                        controller: _printerIpCtrl,
                        decoration: const InputDecoration(labelText: 'Printer IP Address'),
                      ),
                    ),
                    SizedBox(
                      width: 110,
                      child: TextField(
                        controller: _printerPortCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Port'),
                      ),
                    ),
                    ElevatedButton.icon(
                      onPressed: _printingTest ? null : _testPrint,
                      icon: _printingTest
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          : const Icon(Icons.print_rounded),
                      label: Text(_printingTest ? 'Printing...' : '1-Click Test Print'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
