import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:komekci/core/localization/language_provider.dart';
import 'package:komekci/core/localization/app_strings.dart';
import 'package:komekci/core/network/api_client.dart';
import 'package:komekci/features/instructions/data/instruction_repository.dart';
import 'package:komekci/features/instructions/presentation/instruction_library_screen.dart';
import 'package:komekci/features/instructions/presentation/instruction_help_fab.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

void main() {
  setUpAll(() async {
    final fonts = FontLoader('Gilroy');
    for (final name in ['Regular', 'SemiBold', 'Bold']) {
      fonts.addFont(rootBundle.load('assets/fonts/Gilroy-$name.ttf'));
    }
    await fonts.load();
  });

  for (final language in AppLanguage.values) {
    testWidgets(
      'instruction headings fit a narrow screen in ${language.name}',
      (tester) async {
        tester.view.physicalSize = const Size(320, 740);
        tester.view.devicePixelRatio = 1;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        final api = ApiClient(
          baseUrl: 'https://example.test/api',
          client: MockClient(
            (_) async => http.Response(
              '{"data":[],"meta":{"current_page":1,"last_page":1}}',
              200,
            ),
          ),
        );
        addTearDown(api.close);
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider(
                create: (_) => LanguageProvider(initialLanguage: language),
              ),
              Provider(create: (_) => InstructionRepository(api)),
            ],
            child: MaterialApp(
              theme: ThemeData(fontFamily: 'Gilroy'),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(1.3)),
                child: child!,
              ),
              home: const InstructionLibraryScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        for (final label in [
          AppStrings.guideTitle.select(language),
          AppStrings.guideVideos.select(language),
          AppStrings.guidePhotos.select(language),
        ]) {
          final paragraph = tester.renderObject<RenderParagraph>(
            find.descendant(
              of: find.text(label),
              matching: find.byType(RichText),
            ),
          );
          expect(paragraph.didExceedMaxLines, false, reason: label);
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('help button opens instructions and ordered photo steps', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final api = ApiClient(
      baseUrl: 'https://example.test/api',
      client: MockClient((request) async {
        if (request.url.path.endsWith('/photos')) {
          return http.Response(
            '{"success":true,"data":[{"id":1,"title":"Ulanmak","description":"Düşündiriş","locale":"tk"}],"meta":{"current_page":1,"last_page":1}}',
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (request.url.path.endsWith('/videos')) {
          return http.Response(
            '{"success":true,"data":[],"meta":{"current_page":1,"last_page":1}}',
            200,
          );
        }
        return http.Response(
          '{"success":true,"data":{"id":1,"title":"Ulanmak","steps":[{"id":3,"step_number":2,"title":"Second step"},{"id":2,"step_number":1,"title":"First step"}]}}',
          200,
        );
      }),
    );
    addTearDown(api.close);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => LanguageProvider()),
          Provider<InstructionRepository>(
            create: (_) => InstructionRepository(api),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(floatingActionButton: InstructionHelpFab()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(InstructionHelpFab));
    await tester.pumpAndSettle();
    expect(find.byType(InstructionLibraryScreen), findsOneWidget);
    expect(find.text('Ulanmak boýunça düşündiriş'), findsOneWidget);
    await tester.tap(find.text('Suratly düşündiriş'));
    await tester.pumpAndSettle();
    expect(find.text('Ulanmak'), findsOneWidget);
    await tester.tap(find.text('Ulanmak'));
    await tester.pumpAndSettle();
    expect(find.text('First step'), findsOneWidget);
    await tester.tap(find.text('Indiki'));
    await tester.pumpAndSettle();
    expect(find.text('Second step'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
