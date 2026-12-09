import '../../core/network/api_client.dart';
import '../models/api/client_models.dart';
import '../models/api/json_helpers.dart';
import '../models/api/user_models.dart';

/// `/me`, `/me/phone`, `/me/notifications`, `/me/devices`.
class MeRepository {
  MeRepository(this._api);
  final ApiClient _api;

  Future<Me> me() async =>
      Me.fromJson(asMap(unwrapData(await _api.get('/me'))));

  /// `GET /v1/me` — roles held by the account, the active mode and whether
  /// there is a second role to switch into.
  Future<AccountMode> accountMode() async =>
      AccountMode.fromJson(asMap(unwrapData(await _api.get('/v1/me'))));

  /// `POST /v1/me/switch-mode` — flips the active mode between `client` and
  /// `master` on the same account and token. Throws [ApiException] (403) if
  /// the account doesn't hold [mode] yet; call [activateMaster] first.
  /// The caller still needs a fresh `GET /me` (and usually `accountMode()`)
  /// afterward to pick up the new role-specific fields.
  Future<AccountMode> switchMode(String mode) async => AccountMode.fromJson(
    asMap(
      unwrapData(await _api.post('/v1/me/switch-mode', json: {'mode': mode})),
    ),
  );

  /// `POST /v1/me/activate-master` — grants the master role to a
  /// client-only account without creating a second account or changing the
  /// active mode. [address], [description] and [bannerPath] are required
  /// only the first time (no master profile yet); a repeat call keeps what
  /// was already saved.
  Future<AccountMode> activateMaster({
    String? address,
    String? description,
    String? bannerPath,
    String? instagramUrl,
    String? tiktokUrl,
    List<String> otherLinks = const [],
  }) async {
    final body = await _api.request(
      'POST',
      '/v1/me/activate-master',
      multipart: MultipartBody(
        fields: [
          if (address != null) MapEntry('address', address),
          if (description != null) MapEntry('description', description),
          if (instagramUrl != null) MapEntry('instagram_url', instagramUrl),
          if (tiktokUrl != null) MapEntry('tiktok_url', tiktokUrl),
          for (final link in otherLinks)
            if (link.trim().isNotEmpty) MapEntry('other_links[]', link.trim()),
        ],
        files: [if (bannerPath != null) UploadFile('banner', bannerPath)],
      ),
    );
    return AccountMode.fromJson(asMap(unwrapData(body)));
  }

  /// Any subset of fields. A [photoPath] switches the call to multipart.
  Future<Me> updateMe({
    String? name,
    String? nickname,
    String? locale,
    String? theme,
    Map<String, bool>? notificationPrefs,
    String? photoPath,
  }) async {
    final Object? body;
    if (photoPath != null) {
      body = await _api.request(
        'PATCH',
        '/me',
        multipart: MultipartBody(
          fields: [
            if (name != null) MapEntry('name', name),
            if (nickname != null) MapEntry('nickname', nickname),
            if (locale != null) MapEntry('locale', locale),
            if (theme != null) MapEntry('theme', theme),
            if (notificationPrefs != null)
              for (final e in notificationPrefs.entries)
                MapEntry('notification_prefs[${e.key}]', e.value ? '1' : '0'),
          ],
          files: [UploadFile('photo', photoPath)],
        ),
      );
    } else {
      body = await _api.patch(
        '/me',
        json: {
          'name': ?name,
          'nickname': ?nickname,
          'locale': ?locale,
          'theme': ?theme,
          'notification_prefs': ?notificationPrefs,
        },
      );
    }
    return Me.fromJson(asMap(unwrapData(body)));
  }

  /// Step 1 of changing the phone number: sends an SMS to the new number.
  Future<int> requestPhoneChange(String phone) async {
    final response = await _api.post('/me/phone', json: {'phone': phone});
    return parseIntOrNull(asMap(response)['retry_after']) ?? 60;
  }

  /// Step 2: confirms the code; returns the updated account.
  Future<Me> verifyPhoneChange(String phone, String code) async {
    final body = await _api.post(
      '/me/phone/verify',
      json: {'phone': phone, 'code': code},
    );
    return Me.fromJson(asMap(unwrapData(body)));
  }

  Future<void> deleteAccount() async {
    await _api.delete('/me', json: {'confirm': true});
    await _api.clearSession();
  }

  Future<ApiPage<ApiNotification>> notifications({String? cursor}) async =>
      ApiPage.fromJson(
        await _api.get('/me/notifications', query: {'cursor': cursor}),
        ApiNotification.fromJson,
      );

  Future<void> markNotificationRead(int id) async {
    await _api.post('/me/notifications/$id/read');
  }

  /// Sends a personal inbox message and push to accepted, connected accounts.
  Future<Map<String, dynamic>> sendClientNotification({
    required String title,
    required String body,
    required List<int> accountIds,
  }) async => asMap(
    await _api.post(
      '/me/notifications/send',
      json: {'title': title, 'body': body, 'account_ids': accountIds},
    ),
  );

  /// [platform] is `android` or `ios`.
  Future<void> registerDevice(String token, String platform) async {
    await _api.post(
      '/me/devices',
      json: {'token': token, 'platform': platform},
    );
  }

  Future<void> unregisterDevice(String token) async {
    await _api.delete('/me/devices', json: {'token': token});
  }
}
