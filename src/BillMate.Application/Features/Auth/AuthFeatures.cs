using BillMate.Application.Common.Exceptions;
using BillMate.Application.Common.Interfaces;
using BillMate.Domain.Entities;
using FluentValidation;
using MediatR;
using Microsoft.EntityFrameworkCore;

namespace BillMate.Application.Features.Auth;

public sealed record AuthResponse(
    Guid UserId,
    Guid BusinessId,
    string FullName,
    string Email,
    string RoleName,
    IReadOnlyCollection<string> Permissions,
    string AccessToken,
    string RefreshToken,
    string? ShopCode = null,
    string? BusinessName = null);

public sealed record ShopUserDto(Guid Id, string FullName, string Email, string RoleName);

public sealed record LoginCommand(
    string Email,
    string Password,
    Guid? DeviceId = null,
    string? ShopCode = null) : ICommand<AuthResponse>;

public sealed record PinLoginCommand(
    Guid? UserId,
    string Pin,
    Guid? DeviceId = null,
    Guid? BusinessId = null,
    string? ShopCode = null) : ICommand<AuthResponse>;

public sealed record RefreshTokenCommand(string RefreshToken) : ICommand<AuthResponse>;

public sealed record LogoutCommand(string RefreshToken) : ICommand<Unit>;

public sealed record GetShopUsersQuery : IQuery<IReadOnlyList<ShopUserDto>>;

public sealed class LoginCommandValidator : AbstractValidator<LoginCommand>
{
    public LoginCommandValidator()
    {
        RuleFor(x => x.Email).NotEmpty().EmailAddress();
        RuleFor(x => x.Password).NotEmpty();
    }
}

public sealed class PinLoginCommandValidator : AbstractValidator<PinLoginCommand>
{
    public PinLoginCommandValidator()
    {
        RuleFor(x => x.Pin).NotEmpty().Length(4, 6).Matches(@"^\d+$");
    }
}

