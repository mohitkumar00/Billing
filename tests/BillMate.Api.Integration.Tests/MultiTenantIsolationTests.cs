using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text.Json;
using System.Text.Json.Serialization;
using BillMate.Application.Common.Interfaces;
using BillMate.Application.Features.Auth;
using BillMate.Application.Features.Products;
using BillMate.Application.Features.SuperAdmin;
using BillMate.Domain.Enums;
using BillMate.Infrastructure.Persistence;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using Testcontainers.PostgreSql;

namespace BillMate.Api.Integration.Tests;

public sealed class MultiTenantIsolationTests : IAsyncLifetime
{
    private static readonly JsonSerializerOptions JsonOptions = new(JsonSerializerDefaults.Web)
    {
        Converters = { new JsonStringEnumConverter() }
    };

    private readonly PostgreSqlContainer _postgres = new PostgreSqlBuilder("postgres:16-alpine")
        .WithDatabase("billmate_mt_test")
        .WithUsername("billmate")
        .WithPassword("billmate_test_pw")
        .Build();

    private WebApplicationFactory<Program> _factory = null!;
    private HttpClient _client = null!;

    public async Task InitializeAsync()
    {
        await _postgres.StartAsync();

        _factory = new WebApplicationFactory<Program>()
            .WithWebHostBuilder(builder =>
            {
                builder.UseEnvironment("Development");
                builder.UseSetting("ConnectionStrings:DefaultConnection", _postgres.GetConnectionString());
                builder.UseSetting("Database:AutoMigrateOnStartup", "true");
                builder.UseSetting("Database:SeedDefaultsOnStartup", "false");
                builder.UseSetting("SuperAdmin:Email", "superadmin@billmate.local");
                builder.UseSetting("SuperAdmin:Password", "SuperAdmin@123!");
            });

        _client = _factory.CreateClient();
    }

    public async Task DisposeAsync()
    {
        _client.Dispose();
        await _factory.DisposeAsync();
        await _postgres.DisposeAsync();
    }

