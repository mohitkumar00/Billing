export 'offline_store_web.dart'
    if (dart.library.io) 'offline_store_io.dart';

class PendingSyncOperation {
  final String id;
  final String operationType;
  final String entityId;
  final String payloadJson;
  final String clientCreatedUtc;
  final int retryCount;
  final String? lastError;

  const PendingSyncOperation({
    required this.id,
    required this.operationType,
    required this.entityId,
    required this.payloadJson,
    required this.clientCreatedUtc,
    this.retryCount = 0,
    this.lastError,
  });
}

abstract interface class OfflineStore {
  bool get isSupported;
  Future<void> init();
  Future<void> ensureTenantScope(String businessId);
  Future<void> cacheProducts(List<Map<String, dynamic>> products);
  Future<List<Map<String, dynamic>>> searchCachedProducts(String? query, {int limit = 50});
  Future<void> enqueueOperation({
    required String id,
    required String operationType,
    required String entityId,
    required String payloadJson,
  });
  Future<List<PendingSyncOperation>> getPendingOperations();
  Future<int> pendingCount();
  Future<void> removeOperation(String id);
  Future<void> recordFailure(String id, String error);
  Future<void> close();
}
