import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/constants/design_tokens.dart';
import '../../core/localization/app_localizations.dart';
import '../../core/network/api_error.dart';
import '../../core/network/billmate_api.dart';
import '../../core/network/models.dart';
import '../../core/network/session_state.dart';
import '../../core/utils/indian_retail_helpers.dart';
import '../../shared/theme/app_theme.dart';
import '../../shared/widgets/app_animations.dart';
import '../../shared/widgets/saas_components.dart';
import '../../shared/widgets/state_views.dart';

class KhataPage extends ConsumerStatefulWidget {
  const KhataPage({super.key});

  @override
  ConsumerState<KhataPage> createState() => _KhataPageState();
}

class _KhataPageState extends ConsumerState<KhataPage> {
  bool _isCustomerTab = true;
  bool _dueOnly = false;
  bool _loading = true;
  String? _error;
  String _search = '';
  List<CustomerDto> _customers = const [];
  List<SupplierDto> _suppliers = const [];
  final Set<String> _remindedIds = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final api = ref.read(billMateApiProvider);
      if (_isCustomerTab) {
        final list = await api.searchCustomers(q: _search, limit: 80);
        if (mounted) setState(() => _customers = list);
      } else {
        final list = await api.getSuppliers(q: _search);
        if (mounted) setState(() => _suppliers = list);
      }
      if (mounted) setState(() => _loading = false);
    } catch (e) {
      if (mounted) {
        final isHindi = ref.read(localeProvider).languageCode == 'hi';
        setState(() {
          _error = ApiErrorMapper.message(e, isHindi: isHindi);
          _loading = false;
        });
      }
    }
  }

  Future<void> _recordCustomerPayment(CustomerDto c) async {
    final amtCtrl = TextEditingController(
      text: c.outstandingBalance > 0 ? c.outstandingBalance.toStringAsFixed(2) : '',
    );
    String mode = 'Cash';
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.bm.surfaceCard,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            20,
            20,
            MediaQuery.viewInsetsOf(ctx).bottom + 20,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Receive Payment — ${c.name}', style: Theme.of(ctx).textTheme.titleMedium),
              const SizedBox(height: 12),
              if (c.outstandingBalance > 0)
                Align(
                  alignment: Alignment.centerLeft,
                  child: ActionChip(
                    label: Text('Full Due: ${formatInr(c.outstandingBalance)}'),
                    onPressed: () => amtCtrl.text = c.outstandingBalance.toStringAsFixed(2),
                  ),
                ),
              const SizedBox(height: 10),
              TextField(
                controller: amtCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Amount Received (₹)'),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: [
                  for (final m in ['Cash', 'UPI', 'Card'])
                    ChoiceChip(
                      selected: mode == m,
                      label: Text(m),
                      onSelected: (_) => setModalState(() => mode = m),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              SizedBox(
                height: 50,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(backgroundColor: DesignTokens.success),
                  onPressed: () async {
                    final amt = double.tryParse(amtCtrl.text.trim()) ?? 0;
                    if (amt <= 0) {
                      AppToast.showError(ctx, 'Please enter a valid amount.');
                      return;
                    }
                    try {
                      await ref.read(billMateApiProvider).recordCustomerPayment(
                            customerId: c.id,
                            paymentMode: mode,
                            amount: amt,
                          );
                      if (ctx.mounted) Navigator.pop(ctx, true);
                    } catch (e) {
                      if (ctx.mounted) {
                        final isHindi = ref.read(localeProvider).languageCode == 'hi';
                        AppToast.showError(ctx, ApiErrorMapper.message(e, isHindi: isHindi));
                      }
                    }
                  },
                  icon: const Icon(Icons.check_circle_rounded),
                  label: const Text('Confirm Received'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (saved == true) _load();
  }

  Future<void> _recordSupplierPayment(SupplierDto s) async {
    final amtCtrl = TextEditingController(
      text: s.outstandingPayable > 0 ? s.outstandingPayable.toStringAsFixed(2) : '',
    );
    String mode = 'Cash';
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.bm.surfaceCard,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            20,
            20,
            MediaQuery.viewInsetsOf(ctx).bottom + 20,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Pay Vendor — ${s.name}', style: Theme.of(ctx).textTheme.titleMedium),
              const SizedBox(height: 12),
              TextField(
                controller: amtCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Amount Paid (₹)'),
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
                height: 50,
                child: ElevatedButton.icon(
                  onPressed: () async {
                    final amt = double.tryParse(amtCtrl.text.trim()) ?? 0;
                    if (amt <= 0) {
                      AppToast.showError(ctx, 'Please enter a valid amount.');
                      return;
                    }
                    try {
                      await ref.read(billMateApiProvider).recordSupplierPayment(
                            supplierId: s.id,
                            paymentMode: mode,
                            amount: amt,
                          );
                      if (ctx.mounted) Navigator.pop(ctx, true);
                    } catch (e) {
                      if (ctx.mounted) {
                        final isHindi = ref.read(localeProvider).languageCode == 'hi';
                        AppToast.showError(ctx, ApiErrorMapper.message(e, isHindi: isHindi));
                      }
                    }
                  },
                  icon: const Icon(Icons.check_rounded),
                  label: const Text('Confirm Payment'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (saved == true) _load();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations(ref.watch(localeProvider));
    final session = ref.watch(sessionProvider);

    final totalDue = _customers.fold<double>(
      0,
      (s, c) => s + (c.outstandingBalance > 0 ? c.outstandingBalance : 0),
    );
    final dueCount = _customers.where((c) => c.outstandingBalance > 0).length;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SaasPageHeader(
                title: l10n.tr('nav_khata'),
                subtitle: 'Customer credit & vendor payables',
                actions: [
                  SegmentedButton<bool>(
                    segments: [
                      ButtonSegment(
                        value: true,
                        icon: const Icon(Icons.people_outline_rounded, size: 17),
                        label: Text(l10n.tr('khata_customers_tab')),
                      ),
                      ButtonSegment(
                        value: false,
                        icon: const Icon(Icons.local_shipping_outlined, size: 17),
                        label: Text(l10n.tr('khata_vendors_tab')),
                      ),
                    ],
                    selected: {_isCustomerTab},
                    onSelectionChanged: (s) {
                      setState(() => _isCustomerTab = s.first);
                      _load();
                    },
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (_isCustomerTab)
                Row(
                  children: [
                    Expanded(
                      child: SaasStatCard(
                        index: 0,
                        label: l10n.tr('khata_total_due'),
                        value: formatInr(totalDue),
                        icon: Icons.account_balance_wallet_outlined,
                        accentColor: DesignTokens.danger,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: SaasStatCard(
                        index: 1,
                        label: l10n.tr('khata_customers_due'),
                        value: '$dueCount',
                        icon: Icons.people_outline_rounded,
                        accentColor: DesignTokens.warning,
                      ),
                    ),
                  ],
                ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      decoration: InputDecoration(
                        hintText: l10n.tr('khata_search'),
                        prefixIcon: const Icon(Icons.search_rounded),
                      ),
                      onChanged: (v) {
                        _search = v;
                        _load();
                      },
                    ),
                  ),
                  if (_isCustomerTab) ...[
                    const SizedBox(width: 10),
                    FilterChip(
                      selected: _dueOnly,
                      label: const Text('Due Only'),
                      onSelected: (v) => setState(() => _dueOnly = v),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: _loading
              ? const Padding(padding: EdgeInsets.all(16), child: SkeletonListView())
              : _error != null
                  ? ErrorStateView(message: _error!, onRetry: _load)
                  : _isCustomerTab
                      ? (() {
                          final list = _dueOnly
                              ? (_customers.where((c) => c.outstandingBalance > 0).toList()
                                ..sort((a, b) => b.outstandingBalance.compareTo(a.outstandingBalance)))
                              : _customers;
                          if (list.isEmpty) {
                            return const EmptyStateView(
                              icon: Icons.menu_book_rounded,
                              title: 'No customers found',
                              subtitle: 'Customers added during POS billing will appear here.',
                            );
                          }
                          return ListView.separated(
                              padding: const EdgeInsets.all(16),
                              itemCount: list.length,
                              separatorBuilder: (_, __) => const SizedBox(height: 8),
                              itemBuilder: (_, i) {
                                final c = list[i];
                                final hasDue = c.outstandingBalance > 0;
                                final reminded = _remindedIds.contains(c.id);
                                return Card(
                                  child: Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(c.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                                              if (c.phone != null)
                                                Text(
                                                  reminded ? '${c.phone!} • Reminded today ✅' : c.phone!,
                                                  style: Theme.of(context).textTheme.bodySmall,
                                                ),
                                            ],
                                          ),
                                        ),
                                        StatusPill(
                                          label: formatInr(c.outstandingBalance),
                                          color: hasDue ? DesignTokens.danger : DesignTokens.success,
                                          backgroundColor: hasDue ? DesignTokens.dangerBg : DesignTokens.successBg,
                                        ),
                                        const SizedBox(width: 8),
                                        if (hasDue)
                                          IconButton(
                                            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                                            tooltip: l10n.tr('khata_remind'),
                                            icon: Icon(
                                              reminded ? Icons.mark_chat_read_rounded : Icons.chat_rounded,
                                              color: DesignTokens.whatsApp,
                                            ),
                                            onPressed: () async {
                                              await WhatsAppShareHelper.launchKhataReminder(
                                                businessName: session.businessName,
                                                customerName: c.name,
                                                balanceDue: c.outstandingBalance,
                                                customerPhone: c.phone,
                                                upiVpa: session.upiVpa,
                                              );
                                              if (mounted) setState(() => _remindedIds.add(c.id));
                                            },
                                          ),
                                        ElevatedButton(
                                          onPressed: () => _recordCustomerPayment(c),
                                          child: Text(l10n.tr('khata_receive')),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            );
                        })()
                      : (_suppliers.isEmpty
                          ? const EmptyStateView(
                              icon: Icons.local_shipping_outlined,
                              title: 'No vendors found',
                              subtitle: 'Vendors from Purchase Orders will appear here.',
                            )
                          : ListView.separated(
                              padding: const EdgeInsets.all(16),
                              itemCount: _suppliers.length,
                              separatorBuilder: (_, __) => const SizedBox(height: 8),
                              itemBuilder: (_, i) {
                                final s = _suppliers[i];
                                final hasDue = s.outstandingPayable > 0;
                                return Card(
                                  child: ListTile(
                                    minTileHeight: 64,
                                    title: Text(s.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                                    subtitle: Text(s.phone ?? 'No phone'),
                                    trailing: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        StatusPill(
                                          label: formatInr(s.outstandingPayable),
                                          color: hasDue ? DesignTokens.danger : DesignTokens.success,
                                          backgroundColor: hasDue ? DesignTokens.dangerBg : DesignTokens.successBg,
                                        ),
                                        const SizedBox(width: 8),
                                        ElevatedButton(
                                          onPressed: () => _recordSupplierPayment(s),
                                          child: const Text('Pay'),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            )),
        ),
      ],
    );
  }
}