    [Fact]
    public async Task SuperAdminOnboarding_EnforcesStrictTenantIsolation_AndSuspension()
    {
        // 1. Non-superadmin cannot access /api/v1/superadmin/shops
        var unauthAdmin = await _client.GetAsync("/api/v1/superadmin/shops");
        Assert.Equal(HttpStatusCode.Unauthorized, unauthAdmin.StatusCode);

        // 2. Super Admin login
        var saLogin = await _client.PostAsJsonAsync("/api/v1/auth/superadmin/login",
            new SuperAdminLoginCommand("superadmin@billmate.local", "SuperAdmin@123!"), JsonOptions);
        saLogin.EnsureSuccessStatusCode();
        var saAuth = await saLogin.Content.ReadFromJsonAsync<SuperAdminAuthResponse>(JsonOptions);
        Assert.NotNull(saAuth);

        using var saClient = _factory.CreateClient();
        saClient.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", saAuth!.AccessToken);

        // 3. Onboard Shop A & Shop B (using the same admin email to test ShopCode disambiguation)
        var shopAResp = await saClient.PostAsJsonAsync("/api/v1/superadmin/shops", new OnboardShopCommand(
            "Alpha Traders", "ALPHA01", "10 Market St", "Pune", "Maharashtra", "27", "411001", "9811111111",
            "Alpha Owner", "owner@shared.local", "Pass@1234", "1111"), JsonOptions);
        shopAResp.EnsureSuccessStatusCode();
        var shopA = (await shopAResp.Content.ReadFromJsonAsync<ShopSummaryDto>(JsonOptions))!;

        var shopBResp = await saClient.PostAsJsonAsync("/api/v1/superadmin/shops", new OnboardShopCommand(
            "Beta Mart", "BETA01", "20 Main Rd", "Mumbai", "Maharashtra", "27", "400001", "9822222222",
            "Beta Owner", "owner@shared.local", "Pass@5678", "2222"), JsonOptions);
        shopBResp.EnsureSuccessStatusCode();
        var shopB = (await shopBResp.Content.ReadFromJsonAsync<ShopSummaryDto>(JsonOptions))!;

        // 4. Login without ShopCode when email is shared must fail with 422
        var ambiguousLogin = await _client.PostAsJsonAsync("/api/v1/auth/login",
            new LoginCommand("owner@shared.local", "Pass@1234"), JsonOptions);
        Assert.Equal(HttpStatusCode.UnprocessableEntity, ambiguousLogin.StatusCode);

        // 5. Login to Shop A & Shop B with ShopCode
        var loginAResp = await _client.PostAsJsonAsync("/api/v1/auth/login",
            new LoginCommand("owner@shared.local", "Pass@1234", ShopCode: "ALPHA01"), JsonOptions);
        loginAResp.EnsureSuccessStatusCode();
        var authA = (await loginAResp.Content.ReadFromJsonAsync<AuthResponse>(JsonOptions))!;

        var loginBResp = await _client.PostAsJsonAsync("/api/v1/auth/login",
            new LoginCommand("owner@shared.local", "Pass@5678", ShopCode: "BETA01"), JsonOptions);
        loginBResp.EnsureSuccessStatusCode();
        var authB = (await loginBResp.Content.ReadFromJsonAsync<AuthResponse>(JsonOptions))!;

        Assert.Equal(shopA.Id, authA.BusinessId);
        Assert.Equal(shopB.Id, authB.BusinessId);

        // 6. Create product in Shop A
        using var clientA = _factory.CreateClient();
        clientA.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", authA.AccessToken);

        Guid slabAId;
        using (var scope = _factory.Services.CreateScope())
        {
            using var _ = scope.ServiceProvider.GetRequiredService<ITenantContext>().BeginBypass();
            var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
            slabAId = (await db.TaxSlabs.IgnoreQueryFilters()
                .FirstAsync(s => s.BusinessId == shopA.Id && s.TotalRate == 18m)).Id;
        }

        var createProdResp = await clientA.PostAsJsonAsync("/api/v1/products",
            new CreateProductCommand(slabAId, "ALPHA-SKU-1", "Alpha Exclusive Item", 199m), JsonOptions);
        createProdResp.EnsureSuccessStatusCode();

        // 7. Shop B must NOT see Shop A's product
        using var clientB = _factory.CreateClient();
        clientB.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", authB.AccessToken);

        var searchB = await clientB.GetFromJsonAsync<List<ProductDto>>("/api/v1/products/search?q=Alpha", JsonOptions);
        Assert.NotNull(searchB);
        Assert.Empty(searchB!);

        // 8. Cross-tenant PIN isolation: Shop A's PIN ("1111") must fail for Shop B
        var crossPinResp = await _client.PostAsJsonAsync("/api/v1/auth/login/pin",
            new PinLoginCommand(null, "1111", BusinessId: shopB.Id), JsonOptions);
        Assert.Equal(HttpStatusCode.Unauthorized, crossPinResp.StatusCode);

        // 9. Suspend Shop A -> Shop A token & login are immediately blocked
        var suspendResp = await saClient.PatchAsJsonAsync($"/api/v1/superadmin/shops/{shopA.Id}/status",
            new UpdateShopStatusBody(BusinessStatus.Suspended), JsonOptions);
        suspendResp.EnsureSuccessStatusCode();

        var blockedCall = await clientA.GetAsync("/api/v1/products/search");
        Assert.Equal(HttpStatusCode.Forbidden, blockedCall.StatusCode);

        var blockedLogin = await _client.PostAsJsonAsync("/api/v1/auth/login",
            new LoginCommand("owner@shared.local", "Pass@1234", ShopCode: "ALPHA01"), JsonOptions);
        Assert.Equal(HttpStatusCode.Unauthorized, blockedLogin.StatusCode);
    }
}
