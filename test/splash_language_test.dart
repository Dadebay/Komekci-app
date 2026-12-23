import 'dart:async';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:komekci/app/komekci_app.dart';
import 'package:komekci/core/localization/app_strings.dart';
import 'package:komekci/core/localization/language_provider.dart';
import 'package:komekci/core/network/api_client.dart';
import 'package:komekci/core/services/device_registrar.dart';
import 'package:komekci/core/theme/theme_provider.dart';
import 'package:komekci/data/repositories/auth_repository.dart';
import 'package:komekci/data/repositories/me_repository.dart';
import 'package:komekci/features/app/application/app_settings_provider.dart';
import 'package:komekci/features/auth/application/auth_provider.dart';
import 'package:komekci/features/services/application/master_service_reminder_scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

// Keep bootstrap waiting so the test can inspect and change the splash language.
class _PendingAuth extends AuthProvider {
  _PendingAuth(ApiClient api, MeRepository me)
    : super(
        api: api,
        auth: AuthRepository(api),
        meRepository: me,
        devices: DeviceRegistrar(me, tokenSource: () async => null),
      );

  final _restore = Completer<SessionRestore>();

  @override
  Future<SessionRestore> restoreSession() => _restore.future;
}

class _SplashSettings extends AppSettingsProvider {
  @override
  Future<void> load({AppLanguage locale = AppLanguage.tk}) async {}
}

// The public settings call is the splash's server ping; this one never answers.
class _UnreachableServer extends AppSettingsProvider {
  int pings = 0;

  @override
  Future<void> load({AppLanguage locale = AppLanguage.tk}) async => pings++;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('missing or unsupported saved language uses Turkmen', () async {
    expect(await LanguageProvider.loadSavedLanguage(), AppLanguage.tk);
    FlutterSecureStorage.setMockInitialValues({'komekci.language': 'unknown'});
    expect(await LanguageProvider.loadSavedLanguage(), AppLanguage.tk);
  });

  for (final selected in AppLanguage.values) {
    testWidgets('splash restores its label in ${selected.name}', (
      tester,
    ) async {
      final original = LanguageProvider();
      await original.select(selected);
      original.dispose();
      final language = LanguageProvider(
        initialLanguage: await LanguageProvider.loadSavedLanguage(),
      );
      addTearDown(language.dispose);

      final api = ApiClient(
        client: MockClient((_) async => http.Response('{}', 200)),
      );
      addTearDown(api.close);
      final auth = _PendingAuth(api, MeRepository(api));
      addTearDown(auth.dispose);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<LanguageProvider>.value(value: language),
            ChangeNotifierProvider(create: (_) => ThemeProvider()),
            ChangeNotifierProvider<AppSettingsProvider>(
              create: (_) => _SplashSettings(),
            ),
            ChangeNotifierProvider<AuthProvider>.value(value: auth),
            Provider(create: (_) => MasterServiceReminderScheduler()),
          ],
          child: const MaterialApp(home: SplashScreen()),
        ),
      );
      await tester.pump(const Duration(seconds: 2));

      expect(
        find.text(AppStrings.splashChecking.select(selected)),
        findsOneWidget,
      );
      for (final other in AppLanguage.values.where(
        (value) => value != selected,
      )) {
        expect(
          find.text(AppStrings.splashChecking.select(other)),
          findsNothing,
        );
      }

      // The label also reacts if the language changes while bootstrap is pending.
      final next =
          AppLanguage.values[(selected.index + 1) % AppLanguage.values.length];
      await language.select(next);
      await tester.pump();
      expect(find.text(AppStrings.splashChecking.select(next)), findsOneWidget);
      expect(await LanguageProvider.loadSavedLanguage(), next);
      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('splash stays open and keeps pinging while the server is down', (
    tester,
  ) async {
    final api = ApiClient(
      client: MockClient((_) async => http.Response('{}', 200)),
    );
    addTearDown(api.close);
    final me = MeRepository(api);
    final settings = _UnreachableServer();

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => LanguageProvider()),
          ChangeNotifierProvider(create: (_) => ThemeProvider()),
          ChangeNotifierProvider<AppSettingsProvider>(create: (_) => settings),
          ChangeNotifierProvider(
            create: (_) => AuthProvider(
              api: api,
              auth: AuthRepository(api),
              meRepository: me,
              devices: DeviceRegistrar(me, tokenSource: () async => null),
            ),
          ),
          Provider(create: (_) => MasterServiceReminderScheduler()),
        ],
        child: const MaterialApp(home: SplashScreen()),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(
      find.text(AppStrings.splashServerUnavailable.select(AppLanguage.tk)),
      findsOneWidget,
    );
    expect(settings.pings, 1);

    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(settings.pings, 2);
    expect(find.byType(SplashScreen), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
    expect(settings.pings, 2);
    expect(tester.takeException(), isNull);
  });
}
