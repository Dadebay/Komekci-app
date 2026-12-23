import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../../shared/utils/image_compress.dart';
import '../offline/master_offline_cache.dart';
import 'api_config.dart';
import 'api_exception.dart';
import 'api_logger.dart';
import 'token_store.dart';

/// One file in a multipart request.
class UploadFile {
  const UploadFile(this.field, this.path, {this.compress = true});
  final String field;
  final String path;
  final bool compress;
}

/// Body for `multipart/form-data` calls. Fields are a list (not a map) so
/// array fields such as `other_links[]` can repeat.
class MultipartBody {
  const MultipartBody({this.fields = const [], this.files = const []});
  final List<MapEntry<String, String>> fields;
  final List<UploadFile> files;
}

/// Thin JSON/multipart client for the KAMAT backend.
///
/// - sends `Authorization: Bearer` + `Accept: application/json`
/// - on a 401 it refreshes the token pair once (shared by concurrent calls)
///   and replays the request; if the refresh is rejected the session is
///   cleared and [onSessionExpired] fires
/// - every failure surfaces as an [ApiException]
class ApiClient {
  ApiClient({
    http.Client? client,
    TokenStore? tokenStore,
    this._offlineCache,
    this._baseUrl = apiBaseUrl,
    this.languageCode,
  }) : _client = client ?? http.Client(),
       _store = tokenStore ?? const SecureTokenStore();

  final http.Client _client;
  final TokenStore _store;
  final MasterOfflineCache? _offlineCache;
  final String _baseUrl;

  /// Sent as `Accept-Language` so errors before sign-in use the UI language.
  final String Function()? languageCode;

  /// Called once the refresh token is rejected and the session is gone.
  void Function()? onSessionExpired;

  AuthTokens? _tokens;
  Future<bool>? _refreshing;
  int _sessionEpoch = 0;

  bool get hasSession => _tokens != null;

  /// Loads tokens saved by a previous run. True if a session was found.
  Future<bool> restoreSession() async {
    _tokens = await _store.read();
    return _tokens != null;
  }

  Future<void> saveSession(AuthTokens tokens, {bool newAccount = false}) async {
    if (newAccount) {
      _sessionEpoch++;
      await _offlineCache?.clear();
    }
    _tokens = tokens;
    await _store.write(tokens);
  }

  Future<void> clearSession() async {
    _sessionEpoch++;
    _tokens = null;
    _etagCache.clear();
    await _store.clear();
    await _offlineCache?.clear();
  }

  String? get refreshToken => _tokens?.refresh;

  /// `ETag` + decoded body per authenticated GET. The API answers a repeat
  /// request that carries `If-None-Match` with an empty `304`; the saved body
  /// is then the answer. Memory only, dropped on sign-out.
  final Map<String, ({String etag, dynamic body})> _etagCache = {};

  Future<dynamic> get(
    String path, {
    Map<String, Object?>? query,
    bool auth = true,
    bool offlineFallback = true,
  }) => request(
    'GET',
    path,
    query: query,
    auth: auth,
    offlineFallback: offlineFallback,
  );

  Future<dynamic> post(
    String path, {
    Object? json,
    bool auth = true,
    Map<String, String>? headers,
  }) => request('POST', path, json: json, auth: auth, headers: headers);

  Future<dynamic> put(String path, {Object? json}) =>
      request('PUT', path, json: json);

  Future<dynamic> patch(String path, {Object? json}) =>
      request('PATCH', path, json: json);

  Future<dynamic> delete(String path, {Object? json}) =>
      request('DELETE', path, json: json);

