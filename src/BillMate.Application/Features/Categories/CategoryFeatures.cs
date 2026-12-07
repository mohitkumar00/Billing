using BillMate.Application.Common.Exceptions;
using BillMate.Application.Common.Interfaces;
using BillMate.Application.Common.Security;
using BillMate.Domain.Entities;
using FluentValidation;
using MediatR;
using Microsoft.EntityFrameworkCore;

namespace BillMate.Application.Features.Categories;

public sealed record CategoryDto(
    Guid Id,
    Guid? ParentId,
    string Name,
    int SortOrder,
    int ProductCount,
    IReadOnlyList<CategoryDto> Children);

public sealed record GetCategoriesQuery : IQuery<IReadOnlyList<CategoryDto>>;

[RequirePermission("products.manage")]
public sealed record CreateCategoryCommand(string Name, Guid? ParentId = null, int SortOrder = 0) : ICommand<CategoryDto>;

[RequirePermission("products.manage")]
public sealed record UpdateCategoryCommand(Guid Id, string Name, Guid? ParentId = null, int SortOrder = 0) : ICommand<CategoryDto>;

public sealed record UpdateCategoryBody(string Name, Guid? ParentId = null, int SortOrder = 0);

[RequirePermission("products.manage")]
public sealed record DeleteCategoryCommand(Guid Id) : ICommand<Unit>;

public sealed class CreateCategoryValidator : AbstractValidator<CreateCategoryCommand>
{
    public CreateCategoryValidator()
    {
        RuleFor(x => x.Name).NotEmpty().MaximumLength(120);
    }
}

public sealed class UpdateCategoryValidator : AbstractValidator<UpdateCategoryCommand>
{
    public UpdateCategoryValidator()
    {
        RuleFor(x => x.Id).NotEmpty();
        RuleFor(x => x.Name).NotEmpty().MaximumLength(120);
    }
}

internal sealed class CategoryHandlers :
    IRequestHandler<GetCategoriesQuery, IReadOnlyList<CategoryDto>>,
    IRequestHandler<CreateCategoryCommand, CategoryDto>,
    IRequestHandler<UpdateCategoryCommand, CategoryDto>,
    IRequestHandler<DeleteCategoryCommand, Unit>
{
    private readonly IApplicationDbContext _db;
    private readonly ICurrentUserService _currentUser;

    public CategoryHandlers(IApplicationDbContext db, ICurrentUserService currentUser)
    {
        _db = db;
        _currentUser = currentUser;
    }

    public async Task<IReadOnlyList<CategoryDto>> Handle(GetCategoriesQuery request, CancellationToken ct)
    {
        var businessId = _currentUser.BusinessId ?? throw new UnauthorizedAppException("AUTH_003", "Missing business context.");

        var categories = await _db.Categories
            .AsNoTracking()
            .Where(c => c.BusinessId == businessId)
            .OrderBy(c => c.SortOrder)
            .ThenBy(c => c.Name)
            .ToListAsync(ct);

        var productCounts = await _db.Products
            .AsNoTracking()
            .Where(p => p.BusinessId == businessId && p.IsActive && p.CategoryId != null)
            .GroupBy(p => p.CategoryId!.Value)
            .Select(g => new { CategoryId = g.Key, Count = g.Count() })
            .ToDictionaryAsync(x => x.CategoryId, x => x.Count, ct);

        var childrenMap = categories
            .Where(c => c.ParentId.HasValue)
            .GroupBy(c => c.ParentId!.Value)
            .ToDictionary(g => g.Key, g => g.ToList());

        CategoryDto BuildNode(Category cat)
        {
            var kids = childrenMap.TryGetValue(cat.Id, out var list)
                ? list.Select(BuildNode).ToArray()
                : Array.Empty<CategoryDto>();
            var directCount = productCounts.GetValueOrDefault(cat.Id, 0);
            var totalCount = directCount + kids.Sum(k => k.ProductCount);
            return new CategoryDto(cat.Id, cat.ParentId, cat.Name, cat.SortOrder, totalCount, kids);
        }

        return categories
            .Where(c => !c.ParentId.HasValue)
            .Select(BuildNode)
            .ToArray();
    }

    public async Task<CategoryDto> Handle(CreateCategoryCommand request, CancellationToken ct)
    {
        var businessId = _currentUser.BusinessId ?? throw new UnauthorizedAppException("AUTH_003", "Missing business context.");

        if (request.ParentId.HasValue)
        {
            var parentExists = await _db.Categories.AnyAsync(c => c.Id == request.ParentId.Value && c.BusinessId == businessId, ct);
            if (!parentExists)
                throw new NotFoundException("CAT_001", "Parent category not found.");
        }

        var category = Category.Create(businessId, request.Name, request.ParentId, request.SortOrder);
        _db.Categories.Add(category);
        await _db.SaveChangesAsync(ct);

        return new CategoryDto(category.Id, category.ParentId, category.Name, category.SortOrder, 0, []);
    }

    public async Task<CategoryDto> Handle(UpdateCategoryCommand request, CancellationToken ct)
    {
        var businessId = _currentUser.BusinessId ?? throw new UnauthorizedAppException("AUTH_003", "Missing business context.");

        var category = await _db.Categories.FirstOrDefaultAsync(c => c.Id == request.Id && c.BusinessId == businessId, ct)
            ?? throw new NotFoundException("CAT_001", "Category not found.");

        if (request.ParentId.HasValue)
        {
            var parentExists = await _db.Categories.AnyAsync(c => c.Id == request.ParentId.Value && c.BusinessId == businessId, ct);
            if (!parentExists)
                throw new NotFoundException("CAT_001", "Parent category not found.");
        }

        category.Update(request.Name, request.ParentId, request.SortOrder);
        await _db.SaveChangesAsync(ct);

        var count = await _db.Products.CountAsync(p => p.BusinessId == businessId && p.IsActive && p.CategoryId == category.Id, ct);
        return new CategoryDto(category.Id, category.ParentId, category.Name, category.SortOrder, count, []);
    }

    public async Task<Unit> Handle(DeleteCategoryCommand request, CancellationToken ct)
    {
        var businessId = _currentUser.BusinessId ?? throw new UnauthorizedAppException("AUTH_003", "Missing business context.");

        var category = await _db.Categories.FirstOrDefaultAsync(c => c.Id == request.Id && c.BusinessId == businessId, ct)
            ?? throw new NotFoundException("CAT_001", "Category not found.");

        var children = await _db.Categories.Where(c => c.BusinessId == businessId && c.ParentId == category.Id).ToListAsync(ct);
        foreach (var child in children)
        {
            child.Update(child.Name, category.ParentId, child.SortOrder);
        }

        var products = await _db.Products.Where(p => p.BusinessId == businessId && p.CategoryId == category.Id).ToListAsync(ct);
        foreach (var prod in products)
        {
            prod.SetCategory(category.ParentId);
        }

        category.SoftDelete();
        await _db.SaveChangesAsync(ct);
        return Unit.Value;
    }
}
