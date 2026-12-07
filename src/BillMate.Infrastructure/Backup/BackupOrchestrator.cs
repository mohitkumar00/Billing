using System.Diagnostics;
using System.ComponentModel;
using System.IO.Compression;
using System.Security.Cryptography;
using System.Text;
using System.Runtime.InteropServices;
using BillMate.Application.Common.Exceptions;
using BillMate.Application.Common.Interfaces;
using BillMate.Application.Features.Backup;
using BillMate.Domain.Entities;
using BillMate.Domain.Enums;
using BillMate.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging;
using Npgsql;

namespace BillMate.Infrastructure.Backup;

public sealed class PgToolsRunner : IPgToolsRunner
{
    private readonly string _pgBinDirectory;
    private readonly string _dockerContainer;
    private readonly int _defaultPort;

    public PgToolsRunner(IConfiguration configuration)
    {
        _pgBinDirectory = configuration["Postgres:BinDirectory"] ?? string.Empty;
        _dockerContainer = configuration["Postgres:DockerContainer"] ?? string.Empty;
        var defaultConn = configuration.GetConnectionString("DefaultConnection");
        _defaultPort = !string.IsNullOrWhiteSpace(defaultConn)
            ? new NpgsqlConnectionStringBuilder(defaultConn).Port
            : 5432;
    }

    public async Task DumpCustomFormatAsync(string connectionString, string outputDumpPath, CancellationToken ct = default)
    {
        var csb = new NpgsqlConnectionStringBuilder(connectionString);
        var hostExe = TryResolveHostToolPath("pg_dump");
        if (hostExe is not null)
        {
            await RunPgToolAsync(hostExe, "pg_dump",
                ["-h", csb.Host ?? "localhost", "-p", csb.Port.ToString(), "-U", csb.Username ?? "postgres", "-F", "c", "--no-owner", "-f", outputDumpPath, csb.Database ?? "billmatedb"],
                csb.Password, ct);
            return;
        }

        var container = await TryResolveDockerContainerAsync(csb.Port, ct);
        if (container is not null)
        {
            await RunDockerDumpToFileAsync(
                ["exec", "-e", "PGPASSWORD", container, "pg_dump", "-h", "localhost", "-p", "5432", "-U", csb.Username ?? "postgres", "-F", "c", "--no-owner", csb.Database ?? "billmatedb"],
                csb.Password, outputDumpPath, ct);
            return;
        }

        throw CreateMissingToolException("pg_dump", "Tool not found on host PATH or standard PostgreSQL directories, and no matching Postgres Docker container was found.");
    }

    public async Task VerifyDumpAsync(string dumpPath, CancellationToken ct = default)
    {
        var hostExe = TryResolveHostToolPath("pg_restore");
        if (hostExe is not null)
        {
            await RunPgToolAsync(hostExe, "pg_restore", ["--list", dumpPath], password: null, ct);
            return;
        }

        var container = await TryResolveDockerContainerAsync(_defaultPort, ct);
        if (container is not null)
        {
            await RunDockerWithInputFileAsync(["exec", "-i", container, "pg_restore", "--list"], null, "pg_restore", dumpPath, ct);
            return;
        }

        throw CreateMissingToolException("pg_restore", "Tool not found on host PATH or standard PostgreSQL directories, and no matching Postgres Docker container was found.");
    }

    public async Task RecreateDatabaseAsync(string connectionString, CancellationToken ct = default)
    {
        var csb = new NpgsqlConnectionStringBuilder(connectionString);
        var targetDb = csb.Database ?? "billmatedb";
        var adminCsb = new NpgsqlConnectionStringBuilder(connectionString) { Database = "postgres" };

        await using var conn = new NpgsqlConnection(adminCsb.ConnectionString);
        await conn.OpenAsync(ct);

        await using (var killCmd = new NpgsqlCommand(
            $"SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE datname = @db AND pid <> pg_backend_pid();", conn))
        {
            killCmd.Parameters.AddWithValue("db", targetDb);
            await killCmd.ExecuteNonQueryAsync(ct);
        }

        var safeIdent = targetDb.Replace("\"", "\"\"");
        await using (var dropCmd = new NpgsqlCommand($"DROP DATABASE IF EXISTS \"{safeIdent}\";", conn))
            await dropCmd.ExecuteNonQueryAsync(ct);

        await using (var createCmd = new NpgsqlCommand($"CREATE DATABASE \"{safeIdent}\";", conn))
            await createCmd.ExecuteNonQueryAsync(ct);
    }

