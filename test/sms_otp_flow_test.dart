import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:komekci/app/komekci_app.dart';
import 'package:komekci/core/localization/app_strings.dart';
import 'package:komekci/core/localization/language_provider.dart';
import 'package:komekci/core/network/api_client.dart';
import 'package:komekci/core/network/api_exception.dart';
import 'package:komekci/core/network/token_store.dart';
import 'package:komekci/core/services/device_registrar.dart';
import 'package:komekci/data/repositories/auth_repository.dart';
import 'package:komekci/data/repositories/me_repository.dart';
import 'package:komekci/features/auth/application/auth_provider.dart';
import 'package:komekci/shared/widgets/primary_button.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

const _challenge = SmsOtpChallenge(
  verificationId: 'v1',
  pollSecret: 's1',
  otp: '123456',
  smsDestination: '+99361000000',
  expiresIn: 180,
  pollSeconds: 5,
);

AuthProvider _auth(ApiClient api) {
  final me = MeRepository(api);
  return AuthProvider(
    api: api,
    auth: AuthRepository(api),
    meRepository: me,
    devices: DeviceRegistrar(me, tokenSource: () async => null),
  );
}

Widget _app(AuthProvider auth, Widget home) => MultiProvider(
  providers: [
    ChangeNotifierProvider<AuthProvider>.value(value: auth),
    ChangeNotifierProvider(create: (_) => LanguageProvider()),
  ],
  child: MaterialApp(home: home),
);

