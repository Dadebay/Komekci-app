import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:komekci/core/network/api_client.dart';
import 'package:komekci/core/network/api_exception.dart';
import 'package:komekci/core/network/token_store.dart';
import 'package:komekci/core/services/device_registrar.dart';
import 'package:komekci/data/repositories/auth_repository.dart';
import 'package:komekci/data/repositories/me_repository.dart';
import 'package:komekci/data/models/api/master_models.dart';
import 'package:komekci/data/models/customer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('client row ID remains separate from push account ID', () {
    final connected = Customer.fromSummary(
      ClientSummary.fromJson({'id': 'c12', 'account_id': 15, 'name': 'Client'}),
    );
    final offline = Customer.fromSummary(
      ClientSummary.fromJson({
        'id': 'o4',
        'offline': true,
        'name': 'Offline client',
      }),
    );
    expect(connected.id, 'c12');
    expect(connected.accountId, 15);
    expect(offline.accountId, isNull);
  });

  test(
    'master notification sends account IDs and preserves rejected IDs',
    () async {
      final requests = <http.Request>[];
      final api = ApiClient(
        baseUrl: 'https://example.test/api',
        tokenStore: MemoryTokenStore(),
        client: MockClient((request) async {
          requests.add(request);
          return http.Response(
            jsonEncode({
              'error': 'FORBIDDEN',
              'details': {
                'rejected': [42],
              },
            }),
            403,
          );
        }),
      );
      await api.saveSession(
        const AuthTokens(access: 'access', refresh: 'refresh'),
      );

      await expectLater(
        MeRepository(api).sendClientNotification(
          title: 'Hello',
          body: 'Appointment tomorrow',
          accountIds: [15, 42],
        ),
        throwsA(
          isA<ApiException>().having(
            (e) => e.details['rejected'],
            'rejected IDs',
            [42],
          ),
        ),
      );
      expect(requests, hasLength(1));
      expect(requests.single.method, 'POST');
      expect(requests.single.url.path, '/api/me/notifications/send');
      expect(requests.single.headers['Authorization'], 'Bearer access');
      expect(jsonDecode(requests.single.body), {
        'title': 'Hello',
        'body': 'Appointment tomorrow',
        'account_ids': [15, 42],
      });
    },
  );

  test(
    'one SMS request returns the challenge and server poll interval',
    () async {
      var calls = 0;
      final api = ApiClient(
        baseUrl: 'https://example.test/api',
        client: MockClient((request) async {
          calls++;
          expect(request.url.path, '/api/v1/auth/otp/request');
          expect(request.headers.containsKey('Authorization'), false);
          expect(jsonDecode(request.body), {
            'phone': '+99361234567',
            'purpose': 'login',
            'role': 'master',
          });
          return http.Response(
            '{"verification_id":"v1","poll_secret":"s1","otp":"123456",'
            '"sms_destination":"+99312000000","expires_in":180,"poll_seconds":5}',
            200,
          );
        }),
      );

      final challenge = await AuthRepository(
        api,
      ).requestSmsOtp('+99361234567', role: 'master');
      expect(challenge?.pollSeconds, 5);
      expect(calls, 1);
    },
  );

  test(
    'registration cannot establish a session from unexpected tokens',
    () async {
      final tokens = MemoryTokenStore();
      final api = ApiClient(
        baseUrl: 'https://example.test/api',
        tokenStore: tokens,
        client: MockClient((request) async {
          expect(request.url.path, '/api/auth/register');
          return http.Response(
            '{"access_token":"a","refresh_token":"r","expires_in":3600}',
            201,
          );
        }),
      );

      await AuthRepository(api).register(
        const RegistrationData(
          role: 'client',
          name: 'Client',
          nickname: 'client',
          phone: '+99361234567',
        ),
      );
      expect(await tokens.read(), isNull);
    },
  );

  test(
    'the SMS code request refuses a session instead of a challenge',
    () async {
      final tokens = MemoryTokenStore();
      final api = ApiClient(
        baseUrl: 'https://example.test/api',
        tokenStore: tokens,
        client: MockClient((request) async {
          expect(request.url.path, '/api/v1/auth/otp/request');
          return http.Response(
            '{"authenticated":true,"access_token":"a","refresh_token":"r"}',
            200,
          );
        }),
      );

      await expectLater(
        AuthRepository(api).requestSmsOtp('+99361234567'),
        throwsA(isA<FormatException>()),
      );
      expect(await tokens.read(), isNull);
    },
  );

  test('an SMS challenge wins over tokens in the same response', () async {
    final tokens = MemoryTokenStore();
    final api = ApiClient(
      baseUrl: 'https://example.test/api',
      tokenStore: tokens,
      client: MockClient((request) async {
        return http.Response(
          '{"verification_id":"v1","poll_secret":"s1","otp":"123456",'
          '"sms_destination":"+99312000000","expires_in":180,'
          '"access_token":"a","refresh_token":"r"}',
          200,
        );
      }),
    );

    final challenge = await AuthRepository(api).requestSmsOtp('+99361234567');
    expect(challenge?.otp, '123456');
    expect(challenge?.smsDestination, '+99312000000');
    expect(await tokens.read(), isNull);
  });

  test(
    'client registration signs in only after its outgoing SMS is verified',
    () async {
      final tokens = MemoryTokenStore();
      var polls = 0;
      final api = ApiClient(
        baseUrl: 'https://example.test/api',
        tokenStore: tokens,
        client: MockClient((request) async {
          if (request.url.path == '/api/auth/register') {
            return http.Response('{"status":"otp_sent","retry_after":60}', 201);
          }
          if (request.url.path == '/api/v1/auth/otp/request') {
            expect(jsonDecode(request.body), {
              'phone': '+99361234567',
              'purpose': 'register',
              'role': 'client',
            });
            return http.Response(
              '{"verification_id":"v1","poll_secret":"s1","otp":"123456",'
              '"sms_destination":"+99312000000","expires_in":180}',
              200,
            );
          }
          expect(request.url.path, '/api/v1/auth/otp/status');
          expect(jsonDecode(request.body), {
            'verification_id': 'v1',
            'poll_secret': 's1',
          });
          polls++;
          return http.Response(
            polls == 1
                ? '{"success":true,"status":"pending"}'
                : '{"success":true,"status":"verified",'
                      '"access_token":"a","refresh_token":"r"}',
            200,
          );
        }),
      );
      final repository = AuthRepository(api);

      await repository.register(
        const RegistrationData(
          role: 'client',
          name: 'Client',
          nickname: 'client',
          phone: '+99361234567',
        ),
      );
      expect(await tokens.read(), isNull);
      final challenge = await repository.requestSmsOtp(
        '+99361234567',
        purpose: 'register',
        role: 'client',
      );
      expect(challenge?.otp, '123456');
      expect(await tokens.read(), isNull);
      expect(await repository.pollSmsOtp(challenge!), SmsOtpState.pending);
      expect(await tokens.read(), isNull);
      expect(await repository.pollSmsOtp(challenge), SmsOtpState.verified);
      expect((await tokens.read())?.access, 'a');
    },
  );

  test('master registration SMS request keeps the master role', () async {
    final tokens = MemoryTokenStore();
    final api = ApiClient(
      baseUrl: 'https://example.test/api',
      tokenStore: tokens,
      client: MockClient((request) async {
        expect(request.url.path, '/api/v1/auth/otp/request');
        expect(jsonDecode(request.body), {
          'phone': '+99361234567',
          'purpose': 'register',
          'role': 'master',
        });
        return http.Response(
          '{"verification_id":"v1","poll_secret":"s1","otp":"123456",'
          '"sms_destination":"+99312000000","expires_in":180}',
          200,
        );
      }),
    );

    final challenge = await AuthRepository(
      api,
    ).requestSmsOtp('+99361234567', purpose: 'register', role: 'master');
    expect(challenge?.otp, '123456');
    expect(await tokens.read(), isNull);
  });

  test(
    'sign-out waits for device registration before removing its token',
    () async {
      final postStarted = Completer<void>();
      final finishPost = Completer<http.Response>();
      final methods = <String>[];
      final api = ApiClient(
        baseUrl: 'https://example.test/api',
        tokenStore: MemoryTokenStore(),
        client: MockClient((request) async {
          methods.add(request.method);
          expect(request.url.path, '/api/me/devices');
          expect(jsonDecode(request.body)['token'], 'device-token');
          if (request.method == 'POST') {
            postStarted.complete();
            return finishPost.future;
          }
          return http.Response('{"status":"ok"}', 200);
        }),
      );
      await api.saveSession(
        const AuthTokens(access: 'access', refresh: 'refresh'),
      );
      final registrar = DeviceRegistrar(
        MeRepository(api),
        tokenSource: () async => null,
      );
      await registrar.onSignedIn(15);
      registrar.onToken('device-token');
      await postStarted.future;

      final signOut = registrar.onSigningOut();
      await Future<void>.delayed(Duration.zero);
      expect(methods, ['POST']);
      finishPost.complete(http.Response('{"status":"ok"}', 200));
      await signOut;
      expect(methods, ['POST', 'DELETE']);
    },
  );
}