    public async Task RestoreDumpAsync(string connectionString, string dumpPath, CancellationToken ct = default)
    {
        var csb = new NpgsqlConnectionStringBuilder(connectionString);
        var hostExe = TryResolveHostToolPath("pg_restore");
        if (hostExe is not null)
        {
            await RunPgToolAsync(hostExe, "pg_restore",
                ["-h", csb.Host ?? "localhost", "-p", csb.Port.ToString(), "-U", csb.Username ?? "postgres", "-d", csb.Database ?? "billmatedb", "--no-owner", "--clean", "--if-exists", dumpPath],
                csb.Password, ct);
            return;
        }

        var container = await TryResolveDockerContainerAsync(csb.Port, ct);
        if (container is not null)
        {
            await RunDockerWithInputFileAsync(
                ["exec", "-i", "-e", "PGPASSWORD", container, "pg_restore", "-h", "localhost", "-p", "5432", "-U", csb.Username ?? "postgres", "-d", csb.Database ?? "billmatedb", "--no-owner", "--clean", "--if-exists"],
                csb.Password, "pg_restore", dumpPath, ct);
            return;
        }

        throw CreateMissingToolException("pg_restore", "Tool not found on host PATH or standard PostgreSQL directories, and no matching Postgres Docker container was found.");
    }

    private static AppException CreateMissingToolException(string toolName, string details) =>
        new("BKP_004", $"Failed to start {toolName}. Ensure PostgreSQL client tools are installed and set Postgres:BinDirectory in configuration. Details: {details}");

    private static async Task RunPgToolAsync(string exe, string toolName, IReadOnlyList<string> arguments, string? password, CancellationToken ct)
    {
        var psi = new ProcessStartInfo(exe)
        {
            RedirectStandardError = true,
            RedirectStandardOutput = true,
            UseShellExecute = false,
            CreateNoWindow = true
        };
        foreach (var arg in arguments)
            psi.ArgumentList.Add(arg);

        if (!string.IsNullOrEmpty(password))
            psi.Environment["PGPASSWORD"] = password;

        Process? proc;
        try
        {
            proc = Process.Start(psi);
        }
        catch (Win32Exception ex)
        {
            throw CreateMissingToolException(toolName, ex.Message);
        }

        if (proc is null)
            throw new AppException("BKP_004", $"Failed to start {toolName}.");

        using (proc)
        {
            var stderr = await proc.StandardError.ReadToEndAsync(ct);
            await proc.WaitForExitAsync(ct);

            if (proc.ExitCode != 0)
                throw new AppException("BKP_005", $"{toolName} exited with code {proc.ExitCode}: {stderr}");
        }
    }

    private static async Task RunDockerDumpToFileAsync(IReadOnlyList<string> dockerArgs, string? password, string outputDumpPath, CancellationToken ct)
    {
        var psi = new ProcessStartInfo("docker")
        {
            RedirectStandardError = true,
            RedirectStandardOutput = true,
            UseShellExecute = false,
            CreateNoWindow = true
        };
        foreach (var arg in dockerArgs)
            psi.ArgumentList.Add(arg);
        if (!string.IsNullOrEmpty(password))
            psi.Environment["PGPASSWORD"] = password;

        using var proc = Process.Start(psi) ?? throw new AppException("BKP_004", "Failed to start docker for pg_dump.");
        var stderrTask = proc.StandardError.ReadToEndAsync(ct);

        await using (var fs = File.Create(outputDumpPath))
        {
            await proc.StandardOutput.BaseStream.CopyToAsync(fs, ct);
        }

        var stderr = await stderrTask;
        await proc.WaitForExitAsync(ct);
        if (proc.ExitCode != 0)
            throw new AppException("BKP_005", $"pg_dump (docker) exited with code {proc.ExitCode}: {stderr}");
    }

