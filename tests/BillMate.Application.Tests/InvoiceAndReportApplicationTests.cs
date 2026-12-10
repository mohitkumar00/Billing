using BillMate.Application;
using BillMate.Application.Common.Exceptions;
using BillMate.Application.Common.Interfaces;
using BillMate.Application.Features.Auth;
using BillMate.Application.Features.Expenses;
using BillMate.Application.Features.Invoices;
using BillMate.Application.Features.Parties;
using BillMate.Application.Features.Products;
using BillMate.Application.Features.Reports;
using BillMate.Domain.Entities;
using BillMate.Domain.Enums;
using BillMate.Domain.Exceptions;
using BillMate.Infrastructure.Persistence;
using BillMate.Infrastructure.Persistence.Interceptors;
using BillMate.Infrastructure.Persistence.Seed;
using BillMate.Infrastructure.Services;
using MediatR;
using Microsoft.Data.Sqlite;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging.Abstractions;
using NSubstitute;

namespace BillMate.Application.Tests;

public sealed class InvoiceAndReportApplicationTests : IAsyncLifetime
{
    private readonly SqliteConnection _connection = new("Filename=:memory:");
    private ServiceProvider _provider = null!;
    private TestCurrentUserService _currentUser = null!;
    private ISyncBroadcaster _broadcaster = null!;

    public async Task InitializeAsync()
    {
        await _connection.OpenAsync();
        _currentUser = new TestCurrentUserService();
        _broadcaster = Substitute.For<ISyncBroadcaster>();
        var tokenService = Substitute.For<ITokenService>();
        tokenService.GenerateAccessToken(Arg.Any<Guid>(), Arg.Any<Guid>(), Arg.Any<string>(), Arg.Any<string>(), Arg.Any<IEnumerable<string>>(), Arg.Any<Guid?>())
            .Returns("mock.jwt.token");
        tokenService.GenerateRefreshTokenRaw().Returns(_ => Guid.NewGuid().ToString("N"));
        tokenService.HashRefreshToken(Arg.Any<string>()).Returns(call => $"HASH_{call.Arg<string>()}");

        var services = new ServiceCollection();
        services.AddLogging();
        services.AddSingleton<ICurrentUserService>(_currentUser);
        services.AddSingleton<ITenantContext>(_currentUser);
        services.AddSingleton<IPasswordHasher, BcryptPasswordHasher>();
        services.AddSingleton(_broadcaster);
        services.AddSingleton(tokenService);
        services.AddScoped<AuditableAndAuditLogInterceptor>();
        services.AddDbContext<AppDbContext>((sp, opts) =>
            opts.UseSqlite(_connection).AddInterceptors(sp.GetRequiredService<AuditableAndAuditLogInterceptor>()));
        services.AddScoped<IApplicationDbContext>(sp => sp.GetRequiredService<AppDbContext>());
        services.AddApplication();

        _provider = services.BuildServiceProvider();

        using var scope = _provider.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        await db.Database.EnsureCreatedAsync();
        using (_currentUser.BeginBypass())
        {
            await DatabaseSeeder.SeedDefaultsAsync(db, scope.ServiceProvider.GetRequiredService<IPasswordHasher>());

            var business = await db.Businesses.FirstAsync();
            var admin = await db.Users.Include(u => u.Role!).ThenInclude(r => r.Permissions).FirstAsync();

            _currentUser.BusinessId = business.Id;
            _currentUser.UserId = admin.Id;
            _currentUser.Permissions = admin.Role!.Permissions.Select(p => p.PermissionKey).ToArray();
        }
    }

    public async Task DisposeAsync()
    {
        await _provider.DisposeAsync();
        await _connection.DisposeAsync();
    }

    [Fact]
    public async Task PermissionBehavior_BlocksCashierFromCancellingInvoice()
    {
        _currentUser.Permissions = ["invoices.create"]; // Cashier has no invoices.cancel
        using var scope = _provider.CreateScope();
        var sender = scope.ServiceProvider.GetRequiredService<ISender>();

        var ex = await Assert.ThrowsAsync<ForbiddenAppException>(() =>
            sender.Send(new CancelInvoiceCommand(Guid.NewGuid(), "Mistake")));
        Assert.Equal("AUTH_002", ex.ErrorCode);
    }

