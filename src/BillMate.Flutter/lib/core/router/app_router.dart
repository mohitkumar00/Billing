import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../features/auth/pin_login_page.dart';
import '../../features/auth/shop_login_page.dart';
import '../../features/backup/backup_page.dart';
import '../../features/dashboard/dashboard_page.dart';
import '../../features/inventory/inventory_page.dart';
import '../../features/invoices/invoices_page.dart';
import '../../features/invoices/pdf_viewer_page.dart';
import '../../features/khata/khata_page.dart';
import '../../features/pos/pos_page.dart';
import '../../features/purchases/purchases_page.dart';
import '../../features/reports/reports_page.dart';
import '../../shared/widgets/responsive_shell.dart';
import '../network/session_state.dart';

final routerProvider = Provider<GoRouter>((ref) {
  final refreshNotifier = ValueNotifier<int>(0);
  ref.listen<SessionState>(sessionProvider, (_, __) {
    refreshNotifier.value++;
  });
  ref.onDispose(refreshNotifier.dispose);

  return GoRouter(
    initialLocation: '/dashboard',
    refreshListenable: refreshNotifier,
    redirect: (context, state) {
      final session = ref.read(sessionProvider);
      if (!session.initialized) return null;
      final loc = state.matchedLocation;
      if (session.subscriptionLocked) return '/login';
      if (!session.isAuthenticated) {
        return loc == '/login' ? null : '/login';
      }
      if (!session.pinUnlocked) {
        return loc == '/pin' ? null : '/pin';
      }
      if (loc == '/login' || loc == '/pin') {
        return session.isCashierOnly ? '/pos' : '/dashboard';
      }
      if (session.isCashierOnly &&
          (loc == '/dashboard' ||
              loc == '/purchases' ||
              loc == '/reports' ||
              loc == '/backup')) {
        return '/pos';
      }
      return null;
    },
    routes: [
      GoRoute(path: '/login', builder: (_, __) => const ShopLoginPage()),
      GoRoute(path: '/pin', builder: (_, __) => const PinLoginPage()),
      GoRoute(
        path: '/pdf/:id',
        builder: (_, state) => PdfViewerPage(
          invoiceId: state.pathParameters['id'] ?? '',
          invoiceNumber: state.uri.queryParameters['number'] ?? '',
        ),
      ),
      StatefulShellRoute(
        builder: (_, state, navigationShell) => ResponsiveShell(
          currentLocation: state.matchedLocation,
          child: navigationShell,
        ),
        navigatorContainerBuilder: (context, navigationShell, children) =>
            _SmoothTabContainer(
          currentIndex: navigationShell.currentIndex,
          children: children,
        ),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/dashboard',
                builder: (_, __) => const DashboardPage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/pos',
                builder: (_, __) => const PosPage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/invoices',
                builder: (_, __) => const InvoicesPage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/khata',
                builder: (_, __) => const KhataPage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/inventory',
                builder: (_, __) => const InventoryPage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/purchases',
                builder: (_, __) => const PurchasesPage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/reports',
                builder: (_, state) => ReportsPage(
                  initialTab:
                      int.tryParse(state.uri.queryParameters['tab'] ?? '0') ?? 0,
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/backup',
                builder: (_, __) => const BackupPage(),
              ),
            ],
          ),
        ],
      ),
    ],
  );
});

/// Keeps visited tabs alive while cross-fading & subtly sliding between them.
class _SmoothTabContainer extends StatelessWidget {
  final int currentIndex;
  final List<Widget> children;

  const _SmoothTabContainer({
    required this.currentIndex,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        for (int i = 0; i < children.length; i++)
          _TabBranchLayer(
            active: i == currentIndex,
            child: children[i],
          ),
      ],
    );
  }
}

class _TabBranchLayer extends StatelessWidget {
  final bool active;
  final Widget child;

  const _TabBranchLayer({
    required this.active,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      ignoring: !active,
      child: TickerMode(
        enabled: active,
        child: AnimatedOpacity(
          opacity: active ? 1.0 : 0.0,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          child: AnimatedSlide(
            offset: active ? Offset.zero : const Offset(0, 0.012),
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            child: child,
          ),
        ),
      ),
    );
  }
}