    private static async Task RunDockerWithInputFileAsync(IReadOnlyList<string> dockerArgs, string? password, string toolName, string inputDumpPath, CancellationToken ct)
    {
        var psi = new ProcessStartInfo("docker")
        {
            RedirectStandardInput = true,
            RedirectStandardError = true,
            RedirectStandardOutput = true,
            UseShellExecute = false,
            CreateNoWindow = true
        };
        foreach (var arg in dockerArgs)
            psi.ArgumentList.Add(arg);
        if (!string.IsNullOrEmpty(password))
            psi.Environment["PGPASSWORD"] = password;

        using var proc = Process.Start(psi) ?? throw new AppException("BKP_004", $"Failed to start docker for {toolName}.");
        var stderrTask = proc.StandardError.ReadToEndAsync(ct);
        var stdoutTask = proc.StandardOutput.ReadToEndAsync(ct);

        await using (var fs = File.OpenRead(inputDumpPath))
        {
            await fs.CopyToAsync(proc.StandardInput.BaseStream, ct);
        }
        proc.StandardInput.Close();

        var stderr = await stderrTask;
        _ = await stdoutTask;
        await proc.WaitForExitAsync(ct);
        if (proc.ExitCode != 0)
            throw new AppException("BKP_005", $"{toolName} (docker) exited with code {proc.ExitCode}: {stderr}");
    }

    private async Task<string?> TryResolveDockerContainerAsync(int port, CancellationToken ct)
    {
        if (!string.IsNullOrWhiteSpace(_dockerContainer))
            return _dockerContainer;

        try
        {
            var psi = new ProcessStartInfo("docker", $"ps --filter \"publish={port}\" --format \"{{{{.Names}}}}\"")
            {
                RedirectStandardOutput = true,
                RedirectStandardError = true,
                UseShellExecute = false,
                CreateNoWindow = true
            };
            using var proc = Process.Start(psi);
            if (proc is null) return null;
            var output = await proc.StandardOutput.ReadToEndAsync(ct);
            await proc.WaitForExitAsync(ct);
            if (proc.ExitCode != 0) return null;

            return output.Split(['\r', '\n'], StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries).FirstOrDefault();
        }
        catch
        {
            return null;
        }
    }

    private string? TryResolveHostToolPath(string toolName)
    {
        var fileName = RuntimeInformation.IsOSPlatform(OSPlatform.Windows) ? $"{toolName}.exe" : toolName;

        var pathResolved = ResolveFromSystemPath(fileName);
        if (!string.IsNullOrWhiteSpace(pathResolved))
        {
            return pathResolved;
        }

        if (!string.IsNullOrWhiteSpace(_pgBinDirectory))
        {
            var configuredPath = Path.Combine(_pgBinDirectory, fileName);
            if (File.Exists(configuredPath))
            {
                return configuredPath;
            }
        }

        if (!RuntimeInformation.IsOSPlatform(OSPlatform.Windows))
        {
            return null;
        }

        var localAppData = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
        var candidates = new[]
        {
            Path.Combine(localAppData, "PostgreSQL", "pgsql", "bin", fileName),
            Path.Combine(AppContext.BaseDirectory, "pgsql", "bin", fileName),
            Path.Combine(AppContext.BaseDirectory, "db", "pgsql", "bin", fileName),
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), "PostgreSQL", "17", "bin", fileName),
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), "PostgreSQL", "16", "bin", fileName),
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), "PostgreSQL", "15", "bin", fileName),
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), "PostgreSQL", "14", "bin", fileName),
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), "PostgreSQL", "13", "bin", fileName),
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86), "PostgreSQL", "17", "bin", fileName),
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86), "PostgreSQL", "16", "bin", fileName),
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86), "PostgreSQL", "15", "bin", fileName)
        };

        return candidates.FirstOrDefault(File.Exists);
    }

    private static string? ResolveFromSystemPath(string fileName)
    {
        var path = Environment.GetEnvironmentVariable("PATH");
        if (string.IsNullOrWhiteSpace(path))
        {
            return null;
        }

        foreach (var segment in path.Split(Path.PathSeparator, StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries))
        {
            try
            {
                var candidate = Path.Combine(segment, fileName);
                if (File.Exists(candidate))
                {
                    return candidate;
                }
            }
            catch
            {
                // Ignore malformed PATH segment and continue.
            }
        }

        return null;
    }
}

