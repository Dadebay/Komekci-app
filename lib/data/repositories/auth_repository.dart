import '../../core/network/api_client.dart';
import '../../core/network/api_exception.dart';
import '../../core/network/token_store.dart';
import '../models/api/json_helpers.dart';

class NicknameCheck {
  const NicknameCheck({required this.available, this.suggestions = const []});
  final bool available;
  final List<String> suggestions;
}

/// Fields of `POST /auth/register`. Masters additionally need [address],
/// [description] and [bannerPath].
class RegistrationData {
  const RegistrationData({
    required this.role,
    required this.name,
    required this.nickname,
    required this.phone,
    this.locale,
    this.photoPath,
    this.address,
    this.description,
    this.bannerPath,
    this.instagramUrl,
    this.tiktokUrl,
    this.otherLinks = const [],
  });

  /// `client` or `master`.
  final String role;
  final String name;
  final String nickname;

  /// `+993XXXXXXXX`.
  final String phone;
  final String? locale;
  final String? photoPath;
  final String? address;
  final String? description;
  final String? bannerPath;
  final String? instagramUrl;
  final String? tiktokUrl;
  final List<String> otherLinks;
}

/// A code the server has texted to [phone]. The user types it (or Android
/// reads it from the SMS) and the app confirms it with `POST /auth/otp/verify`.
class SmsOtpChallenge {
  const SmsOtpChallenge({
    required this.phone,
    required this.role,
    this.retryAfter = 60,
  });

  /// `+993XXXXXXXX`.
  final String phone;

  /// `client` or `master`; becomes the active mode on verify.
  final String role;

  /// Seconds before another code may be requested.
  final int retryAfter;
}

/// `/auth/*` — sign-up, SMS code sign-in and token handling.
class AuthRepository {
  AuthRepository(this._api);
  final ApiClient _api;

  /// Server-approved review accounts. No other number may establish a
  /// session from an OTP request; a challenge still requires verification.
  static String? testAccountRole(String phone) => switch (phone) {
    '+99362990344' => 'master',
    '+99371821848' => 'client',
    _ => null,
  };

  Future<NicknameCheck> nicknameAvailable(String nickname) async {
    final body = asMap(
      await _api.get(
        '/auth/nickname/available',
        query: {'nickname': nickname},
        auth: false,
      ),
    );
    return NicknameCheck(
      available: body['available'] as bool? ?? false,
      suggestions: [
        for (final s in (body['suggestions'] as List? ?? const [])) '$s',
      ],
    );
  }

  /// Creates a pending account without sending an SMS or issuing tokens.
  /// The caller starts outgoing SMS verification immediately afterward.
  Future<int> register(RegistrationData data) async {
    String? clean(String? v) => v == null || v.trim().isEmpty ? null : v.trim();
    final locale = clean(data.locale);
    final address = clean(data.address);
    final description = clean(data.description);
    final instagram = clean(data.instagramUrl);
    final tiktok = clean(data.tiktokUrl);
    final response = await _api.request(
      'POST',
      '/auth/register',
      auth: false,
      multipart: MultipartBody(
        fields: [
          MapEntry('role', data.role),
          MapEntry('name', data.name.trim()),
          MapEntry('nickname', data.nickname),
          MapEntry('phone', data.phone),
          if (locale != null) MapEntry('locale', locale),
          if (address != null) MapEntry('address', address),
          if (description != null) MapEntry('description', description),
          if (instagram != null) MapEntry('instagram_url', instagram),
          if (tiktok != null) MapEntry('tiktok_url', tiktok),
          for (final link in data.otherLinks)
            if (link.trim().isNotEmpty) MapEntry('other_links[]', link.trim()),
        ],
        files: [
          if (data.photoPath != null) UploadFile('photo', data.photoPath!),
          if (data.bannerPath != null) UploadFile('banner', data.bannerPath!),
        ],
      ),
    );
    return parseIntOrNull(asMap(response)['retry_after']) ?? 60;
  }

  /// A code request must answer with a code to confirm, never with a session.
  void _rejectSessionWithoutCode(Map<String, dynamic> body) {
    if (body['access_token'] is String || body['refresh_token'] is String) {
      throw const FormatException(
        'The code request answered with session tokens. The server must send '
        'a code to confirm instead of signing the account in.',
      );
    }
  }

  /// SMS verification, step 1: the server texts a six-digit code to [phone].
  /// [purpose] is `login` or `register`. [role] defaults to `client`: a
  /// master registered in the app also holds the client role.
  ///
  /// Returns null only when the server supplies a token pair for one of the
  /// two review accounts. Every other number must confirm a code.
  Future<SmsOtpChallenge?> requestSmsOtp(
    String phone, {
    String purpose = 'login',
    String? role,
  }) async {
    final effectiveRole = role ?? 'client';
    final dynamic response;
    try {
      response = await _api.post(
        '/v1/auth/otp/request',
        json: {'phone': phone, 'purpose': purpose, 'role': effectiveRole},
        auth: false,
      );
    } on ApiException catch (e) {
      // Registration already texted a code; the immediate request lands in
      // the resend pause. That code is still the one to enter.
      if (purpose == 'register' &&
          e.code == ApiErrors.rateLimited &&
          e.retryAfterSeconds != null) {
        return SmsOtpChallenge(
          phone: phone,
          role: effectiveRole,
          retryAfter: e.retryAfterSeconds!,
        );
      }
      rethrow;
    }
    final body = asMap(response);
    // A sent code wins over any tokens in the same answer.
    if (body['status'] != 'otp_sent' || body['success'] == false) {
      if (testAccountRole(phone) != null &&
          body['success'] != false &&
          body['access_token'] is String &&
          (body['access_token'] as String).trim().isNotEmpty &&
          body['refresh_token'] is String &&
          (body['refresh_token'] as String).trim().isNotEmpty) {
        await _api.saveSession(AuthTokens.fromJson(body), newAccount: true);
        return null;
      }
      _rejectSessionWithoutCode(body);
      throw const FormatException('The server did not confirm the SMS code');
    }
    return SmsOtpChallenge(
      phone: phone,
      role: effectiveRole,
      retryAfter: parseIntOrNull(body['retry_after']) ?? 60,
    );
  }

  /// SMS verification, step 2: only the server checks [code]. Stores the
  /// session; `OTP_INVALID` / `OTP_EXPIRED` come back as [ApiException].
  Future<void> verifySmsOtp(SmsOtpChallenge challenge, String code) async {
    final body = asMap(
      await _api.post(
        '/auth/otp/verify',
        json: {'phone': challenge.phone, 'role': challenge.role, 'code': code},
        auth: false,
      ),
    );
    if (body['access_token'] is! String || body['refresh_token'] is! String) {
      throw const FormatException('Verify answered without a session');
    }
    await _api.saveSession(AuthTokens.fromJson(body), newAccount: true);
  }

  /// Revokes the refresh token and forgets the session locally, even if the
  /// server can't be reached.
  Future<void> logout() async {
    final refresh = _api.refreshToken;
    try {
      await _api.post(
        '/auth/logout',
        json: refresh == null ? null : {'refresh_token': refresh},
      );
    } finally {
      await _api.clearSession();
    }
  }
}
