using System.Text.Json;
using System.Text.Json.Serialization;
using BillMate.Application.Common.Interfaces;
using BillMate.Application.Features.Auth;
using BillMate.Application.Features.Categories;
using BillMate.Application.Features.Expenses;
using BillMate.Application.Features.Invoices;
using BillMate.Application.Features.Parties;
using BillMate.Application.Features.Products;
using BillMate.Application.Features.Reports;
using BillMate.Application.Features.SuperAdmin;
using BillMate.Application.Features.Sync;
using BillMate.Domain.Enums;
using MediatR;

namespace BillMate.Api.Endpoints;

public static class ApiEndpoints
{
    public static IEndpointRouteBuilder MapBillMateApiV1(this IEndpointRouteBuilder app)
    {
        var v1 = app.MapGroup("/api/v1");

        // 1. Auth (Rate limited at 10 req/min per IP)
        var auth = v1.MapGroup("/auth").RequireRateLimiting("AuthRateLimit");
        auth.MapPost("/login", async (LoginCommand cmd, ISender sender, CancellationToken ct) =>
            Results.Ok(await sender.Send(cmd, ct)));
        auth.MapPost("/login/pin", async (PinLoginCommand cmd, ISender sender, CancellationToken ct) =>
            Results.Ok(await sender.Send(cmd, ct)));
        auth.MapPost("/refresh", async (RefreshTokenCommand cmd, ISender sender, CancellationToken ct) =>
            Results.Ok(await sender.Send(cmd, ct)));
        auth.MapPost("/logout", async (LogoutCommand cmd, ISender sender, CancellationToken ct) =>
        {
            await sender.Send(cmd, ct);
            return Results.NoContent();
        });
        auth.MapPost("/superadmin/login", async (SuperAdminLoginCommand cmd, ISender sender, CancellationToken ct) =>
            Results.Ok(await sender.Send(cmd, ct)));

        // 2. Protected API groups
        var secured = v1.MapGroup(string.Empty).RequireAuthorization("TenantUser");
        secured.MapGet("/auth/users", async (ISender sender, CancellationToken ct) =>
            Results.Ok(await sender.Send(new GetShopUsersQuery(), ct)));
        secured.MapPost("/auth/users", async (CreateStaffCommand cmd, ISender sender, CancellationToken ct) =>
        {
            var created = await sender.Send(cmd, ct);
            return Results.Created($"/api/v1/auth/users/{created.Id}", created);
        });
        secured.MapPut("/auth/users/{id:guid}", async (Guid id, UpdateStaffBody body, ISender sender, CancellationToken ct) =>
            Results.Ok(await sender.Send(new UpdateStaffCommand(id, body.FullName, body.RoleName, body.IsActive, body.Pin), ct)));

        // Super Admin endpoints
        var superAdmin = v1.MapGroup("/superadmin").RequireAuthorization("SuperAdmin");
        superAdmin.MapGet("/shops", async (string? search, BusinessStatus? status, int? expiringWithinDays, ISender sender, CancellationToken ct) =>
            Results.Ok(await sender.Send(new GetShopsQuery(search, status, expiringWithinDays), ct)));
        superAdmin.MapGet("/shops/{id:guid}", async (Guid id, ISender sender, CancellationToken ct) =>
            Results.Ok(await sender.Send(new GetShopDetailQuery(id), ct)));
        superAdmin.MapPost("/shops", async (OnboardShopCommand cmd, ISender sender, CancellationToken ct) =>
        {
            var created = await sender.Send(cmd, ct);
            return Results.Created($"/api/v1/superadmin/shops/{created.Id}", created);
        });
        superAdmin.MapPut("/shops/{id:guid}", async (Guid id, UpdateShopProfileBody body, ISender sender, CancellationToken ct) =>
            Results.Ok(await sender.Send(new UpdateShopProfileCommand(
                id,
                body.Name,
                body.AddressLine1,
                body.City,
                body.State,
                body.StateCode,
                body.Pincode,
                body.Phone,
                body.Gstin,
                body.IsComposition,
                body.BusinessType,
                body.InvoicePrefix,
                body.BranchLabel,
                body.PlanName,
                body.BillingCycle,
                body.SubscriptionAmount,
                body.NextBillingDate), ct)));
        superAdmin.MapPatch("/shops/{id:guid}/status", async (Guid id, UpdateShopStatusBody body, ISender sender, CancellationToken ct) =>
            Results.Ok(await sender.Send(new UpdateShopStatusCommand(id, body.Status, body.SubscriptionExpiresAt, body.ApplyToBranches), ct)));
        superAdmin.MapPost("/shops/{id:guid}/reset-admin", async (Guid id, ResetShopAdminBody body, ISender sender, CancellationToken ct) =>
        {
            await sender.Send(new ResetShopAdminCredentialsCommand(id, body.NewPassword, body.NewPin), ct);
            return Results.NoContent();
        });
        superAdmin.MapPost("/shops/{id:guid}/users/{userId:guid}/toggle-active", async (Guid id, Guid userId, ToggleShopUserActiveBody body, ISender sender, CancellationToken ct) =>
        {
            await sender.Send(new ToggleShopUserActiveCommand(id, userId, body.IsActive), ct);
            return Results.NoContent();
        });
        superAdmin.MapGet("/audit-logs", async (Guid? businessId, string? search, int? limit, ISender sender, CancellationToken ct) =>
            Results.Ok(await sender.Send(new GetSuperAdminAuditLogsQuery(businessId, search, limit ?? 100), ct)));
        superAdmin.MapGet("/payments", async (Guid? businessId, SubscriptionPaymentStatus? status, string? search, ISender sender, CancellationToken ct) =>
            Results.Ok(await sender.Send(new GetSubscriptionPaymentsQuery(businessId, status, search), ct)));
        superAdmin.MapPost("/payments", async (CreateSubscriptionPaymentCommand cmd, ISender sender, CancellationToken ct) =>
        {
            var created = await sender.Send(cmd, ct);
            return Results.Created($"/api/v1/superadmin/payments/{created.Id}", created);
        });
        superAdmin.MapPost("/payments/{paymentId:guid}/collect", async (Guid paymentId, CollectSubscriptionPaymentBody body, ISender sender, CancellationToken ct) =>
            Results.Ok(await sender.Send(new CollectSubscriptionPaymentCommand(
                paymentId,
                body.PaymentMode,
                body.ReferenceNumber,
                body.PaidAt,
                body.ExtendSubscription,
                body.NewSubscriptionExpiresAt,
                body.ScheduleNextCycle,
                body.Notes), ct)));
        superAdmin.MapDelete("/payments/{paymentId:guid}", async (Guid paymentId, string? notes, ISender sender, CancellationToken ct) =>
        {
            await sender.Send(new CancelSubscriptionPaymentCommand(paymentId, notes), ct);
            return Results.NoContent();
        });

        // Categories (Hierarchical)
        var categories = secured.MapGroup("/categories");
        categories.MapGet("/", async (ISender sender, CancellationToken ct) =>
            Results.Ok(await sender.Send(new GetCategoriesQuery(), ct)));
        categories.MapPost("/", async (CreateCategoryCommand cmd, ISender sender, CancellationToken ct) =>
        {
            var created = await sender.Send(cmd, ct);
            return Results.Created($"/api/v1/categories/{created.Id}", created);
        });
        categories.MapPut("/{id:guid}", async (Guid id, UpdateCategoryBody body, ISender sender, CancellationToken ct) =>
            Results.Ok(await sender.Send(new UpdateCategoryCommand(id, body.Name, body.ParentId, body.SortOrder), ct)));
        categories.MapDelete("/{id:guid}", async (Guid id, ISender sender, CancellationToken ct) =>
        {
            await sender.Send(new DeleteCategoryCommand(id), ct);
            return Results.NoContent();
        });

        // Products & Inventory
        var products = secured.MapGroup("/products");
        products.MapGet("/tax-slabs", async (ISender sender, CancellationToken ct) =>
            Results.Ok(await sender.Send(new GetTaxSlabsQuery(), ct)));
        products.MapGet("/search", async (string? q, int? limit, Guid? categoryId, ISender sender, CancellationToken ct) =>
            Results.Ok(await sender.Send(new SearchProductsQuery(q, limit ?? 50, categoryId), ct)));
        products.MapGet("/low-stock", async (ISender sender, CancellationToken ct) =>
            Results.Ok(await sender.Send(new GetLowStockProductsQuery(), ct)));
        products.MapPost("/", async (CreateProductCommand cmd, ISender sender, CancellationToken ct) =>
        {
            var created = await sender.Send(cmd, ct);
            return Results.Created($"/api/v1/products/{created.Id}", created);
        });
        products.MapPut("/{id:guid}", async (Guid id, UpdateProductBody body, ISender sender, CancellationToken ct) =>
            Results.Ok(await sender.Send(new UpdateProductCommand(
                id,
                body.TaxSlabId,
                body.Sku,
                body.Name,
                body.SellingPrice,
                body.PurchasePrice,
                body.Mrp,
                body.LowStockThreshold,
                body.Unit,
                body.Barcode,
                body.HsnSacCode,
                body.IsService,
                body.IsTaxInclusive,
                body.CategoryId), ct)));
        products.MapPut("/{id:guid}/category", async (Guid id, UpdateProductCategoryBody body, ISender sender, CancellationToken ct) =>
            Results.Ok(await sender.Send(new UpdateProductCategoryCommand(id, body.CategoryId), ct)));
        products.MapPost("/{id:guid}/stock-adjust", async (Guid id, BillMate.Application.Features.Products.StockAdjustBody body, ISender sender, CancellationToken ct) =>
            Results.Ok(await sender.Send(new AdjustStockCommand(id, body.QuantityDelta, body.Reason), ct)));
        products.MapPost("/bulk-import", async (BulkImportProductsCommand cmd, ISender sender, CancellationToken ct) =>
            Results.Ok(await sender.Send(cmd, ct)));

        // Invoices & Credit Notes
        var invoices = secured.MapGroup("/invoices");
        invoices.MapPost("/", async (CreateInvoiceCommand cmd, ISender sender, CancellationToken ct) =>
        {
            var invoice = await sender.Send(cmd, ct);
            return Results.Created($"/api/v1/invoices/{invoice.Id}", invoice);
        });
        invoices.MapGet("/", async (DateTimeOffset? from, DateTimeOffset? to, InvoiceStatus? status, int? page, int? pageSize, ISender sender, CancellationToken ct) =>
            Results.Ok(await sender.Send(new GetInvoicesQuery(from, to, status, page ?? 1, pageSize ?? 50), ct)));
        invoices.MapGet("/{id:guid}", async (Guid id, ISender sender, CancellationToken ct) =>
            Results.Ok(await sender.Send(new GetInvoiceByIdQuery(id), ct)));
        invoices.MapPut("/{id:guid}", async (Guid id, UpdateInvoiceBody body, ISender sender, CancellationToken ct) =>
            Results.Ok(await sender.Send(new UpdateInvoiceCommand(id, body.Items, body.CustomerId, body.PlaceOfSupplyCode, body.Notes), ct)));
        invoices.MapPost("/{id:guid}/cancel", async (Guid id, CancelInvoiceBody body, ISender sender, CancellationToken ct) =>
            Results.Ok(await sender.Send(new CancelInvoiceCommand(id, body.Reason), ct)));
        invoices.MapPost("/{id:guid}/convert-to-invoice", async (Guid id, ISender sender, CancellationToken ct) =>
        {
            var converted = await sender.Send(new ConvertQuotationToInvoiceCommand(id), ct);
            return Results.Created($"/api/v1/invoices/{converted.Id}", converted);
        });
        invoices.MapGet("/{id:guid}/pdf", async (Guid id, InvoicePageFormat? format, ISender sender, CancellationToken ct) =>
        {
            var pdf = await sender.Send(new GetInvoicePdfQuery(id, format ?? InvoicePageFormat.A4), ct);
            return Results.File(pdf.Content, pdf.ContentType, pdf.FileName);
        });
        invoices.MapGet("/{id:guid}/escpos", async (Guid id, int? width, bool? openDrawer, ISender sender, CancellationToken ct) =>
        {
            var bytes = await sender.Send(new GetThermalReceiptBytesQuery(id, width ?? 80, openDrawer ?? false), ct);
            return Results.File(bytes, "application/octet-stream", $"receipt_{id:N}.bin");
        });

        // Customers, Suppliers & Purchase Orders
        var customers = secured.MapGroup("/customers");
        customers.MapGet("/", async (string? q, int? limit, ISender sender, CancellationToken ct) =>
            Results.Ok(await sender.Send(new SearchCustomersQuery(q, limit ?? 50), ct)));
        customers.MapPost("/", async (CreateCustomerCommand cmd, ISender sender, CancellationToken ct) =>
        {
            var created = await sender.Send(cmd, ct);
            return Results.Created($"/api/v1/customers/{created.Id}", created);
        });
        customers.MapPost("/{id:guid}/payments", async (Guid id, CustomerPaymentBody body, ISender sender, CancellationToken ct) =>
            Results.Ok(await sender.Send(new RecordCustomerPaymentCommand(id, body.InvoiceId, body.PaymentMode, body.Amount, body.ReferenceNumber, body.Notes), ct)));

        var suppliers = secured.MapGroup("/suppliers");
        suppliers.MapGet("/", async (string? q, ISender sender, CancellationToken ct) =>
            Results.Ok(await sender.Send(new GetSuppliersQuery(q), ct)));
        suppliers.MapPost("/", async (CreateSupplierCommand cmd, ISender sender, CancellationToken ct) =>
        {
            var created = await sender.Send(cmd, ct);
            return Results.Created($"/api/v1/suppliers/{created.Id}", created);
        });
        suppliers.MapGet("/{id:guid}/ledger", async (Guid id, ISender sender, CancellationToken ct) =>
            Results.Ok(await sender.Send(new GetSupplierLedgerQuery(id), ct)));
        suppliers.MapPost("/{id:guid}/payments", async (Guid id, SupplierPaymentBody body, ISender sender, CancellationToken ct) =>
            Results.Ok(await sender.Send(new RecordSupplierPaymentCommand(id, body.PurchaseOrderId, body.PaymentMode, body.Amount, body.ReferenceNumber, body.Notes), ct)));

        var po = secured.MapGroup("/purchase-orders");
        po.MapGet("/", async (Guid? supplierId, PurchaseOrderStatus? status, PurchasePaymentStatus? paymentStatus, ISender sender, CancellationToken ct) =>
            Results.Ok(await sender.Send(new GetPurchaseOrdersQuery(supplierId, status, paymentStatus), ct)));
        po.MapPost("/", async (CreatePurchaseOrderCommand cmd, ISender sender, CancellationToken ct) =>
        {
            var id = await sender.Send(cmd, ct);
            return Results.Created($"/api/v1/purchase-orders/{id}", new { id });
        });
        po.MapPut("/{id:guid}", async (Guid id, UpdatePoBody body, ISender sender, CancellationToken ct) =>
            Results.Ok(await sender.Send(new UpdatePurchaseOrderCommand(id, body.SupplierId, body.Items, body.Notes), ct)));
        po.MapPost("/{id:guid}/cancel", async (Guid id, CancelPoBody? body, ISender sender, CancellationToken ct) =>
        {
            await sender.Send(new CancelPurchaseOrderCommand(id, body?.Reason), ct);
            return Results.NoContent();
        });
        po.MapPost("/scan-bill", async (IFormFile file, ISender sender, CancellationToken ct) =>
        {
            if (file is null || file.Length == 0)
                return Results.BadRequest(new { error = "Empty file." });
            if (file.Length > 10 * 1024 * 1024)
                return Results.BadRequest(new { error = "File exceeds 10 MB limit." });

            var ext = Path.GetExtension(file.FileName).ToLowerInvariant();
            if (ext is not (".pdf" or ".png" or ".jpg" or ".jpeg" or ".webp"))
                return Results.BadRequest(new { error = "Only PDF, PNG, JPG, or WEBP files are allowed." });

            await using var stream = file.OpenReadStream();
            var result = await sender.Send(new ScanPurchaseBillCommand(stream, file.FileName, file.ContentType), ct);
            return Results.Ok(result);
        }).DisableAntiforgery();
        po.MapPost("/{id:guid}/receive", async (Guid id, ReceivePoBody? body, ISender sender, CancellationToken ct) =>
        {
            await sender.Send(new ReceivePurchaseOrderCommand(id, body?.SupplierInvoiceNo, body?.PaymentMode, body?.PaidAmount ?? 0m, body?.PaymentReference), ct);
            return Results.NoContent();
        });
        po.MapPost("/{id:guid}/bill-document", async (Guid id, IFormFile file, ICurrentUserService currentUser, ISender sender, CancellationToken ct) =>
        {
            var businessId = currentUser.BusinessId;
            if (!businessId.HasValue) return Results.Unauthorized();
            if (!currentUser.Permissions.Contains("purchases.manage", StringComparer.OrdinalIgnoreCase))
                return Results.Forbid();
            if (file is null || file.Length == 0) return Results.BadRequest(new { error = "Empty file." });
            if (file.Length > 10 * 1024 * 1024) return Results.BadRequest(new { error = "File exceeds 10 MB limit." });

            var ext = Path.GetExtension(file.FileName).ToLowerInvariant();
            if (ext is not (".pdf" or ".png" or ".jpg" or ".jpeg" or ".webp"))
                return Results.BadRequest(new { error = "Only PDF, PNG, JPG, or WEBP files are allowed." });

            // Validate PO exists for this tenant before touching disk
            var existingPos = await sender.Send(new GetPurchaseOrdersQuery(), ct);
            if (!existingPos.Any(p => p.Id == id))
                return Results.NotFound();

            // Validate magic bytes
            await using var readStream = file.OpenReadStream();
            var header = new byte[12];
            var bytesRead = await readStream.ReadAsync(header.AsMemory(0, header.Length), ct);
            if (!HasValidBillMagicBytes(ext, header.AsSpan(0, bytesRead)))
                return Results.BadRequest(new { error = "File content does not match the declared file type." });
            readStream.Position = 0;

            var uploadRoot = Path.Combine(AppContext.BaseDirectory, "Uploads", "PurchaseBills", businessId.Value.ToString("N"));
            Directory.CreateDirectory(uploadRoot);
            var safeFileName = $"{id:N}{ext}";
            var fullPath = Path.Combine(uploadRoot, safeFileName);
            await using (var fs = File.Create(fullPath))
            {
                await readStream.CopyToAsync(fs, ct);
            }

            var relativePath = Path.Combine(businessId.Value.ToString("N"), safeFileName);
            await sender.Send(new AttachPoBillDocumentCommand(id, relativePath), ct);
            return Results.Ok(new { billDocumentPath = relativePath });
        }).DisableAntiforgery();
        po.MapGet("/{id:guid}/bill-document", async (Guid id, ICurrentUserService currentUser, ISender sender, CancellationToken ct) =>
        {
            var businessId = currentUser.BusinessId;
            if (!businessId.HasValue) return Results.Unauthorized();

            var billDocPath = await sender.Send(new GetPurchaseOrderBillDocumentQuery(id), ct);
            if (string.IsNullOrWhiteSpace(billDocPath))
                return Results.NotFound();

            var uploadRoot = Path.GetFullPath(Path.Combine(AppContext.BaseDirectory, "Uploads", "PurchaseBills"));
            var fullPath = Path.GetFullPath(Path.Combine(uploadRoot, billDocPath));
            if (!fullPath.StartsWith(Path.GetFullPath(uploadRoot), StringComparison.OrdinalIgnoreCase) || !File.Exists(fullPath))
                return Results.NotFound();

            var ext = Path.GetExtension(fullPath).ToLowerInvariant();
            var contentType = ext switch
            {
                ".pdf" => "application/pdf",
                ".png" => "image/png",
                ".webp" => "image/webp",
                _ => "image/jpeg"
            };
            return Results.File(fullPath, contentType, Path.GetFileName(fullPath));
        });

        // Reports & Tally XML
        var reports = secured.MapGroup("/reports");
        reports.MapGet("/sales-summary", async (DateTimeOffset from, DateTimeOffset to, ISender sender, CancellationToken ct) =>
            Results.Ok(await sender.Send(new GetSalesSummaryQuery(from, to), ct)));
        reports.MapGet("/gstr1", async (DateTimeOffset from, DateTimeOffset to, ISender sender, CancellationToken ct) =>
            Results.Ok(await sender.Send(new GetGstr1ReportQuery(from, to), ct)));
        reports.MapGet("/gstr3b", async (DateTimeOffset from, DateTimeOffset to, ISender sender, CancellationToken ct) =>
            Results.Ok(await sender.Send(new GetGstr3bSummaryQuery(from, to), ct)));
        reports.MapGet("/day-book", async (DateOnly? date, ISender sender, CancellationToken ct) =>
        {
            var queryType = Type.GetType("BillMate.Application.Features.Reports.GetDayBookQuery, BillMate.Application");
            if (queryType is null)
                return Results.Problem("Day book query is unavailable.", statusCode: StatusCodes.Status500InternalServerError);

            var query = Activator.CreateInstance(queryType, date ?? DateOnly.FromDateTime(DateTime.UtcNow));
            if (query is null)
                return Results.Problem("Failed to create day book query.", statusCode: StatusCodes.Status500InternalServerError);

            var result = await sender.Send(query, ct);
            return Results.Ok(result);
        });
        reports.MapGet("/tally-export", async (DateTimeOffset from, DateTimeOffset to, ISender sender, CancellationToken ct) =>
        {
            var xml = await sender.Send(new ExportTallyXmlQuery(from, to), ct);
            return Results.Content(xml, "application/xml");
        });
        reports.MapGet("/category-sales", async (DateTimeOffset from, DateTimeOffset to, Guid? parentCategoryId, ISender sender, CancellationToken ct) =>
            Results.Ok(await sender.Send(new GetCategorySalesAnalyticsQuery(from, to, parentCategoryId), ct)));
        reports.MapGet("/dead-stock", async (int? days, ISender sender, CancellationToken ct) =>
            Results.Ok(await sender.Send(new GetDeadStockReportQuery(days ?? 60), ct)));
        reports.MapGet("/profit-loss", async (DateTimeOffset from, DateTimeOffset to, ISender sender, CancellationToken ct) =>
            Results.Ok(await sender.Send(new GetProfitAndLossQuery(from, to), ct)));

        // Expenses (PRD 3.4.2)
        var expenses = secured.MapGroup("/expenses");
        expenses.MapPost("/", async (CreateExpenseCommand cmd, ISender sender, CancellationToken ct) =>
        {
            var created = await sender.Send(cmd, ct);
            return Results.Created($"/api/v1/expenses/{created.Id}", created);
        });
        expenses.MapGet("/", async (DateTimeOffset? from, DateTimeOffset? to, Guid? categoryId, ISender sender, CancellationToken ct) =>
            Results.Ok(await sender.Send(new GetExpensesQuery(from, to, categoryId), ct)));
        expenses.MapGet("/categories", async (ISender sender, CancellationToken ct) =>
            Results.Ok(await sender.Send(new GetExpenseCategoriesQuery(), ct)));
        expenses.MapPost("/categories", async (CreateExpenseCategoryCommand cmd, ISender sender, CancellationToken ct) =>
        {
            var created = await sender.Send(cmd, ct);
            return Results.Created($"/api/v1/expenses/categories/{created.Id}", created);
        });

        // Offline Sync Batch
        secured.MapPost("/sync/batch", async (ProcessOfflineSyncBatchCommand cmd, ISender sender, CancellationToken ct) =>
            Results.Ok(await sender.Send(cmd, ct)));

        return app;
    }

