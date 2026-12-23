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
import 'package:komekci/data/repositories/client_repository.dart';
import 'package:komekci/features/booking/application/client_bookings_provider.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// Opens the offer screen against a fake API holding offer 7
/// (20:00 freed, client booked at 21:00) and records every request.
Future<List<String>> _open(WidgetTester tester) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final calls = <String>[];
  final api = ApiClient(
    baseUrl: 'https://example.test/api',
    tokenStore: MemoryTokenStore(),
    client: MockClient((request) async {
      calls.add('${request.method} ${request.url.path}');
      if (request.url.path == '/api/waitlist/offers') {
        return http.Response(
          jsonEncode({
            'data': [
              {
                'id': 7,
                'appointment_id': 3,
                'starts_at': '2026-12-14T20:00:00',
                'current_starts_at': '2026-12-14T21:00:00',
                'expires_at': DateTime.now()
                    .add(const Duration(minutes: 15))
                    .toIso8601String(),
                'service_duration_min': 30,
              },
            ],
          }),
          200,
        );
      }
      return http.Response(jsonEncode({'data': []}), 200);
    }),
  );
  addTearDown(api.close);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => LanguageProvider()),
        ChangeNotifierProvider(
          create: (_) => ClientBookingsProvider(ClientRepository(api)),
        ),
      ],
      child: MaterialApp(
        theme: ThemeData(fontFamily: 'Gilroy'),
        home: const Scaffold(body: SizedBox()),
        builder: (context, child) => child!,
      ),
    ),
  );
  final navigator = tester.state<NavigatorState>(find.byType(Navigator));
  navigator.push(
    MaterialPageRoute<void>(
      builder: (_) => const EarlierSlotOfferScreen(offerId: 7),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  return calls;
}

void main() {
  setUpAll(() async {
    final fonts = FontLoader('Gilroy');
    for (final weight in ['Regular', 'SemiBold', 'Bold']) {
      fonts.addFont(rootBundle.load('assets/fonts/Gilroy-$weight.ttf'));
    }
    await fonts.load();
  });

  testWidgets('shows the freed slot, the booked tick, then asks after 5 s', (
    tester,
  ) async {
    await _open(tester);
    final tk = AppStrings.earlierSlotFreedBadge.tk;
    expect(find.text(tk), findsOneWidget);
    expect(find.text('20:00 – 20:30'), findsOneWidget);
    expect(find.text('21:00 – 21:30'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
    expect(find.text(AppStrings.earlierSlotDialogTitle.tk), findsNothing);

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/earlier_slot_showcase.png'),
    );

    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text(AppStrings.earlierSlotDialogTitle.tk), findsOneWidget);
    expect(
      find.text(AppStrings.earlierSlotDialogBody('21:00', '20:00').tk),
      findsOneWidget,
    );
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/earlier_slot_dialog.png'),
    );
  });

  testWidgets('"move" in the dialog accepts the offer', (tester) async {
    final calls = await _open(tester);
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text(AppStrings.earlierSlotMove.tk),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(calls, contains('POST /api/waitlist/7/accept'));
    expect(calls, isNot(contains('POST /api/waitlist/7/decline')));
  });

  testWidgets('"keep" in the dialog declines the offer', (tester) async {
    final calls = await _open(tester);
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text(AppStrings.earlierSlotKeep.tk),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(calls, contains('POST /api/waitlist/7/decline'));
    expect(calls, isNot(contains('POST /api/waitlist/7/accept')));
  });
}
