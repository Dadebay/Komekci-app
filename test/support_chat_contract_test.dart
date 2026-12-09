import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:komekci/core/network/api_client.dart';
import 'package:komekci/core/network/token_store.dart';
import 'package:komekci/features/chat/data/support_chat_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('chat timestamps retain their instant across phone timezones', () {
    final withOffset = SupportMessage.fromJson({
      'id': 1,
      'sender_type': 'admin',
      'created_at': '2026-11-20T19:40:00+00:00',
    });
    final withoutOffset = SupportMessage.fromJson({
      'id': 2,
      'sender_type': 'admin',
      'created_at': '2026-11-21T00:40:00',
    });
    expect(withOffset.createdAt.isUtc, isTrue);
    expect(withoutOffset.createdAt, withOffset.createdAt);
  });

  test('private chat attachments cannot send Bearer tokens to other hosts', () {
    final api = ApiClient(
      baseUrl: 'https://example.test/api',
      tokenStore: MemoryTokenStore(),
    );
    addTearDown(api.close);
    expect(
      api.privateMediaUri('/api/v1/chat/attachments/21').toString(),
      'https://example.test/api/v1/chat/attachments/21',
    );
    expect(
      () => api.privateMediaUri(
        'https://other.example/api/v1/chat/attachments/21',
      ),
      throwsFormatException,
    );
    expect(
      () => api.privateMediaUri('//other.example/api/v1/chat/attachments/21'),
      throwsFormatException,
    );
  });

  test(
    'chat creates missing conversation, pages history, and sends stable id',
    () async {
      final requests = <http.Request>[];
      final api = ApiClient(
        baseUrl: 'https://example.test/api',
        tokenStore: MemoryTokenStore(),
        client: MockClient((request) async {
          requests.add(request);
          expect(request.headers['Authorization'], 'Bearer access');
          final path = request.url.path;
          if (path == '/api/v1/chat/conversation' && request.method == 'GET') {
            return http.Response('{"error":"NOT_FOUND"}', 404);
          }
          if (path == '/api/v1/chat/conversation' && request.method == 'POST') {
            return http.Response(
              '{"success":true,"data":{"id":50,"unread_count":1,"support_online":true,"status":"open"}}',
              201,
            );
          }
          if (path.endsWith('/messages') && request.method == 'GET') {
            return http.Response(
              '{"success":true,"data":[{"id":88,"sender_type":"admin","message_type":"voice","attachments":[{"id":21,"kind":"voice","audio_url":"/api/v1/chat/attachments/21","duration":11}],"created_at":"2026-11-20T19:40:00+00:00"}],"meta":{"has_more":true,"next_cursor":88}}',
              200,
            );
          }
          if (path.endsWith('/messages') && request.method == 'POST') {
            return http.Response(
              '{"success":true,"data":{"id":89,"sender_type":"client","message_type":"text","body":"Hello","status":"sent","attachments":[],"created_at":"2026-11-20T19:41:00+00:00"}}',
              201,
            );
          }
          return http.Response('{"error":"NOT_FOUND"}', 404);
        }),
      );
      await api.saveSession(
        const AuthTokens(access: 'access', refresh: 'refresh'),
      );
      final repo = SupportChatRepository(api);
      final conversation = await repo.conversation();
      expect(conversation.id, 50);
      expect(conversation.unreadCount, 1);
      expect(conversation.supportOnline, true);

      final page = await repo.messages(50, beforeId: 100);
      expect(page.messages.single.type, 'voice');
      expect(
        page.messages.single.attachments.single.audioUrl,
        '/api/v1/chat/attachments/21',
      );
      expect(page.nextCursor, 88);
      expect(page.hasMore, true);
      expect(requests[2].url.queryParameters, {
        'limit': '30',
        'before_id': '100',
      });

      await repo.sendText(
        50,
        'Hello',
        replyToId: 88,
        clientMessageId: '6f1c2d3e-4a5b-4c6d-8e7f-8091a2b3c4d5',
      );
      expect(jsonDecode(requests.last.body), {
        'client_message_id': '6f1c2d3e-4a5b-4c6d-8e7f-8091a2b3c4d5',
        'message_type': 'text',
        'body': 'Hello',
        'reply_to_id': 88,
      });
    },
  );
}
