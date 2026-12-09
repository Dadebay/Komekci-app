import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'support_chat_repository.dart';

typedef SupportChatSocketFactory =
    SupportChatSocket Function(
      SupportChatRepository repository,
      int conversationId,
      void Function(String event, Map<String, dynamic> data) onEvent,
      void Function() onConnected, {
      Uri? url,
      void Function()? onDisconnected,
    });

/// Reverb speaks the Pusher wire protocol. Prefer the public WebSocket URL
/// from the conversation response; build configuration is a legacy fallback.
class SupportChatSocket {
  SupportChatSocket(
    this.repository,
    this.conversationId,
    this.onEvent,
    this.onConnected, {
    this.url,
    this.onDisconnected,
    this.channelFactory = WebSocketChannel.connect,
  });

  static const appKey = String.fromEnvironment('REVERB_APP_KEY');
  final SupportChatRepository repository;
  final int conversationId;
  final void Function(String event, Map<String, dynamic> data) onEvent;
  final void Function() onConnected;
  final void Function()? onDisconnected;
  final Uri? url;
  final WebSocketChannel Function(Uri) channelFactory;
  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _subscription;
  Timer? _reconnect;
  Timer? _subscriptionTimeout;
  Timer? _activityTimer;
  Timer? _pongTimer;
  Duration _activityTimeout = const Duration(seconds: 120);
  bool _closed = false;

  bool get configured => url != null || appKey.isNotEmpty;

  String get _channelName => 'private-chat.conversation.$conversationId';

  void _log(String message) {
    if (kDebugMode) debugPrint('\x1B[35m[chat-ws]\x1B[0m $message');
  }

  void connect() {
    if (!configured) {
      _log(
        'not configured: conversation has no realtime.websocket_url and '
        'REVERB_APP_KEY is empty -> typing/live events disabled',
      );
    }
    if (!configured || _closed || _channel != null) return;
    unawaited(_connect());
  }

  Future<void> _connect() async {
    try {
      final uri =
          url ??
          Uri.parse(
            'wss://komekchi.brandsforlesstm.com/app/$appKey'
            '?protocol=7&client=flutter&version=1.0&flash=false',
          );
      _log('connecting $uri');
      final channel = channelFactory(uri);
      _channel = channel;
      await channel.ready.timeout(const Duration(seconds: 10));
      if (_closed || channel != _channel) return;
      _subscription = channel.stream.listen(
        (raw) => _handle(raw, channel),
        onError: (_) => _scheduleReconnect(channel),
        onDone: () => _scheduleReconnect(channel),
        cancelOnError: true,
      );
      _subscriptionTimeout = Timer(
        const Duration(seconds: 10),
        () => _scheduleReconnect(channel),
      );
    } catch (error) {
      _log('connect failed: $error');
      _scheduleReconnect();
    }
  }

  Future<void> _handle(dynamic raw, WebSocketChannel channel) async {
    if (_closed || channel != _channel || raw is! String) return;
    try {
      final packet = jsonDecode(raw) as Map<String, dynamic>;
      final event = '${packet['event'] ?? ''}';
      final data = packet['data'] is String
          ? jsonDecode(packet['data'] as String)
          : packet['data'];
      _log('event $event channel=${packet['channel'] ?? '-'}');
      if (event == 'pusher:connection_established') {
        final socketId = (data as Map<String, dynamic>)['socket_id'] as String;
        final timeout = data['activity_timeout'];
        if (timeout is num && timeout > 0) {
          _activityTimeout = Duration(seconds: timeout.toInt().clamp(1, 120));
        }
        final String auth;
        try {
          auth = await repository.authorizeChannel(socketId, _channelName);
        } catch (error) {
          _log('channel auth failed: $error');
          _scheduleReconnect(channel);
          return;
        }
        if (_closed || channel != _channel) return;
        if (auth.isEmpty) {
          _log('channel auth returned empty signature');
          _scheduleReconnect(channel);
          return;
        }
        channel.sink.add(
          jsonEncode({
            'event': 'pusher:subscribe',
            'data': {'channel': _channelName, 'auth': auth},
          }),
        );
      } else if (event == 'pusher_internal:subscription_succeeded') {
        if (packet['channel'] != _channelName) return;
        _subscriptionTimeout?.cancel();
        _log('subscribed to $_channelName');
        onConnected();
      } else if (event == 'pusher:ping') {
        channel.sink.add(jsonEncode({'event': 'pusher:pong', 'data': {}}));
      } else if (event == 'pusher:error' ||
          event == 'pusher:subscription_error' ||
          event == 'pusher_internal:subscription_error') {
        _log('server error: ${packet['data']}');
        _scheduleReconnect(channel);
        return;
      } else if (data is Map<String, dynamic> &&
          packet['channel'] == _channelName &&
          !event.startsWith('pusher:')) {
        // Laravel can broadcast either a short alias or App\\Events\\EventName.
        onEvent(event.split('\\').last, data);
      }
      _resetHeartbeat(channel);
    } catch (_) {
      // Malformed/unknown events should not take down the REST conversation.
    }
  }

  void _resetHeartbeat(WebSocketChannel channel) {
    _pongTimer?.cancel();
    _activityTimer?.cancel();
    _activityTimer = Timer(_activityTimeout, () {
      if (_closed || channel != _channel) return;
      channel.sink.add(jsonEncode({'event': 'pusher:ping', 'data': {}}));
      _pongTimer = Timer(
        const Duration(seconds: 30),
        () => _scheduleReconnect(channel),
      );
    });
  }

  void _scheduleReconnect([WebSocketChannel? source]) {
    if (_closed || (source != null && source != _channel)) return;
    _subscriptionTimeout?.cancel();
    _activityTimer?.cancel();
    _pongTimer?.cancel();
    final channel = _channel;
    _channel = null;
    _subscription?.cancel();
    _subscription = null;
    channel?.sink.close();
    onDisconnected?.call();
    _reconnect?.cancel();
    _reconnect = Timer(const Duration(seconds: 2), connect);
  }

  void close() {
    _closed = true;
    _reconnect?.cancel();
    _subscriptionTimeout?.cancel();
    _activityTimer?.cancel();
    _pongTimer?.cancel();
    _subscription?.cancel();
    _channel?.sink.close();
    _channel = null;
  }
}
