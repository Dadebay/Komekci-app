part of 'master_repository.dart';

/// Everything under `/me/...` that only a master may call, except billing.
class MasterRepository {
  MasterRepository(this._api);
  final ApiClient _api;

  // ---- profile ----------------------------------------------------------

  Future<MasterProfile> profile() async =>
      MasterProfile.fromJson(asMap(unwrapData(await _api.get('/me/profile'))));

  /// Name, nickname and avatar live on `PATCH /me`, not here.
  Future<MasterProfile> updateProfile({
    String? address,
    String? description,
    String? instagramUrl,
    String? tiktokUrl,
    List<String>? otherLinks,
    String? bannerPath,
  }) async {
    final Object? body;
    if (bannerPath != null) {
      body = await _api.request(
        'PATCH',
        '/me/profile',
        multipart: MultipartBody(
          fields: [
            if (address != null) MapEntry('address', address),
            if (description != null) MapEntry('description', description),
            if (instagramUrl != null) MapEntry('instagram_url', instagramUrl),
            if (tiktokUrl != null) MapEntry('tiktok_url', tiktokUrl),
            if (otherLinks != null)
              for (final l in otherLinks) MapEntry('other_links[]', l),
          ],
          files: [UploadFile('banner', bannerPath)],
        ),
      );
    } else {
      body = await _api.patch(
        '/me/profile',
        json: {
          'address': ?address,
          'description': ?description,
          'instagram_url': ?instagramUrl,
          'tiktok_url': ?tiktokUrl,
          'other_links': ?otherLinks,
        },
      );
    }
    return MasterProfile.fromJson(asMap(unwrapData(body)));
  }

  // ---- services ---------------------------------------------------------

  Future<List<ApiService>> services() async => [
    for (final s in asMapList(unwrapData(await _api.get('/me/services'))))
      ApiService.fromJson(s),
  ];

  /// [photoPath] is required by the server on creation.
  Future<ApiService> createService({
    required String name,
    required double price,
    required int durationMin,
    required String photoPath,
    String? description,
    bool? isHidden,
    int? sortOrder,
  }) async {
    final body = await _api.request(
      'POST',
      '/me/services',
      multipart: MultipartBody(
        fields: [
          MapEntry('name', name),
          MapEntry('price', _num(price)),
          MapEntry('duration_min', '$durationMin'),
          if (description != null) MapEntry('description', description),
          if (isHidden != null) MapEntry('is_hidden', isHidden ? '1' : '0'),
          if (sortOrder != null) MapEntry('sort_order', '$sortOrder'),
        ],
        files: [UploadFile('photo', photoPath)],
      ),
    );
    return ApiService.fromJson(asMap(unwrapData(body)));
  }

  Future<ApiService> updateService(
    int id, {
    String? name,
    double? price,
    int? durationMin,
    String? description,
    bool? isHidden,
    int? sortOrder,
    String? photoPath,
  }) async {
    final Object? body;
    if (photoPath != null) {
      body = await _api.request(
        'PATCH',
        '/me/services/$id',
        multipart: MultipartBody(
          fields: [
            if (name != null) MapEntry('name', name),
            if (price != null) MapEntry('price', _num(price)),
            if (durationMin != null) MapEntry('duration_min', '$durationMin'),
            if (description != null) MapEntry('description', description),
            if (isHidden != null) MapEntry('is_hidden', isHidden ? '1' : '0'),
            if (sortOrder != null) MapEntry('sort_order', '$sortOrder'),
          ],
          files: [UploadFile('photo', photoPath)],
        ),
      );
    } else {
      body = await _api.patch(
        '/me/services/$id',
        json: {
          'name': ?name,
          'price': ?price,
          'duration_min': ?durationMin,
          'description': ?description,
          'is_hidden': ?isHidden,
          'sort_order': ?sortOrder,
        },
      );
    }
    return ApiService.fromJson(asMap(unwrapData(body)));
  }

  Future<void> deleteService(int id) async {
    await _api.delete('/me/services/$id');
  }

  // ---- schedule ---------------------------------------------------------

  Future<Schedule> schedule() async =>
      Schedule.fromJson(asMap(unwrapData(await _api.get('/me/schedule'))));

  /// Replaces the whole week; [days] must hold exactly seven entries.
  Future<Schedule> saveSchedule(List<ScheduleDay> days) async {
    final body = await _api.put(
      '/me/schedule',
      json: {
        'days': [for (final d in days) d.toJson()],
      },
    );
    return Schedule.fromJson(asMap(unwrapData(body)));
  }

  Future<ScheduleOverride> addOverride({
    required DateTime date,
    required OverrideType type,
    String? startTime,
    String? endTime,
  }) async {
    final body = await _api.post(
      '/me/schedule/overrides',
      json: {
        'date': formatApiDate(date),
        'type': type == OverrideType.dayOff ? 'day_off' : 'custom_hours',
        'start_time': type == OverrideType.customHours ? startTime : null,
        'end_time': type == OverrideType.customHours ? endTime : null,
      },
    );
    return ScheduleOverride.fromJson(asMap(unwrapData(body)));
  }

  Future<void> deleteOverride(int id) async {
    await _api.delete('/me/schedule/overrides/$id');
  }

  Future<Vacation> addVacation(DateTime start, DateTime end) async {
    final body = await _api.post(
      '/me/vacations',
      json: {
        'start_date': formatApiDate(start),
        'end_date': formatApiDate(end),
      },
    );
    return Vacation.fromJson(asMap(unwrapData(body)));
  }

