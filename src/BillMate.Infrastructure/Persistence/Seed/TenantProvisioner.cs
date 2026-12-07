using BillMate.Application.Common.Interfaces;
using BillMate.Domain.Entities;

namespace BillMate.Infrastructure.Persistence.Seed;

/// <summary>
/// Provisions default roles, permissions, admin user, GST slabs, HSN/SAC codes, and expense categories for a newly onboarded business.
/// </summary>
public sealed class TenantProvisioner : ITenantProvisioner
{
    private readonly AppDbContext _db;
    private readonly IPasswordHasher _passwordHasher;

    public TenantProvisioner(AppDbContext db, IPasswordHasher passwordHasher)
    {
        _db = db;
        _passwordHasher = passwordHasher;
    }

    public async Task ProvisionDefaultsAsync(
        Guid businessId,
        string adminFullName,
        string adminEmail,
        string adminPassword,
        string? adminPhone = null,
        string adminPin = "1234",
        CancellationToken cancellationToken = default)
    {
        using var _ = _db.TenantContext.BeginBypass();

        var adminRole = Role.Create(businessId, "ADMIN", "Shop owner with full system access", isSystemRole: true);
        foreach (var perm in new[]
        {
            "invoices.create", "invoices.discount.high", "invoices.cancel", "products.cost.view",
            "products.manage", "purchases.manage", "reports.gst", "settings.manage", "backup.manage"
        })
        {
            adminRole.GrantPermission(perm);
        }

        var managerRole = Role.Create(businessId, "MANAGER", "Store manager", isSystemRole: true);
        foreach (var perm in new[]
        {
            "invoices.create", "invoices.discount.high", "invoices.cancel",
            "products.manage", "purchases.manage"
        })
        {
            managerRole.GrantPermission(perm);
        }

        var cashierRole = Role.Create(businessId, "CASHIER", "POS billing operator", isSystemRole: true);
        cashierRole.GrantPermission("invoices.create");

        var accountantRole = Role.Create(businessId, "ACCOUNTANT", "Finance & GST compliance", isSystemRole: true);
        foreach (var perm in new[] { "products.cost.view", "reports.gst" })
        {
            accountantRole.GrantPermission(perm);
        }

        _db.Roles.AddRange(adminRole, managerRole, cashierRole, accountantRole);

        var adminUser = User.Create(
            businessId: businessId,
            roleId: adminRole.Id,
            fullName: adminFullName,
            email: adminEmail,
            passwordHash: _passwordHasher.Hash(adminPassword),
            phone: adminPhone,
            pinHash: string.IsNullOrWhiteSpace(adminPin) ? null : _passwordHasher.Hash(adminPin));
        _db.Users.Add(adminUser);

        var slab0 = TaxSlab.Create(businessId, "GST 0% (Exempt)", 0m);
        var slab5 = TaxSlab.Create(businessId, "GST 5%", 5m);
        var slab12 = TaxSlab.Create(businessId, "GST 12%", 12m);
        var slab18 = TaxSlab.Create(businessId, "GST 18%", 18m, isDefault: true);
        var slab28 = TaxSlab.Create(businessId, "GST 28%", 28m);
        _db.TaxSlabs.AddRange(slab0, slab5, slab12, slab18, slab28);

        _db.HsnSacCodes.AddRange(
            HsnSacCode.Create(businessId, "1006", "HSN", "Rice (Non-branded / Packaged)", slab0.Id),
            HsnSacCode.Create(businessId, "1905", "HSN", "Bread, Pastry, Cakes, Biscuits", slab18.Id),
            HsnSacCode.Create(businessId, "2202", "HSN", "Aerated & Bottled Beverages", slab28.Id),
            HsnSacCode.Create(businessId, "3401", "HSN", "Soap & Washing Preparations", slab18.Id),
            HsnSacCode.Create(businessId, "6109", "HSN", "T-shirts & Apparels", slab5.Id),
            HsnSacCode.Create(businessId, "8517", "HSN", "Mobile Phones & Telecom Accessories", slab18.Id),
            HsnSacCode.Create(businessId, "998314", "SAC", "IT & Repair Services", slab18.Id));

        _db.ExpenseCategories.AddRange(
            ExpenseCategory.Create(businessId, "Shop Rent", "Monthly premise rent"),
            ExpenseCategory.Create(businessId, "Electricity & Utilities", "Power, water, internet"),
            ExpenseCategory.Create(businessId, "Staff Tea & Misc", "Daily petty cash expenses"),
            ExpenseCategory.Create(businessId, "Transport & Freight", "Inward/outward delivery charges"));

        await _db.SaveChangesAsync(cancellationToken);
    }
}
