import 'package:billmate_pos/core/offline/offline_store_io.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('PlatformOfflineStore caches products, isolates tenants, and queues sync ops', () async {
    final store = PlatformOfflineStore.inMemory();
    await store.init();
    await store.ensureTenantScope('biz-1');

    await store.cacheProducts([
      {'id': 'p1', 'name': 'Parle-G', 'sku': 'PG10', 'barcode': '111', 'sellingPrice': 10},
    ]);
    await store.enqueueOperation(
      id: 'op-1',
      operationType: 'CreateInvoice',
      entityId: 'inv-1',
      payloadJson: '{}',
    );

    expect((await store.searchCachedProducts('Parle')).length, 1);
    expect(await store.pendingCount(), 1);

    await store.recordFailure('op-1', 'timeout');
    final ops = await store.getPendingOperations();
    expect(ops.single.retryCount, 1);
    expect(ops.single.lastError, 'timeout');

    // Switching tenant wipes cached products & sync queue
    await store.ensureTenantScope('biz-2');
    expect(await store.searchCachedProducts(null), isEmpty);
    expect(await store.pendingCount(), 0);

    await store.close();
  });
}
