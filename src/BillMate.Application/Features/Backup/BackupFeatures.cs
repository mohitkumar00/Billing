using System.Globalization;
using System.Security.Cryptography;
using System.Text;
using BillMate.Application.Common.Exceptions;
using BillMate.Application.Common.Interfaces;
using BillMate.Application.Common.Security;
using BillMate.Domain.Entities;
using BillMate.Domain.Enums;
using MediatR;
using Microsoft.EntityFrameworkCore;

namespace BillMate.Application.Features.Backup;

public static class BackupConstants
{
    public const string DriveTokenSettingKey = "gdrive_oauth_refresh_token";
    public const string ScheduleEnabledSettingKey = "backup_schedule_enabled";
    public const string ScheduleTimeSettingKey = "backup_schedule_time";
    public const string ScheduleTargetSettingKey = "backup_schedule_target";
    public const string DefaultScheduleTime = "23:00";
}

public sealed record BackupScheduleDto(bool Enabled, string Time, BackupTarget Target, bool IsDriveConnected);

public sealed record BackupLogDto(
    Guid Id,
    BackupTarget BackupTarget,
    string FileName,
    string? RemoteFileId,
    long FileSizeBytes,
    BackupStatus Status,
    string? ErrorMessage,
    DateTimeOffset StartedAt,
    DateTimeOffset? CompletedAt);

public sealed record DriveAuthUrlDto(string AuthUrl, string State, string CodeVerifier);

[RequirePermission("backup.manage")]
public sealed record RunBackupCommand(BackupTarget Target = BackupTarget.GoogleDrive) : IRequest<Guid>;

[RequirePermission("backup.manage")]
public sealed record GetBackupHistoryQuery(int Limit = 30) : IQuery<IReadOnlyList<BackupLogDto>>;

[RequirePermission("backup.manage")]
public sealed record GetDriveAuthUrlQuery(string RedirectUri) : IQuery<DriveAuthUrlDto>;

[RequirePermission("backup.manage")]
public sealed record CompleteDriveAuthCommand(string Code, string CodeVerifier, string RedirectUri) : ICommand<Unit>;

[RequirePermission("backup.manage")]
public sealed record ListDriveBackupsQuery : IQuery<IReadOnlyList<DriveBackupFileDto>>;

[RequirePermission("backup.manage")]
public sealed record RestoreFromDriveCommand(string RemoteFileId) : IRequest<Unit>;

[RequirePermission("backup.manage")]
public sealed record RestoreLocalBackupCommand(string BackupPath) : IRequest<Unit>;

[RequirePermission("backup.manage")]
public sealed record GetBackupScheduleQuery : IQuery<BackupScheduleDto>;

[RequirePermission("backup.manage")]
public sealed record UpdateBackupScheduleCommand(bool Enabled, string Time, BackupTarget Target) : ICommand<BackupScheduleDto>;

