import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:komekci/app/komekci_app.dart';
import 'package:komekci/core/localization/app_strings.dart';
import 'package:komekci/core/localization/language_provider.dart';
import 'package:komekci/core/network/api_client.dart';
import 'package:komekci/core/network/token_store.dart';
import 'package:komekci/core/offline/master_offline_cache.dart';
import 'package:komekci/data/repositories/billing_repository.dart';
import 'package:komekci/data/repositories/master_repository.dart';
import 'package:komekci/data/repositories/me_repository.dart';
import 'package:komekci/features/app/application/app_settings_provider.dart';
import 'package:komekci/features/billing/application/billing_provider.dart';
import 'package:komekci/features/booking/application/booking_provider.dart';
import 'package:komekci/features/cabinet/application/master_profile_provider.dart';
import 'package:komekci/features/customers/application/customer_provider.dart';
import 'package:komekci/features/notifications/application/master_booking_alert_controller.dart';
import 'package:komekci/features/requests/application/connection_requests_provider.dart';
import 'package:komekci/features/schedule/application/schedule_provider.dart';
import 'package:komekci/core/services/device_registrar.dart';
import 'package:komekci/data/repositories/auth_repository.dart';
import 'package:komekci/features/auth/application/auth_provider.dart';
import 'package:komekci/features/chat/application/support_unread_provider.dart';
import 'package:komekci/features/chat/data/support_chat_repository.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

Map<String, Object?> _request(int id, String name) => {
  'id': id,
  'requested_at': '2026-11-28 19:00:00',
  'client': {'name': name},
};

class _RequestsServer {
  final pending = <Map<String, Object?>>[];
  final posts = <String>[];
  int lookups = 0;
  FutureOr<http.Response> Function(int call)? onLookup;

  http.Response requestsResponse() =>
      http.Response(jsonEncode({'data': pending}), 200);

  Future<http.Response> handle(http.Request request) async {
    if (request.method == 'POST') {
      posts.add(request.url.path);
      final id = int.parse(request.url.path.split('/')[4]);
      pending.removeWhere((item) => item['id'] == id);
      return http.Response('{}', 200);
    }
    if (request.url.path.endsWith('/connection-requests')) {
      lookups++;
      return onLookup?.call(lookups) ?? requestsResponse();
    }
    return http.Response(
      jsonEncode({
        'data': request.url.path.endsWith('/connection-requests')
            ? pending
            : [],
      }),
      200,
    );
  }
}

