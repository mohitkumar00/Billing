using System.Text.Json;
using BillMate.Application.Common.Exceptions;
using BillMate.Application.Common.Interfaces;
using BillMate.Domain.Entities;
using BillMate.Domain.Enums;
using FluentValidation;
using MediatR;
using Microsoft.EntityFrameworkCore;

namespace BillMate.Application.Features.SuperAdmin;

public sealed record SubscriptionPaymentDto(
    Guid Id,
    Guid BusinessId,
    string ShopCode,
    string ShopName,
    string? BranchLabel,
    decimal Amount,
    DateTimeOffset DueDate,
    DateTimeOffset? PaidAt,
    SubscriptionPaymentStatus Status,
    PaymentMode? PaymentMode,
    string? ReferenceNumber,
    DateTimeOffset? PeriodStart,
    DateTimeOffset? PeriodEnd,
    string? Notes,
    DateTimeOffset CreatedAt);

public sealed record SubscriptionPaymentsDashboardDto(
    decimal CollectedThisMonth,
    decimal UpcomingNext30Days,
    decimal OverdueTotal,
    int OverdueCount,
    int TotalScheduledCount,
    IReadOnlyList<SubscriptionPaymentDto> Items);

public sealed record GetSubscriptionPaymentsQuery(
    Guid? BusinessId = null,
    SubscriptionPaymentStatus? Status = null,
    string? Search = null) : IQuery<SubscriptionPaymentsDashboardDto>;

public sealed record CreateSubscriptionPaymentCommand(
    Guid BusinessId,
    decimal Amount,
    DateTimeOffset DueDate,
    bool MarkAsPaid = false,
    PaymentMode? PaymentMode = null,
    string? ReferenceNumber = null,
    DateTimeOffset? PaidAt = null,
    bool ExtendSubscription = true,
    DateTimeOffset? NewSubscriptionExpiresAt = null,
    bool ScheduleNextCycle = true,
    string? Notes = null) : ICommand<SubscriptionPaymentDto>;

public sealed record CollectSubscriptionPaymentCommand(
    Guid PaymentId,
    PaymentMode PaymentMode,
    string? ReferenceNumber = null,
    DateTimeOffset? PaidAt = null,
    bool ExtendSubscription = true,
    DateTimeOffset? NewSubscriptionExpiresAt = null,
    bool ScheduleNextCycle = true,
    string? Notes = null) : ICommand<SubscriptionPaymentDto>;

public sealed record CollectSubscriptionPaymentBody(
    PaymentMode PaymentMode,
    string? ReferenceNumber = null,
    DateTimeOffset? PaidAt = null,
    bool ExtendSubscription = true,
    DateTimeOffset? NewSubscriptionExpiresAt = null,
    bool ScheduleNextCycle = true,
    string? Notes = null);

public sealed record CancelSubscriptionPaymentCommand(
    Guid PaymentId,
    string? Notes = null) : ICommand<Unit>;

public sealed class CreateSubscriptionPaymentValidator : AbstractValidator<CreateSubscriptionPaymentCommand>
{
    public CreateSubscriptionPaymentValidator()
    {
        RuleFor(x => x.BusinessId).NotEmpty();
        RuleFor(x => x.Amount).GreaterThan(0m);
        RuleFor(x => x.PaymentMode).NotNull().When(x => x.MarkAsPaid);
    }
}

