import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/constants/design_tokens.dart';
import '../../core/localization/app_localizations.dart';
import '../../core/network/billmate_api.dart';
import '../../core/network/models.dart';
import '../../core/utils/indian_retail_helpers.dart';
import '../../shared/widgets/state_views.dart';

class PurchasesPage extends ConsumerStatefulWidget {
  const PurchasesPage({super.key});

  @override
  ConsumerState<PurchasesPage> createState() => _PurchasesPageState();
}

class _PurchasesPageState extends ConsumerState<PurchasesPage> {
  bool _loading = true;
  String? _error;
  List<PurchaseOrderDto> _orders = const [];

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
      final list = await ref.read(billMateApiProvider).getPurchaseOrders();
      if (mounted) {
        setState(() {
          _orders = list;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'Could not load purchase bills.';
          _loading = false;
        });
      }
    }
  }

  Future<void> _scanBill() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png'],
      withData: true,
    );
    if (picked == null || picked.files.single.bytes == null) return;
    final file = picked.files.single;
    try {
      final scanned = await ref
          .read(billMateApiProvider)
          .scanPurchaseBill(file.bytes!, file.name);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Bill scanned! Vendor: ${scanned['supplierName'] ?? 'Detected'} • Items: ${(scanned['items'] as List?)?.length ?? 0}',
            ),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not auto-scan bill.')),
        );
      }
    }
  }

  Future<void> _receiveAndPay(PurchaseOrderDto po) async {
    final invCtrl = TextEditingController();
    final paidCtrl = TextEditingController(text: po.balanceDue.toStringAsFixed(2));
    String mode = 'Cash';
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: DesignTokens.surfaceCard,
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
              Text('Receive & Pay — ${po.poNumber}', style: Theme.of(ctx).textTheme.titleMedium),
              const SizedBox(height: 12),
              TextField(
                controller: invCtrl,
                decoration: const InputDecoration(labelText: 'Vendor Bill No (Optional)'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: paidCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Amount Paid Now (₹)'),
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
                child: ElevatedButton(
                  onPressed: () async {
                    await ref.read(billMateApiProvider).receivePurchaseOrder(
                          poId: po.id,
                          supplierInvoiceNo: invCtrl.text.trim().isEmpty ? null : invCtrl.text.trim(),
                          paymentMode: mode,
                          paidAmount: double.tryParse(paidCtrl.text.trim()) ?? 0,
                        );
                    if (ctx.mounted) Navigator.pop(ctx, true);
                  },
                  child: const Text('Confirm Stock Received'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (ok == true) _load();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations(ref.watch(localeProvider));

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(l10n.tr('po_title'), style: Theme.of(context).textTheme.titleMedium),
              ),
              OutlinedButton.icon(
                onPressed: _scanBill,
                icon: const Icon(Icons.document_scanner_outlined),
                label: Text(l10n.tr('po_scan_bill')),
              ),
            ],
          ),
        ),
        Expanded(
          child: _loading
              ? const Padding(padding: EdgeInsets.all(16), child: SkeletonListView())
              : _error != null
                  ? ErrorStateView(message: _error!, onRetry: _load)
                  : _orders.isEmpty
                      ? EmptyStateView(
                          icon: Icons.shopping_bag_outlined,
                          title: 'No purchase bills yet',
                          subtitle: 'Scan a vendor bill PDF/photo to auto-import stock.',
                          actionLabel: l10n.tr('po_scan_bill'),
                          onAction: _scanBill,
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.all(16),
                          itemCount: _orders.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 8),
                          itemBuilder: (_, i) {
                            final po = _orders[i];
                            final hasDue = po.balanceDue > 0;
                            return Card(
                              child: Padding(
                                padding: const EdgeInsets.all(14),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            '${po.poNumber} • ${po.supplierName}',
                                            style: const TextStyle(fontWeight: FontWeight.w700),
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            'Total: ${formatInr(po.totalAmount)} • Paid: ${formatInr(po.paidAmount)}',
                                            style: Theme.of(context).textTheme.bodySmall,
                                          ),
                                        ],
                                      ),
                                    ),
                                    StatusPill(
                                      label: hasDue ? 'Due ${formatInr(po.balanceDue)}' : po.status,
                                      color: hasDue ? DesignTokens.danger : DesignTokens.success,
                                      backgroundColor: hasDue ? DesignTokens.dangerBg : DesignTokens.successBg,
                                    ),
                                    const SizedBox(width: 8),
                                    if (po.status != 'Received')
                                      ElevatedButton(
                                        onPressed: () => _receiveAndPay(po),
                                        child: Text(l10n.tr('po_receive_pay')),
                                      ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
        ),
      ],
    );
  }
}
