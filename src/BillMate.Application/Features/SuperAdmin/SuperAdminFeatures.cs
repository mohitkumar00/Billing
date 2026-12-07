using System.Security.Cryptography;
using System.Text;
using BillMate.Application.Common.Exceptions;
using BillMate.Application.Common.Interfaces;
using BillMate.Domain.Entities;
using BillMate.Domain.Enums;
using FluentValidation;
using MediatR;
using Microsoft.EntityFrameworkCore;

namespace BillMate.Application.Features.SuperAdmin;

public sealed class SuperAdminOptions
{
    public const string SectionName = "SuperAdmin";
    public string Email { get; set; } = string.Empty;
    public string Password { get; set; } = string.Empty;
    public string? PasswordHash { get; set; }
}

public sealed record SuperAdminLoginCommand(string Email, string Password) : ICommand<SuperAdminAuthResponse>;

public sealed record SuperAdminAuthResponse(string Email, string AccessToken);

public sealed record ShopSummaryDto(
    Guid Id,
    string ShopCode,
    string Name,
    string? Gstin,
    string City,
    string State,
    string StateCode,
    string Phone,
    BusinessStatus Status,
    DateTimeOffset? SubscriptionExpiresAt,
    DateTimeOffset CreatedAt,
    int UserCount,
    int InvoiceCount);

public sealed record GetShopsQuery(string? Search = null, BusinessStatus? Status = null) : IQuery<IReadOnlyList<ShopSummaryDto>>;

public sealed record OnboardShopCommand(
    string ShopName,
    string ShopCode,
    string AddressLine1,
    string City,
    string State,
    string StateCode,
    string Pincode,
    string Phone,
    string AdminFullName,
    string AdminEmail,
    string AdminPassword,
    string AdminPin = "1234",
    string? Gstin = null,
    bool IsComposition = false,
    BusinessType BusinessType = BusinessType.Retail,
    string InvoicePrefix = "INV",
    BusinessStatus Status = BusinessStatus.Active,
    DateTimeOffset? SubscriptionExpiresAt = null) : ICommand<ShopSummaryDto>;

public sealed record UpdateShopStatusCommand(
    Guid BusinessId,
    BusinessStatus Status,
    DateTimeOffset? SubscriptionExpiresAt = null) : ICommand<ShopSummaryDto>;

public sealed record UpdateShopStatusBody(BusinessStatus Status, DateTimeOffset? SubscriptionExpiresAt = null);

public sealed record ResetShopAdminCredentialsCommand(
    Guid BusinessId,
    string NewPassword,
    string? NewPin = null) : ICommand<Unit>;

public sealed record ResetShopAdminBody(string NewPassword, string? NewPin = null);

public sealed class SuperAdminLoginValidator : AbstractValidator<SuperAdminLoginCommand>
{
    public SuperAdminLoginValidator()
    {
        RuleFor(x => x.Email).NotEmpty().EmailAddress();
        RuleFor(x => x.Password).NotEmpty();
    }
}

public sealed class OnboardShopValidator : AbstractValidator<OnboardShopCommand>
{
    public OnboardShopValidator()
    {
        RuleFor(x => x.ShopName).NotEmpty().MaximumLength(200);
        RuleFor(x => x.ShopCode).NotEmpty().MaximumLength(30).Matches(@"^[A-Za-z0-9_-]+$");
        RuleFor(x => x.AddressLine1).NotEmpty().MaximumLength(250);
        RuleFor(x => x.City).NotEmpty().MaximumLength(100);
        RuleFor(x => x.State).NotEmpty().MaximumLength(100);
        RuleFor(x => x.StateCode).NotEmpty().Length(2);
        RuleFor(x => x.Pincode).NotEmpty().MaximumLength(10);
        RuleFor(x => x.Phone).NotEmpty().MaximumLength(20);
        RuleFor(x => x.AdminFullName).NotEmpty().MaximumLength(150);
        RuleFor(x => x.AdminEmail).NotEmpty().EmailAddress();
        RuleFor(x => x.AdminPassword).NotEmpty().MinimumLength(6);
        RuleFor(x => x.AdminPin).Length(4, 6).Matches(@"^\d+$").When(x => !string.IsNullOrEmpty(x.AdminPin));
    }
}

public sealed class ResetShopAdminValidator : AbstractValidator<ResetShopAdminCredentialsCommand>
{
    public ResetShopAdminValidator()
    {
        RuleFor(x => x.BusinessId).NotEmpty();
        RuleFor(x => x.NewPassword).NotEmpty().MinimumLength(6);
        RuleFor(x => x.NewPin).Length(4, 6).Matches(@"^\d+$").When(x => !string.IsNullOrEmpty(x.NewPin));
    }
}

