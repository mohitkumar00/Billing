using BillMate.Application.Common.Interfaces;
using BillMate.Application.Features.Auth;
using BillMate.Application.Features.Backup;
using BillMate.Application.Features.Categories;
using BillMate.Application.Features.Expenses;
using BillMate.Application.Features.Invoices;
using BillMate.Application.Features.Parties;
using BillMate.Application.Features.Products;
using BillMate.Application.Features.Reports;
using BillMate.Application.Features.Sync;
using BillMate.Domain.Enums;
using Refit;

namespace BillMate.ClientCore.Api;

public sealed record CancelInvoiceBody(string Reason);
public sealed record UpdateInvoiceBody(IReadOnlyList<CreateInvoiceLineInput> Items, Guid? CustomerId = null, string? PlaceOfSupplyCode = null, string? Notes = null);
public sealed record UpdatePoBody(Guid SupplierId, IReadOnlyList<PoLineInput> Items, string? Notes = null);
public sealed record CancelPoBody(string? Reason = null);

public sealed record CustomerPaymentBody(
    Guid? InvoiceId,
    BillMate.Domain.Enums.PaymentMode PaymentMode,
    decimal Amount,
    string? ReferenceNumber = null,
    string? Notes = null);

public sealed record RunBackupBody(BackupTarget Target);
public sealed record RunBackupResponse(Guid BackupLogId);
public sealed record CreatePurchaseOrderResponse(Guid Id);
public sealed record ReceivePoBody(string? SupplierInvoiceNo = null, PaymentMode? PaymentMode = null, decimal PaidAmount = 0m, string? PaymentReference = null);

public interface IBillMateApi
{

    [Post("/api/v1/auth/login")]
    Task<AuthResponse> LoginAsync([Body] LoginCommand command, CancellationToken ct = default);

    [Post("/api/v1/auth/login/pin")]
    Task<AuthResponse> PinLoginAsync([Body] PinLoginCommand command, CancellationToken ct = default);

    [Post("/api/v1/auth/refresh")]
    Task<AuthResponse> RefreshTokenAsync([Body] RefreshTokenCommand command, CancellationToken ct = default);

    [Get("/api/v1/auth/users")]
    Task<IReadOnlyList<ShopUserDto>> GetShopUsersAsync(CancellationToken ct = default);

    [Get("/api/v1/categories")]
    Task<IReadOnlyList<CategoryDto>> GetCategoriesAsync(CancellationToken ct = default);

    [Post("/api/v1/categories")]
    Task<CategoryDto> CreateCategoryAsync([Body] CreateCategoryCommand command, CancellationToken ct = default);

    [Delete("/api/v1/categories/{id}")]
    Task DeleteCategoryAsync(Guid id, CancellationToken ct = default);

    [Get("/api/v1/products/tax-slabs")]
    Task<IReadOnlyList<TaxSlabDto>> GetTaxSlabsAsync(CancellationToken ct = default);

    [Get("/api/v1/products/search")]
    Task<IReadOnlyList<ProductDto>> SearchProductsAsync([Query] string? q = null, [Query] int limit = 50, [Query] Guid? categoryId = null, CancellationToken ct = default);

    [Put("/api/v1/products/{id}/category")]
    Task<ProductDto> UpdateProductCategoryAsync(Guid id, [Body] UpdateProductCategoryBody body, CancellationToken ct = default);

    [Get("/api/v1/products/low-stock")]
    Task<IReadOnlyList<ProductDto>> GetLowStockProductsAsync(CancellationToken ct = default);

    [Post("/api/v1/products")]
    Task<ProductDto> CreateProductAsync([Body] CreateProductCommand command, CancellationToken ct = default);

    [Post("/api/v1/products/{id}/stock-adjust")]
    Task<ProductDto> AdjustStockAsync(Guid id, [Body] StockAdjustBody body, CancellationToken ct = default);

    [Post("/api/v1/products/bulk-import")]
    Task<BulkImportResultDto> BulkImportProductsAsync([Body] BulkImportProductsCommand command, CancellationToken ct = default);

    [Post("/api/v1/invoices")]
    Task<InvoiceDto> CreateInvoiceAsync([Body] CreateInvoiceCommand command, CancellationToken ct = default);

    [Get("/api/v1/invoices")]
    Task<IReadOnlyList<InvoiceSummaryDto>> GetInvoicesAsync([Query] int page = 1, [Query] int pageSize = 50, CancellationToken ct = default);

