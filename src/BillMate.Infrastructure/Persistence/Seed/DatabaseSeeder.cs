using BillMate.Application.Common.Interfaces;
using BillMate.Domain.Entities;
using BillMate.Domain.Enums;
using Microsoft.EntityFrameworkCore;

namespace BillMate.Infrastructure.Persistence.Seed;

/// <summary>
/// Idempotently seeds default business, system roles/permissions, Indian GST slabs, starter HSN/SAC codes, and expense categories.
/// </summary>
public static class DatabaseSeeder
{
    public static async Task SeedDefaultsAsync(
        AppDbContext db,
        IPasswordHasher passwordHasher,
        string businessName = "BillMate Demo Shop",
        string state = "Maharashtra",
        string stateCode = "27",
        string adminEmail = "admin@billmate.local",
        string adminPassword = "ChangeMe@123",
        string shopCode = "DEMO01",
        CancellationToken cancellationToken = default)
    {
        if (await db.Businesses.IgnoreQueryFilters().AnyAsync(cancellationToken))
            return;

        var business = Business.Create(
            name: businessName,
            addressLine1: "Main Market Road",
            city: "Mumbai",
            state: state,
            stateCode: stateCode,
            pincode: "400001",
            phone: "9800000000",
            businessType: BusinessType.Retail,
            invoicePrefix: "INV",
            shopCode: shopCode,
            status: BusinessStatus.Active);

        db.Businesses.Add(business);
        await db.SaveChangesAsync(cancellationToken);

        var provisioner = new TenantProvisioner(db, passwordHasher);
        await provisioner.ProvisionDefaultsAsync(
            business.Id,
            "Shop Administrator",
            adminEmail,
            adminPassword,
            "9800000000",
            "1234",
            cancellationToken);
    }
}
