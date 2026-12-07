using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text.Json;
using System.Text.Json.Serialization;
using BillMate.Application.Common.Interfaces;
using BillMate.Application.Features.Auth;
using BillMate.Application.Features.Categories;
using BillMate.Application.Features.Invoices;
using BillMate.Application.Features.Parties;
using BillMate.Application.Features.Products;
using BillMate.Application.Features.Reports;
using BillMate.Domain.Enums;
using BillMate.Infrastructure.Persistence;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using Testcontainers.PostgreSql;

namespace BillMate.Api.Integration.Tests;

public sealed class CategoriesAndPurchasingTests : IAsyncLifetime
{
    private static readonly JsonSerializerOptions JsonOptions = new(JsonSerializerDefaults.Web)
    {
        Converters = { new JsonStringEnumConverter() }
    };

    private readonly PostgreSqlContainer _postgres = new PostgreSqlBuilder("postgres:16-alpine")
        .WithDatabase("billmate_cat_po_test")
        .WithUsername("billmate")
        .WithPassword("billmate_test_pw")
        .Build();

    private WebApplicationFactory<Program> _factory = null!;
    private HttpClient _client = null!;

    public async Task InitializeAsync()
    {
        await _postgres.StartAsync();

        _factory = new WebApplicationFactory<Program>()
            .WithWebHostBuilder(builder =>
            {
                builder.UseEnvironment("Development");
                builder.UseSetting("ConnectionStrings:DefaultConnection", _postgres.GetConnectionString());
                builder.UseSetting("Database:AutoMigrateOnStartup", "true");
                builder.UseSetting("Database:SeedDefaultsOnStartup", "true");
            });

        _client = _factory.CreateClient();
    }

    public async Task DisposeAsync()
    {
        _client.Dispose();
        await _factory.DisposeAsync();
        await _postgres.DisposeAsync();
    }

    private async Task<HttpClient> CreateAuthedClientAsync()
    {
        var resp = await _client.PostAsJsonAsync("/api/v1/auth/login", new LoginCommand("admin@billmate.local", "ChangeMe@123"), JsonOptions);
        resp.EnsureSuccessStatusCode();
        var auth = await resp.Content.ReadFromJsonAsync<AuthResponse>(JsonOptions);
        var client = _factory.CreateClient();
        client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", auth!.AccessToken);
        return client;
    }