public sealed class BackupOrchestrator : IBackupOrchestrator
{
    private readonly AppDbContext _db;
    private readonly IBackupStorageClient _driveClient;
    private readonly IPgToolsRunner _pgTools;
    private readonly IConfiguration _configuration;
    private readonly ILogger<BackupOrchestrator> _logger;

    public BackupOrchestrator(
        AppDbContext db,
        IBackupStorageClient driveClient,
        IPgToolsRunner pgTools,
        IConfiguration configuration,
        ILogger<BackupOrchestrator> logger)
    {
        _db = db;
        _driveClient = driveClient;
        _pgTools = pgTools;
        _configuration = configuration;
        _logger = logger;
    }

    public async Task<Guid> RunBackupAsync(Guid businessId, BackupTarget target, CancellationToken ct = default)
    {
        var business = await _db.Businesses.AsNoTracking().FirstOrDefaultAsync(b => b.Id == businessId, ct)
            ?? throw new NotFoundException("BUS_001", "Business not found.");

        var timestamp = DateTimeOffset.UtcNow.ToOffset(TimeSpan.FromHours(5.5)).ToString("yyyyMMdd_HHmmss");
        var gzFileName = $"billmate_{timestamp}.dump.gz";
        var log = BackupLog.Start(businessId, target, gzFileName);
        _db.BackupLogs.Add(log);
        await _db.SaveChangesAsync(ct);

        var tempDump = Path.Combine(Path.GetTempPath(), $"billmate_{Guid.NewGuid():N}.dump");
        var tempGz = $"{tempDump}.gz";

        try
        {
            var connStr = _configuration.GetConnectionString("DefaultConnection")
                ?? throw new AppException("BKP_006", "Database connection string missing.");

            await _pgTools.DumpCustomFormatAsync(connStr, tempDump, ct);
            await _pgTools.VerifyDumpAsync(tempDump, ct);

            await CompressGzipAsync(tempDump, tempGz, ct);
            var sizeBytes = new FileInfo(tempGz).Length;
            var sha256 = await ComputeSha256HexAsync(tempGz, ct);
            log.MarkVerified(sizeBytes, sha256);

            if (target == BackupTarget.GoogleDrive)
            {
                var setting = await _db.AppSettings.AsNoTracking()
                    .FirstOrDefaultAsync(s => s.BusinessId == businessId && s.SettingKey == BackupConstants.DriveTokenSettingKey, ct)
                    ?? throw new AppException("BKP_002", "Google Drive is not connected.", 400);

                var refreshToken = Encoding.UTF8.GetString(setting.EncryptedBlob!);
                var remoteId = await _driveClient.UploadResumableAsync(refreshToken, business.Name, tempGz, gzFileName, ct);
                log.MarkUploaded(remoteId);
                await _driveClient.PruneOldBackupsAsync(refreshToken, business.Name, keepDays: 30, minKeepCount: 5, ct);
            }
            else
            {
                var localDir = _configuration["Backup:LocalDirectory"]
                    ?? Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData), "BillMate", "Backups");
                Directory.CreateDirectory(localDir);
                var dest = Path.Combine(localDir, gzFileName);
                File.Copy(tempGz, dest, overwrite: true);
                log.MarkUploaded(dest);
            }

