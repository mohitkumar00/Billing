using BillMate.Domain.Common;
using BillMate.Domain.Enums;
using BillMate.Domain.Exceptions;

namespace BillMate.Domain.Entities;

/// <summary>
/// Platform-level subscription payment or scheduled receivable for a shop/branch.
/// </summary>
public sealed class SubscriptionPayment : BaseEntity, IAggregateRoot
{
    public decimal Amount { get; private set; }
    public DateTimeOffset DueDate { get; private set; }
    public DateTimeOffset? PaidAt { get; private set; }
    public SubscriptionPaymentStatus Status { get; private set; } = SubscriptionPaymentStatus.Scheduled;
    public PaymentMode? PaymentMode { get; private set; }
    public string? ReferenceNumber { get; private set; }
    public DateTimeOffset? PeriodStart { get; private set; }
    public DateTimeOffset? PeriodEnd { get; private set; }
    public string? Notes { get; private set; }

    private SubscriptionPayment() { }

    public static SubscriptionPayment Schedule(
        Guid businessId,
        decimal amount,
        DateTimeOffset dueDate,
        DateTimeOffset? periodStart = null,
        DateTimeOffset? periodEnd = null,
        string? notes = null)
    {
        if (businessId == Guid.Empty)
            throw new DomainException("VAL_090", "BusinessId is required for a subscription payment.");
        if (amount <= 0)
            throw new DomainException("VAL_091", "Subscription payment amount must be greater than zero.");

        return new SubscriptionPayment
        {
            BusinessId = businessId,
            Amount = decimal.Round(amount, 2),
            DueDate = dueDate,
            Status = SubscriptionPaymentStatus.Scheduled,
            PeriodStart = periodStart,
            PeriodEnd = periodEnd,
            Notes = string.IsNullOrWhiteSpace(notes) ? null : notes.Trim()
        };
    }

    public static SubscriptionPayment RecordPaid(
        Guid businessId,
        decimal amount,
        DateTimeOffset dueDate,
        PaymentMode paymentMode,
        string? referenceNumber = null,
        DateTimeOffset? paidAt = null,
        DateTimeOffset? periodStart = null,
        DateTimeOffset? periodEnd = null,
        string? notes = null)
    {
        var payment = Schedule(businessId, amount, dueDate, periodStart, periodEnd, notes);
        payment.MarkPaid(paymentMode, referenceNumber, paidAt, notes);
        return payment;
    }

    public void MarkPaid(
        PaymentMode paymentMode,
        string? referenceNumber = null,
        DateTimeOffset? paidAt = null,
        string? notes = null)
    {
        if (Status == SubscriptionPaymentStatus.Cancelled)
            throw new DomainException("VAL_092", "Cannot collect a cancelled subscription payment.");

        Status = SubscriptionPaymentStatus.Paid;
        PaymentMode = paymentMode;
        ReferenceNumber = string.IsNullOrWhiteSpace(referenceNumber) ? null : referenceNumber.Trim();
        PaidAt = paidAt ?? DateTimeOffset.UtcNow;
        if (!string.IsNullOrWhiteSpace(notes))
            Notes = notes.Trim();
        MarkUpdated();
    }

    public void Cancel(string? notes = null)
    {
        if (Status == SubscriptionPaymentStatus.Paid)
            throw new DomainException("VAL_093", "Cannot cancel an already paid subscription payment.");

        Status = SubscriptionPaymentStatus.Cancelled;
        if (!string.IsNullOrWhiteSpace(notes))
            Notes = notes.Trim();
        MarkUpdated();
    }
}
