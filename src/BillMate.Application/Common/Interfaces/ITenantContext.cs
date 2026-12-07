namespace BillMate.Application.Common.Interfaces;

/// <summary>
/// Resolves the active tenant (BusinessId) and bypass state for the current scope.
/// </summary>
public interface ITenantContext
{
    Guid? BusinessId { get; }
    bool IsSuperAdmin { get; }
    bool BypassTenantFilter { get; }
    IDisposable BeginBypass();
}

public interface ITenantProvisioner
{
    Task ProvisionDefaultsAsync(
        Guid businessId,
        string adminFullName,
        string adminEmail,
        string adminPassword,
        string? adminPhone = null,
        string adminPin = "1234",
        CancellationToken cancellationToken = default);
}
