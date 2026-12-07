namespace BillMate.ClientCore.Services;

public sealed record PdfDocumentRequest(
    string FilePath,
    string Title,
    Guid? InvoiceId = null,
    string? InvoiceNumber = null,
    string? CustomerPhone = null,
    string? WhatsAppMessage = null,
    bool AutoPrint = false);

public interface IPdfViewerService
{
    Task<bool> OpenPdfAsync(PdfDocumentRequest request, CancellationToken ct = default);
}
