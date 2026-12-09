import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Captures rapid HID barcode-scanner keystrokes (<50ms between keys, ending in Enter)
/// as well as desktop cashier shortcuts (F2, F4, F8, F9, F12, Ctrl+K).
class BarcodeWedgeListener extends StatefulWidget {
  final Widget child;
  final ValueChanged<String>? onBarcodeScanned;
  final VoidCallback? onCommandPalette;
  final VoidCallback? onNewBill;
  final VoidCallback? onFocusSearch;
  final VoidCallback? onHoldBill;
  final VoidCallback? onCashCheckout;
  final VoidCallback? onCompleteSale;

  const BarcodeWedgeListener({
    super.key,
    required this.child,
    this.onBarcodeScanned,
    this.onCommandPalette,
    this.onNewBill,
    this.onFocusSearch,
    this.onHoldBill,
    this.onCashCheckout,
    this.onCompleteSale,
  });

  @override
  State<BarcodeWedgeListener> createState() => _BarcodeWedgeListenerState();
}

class _BarcodeWedgeListenerState extends State<BarcodeWedgeListener> {
  final StringBuffer _buffer = StringBuffer();
  DateTime _lastKeyTime = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleKeyEvent);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleKeyEvent);
    super.dispose();
  }

  bool _handleKeyEvent(KeyEvent event) {
    if (event is! KeyDownEvent) return false;

    final ctrl = HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed;

    if (ctrl && event.logicalKey == LogicalKeyboardKey.keyK) {
      widget.onCommandPalette?.call();
      return true;
    }
    if (event.logicalKey == LogicalKeyboardKey.f2) {
      widget.onNewBill?.call();
      return true;
    }
    if (event.logicalKey == LogicalKeyboardKey.f4) {
      widget.onFocusSearch?.call();
      return true;
    }
    if (event.logicalKey == LogicalKeyboardKey.f8) {
      widget.onHoldBill?.call();
      return true;
    }
    if (event.logicalKey == LogicalKeyboardKey.f9) {
      widget.onCashCheckout?.call();
      return true;
    }
    if (event.logicalKey == LogicalKeyboardKey.f12) {
      widget.onCompleteSale?.call();
      return true;
    }

    if (widget.onBarcodeScanned == null) return false;

    final now = DateTime.now();
    if (now.difference(_lastKeyTime).inMilliseconds > 60) {
      _buffer.clear();
    }
    _lastKeyTime = now;

    if (event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter) {
      final scanned = _buffer.toString().trim();
      _buffer.clear();
      if (scanned.length >= 4) {
        widget.onBarcodeScanned?.call(scanned);
      }
      return false;
    }

    final char = event.character;
    if (char != null && char.length == 1 && !ctrl) {
      _buffer.write(char);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
