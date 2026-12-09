import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import '../../core/constants/design_tokens.dart';
import '../../core/localization/app_localizations.dart';
import '../../core/network/billmate_api.dart';
import '../../core/network/session_state.dart';
import '../../core/offline/offline_sync_coordinator.dart';
import '../../core/realtime/signalr_sync_service.dart';

class ShopLoginPage extends ConsumerStatefulWidget {
  const ShopLoginPage({super.key});

  @override
  ConsumerState<ShopLoginPage> createState() => _ShopLoginPageState();
}

class _ShopLoginPageState extends ConsumerState<ShopLoginPage> {
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _shopCodeCtrl = TextEditingController();
  final _serverUrlCtrl = TextEditingController();

  bool _obscurePassword = true;
  bool _showAdvanced = false;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final session = ref.read(sessionProvider);
    _serverUrlCtrl.text = session.serverBaseUrl;
    _shopCodeCtrl.text = session.shopCode;
  }

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _shopCodeCtrl.dispose();
    _serverUrlCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final email = _emailCtrl.text.trim();
    final password = _passwordCtrl.text;
    if (email.isEmpty || password.isEmpty) {
      setState(() => _error = 'Please enter your phone/email and password.');
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      await ref.read(sessionProvider.notifier).setServerConfig(
            serverBaseUrl: _serverUrlCtrl.text.trim(),
            shopCode: _shopCodeCtrl.text.trim(),
          );
      final session = ref.read(sessionProvider);
      final api = ref.read(billMateApiProvider);
      final auth = await api.login(
        email: email,
        password: password,
        shopCode: _shopCodeCtrl.text.trim(),
        deviceId: session.deviceId,
      );
      await ref.read(sessionProvider.notifier).applyAuth(auth);
      await ref.read(offlineStoreProvider).ensureTenantScope(auth.businessId);
      await ref.read(syncStatusProvider.notifier).flushPending();
      await ref.read(signalRServiceProvider).connect();
      if (mounted) context.go('/dashboard');
    } catch (e) {
      setState(() => _error = 'Sign in failed. Check your credentials or server connection.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _scanLanQr() async {
    if (kIsWeb || defaultTargetPlatform == TargetPlatform.windows) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Camera QR scan is available on Android & iOS. Enter LAN URL below.')),
      );
      return;
    }
    final scanned = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SizedBox(
        height: 360,
        child: Column(
          children: [
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text('Scan Shop LAN QR from Windows PC', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
            Expanded(
              child: MobileScanner(
                onDetect: (capture) {
                  final val = capture.barcodes.firstOrNull?.rawValue;
                  if (val != null && val.startsWith('http')) {
                    Navigator.of(ctx).pop(val);
                  }
                },
              ),
            ),
          ],
        ),
      ),
    );
    if (scanned != null && mounted) {
      setState(() {
        _serverUrlCtrl.text = scanned;
        _showAdvanced = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations(ref.watch(localeProvider));
    final session = ref.watch(sessionProvider);

    return Scaffold(
      backgroundColor: DesignTokens.surfaceBase,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(DesignTokens.spaceLG),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(DesignTokens.spaceXL),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              color: DesignTokens.brandPrimarySoft,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(
                              Icons.storefront_rounded,
                              color: Theme.of(context).colorScheme.primary,
                              size: 26,
                            ),
                          ),
                          OutlinedButton.icon(
                            onPressed: () => ref.read(localeProvider.notifier).toggle(),
                            icon: const Icon(Icons.translate_rounded, size: 16),
                            label: Text(l10n.isHindi ? 'हिं | EN' : 'EN | हिं'),
                          ),
                        ],
                      ),
                      const SizedBox(height: DesignTokens.spaceLG),
                      Text(
                        l10n.tr('auth_shop_title'),
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        l10n.tr('auth_shop_subtitle'),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      if (session.subscriptionLocked) ...[
                        const SizedBox(height: DesignTokens.spaceMD),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: DesignTokens.dangerBg,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Text(
                            'Your shop subscription is suspended or expired. Please renew or contact support.',
                            style: TextStyle(color: DesignTokens.danger, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                      const SizedBox(height: DesignTokens.spaceXL),
                      TextField(
                        controller: _emailCtrl,
                        keyboardType: TextInputType.emailAddress,
                        textInputAction: TextInputAction.next,
                        decoration: InputDecoration(
                          labelText: l10n.tr('auth_email_or_phone'),
                          prefixIcon: const Icon(Icons.person_outline_rounded),
                        ),
                      ),
                      const SizedBox(height: DesignTokens.spaceMD),
                      TextField(
                        controller: _passwordCtrl,
                        obscureText: _obscurePassword,
                        onSubmitted: (_) => _submit(),
                        decoration: InputDecoration(
                          labelText: l10n.tr('auth_password'),
                          prefixIcon: const Icon(Icons.lock_outline_rounded),
                          suffixIcon: IconButton(
                            onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                            icon: Icon(
                              _obscurePassword
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: DesignTokens.spaceMD),
                      InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => setState(() => _showAdvanced = !_showAdvanced),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Row(
                            children: [
                              const Icon(Icons.settings_outlined, size: 18, color: DesignTokens.textSecondary),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  l10n.tr('auth_advanced_server'),
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: DesignTokens.textSecondary,
                                  ),
                                ),
                              ),
                              Icon(
                                _showAdvanced
                                    ? Icons.keyboard_arrow_up_rounded
                                    : Icons.keyboard_arrow_down_rounded,
                                color: DesignTokens.textSecondary,
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (_showAdvanced) ...[
                        const SizedBox(height: DesignTokens.spaceSM),
                        TextField(
                          controller: _shopCodeCtrl,
                          decoration: InputDecoration(
                            labelText: l10n.tr('auth_shop_code'),
                            prefixIcon: const Icon(Icons.qr_code_rounded),
                          ),
                        ),
                        const SizedBox(height: DesignTokens.spaceMD),
                        TextField(
                          controller: _serverUrlCtrl,
                          decoration: InputDecoration(
                            labelText: l10n.tr('auth_server_url'),
                            prefixIcon: const Icon(Icons.dns_outlined),
                            suffixIcon: IconButton(
                              tooltip: l10n.tr('auth_scan_lan_qr'),
                              icon: const Icon(Icons.qr_code_scanner_rounded),
                              onPressed: _scanLanQr,
                            ),
                          ),
                        ),
                      ],
                      if (_error != null) ...[
                        const SizedBox(height: DesignTokens.spaceMD),
                        Text(
                          _error!,
                          style: const TextStyle(color: DesignTokens.danger, fontSize: 13),
                        ),
                      ],
                      const SizedBox(height: DesignTokens.spaceLG),
                      SizedBox(
                        height: 52,
                        child: ElevatedButton(
                          onPressed: _loading ? null : _submit,
                          child: _loading
                              ? const SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
                                )
                              : Text(l10n.tr('auth_sign_in')),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
