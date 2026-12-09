import '../../core/network/api_client.dart';
import '../../core/network/api_exception.dart';
import '../models/api/client_models.dart';
import '../models/api/json_helpers.dart';
import '../models/api/user_models.dart';

/// Client-side endpoints: finding and connecting to masters, availability,
/// and the client's own appointments.
class ClientRepository {
  ClientRepository(this._api);
  final ApiClient _api;

  // ---- masters & connections -------------------------------------------

  /// Exact nickname or phone match. Null for a query under 3 characters.
  /// 404 `MASTER_NOT_FOUND` is thrown when nothing matches.
  Future<MasterBrief?> lookupMaster(String query) async {
    final data = unwrapData(
      await _api.get('/masters/lookup', query: {'q': query}),
    );
    return data is Map<String, dynamic> ? MasterBrief.fromJson(data) : null;
  }

  /// Prefix search requires backend support for `partial=1`. Also accepts
  /// the legacy single-object response until that backend change is deployed.
  Future<List<MasterBrief>> searchMasters(String query) async {
    final data = unwrapData(
      await _api.get(
        '/masters/lookup',
        query: {'q': query, 'partial': 1, 'limit': 10},
        offlineFallback: false,
      ),
    );
    if (data is Map<String, dynamic>) return [MasterBrief.fromJson(data)];
    return [
      if (data is List)
        for (final item in data)
          if (item is Map<String, dynamic>) MasterBrief.fromJson(item),
    ];
  }

  Future<ClientConnection> connect(int masterId) async {
    try {
      final data = asMap(
        unwrapData(
          await _api.post('/connections', json: {'master_id': masterId}),
        ),
      );
      final connection = _savedConnection(data, masterId);
      if (connection == null) {
        throw const FormatException('Incomplete connection response');
      }
      return connection;
    } catch (error) {
      // A failed response can arrive after the request has been saved (for
      // example, when broadcasting fails). Confirm it instead of reposting.
      if (error is ApiException) {
        if (error.statusCode == 401 ||
            error.statusCode == 403 ||
            (!error.isNetwork &&
                error.statusCode < 500 &&
                error.code != ApiErrors.alreadyConnected &&
                error.code != ApiErrors.requestPending)) {
          rethrow;
        }
      } else if (error is! FormatException && error is! TypeError) {
        rethrow;
      }
      try {
        final data = unwrapData(
          await _api.get('/connections', offlineFallback: false),
        );
        for (final item in asMapList(data)) {
          final connection = _savedConnection(item, masterId);
          if (connection != null) return connection;
        }
      } catch (_) {
        // Keep the original error if the saved state cannot be confirmed.
      }
      rethrow;
    }
  }

  ClientConnection? _savedConnection(Map<String, dynamic> data, int masterId) {
    if (data['status'] != 'pending' && data['status'] != 'accepted') {
      return null;
    }
    final connection = ClientConnection.fromJson(data);
    return connection.id > 0 && connection.master.id == masterId
        ? connection
        : null;
  }

  Future<List<ClientConnection>> connections() async {
    final data = unwrapData(
      await _api.get('/connections', offlineFallback: false),
    );
    if (data is! List) {
      throw ApiException.fromBody(502, null);
    }
    final connections = <ClientConnection>[];
    for (final item in data) {
      if (item is! Map<String, dynamic> ||
          !ConnectionStatus.values.any(
            (status) => status.name == item['status'],
          )) {
        throw ApiException.fromBody(502, null);
      }
      final connection = ClientConnection.fromJson(item);
      if (connection.id <= 0 || connection.master.id <= 0) {
        throw ApiException.fromBody(502, null);
      }
      connections.add(connection);
    }
    return connections;
  }

  Future<void> setActiveConnection(int id) async {
    await _api.patch('/connections/$id/active');
  }

  Future<void> removeConnection(int id) async {
    await _api.delete('/connections/$id');
  }

  /// Only for an accepted connection (403 `NOT_CONNECTED` otherwise).
  Future<MasterProfile> master(int id) async =>
      MasterProfile.fromJson(asMap(unwrapData(await _api.get('/masters/$id'))));

  Future<MasterServices> masterServices(int id) async =>
      MasterServices.fromJson(asMap(await _api.get('/masters/$id/services')));

  /// One day via [date], or a range up to 31 days via [from] and [to].
  Future<Availability> availability(
    int masterId, {
    required int serviceId,
    DateTime? date,
    DateTime? from,
    DateTime? to,
  }) async => Availability.fromJson(
    asMap(
      await _api.get(
        '/masters/$masterId/availability',
        query: {
          'service_id': serviceId,
          'date': date == null ? null : formatApiDate(date),
          'from': from == null ? null : formatApiDate(from),
          'to': to == null ? null : formatApiDate(to),
        },
      ),
    ),
  );

  // ---- appointments -----------------------------------------------------

  /// [scope]: `upcoming` (default) or `history`.
  Future<ApiPage<ClientAppointment>> appointments({
    String scope = 'upcoming',
    int? masterId,
    String? status,
    String? cursor,
  }) async => ApiPage.fromJson(
    await _api.get(
      '/appointments',
      query: {
        'scope': scope,
        'master_id': masterId,
        'status': status,
        'cursor': cursor,
      },
    ),
    ClientAppointment.fromJson,
  );

  /// [idempotencyKey] makes a retry safe: the same key never books twice.
  Future<ClientAppointment> book({
    required int serviceId,
    required DateTime startsAt,
    String? note,
    bool waitlistEarlier = false,
    String? idempotencyKey,
  }) async {
    final body = await _api.post(
      '/appointments',
      json: {
        'service_id': serviceId,
        'starts_at': formatApiDateTime(startsAt),
        if (note != null && note.isNotEmpty) 'note': note,
        'waitlist_earlier': waitlistEarlier,
      },
      headers: idempotencyKey == null
          ? null
          : {'Idempotency-Key': idempotencyKey},
    );
    return ClientAppointment.fromJson(asMap(unwrapData(body)));
  }

  Future<void> moveAppointment(int id, DateTime startsAt) async {
    await _api.patch(
      '/appointments/$id/move',
      json: {'starts_at': formatApiDateTime(startsAt)},
    );
  }

  Future<void> cancelAppointment(int id) async {
    await _api.post('/appointments/$id/cancel');
  }

  /// [minutes] is 5 or 10.
  Future<void> reportLate(int id, int minutes) async {
    await _api.post('/appointments/$id/late', json: {'minutes': minutes});
  }

  /// Without [startsAt] the server looks for the same time in the coming
  /// days; a clash throws `SLOT_TAKEN` carrying `suggested_slots`.
  Future<ClientAppointment> rebook(int id, {DateTime? startsAt}) async {
    final body = await _api.post(
      '/appointments/$id/rebook',
      json: startsAt == null
          ? null
          : {'starts_at': formatApiDateTime(startsAt)},
    );
    return ClientAppointment.fromJson(asMap(unwrapData(body)));
  }

  // ---- waitlist ---------------------------------------------------------

  /// Offers currently held for this client.
  Future<List<WaitlistOffer>> waitlistOffers() async {
    final body = unwrapData(await _api.get('/waitlist/offers'));
    return [
      for (final item in body is List ? body : const [])
        WaitlistOffer.fromJson(asMap(item)),
    ];
  }

  /// Throws `OFFER_EXPIRED` (422) when the offer ran out or the slot is taken.
  Future<void> acceptWaitlistOffer(int id) async {
    await _api.post('/waitlist/$id/accept');
  }

  Future<void> declineWaitlistOffer(int id) async {
    await _api.post('/waitlist/$id/decline');
  }
}