    [Fact]
    public async Task ValidationBehavior_RejectsEmptyCart()
    {
        using var scope = _provider.CreateScope();
        var sender = scope.ServiceProvider.GetRequiredService<ISender>();

        var ex = await Assert.ThrowsAsync<ValidationAppException>(() =>
            sender.Send(new CreateInvoiceCommand(Guid.NewGuid(), [])));
        Assert.Equal("VAL_000", ex.ErrorCode);
    }

    [Fact]
    public async Task CreateInvoice_IsIdempotent_AndRollsBackOnInsufficientStock()
    {
        Guid productId;
        using (var scope = _provider.CreateScope())
        {
            var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
            var sender = scope.ServiceProvider.GetRequiredService<ISender>();
            var slab18 = await db.TaxSlabs.FirstAsync(s => s.TotalRate == 18m);

            var product = await sender.Send(new CreateProductCommand(
                slab18.Id, "SKU-APP-1", "USB Cable", 200m, OpeningStock: 5m, HsnSacCode: "8544", IsTaxInclusive: false));
            productId = product.Id;
        }

        // 1. Send same idempotency key twice -> only 2 units deducted, same invoice returned
        var key = Guid.NewGuid();
        InvoiceDto first, second;
        using (var scope = _provider.CreateScope())
        {
            var sender = scope.ServiceProvider.GetRequiredService<ISender>();
            var cmd = new CreateInvoiceCommand(
                IdempotencyKey: key,
                Items: [new CreateInvoiceLineInput(productId, 2m)],
                Payments: [new InvoicePaymentInput(PaymentMode.Upi, 472m, "UTR999")]);

            first = await sender.Send(cmd);
            second = await sender.Send(cmd);
        }

        Assert.Equal(first.Id, second.Id);
        Assert.Equal(first.InvoiceNumber, second.InvoiceNumber);
        Assert.Equal(472m, first.GrandTotal);
        Assert.Equal(InvoiceStatus.Paid, first.Status);

        // 2. Ordering 10 units when only 3 remain fails and rolls back cleanly
        using (var scope = _provider.CreateScope())
        {
            var sender = scope.ServiceProvider.GetRequiredService<ISender>();
            await Assert.ThrowsAsync<InsufficientStockException>(() =>
                sender.Send(new CreateInvoiceCommand(Guid.NewGuid(), [new CreateInvoiceLineInput(productId, 10m)])));
        }

        using (var scope = _provider.CreateScope())
        {
            var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
            var p = await db.Products.FirstAsync(x => x.Id == productId);
            Assert.Equal(3m, p.CurrentStock);
        }
    }

    [Fact]
    public async Task CancelInvoice_ReversesStock_AndCreatesCreditNote()
    {
        Guid productId;
        InvoiceDto created;

        using (var scope = _provider.CreateScope())
        {
            var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
            var sender = scope.ServiceProvider.GetRequiredService<ISender>();
            var slab18 = await db.TaxSlabs.FirstAsync(s => s.TotalRate == 18m);

            var product = await sender.Send(new CreateProductCommand(
                slab18.Id, "SKU-CAN-1", "Cancel Test Item", 120m, OpeningStock: 10m, HsnSacCode: "8517", IsTaxInclusive: false));
            productId = product.Id;

            created = await sender.Send(new CreateInvoiceCommand(
                IdempotencyKey: Guid.NewGuid(),
                Items: [new CreateInvoiceLineInput(productId, 2m)],
                Payments: [new InvoicePaymentInput(PaymentMode.Cash, 283m)]));
        }

        CreditNoteDto creditNote;
        using (var scope = _provider.CreateScope())
        {
            var sender = scope.ServiceProvider.GetRequiredService<ISender>();
            creditNote = await sender.Send(new CancelInvoiceCommand(created.Id, "Wrong item billed"));
        }

        using (var scope = _provider.CreateScope())
        {
            var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();

            var invoice = await db.Invoices.FirstAsync(i => i.Id == created.Id);
            var product = await db.Products.FirstAsync(p => p.Id == productId);
            var cn = await db.CreditNotes.FirstAsync(c => c.Id == creditNote.Id);

            Assert.Equal(InvoiceStatus.Cancelled, invoice.Status);
            Assert.Equal(10m, product.CurrentStock);
            Assert.Equal(created.Id, cn.OriginalInvoiceId);
            Assert.Equal("Wrong item billed", cn.Reason);
        }
    }

