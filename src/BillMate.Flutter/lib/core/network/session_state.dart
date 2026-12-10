import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:uuid/uuid.dart';
import '../config/white_label_config.dart';
import 'models.dart';

class SessionState {
  final String serverBaseUrl;
  final String shopCode;
  final String deviceId;
  final String? accessToken;
  final String? refreshToken;
  final String? userId;
  final String? fullName;
  final String? role;
  final String? businessId;
  final String businessName;
  final String? upiVpa;
  final String stateCode;
  final bool isCompositionScheme;
  final bool subscriptionLocked;
  final bool pinUnlocked;
  final bool initialized;

  const SessionState({
    this.serverBaseUrl = 'http://localhost:5051',
    this.shopCode = '',
    this.deviceId = '',
    this.accessToken,
    this.refreshToken,
    this.userId,
    this.fullName,
    this.role,
    this.businessId,
    this.businessName = 'Demo Retail Store',
    this.upiVpa,
    this.stateCode = '27',
    this.isCompositionScheme = false,
    this.subscriptionLocked = false,
    this.pinUnlocked = false,
    this.initialized = false,
  });

  bool get isAuthenticated => accessToken != null && accessToken!.isNotEmpty;

  bool get isCashierOnly {
    final r = (role ?? '').trim().toLowerCase();
    return r == 'cashier' || r == 'staff';
  }

  bool get isManagerOrOwner => !isCashierOnly;

  SessionState copyWith({
    String? serverBaseUrl,
    String? shopCode,
    String? deviceId,
    String? accessToken,
    String? refreshToken,
    String? userId,
    String? fullName,
    String? role,
    String? businessId,
    String? businessName,
    String? upiVpa,
    String? stateCode,
    bool? isCompositionScheme,
    bool? subscriptionLocked,
    bool? pinUnlocked,
    bool? initialized,
    bool clearAuth = false,
  }) {
    return SessionState(
      serverBaseUrl: serverBaseUrl ?? this.serverBaseUrl,
      shopCode: shopCode ?? this.shopCode,
      deviceId: deviceId ?? this.deviceId,
      accessToken: clearAuth ? null : (accessToken ?? this.accessToken),
      refreshToken: clearAuth ? null : (refreshToken ?? this.refreshToken),
      userId: clearAuth ? null : (userId ?? this.userId),
      fullName: clearAuth ? null : (fullName ?? this.fullName),
      role: clearAuth ? null : (role ?? this.role),
      businessId: clearAuth ? null : (businessId ?? this.businessId),
      businessName: businessName ?? this.businessName,
      upiVpa: upiVpa ?? this.upiVpa,
      stateCode: stateCode ?? this.stateCode,
      isCompositionScheme: isCompositionScheme ?? this.isCompositionScheme,
      subscriptionLocked: subscriptionLocked ?? this.subscriptionLocked,
      pinUnlocked: clearAuth ? false : (pinUnlocked ?? this.pinUnlocked),
      initialized: initialized ?? this.initialized,
    );
  }
}

class SessionNotifier extends Notifier<SessionState> {
  static const _storage = FlutterSecureStorage();
  static const _kAccess = 'bm_access_token';
  static const _kRefresh = 'bm_refresh_token';
  static const _kServer = 'bm_server_url';
  static const _kShopCode = 'bm_shop_code';
  static const _kDeviceId = 'bm_device_id';
  static const _kBusinessId = 'bm_business_id';
  static const _kBusinessName = 'bm_business_name';
  static const _kUserName = 'bm_user_name';
  static const _kRole = 'bm_user_role';
  static const _kUpiVpa = 'bm_upi_vpa';

  @override
  SessionState build() => const SessionState();

  Future<void> initialize(WhiteLabelConfig config) async {
    var deviceId = await _storage.read(key: _kDeviceId);
    if (deviceId == null || deviceId.isEmpty) {
      deviceId = const Uuid().v4();
      await _storage.write(key: _kDeviceId, value: deviceId);
    }
    final savedUrl = await _storage.read(key: _kServer);
    final savedShop = await _storage.read(key: _kShopCode);
    final access = await _storage.read(key: _kAccess);
    final refresh = await _storage.read(key: _kRefresh);
    final bizId = await _storage.read(key: _kBusinessId);
    final bizName = await _storage.read(key: _kBusinessName);
    final userName = await _storage.read(key: _kUserName);
    final role = await _storage.read(key: _kRole);
    final upi = await _storage.read(key: _kUpiVpa);

    state = state.copyWith(
      serverBaseUrl: (savedUrl != null && savedUrl.isNotEmpty)
          ? savedUrl
          : config.serverBaseUrl,
      shopCode: savedShop ?? '',
      deviceId: deviceId,
      accessToken: access,
      refreshToken: refresh,
      businessId: bizId,
      businessName: (bizName != null && bizName.isNotEmpty)
          ? bizName
          : config.businessName,
      fullName: userName,
      role: role,
      upiVpa: upi,
      stateCode: config.stateCode,
      pinUnlocked: access != null && access.isNotEmpty,
      initialized: true,
    );
  }

  Future<void> setServerConfig({
    required String serverBaseUrl,
    String? shopCode,
  }) async {
    final normalized = serverBaseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    await _storage.write(key: _kServer, value: normalized);
    if (shopCode != null) {
      await _storage.write(key: _kShopCode, value: shopCode.trim());
    }
    state = state.copyWith(
      serverBaseUrl: normalized,
      shopCode: shopCode?.trim() ?? state.shopCode,
    );
  }

  Future<void> applyAuth(AuthResponseDto auth) async {
    await _storage.write(key: _kAccess, value: auth.accessToken);
    await _storage.write(key: _kRefresh, value: auth.refreshToken);
    await _storage.write(key: _kBusinessId, value: auth.businessId);
    await _storage.write(key: _kBusinessName, value: auth.businessName);
    await _storage.write(key: _kShopCode, value: auth.shopCode);
    await _storage.write(key: _kUserName, value: auth.fullName);
    await _storage.write(key: _kRole, value: auth.role);
    if (auth.upiVpa != null) {
      await _storage.write(key: _kUpiVpa, value: auth.upiVpa);
    }

    state = state.copyWith(
      accessToken: auth.accessToken,
      refreshToken: auth.refreshToken,
      userId: auth.userId,
      fullName: auth.fullName,
      role: auth.role,
      businessId: auth.businessId,
      shopCode: auth.shopCode,
      businessName: auth.businessName,
      upiVpa: auth.upiVpa ?? state.upiVpa,
      stateCode: auth.stateCode ?? state.stateCode,
      isCompositionScheme: auth.isCompositionScheme,
      subscriptionLocked: false,
      pinUnlocked: true,
    );
  }

  void lockPin() {
    state = state.copyWith(pinUnlocked: false);
  }

  void markSubscriptionLocked() {
    state = state.copyWith(subscriptionLocked: true);
  }

  Future<void> signOut() async {
    await _storage.delete(key: _kAccess);
    await _storage.delete(key: _kRefresh);
    state = state.copyWith(clearAuth: true, subscriptionLocked: false);
  }
}

final sessionProvider =
    NotifierProvider<SessionNotifier, SessionState>(SessionNotifier.new);