Future<ConnectionRequestsProvider> _open(
  WidgetTester tester,
  _RequestsServer server,
  GlobalKey<NavigatorState> navigatorKey, {
  bool pushDetail = true,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
  final api = ApiClient(
    baseUrl: 'https://example.test/api',
    tokenStore: MemoryTokenStore(),
    client: MockClient(server.handle),
  );
  addTearDown(api.close);
  final repository = MasterRepository(api);
  final requests = ConnectionRequestsProvider(repository);
  await requests.load();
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
        ChangeNotifierProvider(create: (_) => AppSettingsProvider()),
        ChangeNotifierProvider(create: (_) => MasterOfflineCache()),
        ChangeNotifierProvider(
          create: (_) => SupportUnreadProvider(SupportChatRepository(api)),
        ),
        ChangeNotifierProvider(create: (_) => MasterBookingAlertController()),
        ChangeNotifierProvider(create: (_) => requests),
        ChangeNotifierProvider(create: (_) => CustomerProvider(repository)),
        ChangeNotifierProvider(create: (_) => BookingProvider(repository)),
        ChangeNotifierProvider(create: (_) => ScheduleProvider(repository)),
        ChangeNotifierProvider(
          create: (_) => BillingProvider(BillingRepository(api)),
        ),
        ChangeNotifierProvider(
          create: (_) => MasterProfileProvider(
            me: MeRepository(api),
            master: repository,
            onMeChanged: (_) {},
          ),
        ),
      ],
      child: MaterialApp(
        navigatorKey: navigatorKey,
        theme: ThemeData(fontFamily: 'Gilroy'),
        home: const MasterHome(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  if (!pushDetail) return requests;
  unawaited(
    navigatorKey.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('Master detail page')),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return requests;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final fonts = FontLoader('Gilroy');
    for (final weight in ['Regular', 'SemiBold', 'Bold']) {
      fonts.addFont(rootBundle.load('assets/fonts/Gilroy-$weight.ttf'));
    }
    await fonts.load();
  });
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('dev.fluttercommunity.plus/connectivity_status'),
          (_) async => null,
        );
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('dev.fluttercommunity.plus/connectivity_status'),
          null,
        );
  });

  testWidgets('checks automatically every ten seconds over another page', (
    tester,
  ) async {
    final server = _RequestsServer();
    await _open(tester, server, GlobalKey<NavigatorState>());
    expect(server.lookups, 1);
    server.pending.add(_request(8, 'Automatic client'));
    await tester.pump(const Duration(seconds: 9));
    expect(server.lookups, 1);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(server.lookups, 2);
    expect(find.byType(Dialog), findsOneWidget);
    expect(find.text('Automatic client'), findsOneWidget);
    expect(find.text('Master detail page'), findsOneWidget);
    await tester.tap(find.text(AppStrings.requestsLater.tk));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    expect(server.lookups, 3);
    expect(find.byType(Dialog), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 20));
    expect(server.lookups, 3);
  });

  testWidgets('new requests appear while the customers tab is selected', (
    tester,
  ) async {
    final server = _RequestsServer();
    await _open(tester, server, GlobalKey<NavigatorState>(), pushDetail: false);
    await tester.tap(find.text(AppStrings.homeCustomers.tk));
    await tester.pumpAndSettle();
    expect(find.byType(CustomersScreen), findsOneWidget);
    server.pending.add(_request(8, 'Tab client'));
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    expect(find.text('Tab client'), findsOneWidget);
    await tester.tap(find.text(AppStrings.requestsDecline.tk));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(find.byType(CustomersScreen), findsOneWidget);
    expect(server.posts, ['/api/me/connection-requests/8/decline']);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'an initial load failure does not hide the first arriving request',
    (tester) async {
      final server = _RequestsServer();
      server.onLookup = (call) => call == 1
          ? http.Response('{"error":"ERROR"}', 500)
          : server.requestsResponse();
      await _open(tester, server, GlobalKey<NavigatorState>());
      server.pending.add(_request(8, 'First successful client'));
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      expect(find.text('First successful client'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('a failed poll retries at the next interval', (tester) async {
    final server = _RequestsServer();
    server.onLookup = (call) => call == 2
        ? http.Response('{"error":"ERROR"}', 500)
        : server.requestsResponse();
    await _open(tester, server, GlobalKey<NavigatorState>());
    server.pending.add(_request(8, 'Retry client'));
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    expect(find.text('Retry client'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'a new request opens over a pushed page and accepting preserves that page',
    (tester) async {
      final server = _RequestsServer();
      final navigatorKey = GlobalKey<NavigatorState>();
      final requests = await _open(tester, server, navigatorKey);
      server.pending.add(_request(8, 'Suleyman'));
      await requests.load(silent: true);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      expect(find.text('Suleyman'), findsOneWidget);
      expect(find.text('Master detail page'), findsOneWidget);
      await tester.tap(find.text(AppStrings.notificationsAccept.tk));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(find.text('Master detail page'), findsOneWidget);
      expect(navigatorKey.currentState!.canPop(), true);
      expect(server.posts, ['/api/me/connection-requests/8/accept']);
      expect(requests.requests, isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'a request arriving while a dialog is open appears after it closes',
    (tester) async {
      final server = _RequestsServer();
      final requests = await _open(tester, server, GlobalKey<NavigatorState>());
      server.pending.add(_request(8, 'First client'));
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
      server.pending.add(_request(9, 'Second client'));
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      expect(find.text('First client'), findsOneWidget);
      await tester.tap(find.text(AppStrings.requestsLater.tk));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      expect(find.text('Second client'), findsOneWidget);
      await tester.tap(find.text(AppStrings.requestsLater.tk));
      await tester.pumpAndSettle();
      await requests.load(silent: true);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(find.text('Master detail page'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('a background request is shown on resume over the current page', (
    tester,
  ) async {
    final server = _RequestsServer();
    await _open(tester, server, GlobalKey<NavigatorState>());
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    server.pending.add(_request(8, 'Waiting client'));
    await tester.pump(const Duration(seconds: 20));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(server.lookups, 1);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Waiting client'), findsOneWidget);
    expect(find.byType(Dialog), findsOneWidget);
    expect(server.lookups, 2);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'a timed out check does not overlap refreshes or stop later checks',
    (tester) async {
      final slow = Completer<http.Response>();
      final server = _RequestsServer();
      server.onLookup = (call) =>
          call == 2 ? slow.future : server.requestsResponse();
      final requests = await _open(tester, server, GlobalKey<NavigatorState>());
      server.pending.add(_request(8, 'Slow network client'));
      await tester.pump(const Duration(seconds: 10));
      expect(requests.loading, true);
      await requests.load(silent: true);
      expect(server.lookups, 2);
      await tester.pump(const Duration(seconds: 7));
      expect(server.lookups, 2);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(server.lookups, 3);
      expect(requests.loading, false);
      expect(find.text('Slow network client'), findsOneWidget);
      slow.complete(http.Response('{"data":[]}', 200));
      await tester.pump();
      expect(requests.requests.single.id, 8);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('an invalid response does not leave polling stuck', (
    tester,
  ) async {
    final server = _RequestsServer();
    server.onLookup = (call) => call == 2
        ? http.Response('{"data":[{"id":8,"client":{"name":17}}]}', 200)
        : server.requestsResponse();
    final requests = await _open(tester, server, GlobalKey<NavigatorState>());
    server.pending.add(_request(8, 'Recovered client'));
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    expect(requests.loading, false);
    expect(find.byType(Dialog), findsNothing);
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    expect(find.text('Recovered client'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'already known requests are not shown again when opening the home',
    (tester) async {
      final server = _RequestsServer()
        ..pending.add(_request(8, 'Existing client'));
      await _open(tester, server, GlobalKey<NavigatorState>());
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(server.lookups, 2);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
