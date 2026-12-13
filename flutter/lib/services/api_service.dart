import 'dart:typed_data';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';
import 'package:encrypt/encrypt.dart' as enc;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_config.dart';
import 'anonymous_id.dart';
import '../models/admin.dart';
import '../models/announcement.dart';
import '../models/crowding.dart';
import '../models/experience.dart';
import '../models/journey.dart';
import '../models/live_report.dart';
import '../models/passenger_photo_report.dart';
import '../models/points.dart';
import '../models/station.dart';
import '../models/train.dart';
import '../models/user.dart';

/// Typed API error. [message] is safe to show to the user; stack traces are
/// never surfaced in the UI.
class ApiException implements Exception {
  const ApiException({
    required this.code,
    required this.message,
    this.fields,
    this.statusCode,
  });

  final String code;
  final String message;
  final Map<String, dynamic>? fields;
  final int? statusCode;

  @override
  String toString() => message;
}

/// A page of list results, with the envelope's `meta` block.
class PagedResult<T> {
  const PagedResult({
    required this.items,
    required this.page,
    required this.perPage,
    required this.total,
  });

  final List<T> items;
  final int page;
  final int perPage;
  final int total;
}

/// Parsed JSON envelope: `{ok, data, meta?}` or `{ok:false, error:{...}}`.
class ApiEnvelope<T> {
  const ApiEnvelope({required this.ok, this.data, this.error, this.meta});

  final bool ok;
  final T? data;
  final ApiException? error;
  final Map<String, dynamic>? meta;
}

/// Pure envelope parser — unit-tested, no network involved.
ApiEnvelope<T> parseEnvelope<T>(
  dynamic json,
  T Function(dynamic data) parseData,
) {
  if (json is! Map<String, dynamic>) {
    throw const ApiException(
      code: 'INVALID_RESPONSE',
      message: 'সার্ভার থেকে সঠিক উত্তর পাওয়া যায়নি — কিছুক্ষণ পর আবার চেষ্টা করুন।',
    );
  }
  final ok = json['ok'] as bool? ?? false;
  if (ok) {
    return ApiEnvelope<T>(
      ok: true,
      data: parseData(json['data']),
      meta: json['meta'] as Map<String, dynamic>?,
    );
  }
  // The live PHP backend (api/index.php) answers success with a bare
  // payload (`{user: …}`, `{reports: …}`) and errors with
  // `{error: {code, message}}` — no `ok` flag. A bare payload with
  // neither `error` nor `data` is therefore a success whose data is
  // the payload itself. Envelope responses (and the `data`-without-
  // `ok` shape) keep the strict behaviour above/below.
  if (!json.containsKey('error') && !json.containsKey('data')) {
    return ApiEnvelope<T>(
      ok: true,
      data: parseData(json),
      meta: json['meta'] as Map<String, dynamic>?,
    );
  }
  final error = json['error'];
  if (error is Map<String, dynamic>) {
    return ApiEnvelope<T>(
      ok: false,
      error: ApiException(
        code: error['code']?.toString() ?? 'UNKNOWN_ERROR',
        message: error['message']?.toString() ?? 'কিছু একটা ভুল হয়েছে — আবার চেষ্টা করুন।',
        fields: error['fields'] as Map<String, dynamic>?,
      ),
    );
  }
  return ApiEnvelope<T>(
    ok: false,
    error: ApiException(
        code: 'UNKNOWN_ERROR', message: 'কিছু একটা ভুল হয়েছে — আবার চেষ্টা করুন।'),
  );
}

/// Pure helper: builds the CSRF header map for a write request.
/// Returns an empty map when no token is available. Unit-tested.
Map<String, dynamic> csrfHeaders(String? token) {
  if (token == null || token.isEmpty) {
    return <String, dynamic>{};
  }
  return <String, dynamic>{'X-CSRF-Token': token};
}

/// Pure helper: the multipart form fields (without the photo file)
/// for a passenger photo report upload. Crowding reports send
/// `level` and never a cleanliness score; cleanliness reports send
/// `cleanliness_score` and never a level. Unit-tested.
Map<String, dynamic> buildPassengerPhotoFormFields(
  PassengerPhotoReport report,
) {
  return <String, dynamic>{
    'train_slug': report.trainSlug,
    'train_number': report.trainNumber,
    'kind': report.kind.key,
    'coach': report.coach ?? 'all',
    if (report.kind == PassengerPhotoKind.crowding && report.level != null)
      'level': report.level!.key,
    if (report.kind == PassengerPhotoKind.cleanliness &&
        report.cleanlinessScore != null)
      'cleanliness_score': '${report.cleanlinessScore}',
    'device_id': report.deviceId,
    'reported_at': report.reportedAt.toUtc().toIso8601String(),
  };
}

/// Pure helper: MIME type for a photo path by extension. The server
/// re-validates with getimagesize, so this only labels the part.
/// Unit-tested.
String photoContentTypeForPath(String path) {
  final lower = path.toLowerCase();
  if (lower.endsWith('.png')) return 'image/png';
  if (lower.endsWith('.webp')) return 'image/webp';
  return 'image/jpeg';
}

/// Pure helper: filename for the uploaded photo part, keeping a
/// safe extension. Unit-tested.
String photoFilenameForPath(String path) {
  final lower = path.toLowerCase();
  if (lower.endsWith('.png')) return 'photo.png';
  if (lower.endsWith('.webp')) return 'photo.webp';
  return 'photo.jpg';
}

/// HTTP client for the Amader Train PHP backend.
///
/// Auth is a cookie session (persisted with PersistCookieJar) plus a CSRF
/// token fetched from GET /api/v1/csrf and sent as `X-CSRF-Token` on every
/// POST. On a 401 with code UNAUTHENTICATED, [onUnauthenticated] is called
/// so the auth state can be cleared and the login screen shown.
class ApiService {
  ApiService({Dio? dio, String? baseUrl, PersistCookieJar? jar})
      : _dio = dio ??
            Dio(
              BaseOptions(
                baseUrl: baseUrl ?? AppConfig.apiBaseUrl,
                connectTimeout: const Duration(seconds: 15),
                receiveTimeout: const Duration(seconds: 20),
                headers: <String, dynamic>{
                  'Accept': 'application/json',
                  'Content-Type': 'application/json',
                },
              ),
            ),
        _jar = jar {
    _attachInterceptors(_dio);
  }

