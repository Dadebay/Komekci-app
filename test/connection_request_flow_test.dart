import 'dart:async';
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
import 'package:komekci/data/models/api/client_models.dart';
import 'package:komekci/data/models/api/master_models.dart';
import 'package:komekci/data/repositories/client_repository.dart';
import 'package:komekci/data/repositories/master_repository.dart';
import 'package:komekci/features/booking/application/client_masters_provider.dart';
import 'package:komekci/features/customers/application/customer_provider.dart';
import 'package:komekci/features/requests/application/connection_requests_provider.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

Map<String, dynamic> _connection({Object active = false}) => {
  'id': 8,
  'status': 'pending',
  'active': active,
  'master': {'id': 4, 'name': 'Serdar', 'nickname': 'serdar'},
};

final _request = ConnectionRequest(
  id: 8,
  requestedAt: DateTime(2026, 11, 28),
  clientName: 'Suleyman',
);

Map<String, dynamic> get _pendingRequest => {
  'id': 8,
  'requested_at': '2026-11-28 19:00:00',
  'client': {'name': 'Suleyman'},
};

http.Response _data(Object? data, [int status = 200]) =>
    http.Response(jsonEncode({'data': data}), status);

http.Response _failed([int status = 500]) => http.Response(
  jsonEncode({'error': 'ERROR', 'message': 'Could not save request'}),
  status,
);

ApiClient _api(FutureOr<http.Response> Function(http.Request) handler) {
  final api = ApiClient(
    baseUrl: 'https://example.test/api',
    tokenStore: MemoryTokenStore(),
    client: MockClient((request) async => handler(request)),
  );
  addTearDown(api.close);
  return api;
}

Future<ConnectionRequestsProvider> _openDialog(
  WidgetTester tester,
  ApiClient api,
) async {
  final repository = MasterRepository(api);
  final requests = ConnectionRequestsProvider(repository);
  await requests.load();
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => LanguageProvider()),
        ChangeNotifierProvider.value(value: requests),
        ChangeNotifierProvider(create: (_) => CustomerProvider(repository)),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  showNewConnectionRequestDialog(context, [_request]),
              child: const Text('Open request'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open request'));
  await tester.pumpAndSettle();
  addTearDown(requests.dispose);
  return requests;
}

