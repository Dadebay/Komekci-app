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
import 'package:komekci/features/auth/application/auth_provider.dart';

AuthProvider _provider(ApiClient api) {
  final me = MeRepository(api);
  return AuthProvider(
    api: api,
    auth: AuthRepository(api),
    meRepository: me,
    devices: DeviceRegistrar(me, tokenSource: () async => null),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const accounts = {'+99362990344': 'master', '+99371821848': 'client'};
  for (final account in accounts.entries) {
    test(
      '${account.value} review account accepts server tokens and uses /me role',
      () async {
        final tokens = MemoryTokenStore();
        final paths = <String>[];
        final wrongChoice = account.value == 'master'
            ? UserRole.client
            : UserRole.master;
        final api = ApiClient(
          baseUrl: 'https://example.test/api',
          tokenStore: tokens,
          client: MockClient((request) async {
            paths.add(request.url.path);
            if (request.url.path.endsWith('/otp/request')) {
              expect(jsonDecode(request.body), {
                'phone': account.key,
                'purpose': 'login',
                'role': wrongChoice.name,
              });
              return http.Response(
                '{"authenticated":true,"access_token":"a","refresh_token":"r","token_type":"Bearer"}',
                200,
              );
            }
            expect(request.url.path, '/api/me');
            expect(request.headers['Authorization'], 'Bearer a');
            return http.Response(
              jsonEncode({
                'id': 15,
                'phone': account.key,
                'role': account.value,
              }),
              200,
            );
          }),
        );
        addTearDown(api.close);
        final auth = _provider(api)..chooseRole(wrongChoice);
        addTearDown(auth.dispose);
        expect(
          await auth.requestSmsOtp(account.key, role: wrongChoice.name),
          isNull,
        );
        expect(auth.isSignedIn, true);
        expect(auth.role.name, account.value);
        expect(auth.me?.phone, account.key);
        expect((await tokens.read())?.access, 'a');
        expect(paths, ['/api/v1/auth/otp/request', '/api/me']);
      },
    );

    test(
      '${account.value} review account still needs SMS if the server returns a challenge',
      () async {
        final tokens = MemoryTokenStore();
        final api = ApiClient(
          baseUrl: 'https://example.test/api',
          tokenStore: tokens,
          client: MockClient(
            (_) async => http.Response(
              '{"verification_id":"v1","poll_secret":"s1","otp":"123456",'
              '"sms_destination":"+99361000000","expires_in":180,"access_token":"ignored","refresh_token":"ignored"}',
              200,
            ),
          ),
        );
        addTearDown(api.close);
        final auth = _provider(api);
        addTearDown(auth.dispose);
        final challenge = await auth.requestSmsOtp(account.key);
        expect(challenge?.verificationId, 'v1');
        expect(auth.isSignedIn, false);
        expect(await tokens.read(), isNull);
      },
    );

    test(
      '${account.value} review account propagates server role-conflict 403',
      () async {
        final tokens = MemoryTokenStore();
        final api = ApiClient(
          baseUrl: 'https://example.test/api',
          tokenStore: tokens,
          client: MockClient(
            (_) async => http.Response('{"error":"FORBIDDEN"}', 403),
          ),
        );
        addTearDown(api.close);
        final auth = _provider(api);
        addTearDown(auth.dispose);
        await expectLater(
          auth.requestSmsOtp(account.key),
          throwsA(
            isA<ApiException>().having((e) => e.statusCode, 'status', 403),
          ),
        );
        expect(auth.isSignedIn, false);
        expect(await tokens.read(), isNull);
      },
    );
  }

  for (final mismatch in ['role', 'phone', 'unauthorized']) {
    test('invalid review account $mismatch clears the saved tokens', () async {
      final tokens = MemoryTokenStore();
      final api = ApiClient(
        baseUrl: 'https://example.test/api',
        tokenStore: tokens,
        client: MockClient((request) async {
          if (request.url.path.endsWith('/otp/request')) {
            return http.Response(
              '{"access_token":"a","refresh_token":"r"}',
              200,
            );
          }
          if (mismatch == 'unauthorized') {
            return http.Response('{"error":"UNAUTHENTICATED"}', 401);
          }
          return http.Response(
            jsonEncode({
              'id': 15,
              'phone': mismatch == 'phone' ? '+99361234567' : '+99362990344',
              'role': mismatch == 'role' ? 'client' : 'master',
            }),
            200,
          );
        }),
      );
      addTearDown(api.close);
      final auth = _provider(api);
      addTearDown(auth.dispose);
      await expectLater(auth.requestSmsOtp('+99362990344'), throwsA(anything));
      expect(auth.isSignedIn, false);
      expect(api.hasSession, false);
      expect(await tokens.read(), isNull);
    });
  }

  test(
    'test-account response still requires a nonempty refresh token',
    () async {
      final tokens = MemoryTokenStore();
      final api = ApiClient(
        baseUrl: 'https://example.test/api',
        tokenStore: tokens,
        client: MockClient(
          (_) async =>
              http.Response('{"access_token":"a","refresh_token":""}', 200),
        ),
      );
      addTearDown(api.close);
      await expectLater(
        AuthRepository(api).requestSmsOtp('+99362990344'),
        throwsFormatException,
      );
      expect(await tokens.read(), isNull);
    },
  );
}
