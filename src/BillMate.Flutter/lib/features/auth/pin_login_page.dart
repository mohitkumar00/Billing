import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/constants/design_tokens.dart';
import '../../core/localization/app_localizations.dart';
import '../../core/network/api_error.dart';
import '../../core/network/billmate_api.dart';
import '../../core/network/models.dart';
import '../../core/network/session_state.dart';
import '../../core/realtime/signalr_sync_service.dart';
import '../../shared/theme/app_theme.dart';
import '../../shared/widgets/app_animations.dart';
import 'auth_split_layout.dart';

class PinLoginPage extends ConsumerStatefulWidget {
  const PinLoginPage({super.key});

  @override
  ConsumerState<PinLoginPage> createState() => _PinLoginPageState();
}

class _PinLoginPageState extends ConsumerState<PinLoginPage> {
  final _pinCtrl = TextEditingController();
  List<ShopUserDto> _users = const [];
  ShopUserDto? _selectedUser;
  bool _obscurePin = true;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadUsers();
  }

  @override
  void dispose() {
    _pinCtrl.dispose();
    super.dispose();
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

  Future<void> _unlock() async {
    final pin = _pinCtrl.text.trim();
    if (_selectedUser == null || pin.length < 4) {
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
            pin: pin,
            deviceId: session.deviceId,
          );
      await ref.read(sessionProvider.notifier).applyAuth(auth);
      ref.read(signalRServiceProvider).connect();
      if (mounted) {
        final updated = ref.read(sessionProvider);
        context.go(updated.isCashierOnly ? '/pos' : '/dashboard');
      }
    } catch (e) {
      final isHindi = ref.read(localeProvider).languageCode == 'hi';
      setState(() {
        _error = ApiErrorMapper.message(e, isHindi: isHindi);
        _pinCtrl.clear();
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations(ref.watch(localeProvider));
    final session = ref.watch(sessionProvider);
    final bm = context.bm;

    return AuthSplitLayout(
      brandTitle: '${session.businessName}\nCounter Terminal',
      brandSubtitle:
          'Select your staff profile and enter your quick PIN to resume billing.',
      maxCardWidth: 440,
      card: Container(
        decoration: BoxDecoration(
          color: bm.surfaceCard,
          borderRadius: BorderRadius.circular(DesignTokens.radiusCard),
          border: Border.all(color: bm.borderSubtle),
          boxShadow: bm.cardShadow,
        ),
        padding: const EdgeInsets.all(DesignTokens.spaceXL),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              session.businessName,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 4),
            Text(
              l10n.tr('auth_pin_title'),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: DesignTokens.spaceLG),
            if (_users.isNotEmpty)
              Wrap(
                spacing: 10,
                runSpacing: 10,
                alignment: WrapAlignment.center,
                children: [
                  for (final u in _users)
                    _StaffAvatarCard(
                      user: u,
                      selected: _selectedUser?.id == u.id,
                      onTap: () => setState(() => _selectedUser = u),
                    ),
                ],
              ),
            const SizedBox(height: DesignTokens.spaceLG),
            TextField(
              controller: _pinCtrl,
              autofocus: true,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              maxLength: 6,
              obscureText: _obscurePin,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w700,
                letterSpacing: 8,
              ),
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
              onSubmitted: (_) => _unlock(),
              decoration: InputDecoration(
                labelText: 'Enter 4–6 Digit PIN',
                counterText: '',
                prefixIcon: const Icon(Icons.pin_outlined),
                suffixIcon: IconButton(
                  onPressed: () => setState(() => _obscurePin = !_obscurePin),
                  icon: Icon(
                    _obscurePin
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                ),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: DesignTokens.danger, fontSize: 13),
              ),
            ],
            const SizedBox(height: DesignTokens.spaceLG),
            SizedBox(
              height: 48,
              child: ElevatedButton.icon(
                onPressed: _loading ? null : _unlock,
                icon: _loading
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(Icons.lock_open_rounded, size: 18),
                label: Text(_loading ? 'Unlocking...' : 'Unlock Terminal'),
              ),
            ),
            const SizedBox(height: DesignTokens.spaceMD),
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
    );
  }
}

class _StaffAvatarCard extends StatelessWidget {
  final ShopUserDto user;
  final bool selected;
  final VoidCallback onTap;

  const _StaffAvatarCard({
    required this.user,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final bm = context.bm;
    final primary = Theme.of(context).colorScheme.primary;
    final initial = user.fullName.isNotEmpty ? user.fullName[0].toUpperCase() : '?';

    return TactilePressScale(
      onTap: onTap,
      pressedScale: 0.96,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? bm.primarySoft : bm.surfaceMuted,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? primary : bm.borderSubtle,
            width: selected ? 1.6 : 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircleAvatar(
              radius: 15,
              backgroundColor: selected ? primary : bm.surfaceCard,
              child: Text(
                initial,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: selected ? Colors.white : bm.textPrimary,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  user.fullName,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: selected ? primary : bm.textPrimary,
                  ),
                ),
                Text(
                  user.role,
                  style: TextStyle(fontSize: 11, color: bm.textMuted),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
