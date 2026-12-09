import 'dart:io';

import 'package:uuid/uuid.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';

const _root = '/v1/chat';

Map<String, dynamic> _map(Object? value) =>
    value is Map<String, dynamic> ? value : <String, dynamic>{};

int _int(Object? value) => switch (value) {
  int n => n,
  String s => int.tryParse(s) ?? 0,
  _ => 0,
};

final _timeHasOffset = RegExp(r'(Z|[+-]\d\d:?\d\d)$');

DateTime? _serverInstant(Object? value) {
  if (value is! String || value.isEmpty) return null;
  // The API uses Asia/Ashgabat for timestamps without an explicit offset.
  final iso = _timeHasOffset.hasMatch(value) ? value : '$value+05:00';
  return DateTime.tryParse(iso)?.toUtc();
}

class SupportConversation {
  const SupportConversation({
    required this.id,
    required this.unreadCount,
    required this.supportOnline,
    required this.status,
    this.realtimeUrl,
  });

  factory SupportConversation.fromJson(Map<String, dynamic> json) =>
      SupportConversation(
        id: _int(json['id']),
        unreadCount: _int(json['unread_count']),
        supportOnline: json['support_online'] == true,
        status: '${json['status'] ?? 'open'}',
        realtimeUrl: _realtimeUrl(json['realtime']),
      );

  final int id;
  final int unreadCount;
  final bool supportOnline;
  final String status;
  final Uri? realtimeUrl;

  static Uri? _realtimeUrl(Object? value) {
    final raw = _map(value)['websocket_url'];
    if (raw is! String) return null;
    final uri = Uri.tryParse(raw);
    return uri != null &&
            (uri.scheme == 'wss' || uri.scheme == 'ws') &&
            uri.host.isNotEmpty &&
            uri.userInfo.isEmpty
        ? uri
        : null;
  }
}

class SupportAttachment {
  const SupportAttachment({
    required this.id,
    required this.kind,
    required this.name,
    required this.url,
    this.thumbnailUrl,
    this.audioUrl,
    this.duration,
    this.mimeType,
  });

  factory SupportAttachment.fromJson(Map<String, dynamic> json) =>
      SupportAttachment(
        id: _int(json['id']),
        kind: '${json['kind'] ?? 'file'}',
        name: '${json['original_filename'] ?? ''}',
        url: '${json['url'] ?? ''}',
        thumbnailUrl: json['thumbnail_url'] as String?,
        audioUrl: json['audio_url'] as String?,
        duration: json['duration'] is num
            ? (json['duration'] as num).toDouble()
            : null,
        mimeType: json['mime_type'] as String?,
      );

  final int id;
  final String kind;
  final String name;
  final String url;
  final String? thumbnailUrl;
  final String? audioUrl;
  final double? duration;
  final String? mimeType;
}

class SupportMessage {
  const SupportMessage({
    required this.id,
    required this.senderType,
    required this.type,
    required this.status,
    required this.createdAt,
    required this.attachments,
    this.body,
    this.replyToId,
    this.reply,
    this.deletedAt,
    this.editedAt,
    this.clientMessageId,
    this.metadata,
  });

  factory SupportMessage.fromJson(Map<String, dynamic> json) => SupportMessage(
    id: _int(json['id']),
    senderType: '${json['sender_type'] ?? ''}',
    type: '${json['message_type'] ?? 'text'}',
    status: '${json['status'] ?? 'sent'}',
    createdAt: _serverInstant(json['created_at']) ?? DateTime.now().toUtc(),
    attachments: [
      for (final raw
          in json['attachments'] is List
              ? json['attachments'] as List
              : const [])
        SupportAttachment.fromJson(_map(raw)),
    ],
    body: json['body'] as String?,
    replyToId: json['reply_to_id'] == null ? null : _int(json['reply_to_id']),
    reply: json['reply'] == null ? null : _map(json['reply']),
    deletedAt: _serverInstant(json['deleted_at']),
    editedAt: _serverInstant(json['edited_at']),
    clientMessageId: json['client_message_id'] as String?,
    metadata: json['metadata'] == null ? null : _map(json['metadata']),
  );

  final int id;
  final String senderType;
  final String type;
  final String status;
  final DateTime createdAt;
  final List<SupportAttachment> attachments;
  final String? body;
  final int? replyToId;
  final Map<String, dynamic>? reply;
  final DateTime? deletedAt;
  final DateTime? editedAt;
  final String? clientMessageId;
  final Map<String, dynamic>? metadata;

