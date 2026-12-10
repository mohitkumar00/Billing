using System.Linq.Expressions;
using BillMate.Application.Common.Interfaces;
using BillMate.Domain.Common;
using BillMate.Domain.Entities;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Storage.ValueConversion;

namespace BillMate.Infrastructure.Persistence;

public sealed class UnauthenticatedTenantContext : ITenantContext
{
    private int _bypassDepth;
    public Guid? BusinessId => null;
    public bool IsSuperAdmin => false;
    public bool BypassTenantFilter => _bypassDepth > 0;

    public IDisposable BeginBypass()
    {
        _bypassDepth++;
        return new BypassScope(this);
    }

    private sealed class BypassScope(UnauthenticatedTenantContext owner) : IDisposable
    {
        private bool _disposed;
        public void Dispose()
        {
            if (_disposed) return;
            _disposed = true;
            if (owner._bypassDepth > 0) owner._bypassDepth--;
        }
    }
}

public sealed class AppDbContext : DbContext, IApplicationDbContext
{
    private readonly ITenantContext _tenantContext;

    internal ITenantContext TenantContext => _tenantContext;

    public AppDbContext(DbContextOptions<AppDbContext> options, ITenantContext? tenantContext = null) : base(options)
    {
        _tenantContext = tenantContext ?? new UnauthenticatedTenantContext();
    }

    public DbSet<Business> Businesses => Set<Business>();
    public DbSet<Role> Roles => Set<Role>();
    public DbSet<RolePermission> RolePermissions => Set<RolePermission>();
    public DbSet<User> Users => Set<User>();
    public DbSet<RefreshToken> RefreshTokens => Set<RefreshToken>();
    public DbSet<AuditLog> AuditLogs => Set<AuditLog>();

    public DbSet<TaxSlab> TaxSlabs => Set<TaxSlab>();
    public DbSet<HsnSacCode> HsnSacCodes => Set<HsnSacCode>();
    public DbSet<Category> Categories => Set<Category>();
    public DbSet<Product> Products => Set<Product>();
    public DbSet<ProductVariant> ProductVariants => Set<ProductVariant>();
    public DbSet<ProductBatch> ProductBatches => Set<ProductBatch>();

    public DbSet<Customer> Customers => Set<Customer>();
    public DbSet<Supplier> Suppliers => Set<Supplier>();

    public DbSet<Invoice> Invoices => Set<Invoice>();
    public DbSet<InvoiceItem> InvoiceItems => Set<InvoiceItem>();
    public DbSet<Payment> Payments => Set<Payment>();
    public DbSet<CreditNote> CreditNotes => Set<CreditNote>();

    public DbSet<PurchaseOrder> PurchaseOrders => Set<PurchaseOrder>();
    public DbSet<PurchaseOrderItem> PurchaseOrderItems => Set<PurchaseOrderItem>();
    public DbSet<SupplierPayment> SupplierPayments => Set<SupplierPayment>();
    public DbSet<StockMovement> StockMovements => Set<StockMovement>();

    public DbSet<ExpenseCategory> ExpenseCategories => Set<ExpenseCategory>();
    public DbSet<Expense> Expenses => Set<Expense>();
    public DbSet<LoyaltyTransaction> LoyaltyTransactions => Set<LoyaltyTransaction>();

    public DbSet<BackupLog> BackupLogs => Set<BackupLog>();
    public DbSet<AppSetting> AppSettings => Set<AppSetting>();
    public DbSet<Device> Devices => Set<Device>();
    public DbSet<SyncQueueItem> SyncQueue => Set<SyncQueueItem>();
    public DbSet<SubscriptionPayment> SubscriptionPayments => Set<SubscriptionPayment>();

    public override Task<int> SaveChangesAsync(CancellationToken cancellationToken = default)
    {
        EnforceTenantWriteGuard();
        return base.SaveChangesAsync(cancellationToken);
    }