    [Fact]
    public async Task CancelInvoice_RestoresStock_AndReportsIncludeB2BAndTallyXml()
    {
        Guid productId, customerId, inv1Id, inv2Id;
        using (var scope = _provider.CreateScope())
        {
            var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
            var sender = scope.ServiceProvider.GetRequiredService<ISender>();
            var slab5 = await db.TaxSlabs.FirstAsync(s => s.TotalRate == 5m);

            var product = await sender.Send(new CreateProductCommand(
                slab5.Id, "SKU-APP-2", "Basmati Rice 5kg", 500m, OpeningStock: 20m, HsnSacCode: "1006", IsTaxInclusive: false));
            productId = product.Id;

            var customer = await db.Customers.AddAsync(Customer.Create(_currentUser.BusinessId!.Value, "Metro Mart", "9988776655", gstin: "27AAACP1234A1Z5"));
            await db.SaveChangesAsync();
            customerId = customer.Entity.Id;

            var inv1 = await sender.Send(new CreateInvoiceCommand(Guid.NewGuid(), [new CreateInvoiceLineInput(productId, 2m)], CustomerId: customerId));
            var inv2 = await sender.Send(new CreateInvoiceCommand(Guid.NewGuid(), [new CreateInvoiceLineInput(productId, 1m)]));
            inv1Id = inv1.Id;
            inv2Id = inv2.Id;
        }

        // Cancel inv2 -> stock goes from 17 back to 18
        using (var scope = _provider.CreateScope())
        {
            var sender = scope.ServiceProvider.GetRequiredService<ISender>();
            var cn = await sender.Send(new CancelInvoiceCommand(inv2Id, "Wrong item"));
            Assert.Equal(525m, cn.TotalAmount);

            var gstr1 = await sender.Send(new GetGstr1ReportQuery(DateTimeOffset.UtcNow.AddDays(-1), DateTimeOffset.UtcNow.AddDays(1)));
            Assert.Single(gstr1.B2BInvoices);
            Assert.Equal("27AAACP1234A1Z5", gstr1.B2BInvoices[0].CustomerGstin);
            Assert.Equal(1050m, gstr1.B2BInvoices[0].InvoiceValue);

            var gstr3b = await sender.Send(new GetGstr3bSummaryQuery(DateTimeOffset.UtcNow.AddDays(-1), DateTimeOffset.UtcNow.AddDays(1)));
            Assert.Single(gstr3b.RegularSlabs);
            Assert.Equal(5m, gstr3b.RegularSlabs[0].TaxRatePercent);

            var xml = await sender.Send(new ExportTallyXmlQuery(DateTimeOffset.UtcNow.AddDays(-1), DateTimeOffset.UtcNow.AddDays(1)));
            Assert.Contains("<VOUCHERNUMBER>", xml);
        }

        using (var scope = _provider.CreateScope())
        {
            var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
            var p = await db.Products.FirstAsync(x => x.Id == productId);
            Assert.Equal(18m, p.CurrentStock);
        }
    }

    [Fact]
    public async Task AuthLoginAndPinAndRefresh_WorkEndToEnd()
    {
        using var scope = _provider.CreateScope();
        var sender = scope.ServiceProvider.GetRequiredService<ISender>();

        var login = await sender.Send(new LoginCommand("admin@billmate.local", "ChangeMe@123"));
        Assert.Equal("ADMIN", login.RoleName);
        Assert.Contains("invoices.create", login.Permissions);

        var pinLogin = await sender.Send(new PinLoginCommand(login.UserId, "1234"));
        Assert.Equal(login.UserId, pinLogin.UserId);

        var pinLoginByPinOnly = await sender.Send(new PinLoginCommand(null, "1234"));
        Assert.Equal(login.UserId, pinLoginByPinOnly.UserId);

        var refreshed = await sender.Send(new RefreshTokenCommand(pinLogin.RefreshToken));
        Assert.NotEqual(pinLogin.RefreshToken, refreshed.RefreshToken);

        // Reusing old refresh token must fail
        await Assert.ThrowsAsync<UnauthorizedAppException>(() => sender.Send(new RefreshTokenCommand(pinLogin.RefreshToken)));
    }

