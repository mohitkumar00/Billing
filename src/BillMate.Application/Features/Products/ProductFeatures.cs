using BillMate.Application.Common.Exceptions;
using BillMate.Application.Common.Interfaces;
using BillMate.Application.Common.Security;
using BillMate.Domain.Entities;
using BillMate.Domain.Enums;
using FluentValidation;
using MediatR;
using Microsoft.EntityFrameworkCore;

namespace BillMate.Application.Features.Products;

public sealed record ProductDto(
    Guid Id,
    string Sku,
    string? Barcode,
    string Name,
    string Unit,
    string? HsnSacCode,
    Guid TaxSlabId,
    decimal GstRate,
    decimal SellingPrice,
    decimal Mrp,
    decimal CurrentStock,
    decimal LowStockThreshold,
    bool IsService,
    bool IsTaxInclusive,
    bool IsFavourite,
    int RowVersion,
    string? ImagePath = null,
    Guid? CategoryId = null,
    string? CategoryName = null,
    string? ParentCategoryName = null,
    decimal PurchasePrice = 0m);

public sealed record TaxSlabDto(
    Guid Id,
    string Name,
    decimal TotalRate,
    decimal CgstRate,
    decimal SgstRate,
    decimal IgstRate,
    bool IsDefault);

public sealed record GetTaxSlabsQuery : IQuery<IReadOnlyList<TaxSlabDto>>;

public sealed record SearchProductsQuery(string? Query = null, int Limit = 50, Guid? CategoryId = null) : IQuery<IReadOnlyList<ProductDto>>;

public sealed record GetLowStockProductsQuery : IQuery<IReadOnlyList<ProductDto>>;

[RequirePermission("products.manage")]
public sealed record CreateProductCommand(
    Guid TaxSlabId,
    string Sku,
    string Name,
    decimal SellingPrice,
    decimal PurchasePrice = 0m,
    decimal Mrp = 0m,
    decimal OpeningStock = 0m,
    decimal LowStockThreshold = 5m,
    string Unit = "PCS",
    string? Barcode = null,
    string? HsnSacCode = null,
    bool IsService = false,
    bool IsTaxInclusive = true,
    string? ImagePath = null,
    Guid? CategoryId = null) : ICommand<ProductDto>;

[RequirePermission("products.manage")]
public sealed record UpdateProductCommand(
    Guid ProductId,
    Guid TaxSlabId,
    string Sku,
    string Name,
    decimal SellingPrice,
    decimal PurchasePrice = 0m,
    decimal Mrp = 0m,
    decimal LowStockThreshold = 5m,
    string Unit = "PCS",
    string? Barcode = null,
    string? HsnSacCode = null,
    bool IsService = false,
    bool IsTaxInclusive = true,
    Guid? CategoryId = null) : ICommand<ProductDto>;

public sealed record UpdateProductBody(
    Guid TaxSlabId,
    string Sku,
    string Name,
    decimal SellingPrice,
    decimal PurchasePrice = 0m,
    decimal Mrp = 0m,
    decimal LowStockThreshold = 5m,
    string Unit = "PCS",
    string? Barcode = null,
    string? HsnSacCode = null,
    bool IsService = false,
    bool IsTaxInclusive = true,
    Guid? CategoryId = null);

[RequirePermission("products.manage")]
public sealed record UpdateProductCategoryCommand(Guid ProductId, Guid? CategoryId) : ICommand<ProductDto>;

public sealed record UpdateProductCategoryBody(Guid? CategoryId);

[RequirePermission("products.manage")]
public sealed record AdjustStockCommand(
    Guid ProductId,
    decimal QuantityDelta,
    string Reason) : ICommand<ProductDto>;

public sealed record StockAdjustBody(decimal QuantityDelta, string Reason);

public sealed record BulkImportProductItem(
    string Name,
    string? Sku = null,
    string? Barcode = null,
    decimal SellingPrice = 0m,
    decimal PurchasePrice = 0m,
    decimal Mrp = 0m,
    decimal OpeningStock = 0m,
    decimal LowStockThreshold = 5m,
    string Unit = "PCS",
    decimal TaxRatePercent = 0m,
    string? HsnSacCode = null,
    bool IsService = false,
    bool IsTaxInclusive = true,
    string? Category = null,
    string? SubCategory = null);