  Future<dynamic> request(
    String method,
    String path, {
    Map<String, Object?>? query,
    Object? json,
    MultipartBody? multipart,
    bool auth = true,
    bool offlineFallback = true,
    Map<String, String>? headers,
  }) async {
    Future<http.Response> send() => _send(
      method,
      path,
      query: query,
      json: json,
      multipart: multipart,
      auth: auth,
      extraHeaders: headers,
    );

    final requestEpoch = _sessionEpoch;
    try {
      final usedAccess = _tokens?.access;
      var response = await send();
      if (response.statusCode == 401 && auth && usedAccess != null) {
        // Another call may have refreshed while this one was in flight.
        final alreadyRefreshed =
            _tokens != null && _tokens!.access != usedAccess;
        if (alreadyRefreshed || await _refresh()) {
          response = await send();
        }
      }
      if (response.statusCode == 304 && method == 'GET') {
        final hit = _etagCache[_etagKey(path, query)];
        if (hit != null) return hit.body;
      }
      final body = _decode(response);
      if (method == 'GET' &&
          auth &&
          _tokens != null &&
          requestEpoch == _sessionEpoch) {
        final etag = response.headers['etag'];
        if (etag != null && etag.isNotEmpty) {
          _etagCache[_etagKey(path, query)] = (etag: etag, body: body);
        }
        await _offlineCache?.write(path, query, body);
      }
      return body;
    } on ApiException catch (error) {
      if (offlineFallback &&
          error.isNetwork &&
          method == 'GET' &&
          auth &&
          _tokens != null &&
          requestEpoch == _sessionEpoch) {
        // One blip (weak Wi-Fi, a slow first byte) is not "offline": retry
        // once before showing saved data.
        try {
          final retried = await send();
          final body = _decode(retried);
          if (_tokens != null && requestEpoch == _sessionEpoch) {
            await _offlineCache?.write(path, query, body);
          }
          return body;
        } on ApiException catch (retryError) {
          if (!retryError.isNetwork) rethrow;
        }
        final cached = await _offlineCache?.read(path, query);
        if (cached != null) return cached;
      }
      rethrow;
    }
  }

  String _etagKey(String path, Map<String, Object?>? query) {
    final parts = [
      for (final e in (query ?? const <String, Object?>{}).entries)
        if (e.value != null) '${e.key}=${e.value}',
    ]..sort();
    return '$path?${parts.join('&')}';
  }

  Future<http.Response> _send(
    String method,
    String path, {
    Map<String, Object?>? query,
    Object? json,
    MultipartBody? multipart,
    required bool auth,
    Map<String, String>? extraHeaders,
  }) async {
    final queryParameters = {
      for (final e in (query ?? const <String, Object?>{}).entries)
        if (e.value != null) e.key: '${e.value}',
    };
    final uri = Uri.parse('$_baseUrl$path').replace(
      queryParameters: queryParameters.isEmpty ? null : queryParameters,
    );
    final headers = <String, String>{
      'Accept': 'application/json',
      if (languageCode != null) 'Accept-Language': languageCode!(),
      if (auth && _tokens != null) 'Authorization': 'Bearer ${_tokens!.access}',
      if (method == 'GET' && auth && multipart == null)
        if (_etagCache[_etagKey(path, query)] case final hit?)
          'If-None-Match': hit.etag,
      ...?extraHeaders,
    };
    final watch = Stopwatch()..start();
    try {
      if (multipart != null) {
        // PHP only fills the request body for a multipart *POST*; a real
        // PATCH/PUT arrives with every field and file missing, so Laravel
        // would answer 200 and silently save nothing. `_method` is Laravel's
        // own override, so the route still sees the verb it declared.
        final spoofed =
            method == 'PATCH' || method == 'PUT' || method == 'DELETE';
        final request = http.MultipartRequest(spoofed ? 'POST' : method, uri)
          ..headers.addAll(headers);
        if (spoofed) request.fields['_method'] = method;
        // `fields` is a Map, so a key that repeats (`other_links[]`) goes in
        // as its own text parts instead.
        final counts = <String, int>{};
        for (final f in multipart.fields) {
          counts[f.key] = (counts[f.key] ?? 0) + 1;
        }
        for (final f in multipart.fields) {
          if (counts[f.key]! > 1) {
            request.files.add(http.MultipartFile.fromString(f.key, f.value));
          } else {
            request.fields[f.key] = f.value;
          }
        }
        for (final f in multipart.files) {
          // Safety net behind the picker: whatever file reaches an upload is
          // brought under the size limit here (a no-op when it already is).
          final file = f.compress
              ? await compressImageUnder(File(f.path))
              : File(f.path);
          request.files.add(
            await http.MultipartFile.fromPath(f.field, file.path),
          );
        }
        final streamed = await _client.send(request).timeout(apiUploadTimeout);
        return _logged(
          method,
          uri,
          watch,
          await http.Response.fromStream(streamed),
        );
      }
      final request = http.Request(method, uri)..headers.addAll(headers);
      if (json != null) {
        request.headers['Content-Type'] = 'application/json';
        request.body = jsonEncode(json);
      }
      final streamed = await _client.send(request).timeout(apiTimeout);
      return _logged(
        method,
        uri,
        watch,
        await http.Response.fromStream(streamed),
      );
    } on ApiException {
      rethrow;
    } on TimeoutException catch (e) {
      throw _failed(method, uri, watch, 'timeout', e);
    } on SocketException catch (e) {
      throw _failed(method, uri, watch, 'network', e);
    } on HandshakeException catch (e) {
      throw _failed(method, uri, watch, 'tls', e);
    } on http.ClientException catch (e) {
      throw _failed(method, uri, watch, 'network', e);
    }
  }

