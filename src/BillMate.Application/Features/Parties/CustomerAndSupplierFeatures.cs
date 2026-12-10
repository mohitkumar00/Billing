using BillMate.Application.Common.Exceptions;
using BillMate.Application.Common.Interfaces;
using BillMate.Application.Common.Security;
using BillMate.Domain.Entities;
using BillMate.Domain.Enums;
using FluentValidation;
using MediatR;
using Microsoft.EntityFrameworkCore;

namespace BillMate.Application.Features.Parties;

public sealed record CustomerDto(
    Guid Id,
    string Name,
    string Phone,
    string? Gstin,
    string? StateCode,
    PricingTier PricingTier,
    decimal CreditLimit,
    decimal OutstandingBalance,
    int LoyaltyPoints);

public sealed record CreateCustomerCommand(
    string Name,
    string Phone,
    string? Gstin = null,
    string? State = null,
    string? StateCode = null,
    decimal CreditLimit = 0m,
    PricingTier PricingTier = PricingTier.Retail) : ICommand<CustomerDto>;

public sealed record SearchCustomersQuery(string? Query = null, int Limit = 50) : IQuery<IReadOnlyList<CustomerDto>>;

[RequirePermission("invoices.create")]
public sealed record RecordCustomerPaymentCommand(
    Guid CustomerId,
    Guid? InvoiceId,
    PaymentMode PaymentMode,
    decimal Amount,
    string? ReferenceNumber = null,
    string? Notes = null) : ICommand<CustomerDto>;

public sealed record SupplierDto(Guid Id, string Name, string Phone, string? Gstin, int PaymentTermsDays, decimal OutstandingPayable);

[RequirePermission("purchases.manage")]
public sealed record GetSuppliersQuery(string? Query = null) : IQuery<IReadOnlyList<SupplierDto>>;

[RequirePermission("purchases.manage")]
public sealed record CreateSupplierCommand(
    string Name,
    string Phone,
    string? ContactPerson = null,
    string? Gstin = null,
    string? State = null,
    string? StateCode = null,
    int PaymentTermsDays = 30) : ICommand<SupplierDto>;

public sealed record PoLineInput(Guid ProductId, decimal OrderedQty, decimal UnitCost, decimal TaxAmount);

public sealed record PurchaseOrderItemDto(
    Guid ProductId,
    string ProductName,
    decimal OrderedQty,
    decimal ReceivedQty,
    decimal UnitCost,
    decimal TaxAmount,
    decimal LineTotal);

public sealed record PurchaseOrderDto(
    Guid Id,
    Guid SupplierId,
    string SupplierName,
    string PoNumber,
    string? SupplierInvoiceNo,
    PurchaseOrderStatus Status,
    DateOnly OrderDate,
    DateOnly? ReceivedDate,
    decimal TaxableAmount,
    decimal TaxTotal,
    decimal GrandTotal,
    decimal AmountPaid,
    decimal AmountDue,
    PurchasePaymentStatus PaymentStatus,
    string? Notes,
    IReadOnlyList<PurchaseOrderItemDto> Items,
    string? BillDocumentPath = null)
{
    [System.Text.Json.Serialization.JsonIgnore]
    public bool CanEdit => Status is PurchaseOrderStatus.Draft or PurchaseOrderStatus.Ordered;

    [System.Text.Json.Serialization.JsonIgnore]
    public bool CanReceive => Status is PurchaseOrderStatus.Draft or PurchaseOrderStatus.Ordered;

    [System.Text.Json.Serialization.JsonIgnore]
    public bool CanCancel => Status != PurchaseOrderStatus.Cancelled;
}

public sealed record SupplierPaymentDto(
    Guid Id,
    Guid SupplierId,
    Guid? PurchaseOrderId,
    PaymentMode PaymentMode,
    decimal Amount,
    DateTimeOffset PaidAt,
    string? ReferenceNumber,
    string? Notes);

