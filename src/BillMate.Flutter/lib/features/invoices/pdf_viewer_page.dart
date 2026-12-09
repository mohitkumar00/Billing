import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/constants/design_tokens.dart';
import '../../core/network/billmate_api.dart';
import '../../core/network/session_state.dart';
import '../../core/utils/indian_retail_helpers.dart';
import '../../shared/widgets/state_views.dart';

class PdfViewerPage extends ConsumerStatefulWidget {
  final String invoiceId;
  final String invoiceNumber;

  const PdfViewerPage({
    super.key,
    required this.invoiceId,
    required this.invoiceNumber,
  });

  @override
  ConsumerState<PdfViewerPage> createState() => _PdfViewerPageState();
}

class _PdfViewerPageState extends ConsumerState<PdfViewerPage> {
  String _format = 'A4'; // A4, Thermal80mm, A5
  Uint8List? _pdfBytes;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadPdf();
  }

  Future<void> _loadPdf() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final bytes = await ref
          .read(billMateApiProvider)
          .getInvoicePdfBytes(widget.invoiceId, format: _format);
      if (mounted) {
        setState(() {
          _pdfBytes = bytes;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'Could not load invoice PDF.';
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);

    return Scaffold(
      backgroundColor: DesignTokens.surfaceBase,
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => context.canPop() ? context.pop() : context.go('/invoices'),
        ),
        title: Text(widget.invoiceNumber.isEmpty ? 'Bill Preview' : widget.invoiceNumber),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'A4', label: Text('A4')),
                ButtonSegment(value: 'Thermal80mm', label: Text('80mm')),
                ButtonSegment(value: 'A5', label: Text('A5')),
              ],
              selected: {_format},
              onSelectionChanged: (sel) {
                setState(() => _format = sel.first);
                _loadPdf();
              },
            ),
          ),
        ],
      ),
      body: _loading
          ? const Padding(padding: EdgeInsets.all(16), child: SkeletonListView(itemCount: 4))
          : _error != null
              ? ErrorStateView(message: _error!, onRetry: _loadPdf)
              : Container(
                  color: const Color(0xFFE2E8F0),
                  child: PdfPreview(
                    useActions: false,
                    canChangeOrientation: false,
                    canChangePageFormat: false,
                    build: (_) async => _pdfBytes!,
                  ),
                ),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: const BoxDecoration(
            color: DesignTokens.surfaceCard,
            border: Border(top: BorderSide(color: DesignTokens.borderSubtle)),
          ),
          child: Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 48,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(backgroundColor: DesignTokens.whatsApp),
                    onPressed: () {
                      final msg = WhatsAppShareHelper.buildInvoiceMessage(
                        businessName: session.businessName,
                        invoiceNumber: widget.invoiceNumber,
                        grandTotal: 0,
                      );
                      final url = WhatsAppShareHelper.buildWhatsAppUrl(phone: '', message: msg);
                      launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
                    },
                    icon: const Icon(Icons.chat_rounded),
                    label: const Text('WhatsApp'),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: SizedBox(
                  height: 48,
                  child: ElevatedButton.icon(
                    onPressed: _pdfBytes == null
                        ? null
                        : () => Printing.layoutPdf(onLayout: (_) async => _pdfBytes!),
                    icon: const Icon(Icons.print_rounded),
                    label: const Text('Print'),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: SizedBox(
                  height: 48,
                  child: OutlinedButton.icon(
                    onPressed: _pdfBytes == null
                        ? null
                        : () => Share.shareXFiles([
                              XFile.fromData(
                                _pdfBytes!,
                                mimeType: 'application/pdf',
                                name: '${widget.invoiceNumber}.pdf',
                              ),
                            ]),
                    icon: const Icon(Icons.share_outlined),
                    label: const Text('Save / Share'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
