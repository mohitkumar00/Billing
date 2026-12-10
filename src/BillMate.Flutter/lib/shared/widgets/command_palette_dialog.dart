import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../core/constants/design_tokens.dart';

class CommandPaletteItem {
  final String title;
  final String subtitle;
  final IconData icon;
  final String route;

  const CommandPaletteItem({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.route,
  });
}

Future<void> showCommandPalette(BuildContext context) async {
  await showDialog<void>(
    context: context,
    builder: (ctx) => const _CommandPaletteDialog(),
  );
}

class _CommandPaletteDialog extends StatefulWidget {
  const _CommandPaletteDialog();

  @override
  State<_CommandPaletteDialog> createState() => _CommandPaletteDialogState();
}

class _CommandPaletteDialogState extends State<_CommandPaletteDialog> {
  String _query = '';

  static const _actions = [
    CommandPaletteItem(
      title: 'New Bill (POS)',
      subtitle: 'Shortcut: F2 · Start billing or scan items',
      icon: Icons.point_of_sale_rounded,
      route: '/pos',
    ),
    CommandPaletteItem(
      title: 'Home Dashboard',
      subtitle: "Today's sales, udhaar & low stock overview",
      icon: Icons.home_rounded,
      route: '/dashboard',
    ),
    CommandPaletteItem(
      title: 'Khata & Udhaar Ledger',
      subtitle: 'Collect customer dues or pay vendors',
      icon: Icons.menu_book_rounded,
      route: '/khata',
    ),
    CommandPaletteItem(
      title: 'All Bills & Quotations',
      subtitle: 'View, share on WhatsApp, or print past bills',
      icon: Icons.receipt_long_rounded,
      route: '/invoices',
    ),
    CommandPaletteItem(
      title: 'Stock & Inventory',
      subtitle: 'Add item, adjust stock, or import Excel/CSV',
      icon: Icons.inventory_2_rounded,
      route: '/inventory',
    ),
    CommandPaletteItem(
      title: 'Purchases & Bill Auto-Scan',
      subtitle: 'Create PO, upload vendor bill PDF/photo',
      icon: Icons.shopping_bag_rounded,
      route: '/purchases',
    ),
    CommandPaletteItem(
      title: 'Reports & GST (GSTR-1 / 3B)',
      subtitle: 'Daily cash book, GST summaries & dead stock',
      icon: Icons.bar_chart_rounded,
      route: '/reports',
    ),
    CommandPaletteItem(
      title: 'Shop Settings & Thermal Printer',
      subtitle: 'Server QR code, thermal test print & offline sync',
      icon: Icons.settings_rounded,
      route: '/backup',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final filtered = _actions
        .where(
          (a) =>
              q.isEmpty ||
              a.title.toLowerCase().contains(q) ||
              a.subtitle.toLowerCase().contains(q),
        )
        .toList();

    return Dialog(
      backgroundColor: DesignTokens.surfaceElevated,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(DesignTokens.radiusCard),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520, maxHeight: 460),
        child: Padding(
          padding: const EdgeInsets.all(DesignTokens.spaceLG),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                autofocus: true,
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search_rounded),
                  hintText: 'Jump to screen or action... (Ctrl+K)',
                ),
                onChanged: (v) => setState(() => _query = v),
              ),
              const SizedBox(height: DesignTokens.spaceMD),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: filtered.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (ctx, idx) {
                    final item = filtered[idx];
                    return ListTile(
                      minTileHeight: DesignTokens.minTouchTarget,
                      leading: Icon(item.icon, color: Theme.of(context).colorScheme.primary),
                      title: Text(item.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text(item.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
                      onTap: () {
                        Navigator.of(ctx).pop();
                        context.go(item.route);
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