  http.Response _logged(
    String method,
    Uri uri,
    Stopwatch watch,
    http.Response response,
  ) {
    ApiLogger.log(
      method: method,
      uri: uri,
      elapsed: watch.elapsed,
      status: response.statusCode,
      body: response.bodyBytes,
    );
    return response;
  }

  ApiException _failed(
    String method,
    Uri uri,
    Stopwatch watch,
    String reason,
    Object cause,
  ) {
    ApiLogger.log(
      method: method,
      uri: uri,
      elapsed: watch.elapsed,
      failure: reason,
      cause: cause,
    );
    return ApiException.network(cause, reason);
  }

  dynamic _decode(http.Response response) {
    final text = utf8.decode(response.bodyBytes);
    Object? body;
    if (text.isNotEmpty) {
      try {
        body = jsonDecode(text);
      } on FormatException {
        body = null;
      }
    }
    if (response.statusCode >= 200 && response.statusCode < 300) return body;
    throw ApiException.fromBody(response.statusCode, body);
  }

  /// Rotates the token pair. Concurrent callers share one request.
  Future<bool> _refresh() {
    return _refreshing ??= _doRefresh().whenComplete(() => _refreshing = null);
  }

  Future<bool> _doRefresh() async {
    final refresh = _tokens?.refresh;
    if (refresh == null) return false;
    try {
      final response = await _send(
        'POST',
        '/auth/refresh',
        json: {'refresh_token': refresh},
        auth: false,
      );
      final body = _decode(response);
      await saveSession(AuthTokens.fromJson(body as Map<String, dynamic>));
      return true;
    } on ApiException catch (e) {
      // Only an authentication rejection proves the refresh token is invalid.
      // Rate limits, timeouts and server errors must leave the session intact.
      if (e.statusCode != 401) rethrow;
      await clearSession();
      onSessionExpired?.call();
      return false;
    }
  }

  void close() => _client.close();

  /// Headers for authenticated media streams (audio/video and file previews).
  /// Keep the token private to this client; callers never persist it.
  Map<String, String> get mediaHeaders => {
    'Accept': '*/*',
    if (_tokens != null) 'Authorization': 'Bearer ${_tokens!.access}',
  };

  Uri mediaUri(String path) {
    final base = Uri.parse(_baseUrl);
    return path.startsWith('http')
        ? Uri.parse(path)
        : base.resolve(path.startsWith('/') ? path : '/$path');
  }

  /// Private chat media carries the account's Bearer token. Never send that
  /// token to a URL outside the configured API origin.
  Uri privateMediaUri(String path) {
    final base = Uri.parse(_baseUrl);
    final uri = mediaUri(path);
    if (uri.scheme != base.scheme ||
        uri.host != base.host ||
        uri.port != base.port ||
        uri.userInfo.isNotEmpty ||
        !uri.path.startsWith('/api/v1/chat/attachments/')) {
      throw const FormatException('Invalid private chat attachment URL');
    }
    return uri;
  }

  /// Downloads a private attachment to disk without buffering the whole file.
  Future<File> downloadMedia(String path, File target) async {
    Future<http.StreamedResponse> send() async {
      final request = http.Request('GET', privateMediaUri(path))
        ..headers.addAll(mediaHeaders);
      return _client.send(request).timeout(apiUploadTimeout);
    }

    final usedAccess = _tokens?.access;
    var response = await send();
    if (response.statusCode == 401 && usedAccess != null) {
      await response.stream.drain<void>();
      if ((_tokens != null && _tokens!.access != usedAccess) ||
          await _refresh()) {
        response = await send();
      }
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final body = await http.Response.fromStream(response);
      _decode(body);
      throw ApiException.fromBody(response.statusCode, null);
    }
    await target.parent.create(recursive: true);
    final sink = target.openWrite();
    try {
      await sink.addStream(response.stream);
      await sink.flush();
      return target;
    } finally {
      await sink.close();
    }
  }
}
