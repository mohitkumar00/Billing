using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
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
    int InvoiceCount,
    Guid? ParentBusinessId = null,
    string? ParentShopCode = null,
    string? BranchLabel = null,
    int BranchCount = 0,
    DateTimeOffset? LastInvoiceAt = null,
    DateTimeOffset? LastSyncAt = null,
    string? PlanName = null,
    BillingCycle BillingCycle = BillingCycle.Monthly,
    decimal SubscriptionAmount = 0m,
    DateTimeOffset? NextBillingDate = null);

public sealed record ShopStaffSummaryDto(
    Guid Id,
    string FullName,
    string Email,
    string? Phone,
    string RoleName,
    bool IsActive,
    DateTimeOffset? LastLoginAt);

public sealed record ShopDeviceSummaryDto(
    Guid Id,
    string DeviceName,
    string DeviceIdentifier,
    string Platform,
    DateTimeOffset? LastSyncAt,
    bool IsActive);

public sealed record ShopDetailDto(
    ShopSummaryDto Summary,
    string AddressLine1,
    string Pincode,
    bool IsComposition,
    BusinessType BusinessType,
    string InvoicePrefix,
    IReadOnlyList<ShopSummaryDto> Branches,
    IReadOnlyList<ShopStaffSummaryDto> Staff,
    IReadOnlyList<ShopDeviceSummaryDto> Devices,
    IReadOnlyList<SubscriptionPaymentDto> RecentPayments);

public sealed record SuperAdminAuditLogDto(
    Guid Id,
    Guid BusinessId,
    string ShopCode,
    string ShopName,
    string Action,
    string? DetailsJson,
    DateTimeOffset CreatedAt);

public sealed record GetShopsQuery(
    string? Search = null,
    BusinessStatus? Status = null,
    int? ExpiringWithinDays = null) : IQuery<IReadOnlyList<ShopSummaryDto>>;

public sealed record GetShopDetailQuery(Guid BusinessId) : IQuery<ShopDetailDto>;

public sealed record GetSuperAdminAuditLogsQuery(
    Guid? BusinessId = null,
    string? Search = null,
    int Limit = 100) : IQuery<IReadOnlyList<SuperAdminAuditLogDto>>;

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
    DateTimeOffset? SubscriptionExpiresAt = null,
    Guid? ParentBusinessId = null,
    string? BranchLabel = null,
    string? PlanName = null,
    BillingCycle BillingCycle = BillingCycle.Monthly,
    decimal SubscriptionAmount = 0m,
    DateTimeOffset? NextBillingDate = null) : ICommand<ShopSummaryDto>;

public sealed record UpdateShopStatusCommand(
    Guid BusinessId,
    BusinessStatus Status,
    DateTimeOffset? SubscriptionExpiresAt = null,
    bool ApplyToBranches = false) : ICommand<ShopSummaryDto>;

public sealed record UpdateShopStatusBody(
    BusinessStatus Status,
    DateTimeOffset? SubscriptionExpiresAt = null,
    bool ApplyToBranches = false);

public sealed record UpdateShopProfileCommand(
    Guid BusinessId,
    string Name,
    string AddressLine1,
    string City,
    string State,
    string StateCode,
    string Pincode,
    string Phone,
    string? Gstin,
    bool IsComposition,
    BusinessType BusinessType,
    string InvoicePrefix,
    string? BranchLabel,
    string? PlanName,
    BillingCycle BillingCycle,
    decimal SubscriptionAmount,
    DateTimeOffset? NextBillingDate) : ICommand<ShopSummaryDto>;

public sealed record UpdateShopProfileBody(
    string Name,
    string AddressLine1,
    string City,
    string State,
    string StateCode,
    string Pincode,
    string Phone,
    string? Gstin,
    bool IsComposition,
    BusinessType BusinessType,
    string InvoicePrefix,
    string? BranchLabel,
    string? PlanName,
    BillingCycle BillingCycle,
    decimal SubscriptionAmount,
    DateTimeOffset? NextBillingDate);

public sealed record ResetShopAdminCredentialsCommand(
    Guid BusinessId,
    string NewPassword,
    string? NewPin = null) : ICommand<Unit>;

public sealed record ResetShopAdminBody(string NewPassword, string? NewPin = null);

public sealed record ToggleShopUserActiveCommand(
    Guid BusinessId,
    Guid UserId,
    bool IsActive) : ICommand<Unit>;

