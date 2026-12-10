using BillMate.Domain.Common;
using BillMate.Domain.Enums;
using BillMate.Domain.Exceptions;
using BillMate.Domain.ValueObjects;

namespace BillMate.Domain.Entities;

public sealed class Business : BaseEntity, IAggregateRoot
{
    public string Name { get; private set; } = string.Empty;
    public string? LegalName { get; private set; }
    public string? Gstin { get; private set; }
    public string? Pan { get; private set; }
    public BusinessType BusinessType { get; private set; } = BusinessType.Retail;
    public bool IsComposition { get; private set; }
    public string AddressLine1 { get; private set; } = string.Empty;
    public string? AddressLine2 { get; private set; }
    public string City { get; private set; } = string.Empty;
    public string State { get; private set; } = string.Empty;
    public string StateCode { get; private set; } = "27";
    public string Pincode { get; private set; } = string.Empty;
    public string Phone { get; private set; } = string.Empty;
    public string? Email { get; private set; }
    public string? LogoPath { get; private set; }
    public string? SignaturePath { get; private set; }
    public short FinancialYearStartMonth { get; private set; } = 4;
    public string InvoicePrefix { get; private set; } = "INV";
    public string CurrencyCode { get; private set; } = "INR";
    public string ShopCode { get; private set; } = string.Empty;
    public BusinessStatus Status { get; private set; } = BusinessStatus.Active;
    public DateTimeOffset? SubscriptionExpiresAt { get; private set; }
    public Guid? ParentBusinessId { get; private set; }
    public string? BranchLabel { get; private set; }
    public string? PlanName { get; private set; }
    public BillingCycle BillingCycle { get; private set; } = BillingCycle.Monthly;
    public decimal SubscriptionAmount { get; private set; }
    public DateTimeOffset? NextBillingDate { get; private set; }

    private Business() { }

    public static Business Create(
        string name,
        string addressLine1,
        string city,
        string state,
        string stateCode,
        string pincode,
        string phone,
        string? gstin = null,
        bool isComposition = false,
        BusinessType businessType = BusinessType.Retail,
        string invoicePrefix = "INV",
        string? shopCode = null,
        BusinessStatus status = BusinessStatus.Active,
        DateTimeOffset? subscriptionExpiresAt = null)
    {
        if (string.IsNullOrWhiteSpace(name))
            throw new DomainException("VAL_020", "Business name is required.");
        if (string.IsNullOrWhiteSpace(stateCode) || stateCode.Trim().Length != 2)
            throw new DomainException("VAL_021", "Valid 2-digit Indian GST state code is required.");

        var validatedGstin = ValueObjects.Gstin.CreateOptional(gstin);
        if (validatedGstin is not null && validatedGstin.StateCode != stateCode.Trim())
            throw new DomainException("VAL_022", "Business GSTIN state code does not match selected state code.");

        var id = Guid.NewGuid();
        var normalizedCode = string.IsNullOrWhiteSpace(shopCode)
            ? $"SHOP-{id.ToString("N")[..6].ToUpperInvariant()}"
            : shopCode.Trim().ToUpperInvariant();

        return new Business
        {
            Id = id,
            BusinessId = id,
            Name = name.Trim(),
            Gstin = validatedGstin?.Value,
            Pan = validatedGstin?.Pan,
            BusinessType = businessType,
            IsComposition = isComposition,
            AddressLine1 = addressLine1.Trim(),
            City = city.Trim(),
            State = state.Trim(),
            StateCode = stateCode.Trim(),
            Pincode = pincode.Trim(),
            Phone = phone.Trim(),
            InvoicePrefix = string.IsNullOrWhiteSpace(invoicePrefix) ? "INV" : invoicePrefix.Trim().ToUpperInvariant(),
            ShopCode = normalizedCode,
            Status = status,
            SubscriptionExpiresAt = subscriptionExpiresAt
        };
    }

    public bool IsSubscriptionActive(DateTimeOffset? utcNow = null)
    {
        if (Status == BusinessStatus.Suspended)
            return false;
        if (SubscriptionExpiresAt.HasValue && SubscriptionExpiresAt.Value <= (utcNow ?? DateTimeOffset.UtcNow))
            return false;
        return true;
    }