  /// Cookie jar shared with the Dio client — kept so the host
  /// browser-check solver can store the solved cookie.
  PersistCookieJar? _jar;

  /// CSRF header injection + 401 session handling for one Dio.
  void _attachInterceptors(Dio dio) {
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (_csrfToken != null &&
              (options.method == 'POST' ||
                  options.method == 'PUT' ||
                  options.method == 'PATCH' ||
                  options.method == 'DELETE')) {
            options.headers.addAll(csrfHeaders(_csrfToken));
          }
          handler.next(options);
        },
        onError: (error, handler) {
          if (error.response?.statusCode == 401 &&
              _errorCode(error.response?.data) == 'UNAUTHENTICATED') {
            onUnauthenticated?.call();
          }
          handler.next(error);
        },
      ),
    );
  }

  Dio? _fallbackDio;

  /// The Dio requests actually go through.
  ///
  /// TrainRepository extends ApiService with a placeholder `Dio()`
  /// (no base URL) and overrides the train/station/live reads to
  /// delegate to its own wired client. Inherited methods (auth,
  /// admin, passenger photo reports, delays) would otherwise hit
  /// that placeholder and fail with a network error. When the
  /// configured Dio has no base URL, this lazily builds a real one
  /// — same base URL, same persistent cookie storage as
  /// [ApiService.create] — so inherited methods work through the
  /// repository too. A properly configured Dio is used as-is.
  Future<Dio> _resolveDio() async {
    if (_dio.options.baseUrl.isNotEmpty) return _dio;
    final existing = _fallbackDio;
    if (existing != null) return existing;
    try {
      final dir = await getApplicationDocumentsDirectory();
      final jar = PersistCookieJar(
        ignoreExpires: true,
        storage: FileStorage('${dir.path}/.cookies'),
      );
      final dio = Dio(
        BaseOptions(
          baseUrl: AppConfig.apiBaseUrl,
          connectTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 30),
          headers: <String, dynamic>{
            'Accept': 'application/json',
            'Content-Type': 'application/json',
          },
        ),
      );
      dio.interceptors.add(CookieManager(jar));
      _attachInterceptors(dio);
      _jar = jar;
      _fallbackDio = dio;
      return dio;
    } catch (_) {
      throw const ApiException(
        code: 'NETWORK_ERROR',
        message:
            'সার্ভারের সঙ্গে যোগাযোগ করা যায়নি — ইন্টারনেট সংযোগ দেখে আবার চেষ্টা করুন।',
      );
    }
  }

  /// Base URL for building absolute photo URLs.
  String get _baseUrl {
    final configured = _dio.options.baseUrl;
    return configured.isNotEmpty ? configured : AppConfig.apiBaseUrl;
  }

  /// Creates a fully wired client with a persistent cookie jar. Call once
  /// at startup (see main.dart).
  static Future<ApiService> create({String? baseUrl}) async {
    final dir = await getApplicationDocumentsDirectory();
    final jar = PersistCookieJar(
      ignoreExpires: true,
      storage: FileStorage('${dir.path}/.cookies'),
    );
    final dio = Dio(
      BaseOptions(
        baseUrl: baseUrl ?? AppConfig.apiBaseUrl,
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 20),
        headers: <String, dynamic>{
          'Accept': 'application/json',
          'Content-Type': 'application/json',
        },
      ),
    );
    dio.interceptors.add(CookieManager(jar));
    return ApiService(dio: dio, baseUrl: baseUrl, jar: jar);
  }

  // ---- Host browser-check (iFastNet/InfinityFree AES challenge) ----
  //
  // The free host answers clients without its `__test` cookie with an
  // HTML page whose JavaScript AES-decrypts a value and stores it as
  // that cookie. Browsers solve it invisibly; this app must solve it
  // itself or every API call receives HTML instead of JSON (this is
  // what broke in-app registration). The page embeds three hex
  // strings via toNumbers("..."): key, IV, ciphertext. The cookie is
  // the hex of the AES-128-CBC decryption (no padding removal, the
  // same result the page's slowAES produces).

  /// Whether [data] is the host's browser-check page rather than
  /// JSON. Public for unit tests.
  static bool looksLikeChallenge(dynamic data) =>
      data is String &&
      (data.contains('toNumbers') || data.contains('slowAES'));

  static Uint8List? _hexBytes(String hex) {
    if (hex.length.isOdd) return null;
    final out = Uint8List(hex.length ~/ 2);
    for (var i = 0; i < out.length; i++) {
      final v = int.tryParse(hex.substring(i * 2, i * 2 + 2), radix: 16);
      if (v == null) return null;
      out[i] = v;
    }
    return out;
  }

  static String _toHex(List<int> bytes) =>
      bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

  /// Cookie name the challenge page sets (parsed from its JS when
  /// present; iFastNet's standard name is `__test`). Public for
  /// unit tests.
  static String challengeCookieName(String html) {
    final m = RegExp(r'document\.cookie\s*=\s*"([A-Za-z0-9_]+)=').firstMatch(html);
    return m?.group(1) ?? '__test';
  }

  /// Candidate cookie values for the challenge in [html]: the full
  /// decrypted block as hex (what the page's slowAES produces), plus
  /// the PKCS#7-unpadded variant when it differs — the retry loop
  /// tries each until the host answers with JSON. Public for unit
  /// tests.
  static List<String> challengeCookieValues(String html) {
    try {
      final matches = RegExp(r'toNumbers\(\s*"([0-9a-fA-F]+)"\s*\)')
          .allMatches(html)
          .map((m) => m.group(1)!)
          .toList();
      if (matches.length < 3) return const [];
      final key = _hexBytes(matches[0]);
      final iv = _hexBytes(matches[1]);
      final ct = _hexBytes(matches[2]);
      if (key == null || iv == null || ct == null) return const [];
      final aes = enc.AES(enc.Key(key), mode: enc.AESMode.cbc, padding: null);
      final plain = enc.Encrypter(aes).decryptBytes(
        enc.Encrypted(ct),
        iv: enc.IV(iv),
      );
      final values = <String>[_toHex(plain)];
      if (plain.isNotEmpty) {
        final pad = plain.last;
        if (pad >= 1 && pad <= 16 && pad < plain.length) {
          final unpadded = plain.sublist(0, plain.length - pad);
          final hex = _toHex(unpadded);
          if (!values.contains(hex)) values.add(hex);
        }
      }
      return values;
    } catch (_) {
      return const [];
    }
  }

  Future<bool> _storeChallengeCookie(String name, String value) async {
    final jar = _jar;
    if (jar == null) return false;
    final uri = Uri.parse(_baseUrl);
    final cookie = Cookie(name, value)
      ..domain = uri.host
      ..path = '/'
      ..expires = DateTime.now().add(const Duration(days: 30));
    await jar.saveFromResponse(uri, [cookie]);
    return true;
  }

  /// Runs [request]; when the host answers with its browser-check
  /// page instead of JSON, solves it and retries with each candidate
  /// cookie until the host answers JSON. Retries pass
  /// `challengeRetry: true` so callers append `?i=1` exactly like
  /// the challenge page's own redirect does. Throws a clear Bangla
  /// CHALLENGE_FAILED error when no candidate works — a transport
  /// failure must never surface as a credentials error.
  Future<Response<dynamic>> _withChallengeRetry(
    Future<Response<dynamic>> Function(bool challengeRetry) request,
  ) async {
    final first = await request(false);
    if (!looksLikeChallenge(first.data)) return first;
    final html = first.data as String;
    final name = challengeCookieName(html);
    for (final value in challengeCookieValues(html)) {
      if (!await _storeChallengeCookie(name, value)) break;
      final retry = await request(true);
      if (!looksLikeChallenge(retry.data)) return retry;
    }
    throw const ApiException(
      code: 'CHALLENGE_FAILED',
      message: 'সার্ভারের নিরাপত্তা যাচাই পার হওয়া যায়নি — কিছুক্ষণ পর আবার চেষ্টা করুন।',
    );
  }

  final Dio _dio;
  String? _csrfToken;

  /// Called when the server says the session is no longer authenticated.
  void Function()? onUnauthenticated;

  /// Current CSRF token, if one has been fetched. Exposed for debugging.
  String? get csrfToken => _csrfToken;

  static String? _errorCode(dynamic data) {
    if (data is Map<String, dynamic>) {
      final error = data['error'];
      if (error is Map<String, dynamic>) {
        return error['code']?.toString();
      }
    }
    return null;
  }

  ApiException _mapDioError(DioException e) {
    final response = e.response;
    if (response != null) {
      try {
        final envelope = parseEnvelope<dynamic>(response.data, (data) => data);
        if (!envelope.ok && envelope.error != null) {
          final err = envelope.error!;
          return ApiException(
            code: err.code,
            message: err.message,
            fields: err.fields,
            statusCode: response.statusCode,
          );
        }
      } on ApiException {
        // Fall through to the generic mapping below.
      }
      return ApiException(
        code: 'HTTP_${response.statusCode ?? 0}',
        message:
            'সার্ভারে সমস্যা হয়েছে (${response.statusCode ?? 'অজানা'}) — কিছুক্ষণ পর আবার চেষ্টা করুন।',
        statusCode: response.statusCode,
      );
    }
    if (e.type == DioExceptionType.connectionTimeout ||
        e.type == DioExceptionType.sendTimeout ||
        e.type == DioExceptionType.receiveTimeout ||
        e.type == DioExceptionType.connectionError) {
      return const ApiException(
        code: 'NETWORK_ERROR',
        message:
            'সার্ভারের সঙ্গে যোগাযোগ করা যায়নি — ইন্টারনেট সংযোগ দেখে আবার চেষ্টা করুন।',
      );
    }
    return const ApiException(
      code: 'NETWORK_ERROR',
      message:
          'সার্ভারের সঙ্গে যোগাযোগ করা যায়নি — ইন্টারনেট সংযোগ দেখে আবার চেষ্টা করুন।',
    );
  }

  Future<T> _get<T>(String path, T Function(dynamic data) parse,
      {Map<String, dynamic>? queryParameters}) async {
    try {
      final dio = await _resolveDio();
      final response = await _withChallengeRetry((retry) => dio.get<dynamic>(
            path,
            queryParameters:
                retry ? {...?queryParameters, 'i': '1'} : queryParameters,
          ));
      final envelope = parseEnvelope<T>(response.data, parse);
      if (envelope.ok) {
        return envelope.data as T;
      }
      throw envelope.error ??
          const ApiException(
              code: 'UNKNOWN_ERROR', message: 'কিছু একটা ভুল হয়েছে — আবার চেষ্টা করুন.');
    } on DioException catch (e) {
      throw _mapDioError(e);
    }
  }

  Future<PagedResult<T>> _getPaged<T>(
    String path,
    T Function(Map<String, dynamic> json) parseItem, {
    Map<String, dynamic>? queryParameters,
  }) async {
    try {
      final dio = await _resolveDio();
      final response = await _withChallengeRetry((retry) => dio.get<dynamic>(
            path,
            queryParameters:
                retry ? {...?queryParameters, 'i': '1'} : queryParameters,
          ));
      final envelope = parseEnvelope<PagedResult<T>>(response.data, (data) {
        // Envelope data is the list itself; the bare PHP payload
        // wraps it under a key ({users: [...]}, {trains: [...]}).
        List<dynamic> rawItems = const [];
        if (data is List<dynamic>) {
          rawItems = data;
        } else if (data is Map<String, dynamic>) {
          for (final value in data.values) {
            if (value is List<dynamic>) {
              rawItems = value;
              break;
            }
          }
        }
        final items = rawItems
            .whereType<Map<String, dynamic>>()
            .map(parseItem)
            .toList();
        return PagedResult<T>(items: items, page: 1, perPage: items.length, total: items.length);
      });
      if (envelope.ok) {
        final meta = envelope.meta;
        final items = envelope.data!.items;
        return PagedResult<T>(
          items: items,
          page: (meta?['page'] as num?)?.toInt() ?? 1,
          perPage: (meta?['per_page'] as num?)?.toInt() ?? items.length,
          total: (meta?['total'] as num?)?.toInt() ?? items.length,
        );
      }
      throw envelope.error ??
          const ApiException(
              code: 'UNKNOWN_ERROR', message: 'কিছু একটা ভুল হয়েছে — আবার চেষ্টা করুন.');
    } on DioException catch (e) {
      throw _mapDioError(e);
    }
  }

  Future<T> _post<T>(String path, T Function(dynamic data) parse,
      {Map<String, dynamic>? body}) async {
    await ensureCsrfToken();
    try {
      return await _postOnce<T>(path, parse, body: body);
    } on ApiException catch (e) {
      // The server rotates the CSRF token on login, so a cached token can
      // go stale. Refresh once and retry before surfacing the failure.
      // The first attempt was rejected, so no write happened.
      if (e.code == 'CSRF_FAILED') {
        await refreshCsrfToken();
        return _postOnce<T>(path, parse, body: body);
      }
      rethrow;
    }
  }

  Future<T> _postOnce<T>(String path, T Function(dynamic data) parse,
      {Map<String, dynamic>? body}) async {
    try {
      final dio = await _resolveDio();
      final response = await _withChallengeRetry((retry) => dio.post<dynamic>(
            path,
            data: body ?? {},
            queryParameters: retry ? {'i': '1'} : null,
          ));
      final envelope = parseEnvelope<T>(response.data, parse);
      if (envelope.ok) {
        return envelope.data as T;
      }
      throw envelope.error ??
          const ApiException(
              code: 'UNKNOWN_ERROR', message: 'কিছু একটা ভুল হয়েছে — আবার চেষ্টা করুন.');
    } on DioException catch (e) {
      throw _mapDioError(e);
    }
  }

  /// Multipart POST (photo upload), with the same CSRF handling as
  /// [_post]: fetch a token first, refresh once on CSRF_FAILED.
  /// The FormData is rebuilt for the retry — a consumed multipart
  /// body cannot be resent.
  Future<T> _postMultipart<T>(
    String path,
    T Function(dynamic data) parse, {
    required Future<FormData> Function() buildFormData,
  }) async {
    await ensureCsrfToken();
    try {
      return await _postMultipartOnce<T>(path, parse,
          buildFormData: buildFormData);
    } on ApiException catch (e) {
      if (e.code == 'CSRF_FAILED') {
        await refreshCsrfToken();
        return _postMultipartOnce<T>(path, parse,
            buildFormData: buildFormData);
      }
      rethrow;
    }
  }

  Future<T> _postMultipartOnce<T>(
    String path,
    T Function(dynamic data) parse, {
    required Future<FormData> Function() buildFormData,
  }) async {
    try {
      final dio = await _resolveDio();
      final response = await _withChallengeRetry((retry) async {
        // Rebuild per attempt — a consumed multipart body cannot resend.
        final formData = await buildFormData();
        return dio.post<dynamic>(
          path,
          data: formData,
          queryParameters: retry ? {'i': '1'} : null,
          options: Options(
            contentType: Headers.multipartFormDataContentType,
            sendTimeout: const Duration(seconds: 60),
            receiveTimeout: const Duration(seconds: 60),
          ),
        );
      });
      final envelope = parseEnvelope<T>(response.data, parse);
      if (envelope.ok) {
        return envelope.data as T;
      }
      throw envelope.error ??
          const ApiException(
              code: 'UNKNOWN_ERROR', message: 'কিছু একটা ভুল হয়েছে — আবার চেষ্টা করুন.');
    } on DioException catch (e) {
      throw _mapDioError(e);
    }
  }

  /// Fetches a CSRF token if none is cached. Called before every POST.
  Future<void> ensureCsrfToken() async {
    if (_csrfToken != null) return;
    final token = await _get<String>('/api/v1/csrf', (data) {
      final map = data as Map<String, dynamic>? ?? <String, dynamic>{};
      // The PHP backend names the field `csrf`; the envelope
      // contract names it `csrf_token`. Accept both.
      return map['csrf_token'] as String? ?? map['csrf'] as String? ?? '';
    });
    if (token.isEmpty) {
      throw const ApiException(
        code: 'CSRF_FAILED',
        message: 'নিরাপদ সেশন শুরু করা যায়নি — আবার চেষ্টা করুন।',
      );
    }
    _csrfToken = token;
  }

  /// Forces a fresh CSRF token fetch, discarding any cached token.
  /// Called after login/register — the server rotates the token on login.
  Future<void> refreshCsrfToken() async {
    _csrfToken = null;
    await ensureCsrfToken();
  }

  // ---- Health -------------------------------------------------------------

  Future<Map<String, dynamic>> health() => _get<Map<String, dynamic>>(
        '/api/v1/health',
        (data) => data as Map<String, dynamic>? ?? <String, dynamic>{},
      );

  // ---- Auth ---------------------------------------------------------------

  Future<User> register({
    required String name,
    required String email,
    required String password,
  }) =>
      _post<User>(
        '/api/v1/auth/register',
        (data) => User.fromJson(
            ((data as Map<String, dynamic>?)?['user']
                    as Map<String, dynamic>?) ??
                <String, dynamic>{}),
        body: {'name': name, 'email': email, 'password': password},
      );

  Future<User> login({required String email, required String password}) =>
      _post<User>(
        '/api/v1/auth/login',
        (data) => User.fromJson(
            ((data as Map<String, dynamic>?)?['user']
                    as Map<String, dynamic>?) ??
                <String, dynamic>{}),
        body: {'email': email, 'password': password},
      );

  Future<void> logout() async {
    try {
      await _post<Map<String, dynamic>>(
        '/api/v1/auth/logout',
        (data) => data as Map<String, dynamic>? ?? <String, dynamic>{},
      );
    } finally {
      _csrfToken = null;
    }
  }

  Future<User> me() => _get<User>(
        '/api/v1/auth/me',
        (data) {
          final row = (data as Map<String, dynamic>?)?['user']
              as Map<String, dynamic>?;
          final user = User.fromJson(row ?? <String, dynamic>{});
          // The PHP backend answers guests with `user: null`
          // instead of a 401. An id-less user is not a session —
          // surface it as UNAUTHENTICATED so auth state stays
          // honestly logged-out.
          if (row == null || user.id <= 0) {
            throw const ApiException(
              code: 'UNAUTHENTICATED',
              message: 'Please sign in.',
            );
          }
          return user;
        },
      );

  /// Changes the logged-in user's password. The server checks the
  /// current password; a wrong one returns 422, not 401.
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) =>
      _post<Map<String, dynamic>>(
        '/api/v1/auth/change-password',
        (data) => data as Map<String, dynamic>? ?? <String, dynamic>{},
        body: {
          'current_password': currentPassword,
          'new_password': newPassword,
        },
      );

  /// Deletes the logged-in user's account (server-side, irreversible).
  /// The client wipes local data after this succeeds (see
  /// LocalDataWipe). Requires the current password.
  Future<void> deleteAccount({required String password}) =>
      _post<Map<String, dynamic>>(
        '/api/v1/auth/delete-account',
        (data) => data as Map<String, dynamic>? ?? <String, dynamic>{},
        body: {'password': password},
      );

  /// Requests a password-reset code for [email]. The server always
  /// answers with the same generic message (it never reveals whether
  /// the account exists) and emails a 6-digit code when it does.
  /// Returns the server's message for display.
  Future<String> forgotPassword({required String email}) async {
    final data = await _post<Map<String, dynamic>>(
      '/api/v1/auth/forgot-password',
      (data) => data as Map<String, dynamic>? ?? <String, dynamic>{},
      body: {'email': email},
    );
    return data['message']?.toString() ?? '';
  }

  /// Completes a password reset with the emailed [code]. On success
  /// every existing session is revoked server-side; the user logs in
  /// with the new password. Returns the server's message.
  Future<String> resetPassword({
    required String email,
    required String code,
    required String newPassword,
  }) async {
    final data = await _post<Map<String, dynamic>>(
      '/api/v1/auth/reset-password',
      (data) => data as Map<String, dynamic>? ?? <String, dynamic>{},
      body: {'email': email, 'code': code, 'new_password': newPassword},
    );
    _csrfToken = null; // sessions were revoked; force a fresh token
    return data['message']?.toString() ?? '';
  }

  // ---- Admin --------------------------------------------------------------
  //
  // Every admin endpoint re-checks the session + role SERVER-SIDE and
  // returns 401 UNAUTHENTICATED (not logged in) or 403 FORBIDDEN
  // (logged in but the role lacks the permission). The client surfaces
  // those two states distinctly; a client-side role check is never
  // treated as authorization. See docs/live-api.md §9.

  /// Admin dashboard counts. Requires viewDashboard.
  Future<Map<String, dynamic>> adminDashboard() =>
      _get<Map<String, dynamic>>(
        '/api/v1/admin/dashboard',
        (data) => data as Map<String, dynamic>? ?? <String, dynamic>{},
      );

  /// Paged user list. Requires manageUsers.
  Future<PagedResult<AdminUser>> adminListUsers({int page = 1}) =>
      _getPaged<AdminUser>(
        '/api/v1/admin/users',
        AdminUser.fromJson,
        queryParameters: {'page': page, 'per_page': 20},
      );

  /// Blocks / unblocks a user. Requires blockUsers.
  Future<AdminUser> adminSetUserBlocked({
    required int userId,
    required bool blocked,
  }) =>
      _post<AdminUser>(
        '/api/v1/admin/users/$userId/block',
        (data) {
          final map = data as Map<String, dynamic>? ?? <String, dynamic>{};
          // Envelope wraps the user; the PHP backend returns the
          // changed fields directly ({id, blocked}).
          return AdminUser.fromJson(
            map['user'] as Map<String, dynamic>? ?? map,
          );
        },
        body: {'blocked': blocked},
      );

  /// Changes a user's role (user / moderator / admin). Requires
  /// manageUsers. Only an admin can grant the admin role.
  Future<AdminUser> adminSetUserRole({
    required int userId,
    required String role,
  }) =>
      _post<AdminUser>(
        '/api/v1/admin/users/$userId/role',
        (data) {
          final map = data as Map<String, dynamic>? ?? <String, dynamic>{};
          return AdminUser.fromJson(
            map['user'] as Map<String, dynamic>? ?? map,
          );
        },
        body: {'role': role},
      );

  /// Approves or rejects one moderated item (chat message, Lost & Found
  /// post or rating). Requires the matching moderate* permission.
  /// [kind] is 'chat' | 'lost_found' | 'rating'.
  Future<void> adminModerate({
    required String kind,
    required String itemId,
    required bool approved,
  }) =>
      _post<Map<String, dynamic>>(
        '/api/v1/admin/moderate',
        (data) => data as Map<String, dynamic>? ?? <String, dynamic>{},
        body: {'kind': kind, 'item_id': itemId, 'approved': approved},
      );

  /// Confirms or rejects one user report (delay / crowding). Requires
  /// verifyReports.
  Future<void> adminVerifyReport({
    required String reportId,
    required bool verified,
  }) =>
      _post<Map<String, dynamic>>(
        '/api/v1/admin/verify-report',
        (data) => data as Map<String, dynamic>? ?? <String, dynamic>{},
        body: {'report_id': reportId, 'verified': verified},
      );

  /// Edits one data entry (train / station / schedule). Requires
  /// manageData. The server writes an audit-log row (who/when) for
  /// every call. [kind] is 'train' | 'station' | 'schedule'.
  Future<void> adminUpdateData({
    required String kind,
    required String id,
    required Map<String, dynamic> changes,
  }) =>
      _post<Map<String, dynamic>>(
        '/api/v1/admin/data/$kind/$id',
        (data) => data as Map<String, dynamic>? ?? <String, dynamic>{},
        body: changes,
      );

  /// Sends an announcement to all users. Requires sendAnnouncements.
  Future<void> adminSendAnnouncement({
    required String title,
    required String body,
  }) =>
      _post<Map<String, dynamic>>(
        '/api/v1/admin/announcements',
        (data) => data as Map<String, dynamic>? ?? <String, dynamic>{},
        body: {'title': title, 'body': body},
      );

  /// Reads / writes the points rules. Requires configurePoints.
  Future<PointsRules> adminGetPointsRules() =>
      _get<PointsRules>(
        '/api/v1/admin/points-rules',
        (data) {
          final map = data as Map<String, dynamic>? ?? <String, dynamic>{};
          // The PHP backend wraps the rules ({points_rules: {...}}).
          return PointsRules.fromJson(
            map['points_rules'] as Map<String, dynamic>? ?? map,
          );
        },
      );

  Future<PointsRules> adminSetPointsRules(PointsRules rules) =>
      _post<PointsRules>(
        '/api/v1/admin/points-rules',
        (data) {
          final map = data as Map<String, dynamic>? ?? <String, dynamic>{};
          return PointsRules.fromJson(
            map['points_rules'] as Map<String, dynamic>? ?? map,
          );
        },
        body: rules.toJson(),
      );

  /// Public announcements feed (any signed-in user).
  Future<List<Announcement>> getAnnouncements() => _get<List<Announcement>>(
        '/api/v1/announcements',
        (data) {
          final List<dynamic> rows;
          if (data is List<dynamic>) {
            rows = data;
          } else if (data is Map<String, dynamic>) {
            rows = data['announcements'] as List<dynamic>? ?? const [];
          } else {
            rows = const [];
          }
          return rows
              .whereType<Map<String, dynamic>>()
              .map(Announcement.fromJson)
              .toList();
        },
      );

  // ---- Trains -------------------------------------------------------------

  Future<PagedResult<TrainSummary>> searchTrains({
    String? q,
    String? from,
    String? to,
    int page = 1,
    int perPage = 20,
  }) =>
      _getPaged<TrainSummary>(
        '/api/v1/trains',
        TrainSummary.fromJson,
        queryParameters: {
          if (q != null && q.isNotEmpty) 'q': q,
          if (from != null && from.isNotEmpty) 'from': from,
          if (to != null && to.isNotEmpty) 'to': to,
          'page': page,
          'per_page': perPage,
        },
      );

  Future<TrainDetail> getTrainDetail(String slug) => _get<TrainDetail>(
        '/api/v1/trains/$slug',
        (data) =>
            TrainDetail.fromJson(data as Map<String, dynamic>? ?? <String, dynamic>{}),
      );

  // ---- Stations -----------------------------------------------------------

  Future<PagedResult<Station>> searchStations({
    String? q,
    int page = 1,
    int perPage = 20,
  }) =>
      _getPaged<Station>(
        '/api/v1/stations',
        Station.fromJson,
        queryParameters: {
          if (q != null && q.isNotEmpty) 'q': q,
          'page': page,
          'per_page': perPage,
        },
      );

  Future<StationBoard> getStationBoard(String slug) => _get<StationBoard>(
        '/api/v1/stations/$slug/board',
        (data) => StationBoard.fromJson(
            data as Map<String, dynamic>? ?? <String, dynamic>{}),
      );

  // ---- Live ---------------------------------------------------------------

  Future<TrainLiveStatus> getTrainLive(String slug) => _get<TrainLiveStatus>(
        // Documented contract (docs/live-api.md §1): GET
        // /api/v1/live/{train} → {train, live}.
        '/api/v1/live/$slug',
        (data) => TrainLiveStatus.fromJson(
            data as Map<String, dynamic>? ?? <String, dynamic>{}),
      );

  /// All trains with a recent user-reported position. Expired reports are
  /// filtered out client-side too, so no stale dot stays on the map.
  Future<List<LiveReport>> getAllLive() async {
    final reports = await _get<List<LiveReport>>(
      '/api/v1/live',
      (data) {
        // Envelope data is the list; the PHP backend wraps it as
        // {trains: [{train, live}, ...]}.
        final List<dynamic> rows;
        if (data is List<dynamic>) {
          rows = data;
        } else if (data is Map<String, dynamic>) {
          rows = data['trains'] as List<dynamic>? ?? const [];
        } else {
          rows = const [];
        }
        final parsed = <LiveReport>[];
        for (final row in rows.whereType<Map<String, dynamic>>()) {
          final live = row['live'];
          if (live is Map<String, dynamic>) {
            final trainMap = Map<String, dynamic>.from(
              row['train'] as Map<String, dynamic>? ?? <String, dynamic>{},
            );
            trainMap['train_number'] ??=
                trainMap['number']?.toString() ?? '';
            parsed.add(LiveReport(
              train: TrainSummary.fromJson(trainMap),
              position: LivePosition.fromJson(live),
            ));
          } else if (live == null && row.containsKey('train')) {
            continue; // No fresh report for this train.
          } else {
            parsed.add(LiveReport.fromJson(row));
          }
        }
        return parsed;
      },
    );
    final now = DateTime.now();
    return reports.where((r) => r.isActiveAt(now)).toList();
  }

  /// Shares a passenger GPS position with the server
  /// (POST /api/v1/live/report — the endpoint the PHP backend
  /// implements; the train is resolved by slug or number).
  /// [reportedAt] carries the fix's true time when a queued
  /// offline fix is flushed after reconnect.
  Future<SharedReport> shareLocation({
    required String slug,
    required double lat,
    required double lng,
    double? speedKmh,
    double? accuracyM,
    DateTime? reportedAt,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final deviceId = await AnonymousId.get(prefs);
    return _post<SharedReport>(
      '/api/v1/live/report',
      (data) {
        final map = data as Map<String, dynamic>? ?? <String, dynamic>{};
        final row = map['report'] as Map<String, dynamic>? ?? map;
        return SharedReport(
          id: (row['id'] as num?)?.toInt() ?? 0,
          trainSlug: slug,
          reportedAt: tryParseDateTime(row['reported_at']),
          expiresAt: tryParseDateTime(row['expires_at']),
          status: row['status'] as String? ?? 'active',
        );
      },
      body: {
        'device_id': deviceId,
        'train': slug,
        'lat': lat,
        'lng': lng,
        if (speedKmh != null) 'speed_kmh': speedKmh,
        if (accuracyM != null) 'accuracy_m': accuracyM,
        'reported_at': (reportedAt ?? DateTime.now()).toUtc().toIso8601String(),
      },
    );
  }

  /// Sends one "Position right?" vote to the server
  /// (POST /api/v1/live/vote). Best-effort companion to the
  /// RTDB vote path: returns true when the server accepted
  /// the vote. One vote per device per train; a newer vote
  /// replaces the older server-side, mirroring RTDB.
  Future<bool> votePosition({
    required String slug,
    required bool confirm,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final deviceId = await AnonymousId.get(prefs);
      await _post<Map<String, dynamic>>(
        '/api/v1/live/vote',
        (data) => data as Map<String, dynamic>? ?? <String, dynamic>{},
        body: {
          'device_id': deviceId,
          'train': slug,
          'confirm': confirm,
          'reported_at': DateTime.now().toUtc().toIso8601String(),
        },
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  // ---- Passenger photo reports -------------------------------------------
  //
  // POST /api/v1/passenger-reports/photo (auth + CSRF, multipart):
  // the server stores the photo as PENDING; it becomes public only
  // after moderator approval. GET /api/v1/passenger-reports/{train}
  // returns approved reports only. Photos are passenger-submitted
  // estimates with a report time — never live status.

  /// Absolute URL serving one report's photo (approved: public;
  /// pending/rejected: owner/admin session only).
  String passengerPhotoUrl(int serverId) =>
      '$_baseUrl/api/v1/passenger-reports/photo/$serverId';

  /// Uploads one photo report. Requires a signed-in session: a
  /// guest gets ApiException UNAUTHENTICATED and the caller keeps
  /// the report queued on-device. Returns the server's record
  /// (status pending, awaiting moderation).
  Future<PassengerPhotoReport> uploadPassengerPhotoReport(
    PassengerPhotoReport report,
  ) async {
    final photoPath = report.localPhotoPath;
    if (photoPath == null || photoPath.isEmpty) {
      throw const ApiException(
        code: 'VALIDATION',
        message: 'A photo is required.',
      );
    }
    return _postMultipart<PassengerPhotoReport>(
      '/api/v1/passenger-reports/photo',
      (data) {
        final map = data as Map<String, dynamic>? ?? <String, dynamic>{};
        final row =
            map['report'] as Map<String, dynamic>? ?? map;
        return PassengerPhotoReport.fromServerJson(
          row,
          baseUrl: _baseUrl,
          deviceId: report.deviceId,
          localId: report.id,
          localPhotoPath: photoPath,
        );
      },
      buildFormData: () async {
        final fields = buildPassengerPhotoFormFields(report);
        fields['photo'] = await MultipartFile.fromFile(
          photoPath,
          filename: photoFilenameForPath(photoPath),
          contentType: DioMediaType.parse(photoContentTypeForPath(photoPath)),
        );
        return FormData.fromMap(fields);
      },
    );
  }

  /// Approved photo reports for one train (public). The server
  /// returns approved rows only; the client filters again so a
  /// pending photo can never reach the public strip.
  Future<List<PassengerPhotoReport>> getPassengerPhotoReports(
    String trainSlug,
  ) async {
    final reports = await _get<List<PassengerPhotoReport>>(
      '/api/v1/passenger-reports/$trainSlug',
      (data) {
        final map = data as Map<String, dynamic>? ?? <String, dynamic>{};
        final rows = map['reports'] as List<dynamic>? ?? const [];
        return rows
            .whereType<Map<String, dynamic>>()
            .map((row) => PassengerPhotoReport.fromServerJson(
                  row,
                  baseUrl: _baseUrl,
                ))
            .toList();
      },
    );
    final approved = reports.where((r) => r.isPubliclyVisible).toList()
      ..sort((a, b) => b.reportedAt.compareTo(a.reportedAt));
    return approved;
  }

  /// The signed-in user's own photo reports (all moderation
  /// states), newest first — used to reconcile local pending
  /// reports with moderator decisions.
  Future<List<PassengerPhotoReport>> getMyPassengerPhotoReports() =>
      _get<List<PassengerPhotoReport>>(
        '/api/v1/passenger-reports/mine',
        (data) {
          final map = data as Map<String, dynamic>? ?? <String, dynamic>{};
          final rows = map['reports'] as List<dynamic>? ?? const [];
          return rows
              .whereType<Map<String, dynamic>>()
              .map((row) => PassengerPhotoReport.fromServerJson(
                    row,
                    baseUrl: _baseUrl,
                  ))
              .toList();
        },
      );

  // ---- Feedback, experiences & social links (v2.13.3) ---------------------

  /// POST /api/v1/feedback — rating (0–5) + message; guests allowed.
  Future<void> submitFeedback({
    required String type,
    required String message,
    int rating = 0,
  }) async {
    await _post<dynamic>(
      '/api/v1/feedback',
      (data) => data,
      body: {
        'type': type,
        'message': message,
        'rating': rating,
        'app_version': AppConfig.appVersion,
      },
    );
  }

  /// GET /api/v1/social — official social + store links.
  Future<SocialLinks> getSocialLinks() => _get<SocialLinks>(
        '/api/v1/social',
        (data) {
          final map = data as Map<String, dynamic>? ?? <String, dynamic>{};
          return SocialLinks.fromJson(map);
        },
      );

  String experiencePhotoUrl(int serverId) =>
      '$_baseUrl/api/v1/experiences/photo/$serverId';

  /// Visitor counter (v2.14.1): anonymous heartbeat. The server
  /// stores only a hash of [visitorId]; counts are real.
  Future<VisitorStats> visitorHeartbeat(String visitorId) =>
      _post<VisitorStats>(
        '/api/v1/visitors/heartbeat',
        (data) => VisitorStats.fromJson(
            data as Map<String, dynamic>? ?? <String, dynamic>{}),
        body: {'visitor_id': visitorId, 'platform': 'app'},
      );

  Future<VisitorStats> getVisitorStats() => _get<VisitorStats>(
        '/api/v1/visitors/stats',
        (data) => VisitorStats.fromJson(
            data as Map<String, dynamic>? ?? <String, dynamic>{}),
      );

  // ---- Passenger Diary (v2.15.0) ----
  Future<DiaryCaptcha> getDiaryCaptcha() => _get<DiaryCaptcha>(
        '/api/v1/diary/captcha',
        (data) => DiaryCaptcha.fromJson(
            data as Map<String, dynamic>? ?? <String, dynamic>{}),
      );

  Future<List<DiaryPost>> getDiaryPosts() => _get<List<DiaryPost>>(
        '/api/v1/diary',
        (data) {
          final map = data as Map<String, dynamic>? ?? <String, dynamic>{};
          final list = map['posts'] as List<dynamic>? ?? const [];
          return list
              .whereType<Map<String, dynamic>>()
              .map(DiaryPost.fromJson)
              .toList();
        },
      );

  Future<DiaryPost> postDiary({
    required String name,
    required String nickname,
    required String identity,
    required String facebookUrl,
    required bool fbPublic,
    required String story,
    required int captchaAnswer,
    required DiaryCaptcha captcha,
  }) =>
      _post<DiaryPost>(
        '/api/v1/diary',
        (data) => DiaryPost.fromJson(
            data as Map<String, dynamic>? ?? <String, dynamic>{}),
        body: {
          'name': name,
          'nickname': nickname,
          'identity': identity,
          'facebook_url': facebookUrl,
          'fb_public': fbPublic,
          'story': story,
          'captcha_answer': captchaAnswer,
          'captcha_token': captcha.token,
          'captcha_expires': captcha.expires,
          'website': '',
        },
      );

  Future<void> reportDiaryPost(int id) => _post<void>(
        '/api/v1/diary/report/$id',
        (_) {},
        body: const {},
      );

  Future<List<ServerLeaderboardEntry>> getLeaderboard() =>
      _get<List<ServerLeaderboardEntry>>(
        '/api/v1/leaderboard',
        (data) {
          final map = data as Map<String, dynamic>? ?? <String, dynamic>{};
          final list = map['entries'] as List<dynamic>? ?? const [];
          return list
              .whereType<Map<String, dynamic>>()
              .map(ServerLeaderboardEntry.fromJson)
              .toList();
        },
      );

  Future<CrowdingForecast> getCrowdingForecast(String trainNumber) =>
      _get<CrowdingForecast>(
        '/api/v1/crowding/forecast/$trainNumber',
        (data) => CrowdingForecast.fromJson(
            data as Map<String, dynamic>? ?? <String, dynamic>{}),
      );

  /// GET /api/v1/experiences — approved experiences only.
  Future<List<JourneyExperience>> getExperiences({
    String? trainSlug,
    String? stationSlug,
  }) {
    final params = <String>[
      if (trainSlug != null && trainSlug.isNotEmpty) 'train=$trainSlug',
      if (stationSlug != null && stationSlug.isNotEmpty)
        'station=$stationSlug',
    ];
    final path = params.isEmpty
        ? '/api/v1/experiences'
        : '/api/v1/experiences?${params.join('&')}';
    return _get<List<JourneyExperience>>(
      path,
      (data) {
        final map = data as Map<String, dynamic>? ?? <String, dynamic>{};
        final rows = map['experiences'] as List<dynamic>? ?? const [];
        return rows
            .whereType<Map<String, dynamic>>()
            .map((row) =>
                JourneyExperience.fromServerJson(row, baseUrl: _baseUrl))
            .where((e) => e.isApproved)
            .toList();
      },
    );
  }

  /// GET /api/v1/experiences/mine — own experiences, all states.
  Future<List<JourneyExperience>> getMyExperiences() =>
      _get<List<JourneyExperience>>(
        '/api/v1/experiences/mine',
        (data) {
          final map = data as Map<String, dynamic>? ?? <String, dynamic>{};
          final rows = map['experiences'] as List<dynamic>? ?? const [];
          return rows
              .whereType<Map<String, dynamic>>()
              .map((row) =>
                  JourneyExperience.fromServerJson(row, baseUrl: _baseUrl))
              .toList();
        },
      );

  /// POST /api/v1/experiences (auth + CSRF, multipart, photo
  /// optional). The server stores it PENDING for moderation.
  Future<JourneyExperience> submitExperience({
    required String title,
    required String body,
    required int rating,
    String trainNumber = '',
    String stationSlug = '',
    String stationName = '',
    String? photoPath,
  }) {
    return _postMultipart<JourneyExperience>(
      '/api/v1/experiences',
      (data) {
        final map = data as Map<String, dynamic>? ?? <String, dynamic>{};
        final row = map['experience'] as Map<String, dynamic>? ?? map;
        return JourneyExperience.fromServerJson(row, baseUrl: _baseUrl);
      },
      buildFormData: () async {
        final fields = <String, dynamic>{
          'title': title,
          'body': body,
          'rating': '$rating',
          if (trainNumber.isNotEmpty) 'train_number': trainNumber,
          if (stationSlug.isNotEmpty) 'station_slug': stationSlug,
          if (stationName.isNotEmpty) 'station_name': stationName,
        };
        if (photoPath != null && photoPath.isNotEmpty) {
          fields['photo'] = await MultipartFile.fromFile(
            photoPath,
            filename: photoFilenameForPath(photoPath),
            contentType: DioMediaType.parse(photoContentTypeForPath(photoPath)),
          );
        }
        return FormData.fromMap(fields);
      },
    );
  }

  // ---- Delay observations (server) ---------------------------------------
  //
  // GET /api/v1/delays/{train}: user-reported delay observations
  // derived server-side from live reports. Historical estimates
  // only — the delay prediction built on them is labelled as such
  // and is never presented as live status.

  /// Server delay observations for one train, newest first.
  /// [stationNameEn] falls back to the station slug (the endpoint
  /// does not send display names); the prediction UI shows only
  /// the median and the sample count.
  Future<List<DelayObservation>> getDelayObservations(
    String trainSlug,
  ) =>
      _get<List<DelayObservation>>(
        '/api/v1/delays/$trainSlug',
        (data) {
          final map = data as Map<String, dynamic>? ?? <String, dynamic>{};
          final train = map['train'] as Map<String, dynamic>? ??
              <String, dynamic>{};
          final trainNumber = train['number']?.toString() ?? '';
          final rows = map['observations'] as List<dynamic>? ?? const [];
          return rows.whereType<Map<String, dynamic>>().map((row) {
            final stationSlug = row['station_slug'] as String? ?? '';
            return DelayObservation(
              trainSlug: trainSlug,
              trainNumber: trainNumber,
              stationSlug: stationSlug,
              stationNameEn: stationSlug,
              delayMinutes: (row['delay_minutes'] as num?)?.toInt() ?? 0,
              observedAt:
                  DateTime.tryParse(row['observed_at'] as String? ?? '') ??
                      DateTime.fromMillisecondsSinceEpoch(0),
            );
          }).toList();
        },
      );
}
