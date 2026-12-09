import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/services/device_registrar.dart';
import '../../../data/models/api/user_models.dart';
import '../../../data/repositories/auth_repository.dart';
import '../../../data/repositories/me_repository.dart';
import '../../services/application/master_service_reminder_scheduler.dart';

enum UserRole { client, master }

enum AuthStep { signedOut, otpSent, signedIn }

/// What [AuthProvider.restoreSession] found on app start.
enum SessionRestore { signedIn, none, offline }

/// The signed-in account and everything about getting in and out of it:
/// sign-up, SMS code, token restore at launch, sign-out.
///
/// [role] doubles as the shell being shown. For a signed-in account it is
/// always the account's own role — the API has no way for one account to act
/// as both.
class AuthProvider extends ChangeNotifier {
  AuthProvider({
    required this._api,
    required this._auth,
    required this._meRepository,
    required this._devices,
    this.serviceReminder,
  }) {
    _api.onSessionExpired = _handleSessionExpired;
  }

  final ApiClient _api;
  final AuthRepository _auth;
  final MeRepository _meRepository;
  final DeviceRegistrar _devices;
  final MasterServiceReminderScheduler? serviceReminder;

  UserRole _role = UserRole.client;
  AuthStep _step = AuthStep.signedOut;
  Me? _me;
  AccountMode? _accountMode;

  UserRole get role => _role;
  AuthStep get step => _step;
  bool get isMaster => _role == UserRole.master;
  bool get isSignedIn => _step == AuthStep.signedIn && _me != null;

  /// Roles/active-mode snapshot from `GET /v1/me`. Null until
  /// [loadAccountMode] has been called at least once this session — screens
  /// that offer a mode switch call it themselves (it is not fetched on every
  /// sign-in or refresh, to keep those calls to a single endpoint).
  AccountMode? get accountMode => _accountMode;

  /// Whether the account holds a second role it could switch into, per the
  /// last [loadAccountMode] call. False (not just unknown) until that call
  /// has completed.
  bool get canSwitchMode => _accountMode?.canSwitchMode ?? false;

  /// The account from `GET /me`; null until signed in.
  Me? get me => _me;

  /// Fired after the refresh token was rejected and the session is gone, so
  /// the app can send the user back to sign-in.
  VoidCallback? onSessionLost;

  /// The role chosen on the role screen. Ignored once signed in.
  void chooseRole(UserRole value) {
    if (isSignedIn) return;
    _role = value;
    notifyListeners();
  }

  /// Looks for saved tokens and validates them with `GET /me`.
  Future<SessionRestore> restoreSession() async {
    if (!await _api.restoreSession()) return SessionRestore.none;
    try {
      await refreshMe();
      return SessionRestore.signedIn;
    } on ApiException catch (e) {
      if (e.isNetwork) return SessionRestore.offline;
      return SessionRestore.none;
    }
  }

  /// Creates a pending account without signing in.
  Future<void> register(RegistrationData data) async {
    await _auth.register(data);
    _step = AuthStep.otpSent;
    notifyListeners();
  }

  /// The user texts the code in the challenge to the number it names.
  Future<SmsOtpChallenge?> requestSmsOtp(
    String phone, {
    String purpose = 'login',
    String? role,
  }) async {
    final challenge = await _auth.requestSmsOtp(
      phone,
      purpose: purpose,
      role: role,
    );
    if (challenge == null) {
      try {
        final me = await _meRepository.me();
        // Server /me is authoritative; the role chosen on the login screen
        // must never turn a review client into a master or vice versa.
        if (me.phone != phone ||
            me.role.name != AuthRepository.testAccountRole(phone)) {
          throw const FormatException(
            'Unexpected test-account identity or role',
          );
        }
        _setMe(me);
      } catch (_) {
        await _api.clearSession();
        _clear();
        rethrow;
      }
      return null;
    }
    _step = AuthStep.otpSent;
    notifyListeners();
    return challenge;
  }

  /// One poll of the SMS verification. On `verified` the account is loaded and the
  /// app switches to its role.
  Future<SmsOtpState> pollSmsOtp(SmsOtpChallenge challenge) async {
    final state = await _auth.pollSmsOtp(challenge);
    if (state == SmsOtpState.verified) await refreshMe();
    return state;
  }

