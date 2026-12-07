using BillMate.Application.Common.Interfaces;
using BillMate.Infrastructure.Backup;
using BillMate.Infrastructure.Ocr;
using BillMate.Infrastructure.Persistence;
using BillMate.Infrastructure.Persistence.Interceptors;
using BillMate.Infrastructure.Persistence.Seed;
using BillMate.Infrastructure.Printing;
using BillMate.Infrastructure.Services;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.DependencyInjection.Extensions;

namespace BillMate.Infrastructure;

public static class DependencyInjection
{
    public static IServiceCollection AddInfrastructure(this IServiceCollection services, IConfiguration configuration)
    {
        services.TryAddScoped<ITenantContext, UnauthenticatedTenantContext>();
        services.AddScoped<AuditableAndAuditLogInterceptor>();
        services.AddScoped<RlsConnectionInterceptor>();
        services.AddScoped<ITenantProvisioner, TenantProvisioner>();
        services.AddSingleton<IPasswordHasher, BcryptPasswordHasher>();
        services.AddSingleton<ITokenService, JwtTokenService>();
        services.AddSingleton<IInvoicePdfGenerator, QuestPdfInvoiceGenerator>();
        services.AddSingleton<IEscPosReceiptBuilder, EscPosReceiptBuilder>();
        services.AddSingleton<IBackupStorageClient, GoogleDriveBackupClient>();
        services.AddSingleton<IPgToolsRunner, PgToolsRunner>();
        services.AddScoped<IBackupOrchestrator, BackupOrchestrator>();
        services.AddSingleton<IBillOcrExtractor, HybridBillOcrExtractor>();

        var connectionString = configuration.GetConnectionString("DefaultConnection")
            ?? "Host=localhost;Port=5432;Database=billmatedb;Username=postgres;Password=admin";

        services.AddDbContext<AppDbContext>((sp, options) =>
        {
            options.UseNpgsql(connectionString, npgsql =>
            {
                npgsql.MigrationsAssembly(typeof(AppDbContext).Assembly.FullName);
                npgsql.EnableRetryOnFailure(maxRetryCount: 3, maxRetryDelay: TimeSpan.FromSeconds(5), errorCodesToAdd: null);
            });
            options.AddInterceptors(
                sp.GetRequiredService<AuditableAndAuditLogInterceptor>(),
                sp.GetRequiredService<RlsConnectionInterceptor>());
        });

        services.AddScoped<IApplicationDbContext>(sp => sp.GetRequiredService<AppDbContext>());

        return services;
    }
}
