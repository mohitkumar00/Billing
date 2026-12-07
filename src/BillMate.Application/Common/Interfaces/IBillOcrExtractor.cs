namespace BillMate.Application.Common.Interfaces;

public sealed record ExtractedBillLine(
    string ItemName,
    string? SkuOrCode,
    decimal Quantity,
    decimal UnitCost,
    decimal TaxAmount);

public sealed record ExtractedBillData(
    string? VendorName,
    string? SupplierInvoiceNo,
    IReadOnlyList<ExtractedBillLine> Lines,
    string EngineUsed);

public interface IBillOcrExtractor
{
    Task<ExtractedBillData> ExtractAsync(
        Stream fileStream,
        string fileName,
        string contentType,
        CancellationToken ct = default);
}
