using System.Collections.ObjectModel;
using System.Globalization;
using BillMate.Application.Common.Interfaces;
using BillMate.Application.Features.Backup;
using BillMate.ClientCore.Api;
using BillMate.ClientCore.Services;
using BillMate.Domain.Enums;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using Refit;

namespace BillMate.ClientCore.ViewModels;

public sealed partial class RestoreWizardViewModel : StatefulViewModelBase
{
    private readonly IBillMateApi _api;
    private readonly IDriveOAuthService? _driveOAuth;

    public ObservableCollection<DriveBackupFileDto> AvailableBackups { get; } = [];
    public IReadOnlyList<BackupTarget> AvailableTargets { get; } = [BackupTarget.LocalDisk, BackupTarget.GoogleDrive];

    [ObservableProperty]
    private int _currentStep = 1; // 1 = Pick Backup, 2 = Confirm & Verify, 3 = Completed

    [ObservableProperty]
    private DriveBackupFileDto? _selectedBackup;

    [ObservableProperty]
    private bool _isRestoreCompleted;

    [ObservableProperty]
    private string _statusSubtitle = "Select a backup snapshot to restore your shop database.";

    [ObservableProperty]
    private bool _isDriveConnected;

    [ObservableProperty]
    private bool _isAutoBackupEnabled = true;

    [ObservableProperty]
    private TimeSpan _backupTime = new(23, 0, 0);

    [ObservableProperty]
    private BackupTarget _selectedBackupTarget = BackupTarget.LocalDisk;

    public string DriveConnectionStatusText => IsDriveConnected ? "☁️ Google Drive: Connected" : "☁️ Google Drive: Not Connected";

    partial void OnIsDriveConnectedChanged(bool value) => OnPropertyChanged(nameof(DriveConnectionStatusText));

    public RestoreWizardViewModel(IBillMateApi api, IDriveOAuthService? driveOAuth = null)
    {
        _api = api;
        _driveOAuth = driveOAuth;
    }

    [RelayCommand]
    public async Task LoadBackupsAsync(CancellationToken ct = default)
    {
        await SafeExecuteAsync(async () =>
        {
            CurrentStep = 1;
            IsRestoreCompleted = false;
            AvailableBackups.Clear();

            // 1. Retrieve historical/local backups
            try
            {
                var history = await _api.GetBackupHistoryAsync(30, ct);
                foreach (var h in history.Where(x => x.Status == BillMate.Domain.Enums.BackupStatus.Uploaded || x.Status == BillMate.Domain.Enums.BackupStatus.Verified))
                {
                    var isDrive = h.BackupTarget == BillMate.Domain.Enums.BackupTarget.GoogleDrive;
                    var label = isDrive ? $"☁️ [Drive] {h.FileName}" : $"💾 [Local] {h.FileName}";
                    var fileId = isDrive ? (h.RemoteFileId ?? h.Id.ToString()) : $"local:{h.RemoteFileId ?? h.FileName}";
                    AvailableBackups.Add(new DriveBackupFileDto(fileId, label, h.FileSizeBytes, h.StartedAt));
                }
            }
            catch
            {
                // Local history fetch may be empty or unconfigured initially
            }

            // 1b. Fetch backup schedule & Drive status
            try
            {
                var schedule = await _api.GetBackupScheduleAsync(ct);
                if (schedule is not null)
                {
                    IsAutoBackupEnabled = schedule.Enabled;
                    SelectedBackupTarget = schedule.Target;
                    IsDriveConnected = schedule.IsDriveConnected;
                    if (TimeSpan.TryParseExact(schedule.Time, "hh\\:mm", CultureInfo.InvariantCulture, out var parsedTime))
                    {
                        BackupTime = parsedTime;
                    }
                }
            }
            catch
            {
                // Schedule endpoint may be unavailable in older/mocked setups
            }

            // 2. Fetch Google Drive backups if configured
            try
            {
                var driveList = await _api.ListDriveBackupsAsync(ct);
                IsDriveConnected = true;
                foreach (var f in driveList)
                {
                    if (!AvailableBackups.Any(x => x.FileId == f.FileId))
                    {
                        AvailableBackups.Add(new DriveBackupFileDto(f.FileId, $"☁️ {f.FileName}", f.SizeBytes, f.CreatedAtUtc));
                    }
                }
            }
            catch (ApiException apiEx) when ((int)apiEx.StatusCode == 400 || apiEx.Content?.Contains("Google Drive") == true)
            {
                IsDriveConnected = false;
            }
            catch
            {
                IsDriveConnected = false;
            }

            IsEmpty = AvailableBackups.Count == 0;
            StatusSubtitle = AvailableBackups.Count > 0
                ? $"Found {AvailableBackups.Count} database snapshot(s). Select one to restore."
                : (IsDriveConnected
                    ? "No backups found. Click 'Create Local Backup Now' to create a snapshot."
                    : "No backups found. Google Drive is not connected, but you can create a local backup below.");
        });
    }

