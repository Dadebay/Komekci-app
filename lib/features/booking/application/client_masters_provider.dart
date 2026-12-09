import 'package:flutter/foundation.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/session/session_scoped.dart';
import '../../../data/models/api/client_models.dart';
import '../../../data/models/api/user_models.dart';
import '../../../data/repositories/client_repository.dart';

typedef ClientConnectionResponse = ({
  int connectionId,
  int? accountId,
  MasterBrief master,
  ConnectionStatus status,
});

/// The client's masters: pending requests and accepted connections, plus
/// nickname/phone lookup and prefix search used to find a new one.
class ClientMastersProvider extends SessionScoped {
  ClientMastersProvider(this._repository);

  final ClientRepository _repository;

  List<ClientConnection> _connections = const [];
  bool _loading = false;
  int _loadRevision = 0;
  int _mutationRevision = 0;
  ApiException? _error;
  final List<ClientConnectionResponse> _responses = [];

  List<ClientConnectionResponse> get responses => List.unmodifiable(_responses);

  ClientConnectionResponse? takeResponse() {
    if (_responses.isEmpty) return null;
    final response = _responses.removeAt(0);
    notifyListeners();
    return response;
  }

  List<ClientConnection> get connections => List.unmodifiable(_connections);
  List<ClientConnection> get accepted => [
    for (final c in _connections)
      if (c.status == ConnectionStatus.accepted) c,
  ];
  List<ClientConnection> get pending => [
    for (final c in _connections)
      if (c.status == ConnectionStatus.pending) c,
  ];

  /// The master the client books with by default.
  ClientConnection? get active {
    for (final c in accepted) {
      if (c.active) return c;
    }
    return null;
  }

  bool get loading => _loading;

  /// Advances only after a valid connection list is fetched successfully.
  int get loadRevision => _loadRevision;
  ApiException? get error => _error;

  @override
  void reset() {
    _mutationRevision++;
    _connections = const [];
    _loading = false;
    _loadRevision = 0;
    _error = null;
    _responses.clear();
  }

  @override
  Future<void> onSignedIn(Me me) async {
    if (!me.isMaster) await load();
  }

  Future<void> load() async {
    if (_loading) return;
    final accountId = sessionUserId;
    final mutationRevision = _mutationRevision;
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      final fresh = await _repository.connections();
      // A load started before sending/removing a request cannot overwrite
      // that change or make the pending screen infer a rejection.
      if (mutationRevision != _mutationRevision) return;
      // The API omits declined links. Only a known pending request can
      // produce a response; initial history and failed loads never do.
      final byId = {for (final connection in fresh) connection.id: connection};
      for (final pending in this.pending) {
        final next = byId[pending.id];
        final status = next?.status ?? ConnectionStatus.declined;
        if (status == ConnectionStatus.accepted ||
            status == ConnectionStatus.declined) {
          _responses.add((
            connectionId: pending.id,
            accountId: accountId,
            master: next?.master ?? pending.master,
            status: status,
          ));
        }
      }
      _connections = fresh;
      _loadRevision++;
    } on ApiException catch (e) {
      _error = e;
      debugPrint('Loading connections failed: $e');
    } finally {
      if (accountId == sessionUserId) {
        _loading = false;
        notifyListeners();
      }
    }
  }

  /// Exact nickname/phone match; null when [query] is too short. Throws
  /// `MASTER_NOT_FOUND` (404) when nothing matches.
  Future<MasterBrief?> lookup(String query) =>
      _repository.lookupMaster(query.trim());

  Future<List<MasterBrief>> search(String query) =>
      _repository.searchMasters(query.trim());

  Future<ClientConnection> connect(int masterId) async {
    final connection = await _repository.connect(masterId);
    _mutationRevision++;
    _connections = [
      for (final c in _connections)
        if (c.id != connection.id) c,
      connection,
    ];
    notifyListeners();
    return connection;
  }

  Future<void> setActive(int connectionId) async {
    await _repository.setActiveConnection(connectionId);
    await load();
  }

  Future<void> remove(int connectionId) async {
    await _repository.removeConnection(connectionId);
    _mutationRevision++;
    _connections = [
      for (final c in _connections)
        if (c.id != connectionId) c,
    ];
    notifyListeners();
  }
}
