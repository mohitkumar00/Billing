import 'dart:typed_data';

abstract final class ThermalPrinterService {
  static Future<void> printEscPosBytes({
    required String host,
    int port = 9100,
    required Uint8List bytes,
  }) async {
    throw UnsupportedError('Direct LAN socket thermal printing is only supported on native desktop/mobile.');
  }

  static Future<void> sendTestPrint({
    required String host,
    int port = 9100,
    required String shopName,
  }) async {
    throw UnsupportedError('Direct LAN socket thermal printing is only supported on native desktop/mobile.');
  }
}