    [Fact]
    public async Task CategoriesFilteringAnalytics_VendorPartialPayments_AndQuotationConversion_WorkEndToEnd()
    {
        using var client = await CreateAuthedClientAsync();

        Guid slab18Id;
        using (var scope = _factory.Services.CreateScope())
        {
            using var _ = scope.ServiceProvider.GetRequiredService<ITenantContext>().BeginBypass();
            var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
            slab18Id = (await db.TaxSlabs.FirstAsync(s => s.TotalRate == 18m)).Id;
        }

        // 1. Hierarchical Categories: Honda -> Activa 6G, Bajaj -> Pulsar 150
        var honda = await (await client.PostAsJsonAsync("/api/v1/categories", new CreateCategoryCommand("Honda"), JsonOptions))
            .Content.ReadFromJsonAsync<CategoryDto>(JsonOptions);
        var activa = await (await client.PostAsJsonAsync("/api/v1/categories", new CreateCategoryCommand("Activa 6G", honda!.Id), JsonOptions))
            .Content.ReadFromJsonAsync<CategoryDto>(JsonOptions);
        var bajaj = await (await client.PostAsJsonAsync("/api/v1/categories", new CreateCategoryCommand("Bajaj"), JsonOptions))
            .Content.ReadFromJsonAsync<CategoryDto>(JsonOptions);
        var pulsar = await (await client.PostAsJsonAsync("/api/v1/categories", new CreateCategoryCommand("Pulsar 150", bajaj!.Id), JsonOptions))
            .Content.ReadFromJsonAsync<CategoryDto>(JsonOptions);

        // 2. Create products in sub-categories
        var brakeShoe = await (await client.PostAsJsonAsync("/api/v1/products",
            new CreateProductCommand(slab18Id, "ACT-BRK-01", "Activa Brake Shoe", 350m, PurchasePrice: 200m, OpeningStock: 20m, CategoryId: activa!.Id), JsonOptions))
            .Content.ReadFromJsonAsync<ProductDto>(JsonOptions);
        var chainKit = await (await client.PostAsJsonAsync("/api/v1/products",
            new CreateProductCommand(slab18Id, "PUL-CHN-01", "Pulsar Chain Kit", 950m, PurchasePrice: 600m, OpeningStock: 10m, CategoryId: pulsar!.Id), JsonOptions))
            .Content.ReadFromJsonAsync<ProductDto>(JsonOptions);

        // 3. Filter by parent category Honda -> must return Activa Brake Shoe only
        var hondaParts = await client.GetFromJsonAsync<List<ProductDto>>($"/api/v1/products/search?categoryId={honda.Id}", JsonOptions);
        Assert.NotNull(hondaParts);
        Assert.Single(hondaParts!);
        Assert.Equal(brakeShoe!.Id, hondaParts![0].Id);
        Assert.Equal("Honda", hondaParts[0].ParentCategoryName);
        Assert.Equal("Activa 6G", hondaParts[0].CategoryName);

        // 4. Create Quotation & Convert to Tax Invoice in 1 click
        var quoteResp = await client.PostAsJsonAsync("/api/v1/invoices",
            new CreateInvoiceCommand(Guid.NewGuid(), [new CreateInvoiceLineInput(brakeShoe.Id, 2m)], InvoiceType: InvoiceType.Quotation), JsonOptions);
        quoteResp.EnsureSuccessStatusCode();
        var quote = await quoteResp.Content.ReadFromJsonAsync<InvoiceDto>(JsonOptions);
        Assert.Equal(InvoiceType.Quotation, quote!.InvoiceType);

        var convResp = await client.PostAsync($"/api/v1/invoices/{quote.Id}/convert-to-invoice", content: null);
        Assert.Equal(HttpStatusCode.Created, convResp.StatusCode);
        var convertedInv = await convResp.Content.ReadFromJsonAsync<InvoiceDto>(JsonOptions);
        Assert.Equal(InvoiceType.TaxInvoice, convertedInv!.InvoiceType);

        // 5. Category Sales Analytics -> Activa 6G should show 2 units sold
        var from = Uri.EscapeDataString(DateTimeOffset.UtcNow.AddDays(-1).ToString("O"));
        var to = Uri.EscapeDataString(DateTimeOffset.UtcNow.AddDays(1).ToString("O"));
        var catSales = await client.GetFromJsonAsync<List<CategorySalesDto>>($"/api/v1/reports/category-sales?from={from}&to={to}", JsonOptions);
        Assert.NotNull(catSales);
        var activaStat = Assert.Single(catSales!, c => c.CategoryId == activa.Id);
        Assert.Equal(2m, activaStat.UnitsSold);

        // 6. Vendor Purchasing + Partial Payment + Remaining Settlement
        var supplierResp = await client.PostAsJsonAsync("/api/v1/suppliers",
            new CreateSupplierCommand("Metro Auto Distributors", "9876500001"), JsonOptions);
        supplierResp.EnsureSuccessStatusCode();
        var supplier = await supplierResp.Content.ReadFromJsonAsync<SupplierDto>(JsonOptions);

        var poResp = await client.PostAsJsonAsync("/api/v1/purchase-orders",
            new CreatePurchaseOrderCommand(supplier!.Id, [new PoLineInput(chainKit!.Id, 5m, 200m, 0m)], "Restock chains"), JsonOptions);
        poResp.EnsureSuccessStatusCode();
        var poCreated = await poResp.Content.ReadFromJsonAsync<CreatePoId>(JsonOptions);

        // Receive PO with Partial Payment (₹400 of ₹1,000)
        var receiveResp = await client.PostAsJsonAsync($"/api/v1/purchase-orders/{poCreated!.Id}/receive",
            new { supplierInvoiceNo = "SUP-INV-99", paymentMode = PaymentMode.Upi, paidAmount = 400m, paymentReference = "UTR123" }, JsonOptions);
        receiveResp.EnsureSuccessStatusCode();

        var posAfterReceive = await client.GetFromJsonAsync<List<PurchaseOrderDto>>($"/api/v1/purchase-orders?supplierId={supplier.Id}", JsonOptions);
        var poDto = Assert.Single(posAfterReceive!);
        Assert.Equal(1000m, poDto.GrandTotal);
        Assert.Equal(400m, poDto.AmountPaid);
        Assert.Equal(600m, poDto.AmountDue);
        Assert.Equal(PurchasePaymentStatus.Partial, poDto.PaymentStatus);

        // Settle remaining ₹600 via Cash
        var payResp = await client.PostAsJsonAsync($"/api/v1/suppliers/{supplier.Id}/payments",
            new SupplierPaymentBody(poDto.Id, PaymentMode.Cash, 600m, Notes: "Final settlement"), JsonOptions);
        payResp.EnsureSuccessStatusCode();
        var updatedSupplier = await payResp.Content.ReadFromJsonAsync<SupplierDto>(JsonOptions);
        Assert.Equal(0m, updatedSupplier!.OutstandingPayable);

        var posAfterFinal = await client.GetFromJsonAsync<List<PurchaseOrderDto>>($"/api/v1/purchase-orders?supplierId={supplier.Id}", JsonOptions);
        Assert.Equal(PurchasePaymentStatus.Paid, posAfterFinal!.Single().PaymentStatus);
        Assert.Equal(0m, posAfterFinal.Single().AmountDue);
    }

    private sealed record CreatePoId(Guid Id);
}