    [Get("/api/v1/invoices")]
    Task<IReadOnlyList<InvoiceSummaryDto>> QueryInvoicesAsync(
        [Query(Format = "yyyy-MM-ddTHH:mm:ssZ")] DateTimeOffset? from = null,
        [Query(Format = "yyyy-MM-ddTHH:mm:ssZ")] DateTimeOffset? to = null,
        [Query] InvoiceStatus? status = null,
        [Query] int page = 1,
        [Query] int pageSize = 50,
        CancellationToken ct = default);

    [Get("/api/v1/invoices/{id}")]
    Task<InvoiceDto> GetInvoiceByIdAsync(Guid id, CancellationToken ct = default);

    [Put("/api/v1/invoices/{id}")]
    Task<InvoiceDto> UpdateInvoiceAsync(Guid id, [Body] UpdateInvoiceBody body, CancellationToken ct = default);

    [Post("/api/v1/invoices/{id}/cancel")]
    Task<CreditNoteDto> CancelInvoiceAsync(Guid id, [Body] CancelInvoiceBody body, CancellationToken ct = default);

    [Post("/api/v1/invoices/{id}/convert-to-invoice")]
    Task<InvoiceDto> ConvertQuotationToInvoiceAsync(Guid id, CancellationToken ct = default);

    [Get("/api/v1/invoices/{id}/pdf")]
    Task<HttpResponseMessage> GetInvoicePdfAsync(Guid id, [Query] InvoicePageFormat format = InvoicePageFormat.A4, CancellationToken ct = default);

    [Get("/api/v1/invoices/{id}/escpos")]
    Task<HttpResponseMessage> GetEscPosReceiptAsync(Guid id, [Query] int width = 80, [Query] bool openDrawer = false, CancellationToken ct = default);

    [Get("/api/v1/customers")]
    Task<IReadOnlyList<CustomerDto>> SearchCustomersAsync([Query] string? q = null, [Query] int limit = 50, CancellationToken ct = default);

    [Post("/api/v1/customers")]
    Task<CustomerDto> CreateCustomerAsync([Body] CreateCustomerCommand command, CancellationToken ct = default);

    [Post("/api/v1/customers/{id}/payments")]
    Task<CustomerDto> RecordCustomerPaymentAsync(Guid id, [Body] CustomerPaymentBody body, CancellationToken ct = default);

    [Get("/api/v1/suppliers")]
    Task<IReadOnlyList<SupplierDto>> GetSuppliersAsync([Query] string? q = null, CancellationToken ct = default);

    [Post("/api/v1/suppliers")]
    Task<SupplierDto> CreateSupplierAsync([Body] CreateSupplierCommand command, CancellationToken ct = default);

    [Get("/api/v1/suppliers/{id}/ledger")]
    Task<SupplierLedgerDto> GetSupplierLedgerAsync(Guid id, CancellationToken ct = default);

    [Post("/api/v1/suppliers/{id}/payments")]
    Task<SupplierDto> RecordSupplierPaymentAsync(Guid id, [Body] SupplierPaymentBody body, CancellationToken ct = default);

    [Get("/api/v1/purchase-orders")]
    Task<IReadOnlyList<PurchaseOrderDto>> GetPurchaseOrdersAsync([Query] Guid? supplierId = null, [Query] PurchaseOrderStatus? status = null, [Query] PurchasePaymentStatus? paymentStatus = null, CancellationToken ct = default);

    [Post("/api/v1/purchase-orders")]
    Task<CreatePurchaseOrderResponse> CreatePurchaseOrderAsync([Body] CreatePurchaseOrderCommand command, CancellationToken ct = default);

    [Put("/api/v1/purchase-orders/{id}")]
    Task<PurchaseOrderDto> UpdatePurchaseOrderAsync(Guid id, [Body] UpdatePoBody body, CancellationToken ct = default);

    [Post("/api/v1/purchase-orders/{id}/cancel")]
    Task CancelPurchaseOrderAsync(Guid id, [Body] CancelPoBody? body = null, CancellationToken ct = default);

    [Post("/api/v1/purchase-orders/{id}/receive")]
    Task ReceivePurchaseOrderAsync(Guid id, [Body] ReceivePoBody body, CancellationToken ct = default);

    [Multipart]
    [Post("/api/v1/purchase-orders/{id}/bill-document")]
    Task UploadPoBillDocumentAsync(Guid id, [AliasAs("file")] StreamPart file, CancellationToken ct = default);

    [Get("/api/v1/purchase-orders/{id}/bill-document")]
    Task<HttpResponseMessage> GetPoBillDocumentAsync(Guid id, CancellationToken ct = default);

