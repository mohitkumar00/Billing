import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/constants/design_tokens.dart';
import '../../core/localization/app_localizations.dart';
import '../../core/network/billmate_api.dart';
import '../../core/network/models.dart';
import '../../core/network/session_state.dart';
import '../../core/offline/offline_sync_coordinator.dart';
import '../../core/utils/indian_retail_helpers.dart';
import '../../shared/widgets/state_views.dart';

class _DashboardData {
  final double todaysSales;
  final int todaysCount;
  final double udhaarTotal;
  final int lowStockCount;
  final List<InvoiceSummaryDto> recentBills;

  const _DashboardData({
    required this.todaysSales,
    required this.todaysCount,
    required this.udhaarTotal,
    required this.lowStockCount,
    required this.recentBills,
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

      final results = await Future.wait([
        api.queryInvoices(from: startOfDay, to: now, pageSize: 10),
        api.searchCustomers(limit: 50),
        api.getLowStockProducts(),
      ]);

      final bills = results[0] as List<InvoiceSummaryDto>;
      final customers = results[1] as List<CustomerDto>;
      final lowStock = results[2] as List<ProductDto>;

      final sales = bills
          .where((b) => b.status != 'Cancelled')
          .fold<double>(0, (sum, b) => sum + b.grandTotal);
      final udhaar = customers.fold<double>(
        0,
        (sum, c) => sum + (c.outstandingBalance > 0 ? c.outstandingBalance : 0),
      );

      if (mounted) {
        setState(() {
          _data = _DashboardData(
            todaysSales: sales,
            todaysCount: bills.length,
            udhaarTotal: udhaar,
            lowStockCount: lowStock.length,
            recentBills: bills,
          );
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Could not load shop summary.';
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

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(DesignTokens.spaceLG),
        children: [
          // Hero Action Strip
          Wrap(
            spacing: DesignTokens.spaceMD,
            runSpacing: DesignTokens.spaceMD,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                height: 52,
                child: ElevatedButton.icon(
                  onPressed: () => context.go('/pos'),
                  icon: const Icon(Icons.add_shopping_cart_rounded),
                  label: Text(l10n.tr('dash_new_bill')),
                ),
              ),
              OutlinedButton.icon(
                onPressed: () => context.go('/khata'),
                icon: const Icon(Icons.payments_outlined, color: DesignTokens.success),
                label: Text(l10n.tr('dash_receive_udhaar')),
              ),
              OutlinedButton.icon(
                onPressed: () => context.go('/inventory'),
                icon: const Icon(Icons.add_box_outlined, color: DesignTokens.info),
                label: Text(l10n.tr('dash_add_stock')),
              ),
            ],
          ),
          const SizedBox(height: DesignTokens.spaceLG),

          // Dismissible 3-Step New Shop Onboarding Checklist
          if (_showOnboarding)
            Padding(
              padding: const EdgeInsets.only(bottom: DesignTokens.spaceLG),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(DesignTokens.spaceLG),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.rocket_launch_rounded, color: DesignTokens.brandAccentDefault, size: 20),
                          const SizedBox(width: 8),
                          const Expanded(
                            child: Text(
                              'Quick Shop Setup (3 Steps)',
                              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Dismiss',
                            icon: const Icon(Icons.close_rounded, size: 18),
                            onPressed: () => setState(() => _showOnboarding = false),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 12,
                        runSpacing: 8,
                        children: [
                          ActionChip(
                            avatar: const Icon(Icons.settings_outlined, size: 16),
                            label: const Text('1. Set Thermal Printer & Backup'),
                            onPressed: () => context.go('/backup'),
                          ),
                          ActionChip(
                            avatar: const Icon(Icons.inventory_2_outlined, size: 16),
                            label: const Text('2. Add Items / Import Excel'),
                            onPressed: () => context.go('/inventory'),
                          ),
                          ActionChip(
                            avatar: const Icon(Icons.point_of_sale_rounded, size: 16),
                            label: const Text('3. Make Your First Bill'),
                            onPressed: () => context.go('/pos'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),

          if (_loading)
            const SkeletonListView(itemCount: 4)
          else if (_error != null)
            ErrorStateView(
              message: _error!,
              offlineAvailable: ref.read(offlineStoreProvider).isSupported,
              onRetry: _load,
            )
          else if (_data != null) ...[
            // 4 Color-Coded KPI Cards
            LayoutBuilder(
              builder: (context, c) {
                final cols = c.maxWidth >= 900 ? 4 : 2;
                return GridView.count(
                  crossAxisCount: cols,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: DesignTokens.spaceMD,
                  crossAxisSpacing: DesignTokens.spaceMD,
                  childAspectRatio: cols == 4 ? 1.85 : 1.55,
                  children: [
                    _KpiCard(
                      title: l10n.tr('dash_todays_sales'),
                      value: formatInr(_data!.todaysSales),
                      subtitle: '${_data!.todaysCount} bills today',
                      accentColor: DesignTokens.success,
                      icon: Icons.currency_rupee_rounded,
                      onTap: () => context.go('/invoices'),
                    ),
                    _KpiCard(
                      title: l10n.tr('dash_udhaar_collect'),
                      value: formatInr(_data!.udhaarTotal),
                      subtitle: 'Tap to open Khata',
                      accentColor: DesignTokens.danger,
                      icon: Icons.menu_book_rounded,
                      onTap: () => context.go('/khata'),
                    ),
                    _KpiCard(
                      title: l10n.tr('dash_low_stock'),
                      value: '${_data!.lowStockCount}',
                      subtitle: 'Items need restock',
                      accentColor: DesignTokens.warning,
                      icon: Icons.warning_amber_rounded,
                      onTap: () => context.go('/inventory'),
                    ),
                    _KpiCard(
                      title: l10n.tr('dash_sync_backup'),
                      value: sync.pendingCount == 0 ? 'All Synced' : '${sync.pendingCount} Pending',
                      subtitle: 'Backup & printer setup',
                      accentColor: DesignTokens.info,
                      icon: Icons.cloud_done_rounded,
                      onTap: () => context.go('/backup'),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: DesignTokens.spaceXL),

            Text(
              l10n.tr('dash_recent_bills'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: DesignTokens.spaceMD),
            if (_data!.recentBills.isEmpty)
              EmptyStateView(
                icon: Icons.receipt_long_rounded,
                title: l10n.tr('dash_empty_bills'),
                subtitle: 'Tap below to create a fast cash, UPI, or udhaar bill.',
                actionLabel: l10n.tr('dash_new_bill'),
                onAction: () => context.go('/pos'),
              )
            else
              Card(
                child: ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: _data!.recentBills.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (ctx, i) {
                    final bill = _data!.recentBills[i];
                    return ListTile(
                      minTileHeight: 60,
                      leading: CircleAvatar(
                        backgroundColor: DesignTokens.brandPrimarySoft,
                        child: Icon(
                          Icons.receipt_rounded,
                          color: Theme.of(context).colorScheme.primary,
                          size: 20,
                        ),
                      ),
                      title: Text(
                        '${bill.invoiceNumber} • ${bill.customerName ?? 'Walk-in Customer'}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        '${bill.paymentMode ?? 'Cash'} • ${bill.status}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(formatInr(bill.grandTotal), style: tabularMoneyStyle),
                          const SizedBox(width: 8),
                          IconButton(
                            tooltip: 'Send on WhatsApp',
                            icon: const Icon(Icons.chat_rounded, color: DesignTokens.whatsApp),
                            onPressed: () {
                              final msg = WhatsAppShareHelper.buildInvoiceMessage(
                                businessName: session.businessName,
                                invoiceNumber: bill.invoiceNumber,
                                grandTotal: bill.grandTotal,
                                balanceDue: bill.balanceDue,
                                upiVpa: session.upiVpa,
                              );
                              final url = WhatsAppShareHelper.buildWhatsAppUrl(
                                phone: bill.customerPhone ?? '',
                                message: msg,
                              );
                              launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
                            },
                          ),
                          IconButton(
                            tooltip: 'View PDF',
                            icon: const Icon(Icons.picture_as_pdf_outlined),
                            onPressed: () => context.go('/pdf/${bill.id}?number=${bill.invoiceNumber}'),
                          ),
                        ],
                      ),
                      onTap: () => context.go('/invoices'),
                    );
                  },
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _KpiCard extends StatelessWidget {
  final String title;
  final String value;
  final String subtitle;
  final Color accentColor;
  final IconData icon;
  final VoidCallback onTap;

  const _KpiCard({
    required this.title,
    required this.value,
    required this.subtitle,
    required this.accentColor,
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(DesignTokens.radiusCard),
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            border: Border(left: BorderSide(color: accentColor, width: 4)),
            borderRadius: BorderRadius.circular(DesignTokens.radiusCard),
          ),
          padding: const EdgeInsets.all(DesignTokens.spaceLG),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: DesignTokens.textSecondary,
                      ),
                    ),
                  ),
                  Icon(icon, size: 18, color: accentColor),
                ],
              ),
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: tabularMoneyStyle.copyWith(fontSize: 20),
              ),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11, color: DesignTokens.textMuted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
