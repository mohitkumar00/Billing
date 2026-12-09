abstract final class BackendSupervisor {
  static Future<void> ensureBackendRunning() async {}
  static Future<void> shutdown() async {}
  static Future<bool> isBackendHealthy() async => false;
}
