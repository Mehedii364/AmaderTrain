import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';
import 'package:path_provider/path_provider.dart';

import '../config/app_config.dart';
import '../models/admin.dart';
import '../models/announcement.dart';
import '../models/live_report.dart';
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
      message: 'Unexpected response from server.',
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
  final error = json['error'];
  if (error is Map<String, dynamic>) {
    return ApiEnvelope<T>(
      ok: false,
      error: ApiException(
        code: error['code']?.toString() ?? 'UNKNOWN_ERROR',
        message: error['message']?.toString() ?? 'Something went wrong.',
        fields: error['fields'] as Map<String, dynamic>?,
      ),
    );
  }
  return ApiEnvelope<T>(
    ok: false,
    error: ApiException(code: 'UNKNOWN_ERROR', message: 'Something went wrong.'),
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

/// HTTP client for the Amader Train PHP backend.
///
/// Auth is a cookie session (persisted with PersistCookieJar) plus a CSRF
/// token fetched from GET /api/v1/csrf and sent as `X-CSRF-Token` on every
/// POST. On a 401 with code UNAUTHENTICATED, [onUnauthenticated] is called
/// so the auth state can be cleared and the login screen shown.
class ApiService {
  ApiService({Dio? dio, String? baseUrl})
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
            ) {
    _dio.interceptors.add(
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
    return ApiService(dio: dio, baseUrl: baseUrl);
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
        message: 'Server error (${response.statusCode ?? 'unknown'}).',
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
            'Could not reach the server. Check your connection and try again.',
      );
    }
    return const ApiException(
      code: 'NETWORK_ERROR',
      message: 'Could not reach the server. Check your connection and try again.',
    );
  }

  Future<T> _get<T>(String path, T Function(dynamic data) parse,
      {Map<String, dynamic>? queryParameters}) async {
    try {
      final response =
          await _dio.get<dynamic>(path, queryParameters: queryParameters);
      final envelope = parseEnvelope<T>(response.data, parse);
      if (envelope.ok) {
        return envelope.data as T;
      }
      throw envelope.error ??
          const ApiException(
              code: 'UNKNOWN_ERROR', message: 'Something went wrong.');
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
      final response =
          await _dio.get<dynamic>(path, queryParameters: queryParameters);
      final envelope = parseEnvelope<PagedResult<T>>(response.data, (data) {
        final items = (data as List<dynamic>? ?? [])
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
              code: 'UNKNOWN_ERROR', message: 'Something went wrong.');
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
      final response = await _dio.post<dynamic>(path, data: body ?? {});
      final envelope = parseEnvelope<T>(response.data, parse);
      if (envelope.ok) {
        return envelope.data as T;
      }
      throw envelope.error ??
          const ApiException(
              code: 'UNKNOWN_ERROR', message: 'Something went wrong.');
    } on DioException catch (e) {
      throw _mapDioError(e);
    }
  }

  /// Fetches a CSRF token if none is cached. Called before every POST.
  Future<void> ensureCsrfToken() async {
    if (_csrfToken != null) return;
    final token = await _get<String>('/api/v1/csrf', (data) {
      final map = data as Map<String, dynamic>? ?? <String, dynamic>{};
      return map['csrf_token'] as String? ?? '';
    });
    if (token.isEmpty) {
      throw const ApiException(
        code: 'CSRF_FAILED',
        message: 'Could not start a secure session. Please try again.',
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
        (data) => User.fromJson(
            ((data as Map<String, dynamic>?)?['user']
                    as Map<String, dynamic>?) ??
                <String, dynamic>{}),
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
        (data) => AdminUser.fromJson(
            ((data as Map<String, dynamic>?)?['user']
                    as Map<String, dynamic>?) ??
                <String, dynamic>{}),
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
        (data) => AdminUser.fromJson(
            ((data as Map<String, dynamic>?)?['user']
                    as Map<String, dynamic>?) ??
                <String, dynamic>{}),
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
        (data) => PointsRules.fromJson(
            data as Map<String, dynamic>? ?? <String, dynamic>{}),
      );

  Future<PointsRules> adminSetPointsRules(PointsRules rules) =>
      _post<PointsRules>(
        '/api/v1/admin/points-rules',
        (data) => PointsRules.fromJson(
            data as Map<String, dynamic>? ?? <String, dynamic>{}),
        body: rules.toJson(),
      );

  /// Public announcements feed (any signed-in user).
  Future<List<Announcement>> getAnnouncements() => _get<List<Announcement>>(
        '/api/v1/announcements',
        (data) => (data as List<dynamic>? ?? [])
            .whereType<Map<String, dynamic>>()
            .map(Announcement.fromJson)
            .toList(),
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
        '/api/v1/trains/$slug/live',
        (data) => TrainLiveStatus.fromJson(
            data as Map<String, dynamic>? ?? <String, dynamic>{}),
      );

  /// All trains with a recent user-reported position. Expired reports are
  /// filtered out client-side too, so no stale dot stays on the map.
  Future<List<LiveReport>> getAllLive() async {
    final reports = await _get<List<LiveReport>>(
      '/api/v1/live',
      (data) => (data as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>()
          .map(LiveReport.fromJson)
          .toList(),
    );
    final now = DateTime.now();
    return reports.where((r) => r.isActiveAt(now)).toList();
  }

  Future<SharedReport> shareLocation({
    required String slug,
    required double lat,
    required double lng,
    double? speedKmh,
  }) =>
      _post<SharedReport>(
        '/api/v1/trains/$slug/share-location',
        (data) => SharedReport.fromJson(
            ((data as Map<String, dynamic>?)?['report']
                    as Map<String, dynamic>?) ??
                <String, dynamic>{}),
        body: {
          'lat': lat,
          'lng': lng,
          if (speedKmh != null) 'speed_kmh': speedKmh,
        },
      );
}