internal sealed class AuthHandlers :
    IRequestHandler<LoginCommand, AuthResponse>,
    IRequestHandler<PinLoginCommand, AuthResponse>,
    IRequestHandler<RefreshTokenCommand, AuthResponse>,
    IRequestHandler<LogoutCommand, Unit>,
    IRequestHandler<GetShopUsersQuery, IReadOnlyList<ShopUserDto>>
{
    private readonly IApplicationDbContext _db;
    private readonly IPasswordHasher _hasher;
    private readonly ITokenService _tokenService;
    private readonly ITenantContext _tenantContext;
    private readonly ICurrentUserService _currentUser;

    public AuthHandlers(
        IApplicationDbContext db,
        IPasswordHasher hasher,
        ITokenService tokenService,
        ITenantContext tenantContext,
        ICurrentUserService currentUser)
    {
        _db = db;
        _hasher = hasher;
        _tokenService = tokenService;
        _tenantContext = tenantContext;
        _currentUser = currentUser;
    }

    public async Task<AuthResponse> Handle(LoginCommand request, CancellationToken ct)
    {
        using var _ = _tenantContext.BeginBypass();
        var normalizedEmail = request.Email.Trim().ToLowerInvariant();

        Business? business = null;
        User? user;

        if (!string.IsNullOrWhiteSpace(request.ShopCode))
        {
            var normalizedCode = request.ShopCode.Trim().ToUpperInvariant();
            business = await _db.Businesses
                .IgnoreQueryFilters()
                .FirstOrDefaultAsync(b => !b.IsDeleted && b.ShopCode == normalizedCode, ct)
                ?? throw new UnauthorizedAppException("AUTH_001", "Invalid shop code, email, or password.");

            EnsureBusinessActive(business);

            user = await _db.Users
                .IgnoreQueryFilters()
                .Include(u => u.Role!)
                .ThenInclude(r => r.Permissions)
                .FirstOrDefaultAsync(u => !u.IsDeleted && u.BusinessId == business.Id && u.Email == normalizedEmail && u.IsActive, ct);
        }
        else
        {
            var matches = await _db.Users
                .IgnoreQueryFilters()
                .Include(u => u.Role!)
                .ThenInclude(r => r.Permissions)
                .Where(u => !u.IsDeleted && u.Email == normalizedEmail && u.IsActive)
                .Take(2)
                .ToListAsync(ct);

            if (matches.Count > 1)
                throw new ValidationAppException(new Dictionary<string, string[]>
                {
                    ["ShopCode"] = ["Multiple shops use this email. Please enter your Shop Code."]
                });

            user = matches.FirstOrDefault();
            if (user is not null)
            {
                business = await _db.Businesses
                    .IgnoreQueryFilters()
                    .FirstOrDefaultAsync(b => !b.IsDeleted && b.Id == user.BusinessId, ct);
            }
        }

        if (user is null || business is null || !_hasher.Verify(request.Password, user.PasswordHash))
            throw new UnauthorizedAppException("AUTH_001", "Invalid shop code, email, or password.");

        EnsureBusinessActive(business);
        return await IssueSessionAsync(user, business, request.DeviceId, ct);
    }

    public async Task<AuthResponse> Handle(PinLoginCommand request, CancellationToken ct)
    {
        using var _ = _tenantContext.BeginBypass();

        var resolvedBusinessId = request.BusinessId ?? _currentUser.BusinessId;
        Business? business = null;

        if (!resolvedBusinessId.HasValue && !string.IsNullOrWhiteSpace(request.ShopCode))
        {
            var code = request.ShopCode.Trim().ToUpperInvariant();
            business = await _db.Businesses.IgnoreQueryFilters()
                .FirstOrDefaultAsync(b => !b.IsDeleted && b.ShopCode == code, ct);
            resolvedBusinessId = business?.Id;
        }

        if (!resolvedBusinessId.HasValue)
        {
            var businessCount = await _db.Businesses.IgnoreQueryFilters().CountAsync(b => !b.IsDeleted, ct);
            if (businessCount != 1)
                throw new UnauthorizedAppException("AUTH_001", "Shop context (ShopCode or BusinessId) is required for PIN login.");

            business = await _db.Businesses.IgnoreQueryFilters().FirstOrDefaultAsync(b => !b.IsDeleted, ct);
            resolvedBusinessId = business?.Id;
        }

        var lockoutKey = $"pin:{resolvedBusinessId}:{request.UserId?.ToString() ?? "shop"}";
        if (PinLockoutTracker.IsLockedOut(lockoutKey))
            throw new UnauthorizedAppException("AUTH_006", "Too many failed PIN attempts. Please wait 5 minutes.");

        User? user;
        if (request.UserId.HasValue && request.UserId.Value != Guid.Empty)
        {
            user = await _db.Users.IgnoreQueryFilters()
                .Include(u => u.Role!)
                .ThenInclude(r => r.Permissions)
                .Where(u => !u.IsDeleted && u.Id == request.UserId.Value && u.BusinessId == resolvedBusinessId!.Value && u.IsActive)
                .FirstOrDefaultAsync(ct);

            if (user is null || string.IsNullOrEmpty(user.PinHash) || !_hasher.Verify(request.Pin, user.PinHash))
            {
                PinLockoutTracker.RecordFailure(lockoutKey);
                throw new UnauthorizedAppException("AUTH_001", "Invalid cashier PIN.");
            }
        }
        else
        {
            var activeUsers = await _db.Users
                .IgnoreQueryFilters()
                .Include(u => u.Role!)
                .ThenInclude(r => r.Permissions)
                .Where(u => !u.IsDeleted && u.BusinessId == resolvedBusinessId && u.IsActive && u.PinHash != null)
                .OrderBy(u => u.CreatedAt)
                .Take(20)
                .ToListAsync(ct);

            user = activeUsers.FirstOrDefault(u => _hasher.Verify(request.Pin, u.PinHash!));

            if (user is null)
            {
                PinLockoutTracker.RecordFailure(lockoutKey);
                throw new UnauthorizedAppException("AUTH_001", "Invalid cashier PIN.");
            }
        }

        PinLockoutTracker.Reset(lockoutKey);

        business ??= await _db.Businesses.IgnoreQueryFilters()
            .FirstOrDefaultAsync(b => !b.IsDeleted && b.Id == user.BusinessId, ct)
            ?? throw new UnauthorizedAppException("AUTH_001", "Shop not found.");

        EnsureBusinessActive(business);
        return await IssueSessionAsync(user, business, request.DeviceId, ct);
    }

    public async Task<AuthResponse> Handle(RefreshTokenCommand request, CancellationToken ct)
    {
        using var _ = _tenantContext.BeginBypass();
        var tokenHash = _tokenService.HashRefreshToken(request.RefreshToken);
        var existing = await _db.RefreshTokens.IgnoreQueryFilters()
            .FirstOrDefaultAsync(t => !t.IsDeleted && t.TokenHash == tokenHash, ct);

        if (existing is null)
            throw new UnauthorizedAppException("AUTH_003", "Refresh token is invalid or expired.");

        if (!existing.IsActive)
        {
            // Reuse detection: revoke all active refresh tokens for this user
            var activeTokens = await _db.RefreshTokens.IgnoreQueryFilters()
                .Where(t => !t.IsDeleted && t.UserId == existing.UserId && t.RevokedAt == null)
                .ToListAsync(ct);
            foreach (var tok in activeTokens)
                tok.Revoke();
            if (activeTokens.Count > 0)
                await _db.SaveChangesAsync(ct);

            throw new UnauthorizedAppException("AUTH_003", "Refresh token is invalid or expired.");
        }

        var business = await _db.Businesses.IgnoreQueryFilters()
            .FirstOrDefaultAsync(b => !b.IsDeleted && b.Id == existing.BusinessId, ct)
            ?? throw new UnauthorizedAppException("AUTH_003", "Shop account not found.");

        EnsureBusinessActive(business);

        var user = await _db.Users
            .IgnoreQueryFilters()
            .Include(u => u.Role!)
            .ThenInclude(r => r.Permissions)
            .FirstOrDefaultAsync(u => !u.IsDeleted && u.Id == existing.UserId && u.IsActive, ct)
            ?? throw new UnauthorizedAppException("AUTH_003", "User account is inactive.");

        var newRawRefresh = _tokenService.GenerateRefreshTokenRaw();
        var newHash = _tokenService.HashRefreshToken(newRawRefresh);
        existing.Revoke(newHash);

        _db.RefreshTokens.Add(RefreshToken.Create(
            user.BusinessId,
            user.Id,
            newHash,
            DateTimeOffset.UtcNow.AddDays(30),
            existing.DeviceId));

        await _db.SaveChangesAsync(ct);

        var perms = user.Role?.Permissions.Select(p => p.PermissionKey).ToArray() ?? [];
        var accessToken = _tokenService.GenerateAccessToken(
            user.Id, user.BusinessId, user.Email, user.Role?.Name ?? "CASHIER", perms, existing.DeviceId);

        return new AuthResponse(
            user.Id, user.BusinessId, user.FullName, user.Email, user.Role?.Name ?? "CASHIER",
            perms, accessToken, newRawRefresh, business.ShopCode, business.Name);
    }

    public async Task<Unit> Handle(LogoutCommand request, CancellationToken ct)
    {
        using var _ = _tenantContext.BeginBypass();
        var tokenHash = _tokenService.HashRefreshToken(request.RefreshToken);
        var existing = await _db.RefreshTokens.IgnoreQueryFilters()
            .FirstOrDefaultAsync(t => !t.IsDeleted && t.TokenHash == tokenHash, ct);
        if (existing is not null && existing.IsActive)
        {
            existing.Revoke();
            await _db.SaveChangesAsync(ct);
        }
        return Unit.Value;
    }

    public async Task<IReadOnlyList<ShopUserDto>> Handle(GetShopUsersQuery request, CancellationToken ct)
    {
        var businessId = _currentUser.BusinessId
            ?? throw new UnauthorizedAppException("AUTH_003", "Missing business context.");

        return await _db.Users
            .AsNoTracking()
            .Include(u => u.Role)
            .Where(u => u.BusinessId == businessId && u.IsActive)
            .OrderBy(u => u.FullName)
            .Select(u => new ShopUserDto(u.Id, u.FullName, u.Email, u.Role != null ? u.Role.Name : "CASHIER"))
            .ToListAsync(ct);
    }

    private static void EnsureBusinessActive(Business business)
    {
        if (!business.IsSubscriptionActive())
            throw new UnauthorizedAppException("AUTH_004", "Shop subscription is suspended or expired. Please contact support.");
    }

    private async Task<AuthResponse> IssueSessionAsync(User user, Business business, Guid? deviceId, CancellationToken ct)
    {
        user.RecordLogin();
        var rawRefresh = _tokenService.GenerateRefreshTokenRaw();
        var refreshHash = _tokenService.HashRefreshToken(rawRefresh);

        _db.RefreshTokens.Add(RefreshToken.Create(
            user.BusinessId,
            user.Id,
            refreshHash,
            DateTimeOffset.UtcNow.AddDays(30),
            deviceId));

        await _db.SaveChangesAsync(ct);

        var perms = user.Role?.Permissions.Select(p => p.PermissionKey).ToArray() ?? [];
        var accessToken = _tokenService.GenerateAccessToken(
            user.Id, user.BusinessId, user.Email, user.Role?.Name ?? "CASHIER", perms, deviceId);

        return new AuthResponse(
            user.Id, user.BusinessId, user.FullName, user.Email, user.Role?.Name ?? "CASHIER",
            perms, accessToken, rawRefresh, business.ShopCode, business.Name);
    }
}

internal static class PinLockoutTracker
{
    private static readonly System.Collections.Concurrent.ConcurrentDictionary<string, (int Failures, DateTimeOffset? LockedUntil)> Entries = new();

    public static bool IsLockedOut(string key) =>
        Entries.TryGetValue(key, out var entry) && entry.LockedUntil.HasValue && entry.LockedUntil.Value > DateTimeOffset.UtcNow;

    public static void RecordFailure(string key)
    {
        Entries.AddOrUpdate(
            key,
            _ => (1, null),
            (_, existing) =>
            {
                if (existing.LockedUntil.HasValue && existing.LockedUntil.Value <= DateTimeOffset.UtcNow)
                    return (1, null);
                var count = existing.Failures + 1;
                return count >= 5
                    ? (count, DateTimeOffset.UtcNow.AddMinutes(5))
                    : (count, null);
            });
    }

    public static void Reset(string key) => Entries.TryRemove(key, out _);
}
