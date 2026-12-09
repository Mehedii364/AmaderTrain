import 'dart:io';
import 'dart:typed_data';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:train_tracker_bd/services/api_service.dart';

/// Challenge page shaped like the live iFastNet/InfinityFree page
/// (captured 2026-12-09): external aes.js, inline toNumbers values,
/// `__test` cookie set from slowAES.decrypt(c, 2, a, b), redirect
/// to the same URL with `?i=1`.
String challengeHtml(String a, String b, String c) =>
    '<html><body><script type="text/javascript" src="/aes.js" ></script>'
    '<script>function toNumbers(d){var e=[];d.replace(/(..)/g,'
    'function(d){e.push(parseInt(d,16))});return e}'
    'function toHex(){for(var d=[],e="",f=0;f<d.length;f++)'
    'e+=(16>d[f]?"0":"")+d[f].toString(16);return e.toLowerCase()}'
    'var a=toNumbers("$a"),b=toNumbers("$b"),c=toNumbers("$c");'
    'document.cookie="__test="+toHex(slowAES.decrypt(c,2,a,b))+'
    '"; expires=Thu, 31-Dec-37 23:55:55 GMT; path=/";'
    'location.href="https://amadertrain.site.je/api/v1/health?i=1";'
    '</script></body></html>';

/// Fake transport: answers the browser-check page until the request
/// carries the solved `__test` cookie AND the `?i=1` parameter the
/// challenge page's own redirect uses; then answers JSON.
class ChallengeAdapter implements HttpClientAdapter {
  ChallengeAdapter({this.alwaysChallenge = false, this.plainHtmlError = false});

  final bool alwaysChallenge;
  final bool plainHtmlError;
  final List<RequestOptions> requests = [];

  static const a = 'f655ba9d09a112d4968c63579db590b4';
  static const b = '98344c2eee86c3994890592585b49f80';
  static const c = 'adae591697e487a42bf972b816673a57';

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    if (plainHtmlError) {
      return ResponseBody.fromString(
        '<html><body>Service unavailable</body></html>',
        200,
        headers: {
          Headers.contentTypeHeader: ['text/html'],
        },
      );
    }
    final cookie =
        (options.headers['cookie'] ?? options.headers['Cookie'] ?? '')
            .toString();
    final solved = cookie.contains('__test=') &&
        options.uri.queryParameters['i'] == '1';
    if (solved && !alwaysChallenge) {
      return ResponseBody.fromString(
        '{"ok":true,"data":{"status":"ok"}}',
        200,
        headers: {
          Headers.contentTypeHeader: ['application/json; charset=utf-8'],
        },
      );
    }
    return ResponseBody.fromString(
      challengeHtml(a, b, c),
      200,
      headers: {
        Headers.contentTypeHeader: ['text/html'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

ApiService apiWithAdapter(ChallengeAdapter adapter) {
  final dir = Directory.systemTemp.createTempSync('at_challenge_test');
  final jar = PersistCookieJar(
    ignoreExpires: true,
    storage: FileStorage('${dir.path}/.cookies'),
  );
  final dio = Dio(
    BaseOptions(
      baseUrl: 'https://amadertrain.site.je',
      headers: <String, dynamic>{
        'Accept': 'application/json',
        'Content-Type': 'application/json',
      },
    ),
  );
  dio.interceptors.add(CookieManager(jar));
  dio.httpClientAdapter = adapter;
  return ApiService(dio: dio, jar: jar);
}

void main() {
  group('host browser-check parsing', () {
    test('detects the challenge page and only the challenge page', () {
      expect(
        ApiService.looksLikeChallenge(
          challengeHtml('aa', 'bb', 'cc'),
        ),
        isTrue,
      );
      expect(ApiService.looksLikeChallenge('{"ok":true}'), isFalse);
      expect(ApiService.looksLikeChallenge({'ok': true}), isFalse);
      expect(ApiService.looksLikeChallenge(null), isFalse);
    });

    test('reads the cookie name from the page, defaulting to __test', () {
      expect(
        ApiService.challengeCookieName(challengeHtml('aa', 'bb', 'cc')),
        '__test',
      );
      expect(ApiService.challengeCookieName('<html></html>'), '__test');
    });

    test('decrypts the captured live vector to the openssl-verified value',
        () {
      // a/b/c captured from the live challenge page on 2026-12-09.
      // Expected plaintext verified independently with
      // `openssl enc -aes-128-cbc -d -nopad`.
      final values = ApiService.challengeCookieValues(
        challengeHtml(
          'f655ba9d09a112d4968c63579db590b4',
          '98344c2eee86c3994890592585b49f80',
          'adae591697e487a42bf972b816673a57',
        ),
      );
      expect(values, isNotEmpty);
      expect(values.first, '022ef3c12de3c917c25b19f8e2e74f0b');
    });

    test('round-trip: known key/IV/plaintext decrypts back to the plaintext',
        () {
      // key 000102..0f, IV 101112..1f, plaintext 202122..2f,
      // ciphertext produced by openssl AES-128-CBC (no padding).
      final values = ApiService.challengeCookieValues(
        challengeHtml(
          '000102030405060708090a0b0c0d0e0f',
          '101112131415161718191a1b1c1d1e1f',
          '9bb5f601884fcd6f6e29b23f82cca77a',
        ),
      );
      expect(values.first, '202122232425262728292a2b2c2d2e2f');
    });

    test('returns no candidates for a page without three values', () {
      expect(
        ApiService.challengeCookieValues('<html>no challenge</html>'),
        isEmpty,
      );
    });
  });

  group('challenge retry through the API client', () {
    test('solves the challenge, retries with cookie + ?i=1, returns JSON',
        () async {
      final adapter = ChallengeAdapter();
      final api = apiWithAdapter(adapter);

      final health = await api.health();

      expect(health['status'], 'ok');
      expect(adapter.requests.length, greaterThanOrEqualTo(2));
      final retry = adapter.requests.last;
      expect(retry.uri.queryParameters['i'], '1');
      final retryCookie =
          (retry.headers['cookie'] ?? retry.headers['Cookie'] ?? '')
              .toString();
      expect(retryCookie, contains('__test='));
    });

    test('unsolvable challenge surfaces CHALLENGE_FAILED, never credentials',
        () async {
      final adapter = ChallengeAdapter(alwaysChallenge: true);
      final api = apiWithAdapter(adapter);

      await expectLater(
        api.health(),
        throwsA(
          isA<ApiException>()
              .having((e) => e.code, 'code', 'CHALLENGE_FAILED')
              .having(
                (e) => e.message,
                'message',
                isNot(contains('পাসওয়ার্ড')),
              ),
        ),
      );
    });

    test('non-JSON non-challenge body surfaces INVALID_RESPONSE', () async {
      final adapter = ChallengeAdapter(plainHtmlError: true);
      final api = apiWithAdapter(adapter);

      await expectLater(
        api.health(),
        throwsA(
          isA<ApiException>()
              .having((e) => e.code, 'code', 'INVALID_RESPONSE')
              .having(
                (e) => e.message,
                'message',
                isNot(contains('পাসওয়ার্ড')),
              ),
        ),
      );
    });
  });
}
