import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:komekci/core/localization/app_strings.dart';
import 'package:komekci/core/localization/language_provider.dart';
import 'package:komekci/core/network/api_client.dart';
import 'package:komekci/core/network/token_store.dart';
import 'package:komekci/features/chat/application/support_unread_provider.dart';
import 'package:komekci/features/chat/data/support_chat_repository.dart';
import 'package:komekci/features/chat/data/support_chat_socket.dart';
import 'package:komekci/features/chat/presentation/support_chat_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'helpers/fake_support_socket.dart';

Widget _app(
  ApiClient api, {
  SupportChatSocketFactory socketFactory = SupportChatSocket.new,
}) {
  final repo = SupportChatRepository(api);
  return MultiProvider(
    providers: [
      ChangeNotifierProvider(create: (_) => LanguageProvider()),
      Provider<ApiClient>.value(value: api),
      Provider<SupportChatRepository>.value(value: repo),
      ChangeNotifierProvider(create: (_) => SupportUnreadProvider(repo)),
    ],
    child: MaterialApp(home: SupportChatScreen(socketFactory: socketFactory)),
  );
}

Map<String, dynamic> _message(int id, String body) => {
  'id': id,
  'sender_type': 'admin',
  'message_type': 'text',
  'body': body,
  'attachments': [],
  'created_at': '2026-11-28T10:00:00Z',
};

void main() {
  testWidgets(
    'without realtime, new admin messages arrive on the next one-second poll',
    (tester) async {
      var messagesAvailable = false;
      var conversationCalls = 0;
      var messageCalls = 0;
      final api = ApiClient(
        baseUrl: 'https://example.test/api',
        tokenStore: MemoryTokenStore(),
        client: MockClient((request) async {
          if (request.url.path.endsWith('/conversation')) {
            conversationCalls++;
            return http.Response(
              '{"data":{"id":50,"support_online":true}}',
              200,
            );
          }
          if (request.method == 'GET' &&
              request.url.path.endsWith('/messages')) {
            messageCalls++;
            final after = request.url.queryParameters['after_id'];
            return http.Response(
              jsonEncode({
                'data': after == null
                    ? [_message(1, 'Welcome')]
                    : messagesAvailable
                    ? [_message(2, 'New admin reply')]
                    : [],
                'meta': {'has_more': false},
              }),
              200,
            );
          }
          return http.Response('', 204);
        }),
      );
      addTearDown(api.close);
      await tester.pumpWidget(_app(api));
      await tester.pumpAndSettle();
      expect(find.text('Welcome'), findsOneWidget);
      expect(messageCalls, 1);
      messagesAvailable = true;
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('New admin reply'), findsOneWidget);
      expect(messageCalls, 2);
      expect(conversationCalls, 1);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('runtime socket displays admin typing and messages immediately', (
    tester,
  ) async {
    final channel = FakeSupportSocket();
    var messageCalls = 0;
    final api = ApiClient(
      baseUrl: 'https://example.test/api',
      tokenStore: MemoryTokenStore(),
      client: MockClient((request) async {
        if (request.url.path.endsWith('/conversation')) {
          return http.Response(
            jsonEncode({
              'data': {
                'id': 50,
                'support_online': true,
                'realtime': {
                  'websocket_url':
                      'wss://chat.example.test/app/public-key?protocol=7',
                },
              },
            }),
            200,
          );
        }
        if (request.method == 'GET' && request.url.path.endsWith('/messages')) {
          messageCalls++;
          return http.Response('{"data":[],"meta":{"has_more":false}}', 200);
        }
        if (request.url.path.endsWith('/broadcasting/auth')) {
          return http.Response('{"auth":"public-key:signature"}', 200);
        }
        return http.Response('', 204);
      }),
    );
    addTearDown(api.close);
    await tester.pumpWidget(
      _app(
        api,
        socketFactory:
            (repo, id, onEvent, onConnected, {url, onDisconnected}) =>
                SupportChatSocket(
                  repo,
                  id,
                  onEvent,
                  onConnected,
                  url: url,
                  onDisconnected: onDisconnected,
                  channelFactory: (_) => channel,
                ),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> emit(String event, Map<String, dynamic> data) async {
      channel.incoming.add(
        jsonEncode({
          'event': event,
          'channel': 'private-chat.conversation.50',
          'data': jsonEncode(data),
        }),
      );
      await tester.pump();
      await tester.pump();
    }

    await emit('pusher:connection_established', {'socket_id': '123.456'});
    await emit('pusher_internal:subscription_succeeded', {});
    final callsBefore = messageCalls;

    await emit(r'App\Events\ChatTypingStarted', {'sender_type': 'admin'});
    expect(
      find.text(AppStrings.chatTyping.select(AppLanguage.tk)),
      findsOneWidget,
    );
    await emit(r'App\Events\ChatMessageCreated', {
      'message': _message(3, 'Instant reply'),
    });
    await tester.pumpAndSettle();
    expect(find.text('Instant reply'), findsOneWidget);
    expect(
      find.text(AppStrings.chatTyping.select(AppLanguage.tk)),
      findsNothing,
    );
    expect(messageCalls, callsBefore);

    await emit('ChatTypingStarted', {'sender_type': 'admin'});
    await emit('ChatTypingStopped', {'sender_type': 'admin'});
    expect(
      find.text(AppStrings.chatTyping.select(AppLanguage.tk)),
      findsNothing,
    );
    await emit('ChatTypingStarted', {'sender_type': 'admin'});
    await tester.pump(const Duration(seconds: 5));
    expect(
      find.text(AppStrings.chatTyping.select(AppLanguage.tk)),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