internal sealed class BackupHandlers :
    IRequestHandler<RunBackupCommand, Guid>,
    IRequestHandler<GetBackupHistoryQuery, IReadOnlyList<BackupLogDto>>,
    IRequestHandler<GetDriveAuthUrlQuery, DriveAuthUrlDto>,
    IRequestHandler<CompleteDriveAuthCommand, Unit>,
    IRequestHandler<ListDriveBackupsQuery, IReadOnlyList<DriveBackupFileDto>>,
    IRequestHandler<RestoreFromDriveCommand, Unit>,
    IRequestHandler<RestoreLocalBackupCommand, Unit>,
    IRequestHandler<GetBackupScheduleQuery, BackupScheduleDto>,
    IRequestHandler<UpdateBackupScheduleCommand, BackupScheduleDto>
{
    private readonly IApplicationDbContext _db;
    private readonly ICurrentUserService _currentUser;
    private readonly IBackupOrchestrator _orchestrator;
    private readonly IBackupStorageClient _driveClient;
    private readonly IBackupScheduleManager? _scheduleManager;

    public BackupHandlers(
        IApplicationDbContext db,
        ICurrentUserService currentUser,
        IBackupOrchestrator orchestrator,
        IBackupStorageClient driveClient,
        IBackupScheduleManager? scheduleManager = null)
    {
        _db = db;
        _currentUser = currentUser;
        _orchestrator = orchestrator;
        _driveClient = driveClient;
        _scheduleManager = scheduleManager;
    }

    public async Task<Guid> Handle(RunBackupCommand request, CancellationToken ct)
    {
        var businessId = _currentUser.BusinessId ?? throw new UnauthorizedAppException("AUTH_003", "Missing business context.");
        return await _orchestrator.RunBackupAsync(businessId, request.Target, ct);
    }

    public async Task<IReadOnlyList<BackupLogDto>> Handle(GetBackupHistoryQuery request, CancellationToken ct)
    {
        var businessId = _currentUser.BusinessId ?? throw new UnauthorizedAppException("AUTH_003", "Missing business context.");
        return await _db.BackupLogs.AsNoTracking()
            .Where(b => b.BusinessId == businessId)
            .OrderByDescending(b => b.StartedAt)
            .Take(Math.Clamp(request.Limit, 1, 100))
            .Select(b => new BackupLogDto(
                b.Id, b.BackupTarget, b.FileName, b.RemoteFileId, b.FileSizeBytes, b.Status, b.ErrorMessage, b.StartedAt, b.CompletedAt))
            .ToListAsync(ct);
    }

    public Task<DriveAuthUrlDto> Handle(GetDriveAuthUrlQuery request, CancellationToken ct)
    {
        var verifierBytes = RandomNumberGenerator.GetBytes(32);
        var codeVerifier = Base64UrlEncode(verifierBytes);
        var challengeBytes = SHA256.HashData(Encoding.ASCII.GetBytes(codeVerifier));
        var codeChallenge = Base64UrlEncode(challengeBytes);
        var state = Guid.NewGuid().ToString("N");

        var url = _driveClient.BuildAuthorizationUrl(state, codeChallenge, request.RedirectUri);
        return Task.FromResult(new DriveAuthUrlDto(url, state, codeVerifier));
    }

    public async Task<Unit> Handle(CompleteDriveAuthCommand request, CancellationToken ct)
    {
        var businessId = _currentUser.BusinessId ?? throw new UnauthorizedAppException("AUTH_003", "Missing business context.");
        var refreshToken = await _driveClient.ExchangeAuthorizationCodeAsync(request.Code, request.CodeVerifier, request.RedirectUri, ct);

        var existing = await _db.AppSettings.FirstOrDefaultAsync(s => s.BusinessId == businessId && s.SettingKey == BackupConstants.DriveTokenSettingKey, ct);
        var bytes = Encoding.UTF8.GetBytes(refreshToken);

        if (existing is null)
        {
            _db.AppSettings.Add(AppSetting.Create(businessId, BackupConstants.DriveTokenSettingKey, null, bytes, isSecret: true));
        }
        else
        {
            existing.UpdateValue(null, bytes);
        }

        await _db.SaveChangesAsync(ct);
        return Unit.Value;
    }

    public async Task<IReadOnlyList<DriveBackupFileDto>> Handle(ListDriveBackupsQuery request, CancellationToken ct)
    {
        var businessId = _currentUser.BusinessId ?? throw new UnauthorizedAppException("AUTH_003", "Missing business context.");
        var business = await _db.Businesses.AsNoTracking().FirstOrDefaultAsync(b => b.Id == businessId, ct)
            ?? throw new NotFoundException("BUS_001", "Business not found.");
        var setting = await _db.AppSettings.AsNoTracking()
            .FirstOrDefaultAsync(s => s.BusinessId == businessId && s.SettingKey == BackupConstants.DriveTokenSettingKey, ct);

        if (setting?.EncryptedBlob is null || setting.EncryptedBlob.Length == 0)
            throw new AppException("BKP_002", "Google Drive is not connected for this business.", 400);

        var token = Encoding.UTF8.GetString(setting.EncryptedBlob);
        return await _driveClient.ListBackupsAsync(token, business.Name, ct);
    }

    public async Task<Unit> Handle(RestoreFromDriveCommand request, CancellationToken ct)
    {
        var businessId = _currentUser.BusinessId ?? throw new UnauthorizedAppException("AUTH_003", "Missing business context.");
        await _orchestrator.RestoreFromDriveAsync(businessId, request.RemoteFileId, ct);
        return Unit.Value;
    }

    public async Task<Unit> Handle(RestoreLocalBackupCommand request, CancellationToken ct)
    {
        var businessId = _currentUser.BusinessId ?? throw new UnauthorizedAppException("AUTH_003", "Missing business context.");
        await _orchestrator.RestoreLocalBackupAsync(businessId, request.BackupPath, ct);
        return Unit.Value;
    }

    public async Task<BackupScheduleDto> Handle(GetBackupScheduleQuery request, CancellationToken ct)
    {
        var businessId = _currentUser.BusinessId ?? throw new UnauthorizedAppException("AUTH_003", "Missing business context.");
        var keys = new[]
        {
            BackupConstants.ScheduleEnabledSettingKey,
            BackupConstants.ScheduleTimeSettingKey,
            BackupConstants.ScheduleTargetSettingKey,
            BackupConstants.DriveTokenSettingKey
        };

        var settings = await _db.AppSettings.AsNoTracking()
            .Where(s => s.BusinessId == businessId && keys.Contains(s.SettingKey))
            .ToDictionaryAsync(s => s.SettingKey, ct);

        var enabled = !settings.TryGetValue(BackupConstants.ScheduleEnabledSettingKey, out var enabledSetting)
            || !bool.TryParse(enabledSetting.SettingValue, out var parsedEnabled)
            || parsedEnabled;

        var time = settings.TryGetValue(BackupConstants.ScheduleTimeSettingKey, out var timeSetting)
            && TimeOnly.TryParseExact(timeSetting.SettingValue, "HH:mm", CultureInfo.InvariantCulture, DateTimeStyles.None, out var parsedTime)
            ? parsedTime.ToString("HH:mm", CultureInfo.InvariantCulture)
            : BackupConstants.DefaultScheduleTime;

        var target = settings.TryGetValue(BackupConstants.ScheduleTargetSettingKey, out var targetSetting)
            && Enum.TryParse<BackupTarget>(targetSetting.SettingValue, ignoreCase: true, out var parsedTarget)
            ? parsedTarget
            : BackupTarget.LocalDisk;

        var isDriveConnected = settings.TryGetValue(BackupConstants.DriveTokenSettingKey, out var driveSetting)
            && driveSetting.EncryptedBlob is { Length: > 0 };

        return new BackupScheduleDto(enabled, time, target, isDriveConnected);
    }

    public async Task<BackupScheduleDto> Handle(UpdateBackupScheduleCommand request, CancellationToken ct)
    {
        var businessId = _currentUser.BusinessId ?? throw new UnauthorizedAppException("AUTH_003", "Missing business context.");
        if (!TimeOnly.TryParseExact(request.Time, "HH:mm", CultureInfo.InvariantCulture, DateTimeStyles.None, out var parsedTime))
            throw new AppException("BKP_004", "Backup time must be in 24-hour HH:mm format (e.g. 23:00).", 400);

        var normalizedTime = parsedTime.ToString("HH:mm", CultureInfo.InvariantCulture);
        await UpsertSettingAsync(businessId, BackupConstants.ScheduleEnabledSettingKey, request.Enabled ? "true" : "false", ct);
        await UpsertSettingAsync(businessId, BackupConstants.ScheduleTimeSettingKey, normalizedTime, ct);
        await UpsertSettingAsync(businessId, BackupConstants.ScheduleTargetSettingKey, request.Target.ToString(), ct);
        await _db.SaveChangesAsync(ct);

        _scheduleManager?.ApplySchedule(request.Enabled, parsedTime);

        var isDriveConnected = await _db.AppSettings.AsNoTracking()
            .AnyAsync(s => s.BusinessId == businessId && s.SettingKey == BackupConstants.DriveTokenSettingKey && s.EncryptedBlob != null, ct);

        return new BackupScheduleDto(request.Enabled, normalizedTime, request.Target, isDriveConnected);
    }

    private async Task UpsertSettingAsync(Guid businessId, string key, string value, CancellationToken ct)
    {
        var existing = await _db.AppSettings.FirstOrDefaultAsync(s => s.BusinessId == businessId && s.SettingKey == key, ct);
        if (existing is null)
            _db.AppSettings.Add(AppSetting.Create(businessId, key, value));
        else
            existing.UpdateValue(value);
    }

    private static string Base64UrlEncode(byte[] data) =>
        Convert.ToBase64String(data).TrimEnd('=').Replace('+', '-').Replace('/', '_');
}
