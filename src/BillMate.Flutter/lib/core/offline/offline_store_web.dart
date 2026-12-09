import 'offline_store.dart';

/// Online-first no-op store for Browser (Flutter Web) to avoid WASM/COOP complexity.
class WebOfflineStore implements OfflineStore {
  @override
  bool get isSupported => false;

  @override
  Future<void> init() async {}

  @override
  Future<void> ensureTenantScope(String businessId) async {}

  @override
  Future<void> cacheProducts(List<Map<String, dynamic>> products) async {}

  @override
  Future<List<Map<String, dynamic>>> searchCachedProducts(
    String? query, {
    int limit = 50,
  }) async =>
      const [];

  @override
  Future<void> enqueueOperation({
    required String id,
    required String operationType,
    required String entityId,
    required String payloadJson,
  }) async {}

  @override
  Future<List<PendingSyncOperation>> getPendingOperations() async => const [];

  @override
  Future<int> pendingCount() async => 0;

  @override
  Future<void> removeOperation(String id) async {}

  @override
  Future<void> recordFailure(String id, String error) async {}

  @override
  Future<void> close() async {}
}

OfflineStore createOfflineStore() => WebOfflineStore();