  Future<Me> refreshMe() async {
    final me = await _meRepository.me();
    _setMe(me);
    return me;
  }

  /// Fetches `GET /v1/me`: which roles the account holds and whether it can
  /// switch mode. Called by the cabinet/profile screens that show the
  /// switch-mode entry, not on every sign-in — most sessions never open it.
  Future<AccountMode> loadAccountMode() async {
    final mode = await _meRepository.accountMode();
    _accountMode = mode;
    notifyListeners();
    return mode;
  }

  /// Flips between `client` and `master` on the same account and token
  /// (`POST /v1/me/switch-mode`), then reloads `GET /me` and `GET /v1/me` so
  /// [role] and [accountMode] reflect the new mode right away. Throws
  /// [ApiException] (403) if the account doesn't hold [mode] yet — call
  /// [activateMaster] first in that case.
  Future<void> switchMode(UserRole mode) async {
    await _meRepository.switchMode(mode.name);
    await refreshMe();
    await loadAccountMode();
  }

  /// Grants the master role to the signed-in account
  /// (`POST /v1/me/activate-master`) without changing the active mode or
  /// creating a second account. See [MeRepository.activateMaster] for the
  /// fields a first-time call needs.
  Future<void> activateMaster({
    String? address,
    String? description,
    String? bannerPath,
    String? instagramUrl,
    String? tiktokUrl,
    List<String> otherLinks = const [],
  }) async {
    await _meRepository.activateMaster(
      address: address,
      description: description,
      bannerPath: bannerPath,
      instagramUrl: instagramUrl,
      tiktokUrl: tiktokUrl,
      otherLinks: otherLinks,
    );
    await loadAccountMode();
  }

  /// Applies an updated account returned by a `PATCH /me`-style call.
  void applyMe(Me me) {
    _setMe(me);
  }

  void _setMe(Me me) {
    final firstTime = _me == null;
    _me = me;
    _role = me.isMaster ? UserRole.master : UserRole.client;
    _step = AuthStep.signedIn;
    if (firstTime) unawaited(_devices.onSignedIn(me.id));
    notifyListeners();
  }

  /// Revokes the session on the server (best effort) and clears it locally.
  Future<void> signOut() async {
    await _devices.onSigningOut();
    try {
      await _auth.logout();
    } on ApiException catch (error) {
      debugPrint('Logout request failed: $error');
    }
    _clear();
  }

  /// Step 1 of changing the phone number: SMS to the new number.
  Future<int> requestPhoneChange(String phone) =>
      _meRepository.requestPhoneChange(phone);

  /// Step 2: confirms the SMS code; the account now carries the new number.
  Future<void> confirmPhoneChange(String phone, String code) async {
    _setMe(await _meRepository.verifyPhoneChange(phone, code));
  }

  /// Saves the interface language/theme on the account so other devices pick
  /// them up. Best effort — the local choice already took effect.
  Future<void> savePreferences({String? locale, String? theme}) async {
    if (!isSignedIn) return;
    if ((locale == null || locale == _me!.locale) &&
        (theme == null || theme == _me!.theme)) {
      return;
    }
    try {
      _setMe(await _meRepository.updateMe(locale: locale, theme: theme));
    } on ApiException catch (error) {
      debugPrint('Saving preferences failed: $error');
    }
  }

  /// Saves notification switches: `reminders` / `earlier_slot` /
  /// `master_messages` for clients, `N-01`…`N-19` for masters. Throws
  /// `ApiException` so the caller can undo its switch.
  Future<void> updateNotificationPrefs(Map<String, bool> prefs) async {
    _setMe(await _meRepository.updateMe(notificationPrefs: prefs));
  }

  /// Deletes the account for good (`DELETE /me`).
  Future<void> deleteAccount() async {
    await _devices.onSigningOut();
    await _meRepository.deleteAccount();
    _clear();
  }

  void _handleSessionExpired() {
    _clear();
    onSessionLost?.call();
  }

  void _clear() {
    final reminder = serviceReminder;
    if (reminder != null) {
      unawaited(
        reminder
            .sync(masterId: null, hasServices: false, locale: 'tk')
            .catchError((Object error) {
              debugPrint('Could not cancel master service reminder: $error');
            }),
      );
    }
    _me = null;
    _accountMode = null;
    _step = AuthStep.signedOut;
    _role = UserRole.client;
    notifyListeners();
  }
}