            await _db.SaveChangesAsync(ct);
            return log.Id;
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Backup failed for Business={BusinessId}, Target={Target}", businessId, target);
            log.MarkFailed(ex.Message);
            await _db.SaveChangesAsync(ct);
            throw;
        }
        finally
        {
            if (File.Exists(tempDump)) File.Delete(tempDump);
            if (File.Exists(tempGz)) File.Delete(tempGz);
        }
    }

    public async Task RestoreFromDriveAsync(Guid businessId, string remoteFileId, CancellationToken ct = default)
    {
        var setting = await _db.AppSettings.AsNoTracking()
            .FirstOrDefaultAsync(s => s.BusinessId == businessId && s.SettingKey == BackupConstants.DriveTokenSettingKey, ct)
            ?? throw new AppException("BKP_002", "Google Drive is not connected.", 400);

        var refreshToken = Encoding.UTF8.GetString(setting.EncryptedBlob!);
        var tempGz = Path.Combine(Path.GetTempPath(), $"restore_{Guid.NewGuid():N}.dump.gz");
        var tempDump = Path.ChangeExtension(tempGz, null);

        try
        {
            await _driveClient.DownloadBackupAsync(refreshToken, remoteFileId, tempGz, ct);
            await DecompressGzipAsync(tempGz, tempDump, ct);
            await _pgTools.VerifyDumpAsync(tempDump, ct);

            var connStr = _configuration.GetConnectionString("DefaultConnection")
                ?? throw new AppException("BKP_006", "Database connection string missing.");

            await _pgTools.RecreateDatabaseAsync(connStr, ct);
            await _pgTools.RestoreDumpAsync(connStr, tempDump, ct);
        }
        finally
        {
            if (File.Exists(tempGz)) File.Delete(tempGz);
            if (File.Exists(tempDump)) File.Delete(tempDump);
        }
    }

    public async Task RestoreLocalBackupAsync(Guid businessId, string backupFilePath, CancellationToken ct = default)
    {
        if (string.IsNullOrWhiteSpace(backupFilePath))
            throw new AppException("BKP_007", "Backup file path is required.", 400);

        var localDir = _configuration["Backup:LocalDirectory"]
            ?? Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData), "BillMate", "Backups");
        var baseDirFull = Path.GetFullPath(localDir);
        if (!baseDirFull.EndsWith(Path.DirectorySeparatorChar))
            baseDirFull += Path.DirectorySeparatorChar;

        var candidate = Path.IsPathRooted(backupFilePath)
            ? Path.GetFullPath(backupFilePath)
            : Path.GetFullPath(Path.Combine(baseDirFull, backupFilePath));

        if (!candidate.StartsWith(baseDirFull, StringComparison.OrdinalIgnoreCase))
            throw new AppException("BKP_008", "Backup path must reside within the configured backup directory.", 403);

        if (!File.Exists(candidate))
            throw new AppException("BKP_007", $"Backup file '{Path.GetFileName(candidate)}' does not exist on disk.", 404);

        var tempDump = Path.Combine(Path.GetTempPath(), $"restore_local_{Guid.NewGuid():N}.dump");
        var cleanupTempDump = false;

        try
        {
            string dumpToRestore;
            if (candidate.EndsWith(".gz", StringComparison.OrdinalIgnoreCase))
            {
                await DecompressGzipAsync(candidate, tempDump, ct);
                cleanupTempDump = true;
                dumpToRestore = tempDump;
            }
            else
            {
                dumpToRestore = candidate;
            }

            await _pgTools.VerifyDumpAsync(dumpToRestore, ct);

            var connStr = _configuration.GetConnectionString("DefaultConnection")
                ?? throw new AppException("BKP_006", "Database connection string missing.");

            await _pgTools.RecreateDatabaseAsync(connStr, ct);
            await _pgTools.RestoreDumpAsync(connStr, dumpToRestore, ct);
        }
        finally
        {
            if (cleanupTempDump && File.Exists(tempDump))
            {
                File.Delete(tempDump);
            }
        }
    }

    private static async Task CompressGzipAsync(string sourcePath, string destGzPath, CancellationToken ct)
    {
        await using var input = File.OpenRead(sourcePath);
        await using var output = File.Create(destGzPath);
        await using var gzip = new GZipStream(output, CompressionLevel.Optimal);
        await input.CopyToAsync(gzip, ct);
    }

    private static async Task DecompressGzipAsync(string sourceGzPath, string destPath, CancellationToken ct)
    {
        const long maxDecompressedBytes = 512L * 1024 * 1024;
        await using var input = File.OpenRead(sourceGzPath);
        await using var gzip = new GZipStream(input, CompressionMode.Decompress);
        await using var output = File.Create(destPath);
        var buffer = new byte[81920];
        long total = 0;
        int read;
        while ((read = await gzip.ReadAsync(buffer, ct)) > 0)
        {
            total += read;
            if (total > maxDecompressedBytes)
                throw new AppException("BKP_009", "Backup file exceeds maximum decompressed size limit.", 400);
            await output.WriteAsync(buffer.AsMemory(0, read), ct);
        }
    }

    private static async Task<string> ComputeSha256HexAsync(string path, CancellationToken ct)
    {
        await using var stream = File.OpenRead(path);
        var hash = await SHA256.HashDataAsync(stream, ct);
        return Convert.ToHexString(hash).ToLowerInvariant();
    }
}
