import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:printing/printing.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../core/constants/design_tokens.dart';
import '../../core/localization/app_localizations.dart';
import '../../core/network/api_error.dart';
import '../../core/network/billmate_api.dart';
import '../../core/network/models.dart';
import '../../core/network/session_state.dart';
import '../../core/offline/offline_sync_coordinator.dart';
import '../../core/utils/indian_retail_helpers.dart';
import '../../shared/theme/app_theme.dart';
import '../../shared/widgets/app_animations.dart';
import '../../shared/widgets/barcode_wedge_listener.dart';
import '../../shared/widgets/saas_components.dart';
import '../../shared/widgets/state_views.dart';

class _CartLine {
  final ProductDto product;
  double quantity;
  double discountPercent;
  final TextEditingController discountCtrl;

  _CartLine({required this.product})
      : quantity = 1,
        discountPercent = 0,
        discountCtrl = TextEditingController();

  double get grossAmount => product.sellingPrice * quantity;

  double get discountAmount {
    if (discountPercent <= 0) return 0;
    return (grossAmount * (discountPercent.clamp(0, 100) / 100)).clamp(0, grossAmount).toDouble();
  }

  double get lineTotal => (grossAmount - discountAmount).clamp(0, double.infinity);

  void dispose() => discountCtrl.dispose();

  double get taxAmount {
    if (product.gstRate <= 0) return 0;
    if (product.isTaxInclusive) {
      return lineTotal - (lineTotal / (1 + product.gstRate / 100));
    }
    return lineTotal * (product.gstRate / 100);
  }
}

class _ParkedCart {
  final String label;
  final List<_CartLine> lines;
  final CustomerDto? customer;

  _ParkedCart({required this.label, required this.lines, this.customer});
}

class PosPage extends ConsumerStatefulWidget {
  const PosPage({super.key});

  @override
  ConsumerState<PosPage> createState() => _PosPageState();
}

class _PosPageState extends ConsumerState<PosPage> {
  final _searchCtrl = TextEditingController();
  final _searchFocus = FocusNode();
  final _tenderCtrl = TextEditingController();

  bool _loading = true;
  String? _error;
  List<ProductDto> _products = const [];
  List<CategoryDto> _categories = const [];
  String? _selectedParentCategoryId;
  String? _selectedSubCategoryId;

  String? get _effectiveCategoryId =>
      _selectedSubCategoryId ?? _selectedParentCategoryId;

  CategoryDto? get _selectedParentCategory {
    if (_selectedParentCategoryId == null) return null;
    for (final c in _categories) {
      if (c.id == _selectedParentCategoryId) return c;
    }
    return null;
  }

  final List<_CartLine> _cart = [];
  final List<_ParkedCart> _parked = [];
  CustomerDto? _selectedCustomer;
  String _paymentMode = 'Cash'; // Cash, UPI, Credit, Card, Partial
  String _partialPayMode = 'Cash'; // Cash, UPI, Card (used when _paymentMode == 'Partial')
  bool _submitting = false;
  InvoiceDto? _lastCompletedInvoice;

  @override
  void initState() {
    super.initState();
    _loadCatalog();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _searchFocus.dispose();
    _tenderCtrl.dispose();
    for (final line in _cart) {
      line.dispose();
    }
    super.dispose();
  }