    public sealed record CancelInvoiceBody(string Reason);
    public sealed record UpdateInvoiceBody(IReadOnlyList<CreateInvoiceLineInput> Items, Guid? CustomerId = null, string? PlaceOfSupplyCode = null, string? Notes = null);
    public sealed record CustomerPaymentBody(Guid? InvoiceId, PaymentMode PaymentMode, decimal Amount, string? ReferenceNumber, string? Notes);
    public sealed record ReceivePoBody(string? SupplierInvoiceNo, PaymentMode? PaymentMode = null, decimal PaidAmount = 0m, string? PaymentReference = null);
    public sealed record UpdatePoBody(Guid SupplierId, IReadOnlyList<PoLineInput> Items, string? Notes = null);
    public sealed record CancelPoBody(string? Reason = null);

    private static bool HasValidBillMagicBytes(string ext, ReadOnlySpan<byte> header) => ext switch
    {
        ".pdf" => header.Length >= 4 && header[0] == 0x25 && header[1] == 0x50 && header[2] == 0x44 && header[3] == 0x46, // %PDF
        ".png" => header.Length >= 4 && header[0] == 0x89 && header[1] == 0x50 && header[2] == 0x4E && header[3] == 0x47,
        ".jpg" or ".jpeg" => header.Length >= 3 && header[0] == 0xFF && header[1] == 0xD8 && header[2] == 0xFF,
        ".webp" => header.Length >= 12 && header[0] == 0x52 && header[1] == 0x49 && header[2] == 0x46 && header[3] == 0x46 &&
                   header[8] == 0x57 && header[9] == 0x45 && header[10] == 0x42 && header[11] == 0x50,
        _ => false
    };
}
