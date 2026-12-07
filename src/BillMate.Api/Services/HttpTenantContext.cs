using System.Security.Claims;
using BillMate.Application.Common.Interfaces;

namespace BillMate.Api.Services;

public sealed class HttpTenantContext : ITenantContext
{
    private readonly IHttpContextAccessor _httpContextAccessor;
    private readonly AsyncLocal<int> _bypassDepth = new();

    public HttpTenantContext(IHttpContextAccessor httpContextAccessor)
    {
        _httpContextAccessor = httpContextAccessor;
    }

    public Guid? BusinessId
    {
        get
        {
            var raw = _httpContextAccessor.HttpContext?.User.FindFirstValue("business_id");
            return Guid.TryParse(raw, out var parsed) && parsed != Guid.Empty ? parsed : null;
        }
    }

    public bool IsSuperAdmin =>
        _httpContextAccessor.HttpContext?.User.IsInRole("SUPER_ADMIN") == true;

    public bool BypassTenantFilter => _bypassDepth.Value > 0;

    public IDisposable BeginBypass()
    {
        _bypassDepth.Value++;
        return new BypassScope(_bypassDepth);
    }

    private sealed class BypassScope : IDisposable
    {
        private readonly AsyncLocal<int> _depth;
        private bool _disposed;

        public BypassScope(AsyncLocal<int> depth) => _depth = depth;

        public void Dispose()
        {
            if (_disposed) return;
            _disposed = true;
            _depth.Value = Math.Max(0, _depth.Value - 1);
        }
    }
}