public sealed record SupplierLedgerDto(
    SupplierDto Supplier,
    IReadOnlyList<PurchaseOrderDto> PurchaseOrders,
    IReadOnlyList<SupplierPaymentDto> Payments);

[RequirePermission("purchases.manage")]
public sealed record GetPurchaseOrdersQuery(
    Guid? SupplierId = null,
    PurchaseOrderStatus? Status = null,
    PurchasePaymentStatus? PaymentStatus = null) : IQuery<IReadOnlyList<PurchaseOrderDto>>;

[RequirePermission("purchases.manage")]
public sealed record GetSupplierLedgerQuery(Guid SupplierId) : IQuery<SupplierLedgerDto>;

[RequirePermission("purchases.manage")]
public sealed record GetPurchaseOrderBillDocumentQuery(Guid PurchaseOrderId) : IQuery<string?>;

[RequirePermission("purchases.manage")]
public sealed record CreatePurchaseOrderCommand(
    Guid SupplierId,
    IReadOnlyList<PoLineInput> Items,
    string? Notes = null,
    decimal PaidAmount = 0m,
    PaymentMode? PaymentMode = null,
    string? PaymentReference = null) : ICommand<Guid>;

[RequirePermission("purchases.manage")]
public sealed record UpdatePurchaseOrderCommand(Guid PurchaseOrderId, Guid SupplierId, IReadOnlyList<PoLineInput> Items, string? Notes = null) : ICommand<PurchaseOrderDto>;

[RequirePermission("purchases.manage")]
public sealed record CancelPurchaseOrderCommand(Guid PurchaseOrderId, string? Reason = null) : ICommand<Unit>;

[RequirePermission("purchases.manage")]
public sealed record ReceivePurchaseOrderCommand(
    Guid PurchaseOrderId,
    string? SupplierInvoiceNo = null,
    PaymentMode? PaymentMode = null,
    decimal PaidAmount = 0m,
    string? PaymentReference = null) : ICommand<Unit>;

[RequirePermission("purchases.manage")]
public sealed record RecordSupplierPaymentCommand(
    Guid SupplierId,
    Guid? PurchaseOrderId,
    PaymentMode PaymentMode,
    decimal Amount,
    string? ReferenceNumber = null,
    string? Notes = null) : ICommand<SupplierDto>;

[RequirePermission("purchases.manage")]
public sealed record AttachPoBillDocumentCommand(Guid PurchaseOrderId, string BillDocumentPath) : ICommand<Unit>;

public sealed record SupplierPaymentBody(
    Guid? PurchaseOrderId,
    PaymentMode PaymentMode,
    decimal Amount,
    string? ReferenceNumber = null,
    string? Notes = null);

public sealed class CreateCustomerValidator : AbstractValidator<CreateCustomerCommand>
{
    public CreateCustomerValidator()
    {
        RuleFor(x => x.Name).NotEmpty().MaximumLength(180);
        RuleFor(x => x.Phone).NotEmpty().MaximumLength(20);
        RuleFor(x => x.CreditLimit).GreaterThanOrEqualTo(0);
    }
}

