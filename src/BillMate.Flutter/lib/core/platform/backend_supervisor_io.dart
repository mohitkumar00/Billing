import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:path/path.dart' as p;

abstract final class BackendSupervisor {
  static Process? _apiProcess;
  static Process? _postgresProcess;

  static Future<void> ensureBackendRunning() async {
    if (!Platform.isWindows) return;
    try {
      await _ensurePostgresRunning();
      if (await isBackendHealthy()) return;

      final exeDir = p.dirname(Platform.resolvedExecutable);
      final apiCandidates = [
        p.join(exeDir, 'api', 'BillMate.Api.exe'),
        p.join(exeDir, 'BillMate.Api.exe'),
        p.normalize(p.join(exeDir, '..', '..', '..', '..', '..', 'src', 'BillMate.Api', 'bin', 'Debug', 'net10.0', 'BillMate.Api.exe')),
        p.normalize(p.join(exeDir, '..', '..', '..', '..', '..', 'src', 'BillMate.Api', 'bin', 'Release', 'net10.0', 'BillMate.Api.exe')),
      ];

      final apiExe = apiCandidates.firstWhere(
        (c) => File(c).existsSync(),
        orElse: () => '',
      );

      if (apiExe.isNotEmpty) {
        final env = Map<String, String>.from(Platform.environment)
          ..['ASPNETCORE_URLS'] = 'http://localhost:5051'
          ..['Jwt__SigningKey'] = _getOrCreateLocalSigningKey();

        _apiProcess = await Process.start(
          apiExe,
          const [],
          workingDirectory: p.dirname(apiExe),
          environment: env,
          mode: ProcessStartMode.detachedWithStdio,
        );
      } else {
        final devCsproj = p.normalize(p.join(
          exeDir, '..', '..', '..', '..', '..', 'src', 'BillMate.Api', 'BillMate.Api.csproj',
        ));
        if (File(devCsproj).existsSync()) {
          _apiProcess = await Process.start(
            'dotnet',
            ['run', '--project', devCsproj, '--launch-profile', 'http'],
            workingDirectory: p.dirname(devCsproj),
            mode: ProcessStartMode.detachedWithStdio,
          );
        }
      }

      for (var i = 0; i < 30; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
        if (await isBackendHealthy()) break;
      }
    } catch (_) {
      // Keep UI responsive even if local supervisor fails
    }
  }

  static Future<void> _ensurePostgresRunning() async {
    if (await _isPortOpen('127.0.0.1', 5432)) return;

    final localAppData = Platform.environment['LOCALAPPDATA'] ?? '';
    final exeDir = p.dirname(Platform.resolvedExecutable);

    final pgCandidates = [
      if (localAppData.isNotEmpty) p.join(localAppData, 'PostgreSQL', 'pgsql', 'bin', 'postgres.exe'),
      p.join(exeDir, 'pgsql', 'bin', 'postgres.exe'),
      p.join(exeDir, 'db', 'pgsql', 'bin', 'postgres.exe'),
      r'C:\Program Files\PostgreSQL\16\bin\postgres.exe',
    ];

    final dataCandidates = [
      if (localAppData.isNotEmpty) p.join(localAppData, 'PostgreSQL', 'data'),
      p.join(exeDir, 'data'),
      p.join(exeDir, 'db', 'data'),
    ];

    final pgExe = pgCandidates.firstWhere((c) => File(c).existsSync(), orElse: () => '');
    final dataDir = dataCandidates.firstWhere((c) => Directory(c).existsSync(), orElse: () => '');

    if (pgExe.isNotEmpty && dataDir.isNotEmpty) {
      _postgresProcess = await Process.start(
        pgExe,
        ['-D', dataDir],
        workingDirectory: p.dirname(pgExe),
        mode: ProcessStartMode.detachedWithStdio,
      );
      for (var i = 0; i < 16; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
        if (await _isPortOpen('127.0.0.1', 5432)) break;
      }
    }
  }

  static String _getOrCreateLocalSigningKey() {
    final localAppData = Platform.environment['LOCALAPPDATA'] ?? Directory.systemTemp.path;
    final dir = Directory(p.join(localAppData, 'BillMate'));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    final keyFile = File(p.join(dir.path, 'api_signing.key'));
    if (keyFile.existsSync()) {
      final existing = keyFile.readAsStringSync().trim();
      if (existing.length >= 32) return existing;
    }
    final rng = Random.secure();
    final bytes = List<int>.generate(48, (_) => rng.nextInt(256));
    final generated = base64Encode(bytes);
    keyFile.writeAsStringSync(generated);
    return generated;
  }

  static Future<bool> isBackendHealthy() async {
    try {
      final client = HttpClient()..connectionTimeout = const Duration(seconds: 2);
      final req = await client.getUrl(Uri.parse('http://localhost:5051/health/ping'));
      final res = await req.close();
      client.close();
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (_) {
      return false;
    }
  }

  static Future<void> shutdown() async {
    try {
      _apiProcess?.kill();
      _apiProcess = null;
    } catch (_) {}
    try {
      _postgresProcess?.kill();
      _postgresProcess = null;
    } catch (_) {}
  }

  static Future<bool> _isPortOpen(String host, int port) async {
    try {
      final socket = await Socket.connect(host, port, timeout: const Duration(milliseconds: 500));
      await socket.close();
      return true;
    } catch (_) {
      return false;
    }
  }
}