  bool get isMine => senderType != 'admin';
  bool get canEdit =>
      isMine &&
      type == 'text' &&
      deletedAt == null &&
      DateTime.now().difference(createdAt) < const Duration(minutes: 15);
}

class SupportMessagePage {
  const SupportMessagePage(this.messages, this.hasMore, this.nextCursor);
  final List<SupportMessage> messages;
  final bool hasMore;
  final int? nextCursor;
}

class SupportChatRepository {
  const SupportChatRepository(this.api);
  final ApiClient api;

  Map<String, dynamic> _data(Object? response) => _map(_map(response)['data']);

  Future<int> unreadCount() async => _int(
    _data(
      await api.get('$_root/unread-count', offlineFallback: false),
    )['unread_count'],
  );

  Future<SupportConversation> conversation() async {
    try {
      return SupportConversation.fromJson(
        _data(await api.get('$_root/conversation', offlineFallback: false)),
      );
    } on ApiException catch (error) {
      if (error.statusCode != 404) rethrow;
      return SupportConversation.fromJson(
        _data(await api.post('$_root/conversation')),
      );
    }
  }

  Future<SupportMessagePage> messages(
    int conversationId, {
    int? beforeId,
    int? afterId,
  }) async {
    final response = _map(
      await api.get(
        '$_root/conversation/$conversationId/messages',
        query: {'limit': 30, 'before_id': beforeId, 'after_id': afterId},
        offlineFallback: false,
      ),
    );
    final raw = response['data'] is List ? response['data'] as List : const [];
    final meta = _map(response['meta']);
    return SupportMessagePage(
      [for (final item in raw) SupportMessage.fromJson(_map(item))],
      meta['has_more'] == true,
      meta['next_cursor'] == null ? null : _int(meta['next_cursor']),
    );
  }

  Future<SupportMessage> sendText(
    int conversationId,
    String body, {
    int? replyToId,
    required String clientMessageId,
  }) async => SupportMessage.fromJson(
    _data(
      await api.post(
        '$_root/conversation/$conversationId/messages',
        json: {
          'client_message_id': clientMessageId,
          'message_type': 'text',
          'body': body,
          'reply_to_id': replyToId,
        },
      ),
    ),
  );

  Future<SupportAttachment> upload(String kind, File file) async =>
      SupportAttachment.fromJson(
        _data(
          await api.request(
            'POST',
            '$_root/attachments',
            multipart: MultipartBody(
              fields: [MapEntry('kind', kind)],
              files: [UploadFile('file', file.path, compress: false)],
            ),
          ),
        ),
      );

  Future<SupportMessage> sendAttachment(
    int conversationId,
    String kind,
    int attachmentId, {
    int? replyToId,
    required String clientMessageId,
  }) async => SupportMessage.fromJson(
    _data(
      await api.post(
        '$_root/conversation/$conversationId/messages',
        json: {
          'client_message_id': clientMessageId,
          'message_type': kind,
          'attachment_ids': [attachmentId],
          'reply_to_id': replyToId,
        },
      ),
    ),
  );

  Future<void> read(int conversationId, int messageId) async => api.post(
    '$_root/conversation/$conversationId/read',
    json: {'message_id': messageId},
  );

  Future<void> delivered(int conversationId, int messageId) async => api.post(
    '$_root/conversation/$conversationId/messages/$messageId/delivered',
  );

  Future<SupportMessage> edit(
    int conversationId,
    int messageId,
    String body,
  ) async => SupportMessage.fromJson(
    _data(
      await api.patch(
        '$_root/conversation/$conversationId/messages/$messageId',
        json: {'body': body},
      ),
    ),
  );

  Future<SupportMessage> delete(int conversationId, int messageId) async =>
      SupportMessage.fromJson(
        _data(
          await api.delete(
            '$_root/conversation/$conversationId/messages/$messageId',
          ),
        ),
      );

  Future<void> typing(int conversationId, bool started) async => api.post(
    '$_root/conversation/$conversationId/typing',
    json: {'state': started ? 'started' : 'stopped'},
  );

  Future<void> presence(bool online) async =>
      api.post('$_root/presence', json: {'online': online});

  Future<String> authorizeChannel(String socketId, String channelName) async {
    final response = _map(
      await api.post(
        '/v1/broadcasting/auth',
        json: {'socket_id': socketId, 'channel_name': channelName},
      ),
    );
    return '${response['auth'] ?? ''}';
  }

  String get newMessageId => const Uuid().v4();
}