internal sealed class SuperAdminPaymentHandlers :
    IRequestHandler<GetSubscriptionPaymentsQuery, SubscriptionPaymentsDashboardDto>,
    IRequestHandler<CreateSubscriptionPaymentCommand, SubscriptionPaymentDto>,
    IRequestHandler<CollectSubscriptionPaymentCommand, SubscriptionPaymentDto>,
    IRequestHandler<CancelSubscriptionPaymentCommand, Unit>
{
    private readonly IApplicationDbContext _db;
    private readonly ITenantContext _tenantContext;

    public SuperAdminPaymentHandlers(IApplicationDbContext db, ITenantContext tenantContext)
    {
        _db = db;
        _tenantContext = tenantContext;
    }

    public async Task<SubscriptionPaymentsDashboardDto> Handle(GetSubscriptionPaymentsQuery request, CancellationToken ct)
    {
        using var _ = _tenantContext.BeginBypass();

        var now = DateTimeOffset.UtcNow;
        var monthStart = new DateTimeOffset(now.Year, now.Month, 1, 0, 0, 0, TimeSpan.Zero);
        var next30Days = now.AddDays(30);

        var query = _db.SubscriptionPayments.IgnoreQueryFilters().AsNoTracking()
            .Where(p => !p.IsDeleted);

        if (request.BusinessId.HasValue)
            query = query.Where(p => p.BusinessId == request.BusinessId.Value);

        var payments = await query.OrderByDescending(p => p.DueDate).ToListAsync(ct);

        var businessIds = payments.Select(p => p.BusinessId).Distinct().ToList();
        var shops = await _db.Businesses.IgnoreQueryFilters().AsNoTracking()
            .Where(b => businessIds.Contains(b.Id))
            .ToDictionaryAsync(b => b.Id, b => new { b.ShopCode, b.Name, b.BranchLabel }, ct);

        var dtos = payments.Select(p =>
        {
            shops.TryGetValue(p.BusinessId, out var shop);
            var effectiveStatus = p.Status == SubscriptionPaymentStatus.Scheduled && p.DueDate < now
                ? SubscriptionPaymentStatus.Overdue
                : p.Status;

            return new SubscriptionPaymentDto(
                p.Id,
                p.BusinessId,
                shop?.ShopCode ?? "—",
                shop?.Name ?? "Unknown Shop",
                shop?.BranchLabel,
                p.Amount,
                p.DueDate,
                p.PaidAt,
                effectiveStatus,
                p.PaymentMode,
                p.ReferenceNumber,
                p.PeriodStart,
                p.PeriodEnd,
                p.Notes,
                p.CreatedAt);
        }).ToList();

        var collectedThisMonth = dtos
            .Where(d => d.Status == SubscriptionPaymentStatus.Paid && d.PaidAt.HasValue && d.PaidAt.Value >= monthStart)
            .Sum(d => d.Amount);

        var upcomingNext30Days = dtos
            .Where(d => d.Status == SubscriptionPaymentStatus.Scheduled && d.DueDate >= now && d.DueDate <= next30Days)
            .Sum(d => d.Amount);

        var overdueItems = dtos.Where(d => d.Status == SubscriptionPaymentStatus.Overdue).ToList();
        var overdueTotal = overdueItems.Sum(d => d.Amount);
        var totalScheduledCount = dtos.Count(d => d.Status == SubscriptionPaymentStatus.Scheduled);

        IEnumerable<SubscriptionPaymentDto> filtered = dtos;
        if (request.Status.HasValue)
            filtered = filtered.Where(d => d.Status == request.Status.Value);

        if (!string.IsNullOrWhiteSpace(request.Search))
        {
            var term = request.Search.Trim().ToLowerInvariant();
            filtered = filtered.Where(d =>
                d.ShopCode.ToLowerInvariant().Contains(term) ||
                d.ShopName.ToLowerInvariant().Contains(term) ||
                (d.ReferenceNumber != null && d.ReferenceNumber.ToLowerInvariant().Contains(term)) ||
                (d.Notes != null && d.Notes.ToLowerInvariant().Contains(term)));
        }

        return new SubscriptionPaymentsDashboardDto(
            collectedThisMonth,
            upcomingNext30Days,
            overdueTotal,
            overdueItems.Count,
            totalScheduledCount,
            filtered.ToArray());
    }

    public async Task<SubscriptionPaymentDto> Handle(CreateSubscriptionPaymentCommand request, CancellationToken ct)
    {
        using var _ = _tenantContext.BeginBypass();

        var business = await _db.Businesses
            .FirstOrDefaultAsync(b => !b.IsDeleted && b.Id == request.BusinessId, ct)
            ?? throw new NotFoundException("BUS_001", "Shop not found.");

        SubscriptionPayment payment;
        if (request.MarkAsPaid)
        {
            payment = SubscriptionPayment.RecordPaid(
                business.Id,
                request.Amount,
                request.DueDate,
                request.PaymentMode ?? PaymentMode.Upi,
                request.ReferenceNumber,
                request.PaidAt,
                notes: request.Notes);

            ApplyCollectionEffects(
                business,
                payment,
                request.ExtendSubscription,
                request.NewSubscriptionExpiresAt,
                request.ScheduleNextCycle);
        }
        else
        {
            payment = SubscriptionPayment.Schedule(
                business.Id,
                request.Amount,
                request.DueDate,
                notes: request.Notes);

            if (!business.NextBillingDate.HasValue || request.DueDate < business.NextBillingDate.Value)
            {
                business.ConfigureBillingPlan(
                    business.PlanName,
                    business.BillingCycle,
                    business.SubscriptionAmount > 0 ? business.SubscriptionAmount : request.Amount,
                    request.DueDate);
            }
        }

        _db.SubscriptionPayments.Add(payment);

        _db.AuditLogs.Add(AuditLog.Create(
            business.Id,
            null,
            nameof(SubscriptionPayment),
            payment.Id,
            request.MarkAsPaid ? "SA_RECORD_PAY" : "SA_SCHEDULE_PAY",
            null,
            JsonSerializer.Serialize(new
            {
                business.ShopCode,
                payment.Amount,
                payment.DueDate,
                Status = payment.Status.ToString(),
                payment.ReferenceNumber
            })));

        await _db.SaveChangesAsync(ct);

        var now = DateTimeOffset.UtcNow;
        var effectiveStatus = payment.Status == SubscriptionPaymentStatus.Scheduled && payment.DueDate < now
            ? SubscriptionPaymentStatus.Overdue
            : payment.Status;

        return new SubscriptionPaymentDto(
            payment.Id,
            business.Id,
            business.ShopCode,
            business.Name,
            business.BranchLabel,
            payment.Amount,
            payment.DueDate,
            payment.PaidAt,
            effectiveStatus,
            payment.PaymentMode,
            payment.ReferenceNumber,
            payment.PeriodStart,
            payment.PeriodEnd,
            payment.Notes,
            payment.CreatedAt);
    }

    public async Task<SubscriptionPaymentDto> Handle(CollectSubscriptionPaymentCommand request, CancellationToken ct)
    {
        using var _ = _tenantContext.BeginBypass();

        var payment = await _db.SubscriptionPayments.IgnoreQueryFilters()
            .FirstOrDefaultAsync(p => !p.IsDeleted && p.Id == request.PaymentId, ct)
            ?? throw new NotFoundException("PAY_001", "Subscription payment not found.");

        var business = await _db.Businesses
            .FirstOrDefaultAsync(b => !b.IsDeleted && b.Id == payment.BusinessId, ct)
            ?? throw new NotFoundException("BUS_001", "Shop not found.");

        payment.MarkPaid(request.PaymentMode, request.ReferenceNumber, request.PaidAt, request.Notes);

        ApplyCollectionEffects(
            business,
            payment,
            request.ExtendSubscription,
            request.NewSubscriptionExpiresAt,
            request.ScheduleNextCycle);

        _db.AuditLogs.Add(AuditLog.Create(
            business.Id,
            null,
            nameof(SubscriptionPayment),
            payment.Id,
            "SA_COLLECT_PAY",
            null,
            JsonSerializer.Serialize(new
            {
                business.ShopCode,
                payment.Amount,
                PaymentMode = request.PaymentMode.ToString(),
                payment.ReferenceNumber,
                business.SubscriptionExpiresAt,
                business.NextBillingDate
            })));

        await _db.SaveChangesAsync(ct);

        return new SubscriptionPaymentDto(
            payment.Id,
            business.Id,
            business.ShopCode,
            business.Name,
            business.BranchLabel,
            payment.Amount,
            payment.DueDate,
            payment.PaidAt,
            payment.Status,
            payment.PaymentMode,
            payment.ReferenceNumber,
            payment.PeriodStart,
            payment.PeriodEnd,
            payment.Notes,
            payment.CreatedAt);
    }

    public async Task<Unit> Handle(CancelSubscriptionPaymentCommand request, CancellationToken ct)
    {
        using var _ = _tenantContext.BeginBypass();

        var payment = await _db.SubscriptionPayments.IgnoreQueryFilters()
            .FirstOrDefaultAsync(p => !p.IsDeleted && p.Id == request.PaymentId, ct)
            ?? throw new NotFoundException("PAY_001", "Subscription payment not found.");

        payment.Cancel(request.Notes);

        _db.AuditLogs.Add(AuditLog.Create(
            payment.BusinessId,
            null,
            nameof(SubscriptionPayment),
            payment.Id,
            "SA_CANCEL_PAY",
            null,
            JsonSerializer.Serialize(new { payment.Amount, request.Notes })));

        await _db.SaveChangesAsync(ct);
        return Unit.Value;
    }

    private void ApplyCollectionEffects(
        Business business,
        SubscriptionPayment collectedPayment,
        bool extendSubscription,
        DateTimeOffset? newSubscriptionExpiresAt,
        bool scheduleNextCycle)
    {
        var now = DateTimeOffset.UtcNow;

        if (extendSubscription)
        {
            DateTimeOffset nextExpiry;
            if (newSubscriptionExpiresAt.HasValue)
            {
                nextExpiry = newSubscriptionExpiresAt.Value;
            }
            else
            {
                var baseDate = business.SubscriptionExpiresAt.HasValue && business.SubscriptionExpiresAt.Value > now
                    ? business.SubscriptionExpiresAt.Value
                    : now;
                nextExpiry = business.ComputeNextCycleDate(baseDate);
            }

            business.Activate(nextExpiry);
        }

        if (scheduleNextCycle)
        {
            var recurringAmount = business.SubscriptionAmount > 0 ? business.SubscriptionAmount : collectedPayment.Amount;
            var nextDueBase = collectedPayment.DueDate > now ? collectedPayment.DueDate : now;
            var nextDueDate = business.ComputeNextCycleDate(nextDueBase);

            business.ConfigureBillingPlan(
                business.PlanName,
                business.BillingCycle,
                recurringAmount,
                nextDueDate);

            _db.SubscriptionPayments.Add(SubscriptionPayment.Schedule(
                business.Id,
                recurringAmount,
                nextDueDate,
                periodStart: nextDueBase,
                periodEnd: nextDueDate,
                notes: "Auto-scheduled next billing cycle"));
        }
    }
}
