import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../data/models/api/user_models.dart';
import '../data/support_chat_repository.dart';

class SupportUnreadProvider extends ChangeNotifier {
  SupportUnreadProvider(this.repository);
  final SupportChatRepository repository;
  Timer? _timer;
  String? _accountKey;
  int count = 0;

  void onSession(Me? me) {
    final key = me == null ? null : '${me.role.name}:${me.id}';
    if (key == _accountKey) return;
    _timer?.cancel();
    _accountKey = key;
    count = 0;
    notifyListeners();
    if (me == null) return;
    unawaited(refresh());
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => refresh());
  }

  Future<void> refresh() async {
    final accountKey = _accountKey;
    if (accountKey == null) return;
    try {
      final next = await repository.unreadCount();
      if (accountKey != _accountKey || next == count) return;
      count = next;
      notifyListeners();
    } catch (_) {
      // The home screen stays usable while offline.
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
