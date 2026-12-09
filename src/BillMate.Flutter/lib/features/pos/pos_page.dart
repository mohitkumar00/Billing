import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:printing/printing.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:uuid/uuid.dart';
import '../../core/constants/design_tokens.dart';
import '../../core/localization/app_localizations.dart';
import '../../core/network/billmate_api.dart';
import '../../core/network/models.dart';
import '../../core/network/session_state.dart';
import '../../core/offline/offline_sync_coordinator.dart';
import '../../core/utils/indian_retail_helpers.dart';
import '../../shared/widgets/barcode_wedge_listener.dart';
import '../../shared/widgets/state_views.dart';

class _CartLine {
  final ProductDto product;
  double quantity;
  double discountAmount;

  _CartLine({required this.product})
      : quantity = 1,
        discountAmount = 0;

  double get lineTotal =>
      ((product.sellingPrice * quantity) - discountAmount).clamp(0, double.infinity);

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
  String? _selectedCategoryId;

  final List<_CartLine> _cart = [];
  final List<_ParkedCart> _parked = [];
  CustomerDto? _selectedCustomer;
  String _paymentMode = 'Cash'; // Cash, UPI, Credit, Card, Split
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
        api.searchProducts(q: query, limit: 80, categoryId: _selectedCategoryId),
        if (_categories.isEmpty) api.getCategories() else Future.value(_categories),
      ]);
      final prods = results[0] as List<ProductDto>;
      final cats = results[1] as List<CategoryDto>;

      final store = ref.read(offlineStoreProvider);
      if (store.isSupported && (query == null || query.isEmpty)) {
        await store.cacheProducts(prods.map((p) => p.toJson()).toList());
      }

      if (mounted) {
        setState(() {
          _products = prods;
          _categories = cats;
          _loading = false;
        });
      }
    } catch (_) {
      final store = ref.read(offlineStoreProvider);
      if (store.isSupported) {
        final cached = await store.searchCachedProducts(query, limit: 80);
        if (cached.isNotEmpty && mounted) {
          setState(() {
            _products = cached.map(ProductDto.fromJson).toList();
            _loading = false;
          });
          return;
        }
      }
      if (mounted) {
        setState(() {
          _error = 'Could not load products.';
          _loading = false;
        });
      }
    }
  }

  void _addProduct(ProductDto p) {
    setState(() {
      _lastCompletedInvoice = null;
      final existing = _cart.where((l) => l.product.id == p.id).firstOrNull;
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
    setState(() => _submitting = true);

    final grand = _grandTotal;
    final paid = _paymentMode == 'Credit'
        ? 0.0
        : (double.tryParse(_tenderCtrl.text.trim()) ?? grand);

    final payload = {
      if (_selectedCustomer != null) 'customerId': _selectedCustomer!.id,
      'invoiceType': 'TaxInvoice',
      'items': _cart
          .map(
            (l) => {
              'productId': l.product.id,
              'quantity': l.quantity,
              'unitPrice': l.product.sellingPrice,
              'discountAmount': l.discountAmount,
            },
          )
          .toList(),
      'payments': paid > 0
          ? [
              {
                'paymentMode': _paymentMode == 'Split' ? 'Cash' : _paymentMode,
                'amount': paid.clamp(0, grand),
              }
            ]
          : <Map<String, dynamic>>[],
    };

    try {
      final api = ref.read(billMateApiProvider);
      final created = await api.createInvoice(payload);
      if (mounted) {
        setState(() {
          _lastCompletedInvoice = created;
          _cart.clear();
          _tenderCtrl.clear();
          _submitting = false;
        });
      }
    } catch (_) {
      final store = ref.read(offlineStoreProvider);
      if (store.isSupported) {
        final localId = const Uuid().v4();
        await ref
            .read(syncStatusProvider.notifier)
            .enqueueOfflineInvoice(localId, payload);
        if (mounted) {
          setState(() {
            _lastCompletedInvoice = InvoiceDto(
              id: localId,
              invoiceNumber: 'OFFLINE-${localId.substring(0, 6).toUpperCase()}',
              customerName: _selectedCustomer?.name,
              customerPhone: _selectedCustomer?.phone,
              status: 'Paid',
              grandTotal: grand,
              paidAmount: paid,
              balanceDue: (grand - paid).clamp(0, grand),
              issuedAt: DateTime.now(),
            );
            _cart.clear();
            _tenderCtrl.clear();
            _submitting = false;
          });
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Saved offline! Will sync automatically when connected.')),
          );
        }
      } else if (mounted) {
        setState(() => _submitting = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not save bill. Please check server connection.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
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
                  decoration: const BoxDecoration(
                    color: DesignTokens.surfaceCard,
                    border: Border(left: BorderSide(color: DesignTokens.borderSubtle)),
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
          height: 48,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  selected: _selectedCategoryId == null,
                  label: const Text('All Items'),
                  onSelected: (_) {
                    setState(() => _selectedCategoryId = null);
                    _loadCatalog(query: _searchCtrl.text);
                  },
                ),
              ),
              for (final c in _categories)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    selected: _selectedCategoryId == c.id,
                    label: Text(c.name),
                    onSelected: (_) {
                      setState(() => _selectedCategoryId = c.id);
                      _loadCatalog(query: _searchCtrl.text);
                    },
                  ),
                ),
            ],
          ),
        ),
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
                                final stockColor = p.isOutOfStock
                                    ? DesignTokens.danger
                                    : (p.isLowStock ? DesignTokens.warning : DesignTokens.success);
                                final stockBg = p.isOutOfStock
                                    ? DesignTokens.dangerBg
                                    : (p.isLowStock ? DesignTokens.warningBg : DesignTokens.successBg);

                                return Card(
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(DesignTokens.radiusCard),
                                    onTap: () => _addProduct(p),
                                    child: Padding(
                                      padding: const EdgeInsets.all(12),
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                        children: [
                                          Text(
                                            p.name,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w600,
                                              fontSize: 14,
                                            ),
                                          ),
                                          Row(
                                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                            children: [
                                              Text(
                                                formatInr(p.sellingPrice),
                                                style: tabularMoneyStyle.copyWith(fontSize: 16),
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
            Container(
              width: 68,
              height: 68,
              decoration: BoxDecoration(
                color: DesignTokens.successBg,
                borderRadius: BorderRadius.circular(20),
              ),
              child: const Icon(Icons.check_circle_rounded, color: DesignTokens.success, size: 40),
            ),
            const SizedBox(height: 16),
            Text('Bill Saved!', style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 6),
            Text(
              '${inv.invoiceNumber} • ${formatInr(inv.grandTotal)}',
              style: tabularMoneyStyle.copyWith(fontSize: 18),
            ),
            const SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(backgroundColor: DesignTokens.whatsApp),
                onPressed: () {
                  final msg = WhatsAppShareHelper.buildInvoiceMessage(
                    businessName: session.businessName,
                    invoiceNumber: inv.invoiceNumber,
                    grandTotal: inv.grandTotal,
                    balanceDue: inv.balanceDue,
                    upiVpa: session.upiVpa,
                  );
                  final url = WhatsAppShareHelper.buildWhatsAppUrl(
                    phone: inv.customerPhone ?? '',
                    message: msg,
                  );
                  launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
                },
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
                      color: DesignTokens.surfaceMuted,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: DesignTokens.borderSubtle),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.person_search_outlined, size: 18, color: DesignTokens.textSecondary),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _selectedCustomer?.name ?? l10n.tr('pos_customer'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              color: _selectedCustomer == null
                                  ? DesignTokens.textMuted
                                  : DesignTokens.textPrimary,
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
                    return Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: DesignTokens.surfaceBase,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: DesignTokens.borderSubtle),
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
                                  style: const TextStyle(fontWeight: FontWeight.w600),
                                ),
                                Text(
                                  '${formatInr(line.product.sellingPrice)} × ${line.quantity.toStringAsFixed(0)}',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                            icon: const Icon(Icons.remove_circle_outline_rounded),
                            onPressed: () {
                              setState(() {
                                if (line.quantity > 1) {
                                  line.quantity -= 1;
                                } else {
                                  _cart.removeAt(i);
                                }
                              });
                            },
                          ),
                          Text(
                            line.quantity.toStringAsFixed(0),
                            style: tabularMoneyStyle.copyWith(fontSize: 15),
                          ),
                          IconButton(
                            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                            icon: const Icon(Icons.add_circle_outline_rounded),
                            onPressed: () => setState(() => line.quantity += 1),
                          ),
                          SizedBox(
                            width: 78,
                            child: Text(
                              formatInr(line.lineTotal),
                              textAlign: TextAlign.end,
                              style: tabularMoneyStyle,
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
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(l10n.tr('pos_subtotal'), style: Theme.of(context).textTheme.bodySmall),
                  Text(formatInr(_subtotal), style: tabularMoneyStyle),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(l10n.tr('pos_tax'), style: Theme.of(context).textTheme.bodySmall),
                  Text(formatInr(_totalTax), style: tabularMoneyStyle),
                ],
              ),
              if (_totalDiscount > 0) ...[
                const SizedBox(height: 4),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(l10n.tr('pos_discount'), style: Theme.of(context).textTheme.bodySmall),
                    Text('-${formatInr(_totalDiscount)}', style: tabularMoneyStyle),
                  ],
                ),
              ],
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    l10n.tr('pos_grand_total'),
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                  ),
                  Text(
                    formatInr(_grandTotal),
                    style: tabularMoneyStyle.copyWith(
                      fontSize: 22,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                ],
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
                    ('Card', l10n.tr('pos_pay_card'), Icons.credit_card_rounded),
                  ])
                    ChoiceChip(
                      selected: _paymentMode == m.$1,
                      avatar: Icon(m.$3, size: 16),
                      label: Text(m.$2),
                      onSelected: (_) => setState(() => _paymentMode = m.$1),
                    ),
                ],
              ),
              if (_paymentMode == 'UPI' && (session.upiVpa?.isNotEmpty ?? false) && _grandTotal > 0) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: DesignTokens.infoBg,
                    borderRadius: BorderRadius.circular(10),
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
                          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (_paymentMode == 'Cash' && _grandTotal > 0) ...[
                const SizedBox(height: 10),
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
                        const Text('Return Change', style: TextStyle(fontSize: 11, color: DesignTokens.textMuted)),
                        Text(formatInr(change), style: tabularMoneyStyle),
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
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: const BoxDecoration(
        color: DesignTokens.surfaceCard,
        border: Border(top: BorderSide(color: DesignTokens.borderSubtle)),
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
                  style: const TextStyle(fontSize: 12, color: DesignTokens.textSecondary),
                ),
                Text(
                  formatInr(
                    _lastCompletedInvoice != null && _cart.isEmpty
                        ? _lastCompletedInvoice!.grandTotal
                        : _grandTotal,
                  ),
                  style: tabularMoneyStyle.copyWith(fontSize: 18),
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
                  backgroundColor: DesignTokens.surfaceCard,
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
    final customers = await ref.read(billMateApiProvider).searchCustomers(limit: 40);
    if (!mounted) return;
    final picked = await showDialog<CustomerDto>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Select Customer'),
        children: [
          for (final c in customers)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, c),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('${c.name} ${c.phone ?? ''}'),
                    if (c.outstandingBalance > 0)
                      Text(
                        formatInr(c.outstandingBalance),
                        style: const TextStyle(color: DesignTokens.danger, fontWeight: FontWeight.w600),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
    if (picked != null) setState(() => _selectedCustomer = picked);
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
