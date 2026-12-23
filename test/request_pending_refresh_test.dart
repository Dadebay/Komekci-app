import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:komekci/app/komekci_app.dart';
import 'package:komekci/core/localization/app_strings.dart';
import 'package:komekci/core/localization/language_provider.dart';
import 'package:komekci/core/network/api_client.dart';
import 'package:komekci/core/network/token_store.dart';
import 'package:komekci/data/models/api/user_models.dart';
import 'package:komekci/data/repositories/client_repository.dart';
import 'package:komekci/data/repositories/me_repository.dart';
import 'package:komekci/features/booking/application/client_bookings_provider.dart';
import 'package:komekci/features/booking/application/client_masters_provider.dart';
import 'package:komekci/features/notifications/application/notification_provider.dart';
import 'package:komekci/features/profile/application/client_profile_provider.dart';
import 'package:komekci/core/services/device_registrar.dart';
import 'package:komekci/data/repositories/auth_repository.dart';
import 'package:komekci/features/auth/application/auth_provider.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

const _master = MasterBrief(id: 4, name: 'Serdar', nickname: 'serdar');

http.Response _connection(String status) => http.Response(
  jsonEncode({
    'data': [
      {
        'id': 8,
        'status': status,
        'active': status == 'accepted',
        'master': {'id': 4, 'name': 'Serdar', 'nickname': 'serdar'},
      },
    ],
  }),
  200,
);

Future<ClientMastersProvider> _open(
  WidgetTester tester,
  FutureOr<http.Response> Function() reply, {
  GlobalKey<NavigatorState>? navigatorKey,
  Widget home = const RequestPendingScreen(master: _master),
  ValueNotifier<int?>? clientSession,
}) async {
  tester.view.physicalSize = const Size(360, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
  final api = ApiClient(
    baseUrl: 'https://example.test/api',
    tokenStore: MemoryTokenStore(),
    client: MockClient((request) async {
      expectSync(request.method, 'GET');
      expectSync(request.url.path, '/api/connections');
      return reply();
    }),
  );
  addTearDown(api.close);
  final masters = ClientMastersProvider(ClientRepository(api));
  await masters.load();
  final navigation = navigatorKey ?? GlobalKey<NavigatorState>();
  final session = clientSession ?? ValueNotifier<int?>(1);
  if (clientSession == null) addTearDown(session.dispose);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => LanguageProvider()),
        ChangeNotifierProvider(
          create: (_) => AuthProvider(
            api: api,
            auth: AuthRepository(api),
            meRepository: MeRepository(api),
            devices: DeviceRegistrar(
              MeRepository(api),
              tokenSource: () async => null,
            ),
          ),
        ),
        ChangeNotifierProvider(create: (_) => masters),
        ChangeNotifierProvider(
          create: (_) => ClientBookingsProvider(ClientRepository(api)),
        ),
        ChangeNotifierProvider(
          create: (_) => NotificationProvider(MeRepository(api)),
        ),
        ChangeNotifierProvider(
          create: (_) =>
              ClientProfileProvider(me: MeRepository(api), onMeChanged: (_) {}),
        ),
      ],
      child: MaterialApp(
        navigatorKey: navigation,
        theme: ThemeData(fontFamily: 'Gilroy'),
        builder: (_, child) => ValueListenableBuilder<int?>(
          valueListenable: session,
          builder: (_, clientId, _) => ClientConnectionResponseHost(
            navigatorKey: navigation,
            clientId: clientId,
            child: child!,
          ),
        ),
        home: home,
      ),
    ),
  );
  await tester.pump();
  return masters;
}

