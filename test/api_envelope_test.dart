import 'package:flutter_test/flutter_test.dart';
import 'package:train_tracker_bd/services/api_service.dart';

void main() {
  group('parseEnvelope', () {
    test('parses a successful envelope with data', () {
      final envelope = parseEnvelope<Map<String, dynamic>>(
        {
          'ok': true,
          'data': {'status': 'ok', 'time': '2026-11-16T10:00:00Z'},
          'meta': {'page': 1, 'per_page': 20, 'total': 1},
        },
        (data) => data as Map<String, dynamic>,
      );

      expect(envelope.ok, isTrue);
      expect(envelope.data, {'status': 'ok', 'time': '2026-11-16T10:00:00Z'});
      expect(envelope.meta?['total'], 1);
      expect(envelope.error, isNull);
    });

    test('parses a successful envelope with a list', () {
      final envelope = parseEnvelope<List<int>>(
        {
          'ok': true,
          'data': [1, 2, 3],
        },
        (data) => (data as List<dynamic>).cast<int>(),
      );

      expect(envelope.ok, isTrue);
      expect(envelope.data, [1, 2, 3]);
    });

    test('parses an error envelope with code, message and fields', () {
      final envelope = parseEnvelope<Map<String, dynamic>>(
        {
          'ok': false,
          'error': {
            'code': 'VALIDATION_FAILED',
            'message': 'Email is required.',
            'fields': {'email': 'Required'},
          },
        },
        (data) => data as Map<String, dynamic>,
      );

      expect(envelope.ok, isFalse);
      expect(envelope.data, isNull);
      expect(envelope.error, isNotNull);
      expect(envelope.error!.code, 'VALIDATION_FAILED');
      expect(envelope.error!.message, 'Email is required.');
      expect(envelope.error!.fields, {'email': 'Required'});
    });

    test('parses an error envelope without fields', () {
      final envelope = parseEnvelope<String>(
        {
          'ok': false,
          'error': {
            'code': 'INVALID_CREDENTIALS',
            'message': 'Invalid email or password.',
          },
        },
        (data) => data.toString(),
      );

      expect(envelope.ok, isFalse);
      expect(envelope.error!.code, 'INVALID_CREDENTIALS');
      expect(envelope.error!.fields, isNull);
    });

    test('throws ApiException for a non-object response', () {
      expect(
        () => parseEnvelope<String>('not json', (data) => data.toString()),
        throwsA(isA<ApiException>()),
      );
    });

    test('missing ok flag is treated as an error', () {
      final envelope = parseEnvelope<String>(
        {'data': 'x'},
        (data) => data.toString(),
      );
      expect(envelope.ok, isFalse);
      expect(envelope.error!.code, 'UNKNOWN_ERROR');
    });
  });
}