    [Fact]
    public async Task GetTaxSlabsQuery_ReturnsBusinessTaxSlabsOrderedByRate()
    {
        using var scope = _provider.CreateScope();
        var sender = scope.ServiceProvider.GetRequiredService<ISender>();

        var slabs = await sender.Send(new GetTaxSlabsQuery());

        Assert.Equal([0m, 5m, 12m, 18m, 28m], slabs.Select(s => s.TotalRate).ToArray());
        Assert.Contains(slabs, s => s.TotalRate == 18m && s.IsDefault);
    }

    [Fact]
    public async Task BulkImportProductsCommand_CreatesAndAssignsCategoriesAndSubCategories()
    {
        using var scope = _provider.CreateScope();
        var sender = scope.ServiceProvider.GetRequiredService<ISender>();

        var result = await sender.Send(new BulkImportProductsCommand([
            new BulkImportProductItem(
                Name: "Basmati Rice 5kg",
                Sku: "RICE-5KG",
                SellingPrice: 450m,
                PurchasePrice: 380m,
                Mrp: 500m,
                OpeningStock: 25m,
                LowStockThreshold: 8m,
                Unit: "PCS",
                TaxRatePercent: 5m,
                HsnSacCode: "100630",
                Category: "Groceries",
                SubCategory: "Staples & Grains"),
            new BulkImportProductItem(
                Name: "Toor Dal 1kg",
                Sku: "DAL-1KG",
                SellingPrice: 160m,
                Category: "Groceries",
                SubCategory: "Staples & Grains")
        ]));

        Assert.Equal(2, result.ImportedCount);
        Assert.Equal(0, result.UpdatedCount);
        Assert.Empty(result.Errors);

        var products = await sender.Send(new SearchProductsQuery("Basmati Rice"));
        var rice = Assert.Single(products);
        Assert.Equal("Staples & Grains", rice.CategoryName);
        Assert.Equal("Groceries", rice.ParentCategoryName);
        Assert.Equal(8m, rice.LowStockThreshold);

        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        var groceryCategories = await db.Categories.Where(c => c.Name == "Groceries").ToListAsync();
        Assert.Single(groceryCategories);
    }

    [Fact]
    public async Task UpdateAndCancelPurchaseOrder_WorkAndReverseStockOnReceivedCancel()
    {
        using var scope = _provider.CreateScope();
        var sender = scope.ServiceProvider.GetRequiredService<ISender>();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();

        var slabId = (await db.TaxSlabs.FirstAsync()).Id;
        var supplier = await sender.Send(new CreateSupplierCommand("Apex Distributors", "9876500001"));
        var product = await sender.Send(new CreateProductCommand(slabId, "PO-ITEM-1", "Spark Plug", 150m, PurchasePrice: 100m, OpeningStock: 5m));

        var poId = await sender.Send(new CreatePurchaseOrderCommand(
            supplier.Id,
            [new PoLineInput(product.Id, 10m, 100m, 180m)],
            "Initial PO"));

        var updatedPo = await sender.Send(new UpdatePurchaseOrderCommand(
            poId,
            supplier.Id,
            [new PoLineInput(product.Id, 4m, 95m, 68.40m)],
            "Updated qty"));

        Assert.Equal(4m, Assert.Single(updatedPo.Items).OrderedQty);
        Assert.Equal(448.40m, updatedPo.GrandTotal);

        await sender.Send(new ReceivePurchaseOrderCommand(poId, "INV-S-1", PaymentMode.Cash, 0m));
        var prodAfterReceive = await db.Products.AsNoTracking().FirstAsync(p => p.Id == product.Id);
        Assert.Equal(9m, prodAfterReceive.CurrentStock);

        await sender.Send(new CancelPurchaseOrderCommand(poId, "Wrong vendor bill"));
        var prodAfterCancel = await db.Products.AsNoTracking().FirstAsync(p => p.Id == product.Id);
        Assert.Equal(5m, prodAfterCancel.CurrentStock);

        var cancelledPo = await db.PurchaseOrders.AsNoTracking().FirstAsync(p => p.Id == poId);
        Assert.Equal(PurchaseOrderStatus.Cancelled, cancelledPo.Status);
    }

