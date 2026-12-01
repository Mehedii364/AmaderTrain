import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:train_tracker_bd/services/api_service.dart';

void main() {
  group('csrfHeaders', () {
    test('returns the X-CSRF-Token header when a token exists', () {
      expect(
        csrfHeaders('token-123'),
        {'X-CSRF-Token': 'token-123'},
      );
    });

    test('returns an empty map when there is no token', () {
      expect(csrfHeaders(null), isEmpty);
      expect(csrfHeaders(''), isEmpty);
    });
  });

  group('ApiService CSRF interceptor', () {
    test('adds the X-CSRF-Token header to POST requests', () async {
      String? capturedToken;
      final dio = Dio(BaseOptions(baseUrl: 'https://example.invalid'));
      final api = ApiService(dio: dio);
      // The mock adapter is added after the ApiService interceptor, so the
      // CSRF interceptor runs first and the mock observes its header.
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            capturedToken = options.headers['X-CSRF-Token'] as String?;
            handler.resolve(
              Response<Map<String, dynamic>>(
                requestOptions: options,
                data: {
                  'ok': true,
                  'data': {'csrf_token': 'fresh-token'},
                },
                statusCode: 200,
              ),
            );
          },
        ),
      );

      // Fetching the token populates the interceptor's cached token.
      await api.ensureCsrfToken();
      expect(api.csrfToken, 'fresh-token');

      // A subsequent POST must carry the header. The mock adapter above
      // resolves every request, so the POST succeeds with fake data.
      await api.logout();
      expect(capturedToken, 'fresh-token');
    });
  });
}
