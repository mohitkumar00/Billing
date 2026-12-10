import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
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
import '../../shared/widgets/saas_components.dart';
import '../../shared/widgets/state_views.dart';

class _DailySalesPoint {
  final DateTime day;
  final double total;
  const _DailySalesPoint(this.day, this.total);
}

class _DashboardData {
  final double todaysSales;
  final double weekRevenue;
  final int todaysCount;
  final double udhaarTotal;
  final int lowStockCount;
  final List<ProductDto> lowStockItems;
  final List<InvoiceSummaryDto> recentBills;
  final List<_DailySalesPoint> dailySales;

  const _DashboardData({
    required this.todaysSales,
    required this.weekRevenue,
    required this.todaysCount,
    required this.udhaarTotal,
    required this.lowStockCount,
    required this.lowStockItems,
    required this.recentBills,
    required this.dailySales,
  });
}

class DashboardPage extends ConsumerStatefulWidget {
  const DashboardPage({super.key});

  @override
  ConsumerState<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends ConsumerState<DashboardPage> {
  bool _loading = true;
  String? _error;
  _DashboardData? _data;
  bool _showOnboarding = true;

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
      final now = DateTime.now();
      final startOfDay = DateTime(now.year, now.month, now.day);
      final sevenDaysAgo = startOfDay.subtract(const Duration(days: 6));

      final results = await Future.wait([
        api.queryInvoices(from: sevenDaysAgo, to: now, pageSize: 100),
        api.searchCustomers(limit: 50),
        api.getLowStockProducts(),
      ]);

      final weekBills = results[0] as List<InvoiceSummaryDto>;
      final customers = results[1] as List<CustomerDto>;
      final lowStock = results[2] as List<ProductDto>;

      final activeWeekBills =
          weekBills.where((b) => b.status != 'Cancelled').toList();
      final todaysBills = activeWeekBills
          .where((b) => !b.issuedAt.isBefore(startOfDay))
          .toList();

      final todaysSales =
          todaysBills.fold<double>(0, (sum, b) => sum + b.grandTotal);
      final weekRevenue =
          activeWeekBills.fold<double>(0, (sum, b) => sum + b.grandTotal);
      final udhaar = customers.fold<double>(
        0,
        (sum, c) =>
            sum + (c.outstandingBalance > 0 ? c.outstandingBalance : 0),
      );

      final dailyPoints = List.generate(7, (i) {
        final d = sevenDaysAgo.add(Duration(days: i));
        final nextD = d.add(const Duration(days: 1));
        final dayTotal = activeWeekBills
            .where((b) =>
                !b.issuedAt.isBefore(d) && b.issuedAt.isBefore(nextD))
            .fold<double>(0, (s, b) => s + b.grandTotal);
        return _DailySalesPoint(d, dayTotal);
      });

      if (mounted) {
        setState(() {
          _data = _DashboardData(
            todaysSales: todaysSales,
            weekRevenue: weekRevenue,
            todaysCount: todaysBills.length,
            udhaarTotal: udhaar,
            lowStockCount: lowStock.length,
            lowStockItems: lowStock.take(4).toList(),
            recentBills: weekBills.take(8).toList(),
            dailySales: dailyPoints,
          );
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

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations(ref.watch(localeProvider));
    final sync = ref.watch(syncStatusProvider);
    final session = ref.watch(sessionProvider);
    final bm = context.bm;
    final primary = Theme.of(context).colorScheme.primary;

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(DesignTokens.spaceLG),
        children: [
          SaasPageHeader(
            title: l10n.tr('nav_home'),
            subtitle:
                '${session.businessName} • ${sync.pendingCount == 0 ? 'All devices synced' : '${sync.pendingCount} pending sync'}',
            actions: [
              OutlinedButton.icon(
                onPressed: () => context.go('/khata'),
                icon: const Icon(Icons.payments_outlined,
                    size: 17, color: DesignTokens.success),
                label: Text(l10n.tr('dash_receive_udhaar')),
              ),
              OutlinedButton.icon(
                onPressed: () => context.go('/inventory'),
                icon: const Icon(Icons.add_box_outlined,
                    size: 17, color: DesignTokens.info),
                label: Text(l10n.tr('dash_add_stock')),
              ),
              OutlinedButton.icon(
                onPressed: () => context.go('/reports?tab=3'),
                icon: const Icon(Icons.receipt_outlined,
                    size: 17, color: DesignTokens.warning),
                label: const Text('Record Expense'),
              ),
              ElevatedButton.icon(
                onPressed: () => context.go('/pos'),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: Text(l10n.tr('dash_new_bill')),
              ),
            ],
          ),
          const SizedBox(height: DesignTokens.spaceLG),

          if (_showOnboarding)
            Padding(
              padding: const EdgeInsets.only(bottom: DesignTokens.spaceLG),
              child: SaasCard(
                backgroundColor: bm.primarySoft.withValues(alpha: bm.isDark ? 0.35 : 0.6),
                borderColor: primary.withValues(alpha: 0.22),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Row(
                  children: [
                    Icon(Icons.rocket_launch_rounded, color: primary, size: 18),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            'Quick Setup:',
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 12.5,
                              color: bm.textPrimary,
                            ),
                          ),
                          _SetupStepPill(
                            step: '1',
                            label: 'Printer & Backup',
                            onTap: () => context.go('/backup'),
                          ),
                          _SetupStepPill(
                            step: '2',
                            label: 'Import Stock',
                            onTap: () => context.go('/inventory'),
                          ),
                          _SetupStepPill(
                            step: '3',
                            label: 'First Bill',
                            onTap: () => context.go('/pos'),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Dismiss',
                      visualDensity: VisualDensity.compact,
                      icon: Icon(Icons.close_rounded,
                          size: 18, color: bm.textMuted),
                      onPressed: () => setState(() => _showOnboarding = false),
                    ),
                  ],
                ),
              ),
            ),

          AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            child: _loading
                ? const Column(
                    key: ValueKey('dash_loading'),
                    children: [
                      SkeletonKpiGrid(),
                      SizedBox(height: DesignTokens.spaceLG),
                      SkeletonListView(itemCount: 4),
                    ],
                  )
                : _error != null
                    ? ErrorStateView(
                        key: const ValueKey('dash_error'),
                        message: _error!,
                        offlineAvailable:
                            ref.read(offlineStoreProvider).isSupported,
                        onRetry: _load,
                      )
                    : _data == null
                        ? const SizedBox.shrink()
                        : FadeSlideIn(
                            key: const ValueKey('dash_content'),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                // KPI Stat Row
                                LayoutBuilder(
                                  builder: (context, c) {
                                    final cols = c.maxWidth >= 960
                                        ? 4
                                        : (c.maxWidth >= 600 ? 2 : 1);
                                    return GridView.count(
                                      crossAxisCount: cols,
                                      shrinkWrap: true,
                                      physics:
                                          const NeverScrollableScrollPhysics(),
                                      mainAxisSpacing: DesignTokens.spaceMD,
                                      crossAxisSpacing: DesignTokens.spaceMD,
                                      childAspectRatio:
                                          cols == 4 ? 1.8 : (cols == 2 ? 2.1 : 2.6),
                                      children: [
                                        SaasStatCard(
                                          index: 0,
                                          label: l10n.tr('dash_todays_sales'),
                                          value: formatInr(_data!.todaysSales),
                                          subtitle:
                                              '${_data!.todaysCount} invoices today',
                                          icon: Icons.trending_up_rounded,
                                          accentColor: DesignTokens.success,
                                          onTap: () => context.go('/invoices'),
                                        ),
                                        SaasStatCard(
                                          index: 1,
                                          label: '7-Day Revenue',
                                          value: formatInr(_data!.weekRevenue),
                                          subtitle: 'View GST & reports',
                                          icon: Icons.bar_chart_rounded,
                                          accentColor: primary,
                                          onTap: () => context.go('/reports'),
                                        ),
                                        SaasStatCard(
                                          index: 2,
                                          label: l10n.tr('dash_udhaar_collect'),
                                          value: formatInr(_data!.udhaarTotal),
                                          subtitle: 'Pending customer dues',
                                          icon: Icons.menu_book_rounded,
                                          accentColor: DesignTokens.warning,
                                          onTap: () => context.go('/khata'),
                                        ),
                                        SaasStatCard(
                                          index: 3,
                                          label: l10n.tr('dash_low_stock'),
                                          value: '${_data!.lowStockCount}',
                                          subtitle: _data!.lowStockCount == 0
                                              ? 'All stock healthy'
                                              : 'Items need restock',
                                          icon: Icons.inventory_2_outlined,
                                          accentColor: _data!.lowStockCount > 0
                                              ? DesignTokens.danger
                                              : DesignTokens.info,
                                          onTap: () => context.go('/inventory'),
                                        ),
                                      ],
                                    );
                                  },
                                ),
                                const SizedBox(height: DesignTokens.spaceLG),

                                // Analytics Chart + Payment Mix / Alerts Row
                                LayoutBuilder(
                                  builder: (context, c) {
                                    final chartCard = _WeeklySalesChartCard(
                                      points: _data!.dailySales,
                                      totalWeek: _data!.weekRevenue,
                                    );
                                    final sideCard = _PaymentAndAlertsCard(
                                      bills: _data!.recentBills,
                                      lowStockItems: _data!.lowStockItems,
                                      onViewInventory: () =>
                                          context.go('/inventory'),
                                    );

                                    if (c.maxWidth >= 900) {
                                      return Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Expanded(flex: 7, child: chartCard),
                                          const SizedBox(
                                              width: DesignTokens.spaceMD),
                                          Expanded(flex: 5, child: sideCard),
                                        ],
                                      );
                                    }
                                    return Column(
                                      children: [
                                        chartCard,
                                        const SizedBox(
                                            height: DesignTokens.spaceMD),
                                        sideCard,
                                      ],
                                    );
                                  },
                                ),
                                const SizedBox(height: DesignTokens.spaceXL),

                                // Recent Transactions Table
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      l10n.tr('dash_recent_bills'),
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleLarge,
                                    ),
                                    TextButton.icon(
                                      onPressed: () =>
                                          context.go('/invoices'),
                                      icon: const Icon(
                                          Icons.arrow_forward_rounded,
                                          size: 16),
                                      label: const Text('View all'),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: DesignTokens.spaceSM),
                                if (_data!.recentBills.isEmpty)
                                  EmptyStateView(
                                    icon: Icons.receipt_long_rounded,
                                    title: l10n.tr('dash_empty_bills'),
                                    subtitle:
                                        'Create your first cash, UPI, or udhaar invoice.',
                                    actionLabel: l10n.tr('dash_new_bill'),
                                    onAction: () => context.go('/pos'),
                                  )
                                else
                                  SaasTableCard(
                                    headers: [
                                      Expanded(
                                        flex: 3,
                                        child: Text('INVOICE / CUSTOMER',
                                            style: Theme.of(context)
                                                .textTheme
                                                .labelSmall),
                                      ),
                                      Expanded(
                                        flex: 2,
                                        child: Text('PAYMENT & STATUS',
                                            style: Theme.of(context)
                                                .textTheme
                                                .labelSmall),
                                      ),
                                      Expanded(
                                        flex: 2,
                                        child: Align(
                                          alignment: Alignment.centerRight,
                                          child: Text('AMOUNT',
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .labelSmall),
                                        ),
                                      ),
                                      const SizedBox(width: 88),
                                    ],
                                    itemCount: _data!.recentBills.length,
                                    rowBuilder: (ctx, i) {
                                      final bill = _data!.recentBills[i];
                                      final statusStyle =
                                          _billStatusStyle(bill.status);
                                      final mode = bill.paymentMode ?? 'Cash';
                                      return InkWell(
                                        onTap: () => context.go('/invoices'),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 16, vertical: 12),
                                          child: Row(
                                            children: [
                                              Expanded(
                                                flex: 3,
                                                child: Row(
                                                  children: [
                                                    Container(
                                                      width: 34,
                                                      height: 34,
                                                      decoration: BoxDecoration(
                                                        color: bm.primarySoft,
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                                8),
                                                      ),
                                                      child: Icon(
                                                          Icons.receipt_rounded,
                                                          color: primary,
                                                          size: 17),
                                                    ),
                                                    const SizedBox(width: 12),
                                                    Expanded(
                                                      child: Column(
                                                        crossAxisAlignment:
                                                            CrossAxisAlignment
                                                                .start,
                                                        children: [
                                                          Text(
                                                            bill.invoiceNumber,
                                                            maxLines: 1,
                                                            overflow:
                                                                TextOverflow
                                                                    .ellipsis,
                                                            style: TextStyle(
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w600,
                                                              fontSize: 13.5,
                                                              color: bm
                                                                  .textPrimary,
                                                            ),
                                                          ),
                                                          Text(
                                                            bill.customerName ??
                                                                'Walk-in Customer',
                                                            maxLines: 1,
                                                            overflow:
                                                                TextOverflow
                                                                    .ellipsis,
                                                            style: TextStyle(
                                                              fontSize: 12,
                                                              color:
                                                                  bm.textMuted,
                                                            ),
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                              Expanded(
                                                flex: 2,
                                                child: Wrap(
                                                  spacing: 6,
                                                  runSpacing: 4,
                                                  children: [
                                                    StatusPill(
                                                      label: bill.status,
                                                      color: statusStyle.$1,
                                                      backgroundColor:
                                                          statusStyle.$2,
                                                    ),
                                                    Container(
                                                      padding: const EdgeInsets
                                                          .symmetric(
                                                          horizontal: 8,
                                                          vertical: 4),
                                                      decoration: BoxDecoration(
                                                        color: bm.surfaceMuted,
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                                DesignTokens
                                                                    .radiusPill),
                                                      ),
                                                      child: Text(
                                                        mode,
                                                        style: TextStyle(
                                                          fontSize: 11,
                                                          fontWeight:
                                                              FontWeight.w600,
                                                          color:
                                                              bm.textSecondary,
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                              Expanded(
                                                flex: 2,
                                                child: Align(
                                                  alignment:
                                                      Alignment.centerRight,
                                                  child: Text(
                                                    formatInr(bill.grandTotal),
                                                    style: tabularMoneyStyle
                                                        .copyWith(
                                                      fontSize: 14.5,
                                                      color: bm.textPrimary,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 8),
                                              SizedBox(
                                                width: 80,
                                                child: Row(
                                                  mainAxisAlignment:
                                                      MainAxisAlignment.end,
                                                  children: [
                                                    IconButton(
                                                      tooltip:
                                                          'Send on WhatsApp',
                                                      visualDensity:
                                                          VisualDensity.compact,
                                                      icon: const Icon(
                                                          Icons.chat_rounded,
                                                          size: 18,
                                                          color: DesignTokens
                                                              .whatsApp),
                                                      onPressed: () =>
                                                          WhatsAppShareHelper
                                                              .launchInvoiceShare(
                                                        businessName: session
                                                            .businessName,
                                                        invoiceNumber: bill
                                                            .invoiceNumber,
                                                        grandTotal:
                                                            bill.grandTotal,
                                                        balanceDue:
                                                            bill.balanceDue,
                                                        customerPhone:
                                                            bill.customerPhone,
                                                        upiVpa: session.upiVpa,
                                                      ),
                                                    ),
                                                    IconButton(
                                                      tooltip: 'View PDF',
                                                      visualDensity:
                                                          VisualDensity.compact,
                                                      icon: const Icon(
                                                          Icons
                                                              .picture_as_pdf_outlined,
                                                          size: 18),
                                                      onPressed: () => context.go(
                                                          '/pdf/${bill.id}?number=${bill.invoiceNumber}'),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                              ],
                            ),
                          ),
          ),
        ],
      ),
    );
  }
}

class _WeeklySalesChartCard extends StatelessWidget {
  final List<_DailySalesPoint> points;
  final double totalWeek;

  const _WeeklySalesChartCard({
    required this.points,
    required this.totalWeek,
  });

  @override
  Widget build(BuildContext context) {
    final bm = context.bm;
    final primary = Theme.of(context).colorScheme.primary;
    final maxY = points.isEmpty
        ? 1000.0
        : (points.map((p) => p.total).reduce((a, b) => a > b ? a : b) * 1.2)
            .clamp(500.0, double.infinity);

    return SaasCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('7-Day Sales Revenue',
                      style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 2),
                  Text('Daily settled & billed volume',
                      style: TextStyle(fontSize: 12, color: bm.textMuted)),
                ],
              ),
              Text(
                formatInr(totalWeek),
                style: tabularMoneyStyle.copyWith(
                  fontSize: 18,
                  color: primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          SizedBox(
            height: 210,
            child: BarChart(
              BarChartData(
                maxY: maxY,
                gridData: FlGridData(
                  show: true,
                  drawVerticalLine: false,
                  horizontalInterval: maxY / 4,
                  getDrawingHorizontalLine: (_) => FlLine(
                    color: bm.borderSubtle,
                    strokeWidth: 1,
                  ),
                ),
                borderData: FlBorderData(show: false),
                titlesData: FlTitlesData(
                  topTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false)),
                  rightTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false)),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 52,
                      getTitlesWidget: (val, _) => Text(
                        val >= 1000
                            ? '₹${(val / 1000).toStringAsFixed(0)}k'
                            : '₹${val.toStringAsFixed(0)}',
                        style: TextStyle(fontSize: 10.5, color: bm.textMuted),
                      ),
                    ),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      getTitlesWidget: (idx, _) {
                        final i = idx.toInt();
                        if (i < 0 || i >= points.length) {
                          return const SizedBox.shrink();
                        }
                        return Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            DateFormat('E').format(points[i].day),
                            style:
                                TextStyle(fontSize: 11, color: bm.textSecondary),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                barTouchData: BarTouchData(
                  touchTooltipData: BarTouchTooltipData(
                    getTooltipItem: (group, _, rod, __) {
                      final day = points[group.x.toInt()].day;
                      return BarTooltipItem(
                        '${DateFormat('dd MMM').format(day)}\n${formatInr(rod.toY)}',
                        const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                          fontSize: 12,
                        ),
                      );
                    },
                  ),
                ),
                barGroups: [
                  for (int i = 0; i < points.length; i++)
                    BarChartGroupData(
                      x: i,
                      barRods: [
                        BarChartRodData(
                          toY: points[i].total,
                          width: 22,
                          color: i == points.length - 1
                              ? primary
                              : primary.withValues(alpha: 0.45),
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(6),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOutCubic,
            ),
          ),
        ],
      ),
    ).animate().fadeIn(duration: 240.ms).slideY(begin: 0.04, end: 0);
  }
}

class _PaymentAndAlertsCard extends StatelessWidget {
  final List<InvoiceSummaryDto> bills;
  final List<ProductDto> lowStockItems;
  final VoidCallback onViewInventory;

  const _PaymentAndAlertsCard({
    required this.bills,
    required this.lowStockItems,
    required this.onViewInventory,
  });

  @override
  Widget build(BuildContext context) {
    final bm = context.bm;
    final primary = Theme.of(context).colorScheme.primary;
    double cash = 0, upi = 0, credit = 0;
    for (final b in bills.where((b) => b.status != 'Cancelled')) {
      final m = (b.paymentMode ?? 'Cash').toLowerCase();
      if (m.contains('upi')) {
        upi += b.grandTotal;
      } else if (m.contains('credit') || m.contains('udhaar')) {
        credit += b.grandTotal;
      } else {
        cash += b.grandTotal;
      }
    }
    final total = cash + upi + credit;

    return SaasCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Payment Mix', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: SizedBox(
              height: 8,
              child: total <= 0
                  ? Container(color: bm.surfaceMuted)
                  : Row(
                      children: [
                        if (cash > 0)
                          Expanded(
                            flex: (cash * 100).round().clamp(1, 100000),
                            child: Container(color: DesignTokens.success),
                          ),
                        if (upi > 0)
                          Expanded(
                            flex: (upi * 100).round().clamp(1, 100000),
                            child: Container(color: primary),
                          ),
                        if (credit > 0)
                          Expanded(
                            flex: (credit * 100).round().clamp(1, 100000),
                            child: Container(color: DesignTokens.warning),
                          ),
                      ],
                    ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _LegendItem('Cash', formatInr(cash), DesignTokens.success),
              _LegendItem('UPI', formatInr(upi), primary),
              _LegendItem('Credit', formatInr(credit), DesignTokens.warning),
            ],
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Divider(height: 1),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Low Stock Alerts',
                  style: Theme.of(context).textTheme.titleMedium),
              TextButton(
                onPressed: onViewInventory,
                child: const Text('Restock'),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (lowStockItems.isEmpty)
            Text(
              'All items are above reorder levels.',
              style: TextStyle(fontSize: 12.5, color: bm.textMuted),
            )
          else
            for (final item in lowStockItems)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: item.isOutOfStock
                            ? DesignTokens.danger
                            : DesignTokens.warning,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        item.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: bm.textPrimary),
                      ),
                    ),
                    Text(
                      '${item.currentStock.toStringAsFixed(0)} ${item.unit}',
                      style: tabularMoneyStyle.copyWith(
                        fontSize: 12.5,
                        color: item.isOutOfStock
                            ? DesignTokens.danger
                            : DesignTokens.warning,
                      ),
                    ),
                  ],
                ),
              ),
        ],
      ),
    ).animate(delay: 60.ms).fadeIn(duration: 240.ms).slideY(begin: 0.04, end: 0);
  }
}

class _LegendItem extends StatelessWidget {
  final String label;
  final String value;
  final Color color;

  const _LegendItem(this.label, this.value, this.color);

  @override
  Widget build(BuildContext context) {
    final bm = context.bm;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 5),
            Text(label, style: TextStyle(fontSize: 11.5, color: bm.textMuted)),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: tabularMoneyStyle.copyWith(fontSize: 12.5, color: bm.textPrimary),
        ),
      ],
    );
  }
}

class _SetupStepPill extends StatelessWidget {
  final String step;
  final String label;
  final VoidCallback onTap;

  const _SetupStepPill({
    required this.step,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final bm = context.bm;
    final primary = Theme.of(context).colorScheme.primary;
    return InkWell(
      borderRadius: BorderRadius.circular(DesignTokens.radiusPill),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: bm.surfaceCard,
          borderRadius: BorderRadius.circular(DesignTokens.radiusPill),
          border: Border.all(color: bm.borderSubtle),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircleAvatar(
              radius: 9,
              backgroundColor: primary,
              child: Text(
                step,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: bm.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

(Color, Color) _billStatusStyle(String status) {
  switch (status.toLowerCase()) {
    case 'paid':
      return (DesignTokens.success, DesignTokens.successBg);
    case 'partial':
      return (DesignTokens.warning, DesignTokens.warningBg);
    case 'cancelled':
      return (DesignTokens.danger, DesignTokens.dangerBg);
    default:
      return (DesignTokens.info, DesignTokens.infoBg);
  }
}