    [Multipart]
    [Post("/api/v1/purchase-orders/scan-bill")]
    Task<ScannedPurchaseBillDto> ScanPurchaseBillAsync([AliasAs("file")] StreamPart file, CancellationToken ct = default);

    [Get("/api/v1/reports/sales-summary")]
    Task<SalesSummaryDto> GetSalesSummaryAsync([Query(Format = "yyyy-MM-ddTHH:mm:ssZ")] DateTimeOffset from, [Query(Format = "yyyy-MM-ddTHH:mm:ssZ")] DateTimeOffset to, CancellationToken ct = default);

    [Get("/api/v1/reports/gstr1")]
    Task<Gstr1ReportDto> GetGstr1ReportAsync([Query(Format = "yyyy-MM-ddTHH:mm:ssZ")] DateTimeOffset from, [Query(Format = "yyyy-MM-ddTHH:mm:ssZ")] DateTimeOffset to, CancellationToken ct = default);

    [Get("/api/v1/reports/gstr3b")]
    Task<Gstr3bReportDto> GetGstr3bSummaryAsync([Query(Format = "yyyy-MM-ddTHH:mm:ssZ")] DateTimeOffset from, [Query(Format = "yyyy-MM-ddTHH:mm:ssZ")] DateTimeOffset to, CancellationToken ct = default);

    [Get("/api/v1/reports/day-book")]
    Task<DayBookReportDto> GetDayBookAsync([Query] string? date = null, CancellationToken ct = default);

    [Get("/api/v1/reports/category-sales")]
    Task<IReadOnlyList<CategorySalesDto>> GetCategorySalesAsync([Query(Format = "yyyy-MM-ddTHH:mm:ssZ")] DateTimeOffset from, [Query(Format = "yyyy-MM-ddTHH:mm:ssZ")] DateTimeOffset to, [Query] Guid? parentCategoryId = null, CancellationToken ct = default);

    [Get("/api/v1/reports/dead-stock")]
    Task<IReadOnlyList<DeadStockItemDto>> GetDeadStockAsync([Query] int days = 60, CancellationToken ct = default);

    [Post("/api/v1/expenses")]
    Task<ExpenseDto> CreateExpenseAsync([Body] CreateExpenseCommand command, CancellationToken ct = default);

    [Get("/api/v1/expenses")]
    Task<IReadOnlyList<ExpenseDto>> GetExpensesAsync([Query(Format = "yyyy-MM-ddTHH:mm:ssZ")] DateTimeOffset? from = null, [Query(Format = "yyyy-MM-ddTHH:mm:ssZ")] DateTimeOffset? to = null, [Query] Guid? categoryId = null, CancellationToken ct = default);

    [Get("/api/v1/expenses/categories")]
    Task<IReadOnlyList<ExpenseCategoryDto>> GetExpenseCategoriesAsync(CancellationToken ct = default);

    [Post("/api/v1/backup/run")]
    Task<RunBackupResponse> RunBackupAsync([Body] RunBackupBody body, CancellationToken ct = default);

    [Get("/api/v1/backup/history")]
    Task<IReadOnlyList<BackupLogDto>> GetBackupHistoryAsync([Query] int limit = 30, CancellationToken ct = default);

    [Post("/api/v1/backup/restore-local")]
    Task RestoreLocalBackupAsync([Body] RestoreLocalBackupCommand command, CancellationToken ct = default);

    [Get("/api/v1/backup/drive/auth-url")]
    Task<DriveAuthUrlDto> GetDriveAuthUrlAsync([Query] string redirectUri, CancellationToken ct = default);

    [Post("/api/v1/backup/drive/complete")]
    Task CompleteDriveAuthAsync([Body] CompleteDriveAuthCommand command, CancellationToken ct = default);

    [Get("/api/v1/backup/drive/list")]
    Task<IReadOnlyList<DriveBackupFileDto>> ListDriveBackupsAsync(CancellationToken ct = default);

    [Post("/api/v1/backup/restore")]
    Task RestoreFromDriveAsync([Body] RestoreFromDriveCommand command, CancellationToken ct = default);

    [Get("/api/v1/backup/schedule")]
    Task<BackupScheduleDto> GetBackupScheduleAsync(CancellationToken ct = default);

    [Put("/api/v1/backup/schedule")]
    Task<BackupScheduleDto> UpdateBackupScheduleAsync([Body] UpdateBackupScheduleCommand command, CancellationToken ct = default);

    [Post("/api/v1/sync/batch")]
    Task<SyncBatchResult> SyncBatchAsync([Body] ProcessOfflineSyncBatchCommand command, CancellationToken ct = default);
}
