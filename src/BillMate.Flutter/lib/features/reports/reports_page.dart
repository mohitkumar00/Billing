import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../core/constants/design_tokens.dart';
import '../../core/localization/app_localizations.dart';
import '../../core/network/api_error.dart';
import '../../core/network/billmate_api.dart';
import '../../core/network/session_state.dart';
import '../../core/utils/indian_retail_helpers.dart';
import '../../shared/theme/app_theme.dart';
import '../../shared/widgets/app_animations.dart';
import '../../shared/widgets/saas_components.dart';
import '../../shared/widgets/state_views.dart';

class ReportsPage extends ConsumerStatefulWidget {
  final int initialTab;
  const ReportsPage({super.key, this.initialTab = 0});

  @override
  ConsumerState<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends ConsumerState<ReportsPage> {
  late int _tabIndex = widget.initialTab;
  bool _loading = true;
  String? _error;
  String _rangeMode = 'Month'; // Month, Year, 30d, Custom
  DateTime? _customFrom;
  DateTime? _customTo;

  Map<String, dynamic> _dayBook = const {};
  Map<String, dynamic> _gstr1 = const {};
  Map<String, dynamic> _gstr3b = const {};
  List<dynamic> _expenses = const [];
  List<dynamic> _categorySales = const [];
  List<dynamic> _deadStock = const [];
  Map<String, dynamic> _profitLoss = const {};

  (DateTime, DateTime) _resolveRange() {
    final now = DateTime.now();
    switch (_rangeMode) {
      case 'Year':
        return (DateTime(now.year, 1, 1), now);
      case '30d':
        return (now.subtract(const Duration(days: 30)), now);
      case 'Custom':
        if (_customFrom != null && _customTo != null) {
          return (
            DateTime(_customFrom!.year, _customFrom!.month, _customFrom!.day),
            DateTime(_customTo!.year, _customTo!.month, _customTo!.day, 23, 59, 59),
          );
        }
        return (DateTime(now.year, now.month, 1), now);
      default:
        return (DateTime(now.year, now.month, 1), now);
    }
  }

  String _rangeLabel() {
    final (from, to) = _resolveRange();
    final fmt = DateFormat('dd MMM yyyy');
    return '${fmt.format(from)} – ${fmt.format(to)}';
  }

  Future<void> _pickCustomRange() async {
    final (curFrom, curTo) = _resolveRange();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 1)),
      initialDateRange: DateTimeRange(start: curFrom, end: curTo),
    );
    if (picked != null) {
      setState(() {
        _rangeMode = 'Custom';
        _customFrom = picked.start;
        _customTo = picked.end;
      });
      _load();
    }
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant ReportsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialTab != oldWidget.initialTab) {
      setState(() => _tabIndex = widget.initialTab);
      _load();
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final api = ref.read(billMateApiProvider);
      final (from, to) = _resolveRange();

      switch (_tabIndex) {
        case 0:
          _dayBook = await api.getDayBook();
        case 1:
          _gstr1 = await api.getGstr1(from, to);
        case 2:
          _gstr3b = await api.getGstr3b(from, to);
        case 3:
          _expenses = await api.getExpenses(from: from, to: to);
        case 4:
          _categorySales = await api.getCategorySales(from, to);
        case 5:
          _deadStock = await api.getDeadStock(days: 60);
        case 6:
          _profitLoss = await api.getProfitAndLoss(from, to);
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

  Future<void> _showAddExpenseSheet() async {
    final api = ref.read(billMateApiProvider);
    List<dynamic> categories = const [];
    try {
      categories = await api.getExpenseCategories();
    } catch (e) {
      if (mounted) {
        final isHindi = ref.read(localeProvider).languageCode == 'hi';
        AppToast.showError(context, ApiErrorMapper.message(e, isHindi: isHindi));
      }
      return;
    }
    if (!mounted) return;

    String selectedCategoryId = categories.isNotEmpty
        ? (categories.first['id'] ?? '').toString()
        : '';
    final amtCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    String mode = 'Cash';
    bool saving = false;

    final saved = await showAppBottomSheet<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Record Shop Expense', style: Theme.of(ctx).textTheme.titleMedium),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    value: selectedCategoryId.isEmpty ? null : selectedCategoryId,
                    decoration: const InputDecoration(labelText: 'Expense Category *'),
                    items: [
                      for (final c in categories)
                        DropdownMenuItem(
                          value: (c['id'] ?? '').toString(),
                          child: Text((c['name'] ?? 'Expense').toString()),
                        ),
                    ],
                    onChanged: (v) {
                      if (v != null) setModalState(() => selectedCategoryId = v);
                    },
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: () async {
                    final catNameCtrl = TextEditingController();
                    final created = await showDialog<Map<String, dynamic>>(
                      context: ctx,
                      builder: (dCtx) => AlertDialog(
                        title: const Text('New Expense Category'),
                        content: TextField(
                          controller: catNameCtrl,
                          autofocus: true,
                          decoration: const InputDecoration(
                            labelText: 'Category Name (e.g. Packaging, Tea)',
                          ),
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(dCtx),
                            child: const Text('Cancel'),
                          ),
                          ElevatedButton(
                            onPressed: () async {
                              final name = catNameCtrl.text.trim();
                              if (name.isEmpty) return;
                              try {
                                final res = await api.createExpenseCategory(name: name);
                                if (dCtx.mounted) Navigator.pop(dCtx, res);
                              } catch (e) {
                                if (dCtx.mounted) {
                                  AppToast.showError(dCtx, ApiErrorMapper.message(e));
                                }
                              }
                            },
                            child: const Text('Add'),
                          ),
                        ],
                      ),
                    );
                    if (created != null && created['id'] != null) {
                      final refreshed = await api.getExpenseCategories();
                      setModalState(() {
                        categories = refreshed;
                        selectedCategoryId = created['id'].toString();
                      });
                    }
                  },
                  icon: const Icon(Icons.add_rounded, size: 17),
                  label: const Text('Custom'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: amtCtrl,
              autofocus: true,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Amount (₹) *'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: descCtrl,
              decoration: const InputDecoration(labelText: 'Description (e.g. Electricity, Tea, Rent)'),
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
                onPressed: saving
                    ? null
                    : () async {
                        final amt = double.tryParse(amtCtrl.text.trim()) ?? 0;
                        if (amt <= 0) {
                          AppToast.showError(ctx, 'Please enter a valid expense amount.');
                          return;
                        }
                        setModalState(() => saving = true);
                        try {
                          await api.createExpense({
                            'expenseCategoryId': selectedCategoryId,
                            'amount': amt,
                            'paymentMode': mode,
                            if (descCtrl.text.trim().isNotEmpty)
                              'description': descCtrl.text.trim(),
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
                icon: const Icon(Icons.check_rounded),
                label: Text(saving ? 'Saving...' : 'Save Expense'),
              ),
            ),
          ],
        ),
      ),
    );
    if (saved == true) {
      if (mounted) AppToast.showSuccess(context, 'Expense recorded!');
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations(ref.watch(localeProvider));
    final session = ref.watch(sessionProvider);

    final tabs = [
      (l10n.tr('rep_daybook'), Icons.menu_book_rounded),
      (l10n.tr('rep_gstr1'), Icons.receipt_long_rounded),
      (l10n.tr('rep_gstr3b'), Icons.calculate_outlined),
      (l10n.tr('rep_expenses'), Icons.money_off_rounded),
      (l10n.tr('rep_categories'), Icons.category_outlined),
      (l10n.tr('rep_dead_stock'), Icons.hourglass_bottom_rounded),
      ('Profit & Loss', Icons.trending_up_rounded),
    ];

    final bm = context.bm;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: SaasPageHeader(
            title: l10n.tr('nav_reports'),
            subtitle: 'Period: ${_rangeLabel()}',
            actions: [
              for (final r in [
                ('Month', 'This Month'),
                ('Year', 'This Year'),
                ('30d', 'Last 30d'),
              ])
                ChoiceChip(
                  selected: _rangeMode == r.$1,
                  label: Text(r.$2),
                  onSelected: (_) {
                    setState(() => _rangeMode = r.$1);
                    _load();
                  },
                ),
              OutlinedButton.icon(
                onPressed: _pickCustomRange,
                icon: const Icon(Icons.date_range_rounded, size: 17),
                label: Text(_rangeMode == 'Custom' ? 'Custom Range ✓' : 'Custom Range'),
              ),
              if (_tabIndex == 3)
                ElevatedButton.icon(
                  onPressed: _showAddExpenseSheet,
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('Add Expense'),
                ),
            ],
          ),
        ),
        SizedBox(
          height: 50,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            itemCount: tabs.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, i) => ChoiceChip(
              selected: _tabIndex == i,
              avatar: Icon(tabs[i].$2, size: 16),
              label: Text(tabs[i].$1),
              onSelected: (_) {
                setState(() => _tabIndex = i);
                _load();
              },
            ),
          ),
        ),
        Divider(height: 1, color: bm.borderSubtle),
        Expanded(
          child: _loading
              ? const Padding(padding: EdgeInsets.all(16), child: SkeletonListView())
              : _error != null
                  ? ErrorStateView(message: _error!, onRetry: _load)
                  : ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        if (_tabIndex == 1 || _tabIndex == 2)
                          Container(
                            margin: const EdgeInsets.only(bottom: 14),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: DesignTokens.infoBg,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.info_outline_rounded, color: DesignTokens.info),
                                const SizedBox(width: 10),
                                const Expanded(
                                  child: Text(
                                    'Ready to share with your CA for monthly GST filing.',
                                    style: TextStyle(fontWeight: FontWeight.w600, color: DesignTokens.info),
                                  ),
                                ),
                                ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(backgroundColor: DesignTokens.whatsApp),
                                  onPressed: () => WhatsAppShareHelper.launchText(
                                    phone: '',
                                    message: 'GST Summary for ${session.businessName} is ready.',
                                  ),
                                  icon: const Icon(Icons.chat_rounded, size: 16),
                                  label: const Text('Share with CA'),
                                ),
                              ],
                            ),
                          ),
                        _buildTabContent(),
                      ],
                    ),
        ),
      ],
    );
  }

  Widget _buildTabContent() {
    return switch (_tabIndex) {
      0 => _buildDayBook(),
      1 => _buildKeyValueSummary('GSTR-1 Sales Summary', _gstr1),
      2 => _buildKeyValueSummary('GSTR-3B Tax Slabs Summary', _gstr3b),
      3 => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: ElevatedButton.icon(
                onPressed: _showAddExpenseSheet,
                icon: const Icon(Icons.add_rounded),
                label: const Text('Record Expense'),
              ),
            ),
            const SizedBox(height: 12),
            if (_expenses.isEmpty)
              EmptyStateView(
                icon: Icons.money_off_rounded,
                title: 'No expenses recorded yet',
                subtitle: 'Log daily shop expenses (rent, electricity, tea, transport) for accurate Day Book totals.',
                actionLabel: 'Record Expense',
                onAction: _showAddExpenseSheet,
              )
            else
              Card(
                child: ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: _expenses.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (_, i) {
                    final e = _expenses[i] as Map<String, dynamic>;
                    final amt = (e['amount'] as num?)?.toDouble() ?? 0;
                    return ListTile(
                      title: Text('${e['categoryName'] ?? 'Expense'} • ${e['description'] ?? ''}'),
                      subtitle: Text('${e['expenseDate'] ?? ''} • ${e['paymentMode'] ?? 'Cash'}'),
                      trailing: Text(
                        '-${formatInr(amt)}',
                        style: tabularMoneyStyle.copyWith(color: DesignTokens.danger),
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      4 => _buildSimpleList(_categorySales, 'No category sales yet', 'categoryName', 'grossSales'),
      5 => _buildSimpleList(_deadStock, 'No slow/dead stock items found', 'name', 'stockValue'),
      _ => _buildProfitAndLoss(),
    };
  }

  Widget _buildProfitAndLoss() {
    if (_profitLoss.isEmpty) {
      return const EmptyStateView(
        icon: Icons.trending_up_rounded,
        title: 'No profit data yet',
        subtitle: 'Create bills and record purchases or expenses to see your Profit & Loss summary.',
      );
    }

    final invoiceCount = (_profitLoss['invoiceCount'] as num?)?.toInt() ?? 0;
    final grossSales = (_profitLoss['grossSales'] as num?)?.toDouble() ?? 0;
    final cogs = (_profitLoss['costOfGoodsSold'] as num?)?.toDouble() ?? 0;
    final itemMarginProfit = (_profitLoss['itemMarginProfit'] as num?)?.toDouble() ?? 0;
    final itemMarginPct = (_profitLoss['itemMarginPercent'] as num?)?.toDouble() ?? 0;
    final stockPurchases = (_profitLoss['stockPurchaseExpenses'] as num?)?.toDouble() ?? 0;
    final operatingExpenses = (_profitLoss['operatingExpenses'] as num?)?.toDouble() ?? 0;
    final totalExpenses = (_profitLoss['totalExpenses'] as num?)?.toDouble() ?? 0;
    final netCashProfit = (_profitLoss['netCashProfit'] as num?)?.toDouble() ?? 0;
    final breakdown = (_profitLoss['expenseBreakdown'] as List<dynamic>?) ?? const [];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            _MiniMetric(
              'Net Shop Profit (Cash)',
              formatInr(netCashProfit),
              netCashProfit >= 0 ? DesignTokens.success : DesignTokens.danger,
            ),
            _MiniMetric(
              'Item Margin (${itemMarginPct.toStringAsFixed(1)}%)',
              formatInr(itemMarginProfit),
              itemMarginProfit >= 0 ? DesignTokens.brandPrimaryDefault : DesignTokens.danger,
            ),
            _MiniMetric('Total Sales ($invoiceCount bills)', formatInr(grossSales), DesignTokens.info),
            _MiniMetric('Purchase Cost (COGS)', formatInr(cogs), DesignTokens.warning),
            _MiniMetric('Total Expenses', formatInr(totalExpenses), DesignTokens.danger),
          ],
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Profit & Expense Breakdown', style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 8),
                ListTile(
                  dense: true,
                  title: const Text('Selling Revenue (Total Sales)'),
                  trailing: Text(formatInr(grossSales), style: tabularMoneyStyle),
                ),
                ListTile(
                  dense: true,
                  title: const Text('Item Purchase Cost (COGS)'),
                  trailing: Text('-${formatInr(cogs)}', style: tabularMoneyStyle.copyWith(color: DesignTokens.warning)),
                ),
                ListTile(
                  dense: true,
                  title: const Text('Estimated Item-Margin Profit', style: TextStyle(fontWeight: FontWeight.w700)),
                  trailing: Text(
                    formatInr(itemMarginProfit),
                    style: tabularMoneyStyle.copyWith(
                      fontWeight: FontWeight.w700,
                      color: itemMarginProfit >= 0 ? DesignTokens.success : DesignTokens.danger,
                    ),
                  ),
                ),
                const Divider(),
                ListTile(
                  dense: true,
                  title: const Text('Vendor Stock Purchases (Paid)'),
                  trailing: Text('-${formatInr(stockPurchases)}', style: tabularMoneyStyle.copyWith(color: DesignTokens.danger)),
                ),
                ListTile(
                  dense: true,
                  title: const Text('Shop Operating Expenses'),
                  trailing: Text('-${formatInr(operatingExpenses)}', style: tabularMoneyStyle.copyWith(color: DesignTokens.danger)),
                ),
                ListTile(
                  dense: true,
                  title: const Text('Net Shop Profit (Sales − All Expenses)', style: TextStyle(fontWeight: FontWeight.w700)),
                  trailing: Text(
                    formatInr(netCashProfit),
                    style: tabularMoneyStyle.copyWith(
                      fontWeight: FontWeight.w700,
                      color: netCashProfit >= 0 ? DesignTokens.success : DesignTokens.danger,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (breakdown.isNotEmpty) ...[
          const SizedBox(height: 14),
          Card(
            child: ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: breakdown.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (_, i) {
                final b = breakdown[i] as Map<String, dynamic>;
                final amt = (b['amount'] as num?)?.toDouble() ?? 0;
                final cnt = (b['count'] as num?)?.toInt() ?? 0;
                return ListTile(
                  title: Text('${b['categoryName'] ?? 'Expense'} ($cnt entries)', style: const TextStyle(fontWeight: FontWeight.w600)),
                  trailing: Text('-${formatInr(amt)}', style: tabularMoneyStyle.copyWith(color: DesignTokens.danger)),
                );
              },
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildDayBook() {
    final totalSales = (_dayBook['totalSales'] as num?)?.toDouble() ?? 0;
    final cashSales = (_dayBook['cashSales'] as num?)?.toDouble() ?? 0;
    final upiSales = (_dayBook['upiSales'] as num?)?.toDouble() ?? 0;
    final netCash = (_dayBook['netCashInHand'] as num?)?.toDouble() ?? 0;
    final txns = _dayBook['transactions'] as List<dynamic>? ?? const [];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _MiniMetric('Total Sales', formatInr(totalSales), DesignTokens.info),
            _MiniMetric('Cash Sales', formatInr(cashSales), DesignTokens.success),
            _MiniMetric('UPI Sales', formatInr(upiSales), DesignTokens.brandPrimaryDefault),
            _MiniMetric('Cash in Drawer', formatInr(netCash), DesignTokens.warning),
            ElevatedButton.icon(
              onPressed: () => _showCashTallySheet(netCash),
              icon: const Icon(Icons.point_of_sale_rounded, size: 18),
              label: const Text('Galla / Cash Tally'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (txns.isEmpty)
          const EmptyStateView(
            icon: Icons.menu_book_rounded,
            title: 'No transactions today yet',
            subtitle: 'Cash, UPI, and expense entries for today will appear here.',
          )
        else
          Card(
            child: ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: txns.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (_, i) {
                final t = txns[i] as Map<String, dynamic>;
                final inflow = (t['inflow'] as num?)?.toDouble() ?? 0;
                final outflow = (t['outflow'] as num?)?.toDouble() ?? 0;
                return ListTile(
                  title: Text('${t['referenceNumber'] ?? ''} • ${t['description'] ?? ''}'),
                  subtitle: Text('${t['time'] ?? ''} • ${t['paymentMode'] ?? ''}'),
                  trailing: Text(
                    inflow > 0 ? '+${formatInr(inflow)}' : '-${formatInr(outflow)}',
                    style: tabularMoneyStyle.copyWith(
                      color: inflow > 0 ? DesignTokens.success : DesignTokens.danger,
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

  Future<void> _showCashTallySheet(double netDayBookCash) async {
    final openingCtrl = TextEditingController(text: '0');
    final n500Ctrl = TextEditingController(text: '0');
    final n200Ctrl = TextEditingController(text: '0');
    final n100Ctrl = TextEditingController(text: '0');
    final n50Ctrl = TextEditingController(text: '0');
    final coinsCtrl = TextEditingController(text: '0');

    await showAppBottomSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final opening = double.tryParse(openingCtrl.text.trim()) ?? 0;
          final expected = opening + netDayBookCash;
          final counted =
              (int.tryParse(n500Ctrl.text.trim()) ?? 0) * 500 +
              (int.tryParse(n200Ctrl.text.trim()) ?? 0) * 200 +
              (int.tryParse(n100Ctrl.text.trim()) ?? 0) * 100 +
              (int.tryParse(n50Ctrl.text.trim()) ?? 0) * 50 +
              (double.tryParse(coinsCtrl.text.trim()) ?? 0);
          final diff = counted - expected;
          final matched = diff.abs() < 1;

          return SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('End-of-Day Galla (Cash Drawer) Tally', style: Theme.of(ctx).textTheme.titleMedium),
                const SizedBox(height: 10),
                TextField(
                  controller: openingCtrl,
                  keyboardType: TextInputType.number,
                  onChanged: (_) => setModalState(() {}),
                  decoration: const InputDecoration(labelText: 'Opening Cash in Drawer (₹)'),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final pair in [
                      ('₹500 ×', n500Ctrl),
                      ('₹200 ×', n200Ctrl),
                      ('₹100 ×', n100Ctrl),
                      ('₹50 ×', n50Ctrl),
                      ('Other / Coins ₹', coinsCtrl),
                    ])
                      SizedBox(
                        width: 130,
                        child: TextField(
                          controller: pair.$2,
                          keyboardType: TextInputType.number,
                          onChanged: (_) => setModalState(() {}),
                          decoration: InputDecoration(labelText: pair.$1),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: matched ? DesignTokens.successBg : DesignTokens.warningBg,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Expected in Drawer: ${formatInr(expected)}', style: tabularMoneyStyle),
                      Text('Counted Cash: ${formatInr(counted)}', style: tabularMoneyStyle),
                      const SizedBox(height: 4),
                      Text(
                        matched
                            ? 'Galla Matched! ✅'
                            : (diff > 0
                                ? 'Excess Cash: +${formatInr(diff)} ⚠️'
                                : 'Cash Short: ${formatInr(diff)} ⚠️'),
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: matched ? DesignTokens.success : DesignTokens.danger,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                ElevatedButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Done'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildKeyValueSummary(String title, Map<String, dynamic> data) {
    final entries = data.entries.where((e) => e.value is num || e.value is String).toList();
    if (entries.isEmpty) {
      return EmptyStateView(
        icon: Icons.bar_chart_rounded,
        title: 'No data for $title',
        subtitle: 'Create bills this month to see GST summaries here.',
      );
    }
    return Card(
      child: ListView.separated(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: entries.length,
        separatorBuilder: (_, __) => const Divider(height: 1),
        itemBuilder: (_, i) {
          final e = entries[i];
          final v = e.value is num ? formatInr(e.value as num) : e.value.toString();
          return ListTile(
            title: Text(e.key, style: const TextStyle(fontWeight: FontWeight.w600)),
            trailing: Text(v, style: tabularMoneyStyle),
          );
        },
      ),
    );
  }

  Widget _buildSimpleList(
    List<dynamic> list,
    String emptyTitle,
    String labelKey,
    String valueKey,
  ) {
    if (list.isEmpty) {
      return EmptyStateView(
        icon: Icons.bar_chart_rounded,
        title: emptyTitle,
        subtitle: 'Data will appear as you record transactions.',
      );
    }
    return Card(
      child: ListView.separated(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: list.length,
        separatorBuilder: (_, __) => const Divider(height: 1),
        itemBuilder: (_, i) {
          final item = list[i] as Map<String, dynamic>;
          final val = item[valueKey];
          return ListTile(
            title: Text((item[labelKey] ?? 'Item').toString()),
            trailing: Text(
              val is num ? val.toStringAsFixed(2) : (val?.toString() ?? ''),
              style: tabularMoneyStyle,
            ),
          );
        },
      ),
    );
  }
}

class _MiniMetric extends StatelessWidget {
  final String label;
  final String value;
  final Color color;

  const _MiniMetric(this.label, this.value, this.color);

  @override
  Widget build(BuildContext context) {
    final bm = context.bm;
    return Container(
      width: 180,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: bm.surfaceCard,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: bm.borderSubtle),
        boxShadow: bm.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 12, color: bm.textSecondary)),
          const SizedBox(height: 6),
          Text(value, style: tabularMoneyStyle.copyWith(fontSize: 18, color: color)),
        ],
      ),
    );
  }
}
