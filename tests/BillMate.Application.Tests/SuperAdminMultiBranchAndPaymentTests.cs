using BillMate.Application;
using BillMate.Application.Common.Exceptions;
using BillMate.Application.Common.Interfaces;
using BillMate.Application.Features.SuperAdmin;
using BillMate.Domain.Enums;
using BillMate.Infrastructure.Persistence;
using BillMate.Infrastructure.Persistence.Interceptors;
using BillMate.Infrastructure.Persistence.Seed;
using BillMate.Infrastructure.Services;
using MediatR;
using Microsoft.Data.Sqlite;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using NSubstitute;

namespace BillMate.Application.Tests;

public sealed class SuperAdminMultiBranchAndPaymentTests : IAsyncLifetime
{
    private readonly SqliteConnection _connection = new("Filename=:memory:");
    private ServiceProvider _provider = null!;
    private SuperAdminTestContext _tenantCtx = null!;

    public async Task InitializeAsync()
    {
        await _connection.OpenAsync();
        _tenantCtx = new SuperAdminTestContext();
        var broadcaster = Substitute.For<ISyncBroadcaster>();
        var tokenService = Substitute.For<ITokenService>();
        tokenService.GenerateAccessToken(Arg.Any<Guid>(), Arg.Any<Guid>(), Arg.Any<string>(), Arg.Any<string>(), Arg.Any<IEnumerable<string>>(), Arg.Any<Guid?>())
            .Returns("mock.superadmin.jwt");

        var services = new ServiceCollection();
        services.AddLogging();
        services.AddSingleton<ICurrentUserService>(_tenantCtx);
        services.AddSingleton<ITenantContext>(_tenantCtx);
        services.AddSingleton<IPasswordHasher, BcryptPasswordHasher>();
        services.AddSingleton(broadcaster);
        services.AddSingleton(tokenService);
        services.AddScoped<AuditableAndAuditLogInterceptor>();
        services.AddScoped<ITenantProvisioner, TenantProvisioner>();
        services.AddDbContext<AppDbContext>((sp, opts) =>
            opts.UseSqlite(_connection).AddInterceptors(sp.GetRequiredService<AuditableAndAuditLogInterceptor>()));
        services.AddScoped<IApplicationDbContext>(sp => sp.GetRequiredService<AppDbContext>());
        services.AddApplication();

        _provider = services.BuildServiceProvider();

        using var scope = _provider.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        await db.Database.EnsureCreatedAsync();
    }

    public async Task DisposeAsync()
    {
        await _provider.DisposeAsync();
        await _connection.DisposeAsync();
    }

    [Fact]
    public async Task OnboardBranch_LinksToParent_AndSupportsCascadeStatusUpdate()
    {
        using var scope = _provider.CreateScope();
        var sender = scope.ServiceProvider.GetRequiredService<ISender>();

        var parent = await sender.Send(new OnboardShopCommand(
            ShopName: "Sharma Electronics",
            ShopCode: "SHARMA-HQ",
            AddressLine1: "MG Road",
            City: "Pune",
            State: "Maharashtra",
            StateCode: "27",
            Pincode: "411001",
            Phone: "9876543210",
            AdminFullName: "Rajesh Sharma",
            AdminEmail: "rajesh@sharma.in",
            AdminPassword: "Password123",
            PlanName: "Multi-Branch Pro",
            BillingCycle: BillingCycle.Monthly,
            SubscriptionAmount: 1999m,
            NextBillingDate: DateTimeOffset.UtcNow.AddDays(10)));

        var branch = await sender.Send(new OnboardShopCommand(
            ShopName: "Sharma Electronics",
            ShopCode: "SHARMA-BR2",
            AddressLine1: "FC Road",
            City: "Pune",
            State: "Maharashtra",
            StateCode: "27",
            Pincode: "411004",
            Phone: "9876543211",
            AdminFullName: "Rajesh Sharma",
            AdminEmail: "rajesh@sharma.in",
            AdminPassword: "Password123",
            ParentBusinessId: parent.Id,
            BranchLabel: "FC Road Branch",
            SubscriptionAmount: 0m));

        Assert.Equal(parent.Id, branch.ParentBusinessId);
        Assert.Equal("SHARMA-HQ", branch.ParentShopCode);
        Assert.Equal("FC Road Branch", branch.BranchLabel);

        // Cannot attach a branch to another branch (1-level hierarchy)
        await Assert.ThrowsAsync<ValidationAppException>(() => sender.Send(new OnboardShopCommand(
            ShopName: "Sharma Sub-Branch",
            ShopCode: "SHARMA-BR3",
            AddressLine1: "Baner",
            City: "Pune",
            State: "Maharashtra",
            StateCode: "27",
            Pincode: "411045",
            Phone: "9876543212",
            AdminFullName: "Rajesh Sharma",
            AdminEmail: "rajesh@sharma.in",
            AdminPassword: "Password123",
            ParentBusinessId: branch.Id)));

        // Cascade suspend to branch
        await sender.Send(new UpdateShopStatusCommand(parent.Id, BusinessStatus.Suspended, null, ApplyToBranches: true));

        var shops = await sender.Send(new GetShopsQuery());
        var updatedParent = shops.Single(s => s.Id == parent.Id);
        var updatedBranch = shops.Single(s => s.Id == branch.Id);

        Assert.Equal(BusinessStatus.Suspended, updatedParent.Status);
        Assert.Equal(BusinessStatus.Suspended, updatedBranch.Status);
        Assert.Equal(1, updatedParent.BranchCount);

        var detail = await sender.Send(new GetShopDetailQuery(parent.Id));
        Assert.Single(detail.Branches);
        Assert.Single(detail.RecentPayments);
    }