    private void EnforceTenantWriteGuard()
    {
        if (_tenantContext.BypassTenantFilter || _tenantContext.IsSuperAdmin)
            return;

        var activeBusinessId = _tenantContext.BusinessId;
        if (!activeBusinessId.HasValue)
        {
            var hasTenantWrites = ChangeTracker.Entries<BaseEntity>().Any(e =>
                e.Entity is not Business &&
                e.State is EntityState.Added or EntityState.Modified or EntityState.Deleted);
            if (hasTenantWrites)
            {
                throw new UnauthorizedAccessException("Tenant write blocked: missing active BusinessId context.");
            }
            return;
        }

        foreach (var entry in ChangeTracker.Entries<BaseEntity>())
        {
            if (entry.Entity is Business)
                continue;

            if (entry.State is EntityState.Added or EntityState.Modified or EntityState.Deleted)
            {
                if (entry.Entity.BusinessId != activeBusinessId.Value)
                {
                    throw new UnauthorizedAccessException(
                        $"Cross-tenant write blocked for {entry.Entity.GetType().Name} (Entity BusinessId={entry.Entity.BusinessId}, Active={activeBusinessId.Value}).");
                }
            }
        }
    }

    public async Task<TResult> ExecuteInTransactionAsync<TResult>(
        Func<CancellationToken, Task<TResult>> operation,
        CancellationToken cancellationToken = default)
    {
        var strategy = Database.CreateExecutionStrategy();
        return await strategy.ExecuteAsync(async ct =>
        {
            await using var tx = await Database.BeginTransactionAsync(ct);
            var result = await operation(ct);
            await tx.CommitAsync(ct);
            return result;
        }, cancellationToken);
    }

    public async Task AcquireBusinessInvoiceLockAsync(Guid businessId, CancellationToken cancellationToken = default)
    {
        if (Database.ProviderName?.Contains("Npgsql", StringComparison.OrdinalIgnoreCase) == true)
        {
            var lockKey = BitConverter.ToInt64(businessId.ToByteArray(), 0);
            await Database.ExecuteSqlInterpolatedAsync($"SELECT pg_advisory_xact_lock({lockKey});", cancellationToken);
        }
    }

    protected override void OnModelCreating(ModelBuilder modelBuilder)
    {
        base.OnModelCreating(modelBuilder);
        modelBuilder.ApplyConfigurationsFromAssembly(typeof(AppDbContext).Assembly);

        var isSqlite = Database.ProviderName?.Contains("Sqlite", StringComparison.OrdinalIgnoreCase) == true;
        var dtoConverter = new DateTimeOffsetToBinaryConverter();
        var ctxExpr = Expression.Constant(this);

        foreach (var entityType in modelBuilder.Model.GetEntityTypes())
        {
            if (isSqlite)
            {
                foreach (var property in entityType.GetProperties())
                {
                    if (property.ClrType == typeof(DateTimeOffset) || property.ClrType == typeof(DateTimeOffset?))
                    {
                        property.SetValueConverter(dtoConverter);
                    }
                }
            }

            if (!typeof(BaseEntity).IsAssignableFrom(entityType.ClrType)) continue;

            var parameter = Expression.Parameter(entityType.ClrType, "e");
            var isDeletedProp = Expression.Property(parameter, nameof(BaseEntity.IsDeleted));
            Expression body = Expression.Equal(isDeletedProp, Expression.Constant(false));

            // Apply tenant isolation filter to every BaseEntity except Business itself
            if (entityType.ClrType != typeof(Business))
            {
                var tenantField = Expression.Field(ctxExpr, nameof(_tenantContext));
                var bypassProp = Expression.Property(tenantField, nameof(ITenantContext.BypassTenantFilter));
                var superAdminProp = Expression.Property(tenantField, nameof(ITenantContext.IsSuperAdmin));
                var bypassOrAdmin = Expression.OrElse(bypassProp, superAdminProp);

                var ctxBizProp = Expression.Property(tenantField, nameof(ITenantContext.BusinessId));
                var entityBizProp = Expression.Convert(
                    Expression.Property(parameter, nameof(BaseEntity.BusinessId)),
                    typeof(Guid?));
                var bizMatch = Expression.AndAlso(
                    Expression.Property(ctxBizProp, nameof(Nullable<Guid>.HasValue)),
                    Expression.Equal(entityBizProp, ctxBizProp));

                var tenantFilter = Expression.OrElse(bypassOrAdmin, bizMatch);
                body = Expression.AndAlso(body, tenantFilter);
            }

            var filter = Expression.Lambda(body, parameter);
            modelBuilder.Entity(entityType.ClrType).HasQueryFilter(filter);
        }
    }
}
