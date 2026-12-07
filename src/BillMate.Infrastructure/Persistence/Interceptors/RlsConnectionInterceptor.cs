using System.Data.Common;
using BillMate.Application.Common.Interfaces;
using Microsoft.EntityFrameworkCore.Diagnostics;

namespace BillMate.Infrastructure.Persistence.Interceptors;

/// <summary>
/// Sets PostgreSQL session variables (app.current_business_id, app.bypass_rls) on Npgsql connections
/// so PostgreSQL Row-Level Security (RLS) enforces tenant isolation at the database layer.
/// </summary>
public sealed class RlsConnectionInterceptor : DbCommandInterceptor
{
    private readonly ITenantContext _tenantContext;

    public RlsConnectionInterceptor(ITenantContext tenantContext)
    {
        _tenantContext = tenantContext;
    }

    public override InterceptionResult<DbDataReader> ReaderExecuting(
        DbCommand command,
        CommandEventData eventData,
        InterceptionResult<DbDataReader> result)
    {
        ApplyRlsContext(command);
        return base.ReaderExecuting(command, eventData, result);
    }

    public override async ValueTask<InterceptionResult<DbDataReader>> ReaderExecutingAsync(
        DbCommand command,
        CommandEventData eventData,
        InterceptionResult<DbDataReader> result,
        CancellationToken cancellationToken = default)
    {
        await ApplyRlsContextAsync(command, cancellationToken);
        return await base.ReaderExecutingAsync(command, eventData, result, cancellationToken);
    }

    public override InterceptionResult<int> NonQueryExecuting(
        DbCommand command,
        CommandEventData eventData,
        InterceptionResult<int> result)
    {
        ApplyRlsContext(command);
        return base.NonQueryExecuting(command, eventData, result);
    }

    public override async ValueTask<InterceptionResult<int>> NonQueryExecutingAsync(
        DbCommand command,
        CommandEventData eventData,
        InterceptionResult<int> result,
        CancellationToken cancellationToken = default)
    {
        await ApplyRlsContextAsync(command, cancellationToken);
        return await base.NonQueryExecutingAsync(command, eventData, result, cancellationToken);
    }

    public override InterceptionResult<object> ScalarExecuting(
        DbCommand command,
        CommandEventData eventData,
        InterceptionResult<object> result)
    {
        ApplyRlsContext(command);
        return base.ScalarExecuting(command, eventData, result);
    }

    public override async ValueTask<InterceptionResult<object>> ScalarExecutingAsync(
        DbCommand command,
        CommandEventData eventData,
        InterceptionResult<object> result,
        CancellationToken cancellationToken = default)
    {
        await ApplyRlsContextAsync(command, cancellationToken);
        return await base.ScalarExecutingAsync(command, eventData, result, cancellationToken);
    }

    private void ApplyRlsContext(DbCommand command)
    {
        if (!IsNpgsql(command)) return;

        var (businessId, bypass) = GetRlsValues();
        using var rlsCmd = CreateSetConfigCommand(command, businessId, bypass);
        rlsCmd.ExecuteNonQuery();
    }

    private async Task ApplyRlsContextAsync(DbCommand command, CancellationToken ct)
    {
        if (!IsNpgsql(command)) return;

        var (businessId, bypass) = GetRlsValues();
        await using var rlsCmd = CreateSetConfigCommand(command, businessId, bypass);
        await rlsCmd.ExecuteNonQueryAsync(ct);
    }

    private (string BusinessId, string Bypass) GetRlsValues()
    {
        var bypass = _tenantContext.BypassTenantFilter || _tenantContext.IsSuperAdmin;
        var businessId = _tenantContext.BusinessId?.ToString() ?? string.Empty;
        return (businessId, bypass ? "true" : "false");
    }

    private static bool IsNpgsql(DbCommand command) =>
        command.Connection is not null &&
        command.Connection.GetType().FullName?.Contains("Npgsql", StringComparison.OrdinalIgnoreCase) == true;

    private static DbCommand CreateSetConfigCommand(DbCommand parentCommand, string businessId, string bypass)
    {
        var cmd = parentCommand.Connection!.CreateCommand();
        cmd.Transaction = parentCommand.Transaction;
        cmd.CommandText = "SELECT set_config('app.current_business_id', @bid, false), set_config('app.bypass_rls', @bypass, false);";

        var pBid = cmd.CreateParameter();
        pBid.ParameterName = "@bid";
        pBid.Value = businessId;
        cmd.Parameters.Add(pBid);

        var pBypass = cmd.CreateParameter();
        pBypass.ParameterName = "@bypass";
        pBypass.Value = bypass;
        cmd.Parameters.Add(pBypass);

        return cmd;
    }
}
