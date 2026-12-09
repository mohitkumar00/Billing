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
  final session = ref.watch(sessionProvider);

  return GoRouter(
    initialLocation: '/dashboard',
    redirect: (context, state) {
      if (!session.initialized) return null;
      final loc = state.matchedLocation;
      if (session.subscriptionLocked) return '/login';
      if (!session.isAuthenticated) {
        return loc == '/login' ? null : '/login';
      }
      if (!session.pinUnlocked) {
        return loc == '/pin' ? null : '/pin';
      }
      if (loc == '/login' || loc == '/pin') return '/dashboard';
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
      ShellRoute(
        builder: (context, state, child) => ResponsiveShell(
          currentLocation: state.matchedLocation,
          child: child,
        ),
        routes: [
          GoRoute(path: '/dashboard', builder: (_, __) => const DashboardPage()),
          GoRoute(path: '/pos', builder: (_, __) => const PosPage()),
          GoRoute(path: '/invoices', builder: (_, __) => const InvoicesPage()),
          GoRoute(path: '/khata', builder: (_, __) => const KhataPage()),
          GoRoute(path: '/inventory', builder: (_, __) => const InventoryPage()),
          GoRoute(path: '/purchases', builder: (_, __) => const PurchasesPage()),
          GoRoute(path: '/reports', builder: (_, __) => const ReportsPage()),
          GoRoute(path: '/backup', builder: (_, __) => const BackupPage()),
        ],
      ),
    ],
  );
});
