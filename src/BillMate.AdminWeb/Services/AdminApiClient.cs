using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text.Json;
using System.Text.Json.Serialization;
using BillMate.Application.Features.SuperAdmin;
using BillMate.Domain.Enums;

namespace BillMate.AdminWeb.Services;

public sealed class AdminApiClient
{
    private static readonly JsonSerializerOptions JsonOptions = new(JsonSerializerDefaults.Web)
    {
        Converters = { new JsonStringEnumConverter() }
    };

    private readonly HttpClient _http;
    private readonly AdminAuthState _auth;

    public AdminApiClient(HttpClient http, AdminAuthState auth)
    {
        _http = http;
        _auth = auth;
    }

    public async Task<bool> LoginAsync(string email, string password, CancellationToken ct = default)
    {
        var resp = await _http.PostAsJsonAsync("/api/v1/auth/superadmin/login", new SuperAdminLoginCommand(email, password), JsonOptions, ct);
        if (!resp.IsSuccessStatusCode) return false;

        var data = await resp.Content.ReadFromJsonAsync<SuperAdminAuthResponse>(JsonOptions, ct);
        if (data is null || string.IsNullOrWhiteSpace(data.AccessToken)) return false;

        _auth.SetSession(data.Email, data.AccessToken);
        return true;
    }

    public async Task<IReadOnlyList<ShopSummaryDto>> GetShopsAsync(
        string? search = null,
        BusinessStatus? status = null,
        int? expiringWithinDays = null,
        CancellationToken ct = default)
    {
        var query = new List<string>();
        if (!string.IsNullOrWhiteSpace(search))
            query.Add($"search={Uri.EscapeDataString(search)}");
        if (status.HasValue)
            query.Add($"status={status.Value}");
        if (expiringWithinDays.HasValue)
            query.Add($"expiringWithinDays={expiringWithinDays.Value}");

        var url = "/api/v1/superadmin/shops" + (query.Count > 0 ? "?" + string.Join("&", query) : string.Empty);
        using var req = CreateRequest(HttpMethod.Get, url);
        using var resp = await _http.SendAsync(req, ct);
        resp.EnsureSuccessStatusCode();
        return await resp.Content.ReadFromJsonAsync<IReadOnlyList<ShopSummaryDto>>(JsonOptions, ct) ?? [];
    }

    public async Task<ShopDetailDto> GetShopDetailAsync(Guid businessId, CancellationToken ct = default)
    {
        using var req = CreateRequest(HttpMethod.Get, $"/api/v1/superadmin/shops/{businessId}");
        using var resp = await _http.SendAsync(req, ct);
        if (!resp.IsSuccessStatusCode)
            throw new InvalidOperationException(await ReadErrorMessageAsync(resp, ct));
        return (await resp.Content.ReadFromJsonAsync<ShopDetailDto>(JsonOptions, ct))!;
    }

    public async Task<ShopSummaryDto> OnboardShopAsync(OnboardShopCommand cmd, CancellationToken ct = default)
    {
        using var req = CreateRequest(HttpMethod.Post, "/api/v1/superadmin/shops", cmd);
        using var resp = await _http.SendAsync(req, ct);
        if (!resp.IsSuccessStatusCode)
            throw new InvalidOperationException(await ReadErrorMessageAsync(resp, ct));

        return (await resp.Content.ReadFromJsonAsync<ShopSummaryDto>(JsonOptions, ct))!;
    }

    public async Task<ShopSummaryDto> UpdateShopProfileAsync(Guid businessId, UpdateShopProfileBody body, CancellationToken ct = default)
    {
        using var req = CreateRequest(HttpMethod.Put, $"/api/v1/superadmin/shops/{businessId}", body);
        using var resp = await _http.SendAsync(req, ct);
        if (!resp.IsSuccessStatusCode)
            throw new InvalidOperationException(await ReadErrorMessageAsync(resp, ct));

        return (await resp.Content.ReadFromJsonAsync<ShopSummaryDto>(JsonOptions, ct))!;
    }

    public async Task<ShopSummaryDto> UpdateShopStatusAsync(
        Guid businessId,
        BusinessStatus status,
        DateTimeOffset? expiresAt,
        bool applyToBranches = false,
        CancellationToken ct = default)
    {
        using var req = CreateRequest(
            HttpMethod.Patch,
            $"/api/v1/superadmin/shops/{businessId}/status",
            new UpdateShopStatusBody(status, expiresAt, applyToBranches));
        using var resp = await _http.SendAsync(req, ct);
        if (!resp.IsSuccessStatusCode)
            throw new InvalidOperationException(await ReadErrorMessageAsync(resp, ct));

        return (await resp.Content.ReadFromJsonAsync<ShopSummaryDto>(JsonOptions, ct))!;
    }

    public async Task ResetShopAdminAsync(Guid businessId, string newPassword, string? newPin, CancellationToken ct = default)
    {
        using var req = CreateRequest(HttpMethod.Post, $"/api/v1/superadmin/shops/{businessId}/reset-admin", new ResetShopAdminBody(newPassword, newPin));
        using var resp = await _http.SendAsync(req, ct);
        if (!resp.IsSuccessStatusCode)
            throw new InvalidOperationException(await ReadErrorMessageAsync(resp, ct));
    }

