import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../network/billmate_api.dart';
import '../network/session_state.dart';
import 'offline_store.dart';

enum SyncHealth { synced, offlinePending, disconnected }

class SyncStatusState {
  final SyncHealth health;
  final int pendingCount;
  final String? lastError;

  const SyncStatusState({
    this.health = SyncHealth.synced,
    this.pendingCount = 0,
    this.lastError,
  });
}

final offlineStoreProvider = Provider<OfflineStore>((ref) {
  final store = createOfflineStore();
  ref.onDispose(store.close);
  return store;
});

class OfflineSyncCoordinator extends Notifier<SyncStatusState> {
  @override
  SyncStatusState build() => const SyncStatusState();

  Future<void> refreshStatus() async {
    final store = ref.read(offlineStoreProvider);
    final pending = await store.pendingCount();
    state = SyncStatusState(
      health: pending > 0 ? SyncHealth.offlinePending : SyncHealth.synced,
      pendingCount: pending,
    );
  }

  Future<void> flushPending() async {
    final store = ref.read(offlineStoreProvider);
    if (!store.isSupported) return;
    final pending = await store.getPendingOperations();
    if (pending.isEmpty) {
      state = const SyncStatusState(health: SyncHealth.synced, pendingCount: 0);
      return;
    }

    final session = ref.read(sessionProvider);
    if (!session.isAuthenticated) return;

    try {
      final api = ref.read(billMateApiProvider);
      final opsPayload = pending
          .map(
            (op) => {
              'operationId': op.id,
              'operationType': op.operationType,
              'entityId': op.entityId,
              'payloadJson': op.payloadJson,
              'clientCreatedUtc': op.clientCreatedUtc,
            },
          )
          .toList();

      final result = await api.syncBatch(
        deviceId: session.deviceId,
        operations: opsPayload,
      );
      final failed = (result['failedCount'] as num?)?.toInt() ?? 0;
      final conflicts = (result['conflictCount'] as num?)?.toInt() ?? 0;
      if (failed == 0 && conflicts == 0) {
        for (final op in pending) {
          await store.removeOperation(op.id);
        }
        state = const SyncStatusState(health: SyncHealth.synced, pendingCount: 0);
      } else {
        for (final op in pending) {
          await store.recordFailure(op.id, 'Sync returned $failed failed / $conflicts conflicts');
        }
        state = SyncStatusState(
          health: SyncHealth.offlinePending,
          pendingCount: pending.length,
          lastError: 'Some items could not sync yet',
        );
      }
    } catch (e) {
      for (final op in pending) {
        await store.recordFailure(op.id, e.toString());
      }
      state = SyncStatusState(
        health: SyncHealth.disconnected,
        pendingCount: pending.length,
        lastError: e.toString(),
      );
    }
  }

  Future<void> enqueueOfflineInvoice(
    String localId,
    Map<String, dynamic> invoicePayload,
  ) async {
    final store = ref.read(offlineStoreProvider);
    await store.enqueueOperation(
      id: localId,
      operationType: 'CreateInvoice',
      entityId: localId,
      payloadJson: jsonEncode(invoicePayload),
    );
    await refreshStatus();
  }
}

final syncStatusProvider =
    NotifierProvider<OfflineSyncCoordinator, SyncStatusState>(
  OfflineSyncCoordinator.new,
);