    [RelayCommand]
    public Task LoadDriveBackupsAsync(CancellationToken ct = default) => LoadBackupsAsync(ct);

    [RelayCommand]
    public async Task CreateLocalBackupAsync(CancellationToken ct = default)
    {
        await SafeExecuteAsync(async () =>
        {
            var res = await _api.RunBackupAsync(new RunBackupBody(BackupTarget.LocalDisk), ct);
            ToastMessage = "Local database backup created successfully!";
            await LoadBackupsAsync(ct);
        });
    }

    [RelayCommand]
    public async Task CreateDriveBackupAsync(CancellationToken ct = default)
    {
        await SafeExecuteAsync(async () =>
        {
            var res = await _api.RunBackupAsync(new RunBackupBody(BackupTarget.GoogleDrive), ct);
            ToastMessage = "Google Drive backup uploaded successfully!";
            await LoadBackupsAsync(ct);
        });
    }

    [RelayCommand]
    public async Task ConnectGoogleDriveAsync(CancellationToken ct = default)
    {
        if (_driveOAuth is null)
        {
            ErrorCode = "BKP_UI";
            ErrorMessage = "Google Drive OAuth service is unavailable.";
            HasError = true;
            return;
        }

        await SafeExecuteAsync(async () =>
        {
            await _driveOAuth.ConnectAsync(_api, ct);
            IsDriveConnected = true;
            ToastMessage = "Google Drive connected successfully!";
            await LoadBackupsAsync(ct);
        });
    }

    [RelayCommand]
    public async Task SaveBackupScheduleAsync(CancellationToken ct = default)
    {
        await SafeExecuteAsync(async () =>
        {
            var timeStr = $"{BackupTime.Hours:D2}:{BackupTime.Minutes:D2}";
            var updated = await _api.UpdateBackupScheduleAsync(
                new UpdateBackupScheduleCommand(IsAutoBackupEnabled, timeStr, SelectedBackupTarget),
                ct);
            IsAutoBackupEnabled = updated.Enabled;
            SelectedBackupTarget = updated.Target;
            ToastMessage = updated.Enabled
                ? $"Auto-backup scheduled daily at {updated.Time} ({updated.Target})."
                : "Auto-backup schedule disabled.";
        });
    }

    [RelayCommand]
    public void ProceedToConfirmation(DriveBackupFileDto backup)
    {
        SelectedBackup = backup;
        CurrentStep = 2;
    }

    [RelayCommand]
    public void CancelConfirmation()
    {
        SelectedBackup = null;
        CurrentStep = 1;
    }

    [RelayCommand]
    public async Task ExecuteRestoreAsync(CancellationToken ct = default)
    {
        if (SelectedBackup is null) return;

        await SafeExecuteAsync(async () =>
        {
            var fileId = SelectedBackup.FileId;
            if (fileId.StartsWith("local:", StringComparison.OrdinalIgnoreCase))
            {
                var path = fileId.Substring(6);
                await _api.RestoreLocalBackupAsync(new RestoreLocalBackupCommand(path), ct);
            }
            else
            {
                await _api.RestoreFromDriveAsync(new RestoreFromDriveCommand(fileId), ct);
            }

            CurrentStep = 3;
            IsRestoreCompleted = true;
            ToastMessage = $"Successfully restored database from '{SelectedBackup.FileName}'.";
        });
    }
}

public sealed partial class PinLoginViewModel : StatefulViewModelBase
{
    private readonly IBillMateApi _api;
    private readonly ClientSessionState _session;
    private readonly INavigationService? _navigation;
    private readonly Offline.OfflineLocalStore? _offlineStore;