public sealed record BulkImportResultDto(
    int TotalProcessed,
    int ImportedCount,
    int UpdatedCount,
    IReadOnlyList<string> Errors);

[RequirePermission("products.manage")]
public sealed record BulkImportProductsCommand(IReadOnlyList<BulkImportProductItem> Items) : ICommand<BulkImportResultDto>;

public sealed class CreateProductValidator : AbstractValidator<CreateProductCommand>
{
    public CreateProductValidator()
    {
        RuleFor(x => x.TaxSlabId).NotEmpty();
        RuleFor(x => x.Sku).NotEmpty().MaximumLength(80);
        RuleFor(x => x.Name).NotEmpty().MaximumLength(200);
        RuleFor(x => x.SellingPrice).GreaterThanOrEqualTo(0);
        RuleFor(x => x.OpeningStock).GreaterThanOrEqualTo(0);
    }
}

public sealed class UpdateProductValidator : AbstractValidator<UpdateProductCommand>
{
    public UpdateProductValidator()
    {
        RuleFor(x => x.ProductId).NotEmpty();
        RuleFor(x => x.TaxSlabId).NotEmpty();
        RuleFor(x => x.Sku).NotEmpty().MaximumLength(80);
        RuleFor(x => x.Name).NotEmpty().MaximumLength(200);
        RuleFor(x => x.SellingPrice).GreaterThanOrEqualTo(0);
        RuleFor(x => x.PurchasePrice).GreaterThanOrEqualTo(0);
    }
}

public sealed class AdjustStockValidator : AbstractValidator<AdjustStockCommand>
{
    public AdjustStockValidator()
    {
        RuleFor(x => x.ProductId).NotEmpty();
        RuleFor(x => x.QuantityDelta).NotEqual(0);
        RuleFor(x => x.Reason).NotEmpty().MaximumLength(250);
    }
}

