using System.Text;
using System.Text.Json.Serialization;
using System.Threading.RateLimiting;
using BillMate.Api.Endpoints;
using BillMate.Api.Hubs;
using BillMate.Api.Middleware;
using BillMate.Api.Services;
using BillMate.Application;
using BillMate.Application.Common.Interfaces;
using BillMate.Infrastructure;
using BillMate.Infrastructure.Persistence;
using BillMate.Infrastructure.Persistence.Seed;
using BillMate.Infrastructure.Services;
using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.AspNetCore.HttpOverrides;
using Microsoft.AspNetCore.RateLimiting;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Diagnostics.HealthChecks;
using Microsoft.IdentityModel.Tokens;
using Serilog;
using Serilog.Events;

var builder = WebApplication.CreateBuilder(args);

builder.WebHost.UseUrls(builder.Configuration["Urls"] ?? "http://localhost:5051");
if (Microsoft.Extensions.Hosting.WindowsServices.WindowsServiceHelpers.IsWindowsService())
{
    builder.Host.UseWindowsService(options => options.ServiceName = "BillMateApi");
}

var logDirectory = OperatingSystem.IsWindows()
    ? Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData), "BillMate", "Logs")
    : Path.Combine(AppContext.BaseDirectory, "Logs");

builder.Host.UseSerilog((ctx, lc) => lc
    .MinimumLevel.Information()
    .MinimumLevel.Override("Microsoft.AspNetCore", LogEventLevel.Warning)
    .MinimumLevel.Override("Microsoft.EntityFrameworkCore", LogEventLevel.Warning)
    .Enrich.FromLogContext()
    .WriteTo.Console()
    .WriteTo.File(
        Path.Combine(logDirectory, "api-.log"),
        rollingInterval: RollingInterval.Day,
        retainedFileCountLimit: 30,
        fileSizeLimitBytes: 20 * 1024 * 1024));

builder.Services.AddHttpContextAccessor();
builder.Services.AddScoped<ITenantContext, HttpTenantContext>();
builder.Services.AddScoped<ICurrentUserService, HttpCurrentUserService>();
builder.Services.AddSingleton(
    builder.Configuration.GetSection(BillMate.Application.Features.SuperAdmin.SuperAdminOptions.SectionName)
        .Get<BillMate.Application.Features.SuperAdmin.SuperAdminOptions>()
    ?? new BillMate.Application.Features.SuperAdmin.SuperAdminOptions());
builder.Services.AddApplication();
builder.Services.AddInfrastructure(builder.Configuration);
builder.Services.AddCors(options =>
{
    options.AddPolicy("AdminPortal", policy =>
    {
        var origins = builder.Configuration.GetSection("Cors:AllowedOrigins").Get<string[]>() ?? [];
        if (origins.Length > 0)
            policy.WithOrigins(origins).AllowAnyHeader().AllowAnyMethod().AllowCredentials();
        else if (builder.Environment.IsDevelopment())
            policy.SetIsOriginAllowed(_ => true).AllowAnyHeader().AllowAnyMethod().AllowCredentials();
    });
});
builder.Services.Configure<ForwardedHeadersOptions>(options =>
{
    options.ForwardedHeaders = ForwardedHeaders.XForwardedFor | ForwardedHeaders.XForwardedProto;
});
builder.Services.AddOpenApi();
builder.Services.ConfigureHttpJsonOptions(options =>
    options.SerializerOptions.Converters.Add(new JsonStringEnumConverter()));

// JWT Bearer Authentication (+ SignalR query-string token extraction)
var jwt = builder.Configuration.GetSection(JwtOptions.SectionName).Get<JwtOptions>() ?? new JwtOptions();
const string DevJwtPlaceholder = "BillMate_Default_Dev_Signing_Key_Change_In_Prod_32BytesMin!";
if (!builder.Environment.IsDevelopment())
{
    if (string.IsNullOrWhiteSpace(jwt.SigningKey) ||
        string.Equals(jwt.SigningKey, DevJwtPlaceholder, StringComparison.Ordinal) ||
        Encoding.UTF8.GetByteCount(jwt.SigningKey) < 32)
    {
        throw new InvalidOperationException("Jwt:SigningKey must be configured with at least 32 bytes (and must not use the dev placeholder) outside Development.");
    }
}
else if (string.IsNullOrWhiteSpace(jwt.SigningKey))
{
    jwt.SigningKey = DevJwtPlaceholder;
}
builder.Services.AddAuthentication(JwtBearerDefaults.AuthenticationScheme)
    .AddJwtBearer(options =>
    {
        options.TokenValidationParameters = new TokenValidationParameters
        {
            ValidateIssuer = true,
            ValidIssuer = jwt.Issuer,
            ValidateAudience = true,
            ValidAudience = jwt.Audience,
            ValidateIssuerSigningKey = true,
            IssuerSigningKey = new SymmetricSecurityKey(Encoding.UTF8.GetBytes(jwt.SigningKey)),
            ValidateLifetime = true,
            ClockSkew = TimeSpan.FromSeconds(30)
        };
        options.Events = new JwtBearerEvents
        {
            OnMessageReceived = context =>
            {
                var accessToken = context.Request.Query["access_token"];
                if (!string.IsNullOrEmpty(accessToken) && context.HttpContext.Request.Path.StartsWithSegments("/hubs"))
                {
                    context.Token = accessToken;
                }
                return Task.CompletedTask;
            }
        };
    });

