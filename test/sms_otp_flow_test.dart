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
  phone: '+99361234567',
  role: 'client',
  retryAfter: 60,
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
    testWidgets('${role.name} login opens code entry without loading /me', (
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
            '{"success":true,"status":"otp_sent","retry_after":60}',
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

  testWidgets(
    'wrong code shows the server message; resend waits for retry_after',
    (tester) async {
      var verifies = 0;
      var resends = 0;
      final bodies = <Object?>[];
      final api = ApiClient(
        baseUrl: 'https://example.test/api',
        tokenStore: MemoryTokenStore(),
        client: MockClient((request) async {
          if (request.url.path == '/api/auth/otp/verify') {
            verifies++;
            bodies.add(jsonDecode(request.body));
            return http.Response(
              '{"error":"OTP_INVALID","message":"Wrong code."}',
              422,
            );
          }
          bodies.add(jsonDecode(request.body));
          resends++;
          return http.Response(
            '{"success":true,"status":"otp_sent","retry_after":42}',
            200,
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
            challenge: const SmsOtpChallenge(
              phone: '+99361234567',
              role: 'master',
              retryAfter: 30,
            ),
            role: 'master',
            nextBuilder: (_) => const SizedBox(),
          ),
        ),
      );

      // Six digits submit on their own.
      await tester.enterText(find.byType(TextField), '111111');
      await tester.pump(const Duration(milliseconds: 100));
      expect(verifies, 1);
      expect(find.text('Wrong code.'), findsOneWidget);
      expect(auth.isSignedIn, false);

      final resend = find.byType(TextButton);
      await tester.tap(resend);
      await tester.pump();
      expect(resends, 0);
      await tester.pump(const Duration(seconds: 30));
      await tester.tap(resend);
      await tester.pump(const Duration(milliseconds: 100));
      expect(resends, 1);
      expect(
        find.text(AppStrings.authNewCodeInS(42).select(AppLanguage.tk)),
        findsOneWidget,
      );
      await tester.tap(resend);
      await tester.pump();
      expect(resends, 1);
      expect(bodies, [
        {'phone': '+99361234567', 'role': 'master', 'code': '111111'},
        {'phone': '+99361234567', 'purpose': 'login', 'role': 'master'},
      ]);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('a verified code loads /me and opens the next screen', (
    tester,
  ) async {
    var meCalls = 0;
    final tokens = MemoryTokenStore();
    final api = ApiClient(
      baseUrl: 'https://example.test/api',
      tokenStore: tokens,
      client: MockClient((request) async {
        if (request.url.path == '/api/auth/otp/verify') {
          return http.Response(
            '{"access_token":"a","refresh_token":"r","token_type":"Bearer",'
            '"expires_in":900}',
            200,
          );
        }
        if (request.url.path == '/api/me' &&
            request.headers['Authorization'] == 'Bearer a') {
          meCalls++;
        }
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

    await tester.enterText(find.byType(TextField), '12345');
    await tester.pump();
    expect(meCalls, 0);
    expect(await tokens.read(), isNull);
    await tester.enterText(find.byType(TextField), '123456');
    await tester.pumpAndSettle();
    expect(meCalls, 1);
    expect((await tokens.read())?.access, 'a');
    expect(auth.isSignedIn, true);
    expect(auth.isMaster, true);
    expect(find.text('Signed in: 15'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  test('verify without tokens never saves a session', () async {
    final tokens = MemoryTokenStore();
    final api = ApiClient(
      baseUrl: 'https://example.test/api',
      tokenStore: tokens,
      client: MockClient((_) async => http.Response('{"status":"ok"}', 200)),
    );
    addTearDown(api.close);
    await expectLater(
      AuthRepository(api).verifySmsOtp(_challenge, '123456'),
      throwsFormatException,
    );
    expect(await tokens.read(), isNull);
  });

  test('expired code keeps the server message', () async {
    final tokens = MemoryTokenStore();
    final api = ApiClient(
      baseUrl: 'https://example.test/api',
      tokenStore: tokens,
      client: MockClient(
        (_) async => http.Response(
          '{"error":"OTP_EXPIRED","message":"Code expired."}',
          422,
        ),
      ),
    );
    addTearDown(api.close);
    await expectLater(
      AuthRepository(api).verifySmsOtp(_challenge, '123456'),
      throwsA(isA<ApiException>().having((e) => e.code, 'code', 'OTP_EXPIRED')),
    );
    expect(await tokens.read(), isNull);
  });
}
