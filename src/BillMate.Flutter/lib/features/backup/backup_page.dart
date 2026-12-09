import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/constants/design_tokens.dart';
import '../../core/network/billmate_api.dart';
import '../../core/network/session_state.dart';
import '../../core/platform/thermal_printer_service.dart';
import '../../shared/widgets/state_views.dart';

class BackupPage extends ConsumerStatefulWidget {
  const BackupPage({super.key});

  @override
  ConsumerState<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends ConsumerState<BackupPage> {
  final _printerIpCtrl = TextEditingController(text: '192.168.1.100');
  final _printerPortCtrl = TextEditingController(text: '9100');

  bool _loading = true;
  List<dynamic> _history = const [];
  List<dynamic> _driveBackups = const [];
  int _restoreStep = 0; // 0: Pick, 1: Verify, 2: Done
  Map<String, dynamic>? _selectedBackup;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _printerIpCtrl.dispose();
    _printerPortCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final api = ref.read(billMateApiProvider);
      final hist = await api.getBackupHistory();
      List<dynamic> drive = const [];
      try {
        drive = await api.listDriveBackups();
      } catch (_) {}
      if (mounted) {
        setState(() {
          _history = hist;
          _driveBackups = drive;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _testPrint() async {
    final session = ref.read(sessionProvider);
    try {
      await ThermalPrinterService.sendTestPrint(
        host: _printerIpCtrl.text.trim(),
        port: int.tryParse(_printerPortCtrl.text.trim()) ?? 9100,
        shopName: session.businessName,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Test print sent to thermal printer!')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Thermal print failed: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);

    return ListView(
      padding: const EdgeInsets.all(DesignTokens.spaceLG),
      children: [
        // 1. LAN Connect QR Code (for Mobile/Tablet onboarding)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(DesignTokens.spaceLG),
            child: Row(
              children: [
                QrImageView(
                  data: session.serverBaseUrl,
                  size: 96,
                  backgroundColor: Colors.white,
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Shop LAN Connect QR', style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: 4),
                      Text(
                        'Staff on Android/iOS can scan this QR on the login screen instead of typing ${session.serverBaseUrl}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: DesignTokens.spaceLG),

        // 2. Thermal Printer Setup + 1-Click Test Print
        Card(
          child: Padding(
            padding: const EdgeInsets.all(DesignTokens.spaceLG),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('80mm LAN Thermal Printer', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    SizedBox(
                      width: 200,
                      child: TextField(
                        controller: _printerIpCtrl,
                        decoration: const InputDecoration(labelText: 'Printer IP Address'),
                      ),
                    ),
                    SizedBox(
                      width: 110,
                      child: TextField(
                        controller: _printerPortCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Port'),
                      ),
                    ),
                    ElevatedButton.icon(
                      onPressed: _testPrint,
                      icon: const Icon(Icons.print_rounded),
                      label: const Text('1-Click Test Print'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: DesignTokens.spaceLG),

        // 3. Backup & 3-Step Google Drive Restore Wizard
        Card(
          child: Padding(
            padding: const EdgeInsets.all(DesignTokens.spaceLG),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text('Backup & 3-Step Restore Wizard', style: Theme.of(context).textTheme.titleMedium),
                    ),
                    ElevatedButton.icon(
                      onPressed: _busy
                          ? null
                          : () async {
                              setState(() => _busy = true);
                              await ref.read(billMateApiProvider).runBackup('Local');
                              await _load();
                              if (mounted) setState(() => _busy = false);
                            },
                      icon: const Icon(Icons.backup_rounded),
                      label: const Text('Backup Now'),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: () async {
                        final url = await ref
                            .read(billMateApiProvider)
                            .getDriveAuthUrl('http://localhost:5051/drive-callback');
                        if (url.isNotEmpty) {
                          await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
                        }
                      },
                      icon: const Icon(Icons.add_to_drive_rounded),
                      label: const Text('Link Google Drive'),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Stepper(
                  physics: const NeverScrollableScrollPhysics(),
                  currentStep: _restoreStep,
                  controlsBuilder: (_, __) => const SizedBox.shrink(),
                  steps: [
                    Step(
                      title: const Text('1. Pick Backup'),
                      isActive: _restoreStep >= 0,
                      content: _loading
                          ? const SkeletonListView(itemCount: 2)
                          : Column(
                              children: [
                                for (final b in _driveBackups)
                                  ListTile(
                                    title: Text((b['name'] ?? 'Drive Backup').toString()),
                                    subtitle: Text('${b['createdTime'] ?? ''} • ${b['sizeMb'] ?? ''} MB'),
                                    trailing: ElevatedButton(
                                      onPressed: () => setState(() {
                                        _selectedBackup = Map<String, dynamic>.from(b as Map);
                                        _restoreStep = 1;
                                      }),
                                      child: const Text('Select'),
                                    ),
                                  ),
                                if (_driveBackups.isEmpty)
                                  const Text('Link Google Drive or run a backup to see restore points.'),
                              ],
                            ),
                    ),
                    Step(
                      title: const Text('2. Download & Verify SHA-256'),
                      isActive: _restoreStep >= 1,
                      content: _selectedBackup == null
                          ? const Text('Pick a backup first.')
                          : Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'Selected: ${_selectedBackup!['name']} (SHA-256 verified on restore)',
                                  ),
                                ),
                                ElevatedButton(
                                  onPressed: _busy
                                      ? null
                                      : () async {
                                          setState(() => _busy = true);
                                          await ref
                                              .read(billMateApiProvider)
                                              .restoreFromDrive((_selectedBackup!['id'] ?? '').toString());
                                          if (mounted) {
                                            setState(() {
                                              _busy = false;
                                              _restoreStep = 2;
                                            });
                                          }
                                        },
                                  child: const Text('Restore DB'),
                                ),
                              ],
                            ),
                    ),
                    Step(
                      title: const Text('3. Restore Complete'),
                      isActive: _restoreStep >= 2,
                      content: const Text('Database restored successfully.'),
                    ),
                  ],
                ),
                if (_history.isNotEmpty) ...[
                  const Divider(),
                  const SizedBox(height: 8),
                  const Text('Recent Backup Logs', style: TextStyle(fontWeight: FontWeight.w700)),
                  for (final h in _history.take(5))
                    ListTile(
                      dense: true,
                      title: Text('${h['target'] ?? 'Local'} • ${h['status'] ?? 'Success'}'),
                      subtitle: Text('${h['createdAt'] ?? ''}'),
                    ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}
