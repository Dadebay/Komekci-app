import 'dart:async';

import 'package:web_socket_channel/web_socket_channel.dart';

class FakeSupportSocket implements WebSocketChannel {
  final incoming = StreamController<dynamic>();
  final outgoing = <String>[];

  @override
  Future<void> get ready => Future<void>.value();
  @override
  Stream<dynamic> get stream => incoming.stream;
  @override
  late final WebSocketSink sink = _Sink(outgoing, () => incoming.close());
  @override
  String? get protocol => null;
  @override
  int? get closeCode => null;
  @override
  String? get closeReason => null;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Sink implements WebSocketSink {
  _Sink(this.messages, this.onClose);
  final List<String> messages;
  final Future<void> Function() onClose;
  @override
  void add(dynamic data) => messages.add(data as String);
  @override
  Future<void> close([int? code, String? reason]) => onClose();
  @override
  Future<void> get done => Future<void>.value();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
