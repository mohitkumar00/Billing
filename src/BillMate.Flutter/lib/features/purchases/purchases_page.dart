import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/constants/design_tokens.dart';
import '../../core/localization/app_localizations.dart';
import '../../core/network/api_error.dart';
import '../../core/network/billmate_api.dart';
import '../../core/network/models.dart';
import '../../core/utils/indian_retail_helpers.dart';
import '../../shared/theme/app_theme.dart';
import '../../shared/widgets/app_animations.dart';
import '../../shared/widgets/saas_components.dart';
import '../../shared/widgets/state_views.dart';

class _PoDraftLine {
  final ProductDto product;
  double qty;
  double unitCost;
  double taxAmount;

  _PoDraftLine({
    required this.product,
    this.qty = 1,
    required this.unitCost,
    this.taxAmount = 0,
  });
}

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

  Future<void> _showCreatePoSheet() async {
    final api = ref.read(billMateApiProvider);
    List<SupplierDto> suppliers = const [];
    List<ProductDto> products = const [];
    List<CategoryDto> categories = const [];
    try {
      final res = await Future.wait([
        api.getSuppliers(),
        api.searchProducts(limit: 100),
        api.getCategories(),
      ]);
      suppliers = res[0] as List<SupplierDto>;
      products = res[1] as List<ProductDto>;
      categories = res[2] as List<CategoryDto>;
    } catch (e) {
      if (mounted) {
        final isHindi = ref.read(localeProvider).languageCode == 'hi';
        AppToast.showError(context, ApiErrorMapper.message(e, isHindi: isHindi));
      }
      return;
    }
    if (!mounted) return;

    SupplierDto? selectedSupplier = suppliers.firstOrNull;
    final List<_PoDraftLine> lines = [];
    final notesCtrl = TextEditingController();
    final paidCtrl = TextEditingController();
    String payMode = 'Cash';
    bool saving = false;

    final created = await showAppBottomSheet<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final total = lines.fold<double>(
            0,
            (s, l) => s + (l.qty * l.unitCost) + l.taxAmount,
          );

          return ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.85),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text('New Purchase Bill', style: Theme.of(ctx).textTheme.titleMedium),
                      ),
                      TextButton.icon(
                        onPressed: () async {
                          final added = await _showQuickAddVendor(ctx);
                          if (added != null) {
                            setModalState(() {
                              suppliers = [...suppliers, added];
                              selectedSupplier = added;
                            });
                          }
                        },
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('New Vendor'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<SupplierDto>(
                    value: selectedSupplier,
                    decoration: const InputDecoration(labelText: 'Select Vendor / Supplier *'),
                    items: [
                      for (final s in suppliers)
                        DropdownMenuItem(
                          value: s,
                          child: Text('${s.name}${s.phone != null ? ' (${s.phone})' : ''}'),
                        ),
                    ],
                    onChanged: (v) => setModalState(() => selectedSupplier = v),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Expanded(
                        child: Text('Items', style: TextStyle(fontWeight: FontWeight.w700)),
                      ),
                      OutlinedButton.icon(
                        onPressed: products.isEmpty
                            ? null
                            : () async {
                                final line = await _showAddPoLineDialog(ctx, products, categories);
                                if (line != null) {
                                  setModalState(() => lines.add(line));
                                }
                              },
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('Add Item'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (lines.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: context.bm.surfaceMuted,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        'Tap "Add Item" to add stock items to this purchase bill.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 13, color: context.bm.textSecondary),
                      ),
                    )
                  else
                    ListView.separated(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: lines.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (_, i) {
                        final l = lines[i];
                        return ListTile(
                          dense: true,
                          title: Text(l.product.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                          subtitle: Text('${l.qty} ${l.product.unit} × ${formatInr(l.unitCost)}'),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(formatInr(l.qty * l.unitCost), style: tabularMoneyStyle),
                              IconButton(
                                icon: const Icon(Icons.close_rounded, size: 18, color: DesignTokens.danger),
                                onPressed: () => setModalState(() => lines.removeAt(i)),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: notesCtrl,
                    decoration: const InputDecoration(labelText: 'Notes / Vendor Ref (Optional)'),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: paidCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          onChanged: (_) => setModalState(() {}),
                          decoration: const InputDecoration(
                            labelText: 'Amount Paid Now (₹) — Optional',
                            hintText: '0.00',
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text('Remaining Due', style: TextStyle(fontSize: 11, color: context.bm.textMuted)),
                          Text(
                            formatInr((total - (double.tryParse(paidCtrl.text.trim()) ?? 0)).clamp(0, total)),
                            style: tabularMoneyStyle.copyWith(
                              fontSize: 15,
                              color: DesignTokens.warning,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  if ((double.tryParse(paidCtrl.text.trim()) ?? 0) > 0) ...[
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final m in ['Cash', 'UPI', 'BankTransfer'])
                          ChoiceChip(
                            selected: payMode == m,
                            label: Text(m),
                            onSelected: (_) => setModalState(() => payMode = m),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Total Purchase Amount', style: TextStyle(fontWeight: FontWeight.w700)),
                      Text(formatInr(total), style: tabularMoneyStyle.copyWith(fontSize: 18)),
                    ],
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    height: 50,
                    child: ElevatedButton(
                      onPressed: saving
                          ? null
                          : () async {
                              if (selectedSupplier == null || lines.isEmpty) {
                                AppToast.showError(ctx, 'Select a vendor and add at least one item.');
                                return;
                              }
                              final paidNow = (double.tryParse(paidCtrl.text.trim()) ?? 0).clamp(0, total);
                              setModalState(() => saving = true);
                              try {
                                await api.createPurchaseOrder({
                                  'supplierId': selectedSupplier!.id,
                                  'items': lines
                                      .map(
                                        (l) => {
                                          'productId': l.product.id,
                                          'orderedQty': l.qty,
                                          'unitCost': l.unitCost,
                                          'taxAmount': l.taxAmount,
                                        },
                                      )
                                      .toList(),
                                  if (notesCtrl.text.trim().isNotEmpty)
                                    'notes': notesCtrl.text.trim(),
                                  if (paidNow > 0) 'paidAmount': paidNow,
                                  if (paidNow > 0) 'paymentMode': payMode,
                                });
                                if (ctx.mounted) Navigator.pop(ctx, true);
                              } catch (e) {
                                setModalState(() => saving = false);
                                if (ctx.mounted) {
                                  final isHindi = ref.read(localeProvider).languageCode == 'hi';
                                  AppToast.showError(ctx, ApiErrorMapper.message(e, isHindi: isHindi));
                                }
                              }
                            },
                      child: saving
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          : const Text('Save Purchase Order'),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (created == true) {
      if (mounted) AppToast.showSuccess(context, 'Purchase bill created!');
      _load();
    }
  }

  Future<SupplierDto?> _showQuickAddVendor(BuildContext parentCtx) async {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    bool saving = false;

    return showDialog<SupplierDto>(
      context: parentCtx,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: const Text('Add New Vendor'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Vendor / Agency Name *'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: phoneCtrl,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Mobile Number *'),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: saving ? null : () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: saving
                  ? null
                  : () async {
                      if (nameCtrl.text.trim().isEmpty || phoneCtrl.text.trim().isEmpty) {
                        AppToast.showError(ctx, 'Enter vendor name and phone.');
                        return;
                      }
                      setDlgState(() => saving = true);
                      try {
                        final created = await ref.read(billMateApiProvider).createSupplier({
                          'name': nameCtrl.text.trim(),
                          'phone': phoneCtrl.text.trim(),
                        });
                        if (ctx.mounted) Navigator.pop(ctx, created);
                      } catch (e) {
                        setDlgState(() => saving = false);
                        if (ctx.mounted) {
                          final isHindi = ref.read(localeProvider).languageCode == 'hi';
                          AppToast.showError(ctx, ApiErrorMapper.message(e, isHindi: isHindi));
                        }
                      }
                    },
              child: const Text('Save Vendor'),
            ),
          ],
        ),
      ),
    );
  }

  Future<_PoDraftLine?> _showAddPoLineDialog(
    BuildContext parentCtx,
    List<ProductDto> initialProducts,
    List<CategoryDto> categories,
  ) async {
    final api = ref.read(billMateApiProvider);
    List<ProductDto> visibleProducts = initialProducts;
    ProductDto? selected = initialProducts.firstOrNull;
    String? selectedParentCatId;
    String? selectedSubCatId;
    bool searching = false;
    final searchCtrl = TextEditingController();
    final qtyCtrl = TextEditingController(text: '10');
    final costCtrl = TextEditingController(
      text: selected != null
          ? (selected.purchasePrice > 0 ? selected.purchasePrice : selected.sellingPrice)
              .toStringAsFixed(2)
          : '',
    );

    Future<void> runSearch(StateSetter setDlgState) async {
      setDlgState(() => searching = true);
      try {
        final effectiveCatId = selectedSubCatId ?? selectedParentCatId;
        final res = await api.searchProducts(
          q: searchCtrl.text.trim().isEmpty ? null : searchCtrl.text.trim(),
          categoryId: effectiveCatId,
          limit: 100,
        );
        if (!parentCtx.mounted) return;
        setDlgState(() {
          visibleProducts = res;
          if (selected == null || !res.any((p) => p.id == selected!.id)) {
            selected = res.firstOrNull;
            if (selected != null) {
              costCtrl.text = (selected!.purchasePrice > 0
                      ? selected!.purchasePrice
                      : selected!.sellingPrice)
                  .toStringAsFixed(2);
            }
          }
          searching = false;
        });
      } catch (_) {
        if (parentCtx.mounted) setDlgState(() => searching = false);
      }
    }

    return showDialog<_PoDraftLine>(
      context: parentCtx,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) {
          final parentObj =
              categories.where((c) => c.id == selectedParentCatId).firstOrNull;
          final subCats = parentObj?.children ?? const <CategoryDto>[];

          return AlertDialog(
            title: const Text('Add Purchase Item'),
            content: SizedBox(
              width: 480,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (categories.isNotEmpty) ...[
                      Row(
                        children: [
                          Expanded(
                            child: DropdownButtonFormField<String?>(
                              value: selectedParentCatId,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'Category',
                                isDense: true,
                              ),
                              items: [
                                const DropdownMenuItem<String?>(
                                  value: null,
                                  child: Text('All Categories'),
                                ),
                                for (final c in categories)
                                  DropdownMenuItem<String?>(
                                    value: c.id,
                                    child: Text(c.name, overflow: TextOverflow.ellipsis),
                                  ),
                              ],
                              onChanged: (v) {
                                setDlgState(() {
                                  selectedParentCatId = v;
                                  selectedSubCatId = null;
                                });
                                runSearch(setDlgState);
                              },
                            ),
                          ),
                          if (subCats.isNotEmpty) ...[
                            const SizedBox(width: 8),
                            Expanded(
                              child: DropdownButtonFormField<String?>(
                                value: selectedSubCatId,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText: 'Subcategory',
                                  isDense: true,
                                ),
                                items: [
                                  const DropdownMenuItem<String?>(
                                    value: null,
                                    child: Text('All Subcategories'),
                                  ),
                                  for (final sub in subCats)
                                    DropdownMenuItem<String?>(
                                      value: sub.id,
                                      child: Text(sub.name, overflow: TextOverflow.ellipsis),
                                    ),
                                ],
                                onChanged: (v) {
                                  setDlgState(() => selectedSubCatId = v);
                                  runSearch(setDlgState);
                                },
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 10),
                    ],
                    TextField(
                      controller: searchCtrl,
                      decoration: InputDecoration(
                        labelText: 'Search by item name, SKU, or barcode',
                        prefixIcon: const Icon(Icons.search_rounded, size: 20),
                        isDense: true,
                        suffixIcon: searchCtrl.text.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.close_rounded, size: 18),
                                onPressed: () {
                                  searchCtrl.clear();
                                  runSearch(setDlgState);
                                },
                              )
                            : null,
                      ),
                      onChanged: (_) => runSearch(setDlgState),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      height: 200,
                      decoration: BoxDecoration(
                        border: Border.all(color: context.bm.borderSubtle),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: searching
                          ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
                          : visibleProducts.isEmpty
                              ? Center(
                                  child: Text(
                                    'No matching items found',
                                    style: TextStyle(fontSize: 13, color: context.bm.textMuted),
                                  ),
                                )
                              : ListView.separated(
                                  itemCount: visibleProducts.length,
                                  separatorBuilder: (_, __) => const Divider(height: 1),
                                  itemBuilder: (_, i) {
                                    final p = visibleProducts[i];
                                    final isSel = selected?.id == p.id;
                                    final catLabel = [
                                      if (p.parentCategoryName != null && p.parentCategoryName!.isNotEmpty)
                                        p.parentCategoryName!,
                                      if (p.categoryName != null && p.categoryName!.isNotEmpty)
                                        p.categoryName!,
                                    ].join(' › ');
                                    final meta = [
                                      if (catLabel.isNotEmpty) catLabel,
                                      'SKU: ${p.sku}',
                                      'Stock: ${p.currentStock.toStringAsFixed(0)} ${p.unit}',
                                    ].join(' • ');

                                    return ListTile(
                                      dense: true,
                                      selected: isSel,
                                      selectedTileColor: context.bm.primarySoft,
                                      title: Text(
                                        p.name,
                                        style: const TextStyle(fontWeight: FontWeight.w600),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      subtitle: Text(
                                        meta,
                                        style: const TextStyle(fontSize: 11.5),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      trailing: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            formatInr(p.purchasePrice > 0 ? p.purchasePrice : p.sellingPrice),
                                            style: tabularMoneyStyle.copyWith(fontSize: 12.5),
                                          ),
                                          if (isSel) ...[
                                            const SizedBox(width: 6),
                                            Icon(
                                              Icons.check_circle_rounded,
                                              size: 18,
                                              color: Theme.of(context).colorScheme.primary,
                                            ),
                                          ],
                                        ],
                                      ),
                                      onTap: () {
                                        setDlgState(() {
                                          selected = p;
                                          costCtrl.text = (p.purchasePrice > 0
                                                  ? p.purchasePrice
                                                  : p.sellingPrice)
                                              .toStringAsFixed(2);
                                        });
                                      },
                                    );
                                  },
                                ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: qtyCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(labelText: 'Quantity *'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: costCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: const InputDecoration(labelText: 'Unit Cost (₹) *'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
              ElevatedButton(
                onPressed: selected == null
                    ? null
                    : () {
                        final qty = double.tryParse(qtyCtrl.text.trim()) ?? 0;
                        final cost = double.tryParse(costCtrl.text.trim()) ?? 0;
                        if (qty <= 0 || cost <= 0) {
                          AppToast.showError(ctx, 'Enter valid quantity and unit cost.');
                          return;
                        }
                        Navigator.pop(ctx, _PoDraftLine(product: selected!, qty: qty, unitCost: cost));
                      },
                child: const Text('Add'),
              ),
            ],
          );
        },
      ),
    );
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
        AppToast.showSuccess(
          context,
          'Bill scanned! Vendor: ${scanned['supplierName'] ?? 'Detected'} • Items: ${(scanned['items'] as List?)?.length ?? 0}',
        );
      }
    } catch (e) {
      if (mounted) {
        final isHindi = ref.read(localeProvider).languageCode == 'hi';
        AppToast.showError(context, ApiErrorMapper.message(e, isHindi: isHindi));
      }
    }
  }

  Future<void> _receiveAndPay(PurchaseOrderDto po) async {
    final invCtrl = TextEditingController();
    final paidCtrl = TextEditingController(text: po.balanceDue.toStringAsFixed(2));
    String mode = 'Cash';
    final ok = await showAppBottomSheet<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Column(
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
                  try {
                    await ref.read(billMateApiProvider).receivePurchaseOrder(
                          poId: po.id,
                          supplierInvoiceNo: invCtrl.text.trim().isEmpty ? null : invCtrl.text.trim(),
                          paymentMode: mode,
                          paidAmount: double.tryParse(paidCtrl.text.trim()) ?? 0,
                        );
                    if (ctx.mounted) Navigator.pop(ctx, true);
                  } catch (e) {
                    if (ctx.mounted) {
                      final isHindi = ref.read(localeProvider).languageCode == 'hi';
                      AppToast.showError(ctx, ApiErrorMapper.message(e, isHindi: isHindi));
                    }
                  }
                },
                child: const Text('Confirm Stock Received'),
              ),
            ),
          ],
        ),
      ),
    );
    if (ok == true) {
      ref.read(catalogRefreshProvider.notifier).state++;
      if (mounted) AppToast.showSuccess(context, 'Stock received & payment updated!');
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations(ref.watch(localeProvider));
    final bm = context.bm;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
          child: SaasPageHeader(
            title: l10n.tr('po_title'),
            subtitle: '${_orders.length} purchase orders',
            actions: [
              OutlinedButton.icon(
                onPressed: _scanBill,
                icon: const Icon(Icons.document_scanner_outlined, size: 17),
                label: Text(l10n.tr('po_scan_bill')),
              ),
              ElevatedButton.icon(
                onPressed: _showCreatePoSheet,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: Text(l10n.tr('po_new')),
              ),
            ],
          ),
        ),
        Divider(height: 1, color: bm.borderSubtle),
        Expanded(
          child: AsyncStateSwitcher(
            loading: _loading,
            error: _error,
            isEmpty: _orders.isEmpty,
            loadingWidget: const Padding(padding: EdgeInsets.all(16), child: SkeletonListView()),
            errorWidget: ErrorStateView(message: _error ?? '', onRetry: _load),
            emptyWidget: EmptyStateView(
              icon: Icons.shopping_bag_outlined,
              title: 'No purchase bills yet',
              subtitle: 'Create a purchase bill or auto-scan a vendor bill PDF/photo.',
              actionLabel: l10n.tr('po_new'),
              onAction: _showCreatePoSheet,
            ),
            contentWidget: ListView.separated(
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
        ),
      ],
    );
  }
}
