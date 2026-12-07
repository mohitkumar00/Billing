using BillMate.Application.Common.Exceptions;
using BillMate.Application.Common.Interfaces;
using BillMate.Application.Common.Security;
using MediatR;
using Microsoft.EntityFrameworkCore;

namespace BillMate.Application.Features.Parties;

public sealed record ScannedBillLineDto(
    string ExtractedName,
    string? ExtractedSkuOrCode,
    Guid? MatchedProductId,
    string? MatchedProductName,
    decimal Quantity,
    decimal UnitCost,
    decimal TaxAmount,
    bool IsMatched);

public sealed record ScannedPurchaseBillDto(
    string? ExtractedVendorName,
    Guid? MatchedSupplierId,
    string? SupplierInvoiceNo,
    string EngineUsed,
    IReadOnlyList<ScannedBillLineDto> Items);

[RequirePermission("purchases.manage")]
public sealed record ScanPurchaseBillCommand(
    Stream FileStream,
    string FileName,
    string ContentType) : ICommand<ScannedPurchaseBillDto>;

public sealed class ScanPurchaseBillHandler : IRequestHandler<ScanPurchaseBillCommand, ScannedPurchaseBillDto>
{
    private readonly IApplicationDbContext _db;
    private readonly ICurrentUserService _currentUser;
    private readonly IBillOcrExtractor _extractor;

    public ScanPurchaseBillHandler(
        IApplicationDbContext db,
        ICurrentUserService currentUser,
        IBillOcrExtractor extractor)
    {
        _db = db;
        _currentUser = currentUser;
        _extractor = extractor;
    }

    public async Task<ScannedPurchaseBillDto> Handle(ScanPurchaseBillCommand request, CancellationToken ct)
    {
        var businessId = _currentUser.BusinessId ?? throw new UnauthorizedAppException("AUTH_003", "Missing business context.");

        var extracted = await _extractor.ExtractAsync(request.FileStream, request.FileName, request.ContentType, ct);

        var suppliers = await _db.Suppliers.AsNoTracking()
            .Where(s => s.BusinessId == businessId)
            .Select(s => new { s.Id, s.Name })
            .ToListAsync(ct);

        Guid? matchedSupplierId = null;
        if (!string.IsNullOrWhiteSpace(extracted.VendorName))
        {
            var vendorTerm = extracted.VendorName.Trim().ToLowerInvariant();
            matchedSupplierId = suppliers
                .FirstOrDefault(s =>
                    s.Name.Equals(extracted.VendorName.Trim(), StringComparison.OrdinalIgnoreCase) ||
                    s.Name.ToLowerInvariant().Contains(vendorTerm) ||
                    vendorTerm.Contains(s.Name.ToLowerInvariant()))
                ?.Id;
        }

        var products = await _db.Products.AsNoTracking()
            .Where(p => p.BusinessId == businessId && p.IsActive)
            .Select(p => new ProductIndexEntry(p.Id, p.Name, p.Sku, p.Barcode))
            .ToListAsync(ct);

        var mappedItems = new List<ScannedBillLineDto>(extracted.Lines.Count);
        foreach (var line in extracted.Lines)
        {
            var matched = MatchProduct(line.ItemName, line.SkuOrCode, products);
            mappedItems.Add(new ScannedBillLineDto(
                ExtractedName: line.ItemName,
                ExtractedSkuOrCode: line.SkuOrCode,
                MatchedProductId: matched?.Id,
                MatchedProductName: matched?.Name,
                Quantity: line.Quantity > 0m ? line.Quantity : 1m,
                UnitCost: Math.Max(0m, line.UnitCost),
                TaxAmount: Math.Max(0m, line.TaxAmount),
                IsMatched: matched is not null));
        }

        return new ScannedPurchaseBillDto(
            extracted.VendorName,
            matchedSupplierId,
            extracted.SupplierInvoiceNo,
            extracted.EngineUsed,
            mappedItems);
    }

    private sealed record ProductIndexEntry(Guid Id, string Name, string Sku, string? Barcode);

    private static ProductIndexEntry? MatchProduct(
        string itemName,
        string? skuOrCode,
        IReadOnlyList<ProductIndexEntry> products)
    {
        if (!string.IsNullOrWhiteSpace(skuOrCode))
        {
            var code = skuOrCode.Trim();
            var byCode = products.FirstOrDefault(p =>
                string.Equals(p.Sku, code, StringComparison.OrdinalIgnoreCase) ||
                (!string.IsNullOrWhiteSpace(p.Barcode) && string.Equals(p.Barcode, code, StringComparison.OrdinalIgnoreCase)));
            if (byCode is not null)
                return byCode;
        }

        if (string.IsNullOrWhiteSpace(itemName))
            return null;

        var normalized = itemName.Trim().ToLowerInvariant();
        var exact = products.FirstOrDefault(p => string.Equals(p.Name.Trim(), normalized, StringComparison.OrdinalIgnoreCase));
        if (exact is not null)
            return exact;

        var contains = products.FirstOrDefault(p =>
            p.Name.ToLowerInvariant().Contains(normalized) ||
            normalized.Contains(p.Name.ToLowerInvariant()));
        if (contains is not null)
            return contains;

        var tokens = normalized.Split(' ', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)
            .Where(t => t.Length >= 3)
            .ToHashSet(StringComparer.OrdinalIgnoreCase);
        if (tokens.Count == 0)
            return null;

        ProductIndexEntry? best = null;
        var bestScore = 0;
        foreach (var p in products)
        {
            var pTokens = p.Name.ToLowerInvariant().Split(' ', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries);
            var overlap = pTokens.Count(t => tokens.Contains(t));
            if (overlap > bestScore && overlap >= Math.Min(2, tokens.Count))
            {
                bestScore = overlap;
                best = p;
            }
        }

        return best;
    }
}
