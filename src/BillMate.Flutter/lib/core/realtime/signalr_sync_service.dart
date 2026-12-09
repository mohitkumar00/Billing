import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:signalr_netcore/signalr_client.dart';
import '../network/session_state.dart';

class SyncBroadcastEvent {
  final String type; // InvoiceCreated, StockUpdated, PaymentReceived
  final Map<String, dynamic> payload;

  const SyncBroadcastEvent(this.type, this.payload);
}

class SignalRSyncService {
  final Ref _ref;
  HubConnection? _connection;
  final _events = StreamController<SyncBroadcastEvent>.broadcast();

  SignalRSyncService(this._ref);

  Stream<SyncBroadcastEvent> get events => _events.stream;

  Future<void> connect() async {
    final session = _ref.read(sessionProvider);
    if (!session.isAuthenticated) return;

    await disconnect();

    final hubUrl = '${session.serverBaseUrl}/hubs/sync';
    final builder = HubConnectionBuilder()
      ..withUrl(
        hubUrl,
        options: HttpConnectionOptions(
          accessTokenFactory: () async =>
              _ref.read(sessionProvider).accessToken ?? '',
        ),
      )
      ..withAutomaticReconnect();

    final conn = builder.build();
    conn.on('InvoiceCreated', (args) {
      if (args != null && args.isNotEmpty && args.first is Map) {
        _events.add(
          SyncBroadcastEvent(
            'InvoiceCreated',
            Map<String, dynamic>.from(args.first as Map),
          ),
        );
      }
    });
    conn.on('StockUpdated', (args) {
      if (args != null && args.isNotEmpty && args.first is Map) {
        _events.add(
          SyncBroadcastEvent(
            'StockUpdated',
            Map<String, dynamic>.from(args.first as Map),
          ),
        );
      }
    });
    conn.on('PaymentReceived', (args) {
      if (args != null && args.isNotEmpty && args.first is Map) {
        _events.add(
          SyncBroadcastEvent(
            'PaymentReceived',
            Map<String, dynamic>.from(args.first as Map),
          ),
        );
      }
    });

    try {
      await conn.start();
      _connection = conn;
    } catch (_) {
      // Offline or server unreachable; app continues in offline-capable mode
    }
  }

  Future<void> disconnect() async {
    try {
      await _connection?.stop();
    } catch (_) {}
    _connection = null;
  }

  void dispose() {
    disconnect();
    _events.close();
  }
}

final signalRServiceProvider = Provider<SignalRSyncService>((ref) {
  final svc = SignalRSyncService(ref);
  ref.onDispose(svc.dispose);
  return svc;
});