  Future<void> _loadCatalog({String? query}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final api = ref.read(billMateApiProvider);
      final results = await Future.wait([
        api.searchProducts(q: query, limit: 80, categoryId: _effectiveCategoryId),
        if (_categories.isEmpty) api.getCategories() else Future.value(_categories),
      ]);
      final prods = results[0] as List<ProductDto>;
      final cats = results[1] as List<CategoryDto>;

      final store = ref.read(offlineStoreProvider);
      if (store.isSupported &&
          (query == null || query.isEmpty) &&
          _effectiveCategoryId == null) {
        await store.cacheProducts(prods.map((p) => p.toJson()).toList());
      }

      if (mounted) {
        setState(() {
          _products = prods;
          _categories = cats;
          _loading = false;
        });
      }
    } catch (e) {
      final store = ref.read(offlineStoreProvider);
      if (store.isSupported) {
        final cached = await store.searchCachedProducts(query, limit: 80);
        if (cached.isNotEmpty && mounted) {
          var parsed = cached.map(ProductDto.fromJson).toList();
          if (_selectedSubCategoryId != null) {
            parsed = parsed
                .where((p) => p.categoryId == _selectedSubCategoryId)
                .toList();
          } else if (_selectedParentCategoryId != null) {
            final allowedIds = <String>{
              _selectedParentCategoryId!,
              ...?_selectedParentCategory?.children.map((c) => c.id),
            };
            parsed = parsed
                .where((p) => p.categoryId != null && allowedIds.contains(p.categoryId))
                .toList();
          }
          setState(() {
            _products = parsed;
            _loading = false;
          });
          return;
        }
      }
      if (mounted) {
        final isHindi = ref.read(localeProvider).languageCode == 'hi';
        setState(() {
          _error = ApiErrorMapper.message(e, isHindi: isHindi);
          _loading = false;
        });
      }
    }
  }

  void _addProduct(ProductDto p) {
    if (!p.isService && p.currentStock <= 0) {
      AppToast.showError(
        context,
        '${p.name} is out of stock (0 ${p.unit}). Cannot add to bill.',
      );
      return;
    }
    final existing = _cart.where((l) => l.product.id == p.id).firstOrNull;
    if (!p.isService && existing != null && existing.quantity + 1 > p.currentStock) {
      AppToast.showError(
        context,
        'Only ${p.currentStock.toStringAsFixed(0)} ${p.unit} of ${p.name} available in stock.',
      );
      return;
    }
    setState(() {
      _lastCompletedInvoice = null;
      if (existing != null) {
        existing.quantity += 1;
      } else {
        _cart.add(_CartLine(product: p));
      }
    });
  }

  Future<void> _handleBarcode(String code) async {
    final match = _products
        .where((p) => p.barcode == code || p.sku.toLowerCase() == code.toLowerCase())
        .firstOrNull;
    if (match != null) {
      _addProduct(match);
      return;
    }
    _searchCtrl.text = code;
    await _loadCatalog(query: code);
    if (_products.length == 1) {
      _addProduct(_products.first);
    }
  }

  Future<void> _scanWithCamera() async {
    if (kIsWeb || defaultTargetPlatform == TargetPlatform.windows) {
      _searchFocus.requestFocus();
      return;
    }
    final code = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SizedBox(
        height: 320,
        child: MobileScanner(
          onDetect: (cap) {
            final val = cap.barcodes.firstOrNull?.rawValue;
            if (val != null && val.isNotEmpty) Navigator.of(ctx).pop(val);
          },
        ),
      ),
    );
    if (code != null) {
      await _handleBarcode(code);
    }
  }

  double get _subtotal => _cart.fold<double>(
        0,
        (s, l) => s + (l.product.sellingPrice * l.quantity),
      );
  double get _totalDiscount => _cart.fold<double>(0, (s, l) => s + l.discountAmount);
  double get _totalTax => _cart.fold<double>(0, (s, l) => s + l.taxAmount);
  double get _grandTotal => _cart.fold<double>(
        0,
        (s, l) =>
            s +
            (l.product.isTaxInclusive ? l.lineTotal : (l.lineTotal + l.taxAmount)),
      );

  void _holdCurrentCart() {
    if (_cart.isEmpty) return;
    setState(() {
      _parked.add(
        _ParkedCart(
          label: 'Bill #${_parked.length + 1} (${formatInr(_grandTotal)})',
          lines: List.from(_cart),
          customer: _selectedCustomer,
        ),
      );
      _cart.clear();
      _selectedCustomer = null;
      _tenderCtrl.clear();
    });
  }

  Future<void> _completeSale() async {
    if (_cart.isEmpty || _submitting) return;

    final grand = _grandTotal;
    final double paid;
    if (_paymentMode == 'Credit') {
      paid = 0.0;
    } else if (_paymentMode == 'Partial') {
      paid = (double.tryParse(_tenderCtrl.text.trim()) ?? 0.0).clamp(0, grand);
      if (paid <= 0 || paid >= grand) {
        AppToast.showError(
          context,
          'For Partial payment, enter an amount between ₹1 and ${formatInr(grand)}.',
        );
        return;
      }
    } else {
      paid = double.tryParse(_tenderCtrl.text.trim()) ?? grand;
    }

    final needsKhataCustomer =
        _paymentMode == 'Credit' || _paymentMode == 'Partial' || paid < grand;
    if (needsKhataCustomer && _selectedCustomer == null) {
      AppToast.showInfo(
        context,
        'Customer name & phone are required to record Udhaar in Khata.',
      );
      await _pickCustomer();
      if (_selectedCustomer == null || !mounted) return;
    }

    setState(() => _submitting = true);

    final effectiveMode = _paymentMode == 'Partial'
        ? _partialPayMode
        : (_paymentMode == 'Split' ? 'Cash' : _paymentMode);

    final payload = {
      'idempotencyKey': const Uuid().v4(),
      if (_selectedCustomer != null) 'customerId': _selectedCustomer!.id,
      'placeOfSupplyCode': ref.read(sessionProvider).stateCode,
      'invoiceType': 'TaxInvoice',
      'items': _cart
          .map(
            (l) => {
              'productId': l.product.id,
              'quantity': l.quantity,
              'customUnitPrice': l.product.sellingPrice,
              'discountAmount': l.discountAmount,
            },
          )
          .toList(),
      'payments': paid > 0
          ? [
              {
                'paymentMode': effectiveMode,
                'amount': paid.clamp(0, grand),
              }
            ]
          : <Map<String, dynamic>>[],
    };

    try {
      final api = ref.read(billMateApiProvider);
      final created = await api.createInvoice(payload);
      if (mounted) {
        for (final line in _cart) {
          line.dispose();
        }
        setState(() {
          _lastCompletedInvoice = created;
          _cart.clear();
          _selectedCustomer = null;
          _tenderCtrl.clear();
          _submitting = false;
        });
        _loadCatalog(query: _searchCtrl.text.trim());
      }
    } catch (e) {
      final isHindi = ref.read(localeProvider).languageCode == 'hi';
      final mapped = ApiErrorMapper.map(e, isHindi: isHindi);
      final store = ref.read(offlineStoreProvider);
      if (mapped.isNetworkError && store.isSupported) {
        final localId = const Uuid().v4();
        await ref
            .read(syncStatusProvider.notifier)
            .enqueueOfflineInvoice(localId, payload);
        if (mounted) {
          for (final line in _cart) {
            line.dispose();
          }
          setState(() {
            _lastCompletedInvoice = InvoiceDto(
              id: localId,
              invoiceNumber: 'OFFLINE-${localId.substring(0, 6).toUpperCase()}',
              customerName: _selectedCustomer?.name,
              customerPhone: _selectedCustomer?.phone,
              status: paid >= grand ? 'Paid' : (paid > 0 ? 'Partial' : 'Confirmed'),
              grandTotal: grand,
              paidAmount: paid,
              balanceDue: (grand - paid).clamp(0, grand),
              issuedAt: DateTime.now(),
            );
            _cart.clear();
            _selectedCustomer = null;
            _tenderCtrl.clear();
            _submitting = false;
          });
          AppToast.showInfo(context, 'Saved offline! Will sync automatically when connected.');
        }
      } else if (mounted) {
        setState(() => _submitting = false);
        AppToast.showError(context, mapped.message);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int>(catalogRefreshProvider, (_, __) {
      if (mounted) _loadCatalog(query: _searchCtrl.text.trim());
    });
    final l10n = AppLocalizations(ref.watch(localeProvider));
    final isDesktop = MediaQuery.sizeOf(context).width >= 900;

    return BarcodeWedgeListener(
      onBarcodeScanned: _handleBarcode,
      onFocusSearch: () => _searchFocus.requestFocus(),
      onHoldBill: _holdCurrentCart,
      onCashCheckout: () => setState(() => _paymentMode = 'Cash'),
      onCompleteSale: _completeSale,
      child: isDesktop
          ? Row(
              children: [
                Expanded(child: _buildCatalogPane(l10n)),
                Container(
                  width: 420,
                  decoration: BoxDecoration(
                    color: context.bm.surfaceCard,
                    border: Border(left: BorderSide(color: context.bm.borderSubtle)),
                  ),
                  child: _buildCartPanel(l10n),
                ),
              ],
            )
          : Column(
              children: [
                Expanded(child: _buildCatalogPane(l10n)),
                if (_cart.isNotEmpty || _lastCompletedInvoice != null)
                  _buildMobileStickyCartBar(l10n),
              ],
            ),
    );
  }

  Widget _buildCatalogPane(AppLocalizations l10n) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  focusNode: _searchFocus,
                  onSubmitted: (v) => _loadCatalog(query: v),
                  onChanged: (v) {
                    if (v.isEmpty) _loadCatalog();
                  },
                  decoration: InputDecoration(
                    hintText: l10n.tr('pos_search'),
                    prefixIcon: const Icon(Icons.search_rounded),
                    suffixIcon: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_searchCtrl.text.isNotEmpty)
                          IconButton(
                            icon: const Icon(Icons.close_rounded),
                            onPressed: () {
                              _searchCtrl.clear();
                              _loadCatalog();
                            },
                          ),
                        IconButton(
                          tooltip: 'Scan Barcode',
                          icon: const Icon(Icons.qr_code_scanner_rounded),
                          onPressed: _scanWithCamera,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: 'Refresh Stock',
                icon: const Icon(Icons.refresh_rounded),
                onPressed: () => _loadCatalog(query: _searchCtrl.text.trim()),
              ),
              OutlinedButton.icon(
                onPressed: _showMiscItemDialog,
                icon: const Icon(Icons.flash_on_rounded, size: 18),
                label: const Text('Misc Item'),
              ),
              if (_parked.isNotEmpty) ...[
                const SizedBox(width: 8),
                ActionChip(
                  avatar: const Icon(Icons.pause_circle_outline_rounded, size: 18),
                  label: Text('${l10n.tr('pos_parked')} (${_parked.length})'),
                  onPressed: _showParkedSheet,
                ),
              ],
            ],
          ),
        ),
        SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  selected: _selectedParentCategoryId == null,
                  label: const Text('All Items'),
                  onSelected: (_) {
                    setState(() {
                      _selectedParentCategoryId = null;
                      _selectedSubCategoryId = null;
                    });
                    _loadCatalog(query: _searchCtrl.text);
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
                      _loadCatalog(query: _searchCtrl.text);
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
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    selected: _selectedSubCategoryId == null,
                    label: Text('All ${_selectedParentCategory!.name}'),
                    onSelected: (_) {
                      setState(() => _selectedSubCategoryId = null);
                      _loadCatalog(query: _searchCtrl.text);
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
                        _loadCatalog(query: _searchCtrl.text);
                      },
                    ),
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 8),
        Expanded(
          child: _loading
              ? const Padding(
                  padding: EdgeInsets.all(16),
                  child: SkeletonListView(itemCount: 6),
                )
              : _error != null
                  ? ErrorStateView(
                      message: _error!,
                      offlineAvailable: ref.read(offlineStoreProvider).isSupported,
                      onRetry: () => _loadCatalog(query: _searchCtrl.text),
                    )
                  : _products.isEmpty
                      ? EmptyStateView(
                          icon: Icons.inventory_2_outlined,
                          title: 'No items found',
                          subtitle: 'Try another search or add a new item in Stock.',
                          actionLabel: l10n.tr('dash_add_stock'),
                          onAction: () => context.go('/inventory'),
                        )
                      : LayoutBuilder(
                          builder: (ctx, c) {
                            final cols = c.maxWidth >= 780
                                ? 4
                                : (c.maxWidth >= 480 ? 3 : 2);
                            return GridView.builder(
                              padding: const EdgeInsets.all(16),
                              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: cols,
                                crossAxisSpacing: 12,
                                mainAxisSpacing: 12,
                                childAspectRatio: 1.15,
                              ),
                              itemCount: _products.length,
                              itemBuilder: (ctx, i) {
                                final p = _products[i];
                                final bm = context.bm;
                                final primary = Theme.of(context).colorScheme.primary;
                                final cartQty = _cart
                                    .where((l) => l.product.id == p.id)
                                    .fold<double>(0, (s, l) => s + l.quantity);
                                final inCart = cartQty > 0;
                                final stockColor = p.isOutOfStock
                                    ? DesignTokens.danger
                                    : (p.isLowStock ? DesignTokens.warning : DesignTokens.success);
                                final stockBg = p.isOutOfStock
                                    ? DesignTokens.dangerBg
                                    : (p.isLowStock ? DesignTokens.warningBg : DesignTokens.successBg);

                                return TactilePressScale(
                                  onTap: () => _addProduct(p),
                                  child: AnimatedContainer(
                                    duration: const Duration(milliseconds: 160),
                                    decoration: BoxDecoration(
                                      color: inCart ? bm.primarySoft : bm.surfaceCard,
                                      borderRadius: BorderRadius.circular(DesignTokens.radiusCard),
                                      border: Border.all(
                                        color: inCart ? primary : bm.borderSubtle,
                                        width: inCart ? 1.6 : 1,
                                      ),
                                      boxShadow: bm.cardShadow,
                                    ),
                                    padding: const EdgeInsets.all(12),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Row(
                                          children: [
                                            Container(
                                              width: 28,
                                              height: 28,
                                              decoration: BoxDecoration(
                                                color: inCart
                                                    ? primary.withValues(alpha: 0.16)
                                                    : bm.surfaceMuted,
                                                borderRadius: BorderRadius.circular(8),
                                              ),
                                              alignment: Alignment.center,
                                              child: Text(
                                                p.name.isNotEmpty
                                                    ? p.name.substring(0, 1).toUpperCase()
                                                    : '•',
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w700,
                                                  color: inCart ? primary : bm.textSecondary,
                                                ),
                                              ),
                                            ),
                                            const Spacer(),
                                            if (inCart)
                                              Container(
                                                padding: const EdgeInsets.symmetric(
                                                  horizontal: 8,
                                                  vertical: 3,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: primary,
                                                  borderRadius: BorderRadius.circular(
                                                    DesignTokens.radiusPill,
                                                  ),
                                                ),
                                                child: Text(
                                                  '${cartQty % 1 == 0 ? cartQty.toInt() : cartQty.toStringAsFixed(1)}×',
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                        Text(
                                          p.name,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontWeight: FontWeight.w600,
                                            fontSize: 13.5,
                                            color: bm.textPrimary,
                                          ),
                                        ),
                                        Row(
                                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                          children: [
                                            Text(
                                              formatInr(p.sellingPrice),
                                              style: tabularMoneyStyle.copyWith(
                                                fontSize: 16,
                                                fontWeight: FontWeight.w800,
                                                color: bm.textPrimary,
                                              ),
                                            ),
                                            StatusPill(
                                              label: p.isService
                                                  ? 'Service'
                                                  : '${p.currentStock.toStringAsFixed(0)} ${p.unit}',
                                              color: stockColor,
                                              backgroundColor: stockBg,
                                            ),
                                          ],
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

  Widget _buildCartPanel(AppLocalizations l10n) {
    final session = ref.watch(sessionProvider);

    if (_lastCompletedInvoice != null && _cart.isEmpty) {
      final inv = _lastCompletedInvoice!;
      return Padding(
        padding: const EdgeInsets.all(DesignTokens.spaceXL),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SuccessConfirmationBadge(
              title: 'Bill Saved!',
              subtitle: '${inv.invoiceNumber} • ${formatInr(inv.grandTotal)}',
            ),
            const SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(backgroundColor: DesignTokens.whatsApp),
                onPressed: () => WhatsAppShareHelper.launchInvoiceShare(
                  businessName: session.businessName,
                  invoiceNumber: inv.invoiceNumber,
                  grandTotal: inv.grandTotal,
                  balanceDue: inv.balanceDue,
                  customerPhone: inv.customerPhone,
                  upiVpa: session.upiVpa,
                ),
                icon: const Icon(Icons.chat_rounded),
                label: Text(l10n.tr('pos_whatsapp')),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      final bytes = await ref
                          .read(billMateApiProvider)
                          .getInvoicePdfBytes(inv.id, format: 'Thermal80mm');
                      await Printing.layoutPdf(onLayout: (_) async => bytes);
                    },
                    icon: const Icon(Icons.print_rounded),
                    label: Text(l10n.tr('pos_print')),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => context.go('/pdf/${inv.id}?number=${inv.invoiceNumber}'),
                    icon: const Icon(Icons.picture_as_pdf_outlined),
                    label: Text(l10n.tr('pos_view_pdf')),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton.icon(
                onPressed: () => setState(() => _lastCompletedInvoice = null),
                icon: const Icon(Icons.add_rounded),
                label: Text(l10n.tr('pos_next_bill')),
              ),
            ),
          ],
        ),
      );
    }

    final tendered = double.tryParse(_tenderCtrl.text.trim()) ?? _grandTotal;
    final change = (tendered - _grandTotal).clamp(0, double.infinity);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: _pickCustomer,
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 48),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: context.bm.surfaceMuted,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: context.bm.borderSubtle),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.person_search_outlined, size: 18, color: context.bm.textSecondary),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _selectedCustomer?.name ?? l10n.tr('pos_customer'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              color: _selectedCustomer == null
                                  ? context.bm.textMuted
                                  : context.bm.textPrimary,
                              fontWeight: _selectedCustomer == null
                                  ? FontWeight.w400
                                  : FontWeight.w600,
                            ),
                          ),
                        ),
                        if (_selectedCustomer != null && _selectedCustomer!.outstandingBalance > 0)
                          StatusPill(
                            label: 'Due ${formatInr(_selectedCustomer!.outstandingBalance, decimals: false)}',
                            color: DesignTokens.danger,
                            backgroundColor: DesignTokens.dangerBg,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: l10n.tr('pos_hold'),
                onPressed: _cart.isEmpty ? null : _holdCurrentCart,
                icon: const Icon(Icons.pause_rounded),
              ),
              IconButton(
                tooltip: l10n.tr('pos_clear'),
                onPressed: _cart.isEmpty
                    ? null
                    : () => setState(() {
                          for (final line in _cart) {
                            line.dispose();
                          }
                          _cart.clear();
                          _selectedCustomer = null;
                        }),
                icon: const Icon(Icons.delete_outline_rounded, color: DesignTokens.danger),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: _cart.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      'Tap an item or scan barcode to start billing',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(12),
                  itemCount: _cart.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (ctx, i) {
                    final line = _cart[i];
                    final bm = context.bm;
                    return Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: bm.surfaceMuted,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: bm.borderSubtle),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  line.product.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w600,
                                    color: bm.textPrimary,
                                  ),
                                ),
                                Text(
                                  '${formatInr(line.product.sellingPrice)} × ${line.quantity == line.quantity.truncateToDouble() ? line.quantity.toStringAsFixed(0) : line.quantity.toStringAsFixed(2)}',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                            icon: Icon(Icons.remove_circle_outline_rounded, color: bm.textSecondary),
                            onPressed: () {
                              setState(() {
                                if (line.quantity > 1) {
                                  line.quantity -= 1;
                                } else {
                                  line.dispose();
                                  _cart.removeAt(i);
                                }
                              });
                            },
                          ),
                          InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: () => _editCartLineQty(line),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                              decoration: BoxDecoration(
                                color: bm.surfaceCard,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: bm.borderSubtle),
                              ),
                              child: Text(
                                line.quantity == line.quantity.truncateToDouble()
                                    ? line.quantity.toStringAsFixed(0)
                                    : line.quantity.toStringAsFixed(2),
                                style: tabularMoneyStyle.copyWith(fontSize: 14, color: bm.textPrimary),
                              ),
                            ),
                          ),
                          IconButton(
                            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                            icon: Icon(Icons.add_circle_outline_rounded, color: bm.textSecondary),
                            onPressed: () {
                              if (!line.product.isService &&
                                  line.quantity + 1 > line.product.currentStock) {
                                AppToast.showError(
                                  context,
                                  'Only ${line.product.currentStock.toStringAsFixed(0)} ${line.product.unit} available in stock.',
                                );
                                return;
                              }
                              setState(() => line.quantity += 1);
                            },
                          ),
                          const SizedBox(width: 6),
                          SizedBox(
                            width: 72,
                            height: 34,
                            child: TextField(
                              controller: line.discountCtrl,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              textAlign: TextAlign.center,
                              textAlignVertical: TextAlignVertical.center,
                              style: tabularMoneyStyle.copyWith(fontSize: 13, color: bm.textPrimary),
                              decoration: InputDecoration(
                                isDense: true,
                                filled: true,
                                fillColor: bm.surfaceCard,
                                contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
                                hintText: '0',
                                suffixText: '%',
                                suffixStyle: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: bm.textSecondary,
                                ),
                                hintStyle: TextStyle(fontSize: 12, color: bm.textMuted),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(8),
                                  borderSide: BorderSide(color: bm.borderSubtle),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(8),
                                  borderSide: BorderSide(color: Theme.of(context).colorScheme.primary),
                                ),
                              ),
                              onChanged: (val) {
                                setState(() {
                                  line.discountPercent = (double.tryParse(val.trim()) ?? 0).clamp(0, 100);
                                });
                              },
                            ),
                          ),
                          const SizedBox(width: 6),
                          SizedBox(
                            width: 78,
                            child: Text(
                              formatInr(line.lineTotal),
                              textAlign: TextAlign.end,
                              style: tabularMoneyStyle.copyWith(color: bm.textPrimary),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: context.bm.surfaceMuted,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: context.bm.borderSubtle),
                ),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(l10n.tr('pos_subtotal'), style: Theme.of(context).textTheme.bodySmall),
                        Text(
                          formatInr(_subtotal),
                          style: tabularMoneyStyle.copyWith(color: context.bm.textPrimary),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(l10n.tr('pos_tax'), style: Theme.of(context).textTheme.bodySmall),
                        Text(
                          formatInr(_totalTax),
                          style: tabularMoneyStyle.copyWith(color: context.bm.textPrimary),
                        ),
                      ],
                    ),
                    if (_totalDiscount > 0) ...[
                      const SizedBox(height: 4),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(l10n.tr('pos_discount'), style: Theme.of(context).textTheme.bodySmall),
                          Text(
                            '-${formatInr(_totalDiscount)}',
                            style: tabularMoneyStyle.copyWith(color: context.bm.textPrimary),
                          ),
                        ],
                      ),
                    ],
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: Divider(height: 1),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          l10n.tr('pos_grand_total'),
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                            color: context.bm.textPrimary,
                          ),
                        ),
                        Text(
                          formatInr(_grandTotal),
                          style: tabularMoneyStyle.copyWith(
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.5,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final m in [
                    ('Cash', l10n.tr('pos_pay_cash'), Icons.payments_outlined),
                    ('UPI', l10n.tr('pos_pay_upi'), Icons.qr_code_2_rounded),
                    ('Credit', l10n.tr('pos_pay_credit'), Icons.menu_book_rounded),
                    ('Partial', 'Partial', Icons.pie_chart_outline_rounded),
                    ('Card', l10n.tr('pos_pay_card'), Icons.credit_card_rounded),
                  ])
                    ChoiceChip(
                      selected: _paymentMode == m.$1,
                      avatar: Icon(m.$3, size: 16),
                      label: Text(m.$2),
                      onSelected: (_) => setState(() {
                        _paymentMode = m.$1;
                        if (_paymentMode == 'Partial' && _tenderCtrl.text.trim().isEmpty && _grandTotal > 0) {
                          _tenderCtrl.text = (_grandTotal / 2).toStringAsFixed(0);
                        }
                      }),
                    ),
                ],
              ),
              if ((_paymentMode == 'Credit' || _paymentMode == 'Partial') &&
                  _selectedCustomer == null) ...[
                const SizedBox(height: 10),
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: _pickCustomer,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: DesignTokens.warningBg,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: DesignTokens.warning.withValues(alpha: 0.4)),
                    ),
                    child: const Row(
                      children: [
                        Icon(Icons.person_add_alt_1_rounded, size: 18, color: DesignTokens.warning),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Customer Name & Phone required for Khata — Tap to select',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: DesignTokens.warning,
                            ),
                          ),
                        ),
                        Icon(Icons.chevron_right_rounded, size: 18, color: DesignTokens.warning),
                      ],
                    ),
                  ),
                ),
              ],
              if (_paymentMode == 'Partial' && _grandTotal > 0) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'Paid via:',
                      style: TextStyle(fontSize: 12, color: context.bm.textSecondary, fontWeight: FontWeight.w600),
                    ),
                    for (final pm in ['Cash', 'UPI', 'Card'])
                      ChoiceChip(
                        selected: _partialPayMode == pm,
                        label: Text(pm),
                        onSelected: (_) => setState(() => _partialPayMode = pm),
                      ),
                    for (final pct in [25, 50, 75])
                      ActionChip(
                        label: Text('$pct%'),
                        onPressed: () => setState(() {
                          _tenderCtrl.text = (_grandTotal * pct / 100).toStringAsFixed(0);
                        }),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _tenderCtrl,
                        keyboardType: TextInputType.number,
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          labelText: 'Amount Paid Now (₹) *',
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text('Remaining Udhaar', style: TextStyle(fontSize: 11, color: context.bm.textMuted)),
                        Text(
                          formatInr((_grandTotal - (double.tryParse(_tenderCtrl.text.trim()) ?? 0)).clamp(0, _grandTotal)),
                          style: tabularMoneyStyle.copyWith(
                            fontSize: 16,
                            color: DesignTokens.warning,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
              if (_paymentMode == 'UPI' && (session.upiVpa?.isNotEmpty ?? false) && _grandTotal > 0) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: context.bm.primarySoft,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: context.bm.borderSubtle),
                  ),
                  child: Row(
                    children: [
                      QrImageView(
                        data: UpiPaymentHelper.generateUpiUri(
                          upiVpa: session.upiVpa!,
                          businessName: session.businessName,
                          amount: _grandTotal,
                        ),
                        size: 64,
                        backgroundColor: Colors.white,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Scan UPI QR to pay ${formatInr(_grandTotal)}',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                            color: context.bm.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (_paymentMode == 'Cash' && _grandTotal > 0) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    ActionChip(
                      label: Text('Exact (${formatInr(_grandTotal)})'),
                      onPressed: () => setState(() {
                        _tenderCtrl.text = _grandTotal.toStringAsFixed(0);
                      }),
                    ),
                    for (final amt in [100, 500, 2000])
                      ActionChip(
                        label: Text('₹$amt'),
                        onPressed: () => setState(() {
                          _tenderCtrl.text = '$amt';
                        }),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _tenderCtrl,
                        keyboardType: TextInputType.number,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          labelText: 'Cash Received (₹)',
                          hintText: _grandTotal.toStringAsFixed(0),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text('Return Change', style: TextStyle(fontSize: 11, color: context.bm.textMuted)),
                        Text(
                          formatInr(change),
                          style: tabularMoneyStyle.copyWith(
                            fontSize: 16,
                            color: DesignTokens.success,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton.icon(
                  onPressed: _cart.isEmpty || _submitting ? null : _completeSale,
                  icon: const Icon(Icons.check_circle_outline_rounded),
                  label: Text(
                    _submitting
                        ? 'Saving...'
                        : '${l10n.tr('pos_complete_sale')} · ${formatInr(_grandTotal)}',
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMobileStickyCartBar(AppLocalizations l10n) {
    final bm = context.bm;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: bm.surfaceCard,
        border: Border(top: BorderSide(color: bm.borderSubtle)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _lastCompletedInvoice != null && _cart.isEmpty
                      ? 'Last Bill: ${_lastCompletedInvoice!.invoiceNumber}'
                      : '${_cart.length} items',
                  style: TextStyle(fontSize: 12, color: bm.textSecondary),
                ),
                Text(
                  formatInr(
                    _lastCompletedInvoice != null && _cart.isEmpty
                        ? _lastCompletedInvoice!.grandTotal
                        : _grandTotal,
                  ),
                  style: tabularMoneyStyle.copyWith(fontSize: 18, color: bm.textPrimary),
                ),
              ],
            ),
          ),
          SizedBox(
            height: 48,
            child: ElevatedButton.icon(
              onPressed: () {
                showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  backgroundColor: bm.surfaceCard,
                  builder: (ctx) => SizedBox(
                    height: MediaQuery.sizeOf(ctx).height * 0.85,
                    child: StatefulBuilder(
                      builder: (_, __) => _buildCartPanel(l10n),
                    ),
                  ),
                );
              },
              icon: const Icon(Icons.shopping_cart_checkout_rounded),
              label: Text(l10n.tr('pos_checkout')),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _pickCustomer() async {
    List<CustomerDto> customers = const [];
    try {
      customers = await ref.read(billMateApiProvider).searchCustomers(limit: 50);
    } catch (e) {
      if (mounted) {
        final isHindi = ref.read(localeProvider).languageCode == 'hi';
        AppToast.showError(context, ApiErrorMapper.message(e, isHindi: isHindi));
      }
      return;
    }
    if (!mounted) return;

    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    bool saving = false;

    final picked = await showDialog<CustomerDto>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) {
          final bm = ctx.bm;
          final nameQ = nameCtrl.text.trim().toLowerCase();
          final phoneQ = phoneCtrl.text.trim().toLowerCase();
          final filtered = customers.where((c) {
            if (nameQ.isEmpty && phoneQ.isEmpty) return true;
            final nameMatch = nameQ.isNotEmpty && c.name.toLowerCase().contains(nameQ);
            final phoneMatch = phoneQ.isNotEmpty && (c.phone?.toLowerCase().contains(phoneQ) ?? false);
            return nameMatch || phoneMatch;
          }).toList();

          return Dialog(
            backgroundColor: bm.surfaceCard,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(DesignTokens.radiusCard),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460, maxHeight: 540),
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Customer & WhatsApp Details',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: bm.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Type name or phone to match existing customer, or enter both to save a new one.',
                      style: TextStyle(fontSize: 12, color: bm.textSecondary),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: nameCtrl,
                            autofocus: true,
                            textInputAction: TextInputAction.next,
                            decoration: const InputDecoration(
                              labelText: 'Customer Name',
                              prefixIcon: Icon(Icons.person_outline_rounded, size: 19),
                            ),
                            onChanged: (_) => setDlgState(() {}),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: phoneCtrl,
                            keyboardType: TextInputType.phone,
                            decoration: const InputDecoration(
                              labelText: 'WhatsApp / Phone',
                              prefixIcon: Icon(Icons.phone_outlined, size: 19),
                            ),
                            onChanged: (_) => setDlgState(() {}),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      filtered.isEmpty ? 'NO EXISTING MATCH' : 'MATCHING CUSTOMERS (${filtered.length})',
                      style: Theme.of(ctx).textTheme.labelSmall,
                    ),
                    const SizedBox(height: 6),
                    Flexible(
                      child: filtered.isEmpty
                          ? Container(
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: bm.surfaceMuted,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: bm.borderSubtle),
                              ),
                              child: Text(
                                'No existing customer matches. Enter Name & WhatsApp Phone above and tap "Save & Select" below.',
                                textAlign: TextAlign.center,
                                style: TextStyle(fontSize: 12.5, color: bm.textSecondary),
                              ),
                            )
                          : ListView.separated(
                              shrinkWrap: true,
                              itemCount: filtered.length,
                              separatorBuilder: (_, __) => Divider(height: 1, color: bm.borderSubtle),
                              itemBuilder: (_, i) {
                                final c = filtered[i];
                                return ListTile(
                                  minTileHeight: 52,
                                  title: Text(
                                    c.name,
                                    style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                      color: bm.textPrimary,
                                    ),
                                  ),
                                  subtitle: Text(
                                    c.phone ?? 'No phone',
                                    style: TextStyle(color: bm.textSecondary),
                                  ),
                                  trailing: c.outstandingBalance > 0
                                      ? StatusPill(
                                          label: 'Due ${formatInr(c.outstandingBalance, decimals: false)}',
                                          color: DesignTokens.danger,
                                          backgroundColor: DesignTokens.dangerBg,
                                        )
                                      : Icon(Icons.check_circle_outline_rounded, size: 18, color: bm.textMuted),
                                  onTap: () => Navigator.pop(ctx, c),
                                );
                              },
                            ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text('Cancel'),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton.icon(
                          onPressed: saving
                              ? null
                              : () async {
                                  final name = nameCtrl.text.trim();
                                  final phone = phoneCtrl.text.trim();
                                  if (name.isEmpty || phone.length < 10) {
                                    AppToast.showError(ctx, 'Enter customer name and 10-digit WhatsApp/phone number.');
                                    return;
                                  }
                                  setDlgState(() => saving = true);
                                  try {
                                    final created = await ref.read(billMateApiProvider).createCustomer({
                                      'name': name,
                                      'phone': phone,
                                    });
                                    if (ctx.mounted) Navigator.pop(ctx, created);
                                  } catch (e) {
                                    setDlgState(() => saving = false);
                                    if (ctx.mounted) {
                                      AppToast.showError(ctx, ApiErrorMapper.message(e));
                                    }
                                  }
                                },
                          icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
                          label: Text(saving ? 'Saving...' : 'Save & Select'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    if (picked != null) setState(() => _selectedCustomer = picked);
  }

  Future<void> _editCartLineQty(_CartLine line) async {
    final qtyCtrl = TextEditingController(
      text: line.quantity == line.quantity.truncateToDouble()
          ? line.quantity.toStringAsFixed(0)
          : line.quantity.toStringAsFixed(2),
    );
    final updated = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Quantity — ${line.product.name}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final q in [0.25, 0.5, 1.0, 1.5, 2.0, 5.0])
                  ActionChip(
                    label: Text(q == q.truncateToDouble() ? q.toStringAsFixed(0) : '$q'),
                    onPressed: () => Navigator.pop(ctx, q),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: qtyCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: 'Custom Qty (${line.product.unit})'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () {
              final q = double.tryParse(qtyCtrl.text.trim()) ?? 0;
              if (q > 0) Navigator.pop(ctx, q);
            },
            child: const Text('Apply'),
          ),
        ],
      ),
    );
    if (updated != null) setState(() => line.quantity = updated);
  }

  Future<void> _showMiscItemDialog() async {
    final nameCtrl = TextEditingController(text: 'Loose / Misc Item');
    final priceCtrl = TextEditingController();
    final qtyCtrl = TextEditingController(text: '1');
    bool saving = false;

    final created = await showDialog<ProductDto>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: const Text('Quick Loose / Misc Item'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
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
                      autofocus: true,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Rate (₹) *'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: qtyCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(labelText: 'Qty *'),
                    ),
                  ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: saving ? null : () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: saving
                  ? null
                  : () async {
                      final name = nameCtrl.text.trim();
                      final price = double.tryParse(priceCtrl.text.trim()) ?? 0;
                      if (name.isEmpty || price <= 0) {
                        AppToast.showError(ctx, 'Enter item name and valid price.');
                        return;
                      }
                      setDlgState(() => saving = true);
                      try {
                        final prod = await ref.read(billMateApiProvider).createProduct({
                          'name': name,
                          'sku': 'MISC-${DateTime.now().millisecondsSinceEpoch % 100000}',
                          'sellingPrice': price,
                          'mrp': price,
                          'openingStock': 0,
                          'lowStockThreshold': 0,
                          'unit': 'PCS',
                          'gstRate': 0,
                          'isService': true,
                          'isTaxInclusive': true,
                        });
                        if (ctx.mounted) Navigator.pop(ctx, prod);
                      } catch (e) {
                        setDlgState(() => saving = false);
                        if (ctx.mounted) {
                          final isHindi = ref.read(localeProvider).languageCode == 'hi';
                          AppToast.showError(ctx, ApiErrorMapper.message(e, isHindi: isHindi));
                        }
                      }
                    },
              child: const Text('Add to Bill'),
            ),
          ],
        ),
      ),
    );
    if (created != null) {
      final qty = double.tryParse(qtyCtrl.text.trim()) ?? 1;
      setState(() {
        _lastCompletedInvoice = null;
        _cart.add(_CartLine(product: created)..quantity = qty > 0 ? qty : 1);
      });
    }
  }

  void _showParkedSheet() {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => ListView.builder(
        shrinkWrap: true,
        itemCount: _parked.length,
        itemBuilder: (_, i) {
          final p = _parked[i];
          return ListTile(
            title: Text(p.label),
            trailing: ElevatedButton(
              onPressed: () {
                setState(() {
                  _cart
                    ..clear()
                    ..addAll(p.lines);
                  _selectedCustomer = p.customer;
                  _parked.removeAt(i);
                });
                Navigator.pop(ctx);
              },
              child: const Text('Resume'),
            ),
          );
        },
      ),
    );
  }
}