    [Fact]
    public async Task UpdateInvoice_AndCancelHeldInvoice_WorkCorrectly()
    {
        using var scope = _provider.CreateScope();
        var sender = scope.ServiceProvider.GetRequiredService<ISender>();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();

        var slabId = (await db.TaxSlabs.FirstAsync()).Id;
        var createdProd = await sender.Send(new CreateProductCommand(slabId, "INV-EDIT-1", "Brake Pad", 200m, PurchasePrice: 120m, OpeningStock: 20m));
        var productId = createdProd.Id;
        var initialStock = createdProd.CurrentStock;

        var inv = await sender.Send(new CreateInvoiceCommand(
            Guid.NewGuid(),
            [new CreateInvoiceLineInput(productId, 3m)]));

        var updated = await sender.Send(new UpdateInvoiceCommand(
            inv.Id,
            [new CreateInvoiceLineInput(productId, 1m)],
            Notes: "Corrected qty"));

        Assert.Single(updated.Items);
        Assert.Equal(1m, updated.Items[0].Quantity);

        var prodAfterEdit = await db.Products.AsNoTracking().FirstAsync(p => p.Id == productId);
        Assert.Equal(initialStock - 1m, prodAfterEdit.CurrentStock);

        // Held invoice can also be cancelled directly
        var held = await sender.Send(new CreateInvoiceCommand(
            Guid.NewGuid(),
            [new CreateInvoiceLineInput(productId, 2m)],
            IsHold: true));

        var cn = await sender.Send(new CancelInvoiceCommand(held.Id, "Customer changed mind"));
        Assert.Equal("DISCARDED", cn.CreditNoteNumber);

        var heldEntity = await db.Invoices.AsNoTracking().FirstAsync(i => i.Id == held.Id);
        Assert.Equal(InvoiceStatus.Cancelled, heldEntity.Status);
    }

    [Fact]
    public async Task SecurityRegressions_RefreshReuse_NegativePoCost_AndPaidInvoiceUnderflow_AreBlocked()
    {
        using var scope = _provider.CreateScope();
        var sender = scope.ServiceProvider.GetRequiredService<ISender>();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();

        // 1. Refresh token reuse revokes active session tokens
        var login = await sender.Send(new LoginCommand("admin@billmate.local", "ChangeMe@123"));
        var rotated = await sender.Send(new RefreshTokenCommand(login.RefreshToken));

        // Replaying old refresh token must fail AND revoke the rotated token
        await Assert.ThrowsAsync<UnauthorizedAppException>(() => sender.Send(new RefreshTokenCommand(login.RefreshToken)));
        await Assert.ThrowsAsync<UnauthorizedAppException>(() => sender.Send(new RefreshTokenCommand(rotated.RefreshToken)));

        // 2. Negative UnitCost on PO is rejected
        var slabId = (await db.TaxSlabs.FirstAsync()).Id;
        var supplier = await sender.Send(new CreateSupplierCommand("Sec Supplier", "9876500002"));
        var prod = await sender.Send(new CreateProductCommand(slabId, "SEC-1", "Sec Item", 100m, PurchasePrice: 50m, OpeningStock: 10m));
        await Assert.ThrowsAsync<DomainException>(() =>
            sender.Send(new CreatePurchaseOrderCommand(supplier.Id, [new PoLineInput(prod.Id, 1m, -10m, 0m)])));

        // 3. Updating a paid invoice below AmountPaid is rejected
        var paidInv = await sender.Send(new CreateInvoiceCommand(
            Guid.NewGuid(),
            [new CreateInvoiceLineInput(prod.Id, 2m)],
            [new InvoicePaymentInput(PaymentMode.Cash, 200m)]));
        await Assert.ThrowsAsync<DomainException>(() =>
            sender.Send(new UpdateInvoiceCommand(paidInv.Id, [new CreateInvoiceLineInput(prod.Id, 1m)])));
    }

