import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:komekci/app/komekci_app.dart';
import 'package:komekci/core/localization/language_provider.dart';
import 'package:komekci/core/network/api_client.dart';
import 'package:komekci/core/network/token_store.dart';
import 'package:komekci/data/repositories/client_repository.dart';
import 'package:komekci/features/booking/application/client_masters_provider.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

Map<String, dynamic> _master(int id, String name) => {
  'id': id,
  'name': name,
  'nickname': 'master_$id',
  'accepting_bookings': true,
};

http.Response _results(Object? data) =>
    http.Response(jsonEncode({'data': data}), 200);

Future<void> _open(
  WidgetTester tester,
  Future<http.Response> Function(http.Request) onRequest,
) async {
  final api = ApiClient(
    baseUrl: 'https://example.test/api',
    tokenStore: MemoryTokenStore(),
    client: MockClient((request) {
      expect(request.method, 'GET');
      expect(request.url.path, '/api/masters/lookup');
      expect(request.url.queryParameters['partial'], '1');
      expect(request.url.queryParameters['limit'], '10');
      return onRequest(request);
    }),
  );
  addTearDown(api.close);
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
  await tester.pump();
}

void main() {
  testWidgets(
    'three characters debounce into one search with multiple results',
    (tester) async {
      final queries = <String>[];
      await _open(tester, (request) async {
        queries.add(request.url.queryParameters['q']!);
        return _results([_master(1, 'Serdar One'), _master(2, 'Serdar Two')]);
      });
      await tester.enterText(find.byType(TextField), 'se');
      await tester.pump(const Duration(milliseconds: 600));
      expect(queries, isEmpty);
      await tester.enterText(find.byType(TextField), '@SER');
      await tester.pump(const Duration(milliseconds: 200));
      await tester.enterText(find.byType(TextField), '@SERD');
      await tester.pump(const Duration(milliseconds: 399));
      expect(queries, isEmpty);
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pumpAndSettle();
      expect(queries, ['serd']);
      expect(find.text('Serdar One'), findsOneWidget);
      // ListView lazily builds cards below the fold.
      await tester.drag(find.byType(ListView).first, const Offset(0, -450));
      await tester.pumpAndSettle();
      expect(find.text('Serdar Two'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'phone prefix needs three local digits and preserves country code',
    (tester) async {
      final queries = <String>[];
      await _open(tester, (request) async {
        queries.add(request.url.queryParameters['q']!);
        return _results([]);
      });
      await tester.enterText(find.byType(TextField), '+993 ');
      await tester.pump(const Duration(milliseconds: 500));
      await tester.enterText(find.byType(TextField), '+993 71');
      await tester.pump(const Duration(milliseconds: 500));
      expect(queries, isEmpty);
      await tester.enterText(find.byType(TextField), '+993 7164');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(queries, ['+9937164']);
      expect(tester.testTextInput.isVisible, true);
      await tester.enterText(find.byType(TextField), '71645');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(queries, ['+9937164', '+99371645']);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('a slow old search never replaces newer results', (tester) async {
    final old = Completer<http.Response>();
    final latest = Completer<http.Response>();
    await _open(
      tester,
      (request) => request.url.queryParameters['q'] == 'ser'
          ? old.future
          : latest.future,
    );
    await tester.enterText(find.byType(TextField), 'ser');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.enterText(find.byType(TextField), 'serd');
    await tester.pump(const Duration(milliseconds: 400));
    latest.complete(_results([_master(2, 'Current Master')]));
    await tester.pumpAndSettle();
    expect(find.text('Current Master'), findsOneWidget);
    old.complete(_results([_master(1, 'Stale Master')]));
    await tester.pumpAndSettle();
    expect(find.text('Current Master'), findsOneWidget);
    expect(find.text('Stale Master'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'clearing during a request discards its response and cancels debounce',
    (tester) async {
      final response = Completer<http.Response>();
      var calls = 0;
      await _open(tester, (_) {
        calls++;
        return response.future;
      });
      await tester.enterText(find.byType(TextField), 'ser');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byType(IconButton).first);
      await tester.pump();
      response.complete(_results([_master(1, 'Cleared Master')]));
      await tester.pumpAndSettle();
      expect(find.text('Cleared Master'), findsNothing);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        '',
      );
      await tester.enterText(find.byType(TextField), 'serd');
      await tester.pump(const Duration(milliseconds: 200));
      await tester.enterText(find.byType(TextField), 'se');
      await tester.pump(const Duration(milliseconds: 500));
      expect(calls, 1);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'manual search cancels the scheduled search and accepts legacy replies',
    (tester) async {
      var calls = 0;
      await _open(tester, (_) async {
        calls++;
        return _results(_master(1, 'Legacy Master'));
      });
      await tester.enterText(find.byType(TextField), 'legacy');
      await tester.pump(const Duration(milliseconds: 200));
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 500));
      expect(calls, 1);
      expect(find.text('Legacy Master'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