void main() {
  for (final role in UserRole.values) {
    testWidgets('${role.name} login opens outgoing SMS without loading /me', (
      tester,
    ) async {
      final tokens = MemoryTokenStore();
      final requests = <String>[];
      final api = ApiClient(
        baseUrl: 'https://example.test/api',
        tokenStore: tokens,
        client: MockClient((request) async {
          requests.add(request.url.path);
          expect(request.url.path, '/api/v1/auth/otp/request');
          expect(request.headers.containsKey('Authorization'), false);
          expect(jsonDecode(request.body), {
            'phone': '+99361234567',
            'purpose': 'login',
            'role': role.name,
          });
          return http.Response(
            '{"verification_id":"v1","poll_secret":"s1","otp":"123456",'
            '"sms_destination":"+99361000000","expires_in":180,"poll_seconds":5}',
            200,
          );
        }),
      );
      addTearDown(api.close);
      final auth = _auth(api)..chooseRole(role);
      addTearDown(auth.dispose);

      await tester.pumpWidget(_app(auth, const LoginScreen()));
      await tester.enterText(find.byType(TextField), '61234567');
      await tester.tap(find.byType(PrimaryButton));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.byType(SmsOtpScreen), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(
        tester.widget<SmsOtpScreen>(find.byType(SmsOtpScreen)).role,
        role.name,
      );
      expect(requests, ['/api/v1/auth/otp/request']);
      expect(auth.isSignedIn, false);
      expect(await tokens.read(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('poll interval, failure message and resend cooldown follow server', (
    tester,
  ) async {
    var polls = 0;
    var resends = 0;
    final api = ApiClient(
      baseUrl: 'https://example.test/api',
      tokenStore: MemoryTokenStore(),
      client: MockClient((request) async {
        if (request.url.path == '/api/v1/auth/otp/status') {
          polls++;
          return http.Response(
            '{"success":false,"status":"failed","message":"SMS verification failed."}',
            200,
          );
        }
        expect(request.url.path, '/api/v1/auth/otp/request');
        expect(jsonDecode(request.body), {
          'phone': '+99361234567',
          'purpose': 'register',
          'role': 'master',
        });
        resends++;
        return http.Response(
          '{"error":"RATE_LIMITED","message":"Wait.","details":{"retry_after":42}}',
          429,
        );
      }),
    );
    addTearDown(api.close);
    final auth = _auth(api);
    addTearDown(auth.dispose);
    await tester.pumpWidget(
      _app(
        auth,
        SmsOtpScreen(
          phone: '+99361234567',
          challenge: _challenge,
          purpose: 'register',
          role: 'master',
          nextBuilder: (_) => const SizedBox(),
        ),
      ),
    );

    await tester.pump(const Duration(seconds: 4));
    expect(polls, 0);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(polls, 1);
    expect(find.text('SMS verification failed.'), findsOneWidget);
    expect(auth.isSignedIn, false);

    // A terminal failure does not bypass the 60 second request limit.
    await tester.tap(find.byType(PrimaryButton));
    await tester.pump();
    expect(resends, 0);
    await tester.pump(const Duration(seconds: 55));
    expect(polls, 1);
    await tester.tap(find.byType(PrimaryButton));
    await tester.pump();
    expect(resends, 1);
    expect(
      find.text(AppStrings.authNewCodeInS(42).select(AppLanguage.tk)),
      findsOneWidget,
    );
    await tester.tap(find.byType(PrimaryButton));
    await tester.pump();
    expect(resends, 1);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('only verified status loads /me and opens the next screen', (
    tester,
  ) async {
    var polls = 0;
    var meCalls = 0;
    final tokens = MemoryTokenStore();
    final api = ApiClient(
      baseUrl: 'https://example.test/api',
      tokenStore: tokens,
      client: MockClient((request) async {
        if (request.url.path == '/api/v1/auth/otp/status') {
          polls++;
          return http.Response(
            polls == 1
                ? '{"status":"pending","access_token":"unexpected","refresh_token":"unexpected"}'
                : '{"success":true,"status":"verified","access_token":"a","refresh_token":"r","expires_in":31536000}',
            200,
          );
        }
        expect(request.url.path, '/api/me');
        expect(request.headers['Authorization'], 'Bearer a');
        meCalls++;
        return http.Response('{"id":15,"role":"master","locale":"tk"}', 200);
      }),
    );
    addTearDown(api.close);
    final auth = _auth(api);
    addTearDown(auth.dispose);
    await tester.pumpWidget(
      _app(
        auth,
        SmsOtpScreen(
          phone: '+99361234567',
          challenge: _challenge,
          nextBuilder: (me) => Scaffold(body: Text('Signed in: ${me.id}')),
        ),
      ),
    );

    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    expect(meCalls, 0);
    expect(await tokens.read(), isNull);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(meCalls, 1);
    expect((await tokens.read())?.access, 'a');
    expect(auth.isSignedIn, true);
    expect(auth.isMaster, true);
    expect(find.text('Signed in: 15'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  for (final status in ['pending', 'expired', 'failed']) {
    test('$status status never saves tokens', () async {
      final tokens = MemoryTokenStore();
      final api = ApiClient(
        baseUrl: 'https://example.test/api',
        tokenStore: tokens,
        client: MockClient(
          (_) async => http.Response(
            '{"status":"$status","access_token":"a","refresh_token":"r"}',
            200,
          ),
        ),
      );
      addTearDown(api.close);
      final result = await AuthRepository(api).pollSmsOtp(_challenge);
      expect(result.name, status);
      expect(await tokens.read(), isNull);
    });
  }

  test('failed status with HTTP 503 retains the server message', () async {
    final tokens = MemoryTokenStore();
    final api = ApiClient(
      baseUrl: 'https://example.test/api',
      tokenStore: tokens,
      client: MockClient(
        (_) async => http.Response(
          '{"success":false,"status":"failed","message":"SMS verification failed."}',
          503,
        ),
      ),
    );
    addTearDown(api.close);
    await expectLater(
      AuthRepository(api).pollSmsOtp(_challenge),
      throwsA(
        isA<ApiException>().having(
          (error) => error.message,
          'message',
          'SMS verification failed.',
        ),
      ),
    );
    expect(await tokens.read(), isNull);
  });
}