  Future<void> deleteVacation(int id) async {
    await _api.delete('/me/vacations/$id');
  }

  /// A private blocked interval; clients only see its effect on availability.
  Future<List<ClosedTime>> closedTimes(DateTime day) async => [
    for (final item in asMapList(
      unwrapData(
        await _api.get(
          '/me/closed-times',
          query: {'from': formatApiDate(day), 'to': formatApiDate(day)},
        ),
      ),
    ))
      ClosedTime.fromJson(item),
  ];

  Future<ClosedTime> createClosedTime({
    required DateTime start,
    required DateTime end,
    String? note,
  }) async => ClosedTime.fromJson(
    asMap(
      unwrapData(
        await _api.post(
          '/me/closed-times',
          json: {
            'starts_at': formatApiAshgabatDateTime(start),
            'ends_at': formatApiAshgabatDateTime(end),
            if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
          },
        ),
      ),
    ),
  );

  Future<void> deleteClosedTime(int id) async {
    await _api.delete('/me/closed-times/$id');
  }

  // ---- calendar & appointments -----------------------------------------

  Future<List<MasterAppointment>> calendar(
    DateTime from,
    DateTime to, {
    bool offlineFallback = true,
  }) async => [
    for (final a in asMapList(
      unwrapData(
        await _api.get(
          '/me/calendar',
          query: {'from': formatApiDate(from), 'to': formatApiDate(to)},
          offlineFallback: offlineFallback,
        ),
      ),
    ))
      MasterAppointment.fromJson(a),
  ];

  /// Manual booking for a walk-in or phone client. 403
  /// `SUBSCRIPTION_SUSPENDED` while the subscription is not active.
  Future<MasterAppointment> createAppointment({
    required String name,
    required int serviceId,
    required DateTime startsAt,
    String? phone,
  }) async {
    final body = await _api.post(
      '/me/appointments',
      json: {
        'name': name,
        if (phone != null && phone.isNotEmpty) 'phone': phone,
        'service_id': serviceId,
        'starts_at': formatApiDateTime(startsAt),
      },
    );
    return MasterAppointment.fromJson(asMap(unwrapData(body)));
  }

  Future<void> setAppointmentStatus(int id, ApiAppointmentStatus status) async {
    await _api.patch(
      '/me/appointments/$id/status',
      json: {'status': status.wire},
    );
  }

  Future<void> moveAppointment(int id, DateTime startsAt) async {
    await _api.patch(
      '/me/appointments/$id/move',
      json: {'starts_at': formatApiDateTime(startsAt)},
    );
  }

  // ---- clients ----------------------------------------------------------

  /// [sort]: `nearest` (default), `name`, `last_visit`, `visits`.
  Future<ApiPage<ClientSummary>> clients({
    String? query,
    String? sort,
    String? cursor,
  }) async => ApiPage.fromJson(
    await _api.get(
      '/me/clients',
      query: {
        'query': (query == null || query.isEmpty) ? null : query,
        'sort': sort,
        'cursor': cursor,
      },
    ),
    ClientSummary.fromJson,
  );

  Future<ClientCard> clientCard(String id) async =>
      ClientCard.fromJson(asMap(unwrapData(await _api.get('/me/clients/$id'))));

  Future<void> setClientNote(String id, String note) async {
    await _api.patch('/me/clients/$id', json: {'private_note': note});
  }

  /// Sets the master's label for this client: `new`, `regular` or `vip`.
  /// Stored on the master–client link, not on the person's profile. Returns
  /// the client in the same shape as a `GET /me/clients` row.
  Future<ClientSummary> setClientStatus(String id, String status) async =>
      ClientSummary.fromJson(
        asMap(
          unwrapData(
            await _api.patch('/me/clients/$id', json: {'status': status}),
          ),
        ),
      );

  Future<void> removeClient(String id) async {
    await _api.delete('/me/clients/$id');
  }

  // ---- connection requests ---------------------------------------------

  Future<List<ConnectionRequest>> connectionRequests() async => [
    for (final r in asMapList(
      unwrapData(await _api.get('/me/connection-requests')),
    ))
      ConnectionRequest.fromJson(r),
  ];

  Future<void> acceptConnectionRequest(int id) =>
      _answerConnectionRequest(id, 'accept');

  Future<void> declineConnectionRequest(int id) =>
      _answerConnectionRequest(id, 'decline');

  Future<void> _answerConnectionRequest(int id, String action) async {
    try {
      await _api.post('/me/connection-requests/$id/$action');
    } on ApiException catch (error) {
      if (!error.isNetwork &&
          error.statusCode < 500 &&
          error.statusCode != 404) {
        rethrow;
      }
      // A committed decision may still return an error, or another device
      // may have answered already. Only a fresh, valid list can confirm that
      // this request is no longer pending; never retry the mutation here.
      try {
        final data = unwrapData(
          await _api.get('/me/connection-requests', offlineFallback: false),
        );
        if (data is List &&
            data.every(
              (item) =>
                  item is Map<String, dynamic> &&
                  (parseIntOrNull(item['id']) ?? 0) > 0,
            ) &&
            !data.any((item) => parseIntOrNull(item['id']) == id)) {
          return;
        }
      } catch (_) {
        // The original error is more useful when confirmation also fails.
      }
      rethrow;
    }
  }

  static String _num(double v) =>
      v == v.roundToDouble() ? '${v.toInt()}' : '$v';
}
