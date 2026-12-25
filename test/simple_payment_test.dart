import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:komekci/app/komekci_app.dart';
import 'package:komekci/core/localization/app_strings.dart';
import 'package:komekci/core/localization/language_provider.dart';
import 'package:komekci/core/network/api_client.dart';
import 'package:komekci/core/network/token_store.dart';
import 'package:komekci/core/services/device_registrar.dart';
import 'package:komekci/core/theme/app_theme_tokens.dart';
import 'package:komekci/data/repositories/auth_repository.dart';
import 'package:komekci/data/repositories/billing_repository.dart';
import 'package:komekci/data/repositories/master_repository.dart';
import 'package:komekci/data/repositories/me_repository.dart';
import 'package:komekci/data/repositories/settings_repository.dart';
import 'package:komekci/features/app/application/app_settings_provider.dart';
import 'package:komekci/features/auth/application/auth_provider.dart';
import 'package:komekci/features/billing/application/billing_provider.dart';
import 'package:komekci/features/cabinet/application/master_profile_provider.dart';
import 'package:komekci/features/requests/application/connection_requests_provider.dart';
import 'package:komekci/features/services/application/service_provider.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// Answers `/simple-payment` with [reply]; settings themselves are down.
AppSettingsProvider settingsWith(http.Response Function() reply) =>
    AppSettingsProvider(
      repository: SettingsRepository(
        client: MockClient(
          (request) async => request.url.path.endsWith('/simple-payment')
              ? reply()
              : http.Response('{}', 500),
        ),
      ),
    );

http.Response flag(bool value) =>
    http.Response(jsonEncode({'simple_payment': value}), 200);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('the server flag hides and shows payments', () async {
    var value = true;
    final settings = settingsWith(() => flag(value));
    expect(settings.paymentsHidden, isFalse);
    await settings.load();
    expect(settings.paymentsHidden, isTrue);
    value = false;
    await settings.loadSimplePayment();
    expect(settings.paymentsHidden, isFalse);
  });

  test('a failed request keeps the last value the server sent', () async {
    final broken = settingsWith(() => http.Response('{}', 200));
    await broken.loadSimplePayment();
    expect(broken.paymentsHidden, isFalse);

    await settingsWith(() => flag(true)).loadSimplePayment();
    final restarted = settingsWith(() => http.Response('', 500));
    await restarted.loadSimplePayment();
    expect(restarted.paymentsHidden, isTrue);
  });

  Future<void> pump(WidgetTester tester, bool hidden, Widget home) async {
    // Tall enough for the whole cabinet list to be built.
    tester.view.physicalSize = const Size(1200, 6000);
    addTearDown(tester.view.reset);
    final api = ApiClient(
      baseUrl: 'https://example.test/api',
      tokenStore: MemoryTokenStore(),
      client: MockClient(
        (request) async => switch (request.url.path) {
          '/api/me/billing' => http.Response(
            jsonEncode({
              'balance': '0.00',
              'subscription_status': 'suspended',
              'promo': {'code': 'account_restricted'},
            }),
            200,
          ),
          '/api/me/billing/transactions' => http.Response(
            '{"data":[],"next_cursor":null}',
            200,
          ),
          _ => http.Response('{}', 404),
        },
      ),
    );
    addTearDown(api.close);
    await api.saveSession(
      const AuthTokens(access: 'access', refresh: 'refresh'),
    );
    final me = MeRepository(api);
    final auth = AuthProvider(
      api: api,
      auth: AuthRepository(api),
      meRepository: me,
      devices: DeviceRegistrar(me, tokenSource: () async => null),
    );
    final billingRepository = BillingRepository(api);
    final billing = BillingProvider(billingRepository);
    await billing.load();
    final settings = settingsWith(() => flag(hidden));
    await settings.loadSimplePayment();
    final master = MasterRepository(api);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<BillingRepository>.value(value: billingRepository),
          ChangeNotifierProvider<AuthProvider>.value(value: auth),
          ChangeNotifierProvider<BillingProvider>.value(value: billing),
          ChangeNotifierProvider<AppSettingsProvider>.value(value: settings),
          ChangeNotifierProvider(create: (_) => LanguageProvider()),
          ChangeNotifierProvider(create: (_) => ServiceProvider(master)),
          ChangeNotifierProvider(
            create: (_) => ConnectionRequestsProvider(master),
          ),
          ChangeNotifierProvider(
            create: (_) => MasterProfileProvider(
              me: me,
              master: master,
              onMeChanged: auth.applyMe,
            ),
          ),
        ],
        child: MaterialApp(theme: buildThemeData(goldTokens), home: home),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final hidden in [true, false]) {
    testWidgets('cabinet with simple_payment $hidden', (tester) async {
      await pump(tester, hidden, const Scaffold(body: CabinetScreen()));
      final matcher = hidden ? findsNothing : findsOneWidget;
      expect(find.text(AppStrings.cabinetTopUp.tk), matcher);
      expect(find.text(AppStrings.cabinetBalance.tk), matcher);
      expect(
        find.textContaining(AppStrings.cabinetBillingSubscription.tk),
        matcher,
      );
      expect(
        find.text(AppStrings.cabinetSubscriptionIsNotActiveNew.tk),
        matcher,
      );
      expect(
        find.textContaining(AppStrings.servicesServices.tk),
        findsOneWidget,
      );
    });

    testWidgets('unpaid master adding a service, simple_payment $hidden', (
      tester,
    ) async {
      await pump(tester, hidden, const ServicesScreen());
      await tester.tap(find.text('Täze hyzmat goş'));
      await tester.pumpAndSettle();
      expect(
        find.byType(MasterSubscriptionScreen),
        hidden ? findsNothing : findsOneWidget,
      );
      expect(
        find.byType(ServiceFormScreen),
        hidden ? findsOneWidget : findsNothing,
      );
    });
  }
}