void main() {
  setUpAll(() async {
    final fonts = FontLoader('Gilroy');
    for (final weight in ['Regular', 'SemiBold', 'Bold']) {
      fonts.addFont(rootBundle.load('assets/fonts/Gilroy-$weight.ttf'));
    }
    await fonts.load();
  });

  testWidgets(
    'checks every ten seconds and displays acceptance automatically',
    (tester) async {
      var calls = 0;
      var status = 'pending';
      await _open(tester, () {
        calls++;
        return _connection(status);
      });
      expect(calls, 1);
      await tester.pump(const Duration(seconds: 9));
      expect(calls, 1);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(calls, 2);
      expect(find.text('Tassyklama garaşylýar'), findsOneWidget);
      status = 'accepted';
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
      expect(calls, 3);
      expect(find.byType(RequestPendingScreen), findsNothing);
      expect(find.byType(ClientHome), findsOneWidget);
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('Serdar haýyşyňyzy tassyklady.'), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text(AppStrings.notificationsGotIt.tk),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(ClientHome), findsOneWidget);
      expect(
        Navigator.of(tester.element(find.byType(ClientHome))).canPop(),
        false,
      );
      await tester.pump(const Duration(seconds: 20));
      expect(calls, 3);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'a declined request closes waiting and shows its dialog on home',
    (tester) async {
      var calls = 0;
      await _open(
        tester,
        () => _connection(++calls == 1 ? 'pending' : 'declined'),
      );
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
      expect(find.byType(RequestPendingScreen), findsNothing);
      expect(find.byType(ClientHome), findsOneWidget);
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('Haýyş ret edildi'), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text(AppStrings.notificationsGotIt.tk),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(ClientHome), findsOneWidget);
      expect(
        Navigator.of(tester.element(find.byType(ClientHome))).canPop(),
        false,
      );
      await tester.pump(const Duration(seconds: 20));
      expect(calls, 2);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'a pending request removed from a fresh list is reported as declined',
    (tester) async {
      var calls = 0;
      await _open(
        tester,
        () => ++calls == 1
            ? _connection('pending')
            : http.Response('{"data":[]}', 200),
      );
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
      expect(find.byType(RequestPendingScreen), findsNothing);
      expect(find.byType(ClientHome), findsOneWidget);
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('Haýyş ret edildi'), findsOneWidget);
      expect(find.text('Haýyşyňyz tassyklandy'), findsNothing);
      await tester.pump(const Duration(seconds: 20));
      expect(calls, 2);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'a malformed list cannot turn a pending request into a rejection',
    (tester) async {
      var calls = 0;
      await _open(
        tester,
        () => ++calls == 1
            ? _connection('pending')
            : http.Response('{"message":"Incomplete response"}', 200),
      );
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
      expect(find.byType(RequestPendingScreen), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Tassyklama garaşylýar'), findsOneWidget);
      await tester.pump(const Duration(seconds: 10));
      expect(calls, 3);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('an initially missing request is not assumed to be rejected', (
    tester,
  ) async {
    await _open(tester, () => http.Response('{"data":[]}', 200));
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    expect(find.byType(RequestPendingScreen), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a timeout is retried at the next interval', (tester) async {
    var calls = 0;
    final slow = Completer<http.Response>();
    await _open(tester, () {
      calls++;
      if (calls == 2) return slow.future;
      return _connection(calls == 1 ? 'pending' : 'accepted');
    });
    await tester.pump(const Duration(seconds: 10));
    await tester.pump(const Duration(seconds: 8));
    expect(calls, 2);
    expect(find.text('Tassyklama garaşylýar'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(calls, 3);
    expect(find.text('Haýyşyňyz tassyklandy'), findsWidgets);
    slow.complete(_connection('pending'));
    await tester.pump();
    expect(find.text('Haýyşyňyz tassyklandy'), findsWidgets);
    await tester.pumpWidget(const SizedBox());
  });

  for (final failure in ['server error', 'invalid response']) {
    testWidgets('a $failure leaves pending visible and retries next interval', (
      tester,
    ) async {
      var calls = 0;
      await _open(tester, () {
        calls++;
        if (calls == 2) {
          return failure == 'server error'
              ? http.Response('{"error":"ERROR"}', 500)
              : http.Response(
                  '{"data":[{"id":8,"active":false,"master":{"id":4,"accepting_bookings":[]}}]}',
                  200,
                );
        }
        return _connection(calls == 1 ? 'pending' : 'accepted');
      });
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
      expect(find.text('Tassyklama garaşylýar'), findsOneWidget);
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
      expect(calls, 3);
      expect(find.text('Haýyşyňyz tassyklandy'), findsWidgets);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets(
    'polls behind other routes but pauses in background and stops on exit',
    (tester) async {
      var calls = 0;
      final navigatorKey = GlobalKey<NavigatorState>();
      await _open(tester, () {
        calls++;
        return _connection('pending');
      }, navigatorKey: navigatorKey);
      unawaited(
        navigatorKey.currentState!.push(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('Another page')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 20));
      expect(calls, 3);
      navigatorKey.currentState!.pop();
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump(const Duration(seconds: 20));
      expect(calls, 3);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(calls, 4);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 30));
      expect(calls, 4);
    },
  );

  for (final response in ['accepted', 'declined']) {
    testWidgets(
      '$response opens over another route without leaving that route',
      (tester) async {
        var status = 'pending';
        final navigatorKey = GlobalKey<NavigatorState>();
        final masters = await _open(
          tester,
          () => _connection(status),
          navigatorKey: navigatorKey,
        );
        unawaited(
          navigatorKey.currentState!.push(
            MaterialPageRoute<void>(
              builder: (_) => const Scaffold(body: Text('Another page')),
            ),
          ),
        );
        await tester.pumpAndSettle();
        status = response;
        await tester.pump(const Duration(seconds: 10));
        await tester.pumpAndSettle();
        expect(find.text('Another page'), findsOneWidget);
        expect(find.byType(AlertDialog), findsOneWidget);
        expect(find.byType(ClientHome), findsNothing);
        expect(
          find.text(
            response == 'accepted'
                ? 'Serdar haýyşyňyzy tassyklady.'
                : AppStrings.authRequestDeclined.tk,
          ),
          findsOneWidget,
        );
        await masters.load();
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsOneWidget);
        await tester.tap(find.text(AppStrings.notificationsGotIt.tk));
        await tester.pumpAndSettle();
        expect(find.text('Another page'), findsOneWidget);
        expect(find.byType(AlertDialog), findsNothing);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  for (final response in ['accepted', 'declined', 'missing']) {
    testWidgets(
      '$response is shown after leaving the waiting page completely',
      (tester) async {
        var status = 'pending';
        await _open(
          tester,
          () => status == 'missing'
              ? http.Response('{"data":[]}', 200)
              : _connection(status),
          home: const Scaffold(body: Text('Client profile page')),
        );
        status = response;
        await tester.pump(const Duration(seconds: 10));
        await tester.pumpAndSettle();
        expect(find.byType(RequestPendingScreen), findsNothing);
        expect(find.text('Client profile page'), findsOneWidget);
        expect(find.byType(AlertDialog), findsOneWidget);
        expect(
          find.text(
            response == 'accepted'
                ? AppStrings.authRequestAccepted.tk
                : AppStrings.authRequestDeclined.tk,
          ),
          findsOneWidget,
        );
        await tester.tap(find.text(AppStrings.notificationsGotIt.tk));
        await tester.pumpAndSettle();
        expect(find.text('Client profile page'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets('a response received in background waits until resume', (
    tester,
  ) async {
    var status = 'pending';
    final masters = await _open(
      tester,
      () => _connection(status),
      home: const Scaffold(body: Text('Client profile page')),
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    status = 'accepted';
    await masters.load();
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('Client profile page'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('signing out dismisses a response and stops polling', (
    tester,
  ) async {
    var status = 'pending';
    var calls = 0;
    final session = ValueNotifier<int?>(1);
    addTearDown(session.dispose);
    await _open(
      tester,
      () {
        calls++;
        return _connection(status);
      },
      home: const Scaffold(body: Text('Client profile page')),
      clientSession: session,
    );
    status = 'accepted';
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    session.value = null;
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    await tester.pump(const Duration(seconds: 20));
    expect(calls, 2);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('responses from two masters are shown once in order', (
    tester,
  ) async {
    var step = 0;
    var calls = 0;
    await _open(tester, () {
      calls++;
      return http.Response(
        jsonEncode({
          'data': [
            {
              'id': 8,
              'status': step == 0 ? 'pending' : 'accepted',
              'active': false,
              'master': {'id': 4, 'name': 'Serdar', 'nickname': 'serdar'},
            },
            {
              'id': 9,
              'status': step < 2 ? 'pending' : 'declined',
              'active': false,
              'master': {'id': 5, 'name': 'Meret', 'nickname': 'meret'},
            },
          ],
        }),
        200,
      );
    }, home: const Scaffold(body: Text('Client profile page')));
    step = 1;
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    expect(find.text('Serdar haýyşyňyzy tassyklady.'), findsOneWidget);
    step = 2;
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('Serdar haýyşyňyzy tassyklady.'), findsOneWidget);
    await tester.tap(find.text(AppStrings.notificationsGotIt.tk));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text(AppStrings.authRequestDeclined.tk), findsOneWidget);
    await tester.tap(find.text(AppStrings.notificationsGotIt.tk));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 20));
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Client profile page'), findsOneWidget);
    expect(calls, 3);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('old accepted connections do not replay a dialog', (
    tester,
  ) async {
    var calls = 0;
    await _open(tester, () {
      calls++;
      return _connection('accepted');
    }, home: const Scaffold(body: Text('Client profile page')));
    await tester.pump(const Duration(seconds: 20));
    expect(find.byType(AlertDialog), findsNothing);
    expect(calls, 1);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the host does not poll without a client session', (
    tester,
  ) async {
    var calls = 0;
    final session = ValueNotifier<int?>(null);
    addTearDown(session.dispose);
    await _open(
      tester,
      () {
        calls++;
        return _connection('pending');
      },
      home: const Scaffold(body: Text('Another role')),
      clientSession: session,
    );
    await tester.pump(const Duration(seconds: 20));
    expect(calls, 1);
    expect(find.byType(AlertDialog), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