internal sealed class SuperAdminHandlers :
    IRequestHandler<SuperAdminLoginCommand, SuperAdminAuthResponse>,
    IRequestHandler<GetShopsQuery, IReadOnlyList<ShopSummaryDto>>,
    IRequestHandler<OnboardShopCommand, ShopSummaryDto>,
    IRequestHandler<UpdateShopStatusCommand, ShopSummaryDto>,
    IRequestHandler<ResetShopAdminCredentialsCommand, Unit>
{
    private readonly IApplicationDbContext _db;
    private readonly ITenantContext _tenantContext;
    private readonly ITenantProvisioner _provisioner;
    private readonly IPasswordHasher _hasher;
    private readonly ITokenService _tokenService;
    private readonly SuperAdminOptions _options;

    public SuperAdminHandlers(
        IApplicationDbContext db,
        ITenantContext tenantContext,
        ITenantProvisioner provisioner,
        IPasswordHasher hasher,
        ITokenService tokenService,
        SuperAdminOptions? options = null)
    {
        _db = db;
        _tenantContext = tenantContext;
        _provisioner = provisioner;
        _hasher = hasher;
        _tokenService = tokenService;
        _options = options ?? new SuperAdminOptions();
    }

    public Task<SuperAdminAuthResponse> Handle(SuperAdminLoginCommand request, CancellationToken ct)
    {
        var configuredEmail = _options.Email.Trim().ToLowerInvariant();
        var configuredPassword = _options.Password;
        var configuredHash = _options.PasswordHash;

        if (string.IsNullOrWhiteSpace(configuredEmail) ||
            (string.IsNullOrWhiteSpace(configuredHash) && string.IsNullOrWhiteSpace(configuredPassword)))
        {
            throw new UnauthorizedAppException("AUTH_001", "Super admin login is not configured.");
        }

        var emailMatch = string.Equals(request.Email.Trim().ToLowerInvariant(), configuredEmail, StringComparison.Ordinal);
        bool passwordMatch;
        if (!string.IsNullOrWhiteSpace(configuredHash))
        {
            passwordMatch = _hasher.Verify(request.Password, configuredHash);
        }
        else
        {
            var reqBytes = Encoding.UTF8.GetBytes(request.Password);
            var cfgBytes = Encoding.UTF8.GetBytes(configuredPassword);
            passwordMatch = reqBytes.Length == cfgBytes.Length && CryptographicOperations.FixedTimeEquals(reqBytes, cfgBytes);
        }

        if (!emailMatch || !passwordMatch)
            throw new UnauthorizedAppException("AUTH_001", "Invalid super admin credentials.");

        var token = _tokenService.GenerateAccessToken(
            Guid.Empty,
            Guid.Empty,
            configuredEmail,
            "SUPER_ADMIN",
            ["superadmin.manage"],
            null);

        return Task.FromResult(new SuperAdminAuthResponse(configuredEmail, token));
    }

    public async Task<IReadOnlyList<ShopSummaryDto>> Handle(GetShopsQuery request, CancellationToken ct)
    {
        using var _ = _tenantContext.BeginBypass();

        var query = _db.Businesses.AsNoTracking().Where(b => !b.IsDeleted);

        if (request.Status.HasValue)
            query = query.Where(b => b.Status == request.Status.Value);

        if (!string.IsNullOrWhiteSpace(request.Search))
        {
            var term = request.Search.Trim().ToLowerInvariant();
            query = query.Where(b =>
                b.Name.ToLower().Contains(term) ||
                b.ShopCode.ToLower().Contains(term) ||
                b.City.ToLower().Contains(term) ||
                (b.Gstin != null && b.Gstin.ToLower().Contains(term)));
        }

        var businesses = await query.OrderByDescending(b => b.CreatedAt).ToListAsync(ct);
        var userCounts = await _db.Users.IgnoreQueryFilters()
            .Where(u => !u.IsDeleted)
            .GroupBy(u => u.BusinessId)
            .Select(g => new { BusinessId = g.Key, Count = g.Count() })
            .ToDictionaryAsync(x => x.BusinessId, x => x.Count, ct);

        var invoiceCounts = await _db.Invoices.IgnoreQueryFilters()
            .Where(i => !i.IsDeleted)
            .GroupBy(i => i.BusinessId)
            .Select(g => new { BusinessId = g.Key, Count = g.Count() })
            .ToDictionaryAsync(x => x.BusinessId, x => x.Count, ct);

        return businesses.Select(b => new ShopSummaryDto(
            b.Id,
            b.ShopCode,
            b.Name,
            b.Gstin,
            b.City,
            b.State,
            b.StateCode,
            b.Phone,
            b.Status,
            b.SubscriptionExpiresAt,
            b.CreatedAt,
            userCounts.GetValueOrDefault(b.Id, 0),
            invoiceCounts.GetValueOrDefault(b.Id, 0))).ToArray();
    }

    public async Task<ShopSummaryDto> Handle(OnboardShopCommand request, CancellationToken ct)
    {
        using var _ = _tenantContext.BeginBypass();

        var normalizedCode = request.ShopCode.Trim().ToUpperInvariant();
        var exists = await _db.Businesses.IgnoreQueryFilters()
            .AnyAsync(b => !b.IsDeleted && b.ShopCode == normalizedCode, ct);

        if (exists)
            throw new ConflictException("BUS_002", $"Shop code '{normalizedCode}' is already in use.");

        var business = Business.Create(
            name: request.ShopName,
            addressLine1: request.AddressLine1,
            city: request.City,
            state: request.State,
            stateCode: request.StateCode,
            pincode: request.Pincode,
            phone: request.Phone,
            gstin: request.Gstin,
            isComposition: request.IsComposition,
            businessType: request.BusinessType,
            invoicePrefix: request.InvoicePrefix,
            shopCode: normalizedCode,
            status: request.Status,
            subscriptionExpiresAt: request.SubscriptionExpiresAt);

        _db.Businesses.Add(business);
        await _db.SaveChangesAsync(ct);

        await _provisioner.ProvisionDefaultsAsync(
            business.Id,
            request.AdminFullName,
            request.AdminEmail,
            request.AdminPassword,
            request.Phone,
            request.AdminPin,
            ct);

        return new ShopSummaryDto(
            business.Id,
            business.ShopCode,
            business.Name,
            business.Gstin,
            business.City,
            business.State,
            business.StateCode,
            business.Phone,
            business.Status,
            business.SubscriptionExpiresAt,
            business.CreatedAt,
            1,
            0);
    }

    public async Task<ShopSummaryDto> Handle(UpdateShopStatusCommand request, CancellationToken ct)
    {
        using var _ = _tenantContext.BeginBypass();

        var business = await _db.Businesses
            .FirstOrDefaultAsync(b => !b.IsDeleted && b.Id == request.BusinessId, ct)
            ?? throw new NotFoundException("BUS_001", "Shop not found.");

        business.UpdateSubscription(request.Status, request.SubscriptionExpiresAt);
        await _db.SaveChangesAsync(ct);

        var userCount = await _db.Users.IgnoreQueryFilters().CountAsync(u => !u.IsDeleted && u.BusinessId == business.Id, ct);
        var invoiceCount = await _db.Invoices.IgnoreQueryFilters().CountAsync(i => !i.IsDeleted && i.BusinessId == business.Id, ct);

        return new ShopSummaryDto(
            business.Id,
            business.ShopCode,
            business.Name,
            business.Gstin,
            business.City,
            business.State,
            business.StateCode,
            business.Phone,
            business.Status,
            business.SubscriptionExpiresAt,
            business.CreatedAt,
            userCount,
            invoiceCount);
    }

    public async Task<Unit> Handle(ResetShopAdminCredentialsCommand request, CancellationToken ct)
    {
        using var _ = _tenantContext.BeginBypass();

        var adminUser = await _db.Users.IgnoreQueryFilters()
            .Include(u => u.Role)
            .FirstOrDefaultAsync(u =>
                !u.IsDeleted &&
                u.BusinessId == request.BusinessId &&
                u.Role != null &&
                u.Role.Name == "ADMIN", ct)
            ?? throw new NotFoundException("AUTH_005", "Shop admin user not found.");

        var passwordHash = _hasher.Hash(request.NewPassword);
        var pinHash = string.IsNullOrWhiteSpace(request.NewPin) ? null : _hasher.Hash(request.NewPin);

        adminUser.SetPasswordHash(passwordHash);
        if (pinHash is not null)
            adminUser.SetPinHash(pinHash);

        var activeTokens = await _db.RefreshTokens.IgnoreQueryFilters()
            .Where(t => !t.IsDeleted && t.UserId == adminUser.Id && t.RevokedAt == null)
            .ToListAsync(ct);
        foreach (var tok in activeTokens)
            tok.Revoke();

        await _db.SaveChangesAsync(ct);
        return Unit.Value;
    }
}
