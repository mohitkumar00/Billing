import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/constants/design_tokens.dart';
import '../../core/localization/app_localizations.dart';
import '../../core/network/billmate_api.dart';
import '../../core/network/models.dart';
import '../../core/utils/excel_import_service.dart';
import '../../core/utils/indian_retail_helpers.dart';
import '../../shared/widgets/state_views.dart';

class InventoryPage extends ConsumerStatefulWidget {
  const InventoryPage({super.key});

  @override
  ConsumerState<InventoryPage> createState() => _InventoryPageState();
}

class _InventoryPageState extends ConsumerState<InventoryPage> {
  bool _loading = true;
  String? _error;
  List<ProductDto> _products = const [];
  String _search = '';
  String _stockFilter = 'All'; // All, Low, Out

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
      final list = await ref.read(billMateApiProvider).searchProducts(q: _search, limit: 100);
      if (mounted) {
        setState(() {
          _products = list;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'Could not load stock items.';
          _loading = false;
        });
      }
    }
  }

  Future<void> _showAddProductSheet(AppLocalizations l10n) async {
    final nameCtrl = TextEditingController();
    final priceCtrl = TextEditingController();
    final stockCtrl = TextEditingController(text: '0');
    final unitCtrl = TextEditingController(text: 'PCS');
    final barcodeCtrl = TextEditingController();
    final mrpCtrl = TextEditingController();
    final skuCtrl = TextEditingController();
    final lowStockCtrl = TextEditingController(text: '5');
    double gstRate = 0;
    bool showMore = false;

    final created = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: DesignTokens.surfaceCard,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => SingleChildScrollView(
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
              Text(l10n.tr('stock_add_item'), style: Theme.of(ctx).textTheme.titleMedium),
              const SizedBox(height: 14),
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Item Name *'),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: priceCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Selling Price (₹) *'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: stockCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Opening Stock *'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: unitCtrl,
                decoration: const InputDecoration(labelText: 'Unit (PCS / KG / LTR)'),
              ),
              const SizedBox(height: 8),
              InkWell(
                onTap: () => setModalState(() => showMore = !showMore),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    children: [
                      const Icon(Icons.tune_rounded, size: 18, color: DesignTokens.textSecondary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          l10n.tr('stock_more_details'),
                          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                        ),
                      ),
                      Icon(showMore ? Icons.expand_less : Icons.expand_more),
                    ],
                  ),
                ),
              ),
              if (showMore) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: barcodeCtrl,
                        decoration: const InputDecoration(labelText: 'Barcode'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: skuCtrl,
                        decoration: const InputDecoration(labelText: 'SKU (Auto if blank)'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: mrpCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'MRP (₹)'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: lowStockCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Low Stock Alert'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final g in [0.0, 5.0, 12.0, 18.0, 28.0])
                      ChoiceChip(
                        selected: gstRate == g,
                        label: Text('GST ${g.toInt()}%'),
                        onSelected: (_) => setModalState(() => gstRate = g),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 16),
              SizedBox(
                height: 50,
                child: ElevatedButton(
                  onPressed: () async {
                    final name = nameCtrl.text.trim();
                    final price = double.tryParse(priceCtrl.text.trim()) ?? 0;
                    if (name.isEmpty || price <= 0) return;
                    final sku = skuCtrl.text.trim().isEmpty
                        ? 'SKU-${DateTime.now().millisecondsSinceEpoch % 100000}'
                        : skuCtrl.text.trim();
                    await ref.read(billMateApiProvider).createProduct({
                      'name': name,
                      'sku': sku,
                      if (barcodeCtrl.text.trim().isNotEmpty) 'barcode': barcodeCtrl.text.trim(),
                      'sellingPrice': price,
                      'mrp': double.tryParse(mrpCtrl.text.trim()) ?? price,
                      'openingStock': double.tryParse(stockCtrl.text.trim()) ?? 0,
                      'lowStockThreshold': double.tryParse(lowStockCtrl.text.trim()) ?? 5,
                      'unit': unitCtrl.text.trim().isEmpty ? 'PCS' : unitCtrl.text.trim().toUpperCase(),
                      'gstRate': gstRate,
                      'isTaxInclusive': true,
                    });
                    if (ctx.mounted) Navigator.pop(ctx, true);
                  },
                  child: const Text('Save Item'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (created == true) _load();
  }

  Future<void> _adjustStock(ProductDto p) async {
    final deltaCtrl = TextEditingController(text: '10');
    final adjusted = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: DesignTokens.surfaceCard,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Adjust Stock — ${p.name}', style: Theme.of(ctx).textTheme.titleMedium),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                for (final d in ['+1', '+10', '+50', '-1', '-5'])
                  ActionChip(
                    label: Text(d),
                    onPressed: () => deltaCtrl.text = d.replaceFirst('+', ''),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: deltaCtrl,
              keyboardType: const TextInputType.numberWithOptions(signed: true),
              decoration: const InputDecoration(labelText: 'Quantity Change (+ or -)'),
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: () async {
                final delta = double.tryParse(deltaCtrl.text.trim()) ?? 0;
                if (delta == 0) return;
                await ref.read(billMateApiProvider).adjustStock(
                      productId: p.id,
                      quantityDelta: delta,
                      reason: delta > 0 ? 'Stock Inward' : 'Manual Adjustment',
                    );
                if (ctx.mounted) Navigator.pop(ctx, true);
              },
              child: const Text('Update Stock'),
            ),
          ],
        ),
      ),
    );
    if (adjusted == true) _load();
  }

  Future<void> _importExcel() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['csv', 'xlsx', 'xls'],
      withData: true,
    );
    if (picked == null || picked.files.single.bytes == null) return;
    final file = picked.files.single;
    final items = ExcelImportService.parseBytes(file.bytes!, file.name);
    if (items.isEmpty) return;
    await ref.read(billMateApiProvider).bulkImportProducts(
          items.map((e) => e.toJson()).toList(),
        );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Imported ${items.length} items!')),
      );
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations(ref.watch(localeProvider));
    final filtered = _products.where((p) {
      if (_stockFilter == 'Low') return p.isLowStock;
      if (_stockFilter == 'Out') return p.isOutOfStock;
      return true;
    }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Column(
            children: [
              Wrap(
                spacing: 10,
                runSpacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 280,
                    child: TextField(
                      decoration: InputDecoration(
                        hintText: l10n.tr('stock_search'),
                        prefixIcon: const Icon(Icons.search_rounded),
                      ),
                      onChanged: (v) {
                        _search = v;
                        _load();
                      },
                    ),
                  ),
                  ElevatedButton.icon(
                    onPressed: () => _showAddProductSheet(l10n),
                    icon: const Icon(Icons.add_rounded),
                    label: Text(l10n.tr('stock_add_item')),
                  ),
                  OutlinedButton.icon(
                    onPressed: _importExcel,
                    icon: const Icon(Icons.upload_file_outlined),
                    label: Text(l10n.tr('stock_import_excel')),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  for (final f in ['All', 'Low', 'Out'])
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        selected: _stockFilter == f,
                        label: Text(f == 'All' ? 'All Items' : (f == 'Low' ? 'Low Stock' : 'Out of Stock')),
                        onSelected: (_) => setState(() => _stockFilter = f),
                      ),
                    ),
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
                  : filtered.isEmpty
                      ? EmptyStateView(
                          icon: Icons.inventory_2_outlined,
                          title: 'No stock items yet',
                          subtitle: 'Add your first item or import from an Excel/CSV file.',
                          actionLabel: l10n.tr('stock_add_item'),
                          onAction: () => _showAddProductSheet(l10n),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.all(16),
                          itemCount: filtered.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 8),
                          itemBuilder: (_, i) {
                            final p = filtered[i];
                            final color = p.isOutOfStock
                                ? DesignTokens.danger
                                : (p.isLowStock ? DesignTokens.warning : DesignTokens.success);
                            final bg = p.isOutOfStock
                                ? DesignTokens.dangerBg
                                : (p.isLowStock ? DesignTokens.warningBg : DesignTokens.successBg);

                            return Card(
                              child: ListTile(
                                minTileHeight: 68,
                                title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                                subtitle: Text('Selling: ${formatInr(p.sellingPrice)} • SKU: ${p.sku}'),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    StatusPill(
                                      label: '${p.currentStock.toStringAsFixed(0)} ${p.unit}',
                                      color: color,
                                      backgroundColor: bg,
                                    ),
                                    const SizedBox(width: 8),
                                    OutlinedButton(
                                      onPressed: () => _adjustStock(p),
                                      child: Text(l10n.tr('stock_adjust')),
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
