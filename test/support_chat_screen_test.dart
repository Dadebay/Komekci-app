import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:komekci/core/localization/language_provider.dart';
import 'package:komekci/core/localization/app_strings.dart';
import 'package:komekci/core/network/api_client.dart';
import 'package:komekci/core/network/token_store.dart';
import 'package:komekci/features/chat/application/support_unread_provider.dart';
import 'package:komekci/features/chat/data/support_chat_repository.dart';
import 'package:komekci/features/chat/presentation/support_chat_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

void main() {
  testWidgets('support screen opens and sends text on a compact phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final api = ApiClient(
      baseUrl: 'https://example.test/api',
      tokenStore: MemoryTokenStore(),
      client: MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/conversation') && request.method == 'GET') {
          return http.Response(
            '{"success":true,"data":{"id":50,"unread_count":0,"support_online":true,"status":"open"}}',
            200,
          );
        }
        if (path.endsWith('/messages') && request.method == 'GET') {
          return http.Response(
            '{"success":true,"data":[],"meta":{"has_more":false,"next_cursor":null}}',
            200,
          );
        }
        if (path.endsWith('/messages') && request.method == 'POST') {
          return http.Response(
            '{"success":true,"data":{"id":1,"sender_type":"client","message_type":"text","body":"Hello","status":"sent","attachments":[],"created_at":"2026-11-20T19:41:00+00:00"}}',
            201,
          );
        }
        if (path.endsWith('/presence') || path.endsWith('/typing')) {
          return http.Response('', 204);
        }
        if (path.endsWith('/unread-count')) {
          return http.Response(
            '{"success":true,"data":{"unread_count":0}}',
            200,
          );
        }
        return http.Response('{"error":"NOT_FOUND"}', 404);
      }),
    );
    await api.saveSession(
      const AuthTokens(access: 'access', refresh: 'refresh'),
    );
    final repo = SupportChatRepository(api);
    addTearDown(api.close);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => LanguageProvider()),
          Provider<ApiClient>.value(value: api),
          Provider<SupportChatRepository>.value(value: repo),
          ChangeNotifierProvider(create: (_) => SupportUnreadProvider(repo)),
        ],
        child: const MaterialApp(home: SupportChatScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Size nähili kömek edip bileris?'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Hello');
    await tester.tap(
      find.byTooltip(AppStrings.chatSend.select(AppLanguage.tk)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Hello'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('admin message time is shown in Aşgabat time', (tester) async {
    final api = ApiClient(
      baseUrl: 'https://example.test/api',
      tokenStore: MemoryTokenStore(),
      client: MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/conversation')) {
          return http.Response(
            '{"success":true,"data":{"id":50,"unread_count":1,"support_online":true,"status":"open"}}',
            200,
          );
        }
        if (path.endsWith('/messages')) {
          return http.Response(
            '{"success":true,"data":[{"id":88,"sender_type":"admin","message_type":"text","body":"Hello","status":"sent","attachments":[],"created_at":"2026-11-20T19:40:00+00:00"}],"meta":{"has_more":false}}',
            200,
          );
        }
        if (path.endsWith('/unread-count')) {
          return http.Response(
            '{"success":true,"data":{"unread_count":0}}',
            200,
          );
        }
        if (path.endsWith('/presence') || path.endsWith('/read')) {
          return http.Response('', 204);
        }
        return http.Response('{"error":"NOT_FOUND"}', 404);
      }),
    );
    await api.saveSession(
      const AuthTokens(access: 'access', refresh: 'refresh'),
    );
    final repo = SupportChatRepository(api);
    addTearDown(api.close);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => LanguageProvider()),
          Provider<ApiClient>.value(value: api),
          Provider<SupportChatRepository>.value(value: repo),
          ChangeNotifierProvider(create: (_) => SupportUnreadProvider(repo)),
        ],
        child: const MaterialApp(home: SupportChatScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Hello'), findsOneWidget);
    expect(find.text('00:40'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