    public async Task ToggleShopUserActiveAsync(Guid businessId, Guid userId, bool isActive, CancellationToken ct = default)
    {
        using var req = CreateRequest(
            HttpMethod.Post,
            $"/api/v1/superadmin/shops/{businessId}/users/{userId}/toggle-active",
            new ToggleShopUserActiveBody(isActive));
        using var resp = await _http.SendAsync(req, ct);
        if (!resp.IsSuccessStatusCode)
            throw new InvalidOperationException(await ReadErrorMessageAsync(resp, ct));
    }

    public async Task<SubscriptionPaymentsDashboardDto> GetPaymentsAsync(
        Guid? businessId = null,
        SubscriptionPaymentStatus? status = null,
        string? search = null,
        CancellationToken ct = default)
    {
        var query = new List<string>();
        if (businessId.HasValue)
            query.Add($"businessId={businessId.Value}");
        if (status.HasValue)
            query.Add($"status={status.Value}");
        if (!string.IsNullOrWhiteSpace(search))
            query.Add($"search={Uri.EscapeDataString(search)}");

        var url = "/api/v1/superadmin/payments" + (query.Count > 0 ? "?" + string.Join("&", query) : string.Empty);
        using var req = CreateRequest(HttpMethod.Get, url);
        using var resp = await _http.SendAsync(req, ct);
        if (!resp.IsSuccessStatusCode)
            throw new InvalidOperationException(await ReadErrorMessageAsync(resp, ct));

        return (await resp.Content.ReadFromJsonAsync<SubscriptionPaymentsDashboardDto>(JsonOptions, ct))!;
    }

    public async Task<SubscriptionPaymentDto> CreatePaymentAsync(CreateSubscriptionPaymentCommand cmd, CancellationToken ct = default)
    {
        using var req = CreateRequest(HttpMethod.Post, "/api/v1/superadmin/payments", cmd);
        using var resp = await _http.SendAsync(req, ct);
        if (!resp.IsSuccessStatusCode)
            throw new InvalidOperationException(await ReadErrorMessageAsync(resp, ct));

        return (await resp.Content.ReadFromJsonAsync<SubscriptionPaymentDto>(JsonOptions, ct))!;
    }

    public async Task<SubscriptionPaymentDto> CollectPaymentAsync(Guid paymentId, CollectSubscriptionPaymentBody body, CancellationToken ct = default)
    {
        using var req = CreateRequest(HttpMethod.Post, $"/api/v1/superadmin/payments/{paymentId}/collect", body);
        using var resp = await _http.SendAsync(req, ct);
        if (!resp.IsSuccessStatusCode)
            throw new InvalidOperationException(await ReadErrorMessageAsync(resp, ct));

        return (await resp.Content.ReadFromJsonAsync<SubscriptionPaymentDto>(JsonOptions, ct))!;
    }

    public async Task CancelPaymentAsync(Guid paymentId, string? notes = null, CancellationToken ct = default)
    {
        var url = $"/api/v1/superadmin/payments/{paymentId}" + (string.IsNullOrWhiteSpace(notes) ? string.Empty : $"?notes={Uri.EscapeDataString(notes)}");
        using var req = CreateRequest(HttpMethod.Delete, url);
        using var resp = await _http.SendAsync(req, ct);
        if (!resp.IsSuccessStatusCode)
            throw new InvalidOperationException(await ReadErrorMessageAsync(resp, ct));
    }

    public async Task<IReadOnlyList<SuperAdminAuditLogDto>> GetAuditLogsAsync(
        Guid? businessId = null,
        string? search = null,
        int limit = 100,
        CancellationToken ct = default)
    {
        var query = new List<string> { $"limit={limit}" };
        if (businessId.HasValue)
            query.Add($"businessId={businessId.Value}");
        if (!string.IsNullOrWhiteSpace(search))
            query.Add($"search={Uri.EscapeDataString(search)}");

        var url = "/api/v1/superadmin/audit-logs?" + string.Join("&", query);
        using var req = CreateRequest(HttpMethod.Get, url);
        using var resp = await _http.SendAsync(req, ct);
        if (!resp.IsSuccessStatusCode)
            throw new InvalidOperationException(await ReadErrorMessageAsync(resp, ct));

        return await resp.Content.ReadFromJsonAsync<IReadOnlyList<SuperAdminAuditLogDto>>(JsonOptions, ct) ?? [];
    }

    private HttpRequestMessage CreateRequest(HttpMethod method, string url, object? body = null)
    {
        var req = new HttpRequestMessage(method, url);
        if (!string.IsNullOrWhiteSpace(_auth.AccessToken))
            req.Headers.Authorization = new AuthenticationHeaderValue("Bearer", _auth.AccessToken);
        if (body is not null)
            req.Content = JsonContent.Create(body, options: JsonOptions);
        return req;
    }

    private static async Task<string> ReadErrorMessageAsync(HttpResponseMessage resp, CancellationToken ct)
    {
        var raw = await resp.Content.ReadAsStringAsync(ct);
        return string.IsNullOrWhiteSpace(raw) ? $"Request failed ({(int)resp.StatusCode})" : raw;
    }
}