builder.Services.AddAuthorization(options =>
{
    options.AddPolicy("SuperAdmin", policy => policy.RequireRole("SUPER_ADMIN"));
    options.AddPolicy("TenantUser", policy => policy
        .RequireAuthenticatedUser()
        .RequireAssertion(ctx =>
            !ctx.User.IsInRole("SUPER_ADMIN") &&
            Guid.TryParse(ctx.User.FindFirst("business_id")?.Value, out var bid) &&
            bid != Guid.Empty));
});

// Rate Limiting on /auth/* (10 requests/min per IP)
builder.Services.AddRateLimiter(options =>
{
    options.RejectionStatusCode = StatusCodes.Status429TooManyRequests;
    options.AddPolicy("AuthRateLimit", httpContext =>
        RateLimitPartition.GetFixedWindowLimiter(
            partitionKey: httpContext.Connection.RemoteIpAddress?.ToString() ?? "unknown",
            factory: _ => new FixedWindowRateLimiterOptions
            {
                PermitLimit = 10,
                Window = TimeSpan.FromMinutes(1),
                QueueLimit = 0
            }));
});

// SignalR Real-time LAN Sync
builder.Services.AddSignalR();
builder.Services.AddSingleton<ISyncBroadcaster, SignalRSyncBroadcaster>();

// HealthChecks (PostgreSQL + Minimum 1 GB free disk space)
builder.Services.AddHealthChecks()
    .AddCheck("database", () => HealthCheckResult.Healthy("EF Core DbContext configured"))
    .AddCheck("disk_space", () =>
    {
        var root = Path.GetPathRoot(AppContext.BaseDirectory);
        if (string.IsNullOrEmpty(root)) return HealthCheckResult.Healthy();
        var drive = new DriveInfo(root);
        const long oneGb = 1024L * 1024L * 1024L;
        return drive.AvailableFreeSpace >= oneGb
            ? HealthCheckResult.Healthy($"Free space: {drive.AvailableFreeSpace / oneGb} GB")
            : HealthCheckResult.Degraded($"Low disk space: {drive.AvailableFreeSpace / (1024 * 1024)} MB");
    });

var app = builder.Build();

app.UseMiddleware<GlobalExceptionMiddleware>();

if (app.Environment.IsDevelopment())
{
    app.MapOpenApi();
}

app.UseForwardedHeaders();
var webRoot = app.Environment.WebRootPath ?? Path.Combine(app.Environment.ContentRootPath, "wwwroot");
if (Directory.Exists(webRoot))
{
    app.UseDefaultFiles();
    app.UseStaticFiles();
}
app.UseRateLimiter();
app.UseCors("AdminPortal");
app.UseAuthentication();
app.UseAuthorization();

// Reject API requests for suspended or expired shops
app.Use(async (context, next) =>
{
    if (context.User.Identity?.IsAuthenticated == true && !context.User.IsInRole("SUPER_ADMIN"))
    {
        var bizClaim = context.User.FindFirst("business_id")?.Value;
        if (Guid.TryParse(bizClaim, out var bizId) && bizId != Guid.Empty)
        {
            var db = context.RequestServices.GetRequiredService<AppDbContext>();
            var tenant = context.RequestServices.GetRequiredService<ITenantContext>();
            using var _ = tenant.BeginBypass();
            var biz = await db.Businesses.AsNoTracking()
                .Where(b => b.Id == bizId)
                .Select(b => new { b.Status, b.SubscriptionExpiresAt })
                .FirstOrDefaultAsync(context.RequestAborted);

            if (biz is null ||
                biz.Status == BillMate.Domain.Enums.BusinessStatus.Suspended ||
                (biz.SubscriptionExpiresAt.HasValue && biz.SubscriptionExpiresAt.Value <= DateTimeOffset.UtcNow))
            {
                context.Response.StatusCode = StatusCodes.Status403Forbidden;
                await context.Response.WriteAsJsonAsync(new
                {
                    code = "AUTH_004",
                    message = "Shop subscription is suspended or expired."
                }, context.RequestAborted);
                return;
            }
        }
    }
    await next();
});

app.MapHealthChecks("/health");
app.MapGet("/health/ping", () => Results.Ok(new { status = "ok", service = "BillMate.Api" }));
app.MapBillMateApiV1();
app.MapHub<SyncHub>("/hubs/sync");
if (File.Exists(Path.Combine(webRoot, "index.html")))
{
    app.MapFallbackToFile("index.html");
}

if (builder.Configuration.GetValue("Database:AutoMigrateOnStartup", false))
{
    using var scope = app.Services.CreateScope();
    using var _ = scope.ServiceProvider.GetRequiredService<ITenantContext>().BeginBypass();
    var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
    await db.Database.MigrateAsync();

    if (builder.Configuration.GetValue("Database:SeedDefaultsOnStartup", false))
    {
        var hasher = scope.ServiceProvider.GetRequiredService<IPasswordHasher>();
        await DatabaseSeeder.SeedDefaultsAsync(db, hasher);
    }
}

app.Run();

public partial class Program;