    [Fact]
    public async Task PurchaseOrderReceive_UpdatesPurchasePrice_CreatesExpense_AndProfitAndLossWorks()
    {
        using var scope = _provider.CreateScope();
        var sender = scope.ServiceProvider.GetRequiredService<ISender>();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();

        var slabId = (await db.TaxSlabs.FirstAsync(t => t.TotalRate == 0m)).Id;
        var supplier = await sender.Send(new CreateSupplierCommand("Electronics Vendor", "9876500099"));
        var prod = await sender.Send(new CreateProductCommand(slabId, "TV-43", "Smart TV 43", 1000m, PurchasePrice: 0m, OpeningStock: 0m));

        var poId = await sender.Send(new CreatePurchaseOrderCommand(
            supplier.Id,
            [new PoLineInput(prod.Id, 2m, 700m, 0m)]));

        await sender.Send(new ReceivePurchaseOrderCommand(poId, "V-101", PaymentMode.Cash, 1000m));

        var updatedProduct = await db.Products.AsNoTracking().FirstAsync(p => p.Id == prod.Id);
        Assert.Equal(700m, updatedProduct.PurchasePrice);
        Assert.Equal(2m, updatedProduct.CurrentStock);

        var expenses = await sender.Send(new GetExpensesQuery());
        Assert.Contains(expenses, e => e.CategoryName == "Stock Purchase" && e.Amount == 1000m);

        var customer = await sender.Send(new CreateCustomerCommand("Ramesh", "9876511122"));
        var inv = await sender.Send(new CreateInvoiceCommand(
            Guid.NewGuid(),
            [new CreateInvoiceLineInput(prod.Id, 1m, 1000m, DiscountAmount: 100m)],
            [new InvoicePaymentInput(PaymentMode.Cash, 400m)],
            CustomerId: customer.Id));

        Assert.Equal(900m, inv.GrandTotal);
        Assert.Equal(400m, inv.AmountPaid);
        Assert.Equal(500m, inv.AmountDue);

        var customers = await sender.Send(new SearchCustomersQuery("9876511122"));
        var ramesh = Assert.Single(customers);
        Assert.Equal(500m, ramesh.OutstandingBalance);

        var pnl = await sender.Send(new GetProfitAndLossQuery(DateTimeOffset.UtcNow.AddDays(-1), DateTimeOffset.UtcNow.AddDays(1)));
        Assert.True(pnl.GrossSales >= 900m);
        Assert.True(pnl.CostOfGoodsSold >= 700m);
        Assert.True(pnl.StockPurchaseExpenses >= 1000m);
    }

    [Fact]
    public async Task CreatePurchaseOrder_WithPartialPayment_UpdatesVendorPayable_AndUpdateProductChangesPrices()
    {
        using var scope = _provider.CreateScope();
        var sender = scope.ServiceProvider.GetRequiredService<ISender>();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();

        var slabId = (await db.TaxSlabs.FirstAsync(t => t.TotalRate == 0m)).Id;
        var supplier = await sender.Send(new CreateSupplierCommand("Partial Pay Vendor", "9876500088"));
        var prod = await sender.Send(new CreateProductCommand(slabId, "LED-32", "LED TV 32", 15000m, PurchasePrice: 12000m));

        var poId = await sender.Send(new CreatePurchaseOrderCommand(
            supplier.Id,
            [new PoLineInput(prod.Id, 1m, 12000m, 0m)],
            PaidAmount: 4000m,
            PaymentMode: PaymentMode.Upi));

        var vendors = await sender.Send(new GetSuppliersQuery("9876500088"));
        var vendor = Assert.Single(vendors);
        Assert.Equal(8000m, vendor.OutstandingPayable);

        var updated = await sender.Send(new UpdateProductCommand(
            prod.Id,
            slabId,
            "LED-32",
            "LED TV 32 Pro",
            16500m,
            PurchasePrice: 12500m));
        Assert.Equal(16500m, updated.SellingPrice);
        Assert.Equal(12500m, updated.PurchasePrice);
    }

    private sealed class TestCurrentUserService : ICurrentUserService, ITenantContext
    {
        private int _bypassDepth;
        public Guid? UserId { get; set; }
        public Guid? BusinessId { get; set; }
        public Guid? DeviceId => null;
        public string? IpAddress => "127.0.0.1";
        public IReadOnlyCollection<string> Permissions { get; set; } = [];
        public bool IsSuperAdmin => false;
        public bool BypassTenantFilter => _bypassDepth > 0;

        public IDisposable BeginBypass()
        {
            _bypassDepth++;
            return new BypassScope(this);
        }

        private sealed class BypassScope(TestCurrentUserService owner) : IDisposable
        {
            private bool _disposed;
            public void Dispose()
            {
                if (_disposed) return;
                _disposed = true;
                if (owner._bypassDepth > 0) owner._bypassDepth--;
            }
        }
    }
}
