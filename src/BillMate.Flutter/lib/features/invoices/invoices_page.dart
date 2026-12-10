import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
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

class InvoicesPage extends ConsumerStatefulWidget {
  const InvoicesPage({super.key});

  @override
  ConsumerState<InvoicesPage> createState() => _InvoicesPageState();
}

class _InvoicesPageState extends ConsumerState<InvoicesPage> {
  bool _loading = true;
  String? _error;
  List<InvoiceSummaryDto> _bills = const [];
  InvoiceSummaryDto? _selected;
  InvoiceDto? _selectedDetail;
  String _range = 'Month'; // Today, Week, Month
  String? _statusFilter;
  String _search = '';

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
      final now = DateTime.now();
      final from = switch (_range) {
        'Today' => DateTime(now.year, now.month, now.day),
        'Week' => now.subtract(const Duration(days: 7)),
        _ => DateTime(now.year, now.month, 1),
      };
      final list = await ref.read(billMateApiProvider).queryInvoices(
            from: from,
            to: now,
            status: _statusFilter,
            pageSize: 60,
          );
      if (mounted) {
        setState(() {
          _bills = list;
          _loading = false;
        });
      }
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

  Future<void> _selectBill(InvoiceSummaryDto summary) async {
    setState(() {
      _selected = summary;
      _selectedDetail = null;
    });
    try {
      final detail = await ref.read(billMateApiProvider).getInvoiceById(summary.id);
      if (mounted) setState(() => _selectedDetail = detail);
    } catch (_) {}

    if (mounted && MediaQuery.sizeOf(context).width < 900) {
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: context.bm.surfaceCard,
        builder: (ctx) => SizedBox(
          height: MediaQuery.sizeOf(ctx).height * 0.8,
          child: _buildDetailPane(context),
        ),
      );
    }
  }

  Future<void> _cancelInvoice(String id) async {
    final reasonCtrl = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cancel Bill?'),
        content: TextField(
          controller: reasonCtrl,
          decoration: const InputDecoration(labelText: 'Reason for cancellation'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep Bill')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: DesignTokens.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Confirm Cancel'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      try {
        await ref.read(billMateApiProvider).cancelInvoice(
              id,
              reasonCtrl.text.trim().isEmpty ? 'Cancelled by shop' : reasonCtrl.text.trim(),
            );
        if (mounted) AppToast.showSuccess(context, 'Bill cancelled.');
        await _load();
      } catch (e) {
        if (mounted) {
          final isHindi = ref.read(localeProvider).languageCode == 'hi';
          AppToast.showError(context, ApiErrorMapper.message(e, isHindi: isHindi));
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations(ref.watch(localeProvider));
    final isDesktop = MediaQuery.sizeOf(context).width >= 900;
    final bm = context.bm;
    final primary = Theme.of(context).colorScheme.primary;
    final filtered = _bills.where((b) {
      if (_search.isEmpty) return true;
      final q = _search.toLowerCase();
      return b.invoiceNumber.toLowerCase().contains(q) ||
          (b.customerName?.toLowerCase().contains(q) ?? false);
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SaasPageHeader(
                title: l10n.tr('nav_invoices'),
                subtitle: '${filtered.length} bills in $_range',
                actions: [
                  ElevatedButton.icon(
                    onPressed: () => context.go('/pos'),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: Text(l10n.tr('dash_new_bill')),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 280,
                    child: TextField(
                      decoration: InputDecoration(
                        hintText: l10n.tr('inv_search'),
                        prefixIcon: const Icon(Icons.search_rounded, size: 19),
                      ),
                      onChanged: (v) => setState(() => _search = v),
                    ),
                  ),
                  for (final r in ['Today', 'Week', 'Month'])
                    ChoiceChip(
                      selected: _range == r,
                      label: Text(r),
                      onSelected: (_) {
                        setState(() => _range = r);
                        _load();
                      },
                    ),
                  for (final s in [null, 'Paid', 'Partial', 'Cancelled'])
                    ChoiceChip(
                      selected: _statusFilter == s,
                      label: Text(s ?? 'All Status'),
                      onSelected: (_) {
                        setState(() => _statusFilter = s);
                        _load();
                      },
                    ),
                ],
              ),
            ],
          ),
        ),
        Divider(height: 1, color: bm.borderSubtle),
        Expanded(
          child: _loading
              ? const Padding(padding: EdgeInsets.all(16), child: SkeletonListView())
              : _error != null
                  ? ErrorStateView(message: _error!, onRetry: _load)
                  : filtered.isEmpty
                      ? EmptyStateView(
                          icon: Icons.receipt_long_rounded,
                          title: l10n.tr('inv_empty'),
                          subtitle: 'Try changing the date range or create a new bill.',
                          actionLabel: l10n.tr('dash_new_bill'),
                          onAction: () => context.go('/pos'),
                        )
                      : Row(
                          children: [
                            Expanded(
                              flex: 2,
                              child: ListView.separated(
                                padding: const EdgeInsets.all(16),
                                itemCount: filtered.length,
                                separatorBuilder: (_, __) => const SizedBox(height: 8),
                                itemBuilder: (ctx, i) {
                                  final b = filtered[i];
                                  final selected = _selected?.id == b.id;
                                  final color = b.status == 'Cancelled'
                                      ? DesignTokens.danger
                                      : (b.balanceDue > 0 ? DesignTokens.warning : DesignTokens.success);
                                  final bg = b.status == 'Cancelled'
                                      ? DesignTokens.dangerBg
                                      : (b.balanceDue > 0 ? DesignTokens.warningBg : DesignTokens.successBg);

                                  return SaasCard(
                                    backgroundColor: selected ? bm.primarySoft : bm.surfaceCard,
                                    borderColor: selected ? primary : bm.borderSubtle,
                                    child: ListTile(
                                      minTileHeight: 64,
                                      title: Text(
                                        b.invoiceNumber,
                                        style: TextStyle(fontWeight: FontWeight.w600, color: bm.textPrimary),
                                      ),
                                      subtitle: Text(
                                        b.customerName ?? 'Walk-in Customer',
                                        style: TextStyle(color: bm.textSecondary),
                                      ),
                                      trailing: Column(
                                        mainAxisAlignment: MainAxisAlignment.center,
                                        crossAxisAlignment: CrossAxisAlignment.end,
                                        children: [
                                          Text(
                                            formatInr(b.grandTotal),
                                            style: tabularMoneyStyle.copyWith(color: bm.textPrimary),
                                          ),
                                          const SizedBox(height: 4),
                                          StatusPill(label: b.status, color: color, backgroundColor: bg),
                                        ],
                                      ),
                                      onTap: () => _selectBill(b),
                                    ),
                                  );
                                },
                              ),
                            ),
                            if (isDesktop)
                              Expanded(
                                flex: 3,
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: bm.surfaceCard,
                                    border: Border(left: BorderSide(color: bm.borderSubtle)),
                                  ),
                                  child: _buildDetailPane(context),
                                ),
                              ),
                          ],
                        ),
        ),
      ],
    );
  }

  Widget _buildDetailPane(BuildContext context) {
    final session = ref.watch(sessionProvider);
    final summary = _selected;
    if (summary == null) {
      return const EmptyStateView(
        icon: Icons.touch_app_rounded,
        title: 'Select a bill to view details',
        subtitle: 'Tap any bill on the left to view items, share on WhatsApp, or print.',
      );
    }
    final detail = _selectedDetail;
    return Padding(
      padding: const EdgeInsets.all(DesignTokens.spaceLG),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(summary.invoiceNumber, style: Theme.of(context).textTheme.headlineSmall),
                    Text(
                      summary.customerName ?? 'Walk-in Customer',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                onSelected: (v) async {
                  if (v == 'convert') {
                    await ref.read(billMateApiProvider).convertQuotationToInvoice(summary.id);
                    await _load();
                  } else if (v == 'cancel') {
                    await _cancelInvoice(summary.id);
                  }
                },
                itemBuilder: (_) => [
                  if (summary.invoiceType == 'Quotation')
                    const PopupMenuItem(value: 'convert', child: Text('Convert to Tax Bill')),
                  if (summary.status != 'Cancelled' && session.isManagerOrOwner)
                    const PopupMenuItem(
                      value: 'cancel',
                      child: Text('Cancel Bill', style: TextStyle(color: DesignTokens.danger)),
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(backgroundColor: DesignTokens.whatsApp),
                onPressed: () => WhatsAppShareHelper.launchInvoiceShare(
                  businessName: session.businessName,
                  invoiceNumber: summary.invoiceNumber,
                  grandTotal: summary.grandTotal,
                  balanceDue: summary.balanceDue,
                  customerPhone: summary.customerPhone,
                  upiVpa: session.upiVpa,
                ),
                icon: const Icon(Icons.chat_rounded),
                label: const Text('Share on WhatsApp'),
              ),
              OutlinedButton.icon(
                onPressed: () => context.go('/pdf/${summary.id}?number=${summary.invoiceNumber}'),
                icon: const Icon(Icons.picture_as_pdf_outlined),
                label: const Text('View / Print PDF'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          const Divider(),
          Expanded(
            child: detail == null
                ? const Padding(padding: EdgeInsets.all(16), child: SkeletonListView(itemCount: 3))
                : ListView.separated(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    itemCount: detail.items.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (_, i) {
                      final line = detail.items[i];
                      return ListTile(
                        title: Text(line.productName, style: const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text('${line.quantity} × ${formatInr(line.unitPrice)}'),
                        trailing: Text(formatInr(line.lineTotal), style: tabularMoneyStyle),
                      );
                    },
                  ),
          ),
          const Divider(),
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('Grand Total', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                Text(
                  formatInr(summary.grandTotal),
                  style: tabularMoneyStyle.copyWith(fontSize: 20),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