    public ObservableCollection<Application.Features.Auth.ShopUserDto> ShopUsers { get; } = [];

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(MaskedPinDots))]
    private string _pinInput = string.Empty;

    [ObservableProperty]
    private Guid _selectedUserId;

    [ObservableProperty]
    private string _serverAddress = "http://localhost:5051";

    [ObservableProperty]
    private string _shopTitle = "BillMate POS";

    [ObservableProperty]
    private bool _isServerSettingsOpen;

    public string MaskedPinDots => new string('●', PinInput.Length).PadRight(4, '○');

    public PinLoginViewModel(
        IBillMateApi api,
        ClientSessionState session,
        INavigationService? navigation = null,
        Offline.OfflineLocalStore? offlineStore = null)
    {
        _api = api;
        _session = session;
        _navigation = navigation;
        _offlineStore = offlineStore;
        _serverAddress = session.ServerBaseUrl;
        _shopTitle = string.IsNullOrWhiteSpace(session.ShopCode)
            ? session.BusinessName
            : $"{session.BusinessName} ({session.ShopCode})";
    }

    [RelayCommand]
    public async Task LoadShopUsersAsync(CancellationToken ct = default)
    {
        if (string.IsNullOrWhiteSpace(_session.CurrentAuth?.AccessToken))
            return;

        try
        {
            var users = await _api.GetShopUsersAsync(ct);
            ShopUsers.Clear();
            foreach (var u in users)
                ShopUsers.Add(u);

            if (SelectedUserId == Guid.Empty && ShopUsers.Count > 0)
                SelectedUserId = ShopUsers[0].Id;
        }
        catch
        {
            // Keep existing selection if offline
        }
    }

    [RelayCommand]
    public async Task SwitchShopAsync()
    {
        _session.CurrentAuth = null;
        _session.ShopCode = null;
        if (_navigation is not null)
            await _navigation.NavigateToAsync("//login");
    }

    [RelayCommand]
    public void ToggleServerSettings()
    {
        IsServerSettingsOpen = !IsServerSettingsOpen;
    }

    [RelayCommand]
    public void SaveServerAddress()
    {
        if (!string.IsNullOrWhiteSpace(ServerAddress))
        {
            _session.ServerBaseUrl = ServerAddress.Trim().TrimEnd('/');
            IsServerSettingsOpen = false;
            ToastMessage = $"Server updated to {_session.ServerBaseUrl}";
        }
    }

    [RelayCommand]
    public void AppendDigit(string digit)
    {
        if (PinInput.Length >= 6 || string.IsNullOrEmpty(digit) || !char.IsDigit(digit[0])) return;
        PinInput += digit[0];
    }

    [RelayCommand]
    public void Backspace()
    {
        if (PinInput.Length > 0) PinInput = PinInput[..^1];
    }

    [RelayCommand]
    public async Task CancelAndBackAsync()
    {
        if (_navigation != null)
        {
            await _navigation.NavigateToAsync("//pos");
        }
    }

    [RelayCommand]
    public async Task SubmitPinAsync(CancellationToken ct = default)
    {
        if (PinInput.Length < 4) return;

        var targetUserId = SelectedUserId != Guid.Empty ? (Guid?)SelectedUserId : _session.CurrentAuth?.UserId;
        var businessId = _session.CurrentAuth?.BusinessId;

        try
        {
            await SafeExecuteAsync(async () =>
            {
                var auth = await _api.PinLoginAsync(
                    new Application.Features.Auth.PinLoginCommand(targetUserId, PinInput, _session.DeviceId, businessId, _session.ShopCode),
                    ct);
                _session.CurrentAuth = auth;
                _session.ShopCode = auth.ShopCode ?? _session.ShopCode;
                _session.BusinessName = auth.BusinessName ?? _session.BusinessName;
                if (_offlineStore is not null)
                    await _offlineStore.EnsureTenantScopeAsync(auth.BusinessId, ct);

                PinInput = string.Empty;
                ToastMessage = $"Welcome back, {auth.FullName}!";

                if (_navigation is not null)
                {
                    await _navigation.NavigateToAsync("//pos");
                }
            });
        }
        finally
        {
            if (HasError)
            {
                PinInput = string.Empty;
            }
        }
    }
}

public sealed partial class ShopLoginViewModel : StatefulViewModelBase
{
    private readonly IBillMateApi _api;
    private readonly ClientSessionState _session;
    private readonly INavigationService? _navigation;
    private readonly Offline.OfflineLocalStore? _offlineStore;

    [ObservableProperty]
    private string _shopCode = string.Empty;

    [ObservableProperty]
    private string _email = string.Empty;

    [ObservableProperty]
    private string _password = string.Empty;

    [ObservableProperty]
    private string _serverAddress = "http://localhost:5051";

    public ShopLoginViewModel(
        IBillMateApi api,
        ClientSessionState session,
        INavigationService? navigation = null,
        Offline.OfflineLocalStore? offlineStore = null)
    {
        _api = api;
        _session = session;
        _navigation = navigation;
        _offlineStore = offlineStore;
        _serverAddress = session.ServerBaseUrl;
        _shopCode = session.ShopCode ?? string.Empty;
    }

    [RelayCommand]
    public async Task LoginAsync(CancellationToken ct = default)
    {
        if (string.IsNullOrWhiteSpace(ShopCode) || string.IsNullOrWhiteSpace(Email) || string.IsNullOrWhiteSpace(Password))
        {
            ErrorMessage = "Shop Code, Email, and Password are required.";
            return;
        }

        if (!string.IsNullOrWhiteSpace(ServerAddress))
            _session.ServerBaseUrl = ServerAddress.Trim().TrimEnd('/');

        await SafeExecuteAsync(async () =>
        {
            var auth = await _api.LoginAsync(
                new Application.Features.Auth.LoginCommand(Email.Trim(), Password, _session.DeviceId, ShopCode.Trim().ToUpperInvariant()),
                ct);

            _session.CurrentAuth = auth;
            _session.ShopCode = auth.ShopCode ?? ShopCode.Trim().ToUpperInvariant();
            _session.BusinessName = auth.BusinessName ?? _session.BusinessName;

            if (_offlineStore is not null)
                await _offlineStore.EnsureTenantScopeAsync(auth.BusinessId, ct);

            Password = string.Empty;
            ToastMessage = $"Signed in to {_session.BusinessName}";

            if (_navigation is not null)
                await _navigation.NavigateToAsync("//pos");
        });
    }
}
