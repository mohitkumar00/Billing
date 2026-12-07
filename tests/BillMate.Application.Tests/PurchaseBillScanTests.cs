using BillMate.Application.Common.Interfaces;
using BillMate.Application.Features.Parties;
using BillMate.Domain.Entities;
using BillMate.Infrastructure.Ocr;
using BillMate.Infrastructure.Persistence;
using BillMate.Infrastructure.Persistence.Seed;
using BillMate.Infrastructure.Services;
using Microsoft.Data.Sqlite;
using Microsoft.EntityFrameworkCore;
using QuestPDF.Fluent;
using QuestPDF.Infrastructure;

namespace BillMate.Application.Tests;

public sealed class PurchaseBillScanTests
{
    private sealed class StubCurrentUserService(Guid businessId, Guid userId) : ICurrentUserService
    {
        public Guid? UserId => userId;
        public Guid? BusinessId => businessId;
        public Guid? DeviceId => null;
        public string? IpAddress => "127.0.0.1";
        public IReadOnlyCollection<string> Permissions => ["purchases.manage"];
    }

    private sealed class StubOcrExtractor(ExtractedBillData data) : IBillOcrExtractor
    {
        public Task<ExtractedBillData> ExtractAsync(Stream fileStream, string fileName, string contentType, CancellationToken ct = default)
            => Task.FromResult(data);
    }

    [Fact]
    public async Task ScanPurchaseBillHandler_MatchesSupplierAndProducts_AndFlagsUnmatched()
    {
        await using var conn = new SqliteConnection("Data Source=:memory:");
        await conn.OpenAsync();
        var opts = new DbContextOptionsBuilder<AppDbContext>().UseSqlite(conn).Options;
        var tenantCtx = new UnauthenticatedTenantContext();
        using var _ = tenantCtx.BeginBypass();
        await using var db = new AppDbContext(opts, tenantCtx);
        await db.Database.EnsureCreatedAsync();

        await DatabaseSeeder.SeedDefaultsAsync(db, new BcryptPasswordHasher());
        var biz = await db.Businesses.FirstAsync();
        var user = await db.Users.FirstAsync();
        var slab = await db.TaxSlabs.FirstAsync();

        var supplier = Supplier.Create(biz.Id, "Vijay Enterprises", "9800000001");
        db.Suppliers.Add(supplier);
        var prod = Product.Create(biz.Id, slab.Id, "BAS-5KG", "Basmati Rice 5kg", 450m, purchasePrice: 380m);
        db.Products.Add(prod);
        await db.SaveChangesAsync();

        var extracted = new ExtractedBillData(
            "Vijay Enterprises",
            "VE-2026-101",
            [
                new ExtractedBillLine("Basmati Rice 5kg", "BAS-5KG", 10m, 380m, 0m),
                new ExtractedBillLine("Unknown Spark Plug", null, 5m, 120m, 108m)
            ],
            "GeminiFlash");

        var handler = new ScanPurchaseBillHandler(
            db,
            new StubCurrentUserService(biz.Id, user.Id),
            new StubOcrExtractor(extracted));

        await using var ms = new MemoryStream([1, 2, 3]);
        var result = await handler.Handle(new ScanPurchaseBillCommand(ms, "bill.pdf", "application/pdf"), CancellationToken.None);

        Assert.Equal(supplier.Id, result.MatchedSupplierId);
        Assert.Equal("VE-2026-101", result.SupplierInvoiceNo);
        Assert.Equal(2, result.Items.Count);
        Assert.True(result.Items[0].IsMatched);
        Assert.Equal(prod.Id, result.Items[0].MatchedProductId);
        Assert.False(result.Items[1].IsMatched);
        Assert.Null(result.Items[1].MatchedProductId);
    }

    [Fact]
    public void HybridExtractor_ExtractsDigitalPdf_ViaPdfPig()
    {
        QuestPDF.Settings.License = LicenseType.Community;
        var pdfBytes = Document.Create(container =>
        {
            container.Page(page =>
            {
                page.Content().Column(col =>
                {
                    col.Item().Text("Apex Auto Distributors");
                    col.Item().Text("Invoice No: INV-4455");
                    col.Item().Text("Brake Pad Set 10 250.00 45.00");
                });
            });
        }).GeneratePdf();

        var extracted = HybridBillOcrExtractor.ExtractWithPdfPig(pdfBytes);

        Assert.Equal("PdfPig", extracted.EngineUsed);
        Assert.Equal("Apex Auto Distributors", extracted.VendorName);
        Assert.Equal("INV-4455", extracted.SupplierInvoiceNo);
        var line = Assert.Single(extracted.Lines);
        Assert.Equal("Brake Pad Set", line.ItemName);
        Assert.Equal(10m, line.Quantity);
        Assert.Equal(250m, line.UnitCost);
        Assert.Equal(45m, line.TaxAmount);
    }
}
