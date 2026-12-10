import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/constants/design_tokens.dart';
import '../../core/localization/app_localizations.dart';
import '../../core/network/api_error.dart';
import '../../core/network/billmate_api.dart';
import '../../core/network/models.dart';
import '../../core/network/session_state.dart';
import '../../core/utils/excel_import_service.dart';
import '../../core/utils/indian_retail_helpers.dart';
import '../../shared/theme/app_theme.dart';
import '../../shared/widgets/app_animations.dart';
import '../../shared/widgets/saas_components.dart';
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
  List<CategoryDto> _categories = const [];
  List<TaxSlabDto> _taxSlabs = const [];
  String? _selectedParentCategoryId;
  String? _selectedSubCategoryId;
  String _search = '';
  String _stockFilter = 'All'; // All, Low, Out

  String? get _effectiveCategoryId =>
      _selectedSubCategoryId ?? _selectedParentCategoryId;

  CategoryDto? get _selectedParentCategory {
    if (_selectedParentCategoryId == null) return null;
    for (final c in _categories) {
      if (c.id == _selectedParentCategoryId) return c;
    }
    return null;
  }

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
      final results = await Future.wait([
        api.searchProducts(q: _search, limit: 100, categoryId: _effectiveCategoryId),
        api.getCategories(),
        api.getTaxSlabs(),
      ]);
      if (mounted) {
        setState(() {
          _products = results[0] as List<ProductDto>;
          _categories = results[1] as List<CategoryDto>;
          _taxSlabs = results[2] as List<TaxSlabDto>;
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

  Future<String?> _quickCreateCategory({String? parentId}) async {
    final ctrl = TextEditingController();
    final created = await showDialog<CategoryDto>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(parentId == null ? 'New Category' : 'New Subcategory'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: InputDecoration(
            labelText: parentId == null ? 'Category Name' : 'Subcategory Name',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              final name = ctrl.text.trim();
              if (name.isEmpty) return;
              try {
                final cat = await ref.read(billMateApiProvider).createCategory(
                      name: name,
                      parentCategoryId: parentId,
                    );
                if (ctx.mounted) Navigator.pop(ctx, cat);
              } catch (e) {
                if (ctx.mounted) {
                  AppToast.showError(ctx, ApiErrorMapper.message(e));
                }
              }
            },
            child: const Text('Create'),
          ),
        ],
      ),
    );
    if (created != null) {
      final refreshed = await ref.read(billMateApiProvider).getCategories();
      if (mounted) setState(() => _categories = refreshed);
      return created.id;
    }
    return null;
  }

  Future<void> _showAddProductSheet(AppLocalizations l10n, {ProductDto? existing}) async {
    final session = ref.read(sessionProvider);
    if (_taxSlabs.isEmpty) {
      try {
        _taxSlabs = await ref.read(billMateApiProvider).getTaxSlabs();
      } catch (_) {}
    }
    if (!mounted) return;
    final isEdit = existing != null;
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final priceCtrl = TextEditingController(
      text: existing != null ? existing.sellingPrice.toStringAsFixed(2) : '',
    );
    final purchasePriceCtrl = TextEditingController(
      text: existing != null && existing.purchasePrice > 0
          ? existing.purchasePrice.toStringAsFixed(2)
          : '',
    );
    final stockCtrl = TextEditingController(
      text: existing != null ? existing.currentStock.toStringAsFixed(0) : '0',
    );
    final unitCtrl = TextEditingController(text: existing?.unit ?? 'PCS');
    final barcodeCtrl = TextEditingController(text: existing?.barcode ?? '');
    final mrpCtrl = TextEditingController(
      text: existing != null && existing.mrp > 0 ? existing.mrp.toStringAsFixed(2) : '',
    );
    final skuCtrl = TextEditingController(text: existing?.sku ?? '');
    final lowStockCtrl = TextEditingController(
      text: existing != null ? existing.lowStockThreshold.toStringAsFixed(0) : '5',
    );
    final defaultSlab = (existing != null
            ? _taxSlabs.where((t) => (t.rate - existing.gstRate).abs() < 0.01).firstOrNull
            : null) ??
        _taxSlabs.where((t) => t.isDefault).firstOrNull ??
        _taxSlabs.firstOrNull;
    String? selectedTaxSlabId = defaultSlab?.id;
    double gstRate = existing?.gstRate ?? defaultSlab?.rate ?? 0;
    bool showMore = isEdit;
    String? selectedParentCatId;
    String? selectedSubCatId;
    if (existing?.categoryId != null) {
      for (final c in _categories) {
        if (c.id == existing!.categoryId) {
          selectedParentCatId = c.id;
          break;
        }
        for (final sub in c.children) {
          if (sub.id == existing.categoryId) {
            selectedParentCatId = c.id;
            selectedSubCatId = sub.id;
            break;
          }
        }
        if (selectedParentCatId != null) break;
      }
    }

    final created = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.bm.surfaceCard,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final parentObj = _categories
              .where((c) => c.id == selectedParentCatId)
              .firstOrNull;
          final subCats = parentObj?.children ?? const <CategoryDto>[];

          return SingleChildScrollView(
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
                Text(
                  isEdit ? 'Edit Item — ${existing.name}' : l10n.tr('stock_add_item'),
                  style: Theme.of(ctx).textTheme.titleMedium,
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Item Name *'),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String?>(
                        value: selectedParentCatId,
                        decoration: const InputDecoration(labelText: 'Category (Optional)'),
                        items: [
                          const DropdownMenuItem<String?>(
                            value: null,
                            child: Text('None'),
                          ),
                          for (final c in _categories)
                            DropdownMenuItem<String?>(
                              value: c.id,
                              child: Text(c.name),
                            ),
                        ],
                        onChanged: (v) => setModalState(() {
                          selectedParentCatId = v;
                          selectedSubCatId = null;
                        }),
                      ),
                    ),
                    if (session.isManagerOrOwner) ...[
                      const SizedBox(width: 8),
                      IconButton(
                        tooltip: 'New Category',
                        icon: const Icon(Icons.add_circle_outline_rounded),
                        onPressed: () async {
                          final id = await _quickCreateCategory();
                          if (id != null) {
                            setModalState(() {
                              selectedParentCatId = id;
                              selectedSubCatId = null;
                            });
                          }
                        },
                      ),
                    ],
                  ],
                ),
                if (selectedParentCatId != null) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String?>(
                          value: selectedSubCatId,
                          decoration: const InputDecoration(labelText: 'Subcategory (Optional)'),
                          items: [
                            const DropdownMenuItem<String?>(
                              value: null,
                              child: Text('None'),
                            ),
                            for (final sub in subCats)
                              DropdownMenuItem<String?>(
                                value: sub.id,
                                child: Text(sub.name),
                              ),
                          ],
                          onChanged: (v) => setModalState(() => selectedSubCatId = v),
                        ),
                      ),
                      if (session.isManagerOrOwner) ...[
                        const SizedBox(width: 8),
                        IconButton(
                          tooltip: 'New Subcategory',
                          icon: const Icon(Icons.add_circle_outline_rounded),
                          onPressed: () async {
                            final id = await _quickCreateCategory(parentId: selectedParentCatId);
                            if (id != null) {
                              setModalState(() => selectedSubCatId = id);
                            }
                          },
                        ),
                      ],
                    ],
                  ),
                ],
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
                  if (!isEdit) ...[
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: stockCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Opening Stock *'),
                      ),
                    ),
                  ],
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
                        controller: purchasePriceCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Purchase Price (₹)'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: mrpCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'MRP (₹)'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: lowStockCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Low Stock Alert'),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: _taxSlabs.isNotEmpty
                      ? [
                          for (final slab in _taxSlabs)
                            ChoiceChip(
                              selected: selectedTaxSlabId == slab.id,
                              label: Text(slab.name),
                              onSelected: (_) => setModalState(() {
                                selectedTaxSlabId = slab.id;
                                gstRate = slab.rate;
                              }),
                            ),
                        ]
                      : [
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
                    if (name.isEmpty || price <= 0) {
                      AppToast.showError(ctx, 'Enter item name and valid selling price.');
                      return;
                    }
                    final sku = skuCtrl.text.trim().isEmpty
                        ? 'SKU-${DateTime.now().millisecondsSinceEpoch % 100000}'
                        : skuCtrl.text.trim();
                    final effectiveCategoryId =
                        selectedSubCatId ?? selectedParentCatId;
                    final resolvedSlabId = selectedTaxSlabId ??
                        _taxSlabs
                            .where((t) => (t.rate - gstRate).abs() < 0.01)
                            .firstOrNull
                            ?.id ??
                        _taxSlabs.firstOrNull?.id;
                    if (resolvedSlabId == null || resolvedSlabId.isEmpty) {
                      AppToast.showError(ctx, 'Tax slabs not loaded yet. Please try again.');
                      return;
                    }
                    final purchasePrice = double.tryParse(purchasePriceCtrl.text.trim()) ?? 0;
                    final mrpVal = double.tryParse(mrpCtrl.text.trim()) ?? price;
                    final lowStockVal = double.tryParse(lowStockCtrl.text.trim()) ?? 5;
                    final unitVal = unitCtrl.text.trim().isEmpty ? 'PCS' : unitCtrl.text.trim().toUpperCase();
                    try {
                      if (isEdit) {
                        await ref.read(billMateApiProvider).updateProduct(existing.id, {
                          'name': name,
                          'sku': sku,
                          'taxSlabId': resolvedSlabId,
                          if (effectiveCategoryId != null) 'categoryId': effectiveCategoryId,
                          if (barcodeCtrl.text.trim().isNotEmpty) 'barcode': barcodeCtrl.text.trim(),
                          'sellingPrice': price,
                          'purchasePrice': purchasePrice,
                          'mrp': mrpVal,
                          'lowStockThreshold': lowStockVal,
                          'unit': unitVal,
                          'isService': existing.isService,
                          'isTaxInclusive': existing.isTaxInclusive,
                        });
                      } else {
                        await ref.read(billMateApiProvider).createProduct({
                          'name': name,
                          'sku': sku,
                          'taxSlabId': resolvedSlabId,
                          if (effectiveCategoryId != null) 'categoryId': effectiveCategoryId,
                          if (barcodeCtrl.text.trim().isNotEmpty) 'barcode': barcodeCtrl.text.trim(),
                          'sellingPrice': price,
                          'purchasePrice': purchasePrice,
                          'mrp': mrpVal,
                          'openingStock': double.tryParse(stockCtrl.text.trim()) ?? 0,
                          'lowStockThreshold': lowStockVal,
                          'unit': unitVal,
                          'isTaxInclusive': true,
                        });
                      }
                      if (ctx.mounted) Navigator.pop(ctx, true);
                    } catch (e) {
                      if (ctx.mounted) {
                        final isHindi = ref.read(localeProvider).languageCode == 'hi';
                        AppToast.showError(ctx, ApiErrorMapper.message(e, isHindi: isHindi));
                      }
                    }
                  },
                  child: Text(isEdit ? 'Update Item' : 'Save Item'),
                ),
              ),
            ],
          ),
        );
      },
    ),
    );
    if (created == true) {
      ref.read(catalogRefreshProvider.notifier).state++;
      _load();
    }
  }

  Future<void> _adjustStock(ProductDto p) async {
    final isCashier = ref.read(sessionProvider).isCashierOnly;
    final deltaCtrl = TextEditingController(text: '10');
    final chips = isCashier ? const ['+1', '+10', '+50'] : const ['+1', '+10', '+50', '-1', '-5'];
    final adjusted = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: context.bm.surfaceCard,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              isCashier ? 'Add Stock — ${p.name}' : 'Adjust Stock — ${p.name}',
              style: Theme.of(ctx).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                for (final d in chips)
                  ActionChip(
                    label: Text(d),
                    onPressed: () => deltaCtrl.text = d.replaceFirst('+', ''),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: deltaCtrl,
              keyboardType: TextInputType.numberWithOptions(signed: !isCashier),
              decoration: InputDecoration(
                labelText: isCashier ? 'Quantity to Add (+)' : 'Quantity Change (+ or -)',
              ),
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: () async {
                final delta = double.tryParse(deltaCtrl.text.trim()) ?? 0;
                if (delta == 0) return;
                if (isCashier && delta < 0) {
                  AppToast.showError(ctx, 'Cashiers can only add stock, not remove it.');
                  return;
                }
                try {
                  await ref.read(billMateApiProvider).adjustStock(
                        productId: p.id,
                        quantityDelta: delta,
                        reason: delta > 0 ? 'Stock Inward' : 'Manual Adjustment',
                      );
                  if (ctx.mounted) Navigator.pop(ctx, true);
                } catch (e) {
                  if (ctx.mounted) {
                    final isHindi = ref.read(localeProvider).languageCode == 'hi';
                    AppToast.showError(ctx, ApiErrorMapper.message(e, isHindi: isHindi));
                  }
                }
              },
              child: const Text('Update Stock'),
            ),
          ],
        ),
      ),
    );
    if (adjusted == true) {
      ref.read(catalogRefreshProvider.notifier).state++;
      _load();
    }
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

  Future<void> _reorderLowStock(List<ProductDto> lowItems) async {
    final api = ref.read(billMateApiProvider);
    List<SupplierDto> suppliers = const [];
    try {
      suppliers = await api.getSuppliers();
    } catch (e) {
      if (mounted) {
        final isHindi = ref.read(localeProvider).languageCode == 'hi';
        AppToast.showError(context, ApiErrorMapper.message(e, isHindi: isHindi));
      }
      return;
    }
    if (!mounted) return;
    if (suppliers.isEmpty) {
      AppToast.showInfo(context, 'Add a vendor in Purchases first to reorder low stock.');
      return;
    }

    SupplierDto selectedSupplier = suppliers.first;
    final qtyByProduct = {
      for (final p in lowItems)
        p.id: (p.lowStockThreshold * 2 - p.currentStock).clamp(5, 100).toDouble(),
    };
    bool saving = false;

    final created = await showAppBottomSheet<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Reorder Low Stock (${lowItems.length} items)', style: Theme.of(ctx).textTheme.titleMedium),
            const SizedBox(height: 12),
            DropdownButtonFormField<SupplierDto>(
              value: selectedSupplier,
              decoration: const InputDecoration(labelText: 'Select Vendor *'),
              items: [
                for (final s in suppliers)
                  DropdownMenuItem(value: s, child: Text(s.name)),
              ],
              onChanged: (v) {
                if (v != null) setModalState(() => selectedSupplier = v);
              },
            ),
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 220),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: lowItems.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (_, i) {
                  final p = lowItems[i];
                  return ListTile(
                    dense: true,
                    title: Text(p.name),
                    subtitle: Text('Current: ${p.currentStock.toStringAsFixed(0)} ${p.unit}'),
                    trailing: Text('Order ${qtyByProduct[p.id]!.toStringAsFixed(0)} ${p.unit}', style: tabularMoneyStyle),
                  );
                },
              ),
            ),
            const SizedBox(height: 14),
            SizedBox(
              height: 50,
              child: ElevatedButton.icon(
                onPressed: saving
                    ? null
                    : () async {
                        setModalState(() => saving = true);
                        try {
                          await api.createPurchaseOrder({
                            'supplierId': selectedSupplier.id,
                            'items': lowItems
                                .map(
                                  (p) => {
                                    'productId': p.id,
                                    'orderedQty': qtyByProduct[p.id]!,
                                    'unitCost': p.purchasePrice > 0 ? p.purchasePrice : p.sellingPrice,
                                    'taxAmount': 0,
                                  },
                                )
                                .toList(),
                            'notes': 'Auto-generated from Low Stock Reorder',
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
                icon: const Icon(Icons.shopping_bag_rounded),
                label: Text(saving ? 'Creating PO...' : 'Create Purchase Order'),
              ),
            ),
          ],
        ),
      ),
    );
    if (created == true && mounted) {
      AppToast.showSuccess(context, 'Purchase Order created for low stock items!');
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations(ref.watch(localeProvider));
    final session = ref.watch(sessionProvider);
    final bm = context.bm;
    final filtered = _products.where((p) {
      if (_stockFilter == 'Low') return p.isLowStock;
      if (_stockFilter == 'Out') return p.isOutOfStock;
      return true;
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
                title: l10n.tr('nav_stock'),
                subtitle: '${_products.length} products in catalog',
                actions: [
                  if (session.isManagerOrOwner &&
                      _products.any((p) => p.isLowStock || p.isOutOfStock))
                    OutlinedButton.icon(
                      onPressed: () => _reorderLowStock(
                        _products.where((p) => p.isLowStock || p.isOutOfStock).toList(),
                      ),
                      icon: const Icon(Icons.shopping_bag_outlined, size: 17, color: DesignTokens.warning),
                      label: const Text('Reorder Low Stock'),
                    ),
                  if (session.isManagerOrOwner)
                    OutlinedButton.icon(
                      onPressed: _importExcel,
                      icon: const Icon(Icons.upload_file_outlined, size: 17),
                      label: Text(l10n.tr('stock_import_excel')),
                    ),
                  ElevatedButton.icon(
                    onPressed: () => _showAddProductSheet(l10n),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: Text(l10n.tr('stock_add_item')),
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
                    width: 260,
                    child: TextField(
                      decoration: InputDecoration(
                        hintText: l10n.tr('stock_search'),
                        prefixIcon: const Icon(Icons.search_rounded, size: 19),
                      ),
                      onChanged: (v) {
                        _search = v;
                        _load();
                      },
                    ),
                  ),
                  for (final f in ['All', 'Low', 'Out'])
                    ChoiceChip(
                      selected: _stockFilter == f,
                      label: Text(f == 'All' ? 'All Items' : (f == 'Low' ? 'Low Stock' : 'Out of Stock')),
                      onSelected: (_) => setState(() => _stockFilter = f),
                    ),
                ],
              ),
              if (_categories.isNotEmpty) ...[
                const SizedBox(height: 8),
                SizedBox(
                  height: 38,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          selected: _selectedParentCategoryId == null,
                          label: const Text('All Categories'),
                          onSelected: (_) {
                            setState(() {
                              _selectedParentCategoryId = null;
                              _selectedSubCategoryId = null;
                            });
                            _load();
                          },
                        ),
                      ),
                      for (final c in _categories)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            selected: _selectedParentCategoryId == c.id,
                            label: Text(c.name),
                            onSelected: (_) {
                              setState(() {
                                _selectedParentCategoryId = c.id;
                                _selectedSubCategoryId = null;
                              });
                              _load();
                            },
                          ),
                        ),
                    ],
                  ),
                ),
                if (_selectedParentCategory != null &&
                    _selectedParentCategory!.children.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  SizedBox(
                    height: 36,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            selected: _selectedSubCategoryId == null,
                            label: Text('All ${_selectedParentCategory!.name}'),
                            onSelected: (_) {
                              setState(() => _selectedSubCategoryId = null);
                              _load();
                            },
                          ),
                        ),
                        for (final sub in _selectedParentCategory!.children)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              selected: _selectedSubCategoryId == sub.id,
                              label: Text(sub.name),
                              onSelected: (_) {
                                setState(() => _selectedSubCategoryId = sub.id);
                                _load();
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ],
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
                          icon: Icons.inventory_2_outlined,
                          title: 'No stock items yet',
                          subtitle: 'Add your first item or import from an Excel/CSV file.',
                          actionLabel: l10n.tr('stock_add_item'),
                          onAction: () => _showAddProductSheet(l10n),
                        )
                      : LayoutBuilder(
                          builder: (context, c) {
                            if (c.maxWidth >= 820) {
                              return SingleChildScrollView(
                                padding: const EdgeInsets.all(16),
                                child: SaasTableCard(
                                  headers: [
                                    Expanded(flex: 3, child: Text('PRODUCT / SKU', style: Theme.of(context).textTheme.labelSmall)),
                                    Expanded(flex: 2, child: Text('SELLING PRICE', style: Theme.of(context).textTheme.labelSmall)),
                                    Expanded(flex: 2, child: Text('STOCK LEVEL', style: Theme.of(context).textTheme.labelSmall)),
                                    const SizedBox(width: 110),
                                  ],
                                  itemCount: filtered.length,
                                  rowBuilder: (_, i) {
                                    final p = filtered[i];
                                    final color = p.isOutOfStock
                                        ? DesignTokens.danger
                                        : (p.isLowStock ? DesignTokens.warning : DesignTokens.success);
                                    final bg = p.isOutOfStock
                                        ? DesignTokens.dangerBg
                                        : (p.isLowStock ? DesignTokens.warningBg : DesignTokens.successBg);
                                    return Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            flex: 3,
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text(p.name, style: TextStyle(fontWeight: FontWeight.w600, color: bm.textPrimary)),
                                                Text('SKU: ${p.sku}', style: TextStyle(fontSize: 12, color: bm.textMuted)),
                                              ],
                                            ),
                                          ),
                                          Expanded(
                                            flex: 2,
                                            child: Text(
                                              formatInr(p.sellingPrice),
                                              style: tabularMoneyStyle.copyWith(color: bm.textPrimary),
                                            ),
                                          ),
                                          Expanded(
                                            flex: 2,
                                            child: Align(
                                              alignment: Alignment.centerLeft,
                                              child: StatusPill(
                                                label: '${p.currentStock.toStringAsFixed(0)} ${p.unit}',
                                                color: color,
                                                backgroundColor: bg,
                                              ),
                                            ),
                                          ),
                                          SizedBox(
                                            width: 110,
                                            child: Align(
                                              alignment: Alignment.centerRight,
                                              child: OutlinedButton(
                                                onPressed: () => _adjustStock(p),
                                                child: Text(session.isCashierOnly ? '+ Add Stock' : l10n.tr('stock_adjust')),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    );
                                  },
                                ),
                              );
                            }
                            return ListView.separated(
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

                                return SaasCard(
                                  child: ListTile(
                                    minTileHeight: 68,
                                    title: Text(p.name, style: TextStyle(fontWeight: FontWeight.w600, color: bm.textPrimary)),
                                    subtitle: Text(
                                      p.purchasePrice > 0
                                          ? 'Sell: ${formatInr(p.sellingPrice)} • Buy: ${formatInr(p.purchasePrice)} • SKU: ${p.sku}'
                                          : 'Selling: ${formatInr(p.sellingPrice)} • SKU: ${p.sku}',
                                      style: TextStyle(color: bm.textSecondary),
                                    ),
                                    trailing: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        StatusPill(
                                          label: '${p.currentStock.toStringAsFixed(0)} ${p.unit}',
                                          color: color,
                                          backgroundColor: bg,
                                        ),
                                        if (session.isManagerOrOwner) ...[
                                          const SizedBox(width: 4),
                                          IconButton(
                                            tooltip: 'Edit Item',
                                            icon: Icon(Icons.edit_outlined, size: 20, color: bm.textSecondary),
                                            onPressed: () => _showAddProductSheet(l10n, existing: p),
                                          ),
                                        ],
                                        const SizedBox(width: 4),
                                        OutlinedButton(
                                          onPressed: () => _adjustStock(p),
                                          child: Text(session.isCashierOnly ? '+ Add Stock' : l10n.tr('stock_adjust')),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            );
                          },
                        ),
        ),
      ],
    );
  }
}