public sealed record ToggleShopUserActiveBody(bool IsActive);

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
        RuleFor(x => x.SubscriptionAmount).GreaterThanOrEqualTo(0m);
    }
}

public sealed class UpdateShopProfileValidator : AbstractValidator<UpdateShopProfileCommand>
{
    public UpdateShopProfileValidator()
    {
        RuleFor(x => x.BusinessId).NotEmpty();
        RuleFor(x => x.Name).NotEmpty().MaximumLength(200);
        RuleFor(x => x.AddressLine1).NotEmpty().MaximumLength(250);
        RuleFor(x => x.City).NotEmpty().MaximumLength(100);
        RuleFor(x => x.State).NotEmpty().MaximumLength(100);
        RuleFor(x => x.StateCode).NotEmpty().Length(2);
        RuleFor(x => x.Pincode).NotEmpty().MaximumLength(10);
        RuleFor(x => x.Phone).NotEmpty().MaximumLength(20);
        RuleFor(x => x.SubscriptionAmount).GreaterThanOrEqualTo(0m);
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
    IRequestHandler<GetShopDetailQuery, ShopDetailDto>,
    IRequestHandler<GetSuperAdminAuditLogsQuery, IReadOnlyList<SuperAdminAuditLogDto>>,
    IRequestHandler<OnboardShopCommand, ShopSummaryDto>,
    IRequestHandler<UpdateShopStatusCommand, ShopSummaryDto>,
    IRequestHandler<UpdateShopProfileCommand, ShopSummaryDto>,
    IRequestHandler<ResetShopAdminCredentialsCommand, Unit>,
    IRequestHandler<ToggleShopUserActiveCommand, Unit>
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

        if (request.ExpiringWithinDays.HasValue)
        {
            var now = DateTimeOffset.UtcNow;
            var cutoff = now.AddDays(request.ExpiringWithinDays.Value);
            query = query.Where(b =>
                b.SubscriptionExpiresAt.HasValue &&
                b.SubscriptionExpiresAt.Value >= now &&
                b.SubscriptionExpiresAt.Value <= cutoff);
        }

        if (!string.IsNullOrWhiteSpace(request.Search))
        {
            var term = request.Search.Trim().ToLowerInvariant();
            query = query.Where(b =>
                b.Name.ToLower().Contains(term) ||
                b.ShopCode.ToLower().Contains(term) ||
                b.City.ToLower().Contains(term) ||
                (b.BranchLabel != null && b.BranchLabel.ToLower().Contains(term)) ||
                (b.Gstin != null && b.Gstin.ToLower().Contains(term)));
        }

        var businesses = await query.OrderByDescending(b => b.CreatedAt).ToListAsync(ct);
        return await BuildShopSummariesAsync(businesses, ct);
    }

    public async Task<ShopDetailDto> Handle(GetShopDetailQuery request, CancellationToken ct)
    {
        using var _ = _tenantContext.BeginBypass();

        var business = await _db.Businesses.AsNoTracking()
            .FirstOrDefaultAsync(b => !b.IsDeleted && b.Id == request.BusinessId, ct)
            ?? throw new NotFoundException("BUS_001", "Shop not found.");

        var summary = (await BuildShopSummariesAsync([business], ct))[0];

        var childBusinesses = await _db.Businesses.AsNoTracking()
            .Where(b => !b.IsDeleted && b.ParentBusinessId == business.Id)
            .OrderBy(b => b.CreatedAt)
            .ToListAsync(ct);
        var branches = childBusinesses.Count > 0
            ? await BuildShopSummariesAsync(childBusinesses, ct)
            : [];

        var staff = await _db.Users.IgnoreQueryFilters().AsNoTracking()
            .Include(u => u.Role)
            .Where(u => !u.IsDeleted && u.BusinessId == business.Id)
            .OrderBy(u => u.FullName)
            .Select(u => new ShopStaffSummaryDto(
                u.Id,
                u.FullName,
                u.Email,
                u.Phone,
                u.Role != null ? u.Role.Name : "STAFF",
                u.IsActive,
                u.LastLoginAt))
            .ToListAsync(ct);

        var devices = await _db.Devices.IgnoreQueryFilters().AsNoTracking()
            .Where(d => !d.IsDeleted && d.BusinessId == business.Id)
            .OrderByDescending(d => d.LastSeenAt)
            .Select(d => new ShopDeviceSummaryDto(
                d.Id,
                d.DeviceName,
                d.DeviceIdentifier,
                d.Platform,
                d.LastSeenAt,
                d.IsAuthorized))
            .ToListAsync(ct);

        var now = DateTimeOffset.UtcNow;
        var recentPayments = await _db.SubscriptionPayments.IgnoreQueryFilters().AsNoTracking()
            .Where(p => !p.IsDeleted && p.BusinessId == business.Id)
            .OrderByDescending(p => p.DueDate)
            .Take(10)
            .Select(p => new SubscriptionPaymentDto(
                p.Id,
                p.BusinessId,
                business.ShopCode,
                business.Name,
                business.BranchLabel,
                p.Amount,
                p.DueDate,
                p.PaidAt,
                p.Status == SubscriptionPaymentStatus.Scheduled && p.DueDate < now
                    ? SubscriptionPaymentStatus.Overdue
                    : p.Status,
                p.PaymentMode,
                p.ReferenceNumber,
                p.PeriodStart,
                p.PeriodEnd,
                p.Notes,
                p.CreatedAt))
            .ToListAsync(ct);

        return new ShopDetailDto(
            summary,
            business.AddressLine1,
            business.Pincode,
            business.IsComposition,
            business.BusinessType,
            business.InvoicePrefix,
            branches,
            staff,
            devices,
            recentPayments);
    }