internal sealed class PartyHandlers :
    IRequestHandler<CreateCustomerCommand, CustomerDto>,
    IRequestHandler<SearchCustomersQuery, IReadOnlyList<CustomerDto>>,
    IRequestHandler<RecordCustomerPaymentCommand, CustomerDto>,
    IRequestHandler<GetSuppliersQuery, IReadOnlyList<SupplierDto>>,
    IRequestHandler<CreateSupplierCommand, SupplierDto>,
    IRequestHandler<GetPurchaseOrdersQuery, IReadOnlyList<PurchaseOrderDto>>,
    IRequestHandler<GetSupplierLedgerQuery, SupplierLedgerDto>,
    IRequestHandler<GetPurchaseOrderBillDocumentQuery, string?>,
    IRequestHandler<CreatePurchaseOrderCommand, Guid>,
    IRequestHandler<UpdatePurchaseOrderCommand, PurchaseOrderDto>,
    IRequestHandler<CancelPurchaseOrderCommand, Unit>,
    IRequestHandler<ReceivePurchaseOrderCommand, Unit>,
    IRequestHandler<RecordSupplierPaymentCommand, SupplierDto>,
    IRequestHandler<AttachPoBillDocumentCommand, Unit>
{
    private readonly IApplicationDbContext _db;
    private readonly ICurrentUserService _currentUser;
    private readonly ISyncBroadcaster _broadcaster;

    public PartyHandlers(IApplicationDbContext db, ICurrentUserService currentUser, ISyncBroadcaster broadcaster)
    {
        _db = db;
        _currentUser = currentUser;
        _broadcaster = broadcaster;
    }

    public async Task<CustomerDto> Handle(CreateCustomerCommand request, CancellationToken ct)
    {
        var businessId = _currentUser.BusinessId ?? throw new UnauthorizedAppException("AUTH_003", "Missing business context.");
        var customer = Customer.Create(businessId, request.Name, request.Phone, request.Gstin, request.State, request.StateCode, request.CreditLimit, request.PricingTier);
        _db.Customers.Add(customer);
        await _db.SaveChangesAsync(ct);
        return Map(customer);
    }

    public async Task<IReadOnlyList<CustomerDto>> Handle(SearchCustomersQuery request, CancellationToken ct)
    {
        var businessId = _currentUser.BusinessId ?? throw new UnauthorizedAppException("AUTH_003", "Missing business context.");
        var query = _db.Customers.AsNoTracking().Where(c => c.BusinessId == businessId);

        if (!string.IsNullOrWhiteSpace(request.Query))
        {
            var term = request.Query.Trim().ToLowerInvariant();
            query = query.Where(c => c.Name.ToLower().Contains(term) || c.Phone.Contains(term) || (c.Gstin != null && c.Gstin.ToLower().Contains(term)));
        }

        var items = await query.OrderBy(c => c.Name).Take(Math.Clamp(request.Limit, 1, 200)).ToListAsync(ct);
        return items.Select(Map).ToArray();
    }

    public async Task<CustomerDto> Handle(RecordCustomerPaymentCommand request, CancellationToken ct)
    {
        var businessId = _currentUser.BusinessId ?? throw new UnauthorizedAppException("AUTH_003", "Missing business context.");
        var userId = _currentUser.UserId ?? throw new UnauthorizedAppException("AUTH_003", "Missing user context.");

        var customer = await _db.Customers.FirstOrDefaultAsync(c => c.Id == request.CustomerId && c.BusinessId == businessId, ct)
            ?? throw new NotFoundException("CRM_004", "Customer not found.");

        if (request.InvoiceId.HasValue)
        {
            var invoice = await _db.Invoices
                .Include(i => i.Payments)
                .FirstOrDefaultAsync(i => i.Id == request.InvoiceId.Value && i.BusinessId == businessId, ct)
                ?? throw new NotFoundException("BILL_001", "Invoice not found.");

            invoice.RecordPayment(userId, request.PaymentMode, request.Amount, request.ReferenceNumber, request.Notes);
        }
        else
        {
            _db.Payments.Add(Payment.Create(businessId, null, customer.Id, userId, request.PaymentMode, request.Amount, request.ReferenceNumber, request.Notes));
        }

        customer.RecordPayment(request.Amount);
        await _db.SaveChangesAsync(ct);

        await _broadcaster.BroadcastPaymentReceivedAsync(businessId, customer.Id, request.InvoiceId, request.Amount, ct);
        return Map(customer);
    }

    public async Task<IReadOnlyList<SupplierDto>> Handle(GetSuppliersQuery request, CancellationToken ct)
    {
        var businessId = _currentUser.BusinessId ?? throw new UnauthorizedAppException("AUTH_003", "Missing business context.");
        var query = _db.Suppliers.AsNoTracking().Where(s => s.BusinessId == businessId);

        if (!string.IsNullOrWhiteSpace(request.Query))
        {
            var term = request.Query.Trim().ToLowerInvariant();
            query = query.Where(s => s.Name.ToLower().Contains(term) || s.Phone.Contains(term));
        }

        var suppliers = await query
            .OrderBy(s => s.Name)
            .ToListAsync(ct);

        var unreceivedDueBySupplier = await _db.PurchaseOrders.AsNoTracking()
            .Where(p => p.BusinessId == businessId
                        && (p.Status == PurchaseOrderStatus.Draft || p.Status == PurchaseOrderStatus.Ordered)
                        && p.AmountDue > 0m)
            .GroupBy(p => p.SupplierId)
            .Select(g => new { SupplierId = g.Key, Due = g.Sum(x => x.AmountDue) })
            .ToDictionaryAsync(x => x.SupplierId, x => x.Due, ct);

        return suppliers
            .Select(s => new SupplierDto(
                s.Id,
                s.Name,
                s.Phone,
                s.Gstin,
                s.PaymentTermsDays,
                decimal.Round(s.OutstandingPayable + unreceivedDueBySupplier.GetValueOrDefault(s.Id, 0m), 2, MidpointRounding.AwayFromZero)))
            .ToList();
    }

    public async Task<SupplierDto> Handle(CreateSupplierCommand request, CancellationToken ct)
    {
        var businessId = _currentUser.BusinessId ?? throw new UnauthorizedAppException("AUTH_003", "Missing business context.");
        var supplier = Supplier.Create(businessId, request.Name, request.Phone, request.ContactPerson, request.Gstin, request.State, request.StateCode, request.PaymentTermsDays);
        _db.Suppliers.Add(supplier);
        await _db.SaveChangesAsync(ct);
        return new SupplierDto(supplier.Id, supplier.Name, supplier.Phone, supplier.Gstin, supplier.PaymentTermsDays, supplier.OutstandingPayable);
    }

    public async Task<IReadOnlyList<PurchaseOrderDto>> Handle(GetPurchaseOrdersQuery request, CancellationToken ct)
    {
        var businessId = _currentUser.BusinessId ?? throw new UnauthorizedAppException("AUTH_003", "Missing business context.");
        var query = _db.PurchaseOrders.AsNoTracking()
            .Include(p => p.Items)
            .Where(p => p.BusinessId == businessId);

        if (request.SupplierId.HasValue)
            query = query.Where(p => p.SupplierId == request.SupplierId.Value);
        if (request.Status.HasValue)
            query = query.Where(p => p.Status == request.Status.Value);
        if (request.PaymentStatus.HasValue)
            query = query.Where(p => p.PaymentStatus == request.PaymentStatus.Value);

        var pos = await query.OrderByDescending(p => p.OrderDate).ThenByDescending(p => p.CreatedAt).Take(200).ToListAsync(ct);
        var suppliers = await _db.Suppliers.AsNoTracking().Where(s => s.BusinessId == businessId).ToDictionaryAsync(s => s.Id, s => s.Name, ct);
        var productNames = await _db.Products.AsNoTracking().Where(p => p.BusinessId == businessId).ToDictionaryAsync(p => p.Id, p => p.Name, ct);

        return pos.Select(p => MapPo(p, suppliers.GetValueOrDefault(p.SupplierId, "Unknown"), productNames)).ToArray();
    }

    public async Task<SupplierLedgerDto> Handle(GetSupplierLedgerQuery request, CancellationToken ct)
    {
        var businessId = _currentUser.BusinessId ?? throw new UnauthorizedAppException("AUTH_003", "Missing business context.");
        var supplier = await _db.Suppliers.AsNoTracking()
            .FirstOrDefaultAsync(s => s.Id == request.SupplierId && s.BusinessId == businessId, ct)
            ?? throw new NotFoundException("SUP_001", "Supplier not found.");

        var pos = await _db.PurchaseOrders.AsNoTracking()
            .Include(p => p.Items)
            .Where(p => p.BusinessId == businessId && p.SupplierId == supplier.Id)
            .OrderByDescending(p => p.OrderDate)
            .ToListAsync(ct);

        var payments = await _db.SupplierPayments.AsNoTracking()
            .Where(sp => sp.BusinessId == businessId && sp.SupplierId == supplier.Id)
            .OrderByDescending(sp => sp.PaidAt)
            .Select(sp => new SupplierPaymentDto(sp.Id, sp.SupplierId, sp.PurchaseOrderId, sp.PaymentMode, sp.Amount, sp.PaidAt, sp.ReferenceNumber, sp.Notes))
            .ToListAsync(ct);

        var productNames = await _db.Products.AsNoTracking().Where(p => p.BusinessId == businessId).ToDictionaryAsync(p => p.Id, p => p.Name, ct);

        return new SupplierLedgerDto(
            new SupplierDto(supplier.Id, supplier.Name, supplier.Phone, supplier.Gstin, supplier.PaymentTermsDays, supplier.OutstandingPayable),
            pos.Select(p => MapPo(p, supplier.Name, productNames)).ToArray(),
            payments);
    }

    public async Task<string?> Handle(GetPurchaseOrderBillDocumentQuery request, CancellationToken ct)
    {
        var businessId = _currentUser.BusinessId ?? throw new UnauthorizedAppException("AUTH_003", "Missing business context.");
        return await _db.PurchaseOrders.AsNoTracking()
            .Where(p => p.Id == request.PurchaseOrderId && p.BusinessId == businessId)
            .Select(p => p.BillDocumentPath)
            .FirstOrDefaultAsync(ct);
    }

    public async Task<Guid> Handle(CreatePurchaseOrderCommand request, CancellationToken ct)
    {
        var businessId = _currentUser.BusinessId ?? throw new UnauthorizedAppException("AUTH_003", "Missing business context.");
        var userId = _currentUser.UserId ?? throw new UnauthorizedAppException("AUTH_003", "Missing user context.");
        if (request.Items.Count == 0)
            throw new Domain.Exceptions.DomainException("PO_006", "Purchase order must have at least one item.");

        var supplier = await _db.Suppliers.FirstOrDefaultAsync(s => s.Id == request.SupplierId && s.BusinessId == businessId, ct)
            ?? throw new NotFoundException("SUP_001", "Supplier not found.");

        var requestedProductIds = request.Items.Select(i => i.ProductId).Distinct().ToArray();
        var validProductCount = await _db.Products.CountAsync(p => p.BusinessId == businessId && requestedProductIds.Contains(p.Id), ct);
        if (validProductCount != requestedProductIds.Length)
            throw new NotFoundException("INV_001", "One or more products were not found.");

        await _db.AcquireBusinessInvoiceLockAsync(businessId, ct);

        var count = await _db.PurchaseOrders.IgnoreQueryFilters().CountAsync(p => p.BusinessId == businessId, ct);
        var po = PurchaseOrder.Create(businessId, request.SupplierId, $"PO-{DateTime.UtcNow:yyyy}-{count + 1:0000}", request.Notes);

        foreach (var item in request.Items)
        {
            po.AddItem(item.ProductId, item.OrderedQty, item.UnitCost, item.TaxAmount);
        }

        if (request.PaidAmount > 0m)
        {
            var payAmount = Math.Min(po.GrandTotal, request.PaidAmount);
            po.ApplyPayment(payAmount);
            _db.SupplierPayments.Add(SupplierPayment.Create(
                businessId,
                supplier.Id,
                request.PaymentMode ?? PaymentMode.Cash,
                payAmount,
                userId,
                po.Id,
                request.PaymentReference,
                $"Advance payment on {po.PoNumber}"));

            var expenseCategoryId = await EnsureStockPurchaseCategoryIdAsync(businessId, ct);
            _db.Expenses.Add(Expense.Create(
                businessId: businessId,
                expenseCategoryId: expenseCategoryId,
                createdByUserId: userId,
                amount: payAmount,
                paymentMode: request.PaymentMode ?? PaymentMode.Cash,
                description: $"Stock Purchase - {po.PoNumber} ({supplier.Name})",
                supplierId: supplier.Id));
        }

        _db.PurchaseOrders.Add(po);
        await _db.SaveChangesAsync(ct);
        return po.Id;
    }

    public async Task<PurchaseOrderDto> Handle(UpdatePurchaseOrderCommand request, CancellationToken ct)
    {
        var businessId = _currentUser.BusinessId ?? throw new UnauthorizedAppException("AUTH_003", "Missing business context.");
        if (request.Items.Count == 0)
            throw new Domain.Exceptions.DomainException("PO_006", "Purchase order must have at least one item.");

        var po = await _db.PurchaseOrders
            .Include(p => p.Items)
            .FirstOrDefaultAsync(p => p.Id == request.PurchaseOrderId && p.BusinessId == businessId, ct)
            ?? throw new NotFoundException("PO_004", "Purchase order not found.");

        var supplier = await _db.Suppliers.AsNoTracking()
            .FirstOrDefaultAsync(s => s.Id == request.SupplierId && s.BusinessId == businessId, ct)
            ?? throw new NotFoundException("SUP_001", "Supplier not found.");

        var requestedProductIds = request.Items.Select(i => i.ProductId).Distinct().ToArray();
        var productNames = await _db.Products.AsNoTracking()
            .Where(p => p.BusinessId == businessId && requestedProductIds.Contains(p.Id))
            .ToDictionaryAsync(p => p.Id, p => p.Name, ct);
        if (productNames.Count != requestedProductIds.Length)
            throw new NotFoundException("INV_001", "One or more products were not found.");

        _db.PurchaseOrderItems.RemoveRange(po.Items);
        po.UpdateDetails(request.SupplierId, request.Notes);

        foreach (var item in request.Items)
        {
            var added = po.AddItem(item.ProductId, item.OrderedQty, item.UnitCost, item.TaxAmount);
            _db.PurchaseOrderItems.Add(added);
        }

        await _db.SaveChangesAsync(ct);
        return MapPo(po, supplier.Name, productNames);
    }

    public async Task<Unit> Handle(CancelPurchaseOrderCommand request, CancellationToken ct)
    {
        var businessId = _currentUser.BusinessId ?? throw new UnauthorizedAppException("AUTH_003", "Missing business context.");
        var userId = _currentUser.UserId ?? throw new UnauthorizedAppException("AUTH_003", "Missing user context.");

        await _db.AcquireBusinessInvoiceLockAsync(businessId, ct);

        var po = await _db.PurchaseOrders
            .Include(p => p.Items)
            .FirstOrDefaultAsync(p => p.Id == request.PurchaseOrderId && p.BusinessId == businessId, ct)
            ?? throw new NotFoundException("PO_004", "Purchase order not found.");

        if (po.Status == PurchaseOrderStatus.Received)
        {
            var supplier = await _db.Suppliers.FirstOrDefaultAsync(s => s.Id == po.SupplierId && s.BusinessId == businessId, ct);
            if (supplier is not null && po.AmountDue > 0m)
            {
                supplier.ReversePayable(po.AmountDue);
            }

            var productIds = po.Items.Select(i => i.ProductId).Distinct().ToArray();
            var products = await _db.Products.Where(p => p.BusinessId == businessId && productIds.Contains(p.Id)).ToDictionaryAsync(p => p.Id, ct);

            foreach (var item in po.Items)
            {
                var qtyToReverse = item.ReceivedQty > 0m ? item.ReceivedQty : item.OrderedQty;
                if (qtyToReverse > 0m && products.TryGetValue(item.ProductId, out var product) && !product.IsService)
                {
                    var balanceAfter = product.DeductStock(qtyToReverse);
                    _db.StockMovements.Add(StockMovement.Create(
                        businessId, product.Id, StockMovementType.AdjustmentRemove, -qtyToReverse, balanceAfter, userId,
                        "PURCHASE_CANCEL", po.Id, string.IsNullOrWhiteSpace(request.Reason) ? $"Cancelled {po.PoNumber}" : request.Reason.Trim()));
                }
            }
        }

        po.Cancel();
        await _db.SaveChangesAsync(ct);
        return Unit.Value;
    }

    public async Task<Unit> Handle(ReceivePurchaseOrderCommand request, CancellationToken ct)
    {
        var businessId = _currentUser.BusinessId ?? throw new UnauthorizedAppException("AUTH_003", "Missing business context.");
        var userId = _currentUser.UserId ?? throw new UnauthorizedAppException("AUTH_003", "Missing user context.");

        await _db.AcquireBusinessInvoiceLockAsync(businessId, ct);

        var po = await _db.PurchaseOrders
            .Include(p => p.Items)
            .FirstOrDefaultAsync(p => p.Id == request.PurchaseOrderId && p.BusinessId == businessId, ct)
            ?? throw new NotFoundException("PO_004", "Purchase order not found.");

        var supplier = await _db.Suppliers.FirstOrDefaultAsync(s => s.Id == po.SupplierId && s.BusinessId == businessId, ct)
            ?? throw new NotFoundException("SUP_001", "Supplier not found.");

        var unbilledPayable = po.AmountDue;
        po.MarkReceived(request.SupplierInvoiceNo);
        supplier.AddPayable(unbilledPayable);

        if (request.PaidAmount > 0m)
        {
            var payAmount = Math.Min(po.AmountDue, request.PaidAmount);
            if (payAmount > 0m)
            {
                po.ApplyPayment(payAmount);
                supplier.RecordPayment(payAmount);
                _db.SupplierPayments.Add(SupplierPayment.Create(
                    businessId,
                    supplier.Id,
                    request.PaymentMode ?? PaymentMode.Cash,
                    payAmount,
                    userId,
                    po.Id,
                    request.PaymentReference,
                    $"Payment on GRN {po.PoNumber}"));

                var expenseCategoryId = await EnsureStockPurchaseCategoryIdAsync(businessId, ct);
                _db.Expenses.Add(Expense.Create(
                    businessId: businessId,
                    expenseCategoryId: expenseCategoryId,
                    createdByUserId: userId,
                    amount: payAmount,
                    paymentMode: request.PaymentMode ?? PaymentMode.Cash,
                    description: $"Stock Purchase - {po.PoNumber} ({supplier.Name})",
                    supplierId: supplier.Id));
            }
        }

        var productIds = po.Items.Select(i => i.ProductId).Distinct().ToArray();
        var products = await _db.Products.Where(p => p.BusinessId == businessId && productIds.Contains(p.Id)).ToDictionaryAsync(p => p.Id, ct);

        foreach (var item in po.Items)
        {
            item.SetReceivedQuantity(item.OrderedQty);
            if (products.TryGetValue(item.ProductId, out var product))
            {
                if (item.UnitCost > 0m)
                {
                    product.UpdatePurchasePrice(item.UnitCost);
                }

                if (!product.IsService)
                {
                    var balanceAfter = product.AddStock(item.OrderedQty);
                    _db.StockMovements.Add(StockMovement.Create(
                        businessId, product.Id, StockMovementType.Purchase, item.OrderedQty, balanceAfter, userId, "PURCHASE_ORDER", po.Id, $"GRN {po.PoNumber}"));
                }
            }
        }

        await _db.SaveChangesAsync(ct);
        return Unit.Value;
    }

    public async Task<SupplierDto> Handle(RecordSupplierPaymentCommand request, CancellationToken ct)
    {
        var businessId = _currentUser.BusinessId ?? throw new UnauthorizedAppException("AUTH_003", "Missing business context.");
        var userId = _currentUser.UserId ?? throw new UnauthorizedAppException("AUTH_003", "Missing user context.");

        var supplier = await _db.Suppliers.FirstOrDefaultAsync(s => s.Id == request.SupplierId && s.BusinessId == businessId, ct)
            ?? throw new NotFoundException("SUP_001", "Supplier not found.");

        if (request.PurchaseOrderId.HasValue)
        {
            var po = await _db.PurchaseOrders.FirstOrDefaultAsync(p => p.Id == request.PurchaseOrderId.Value && p.SupplierId == supplier.Id && p.BusinessId == businessId, ct)
                ?? throw new NotFoundException("PO_004", "Purchase order not found.");
            po.ApplyPayment(request.Amount);
        }

        supplier.RecordPayment(request.Amount);
        _db.SupplierPayments.Add(SupplierPayment.Create(
            businessId,
            supplier.Id,
            request.PaymentMode,
            request.Amount,
            userId,
            request.PurchaseOrderId,
            request.ReferenceNumber,
            request.Notes));

        var expenseCategoryId = await EnsureStockPurchaseCategoryIdAsync(businessId, ct);
        _db.Expenses.Add(Expense.Create(
            businessId: businessId,
            expenseCategoryId: expenseCategoryId,
            createdByUserId: userId,
            amount: request.Amount,
            paymentMode: request.PaymentMode,
            description: $"Vendor Payment - {supplier.Name}",
            supplierId: supplier.Id));

        await _db.SaveChangesAsync(ct);
        return new SupplierDto(supplier.Id, supplier.Name, supplier.Phone, supplier.Gstin, supplier.PaymentTermsDays, supplier.OutstandingPayable);
    }

    private async Task<Guid> EnsureStockPurchaseCategoryIdAsync(Guid businessId, CancellationToken ct)
    {
        const string categoryName = "Stock Purchase";
        var existing = await _db.ExpenseCategories
            .FirstOrDefaultAsync(c => c.BusinessId == businessId && c.Name.ToLower() == categoryName.ToLower(), ct);
        if (existing is not null)
            return existing.Id;

        var created = ExpenseCategory.Create(businessId, categoryName, "Inventory and vendor stock purchases");
        _db.ExpenseCategories.Add(created);
        return created.Id;
    }

    public async Task<Unit> Handle(AttachPoBillDocumentCommand request, CancellationToken ct)
    {
        var businessId = _currentUser.BusinessId ?? throw new UnauthorizedAppException("AUTH_003", "Missing business context.");
        var po = await _db.PurchaseOrders.FirstOrDefaultAsync(p => p.Id == request.PurchaseOrderId && p.BusinessId == businessId, ct)
            ?? throw new NotFoundException("PO_004", "Purchase order not found.");

        po.SetBillDocument(request.BillDocumentPath);
        await _db.SaveChangesAsync(ct);
        return Unit.Value;
    }

    private static PurchaseOrderDto MapPo(PurchaseOrder p, string supplierName, IReadOnlyDictionary<Guid, string> productNames) => new(
        p.Id,
        p.SupplierId,
        supplierName,
        p.PoNumber,
        p.SupplierInvoiceNo,
        p.Status,
        p.OrderDate,
        p.ReceivedDate,
        p.TaxableAmount,
        p.TaxTotal,
        p.GrandTotal,
        p.AmountPaid,
        p.AmountDue,
        p.PaymentStatus,
        p.Notes,
        p.Items.Select(i => new PurchaseOrderItemDto(
            i.ProductId,
            productNames.GetValueOrDefault(i.ProductId, "Item"),
            i.OrderedQty,
            i.ReceivedQty,
            i.UnitCost,
            i.TaxAmount,
            i.LineTotal)).ToArray(),
        p.BillDocumentPath);

    private static CustomerDto Map(Customer c) => new(
        c.Id, c.Name, c.Phone, c.Gstin, c.StateCode, c.PricingTier, c.CreditLimit, c.OutstandingBalance, c.LoyaltyPoints);
}
