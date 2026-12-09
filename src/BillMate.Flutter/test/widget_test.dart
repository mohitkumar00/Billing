import 'package:billmate_pos/core/config/white_label_config.dart';
import 'package:billmate_pos/core/localization/app_localizations.dart';
import 'package:billmate_pos/shared/theme/app_theme.dart';
import 'package:billmate_pos/shared/widgets/responsive_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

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
}
