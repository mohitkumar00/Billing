import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

abstract final class ThermalPrinterService {
  static Future<void> printEscPosBytes({
    required String host,
    int port = 9100,
    required Uint8List bytes,
  }) async {
    final socket = await Socket.connect(
      host.trim(),
      port,
      timeout: const Duration(seconds: 4),
    );
    try {
      socket.add(bytes);
      await socket.flush();
    } finally {
      await socket.close();
    }
  }

  static Future<void> sendTestPrint({
    required String host,
    int port = 9100,
    required String shopName,
  }) async {
    // ESC @ (init), Center align, Bold text, Feed + Cut (GS V 66 3)
    final payload = <int>[
      0x1B, 0x40, // Initialize printer
      0x1B, 0x61, 0x01, // Center
      0x1B, 0x45, 0x01, // Bold on
      ...utf8.encode('$shopName\n'),
      0x1B, 0x45, 0x00, // Bold off
      ...utf8.encode('BillMate Thermal Printer Test OK\n'),
      ...utf8.encode('--------------------------------\n\n\n'),
      0x1D, 0x56, 0x42, 0x03, // Partial cut
    ];
    await printEscPosBytes(
      host: host,
      port: port,
      bytes: Uint8List.fromList(payload),
    );
  }
}