void main() {
  test(
    'an older connection refresh cannot erase a newly sent request',
    () async {
      final old = Completer<http.Response>();
      final provider = ClientMastersProvider(
        ClientRepository(
          _api((request) {
            if (request.method == 'GET') return old.future;
            return _data(_connection(), 201);
          }),
        ),
      );
      addTearDown(provider.dispose);
      final refresh = provider.load();
      await provider.connect(4);
      old.complete(_data([]));
      await refresh;
      expect(provider.pending.single.master.id, 4);
      expect(provider.loadRevision, 0);
      expect(provider.loading, false);
    },
  );

  for (final active in [false, true, 0, 1, '0', '1']) {
    test(
      'connection response accepts active=$active (${active.runtimeType})',
      () async {
        final calls = <String>[];
        final repository = ClientRepository(
          _api((request) {
            calls.add(request.method);
            return _data(_connection(active: active), 201);
          }),
        );
        final saved = await repository.connect(4);
        expect(saved.id, 8);
        expect(saved.active, active == true || active == 1 || active == '1');
        expect(calls, ['POST']);
      },
    );
  }

  for (final reply in [
    'server error',
    'lost response',
    'incomplete response',
    'already pending',
  ]) {
    test(
      'connect confirms a saved request after $reply without reposting',
      () async {
        final calls = <String>[];
        final repository = ClientRepository(
          _api((request) {
            calls.add('${request.method} ${request.url.path}');
            if (request.method == 'GET') return _data([_connection()]);
            return switch (reply) {
              'server error' => _failed(),
              'lost response' => throw http.ClientException('Response lost'),
              'already pending' => http.Response(
                '{"error":"REQUEST_PENDING"}',
                409,
              ),
              _ => _data({'status': 'pending'}, 201),
            };
          }),
        );
        final saved = await repository.connect(4);
        expect(saved.id, 8);
        expect(saved.status, ConnectionStatus.pending);
        expect(calls, ['POST /api/connections', 'GET /api/connections']);
      },
    );
  }

  test(
    'connect keeps a server failure when no matching saved request exists',
    () async {
      final repository = ClientRepository(
        _api(
          (request) => request.method == 'POST'
              ? _failed()
              : _data([
                  {
                    ..._connection(),
                    'master': {'id': 99},
                  },
                  {..._connection(), 'status': 'declined'},
                ]),
        ),
      );
      await expectLater(repository.connect(4), throwsA(isA<ApiException>()));
    },
  );

  test('connect does not turn forbidden access into success', () async {
    var calls = 0;
    final repository = ClientRepository(
      _api((_) {
        calls++;
        return _failed(403);
      }),
    );
    await expectLater(repository.connect(4), throwsA(isA<ApiException>()));
    expect(calls, 1);
  });

  test(
    'connect can recover a connection the master already accepted',
    () async {
      final repository = ClientRepository(
        _api(
          (request) => request.method == 'POST'
              ? http.Response('{"error":"ALREADY_CONNECTED"}', 409)
              : _data([
                  {..._connection(active: 1), 'status': 'accepted'},
                ]),
        ),
      );
      final saved = await repository.connect(4);
      expect(saved.status, ConnectionStatus.accepted);
      expect(saved.active, true);
    },
  );

  for (final action in ['accept', 'decline']) {
    test(
      'master $action confirms an already resolved request after a server error',
      () async {
        var getCalls = 0;
        var postCalls = 0;
        final provider = ConnectionRequestsProvider(
          MasterRepository(
            _api((request) {
              if (request.method == 'GET') {
                return _data(getCalls++ == 0 ? [_pendingRequest] : []);
              }
              expect(request.url.path, '/api/me/connection-requests/8/$action');
              postCalls++;
              return _failed();
            }),
          ),
        );
        addTearDown(provider.dispose);
        await provider.load();
        await (action == 'accept' ? provider.accept(8) : provider.decline(8));
        expect(provider.requests, isEmpty);
        expect(postCalls, 1);
        expect(getCalls, 2);
      },
    );
  }

  for (final confirmation in ['still pending', 'malformed', 'offline']) {
    test(
      'master acceptance remains failed when confirmation is $confirmation',
      () async {
        final repository = MasterRepository(
          _api((request) {
            if (request.method == 'POST') return _failed();
            return switch (confirmation) {
              'still pending' => _data([_pendingRequest]),
              'malformed' => _data({'message': 'Not a request list'}),
              _ => throw http.ClientException('Offline'),
            };
          }),
        );
        await expectLater(
          repository.acceptConnectionRequest(8),
          throwsA(
            isA<ApiException>().having(
              (error) => error.statusCode,
              'original status',
              500,
            ),
          ),
        );
      },
    );
  }

  test(
    'master acceptance preserves a permission error without confirmation',
    () async {
      var calls = 0;
      final repository = MasterRepository(
        _api((_) {
          calls++;
          return _failed(403);
        }),
      );
      await expectLater(
        repository.acceptConnectionRequest(8),
        throwsA(isA<ApiException>()),
      );
      expect(calls, 1);
    },
  );

  test('an older refresh cannot restore an accepted request', () async {
    final oldResponse = Completer<http.Response>();
    var getCalls = 0;
    final provider = ConnectionRequestsProvider(
      MasterRepository(
        _api((request) {
          if (request.method == 'POST') return _data({'status': 'accepted'});
          if (getCalls++ == 0) return _data([_pendingRequest]);
          return oldResponse.future;
        }),
      ),
    );
    addTearDown(provider.dispose);
    await provider.load();
    final refresh = provider.load(silent: true);
    await provider.accept(8);
    oldResponse.complete(_data([_pendingRequest]));
    await refresh;
    expect(provider.requests, isEmpty);
    expect(provider.loading, false);
  });

  testWidgets(
    'accept closes immediately while the customer list is still loading',
    (tester) async {
      final customers = Completer<http.Response>();
      final requests = await _openDialog(
        tester,
        _api((request) {
          if (request.url.path.endsWith('/clients')) return customers.future;
          if (request.method == 'POST') return _data({'status': 'accepted'});
          return _data([_pendingRequest]);
        }),
      );
      await tester.tap(find.text(AppStrings.notificationsAccept.tk));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(requests.requests, isEmpty);
      customers.complete(_data([]));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a failed accept stays open with a visible error and can be retried',
    (tester) async {
      var attempts = 0;
      await _openDialog(
        tester,
        _api((request) {
          if (request.method == 'POST') {
            return ++attempts == 1 ? _failed() : _data({'status': 'accepted'});
          }
          if (request.url.path.endsWith('/clients')) return _data([]);
          return _data([_pendingRequest]);
        }),
      );
      await tester.tap(find.text(AppStrings.notificationsAccept.tk));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.text('Could not save request'),
        ),
        findsOneWidget,
      );
      await tester.tap(find.text(AppStrings.notificationsAccept.tk));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(attempts, 2);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('accept closes after confirming a committed server error', (
    tester,
  ) async {
    var pending = true;
    final requests = await _openDialog(
      tester,
      _api((request) {
        if (request.url.path.endsWith('/clients')) return _data([]);
        if (request.method == 'POST') {
          pending = false;
          return _failed();
        }
        return _data(pending ? [_pendingRequest] : []);
      }),
    );
    await tester.tap(find.text(AppStrings.notificationsAccept.tk));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(requests.requests, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'sending a saved request opens confirmation instead of a false error',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final api = _api((request) {
        if (request.url.path.endsWith('/lookup')) {
          return _data([_connection()['master']]);
        }
        if (request.method == 'POST') return _failed();
        return _data([_connection(active: 0)]);
      });
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => LanguageProvider()),
            ChangeNotifierProvider(
              create: (_) => ClientMastersProvider(ClientRepository(api)),
            ),
          ],
          child: const MaterialApp(home: ConnectMasterScreen()),
        ),
      );
      await tester.enterText(find.byType(TextField), 'serdar');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      final connect = find.text(AppStrings.authConnect.tk);
      await tester.ensureVisible(connect);
      await tester.pumpAndSettle();
      await tester.tap(connect);
      await tester.pumpAndSettle();
      expect(find.byType(RequestPendingScreen), findsOneWidget);
      expect(find.text('Could not save request'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