    [Fact]
    public async Task CollectSubscriptionPayment_MarksPaid_ExtendsExpiry_AndSchedulesNextCycle()
    {
        using var scope = _provider.CreateScope();
        var sender = scope.ServiceProvider.GetRequiredService<ISender>();

        var dueDate = DateTimeOffset.UtcNow.AddDays(5);
        var shop = await sender.Send(new OnboardShopCommand(
            ShopName: "Patel Mart",
            ShopCode: "PATEL01",
            AddressLine1: "Station Road",
            City: "Surat",
            State: "Gujarat",
            StateCode: "24",
            Pincode: "395003",
            Phone: "9988776655",
            AdminFullName: "Amit Patel",
            AdminEmail: "amit@patelmart.in",
            AdminPassword: "Password123",
            Status: BusinessStatus.Trial,
            SubscriptionExpiresAt: DateTimeOffset.UtcNow.AddDays(2),
            PlanName: "Pro",
            BillingCycle: BillingCycle.Monthly,
            SubscriptionAmount: 999m,
            NextBillingDate: dueDate));

        // Add an overdue payment too
        await sender.Send(new CreateSubscriptionPaymentCommand(
            shop.Id,
            499m,
            DateTimeOffset.UtcNow.AddDays(-3),
            MarkAsPaid: false,
            Notes: "Setup fee"));

        var dashboardBefore = await sender.Send(new GetSubscriptionPaymentsQuery(BusinessId: shop.Id));
        Assert.Equal(999m, dashboardBefore.UpcomingNext30Days);
        Assert.Equal(499m, dashboardBefore.OverdueTotal);
        Assert.Equal(1, dashboardBefore.OverdueCount);

        var scheduledPayment = dashboardBefore.Items.Single(i => i.Amount == 999m);

        var collected = await sender.Send(new CollectSubscriptionPaymentCommand(
            scheduledPayment.Id,
            PaymentMode.Upi,
            "UTR123456789",
            ExtendSubscription: true,
            ScheduleNextCycle: true,
            Notes: "Paid via GPay"));

        Assert.Equal(SubscriptionPaymentStatus.Paid, collected.Status);
        Assert.Equal(PaymentMode.Upi, collected.PaymentMode);
        Assert.Equal("UTR123456789", collected.ReferenceNumber);

        var dashboardAfter = await sender.Send(new GetSubscriptionPaymentsQuery(BusinessId: shop.Id));
        Assert.Equal(999m, dashboardAfter.CollectedThisMonth);
        // Original 999m became Paid, and a new 999m Scheduled payment was auto-created for next month
        Assert.Equal(1, dashboardAfter.TotalScheduledCount);

        var refreshedShop = (await sender.Send(new GetShopsQuery(Search: "PATEL01"))).Single();
        Assert.Equal(BusinessStatus.Active, refreshedShop.Status);
        Assert.True(refreshedShop.SubscriptionExpiresAt > DateTimeOffset.UtcNow.AddDays(20));

        var auditLogs = await sender.Send(new GetSuperAdminAuditLogsQuery(BusinessId: shop.Id));
        Assert.Contains(auditLogs, l => l.Action == "SA_ONBOARD_SHOP");
        Assert.Contains(auditLogs, l => l.Action == "SA_COLLECT_PAY");
    }

    private sealed class SuperAdminTestContext : ICurrentUserService, ITenantContext
    {
        private int _bypassDepth;

        public Guid? UserId => Guid.Empty;
        public Guid? BusinessId => null;
        public Guid? DeviceId => null;
        public string? Email => "superadmin@billmate.local";
        public string? Role => "SUPER_ADMIN";
        public string? IpAddress => null;
        public IReadOnlyCollection<string> Permissions => ["superadmin.manage"];
        public bool IsAuthenticated => true;
        public bool IsSuperAdmin => true;
        public bool BypassTenantFilter => _bypassDepth > 0;
        public bool HasPermission(string permission) => true;

        public IDisposable BeginBypass()
        {
            _bypassDepth++;
            return new BypassScope(this);
        }

        private sealed class BypassScope(SuperAdminTestContext owner) : IDisposable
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
}
