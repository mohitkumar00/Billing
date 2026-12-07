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

    public async Task<IReadOnlyList<ShopSummaryDto>> GetShopsAsync(string? search = null, BusinessStatus? status = null, CancellationToken ct = default)
    {
        var query = new List<string>();
        if (!string.IsNullOrWhiteSpace(search))
            query.Add($"search={Uri.EscapeDataString(search)}");
        if (status.HasValue)
            query.Add($"status={status.Value}");

        var url = "/api/v1/superadmin/shops" + (query.Count > 0 ? "?" + string.Join("&", query) : string.Empty);
        using var req = CreateRequest(HttpMethod.Get, url);
        using var resp = await _http.SendAsync(req, ct);
        resp.EnsureSuccessStatusCode();
        return await resp.Content.ReadFromJsonAsync<IReadOnlyList<ShopSummaryDto>>(JsonOptions, ct) ?? [];
    }

    public async Task<ShopSummaryDto> OnboardShopAsync(OnboardShopCommand cmd, CancellationToken ct = default)
    {
        using var req = CreateRequest(HttpMethod.Post, "/api/v1/superadmin/shops", cmd);
        using var resp = await _http.SendAsync(req, ct);
        if (!resp.IsSuccessStatusCode)
            throw new InvalidOperationException(await ReadErrorMessageAsync(resp, ct));

        return (await resp.Content.ReadFromJsonAsync<ShopSummaryDto>(JsonOptions, ct))!;
    }

    public async Task<ShopSummaryDto> UpdateShopStatusAsync(Guid businessId, BusinessStatus status, DateTimeOffset? expiresAt, CancellationToken ct = default)
    {
        using var req = CreateRequest(HttpMethod.Patch, $"/api/v1/superadmin/shops/{businessId}/status", new UpdateShopStatusBody(status, expiresAt));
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
