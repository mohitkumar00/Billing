import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/constants/design_tokens.dart';
import '../../core/localization/app_localizations.dart';
import '../../core/network/billmate_api.dart';
import '../../core/network/models.dart';
import '../../core/network/session_state.dart';
import '../../core/realtime/signalr_sync_service.dart';

class PinLoginPage extends ConsumerStatefulWidget {
  const PinLoginPage({super.key});

  @override
  ConsumerState<PinLoginPage> createState() => _PinLoginPageState();
}

class _PinLoginPageState extends ConsumerState<PinLoginPage> {
  List<ShopUserDto> _users = const [];
  ShopUserDto? _selectedUser;
  String _pin = '';
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadUsers();
  }

  Future<void> _loadUsers() async {
    try {
      final users = await ref.read(billMateApiProvider).getShopUsers();
      if (mounted) {
        setState(() {
          _users = users.where((u) => u.isActive).toList();
          if (_users.isNotEmpty) _selectedUser = _users.first;
        });
      }
    } catch (_) {
      // If offline or unauthenticated, user can still go to Shop Settings
    }
  }

  void _appendDigit(String d) {
    if (_pin.length >= 6) return;
    setState(() {
      _pin += d;
      _error = null;
    });
  }

  void _backspace() {
    if (_pin.isEmpty) return;
    setState(() => _pin = _pin.substring(0, _pin.length - 1));
  }

  Future<void> _unlock() async {
    if (_selectedUser == null || _pin.length < 4) {
      setState(() => _error = 'Select staff and enter 4–6 digit PIN');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final session = ref.read(sessionProvider);
      final auth = await ref.read(billMateApiProvider).pinLogin(
            userId: _selectedUser!.id,
            pin: _pin,
            deviceId: session.deviceId,
          );
      await ref.read(sessionProvider.notifier).applyAuth(auth);
      await ref.read(signalRServiceProvider).connect();
      if (mounted) context.go('/dashboard');
    } catch (_) {
      setState(() {
        _error = 'Incorrect PIN. Please try again.';
        _pin = '';
      });
    } finally {
      if (mounted) setState(() => _loading = false);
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
              constraints: const BoxConstraints(maxWidth: 420),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(DesignTokens.spaceXL),
                  child: Column(
                    children: [
                      Text(
                        session.businessName,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        l10n.tr('auth_pin_title'),
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: DesignTokens.spaceLG),
                      if (_users.isNotEmpty)
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          alignment: WrapAlignment.center,
                          children: [
                            for (final u in _users)
                              ChoiceChip(
                                selected: _selectedUser?.id == u.id,
                                label: Text('${u.fullName} • ${u.role}'),
                                avatar: CircleAvatar(
                                  radius: 12,
                                  child: Text(
                                    u.fullName.isNotEmpty ? u.fullName[0].toUpperCase() : '?',
                                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                                  ),
                                ),
                                onSelected: (_) => setState(() => _selectedUser = u),
                              ),
                          ],
                        ),
                      const SizedBox(height: DesignTokens.spaceLG),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: List.generate(
                          6,
                          (i) => Container(
                            margin: const EdgeInsets.symmetric(horizontal: 6),
                            width: 16,
                            height: 16,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: i < _pin.length
                                  ? Theme.of(context).colorScheme.primary
                                  : DesignTokens.surfaceMuted,
                              border: Border.all(color: DesignTokens.borderSubtle),
                            ),
                          ),
                        ),
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 12),
                        Text(_error!, style: const TextStyle(color: DesignTokens.danger, fontSize: 13)),
                      ],
                      const SizedBox(height: DesignTokens.spaceLG),
                      SizedBox(
                        width: 240,
                        child: GridView.count(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          crossAxisCount: 3,
                          mainAxisSpacing: 12,
                          crossAxisSpacing: 12,
                          childAspectRatio: 1.15,
                          children: [
                            for (final d in ['1', '2', '3', '4', '5', '6', '7', '8', '9'])
                              _PinKey(label: d, onTap: () => _appendDigit(d)),
                            _PinKey(
                              icon: Icons.backspace_outlined,
                              onTap: _backspace,
                            ),
                            _PinKey(label: '0', onTap: () => _appendDigit('0')),
                            _PinKey(
                              icon: Icons.check_rounded,
                              backgroundColor: DesignTokens.success,
                              foregroundColor: Colors.white,
                              onTap: _loading ? () {} : _unlock,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: DesignTokens.spaceLG),
                      TextButton.icon(
                        onPressed: () async {
                          await ref.read(sessionProvider.notifier).signOut();
                          if (context.mounted) context.go('/login');
                        },
                        icon: const Icon(Icons.settings_outlined, size: 18),
                        label: Text(l10n.tr('auth_shop_settings')),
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

class _PinKey extends StatelessWidget {
  final String? label;
  final IconData? icon;
  final VoidCallback onTap;
  final Color? backgroundColor;
  final Color? foregroundColor;

  const _PinKey({
    this.label,
    this.icon,
    required this.onTap,
    this.backgroundColor,
    this.foregroundColor,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: backgroundColor ?? DesignTokens.surfaceCard,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minWidth: 56, minHeight: 56),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: backgroundColor ?? DesignTokens.borderSubtle,
            ),
          ),
          alignment: Alignment.center,
          child: icon != null
              ? Icon(icon, color: foregroundColor ?? DesignTokens.textPrimary)
              : Text(
                  label ?? '',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: foregroundColor ?? DesignTokens.textPrimary,
                  ),
                ),
        ),
      ),
    );
  }
}