    public async Task<IReadOnlyList<SuperAdminAuditLogDto>> Handle(GetSuperAdminAuditLogsQuery request, CancellationToken ct)
    {
        using var _ = _tenantContext.BeginBypass();

        var query = _db.AuditLogs.IgnoreQueryFilters().AsNoTracking()
            .Where(a => !a.IsDeleted && (a.Action.StartsWith("SA_") || a.Action.StartsWith("SUPERADMIN_")));

        if (request.BusinessId.HasValue)
            query = query.Where(a => a.BusinessId == request.BusinessId.Value);

        var logs = await query
            .OrderByDescending(a => a.CreatedAt)
            .Take(Math.Clamp(request.Limit, 1, 500))
            .ToListAsync(ct);

        var businessIds = logs.Select(l => l.BusinessId).Distinct().ToList();
        var shops = await _db.Businesses.IgnoreQueryFilters().AsNoTracking()
            .Where(b => businessIds.Contains(b.Id))
            .ToDictionaryAsync(b => b.Id, b => new { b.ShopCode, b.Name }, ct);

        var items = logs.Select(l =>
        {
            shops.TryGetValue(l.BusinessId, out var shop);
            return new SuperAdminAuditLogDto(
                l.Id,
                l.BusinessId,
                shop?.ShopCode ?? "—",
                shop?.Name ?? "Unknown Shop",
                l.Action,
                l.NewValuesJson,
                l.CreatedAt);
        });

        if (!string.IsNullOrWhiteSpace(request.Search))
        {
            var term = request.Search.Trim().ToLowerInvariant();
            items = items.Where(i =>
                i.ShopCode.ToLowerInvariant().Contains(term) ||
                i.ShopName.ToLowerInvariant().Contains(term) ||
                i.Action.ToLowerInvariant().Contains(term) ||
                (i.DetailsJson != null && i.DetailsJson.ToLowerInvariant().Contains(term)));
        }

        return items.ToArray();
    }

