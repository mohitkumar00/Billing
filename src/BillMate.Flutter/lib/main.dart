import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'app.dart';
import 'core/config/white_label_config.dart';
import 'core/network/session_state.dart';
import 'core/offline/offline_sync_coordinator.dart';
import 'core/platform/backend_supervisor.dart';
import 'core/platform/window_lifecycle.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await WindowLifecycle.init();
  await BackendSupervisor.ensureBackendRunning();

  final config = await WhiteLabelConfig.loadFromAsset();
  final container = ProviderContainer();
  await container.read(offlineStoreProvider).init();
  await container.read(sessionProvider.notifier).initialize(config);

  runApp(
    UncontrolledProviderScope(
      container: container,
      child: BillMateApp(config: config),
    ),
  );
}
