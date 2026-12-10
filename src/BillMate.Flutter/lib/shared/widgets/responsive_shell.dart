import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/constants/design_tokens.dart';
import '../../core/localization/app_localizations.dart';
import '../../core/network/session_state.dart';
import '../../core/offline/offline_sync_coordinator.dart';
import '../theme/app_theme.dart';
import 'barcode_wedge_listener.dart';
import 'command_palette_dialog.dart';
import 'state_views.dart';

class _NavItem {
  final String route;
  final String labelKey;
  final IconData icon;
  final IconData activeIcon;

  const _NavItem({
    required this.route,
    required this.labelKey,
    required this.icon,
    required this.activeIcon,
  });
}

class ResponsiveShell extends ConsumerWidget {
  final Widget child;
  final String currentLocation;

  const ResponsiveShell({
    super.key,
    required this.child,
    required this.currentLocation,
  });

  static const _primaryDesktopNav = [
    _NavItem(
      route: '/dashboard',
      labelKey: 'nav_home',
      icon: Icons.home_outlined,
      activeIcon: Icons.home_rounded,
    ),
    _NavItem(
      route: '/pos',
      labelKey: 'nav_pos',
      icon: Icons.point_of_sale_outlined,
      activeIcon: Icons.point_of_sale_rounded,
    ),
    _NavItem(
      route: '/invoices',
      labelKey: 'nav_invoices',
      icon: Icons.receipt_long_outlined,
      activeIcon: Icons.receipt_long_rounded,
    ),
    _NavItem(
      route: '/khata',
      labelKey: 'nav_khata',
      icon: Icons.menu_book_outlined,
      activeIcon: Icons.menu_book_rounded,
    ),
    _NavItem(
      route: '/inventory',
      labelKey: 'nav_stock',
      icon: Icons.inventory_2_outlined,
      activeIcon: Icons.inventory_2_rounded,
    ),
    _NavItem(
      route: '/purchases',
      labelKey: 'nav_purchases',
      icon: Icons.shopping_bag_outlined,
      activeIcon: Icons.shopping_bag_rounded,
    ),
    _NavItem(
      route: '/reports',
      labelKey: 'nav_reports',
      icon: Icons.bar_chart_outlined,
      activeIcon: Icons.bar_chart_rounded,
    ),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locale = ref.watch(localeProvider);
    final l10n = AppLocalizations(locale);
    final session = ref.watch(sessionProvider);
    final sync = ref.watch(syncStatusProvider);
    final desktopNav = session.isCashierOnly
        ? _primaryDesktopNav
            .where((i) => i.route != '/reports' && i.route != '/purchases')
            .toList()
        : _primaryDesktopNav;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bm = context.bm;
    final visibleNav = session.isCashierOnly
        ? _primaryDesktopNav
            .where((i) => const {'/pos', '/invoices', '/khata', '/inventory'}.contains(i.route))
            .toList()
        : _primaryDesktopNav;

    void toggleTheme() {
      ref.read(themeModeProvider.notifier).state =
          isDark ? ThemeMode.light : ThemeMode.dark;
    }

    return BarcodeWedgeListener(
      onCommandPalette: () => showCommandPalette(context),
      onNewBill: () => context.go('/pos'),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final isDesktop = width >= DesignTokens.breakpointTablet;
          final isTablet = width >= DesignTokens.breakpointMobile && !isDesktop;

          if (width < DesignTokens.breakpointMobile) {
            return _MobileScaffold(
              l10n: l10n,
              session: session,
              sync: sync,
              currentLocation: currentLocation,
              isDark: isDark,
              onToggleTheme: toggleTheme,
              onToggleLanguage: () => ref.read(localeProvider.notifier).toggle(),
              onSyncTap: () => ref.read(syncStatusProvider.notifier).flushPending(),
              onSwitchCashier: () {
                ref.read(sessionProvider.notifier).lockPin();
                context.go('/pin');
              },
              child: child,
            );
          }

          return Scaffold(
            backgroundColor: bm.surfaceBase,
            body: Row(
              children: [
                if (isDesktop)
                  _DesktopSidebar(
                    l10n: l10n,
                    session: session,
                    currentLocation: currentLocation,
                    items: visibleNav,
                    onSwitchCashier: () {
                      ref.read(sessionProvider.notifier).lockPin();
                      context.go('/pin');
                    },
                  )
                else if (isTablet)
                  _TabletRail(
                    l10n: l10n,
                    showSettings: session.isManagerOrOwner,
                    currentLocation: currentLocation,
                    items: visibleNav,
                  ),
                Expanded(
                  child: Column(
                    children: [
                      _TopUtilityBar(
                        l10n: l10n,
                        session: session,
                        sync: sync,
                        showSearchPill: true,
                        isDark: isDark,
                        onToggleTheme: toggleTheme,
                        onToggleLanguage: () =>
                            ref.read(localeProvider.notifier).toggle(),
                        onSyncTap: () =>
                            ref.read(syncStatusProvider.notifier).flushPending(),
                        onSwitchCashier: () {
                          ref.read(sessionProvider.notifier).lockPin();
                          context.go('/pin');
                        },
                      ),
                      Expanded(child: child),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _DesktopSidebar extends StatelessWidget {
  final AppLocalizations l10n;
  final SessionState session;
  final String currentLocation;
  final List<_NavItem> items;
  final VoidCallback onSwitchCashier;

  const _DesktopSidebar({
    required this.l10n,
    required this.session,
    required this.currentLocation,
    required this.items,
    required this.onSwitchCashier,
  });

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final bm = context.bm;
    return Container(
      width: 228,
      decoration: BoxDecoration(
        color: bm.surfaceSidebar,
        border: Border(right: BorderSide(color: bm.borderSubtle)),
      ),
      child: Column(
        children: [
          Container(
            height: 60,
            padding: const EdgeInsets.symmetric(horizontal: DesignTokens.spaceLG),
            alignment: Alignment.centerLeft,
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [primary, primary.withValues(alpha: 0.8)],
                    ),
                    borderRadius: BorderRadius.circular(10),
                    boxShadow: [
                      BoxShadow(
                        color: primary.withValues(alpha: 0.25),
                        blurRadius: 8,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: const Icon(Icons.storefront_rounded, color: Colors.white, size: 19),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    session.businessName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                      letterSpacing: -0.2,
                      color: bm.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: bm.borderSubtle),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(DesignTokens.spaceSM),
              children: [
                for (final item in items)
                  _SidebarTile(
                    icon: currentLocation.startsWith(item.route)
                        ? item.activeIcon
                        : item.icon,
                    label: l10n.tr(item.labelKey),
                    selected: currentLocation.startsWith(item.route),
                    onTap: () => context.go(item.route),
                  ),
              ],
            ),
          ),
          Divider(height: 1, color: bm.borderSubtle),
          Padding(
            padding: const EdgeInsets.all(DesignTokens.spaceSM),
            child: Column(
              children: [
                if (session.isManagerOrOwner)
                  _SidebarTile(
                    icon: Icons.settings_outlined,
                    label: l10n.tr('nav_backup'),
                    selected: currentLocation.startsWith('/backup'),
                    onTap: () => context.go('/backup'),
                  ),
                _SidebarTile(
                  icon: Icons.swap_horiz_rounded,
                  label: l10n.tr('nav_switch_cashier'),
                  selected: false,
                  onTap: onSwitchCashier,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SidebarTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _SidebarTile({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final bm = context.bm;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Material(
        color: selected ? bm.primarySoft : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            child: Row(
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  width: 3,
                  height: selected ? 18 : 0,
                  margin: const EdgeInsets.only(right: 9),
                  decoration: BoxDecoration(
                    color: selected ? primary : Colors.transparent,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                Icon(
                  icon,
                  size: 19,
                  color: selected ? primary : bm.textSecondary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      color: selected ? primary : bm.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TabletRail extends StatelessWidget {
  final AppLocalizations l10n;
  final bool showSettings;
  final String currentLocation;
  final List<_NavItem> items;

  const _TabletRail({
    required this.l10n,
    required this.showSettings,
    required this.currentLocation,
    required this.items,
  });

  @override
  Widget build(BuildContext context) {
    final idx = items.indexWhere((i) => currentLocation.startsWith(i.route));
    final bm = context.bm;
    final primary = Theme.of(context).colorScheme.primary;
    return NavigationRail(
      backgroundColor: bm.surfaceSidebar,
      indicatorColor: bm.primarySoft,
      selectedIconTheme: IconThemeData(color: primary),
      unselectedIconTheme: IconThemeData(color: bm.textSecondary),
      selectedLabelTextStyle: TextStyle(color: primary, fontWeight: FontWeight.w600, fontSize: 12),
      unselectedLabelTextStyle: TextStyle(color: bm.textSecondary, fontSize: 12),
      selectedIndex: idx < 0 ? 0 : idx,
      labelType: NavigationRailLabelType.all,
      onDestinationSelected: (i) => context.go(items[i].route),
      destinations: [
        for (final item in items)
          NavigationRailDestination(
            icon: Icon(item.icon),
            selectedIcon: Icon(item.activeIcon),
            label: Text(l10n.tr(item.labelKey), maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
      ],
      trailing: showSettings
          ? Expanded(
              child: Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: IconButton(
                    tooltip: l10n.tr('nav_backup'),
                    icon: const Icon(Icons.settings_outlined),
                    onPressed: () => context.go('/backup'),
                  ),
                ),
              ),
            )
          : null,
    );
  }
}

class _TopUtilityBar extends StatelessWidget {
  final AppLocalizations l10n;
  final SessionState session;
  final SyncStatusState sync;
  final bool showSearchPill;
  final bool isDark;
  final VoidCallback onToggleTheme;
  final VoidCallback onToggleLanguage;
  final VoidCallback onSyncTap;
  final VoidCallback onSwitchCashier;

  const _TopUtilityBar({
    required this.l10n,
    required this.session,
    required this.sync,
    required this.showSearchPill,
    required this.isDark,
    required this.onToggleTheme,
    required this.onToggleLanguage,
    required this.onSyncTap,
    required this.onSwitchCashier,
  });

  @override
  Widget build(BuildContext context) {
    final bm = context.bm;
    final syncInfo = switch (sync.health) {
      SyncHealth.synced => (
          l10n.tr('sync_synced'),
          DesignTokens.success,
          DesignTokens.successBg,
          Icons.check_circle_rounded,
        ),
      SyncHealth.offlinePending => (
          '${l10n.tr('sync_offline')} (${sync.pendingCount})',
          DesignTokens.warning,
          DesignTokens.warningBg,
          Icons.cloud_upload_rounded,
        ),
      SyncHealth.disconnected => (
          l10n.tr('sync_disconnected'),
          DesignTokens.danger,
          DesignTokens.dangerBg,
          Icons.cloud_off_rounded,
        ),
    };

    return Container(
      height: 60,
      padding: const EdgeInsets.symmetric(horizontal: DesignTokens.spaceLG),
      decoration: BoxDecoration(
        color: bm.surfaceCard,
        border: Border(bottom: BorderSide(color: bm.borderSubtle)),
      ),
      child: Row(
        children: [
          if (showSearchPill)
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: InkWell(
                  borderRadius: BorderRadius.circular(DesignTokens.radiusPill),
                  onTap: () => showCommandPalette(context),
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 360, minHeight: 40),
                    padding: const EdgeInsets.only(left: 14, right: 8),
                    decoration: BoxDecoration(
                      color: bm.surfaceMuted,
                      borderRadius: BorderRadius.circular(DesignTokens.radiusPill),
                      border: Border.all(color: bm.borderSubtle),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.search_rounded, size: 18, color: bm.textMuted),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Jump to screen or action...',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 13, color: bm.textMuted),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: bm.surfaceCard,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: bm.borderSubtle),
                          ),
                          child: Text(
                            'Ctrl+K',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: bm.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            )
          else
            Expanded(
              child: Text(
                session.businessName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 16,
                  color: bm.textPrimary,
                ),
              ),
            ),
          const SizedBox(width: 8),
          Tooltip(
            message: isDark ? 'Switch to Light Mode' : 'Switch to Dark Mode',
            child: InkWell(
              borderRadius: BorderRadius.circular(DesignTokens.radiusPill),
              onTap: onToggleTheme,
              child: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: bm.surfaceMuted,
                  shape: BoxShape.circle,
                  border: Border.all(color: bm.borderSubtle),
                ),
                child: Icon(
                  isDark ? Icons.light_mode_rounded : Icons.dark_mode_outlined,
                  size: 18,
                  color: bm.textPrimary,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          InkWell(
            borderRadius: BorderRadius.circular(DesignTokens.radiusPill),
            onTap: onToggleLanguage,
            child: Container(
              constraints: const BoxConstraints(minHeight: 40),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: bm.surfaceMuted,
                borderRadius: BorderRadius.circular(DesignTokens.radiusPill),
                border: Border.all(color: bm.borderSubtle),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.translate_rounded, size: 16, color: bm.textPrimary),
                  const SizedBox(width: 6),
                  Text(
                    l10n.isHindi ? 'हिं | EN' : 'EN | हिं',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 12,
                      color: bm.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          InkWell(
            borderRadius: BorderRadius.circular(DesignTokens.radiusPill),
            onTap: onSyncTap,
            child: StatusPill(
              label: syncInfo.$1,
              color: syncInfo.$2,
              backgroundColor: syncInfo.$3,
              icon: syncInfo.$4,
            ),
          ),
          if (showSearchPill) ...[
            const SizedBox(width: 8),
            InkWell(
              borderRadius: BorderRadius.circular(DesignTokens.radiusPill),
              onTap: onSwitchCashier,
              child: StatusPill(
                label: '${session.fullName ?? 'Cashier'} • ${session.role ?? 'Staff'}',
                color: bm.textPrimary,
                backgroundColor: bm.surfaceMuted,
                icon: Icons.person_outline_rounded,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _MobileScaffold extends StatelessWidget {
  final Widget child;
  final AppLocalizations l10n;
  final SessionState session;
  final SyncStatusState sync;
  final String currentLocation;
  final bool isDark;
  final VoidCallback onToggleTheme;
  final VoidCallback onToggleLanguage;
  final VoidCallback onSyncTap;
  final VoidCallback onSwitchCashier;

  const _MobileScaffold({
    required this.child,
    required this.l10n,
    required this.session,
    required this.sync,
    required this.currentLocation,
    required this.isDark,
    required this.onToggleTheme,
    required this.onToggleLanguage,
    required this.onSyncTap,
    required this.onSwitchCashier,
  });

  static const _mobileTabs = ['/dashboard', '/pos', '/khata', '/inventory'];
  static const _cashierMobileTabs = ['/pos', '/invoices', '/khata', '/inventory'];

  @override
  Widget build(BuildContext context) {
    final tabs = session.isCashierOnly ? _cashierMobileTabs : _mobileTabs;
    final idx = tabs.indexWhere((r) => currentLocation.startsWith(r));
    final bm = context.bm;
    return Scaffold(
      backgroundColor: bm.surfaceBase,
      body: SafeArea(
        child: Column(
          children: [
            _TopUtilityBar(
              l10n: l10n,
              session: session,
              sync: sync,
              showSearchPill: false,
              isDark: isDark,
              onToggleTheme: onToggleTheme,
              onToggleLanguage: onToggleLanguage,
              onSyncTap: onSyncTap,
              onSwitchCashier: onSwitchCashier,
            ),
            Expanded(child: child),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        height: 68,
        backgroundColor: bm.surfaceCard,
        indicatorColor: bm.primarySoft,
        selectedIndex: idx < 0 ? 4 : idx,
        onDestinationSelected: (i) {
          if (i < 4) {
            context.go(tabs[i]);
          } else {
            _showMoreSheet(context);
          }
        },
        destinations: [
          if (session.isCashierOnly) ...[
            NavigationDestination(
              icon: const Icon(Icons.point_of_sale_outlined),
              selectedIcon: const Icon(Icons.point_of_sale_rounded),
              label: l10n.tr('nav_pos'),
            ),
            NavigationDestination(
              icon: const Icon(Icons.receipt_long_outlined),
              selectedIcon: const Icon(Icons.receipt_long_rounded),
              label: l10n.tr('nav_invoices'),
            ),
          ] else ...[
            NavigationDestination(
              icon: const Icon(Icons.home_outlined),
              selectedIcon: const Icon(Icons.home_rounded),
              label: l10n.tr('nav_home'),
            ),
            NavigationDestination(
              icon: const Icon(Icons.point_of_sale_outlined),
              selectedIcon: const Icon(Icons.point_of_sale_rounded),
              label: l10n.tr('nav_pos'),
            ),
          ],
          NavigationDestination(
            icon: const Icon(Icons.menu_book_outlined),
            selectedIcon: const Icon(Icons.menu_book_rounded),
            label: l10n.tr('nav_khata'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.inventory_2_outlined),
            selectedIcon: const Icon(Icons.inventory_2_rounded),
            label: l10n.tr('nav_stock'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.grid_view_rounded),
            label: l10n.tr('nav_more'),
          ),
        ],
      ),
    );
  }

  void _showMoreSheet(BuildContext context) {
    final bm = context.bm;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: bm.surfaceCard,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(DesignTokens.spaceLG),
          child: Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              if (session.isManagerOrOwner) ...[
                _MoreTile(
                  icon: Icons.receipt_long_rounded,
                  label: l10n.tr('nav_invoices'),
                  onTap: () {
                    Navigator.pop(ctx);
                    context.go('/invoices');
                  },
                ),
                _MoreTile(
                  icon: Icons.shopping_bag_rounded,
                  label: l10n.tr('nav_purchases'),
                  onTap: () {
                    Navigator.pop(ctx);
                    context.go('/purchases');
                  },
                ),
                _MoreTile(
                  icon: Icons.bar_chart_rounded,
                  label: l10n.tr('nav_reports'),
                  onTap: () {
                    Navigator.pop(ctx);
                    context.go('/reports');
                  },
                ),
                _MoreTile(
                  icon: Icons.settings_rounded,
                  label: l10n.tr('nav_backup'),
                  onTap: () {
                    Navigator.pop(ctx);
                    context.go('/backup');
                  },
                ),
              ],
              _MoreTile(
                icon: Icons.swap_horiz_rounded,
                label: l10n.tr('nav_switch_cashier'),
                onTap: () {
                  Navigator.pop(ctx);
                  onSwitchCashier();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MoreTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _MoreTile({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final bm = context.bm;
    return SizedBox(
      width: 156,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: bm.surfaceMuted,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: bm.borderSubtle),
          ),
          child: Row(
            children: [
              Icon(icon, color: Theme.of(context).colorScheme.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