    public async Task<ShopSummaryDto> Handle(OnboardShopCommand request, CancellationToken ct)
    {
        using var _ = _tenantContext.BeginBypass();

        var normalizedCode = request.ShopCode.Trim().ToUpperInvariant();
        var exists = await _db.Businesses.IgnoreQueryFilters()
            .AnyAsync(b => !b.IsDeleted && b.ShopCode == normalizedCode, ct);

        if (exists)
            throw new ConflictException("BUS_002", $"Shop code '{normalizedCode}' is already in use.");

        string? parentShopCode = null;
        if (request.ParentBusinessId.HasValue)
        {
            var parent = await _db.Businesses.IgnoreQueryFilters()
                .FirstOrDefaultAsync(b => !b.IsDeleted && b.Id == request.ParentBusinessId.Value, ct)
                ?? throw new NotFoundException("BUS_001", "Parent shop not found.");

            if (parent.ParentBusinessId.HasValue)
                throw new ValidationAppException(new Dictionary<string, string[]>
                {
                    ["ParentBusinessId"] = ["Cannot attach a branch to another branch. Please select the head office shop."]
                });

            parentShopCode = parent.ShopCode;
        }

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

        if (request.ParentBusinessId.HasValue)
            business.AttachToParent(request.ParentBusinessId.Value, request.BranchLabel);

        business.ConfigureBillingPlan(
            request.PlanName,
            request.BillingCycle,
            request.SubscriptionAmount,
            request.NextBillingDate);

        _db.Businesses.Add(business);

        if (request.SubscriptionAmount > 0 && request.NextBillingDate.HasValue)
        {
            _db.SubscriptionPayments.Add(SubscriptionPayment.Schedule(
                business.Id,
                request.SubscriptionAmount,
                request.NextBillingDate.Value,
                notes: "Initial scheduled billing"));
        }

        AddSuperAdminAuditLog(business.Id, nameof(Business), business.Id, "SA_ONBOARD_SHOP", new
        {
            business.ShopCode,
            business.Name,
            business.ParentBusinessId,
            business.BranchLabel,
            business.PlanName,
            business.SubscriptionAmount
        });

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
            0,
            business.ParentBusinessId,
            parentShopCode,
            business.BranchLabel,
            0,
            null,
            null,
            business.PlanName,
            business.BillingCycle,
            business.SubscriptionAmount,
            business.NextBillingDate);
    }

    public async Task<ShopSummaryDto> Handle(UpdateShopStatusCommand request, CancellationToken ct)
    {
        using var _ = _tenantContext.BeginBypass();

        var business = await _db.Businesses
            .FirstOrDefaultAsync(b => !b.IsDeleted && b.Id == request.BusinessId, ct)
            ?? throw new NotFoundException("BUS_001", "Shop not found.");

        business.UpdateSubscription(request.Status, request.SubscriptionExpiresAt);

        var updatedBranchCount = 0;
        if (request.ApplyToBranches)
        {
            var branches = await _db.Businesses
                .Where(b => !b.IsDeleted && b.ParentBusinessId == business.Id)
                .ToListAsync(ct);

            foreach (var branch in branches)
            {
                branch.UpdateSubscription(request.Status, request.SubscriptionExpiresAt);
                updatedBranchCount++;
            }
        }

        AddSuperAdminAuditLog(business.Id, nameof(Business), business.Id, "SA_UPDATE_STATUS", new
        {
            business.ShopCode,
            Status = request.Status.ToString(),
            request.SubscriptionExpiresAt,
            request.ApplyToBranches,
            UpdatedBranchCount = updatedBranchCount
        });

        await _db.SaveChangesAsync(ct);

        return (await BuildShopSummariesAsync([business], ct))[0];
    }

    public async Task<ShopSummaryDto> Handle(UpdateShopProfileCommand request, CancellationToken ct)
    {
        using var _ = _tenantContext.BeginBypass();

        var business = await _db.Businesses
            .FirstOrDefaultAsync(b => !b.IsDeleted && b.Id == request.BusinessId, ct)
            ?? throw new NotFoundException("BUS_001", "Shop not found.");

        business.UpdateDetailsBySuperAdmin(
            request.Name,
            request.AddressLine1,
            request.City,
            request.State,
            request.StateCode,
            request.Pincode,
            request.Phone,
            request.Gstin,
            request.IsComposition,
            request.BusinessType,
            request.InvoicePrefix,
            request.BranchLabel);

        business.ConfigureBillingPlan(
            request.PlanName,
            request.BillingCycle,
            request.SubscriptionAmount,
            request.NextBillingDate);

        AddSuperAdminAuditLog(business.Id, nameof(Business), business.Id, "SA_UPDATE_PROFILE", new
        {
            business.ShopCode,
            business.Name,
            business.Gstin,
            business.PlanName,
            BillingCycle = business.BillingCycle.ToString(),
            business.SubscriptionAmount
        });

        await _db.SaveChangesAsync(ct);

        return (await BuildShopSummariesAsync([business], ct))[0];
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

        AddSuperAdminAuditLog(request.BusinessId, nameof(User), adminUser.Id, "SA_RESET_ADMIN", new
        {
            AdminEmail = adminUser.Email,
            PinUpdated = pinHash is not null
        });

        await _db.SaveChangesAsync(ct);
        return Unit.Value;
    }

    public async Task<Unit> Handle(ToggleShopUserActiveCommand request, CancellationToken ct)
    {
        using var _ = _tenantContext.BeginBypass();

        var user = await _db.Users.IgnoreQueryFilters()
            .FirstOrDefaultAsync(u => !u.IsDeleted && u.BusinessId == request.BusinessId && u.Id == request.UserId, ct)
            ?? throw new NotFoundException("AUTH_005", "Staff user not found.");

        user.UpdateProfile(user.FullName, user.RoleId, request.IsActive);

        if (!request.IsActive)
        {
            var activeTokens = await _db.RefreshTokens.IgnoreQueryFilters()
                .Where(t => !t.IsDeleted && t.UserId == user.Id && t.RevokedAt == null)
                .ToListAsync(ct);
            foreach (var tok in activeTokens)
                tok.Revoke();
        }

        AddSuperAdminAuditLog(request.BusinessId, nameof(User), user.Id, "SA_TOGGLE_USER", new
        {
            user.Email,
            request.IsActive
        });

        await _db.SaveChangesAsync(ct);
        return Unit.Value;
    }

    private async Task<IReadOnlyList<ShopSummaryDto>> BuildShopSummariesAsync(IReadOnlyList<Business> businesses, CancellationToken ct)
    {
        if (businesses.Count == 0)
            return [];

        var businessIds = businesses.Select(b => b.Id).ToList();
        var parentIds = businesses.Where(b => b.ParentBusinessId.HasValue).Select(b => b.ParentBusinessId!.Value).Distinct().ToList();

        var userCounts = await _db.Users.IgnoreQueryFilters()
            .Where(u => !u.IsDeleted && businessIds.Contains(u.BusinessId))
            .GroupBy(u => u.BusinessId)
            .Select(g => new { BusinessId = g.Key, Count = g.Count() })
            .ToDictionaryAsync(x => x.BusinessId, x => x.Count, ct);

        var invoiceStats = await _db.Invoices.IgnoreQueryFilters()
            .Where(i => !i.IsDeleted && businessIds.Contains(i.BusinessId))
            .GroupBy(i => i.BusinessId)
            .Select(g => new { BusinessId = g.Key, Count = g.Count(), LastAt = g.Max(i => (DateTimeOffset?)i.CreatedAt) })
            .ToDictionaryAsync(x => x.BusinessId, ct);

        var syncStats = await _db.Devices.IgnoreQueryFilters()
            .Where(d => !d.IsDeleted && businessIds.Contains(d.BusinessId) && d.LastSeenAt.HasValue)
            .GroupBy(d => d.BusinessId)
            .Select(g => new { BusinessId = g.Key, LastSyncAt = g.Max(d => d.LastSeenAt) })
            .ToDictionaryAsync(x => x.BusinessId, x => x.LastSyncAt, ct);

        var branchCounts = await _db.Businesses.IgnoreQueryFilters()
            .Where(b => !b.IsDeleted && b.ParentBusinessId.HasValue && businessIds.Contains(b.ParentBusinessId.Value))
            .GroupBy(b => b.ParentBusinessId!.Value)
            .Select(g => new { ParentId = g.Key, Count = g.Count() })
            .ToDictionaryAsync(x => x.ParentId, x => x.Count, ct);

        var parentCodes = parentIds.Count > 0
            ? await _db.Businesses.IgnoreQueryFilters()
                .Where(b => parentIds.Contains(b.Id))
                .ToDictionaryAsync(b => b.Id, b => b.ShopCode, ct)
            : new Dictionary<Guid, string>();

        return businesses.Select(b =>
        {
            invoiceStats.TryGetValue(b.Id, out var inv);
            syncStats.TryGetValue(b.Id, out var lastSync);
            string? parentCode = null;
            if (b.ParentBusinessId.HasValue)
                parentCodes.TryGetValue(b.ParentBusinessId.Value, out parentCode);

            return new ShopSummaryDto(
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
                inv?.Count ?? 0,
                b.ParentBusinessId,
                parentCode,
                b.BranchLabel,
                branchCounts.GetValueOrDefault(b.Id, 0),
                inv?.LastAt,
                lastSync,
                b.PlanName,
                b.BillingCycle,
                b.SubscriptionAmount,
                b.NextBillingDate);
        }).ToArray();
    }

    private void AddSuperAdminAuditLog(Guid businessId, string entityName, Guid entityId, string action, object details)
    {
        _db.AuditLogs.Add(AuditLog.Create(
            businessId,
            null,
            entityName,
            entityId,
            action,
            null,
            JsonSerializer.Serialize(details)));
    }
}
