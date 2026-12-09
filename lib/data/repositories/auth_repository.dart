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

/// What `POST /v1/auth/otp/request` returns: the code the user must SMS to
/// [smsDestination], and the secret needed to poll for the result.
class SmsOtpChallenge {
  const SmsOtpChallenge({
    required this.verificationId,
    required this.pollSecret,
    required this.otp,
    required this.smsDestination,
    required this.expiresIn,
    this.pollSeconds = 2,
  });
  final String verificationId;
  final String pollSecret;
  final String otp;
  final String smsDestination;

  /// Seconds the code stays valid (180).
  final int expiresIn;
  final int pollSeconds;

  factory SmsOtpChallenge.fromJson(Map<String, dynamic> json) {
    String requiredString(String key) {
      final value = json[key];
      if (value is! String || value.trim().isEmpty) {
        throw FormatException('Missing SMS verification field: $key');
      }
      return value;
    }

    final expiresIn = parseIntOrNull(json['expires_in']) ?? 180;
    if (expiresIn <= 0) {
      throw const FormatException('Invalid SMS verification expiry');
    }
    final pollSeconds = parseIntOrNull(json['poll_seconds']) ?? 2;
    if (pollSeconds <= 0) {
      throw const FormatException('Invalid SMS verification poll interval');
    }
    return SmsOtpChallenge(
      verificationId: requiredString('verification_id'),
      pollSecret: requiredString('poll_secret'),
      otp: requiredString('otp'),
      smsDestination: requiredString('sms_destination'),
      expiresIn: expiresIn,
      pollSeconds: pollSeconds,
    );
  }
}

enum SmsOtpState { pending, verified, failed, expired }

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

  /// SMS verification, step 1: the user texts the returned code to
  /// `smsDestination`. [purpose] is `login` or `register`. [role] is sent
  /// explicitly for registration and login. Omit it when signing in to an
  /// existing account whose role is unknown, so the server preserves its role.
  ///
  /// Returns null only when the server supplies a token pair for one of the
  /// two review accounts. Every other number must receive a challenge.
  Future<SmsOtpChallenge?> requestSmsOtp(
    String phone, {
    String purpose = 'login',
    String? role,
  }) async {
    final request = {'phone': phone, 'purpose': purpose};
    if (role != null) request['role'] = role;
    final body = asMap(
      await _api.post('/v1/auth/otp/request', json: request, auth: false),
    );
    if (body['verification_id'] is! String) {
      if (testAccountRole(phone) != null &&
          body['success'] != false &&
          body['authenticated'] != false &&
          body['access_token'] is String &&
          (body['access_token'] as String).trim().isNotEmpty &&
          body['refresh_token'] is String &&
          (body['refresh_token'] as String).trim().isNotEmpty) {
        await _api.saveSession(AuthTokens.fromJson(body), newAccount: true);
        return null;
      }
      _rejectSessionWithoutCode(body);
    }
    return SmsOtpChallenge.fromJson(body);
  }

  /// Polls for the SMS at the challenge's interval. Only `verified` stores
  /// tokens. Terminal server errors retain their message as an [ApiException].
  Future<SmsOtpState> pollSmsOtp(SmsOtpChallenge challenge) async {
    final dynamic body;
    try {
      body = await _api.post(
        '/v1/auth/otp/status',
        json: {
          'verification_id': challenge.verificationId,
          'poll_secret': challenge.pollSecret,
        },
        auth: false,
      );
    } on ApiException catch (e) {
      if (e.details['status'] == 'expired') return SmsOtpState.expired;
      rethrow;
    }
    final map = asMap(body);
    switch (map['status']) {
      case 'verified':
        if (map['success'] == false ||
            map['access_token'] is! String ||
            (map['access_token'] as String).trim().isEmpty ||
            map['refresh_token'] is! String ||
            (map['refresh_token'] as String).trim().isEmpty) {
          return SmsOtpState.failed;
        }
        await _api.saveSession(AuthTokens.fromJson(map), newAccount: true);
        return SmsOtpState.verified;
      case 'expired':
        return SmsOtpState.expired;
      case 'failed':
        if (map['message'] is String) {
          throw ApiException.fromBody(200, map);
        }
        return SmsOtpState.failed;
      default:
        return SmsOtpState.pending;
    }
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