internal sealed class ProductHandlers :
    IRequestHandler<GetTaxSlabsQuery, IReadOnlyList<TaxSlabDto>>,
    IRequestHandler<SearchProductsQuery, IReadOnlyList<ProductDto>>,
    IRequestHandler<GetLowStockProductsQuery, IReadOnlyList<ProductDto>>,
    IRequestHandler<CreateProductCommand, ProductDto>,
    IRequestHandler<UpdateProductCommand, ProductDto>,
    IRequestHandler<UpdateProductCategoryCommand, ProductDto>,
    IRequestHandler<AdjustStockCommand, ProductDto>,
    IRequestHandler<BulkImportProductsCommand, BulkImportResultDto>
{
    private readonly IApplicationDbContext _db;
    private readonly ICurrentUserService _currentUser;
    private readonly ISyncBroadcaster _broadcaster;

    public ProductHandlers(IApplicationDbContext db, ICurrentUserService currentUser, ISyncBroadcaster broadcaster)
    {
        _db = db;
        _currentUser = currentUser;
        _broadcaster = broadcaster;
    }

    public async Task<IReadOnlyList<TaxSlabDto>> Handle(GetTaxSlabsQuery request, CancellationToken ct)
    {
        var businessId = _currentUser.BusinessId ?? throw new UnauthorizedAppException("AUTH_003", "Missing business context.");
        return await _db.TaxSlabs
            .AsNoTracking()
            .Where(t => t.BusinessId == businessId)
            .OrderBy(t => t.TotalRate)
            .Select(t => new TaxSlabDto(t.Id, t.Name, t.TotalRate, t.CgstRate, t.SgstRate, t.IgstRate, t.IsDefault))
            .ToArrayAsync(ct);
    }

    public async Task<IReadOnlyList<ProductDto>> Handle(SearchProductsQuery request, CancellationToken ct)
    {
        var businessId = _currentUser.BusinessId ?? throw new UnauthorizedAppException("AUTH_003", "Missing business context.");
        var query = _db.Products
            .AsNoTracking()
            .Include(p => p.TaxSlab)
            .Where(p => p.BusinessId == businessId && p.IsActive);

        var categories = await _db.Categories
            .AsNoTracking()
            .Where(c => c.BusinessId == businessId)
            .ToDictionaryAsync(c => c.Id, ct);

        if (request.CategoryId.HasValue)
        {
            var targetIds = CollectCategoryTreeIds(request.CategoryId.Value, categories.Values);
            query = query.Where(p => p.CategoryId.HasValue && targetIds.Contains(p.CategoryId.Value));
        }

        if (!string.IsNullOrWhiteSpace(request.Query))
        {
            var term = request.Query.Trim().ToLowerInvariant();
            query = query.Where(p =>
                p.Name.ToLower().Contains(term) ||
                p.Sku.ToLower().Contains(term) ||
                (p.Barcode != null && p.Barcode.ToLower().Contains(term)));
        }

        var items = await query
            .OrderByDescending(p => p.IsFavourite)
            .ThenBy(p => p.Name)
            .Take(Math.Clamp(request.Limit, 1, 200))
            .ToListAsync(ct);

        return items.Select(p => Map(p, p.TaxSlab?.TotalRate ?? 0m, categories)).ToArray();
    }

    public async Task<IReadOnlyList<ProductDto>> Handle(GetLowStockProductsQuery request, CancellationToken ct)
    {
        var businessId = _currentUser.BusinessId ?? throw new UnauthorizedAppException("AUTH_003", "Missing business context.");
        var items = await _db.Products
            .AsNoTracking()
            .Include(p => p.TaxSlab)
            .Where(p => p.BusinessId == businessId && !p.IsService && p.IsActive && p.CurrentStock <= p.LowStockThreshold)
            .OrderBy(p => p.CurrentStock)
            .ToListAsync(ct);

        return items.Select(p => Map(p)).ToArray();
    }

    public async Task<ProductDto> Handle(CreateProductCommand request, CancellationToken ct)
    {
        var businessId = _currentUser.BusinessId ?? throw new UnauthorizedAppException("AUTH_003", "Missing business context.");
        var userId = _currentUser.UserId ?? throw new UnauthorizedAppException("AUTH_003", "Missing user context.");

        var slab = await _db.TaxSlabs.FirstOrDefaultAsync(t => t.Id == request.TaxSlabId && t.BusinessId == businessId, ct)
            ?? throw new NotFoundException("TAX_001", "Tax slab not found.");

        if (request.CategoryId.HasValue)
        {
            var catExists = await _db.Categories.AnyAsync(c => c.Id == request.CategoryId.Value && c.BusinessId == businessId, ct);
            if (!catExists)
                throw new NotFoundException("CAT_001", "Category not found.");
        }

        var product = Product.Create(
            businessId: businessId,
            taxSlabId: slab.Id,
            sku: request.Sku,
            name: request.Name,
            sellingPrice: request.SellingPrice,
            purchasePrice: request.PurchasePrice,
            mrp: request.Mrp,
            openingStock: request.OpeningStock,
            lowStockThreshold: request.LowStockThreshold,
            unit: request.Unit,
            barcode: request.Barcode,
            hsnSacCode: request.HsnSacCode,
            isService: request.IsService,
            isTaxInclusive: request.IsTaxInclusive,
            imagePath: request.ImagePath,
            categoryId: request.CategoryId);

        _db.Products.Add(product);

        if (!product.IsService && request.OpeningStock > 0m)
        {
            _db.StockMovements.Add(StockMovement.Create(
                businessId,
                product.Id,
                StockMovementType.Opening,
                request.OpeningStock,
                product.CurrentStock,
                userId,
                "PRODUCT",
                product.Id,
                "Opening stock"));
        }

        await _db.SaveChangesAsync(ct);
        var categories = await _db.Categories.AsNoTracking()
            .Where(c => c.BusinessId == businessId)
            .ToDictionaryAsync(c => c.Id, ct);
        return Map(product, slab.TotalRate, categories);
    }

    public async Task<ProductDto> Handle(UpdateProductCommand request, CancellationToken ct)
    {
        var businessId = _currentUser.BusinessId ?? throw new UnauthorizedAppException("AUTH_003", "Missing business context.");
        var product = await _db.Products
            .FirstOrDefaultAsync(p => p.Id == request.ProductId && p.BusinessId == businessId, ct)
            ?? throw new NotFoundException("INV_001", "Product not found.");

        var slab = await _db.TaxSlabs.FirstOrDefaultAsync(t => t.Id == request.TaxSlabId && t.BusinessId == businessId, ct)
            ?? throw new NotFoundException("TAX_001", "Tax slab not found.");

        if (request.CategoryId.HasValue)
        {
            var catExists = await _db.Categories.AnyAsync(c => c.Id == request.CategoryId.Value && c.BusinessId == businessId, ct);
            if (!catExists)
                throw new NotFoundException("CAT_001", "Category not found.");
        }

        product.UpdateDetails(
            taxSlabId: slab.Id,
            sku: request.Sku,
            name: request.Name,
            sellingPrice: request.SellingPrice,
            purchasePrice: request.PurchasePrice,
            mrp: request.Mrp,
            lowStockThreshold: request.LowStockThreshold,
            unit: request.Unit,
            barcode: request.Barcode,
            hsnSacCode: request.HsnSacCode,
            isService: request.IsService,
            isTaxInclusive: request.IsTaxInclusive);
        product.SetCategory(request.CategoryId);

        await _db.SaveChangesAsync(ct);
        var categories = await _db.Categories.AsNoTracking()
            .Where(c => c.BusinessId == businessId)
            .ToDictionaryAsync(c => c.Id, ct);
        return Map(product, slab.TotalRate, categories);
    }

    public async Task<ProductDto> Handle(UpdateProductCategoryCommand request, CancellationToken ct)
    {
        var businessId = _currentUser.BusinessId ?? throw new UnauthorizedAppException("AUTH_003", "Missing business context.");
        var product = await _db.Products
            .Include(p => p.TaxSlab)
            .FirstOrDefaultAsync(p => p.Id == request.ProductId && p.BusinessId == businessId, ct)
            ?? throw new NotFoundException("INV_001", "Product not found.");

        if (request.CategoryId.HasValue)
        {
            var catExists = await _db.Categories.AnyAsync(c => c.Id == request.CategoryId.Value && c.BusinessId == businessId, ct);
            if (!catExists)
                throw new NotFoundException("CAT_001", "Category not found.");
        }

        product.SetCategory(request.CategoryId);
        await _db.SaveChangesAsync(ct);

        var categories = await _db.Categories.AsNoTracking()
            .Where(c => c.BusinessId == businessId)
            .ToDictionaryAsync(c => c.Id, ct);
        return Map(product, product.TaxSlab?.TotalRate ?? 0m, categories);
    }

    public async Task<ProductDto> Handle(AdjustStockCommand request, CancellationToken ct)
    {
        var businessId = _currentUser.BusinessId ?? throw new UnauthorizedAppException("AUTH_003", "Missing business context.");
        var userId = _currentUser.UserId ?? throw new UnauthorizedAppException("AUTH_003", "Missing user context.");

        var product = await _db.Products
            .Include(p => p.TaxSlab)
            .FirstOrDefaultAsync(p => p.Id == request.ProductId && p.BusinessId == businessId, ct)
            ?? throw new NotFoundException("INV_001", "Product not found.");

        var newBalance = request.QuantityDelta > 0m
            ? product.AddStock(request.QuantityDelta)
            : product.DeductStock(Math.Abs(request.QuantityDelta));

        var movementType = request.QuantityDelta > 0m
            ? StockMovementType.AdjustmentAdd
            : StockMovementType.AdjustmentRemove;

        _db.StockMovements.Add(StockMovement.Create(
            businessId,
            product.Id,
            movementType,
            request.QuantityDelta,
            newBalance,
            userId,
            "ADJUSTMENT",
            product.Id,
            request.Reason));

        await _db.SaveChangesAsync(ct);
        await _broadcaster.BroadcastStockUpdatedAsync(businessId, product.Id, null, newBalance, ct);

        return Map(product);
    }

    public async Task<BulkImportResultDto> Handle(BulkImportProductsCommand request, CancellationToken ct)
    {
        var businessId = _currentUser.BusinessId ?? throw new UnauthorizedAppException("AUTH_003", "Missing business context.");
        var userId = _currentUser.UserId ?? throw new UnauthorizedAppException("AUTH_003", "Missing user context.");

        var slabs = await _db.TaxSlabs.Where(t => t.BusinessId == businessId).ToListAsync(ct);
        var defaultSlab = slabs.FirstOrDefault(s => s.TotalRate == 0m) ?? slabs.FirstOrDefault();
        if (defaultSlab is null)
            throw new AppException("TAX_002", "No tax slabs configured for business.");

        var existingProducts = await _db.Products
            .Where(p => p.BusinessId == businessId)
            .ToListAsync(ct);

        var categories = await _db.Categories
            .Where(c => c.BusinessId == businessId)
            .ToListAsync(ct);

        Guid? ResolveCategoryId(string? categoryName, string? subCategoryName)
        {
            var catTrim = categoryName?.Trim();
            var subTrim = subCategoryName?.Trim();

            if (string.IsNullOrWhiteSpace(catTrim) && string.IsNullOrWhiteSpace(subTrim))
                return null;

            Category? parent = null;
            if (!string.IsNullOrWhiteSpace(catTrim))
            {
                parent = categories.FirstOrDefault(c =>
                    !c.ParentId.HasValue &&
                    string.Equals(c.Name, catTrim, StringComparison.OrdinalIgnoreCase));

                if (parent is null)
                {
                    parent = Category.Create(businessId, catTrim);
                    _db.Categories.Add(parent);
                    categories.Add(parent);
                }

                if (string.IsNullOrWhiteSpace(subTrim))
                    return parent.Id;
            }

            // SubCategory provided (with or without Category)
            var sub = categories.FirstOrDefault(c =>
                (parent is not null ? c.ParentId == parent.Id : c.ParentId.HasValue) &&
                string.Equals(c.Name, subTrim, StringComparison.OrdinalIgnoreCase))
                ?? (parent is null
                    ? categories.FirstOrDefault(c => string.Equals(c.Name, subTrim, StringComparison.OrdinalIgnoreCase))
                    : null);

            if (sub is null)
            {
                sub = Category.Create(businessId, subTrim!, parent?.Id);
                _db.Categories.Add(sub);
                categories.Add(sub);
            }

            return sub.Id;
        }

        int imported = 0, updated = 0;
        var errors = new List<string>();

        for (int i = 0; i < request.Items.Count; i++)
        {
            var item = request.Items[i];
            if (string.IsNullOrWhiteSpace(item.Name))
            {
                errors.Add($"Row {i + 1}: Name is required.");
                continue;
            }

            var sku = string.IsNullOrWhiteSpace(item.Sku)
                ? $"SKU-{DateTimeOffset.UtcNow.ToUnixTimeSeconds()}-{i + 1}"
                : item.Sku.Trim();

            var slab = slabs.FirstOrDefault(s => Math.Abs(s.TotalRate - item.TaxRatePercent) < 0.01m) ?? defaultSlab;
            var categoryId = ResolveCategoryId(item.Category, item.SubCategory);

            var existing = existingProducts.FirstOrDefault(p =>
                (!string.IsNullOrWhiteSpace(item.Barcode) && p.Barcode == item.Barcode) ||
                string.Equals(p.Sku, sku, StringComparison.OrdinalIgnoreCase) ||
                string.Equals(p.Name, item.Name.Trim(), StringComparison.OrdinalIgnoreCase));

            if (existing is not null)
            {
                existing.UpdateDetails(
                    existing.TaxSlabId,
                    existing.Sku,
                    item.Name.Trim(),
                    item.SellingPrice > 0 ? item.SellingPrice : existing.SellingPrice,
                    item.PurchasePrice > 0 ? item.PurchasePrice : existing.PurchasePrice,
                    item.Mrp > 0 ? item.Mrp : existing.Mrp,
                    item.LowStockThreshold > 0 ? item.LowStockThreshold : existing.LowStockThreshold,
                    string.IsNullOrWhiteSpace(item.Unit) ? existing.Unit : item.Unit,
                    string.IsNullOrWhiteSpace(item.Barcode) ? existing.Barcode : item.Barcode,
                    string.IsNullOrWhiteSpace(item.HsnSacCode) ? existing.HsnSacCode : item.HsnSacCode,
                    existing.IsService,
                    item.IsTaxInclusive);

                if (categoryId.HasValue)
                    existing.SetCategory(categoryId.Value);

                if (item.OpeningStock > 0)
                {
                    var delta = item.OpeningStock - existing.CurrentStock;
                    if (delta != 0)
                    {
                        var newBal = delta > 0 ? existing.AddStock(delta) : existing.DeductStock(Math.Abs(delta));
                        var movementType = delta > 0 ? StockMovementType.AdjustmentAdd : StockMovementType.AdjustmentRemove;
                        _db.StockMovements.Add(StockMovement.Create(
                            businessId, existing.Id, movementType, delta, newBal, userId, "IMPORT", existing.Id, "Bulk update correction"));
                    }
                }
                updated++;
            }
            else
            {
                var newProduct = Product.Create(
                    businessId: businessId,
                    taxSlabId: slab.Id,
                    sku: sku,
                    name: item.Name.Trim(),
                    sellingPrice: Math.Max(0m, item.SellingPrice),
                    purchasePrice: Math.Max(0m, item.PurchasePrice),
                    mrp: Math.Max(0m, item.Mrp),
                    openingStock: Math.Max(0m, item.OpeningStock),
                    lowStockThreshold: Math.Max(0m, item.LowStockThreshold),
                    unit: string.IsNullOrWhiteSpace(item.Unit) ? "PCS" : item.Unit.Trim().ToUpperInvariant(),
                    barcode: string.IsNullOrWhiteSpace(item.Barcode) ? null : item.Barcode.Trim(),
                    hsnSacCode: string.IsNullOrWhiteSpace(item.HsnSacCode) ? null : item.HsnSacCode.Trim(),
                    isService: item.IsService,
                    isTaxInclusive: item.IsTaxInclusive,
                    categoryId: categoryId);

                _db.Products.Add(newProduct);
                existingProducts.Add(newProduct);

                if (!newProduct.IsService && item.OpeningStock > 0m)
                {
                    _db.StockMovements.Add(StockMovement.Create(
                        businessId, newProduct.Id, StockMovementType.Opening, item.OpeningStock, newProduct.CurrentStock, userId, "PRODUCT", newProduct.Id, "Bulk Excel Import"));
                }
                imported++;
            }
        }

        await _db.SaveChangesAsync(ct);
        return new BulkImportResultDto(request.Items.Count, imported, updated, errors);
    }

    private static ProductDto Map(Product p) => Map(p, p.TaxSlab?.TotalRate ?? 0m, null);

    private static ProductDto Map(Product p, decimal gstRate, IReadOnlyDictionary<Guid, Category>? categories = null)
    {
        string? categoryName = null;
        string? parentCategoryName = null;
        if (p.CategoryId.HasValue && categories is not null && categories.TryGetValue(p.CategoryId.Value, out var cat))
        {
            categoryName = cat.Name;
            if (cat.ParentId.HasValue && categories.TryGetValue(cat.ParentId.Value, out var parent))
                parentCategoryName = parent.Name;
        }

        return new(
            p.Id,
            p.Sku,
            p.Barcode,
            p.Name,
            p.Unit,
            p.HsnSacCode,
            p.TaxSlabId,
            gstRate,
            p.SellingPrice,
            p.Mrp,
            p.CurrentStock,
            p.LowStockThreshold,
            p.IsService,
            p.IsTaxInclusive,
            p.IsFavourite,
            p.RowVersion,
            p.ImagePath,
            p.CategoryId,
            categoryName,
            parentCategoryName,
            p.PurchasePrice);
    }

    private static HashSet<Guid> CollectCategoryTreeIds(Guid rootId, IEnumerable<Category> allCategories)
    {
        var result = new HashSet<Guid> { rootId };
        var byParent = allCategories.Where(c => c.ParentId.HasValue).GroupBy(c => c.ParentId!.Value).ToDictionary(g => g.Key, g => g.ToList());
        var queue = new Queue<Guid>();
        queue.Enqueue(rootId);
        while (queue.Count > 0)
        {
            var curr = queue.Dequeue();
            if (!byParent.TryGetValue(curr, out var kids)) continue;
            foreach (var kid in kids)
            {
                if (result.Add(kid.Id))
                    queue.Enqueue(kid.Id);
            }
        }
        return result;
    }
}
