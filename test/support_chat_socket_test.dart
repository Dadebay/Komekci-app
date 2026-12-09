import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:komekci/core/network/api_client.dart';
import 'package:komekci/core/network/token_store.dart';
import 'package:komekci/features/chat/data/support_chat_repository.dart';
import 'package:komekci/features/chat/data/support_chat_socket.dart';

import 'helpers/fake_support_socket.dart';

void main() {
  test('conversation accepts a runtime WebSocket URL without a build key', () {
    final conversation = SupportConversation.fromJson({
      'id': 50,
      'realtime': {
        'websocket_url': 'wss://chat.example.test/app/public-key?protocol=7',
      },
    });
    expect(conversation.realtimeUrl?.host, 'chat.example.test');
    expect(conversation.realtimeUrl?.path, '/app/public-key');
    expect(SupportConversation.fromJson({'id': 50}).realtimeUrl, isNull);
    expect(
      SupportConversation.fromJson({
        'id': 50,
        'realtime': {'websocket_url': 'https://chat.example.test'},
      }).realtimeUrl,
      isNull,
    );
  });

  test(
    'socket authorizes the private conversation and handles Laravel event names',
    () async {
      final channel = FakeSupportSocket();
      final api = ApiClient(
        baseUrl: 'https://example.test/api',
        tokenStore: MemoryTokenStore(),
        client: MockClient((request) async {
          expect(request.url.path, '/api/v1/broadcasting/auth');
          expect(request.headers['Authorization'], 'Bearer a');
          expect(jsonDecode(request.body), {
            'socket_id': '123.456',
            'channel_name': 'private-chat.conversation.50',
          });
          return http.Response('{"auth":"public-key:signature"}', 200);
        }),
      );
      addTearDown(api.close);
      await api.saveSession(const AuthTokens(access: 'a', refresh: 'r'));
      var connected = 0;
      final events = <String>[];
      final socket = SupportChatSocket(
        SupportChatRepository(api),
        50,
        (event, data) => events.add(event),
        () => connected++,
        url: Uri.parse('wss://chat.example.test/app/public-key?protocol=7'),
        channelFactory: (uri) {
          expect(uri.host, 'chat.example.test');
          return channel;
        },
      );
      addTearDown(socket.close);
      expect(socket.configured, true);
      socket.connect();
      channel.incoming.add(
        jsonEncode({
          'event': 'pusher:connection_established',
          'data': jsonEncode({'socket_id': '123.456', 'activity_timeout': 30}),
        }),
      );
      await Future<void>.delayed(Duration.zero);
      expect(jsonDecode(channel.outgoing.single), {
        'event': 'pusher:subscribe',
        'data': {
          'channel': 'private-chat.conversation.50',
          'auth': 'public-key:signature',
        },
      });
      for (final packet in [
        {
          'event': 'pusher_internal:subscription_succeeded',
          'channel': 'private-chat.conversation.50',
          'data': '{}',
        },
        {
          'event': r'App\Events\ChatTypingStarted',
          'channel': 'private-chat.conversation.50',
          'data': '{"sender_type":"admin"}',
        },
        {
          'event': 'ChatTypingStopped',
          'channel': 'private-chat.conversation.50',
          'data': '{"sender_type":"admin"}',
        },
        {
          'event': 'ChatTypingStarted',
          'channel': 'private-chat.conversation.99',
          'data': '{"sender_type":"admin"}',
        },
        {'event': 'pusher:ping', 'data': '{}'},
      ]) {
        channel.incoming.add(jsonEncode(packet));
      }
      await Future<void>.delayed(Duration.zero);
      expect(connected, 1);
      expect(events, ['ChatTypingStarted', 'ChatTypingStopped']);
      expect(jsonDecode(channel.outgoing.last)['event'], 'pusher:pong');
    },
  );

  test(
    'failed private-channel authorization reports disconnection for fast polling',
    () async {
      final channel = FakeSupportSocket();
      final api = ApiClient(
        baseUrl: 'https://example.test/api',
        tokenStore: MemoryTokenStore(),
        client: MockClient(
          (_) async => http.Response('{"error":"FORBIDDEN"}', 403),
        ),
      );
      addTearDown(api.close);
      var disconnected = 0;
      final socket = SupportChatSocket(
        SupportChatRepository(api),
        50,
        (_, data) {},
        () {},
        url: Uri.parse('wss://chat.example.test/app/public-key'),
        onDisconnected: () => disconnected++,
        channelFactory: (_) => channel,
      );
      addTearDown(socket.close);
      socket.connect();
      channel.incoming.add(
        '{"event":"pusher:connection_established","data":{"socket_id":"123.456"}}',
      );
      await Future<void>.delayed(Duration.zero);
      expect(disconnected, 1);
      expect(channel.outgoing, isEmpty);
    },
  );
}
