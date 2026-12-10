import 'package:billmate_pos/core/config/white_label_config.dart';
import 'package:billmate_pos/core/localization/app_localizations.dart';
import 'package:billmate_pos/core/network/session_state.dart';
import 'package:billmate_pos/features/auth/pin_login_page.dart';
import 'package:billmate_pos/shared/theme/app_theme.dart';
import 'package:billmate_pos/shared/widgets/responsive_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  test('AppLocalizations toggles EN <-> HI cleanly', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    expect(AppLocalizations(container.read(localeProvider)).tr('nav_pos'), 'New Bill');
    container.read(localeProvider.notifier).toggle();
    expect(AppLocalizations(container.read(localeProvider)).tr('nav_pos'), 'नया बिल');
  });

  testWidgets('ResponsiveShell adapts between desktop sidebar and mobile bottom nav', (tester) async {
    Widget buildTestApp(Size size) {
      return ProviderScope(
        child: MediaQuery(
          data: MediaQueryData(size: size),
          child: MaterialApp(
            theme: buildBillMateTheme(const WhiteLabelConfig()),
            home: const ResponsiveShell(
              currentLocation: '/dashboard',
              child: SizedBox.shrink(),
            ),
          ),
        ),
      );
    }

    await tester.binding.setSurfaceSize(const Size(1280, 800));
    await tester.pumpWidget(buildTestApp(const Size(1280, 800)));
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.text('Reports & GST'), findsOneWidget);

    await tester.binding.setSurfaceSize(const Size(390, 844));
    await tester.pumpWidget(buildTestApp(const Size(390, 844)));
    expect(find.byType(NavigationBar), findsOneWidget);
  });

  testWidgets('Desktop sidebar menu items are clickable and navigate', (tester) async {
    final router = GoRouter(
      initialLocation: '/dashboard',
      routes: [
        ShellRoute(
          builder: (_, state, child) => ResponsiveShell(
            currentLocation: state.matchedLocation,
            child: child,
          ),
          routes: [
            GoRoute(path: '/dashboard', builder: (_, __) => const Text('DASH_VIEW')),
            GoRoute(path: '/pos', builder: (_, __) => const Text('POS_VIEW')),
            GoRoute(path: '/reports', builder: (_, __) => const Text('REPORTS_VIEW')),
          ],
        ),
      ],
    );

    await tester.binding.setSurfaceSize(const Size(1280, 800));
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp.router(
          theme: buildBillMateTheme(const WhiteLabelConfig()),
          darkTheme: buildBillMateDarkTheme(const WhiteLabelConfig()),
          themeMode: ThemeMode.dark,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('DASH_VIEW'), findsOneWidget);

    await tester.tap(find.text('New Bill'));
    await tester.pumpAndSettle();
    expect(find.text('POS_VIEW'), findsOneWidget);

    await tester.tap(find.text('Reports & GST'));
    await tester.pumpAndSettle();
    expect(find.text('REPORTS_VIEW'), findsOneWidget);
  });

  testWidgets('Cashier RBAC hides Reports, Purchases, Settings, and Home from sidebar', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionProvider.overrideWith(() => _FakeCashierSessionNotifier()),
        ],
        child: MaterialApp(
          theme: buildBillMateTheme(const WhiteLabelConfig()),
          home: const ResponsiveShell(
            currentLocation: '/pos',
            child: SizedBox.shrink(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('New Bill'), findsOneWidget);
    expect(find.text('Bills'), findsOneWidget);
    expect(find.text('Khata'), findsOneWidget);
    expect(find.text('Stock'), findsOneWidget);
    expect(find.text('Switch Cashier'), findsOneWidget);

    expect(find.text('Home'), findsNothing);
    expect(find.text('Reports & GST'), findsNothing);
    expect(find.text('Purchases'), findsNothing);
    expect(find.text('Settings & Printer'), findsNothing);
  });

  testWidgets('PinLoginPage renders numeric PIN TextField', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: buildBillMateTheme(const WhiteLabelConfig()),
          home: const PinLoginPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final pinField = find.byType(TextField);
    expect(pinField, findsOneWidget);
    await tester.enterText(pinField, '1234');
    expect(find.text('Unlock Terminal'), findsOneWidget);
  });
}

class _FakeCashierSessionNotifier extends SessionNotifier {
  @override
  SessionState build() => const SessionState(
        accessToken: 'tok',
        role: 'CASHIER',
        pinUnlocked: true,
        initialized: true,
      );
}