    public void Suspend()
    {
        Status = BusinessStatus.Suspended;
        MarkUpdated();
    }

    public void Activate(DateTimeOffset? subscriptionExpiresAt = null)
    {
        Status = BusinessStatus.Active;
        if (subscriptionExpiresAt.HasValue)
            SubscriptionExpiresAt = subscriptionExpiresAt;
        MarkUpdated();
    }

    public void UpdateSubscription(BusinessStatus status, DateTimeOffset? subscriptionExpiresAt)
    {
        Status = status;
        SubscriptionExpiresAt = subscriptionExpiresAt;
        MarkUpdated();
    }

    public void UpdateProfile(string name, string? gstin, bool isComposition, string state, string stateCode)
    {
        if (string.IsNullOrWhiteSpace(name))
            throw new DomainException("VAL_020", "Business name is required.");

        var validatedGstin = ValueObjects.Gstin.CreateOptional(gstin);
        if (validatedGstin is not null && validatedGstin.StateCode != stateCode.Trim())
            throw new DomainException("VAL_022", "Business GSTIN state code does not match selected state code.");

        Name = name.Trim();
        Gstin = validatedGstin?.Value;
        Pan = validatedGstin?.Pan;
        IsComposition = isComposition;
        State = state.Trim();
        StateCode = stateCode.Trim();
        MarkUpdated();
    }

    public void AttachToParent(Guid parentBusinessId, string? branchLabel = null)
    {
        if (parentBusinessId == Guid.Empty || parentBusinessId == Id)
            throw new DomainException("VAL_023", "Invalid parent business reference.");

        ParentBusinessId = parentBusinessId;
        BranchLabel = string.IsNullOrWhiteSpace(branchLabel) ? null : branchLabel.Trim();
        MarkUpdated();
    }

    public void ConfigureBillingPlan(
        string? planName,
        BillingCycle billingCycle,
        decimal subscriptionAmount,
        DateTimeOffset? nextBillingDate)
    {
        if (subscriptionAmount < 0)
            throw new DomainException("VAL_024", "Subscription amount cannot be negative.");

        PlanName = string.IsNullOrWhiteSpace(planName) ? null : planName.Trim();
        BillingCycle = billingCycle;
        SubscriptionAmount = decimal.Round(subscriptionAmount, 2);
        NextBillingDate = nextBillingDate;
        MarkUpdated();
    }

    public void UpdateDetailsBySuperAdmin(
        string name,
        string addressLine1,
        string city,
        string state,
        string stateCode,
        string pincode,
        string phone,
        string? gstin,
        bool isComposition,
        BusinessType businessType,
        string invoicePrefix,
        string? branchLabel)
    {
        if (string.IsNullOrWhiteSpace(name))
            throw new DomainException("VAL_020", "Business name is required.");
        if (string.IsNullOrWhiteSpace(stateCode) || stateCode.Trim().Length != 2)
            throw new DomainException("VAL_021", "Valid 2-digit Indian GST state code is required.");

        var validatedGstin = ValueObjects.Gstin.CreateOptional(gstin);
        if (validatedGstin is not null && validatedGstin.StateCode != stateCode.Trim())
            throw new DomainException("VAL_022", "Business GSTIN state code does not match selected state code.");

        Name = name.Trim();
        AddressLine1 = addressLine1.Trim();
        City = city.Trim();
        State = state.Trim();
        StateCode = stateCode.Trim();
        Pincode = pincode.Trim();
        Phone = phone.Trim();
        Gstin = validatedGstin?.Value;
        Pan = validatedGstin?.Pan;
        IsComposition = isComposition;
        BusinessType = businessType;
        InvoicePrefix = string.IsNullOrWhiteSpace(invoicePrefix) ? "INV" : invoicePrefix.Trim().ToUpperInvariant();
        BranchLabel = string.IsNullOrWhiteSpace(branchLabel) ? null : branchLabel.Trim();
        MarkUpdated();
    }

    public DateTimeOffset ComputeNextCycleDate(DateTimeOffset fromDate) => BillingCycle switch
    {
        BillingCycle.Monthly => fromDate.AddMonths(1),
        BillingCycle.Quarterly => fromDate.AddMonths(3),
        BillingCycle.Yearly => fromDate.AddYears(1),
        _ => fromDate.AddMonths(1)
    };
}
