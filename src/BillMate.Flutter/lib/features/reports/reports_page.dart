import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/constants/design_tokens.dart';
import '../../core/localization/app_localizations.dart';
import '../../core/network/billmate_api.dart';
import '../../core/network/session_state.dart';
import '../../core/utils/indian_retail_helpers.dart';
import '../../shared/widgets/state_views.dart';

class ReportsPage extends ConsumerStatefulWidget {
  const ReportsPage({super.key});

  @override
  ConsumerState<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends ConsumerState<ReportsPage> {
  int _tabIndex = 0;
  bool _loading = true;
  String? _error;

  Map<String, dynamic> _dayBook = const {};
  Map<String, dynamic> _gstr1 = const {};
  Map<String, dynamic> _gstr3b = const {};
  List<dynamic> _expenses = const [];
  List<dynamic> _categorySales = const [];
  List<dynamic> _deadStock = const [];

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
      final from = DateTime(now.year, now.month, 1);

      switch (_tabIndex) {
        case 0:
          _dayBook = await api.getDayBook();
        case 1:
          _gstr1 = await api.getGstr1(from, now);
        case 2:
          _gstr3b = await api.getGstr3b(from, now);
        case 3:
          _expenses = await api.getExpenses();
        case 4:
          _categorySales = await api.getCategorySales(from, now);
        case 5:
          _deadStock = await api.getDeadStock(days: 60);
      }
      if (mounted) setState(() => _loading = false);
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'Could not load report.';
          _loading = false;
        });
      }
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
    ];

    return Column(
      children: [
        SizedBox(
          height: 58,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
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
                                  onPressed: () {
                                    final url = WhatsAppShareHelper.buildWhatsAppUrl(
                                      phone: '',
                                      message: 'GST Summary for ${session.businessName} is ready.',
                                    );
                                    launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
                                  },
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
      3 => _buildSimpleList(_expenses, 'No expenses recorded yet', 'description', 'amount'),
      4 => _buildSimpleList(_categorySales, 'No category sales yet', 'categoryName', 'totalSales'),
      _ => _buildSimpleList(_deadStock, 'No slow/dead stock items found', 'productName', 'currentStock'),
    };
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
          children: [
            _MiniMetric('Total Sales', formatInr(totalSales), DesignTokens.info),
            _MiniMetric('Cash Sales', formatInr(cashSales), DesignTokens.success),
            _MiniMetric('UPI Sales', formatInr(upiSales), DesignTokens.brandPrimaryDefault),
            _MiniMetric('Cash in Drawer', formatInr(netCash), DesignTokens.warning),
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
    return Container(
      width: 180,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: DesignTokens.surfaceCard,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: DesignTokens.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 12, color: DesignTokens.textSecondary)),
          const SizedBox(height: 6),
          Text(value, style: tabularMoneyStyle.copyWith(fontSize: 18, color: color)),
        ],
      ),
    );
  }
}
