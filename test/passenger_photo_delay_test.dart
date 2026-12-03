import 'package:flutter_test/flutter_test.dart';
import 'package:train_tracker_bd/models/crowding.dart';
import 'package:train_tracker_bd/models/journey.dart';
import 'package:train_tracker_bd/models/passenger_photo_report.dart';
import 'package:train_tracker_bd/services/api_service.dart';
import 'package:train_tracker_bd/services/delay_prediction_service.dart';

void main() {
  DelayObservation obs(int delayMinutes) => DelayObservation(
        trainSlug: '701-subarna-express',
        trainNumber: '701',
        stationSlug: 'dhaka',
        stationNameEn: 'Dhaka',
        delayMinutes: delayMinutes,
        observedAt: DateTime(2026, 12, 1, 10),
      );

  group('medianOf', () {
    test('empty list has no median', () {
      expect(medianOf(const []), isNull);
    });

    test('odd count takes the middle value', () {
      expect(medianOf([30, 5, 12]), 12);
    });

    test('even count averages the two middle values', () {
      expect(medianOf([10, 20, 30, 41]), 25);
    });

    test('single value is its own median', () {
      expect(medianOf([7]), 7);
    });

    test('does not mutate the input order', () {
      final values = [30, 5, 12];
      medianOf(values);
      expect(values, [30, 5, 12]);
    });
  });

  group('predictFromObservations', () {
    test('no observations: insufficient, no median', () {
      final prediction = predictFromObservations(const []);
      expect(prediction.sampleCount, 0);
      expect(prediction.sufficient, isFalse);
      expect(prediction.medianMinutes, isNull);
      expect(prediction.roundedMedianMinutes, isNull);
      expect(prediction.summaryKey, 'delay_prediction_insufficient');
      expect(prediction.source, DelayPredictionSource.none);
    });

    test('four observations are still insufficient', () {
      final prediction =
          predictFromObservations([obs(10), obs(12), obs(14), obs(16)]);
      expect(prediction.sampleCount, 4);
      expect(prediction.sufficient, isFalse);
      // The median must not leak to the UI below the threshold.
      expect(prediction.medianMinutes, isNull);
      expect(prediction.summaryKey, 'delay_prediction_insufficient');
    });

    test('five observations produce the median prediction', () {
      final prediction = predictFromObservations(
        [obs(5), obs(10), obs(15), obs(20), obs(60)],
      );
      expect(prediction.sampleCount, 5);
      expect(prediction.sufficient, isTrue);
      expect(prediction.medianMinutes, 15);
      expect(prediction.roundedMedianMinutes, 15);
      expect(prediction.summaryKey, 'delay_prediction_late');
    });

    test('even sample averages the middle pair and rounds', () {
      final prediction = predictFromObservations(
        [obs(10), obs(11), obs(12), obs(13), obs(14), obs(15)],
      );
      expect(prediction.medianMinutes, 12.5);
      expect(prediction.roundedMedianMinutes, 13);
    });

    test('zero median reads as usually on time', () {
      final prediction = predictFromObservations(
        [obs(0), obs(0), obs(0), obs(5), obs(5)],
      );
      expect(prediction.sufficient, isTrue);
      expect(prediction.summaryKey, 'delay_prediction_on_time');
    });

    test('negative median reads as usually early', () {
      final prediction = predictFromObservations(
        [obs(-10), obs(-5), obs(-5), obs(0), obs(0)],
      );
      expect(prediction.roundedMedianMinutes, -5);
      expect(prediction.summaryKey, 'delay_prediction_early');
    });

    test('custom minSamples is honoured', () {
      final prediction = predictFromObservations(
        [obs(10), obs(20)],
        minSamples: 2,
      );
      expect(prediction.sufficient, isTrue);
      expect(prediction.medianMinutes, 15);
    });
  });

  group('chooseObservations', () {
    test('server observations win when present', () {
      final chosen = chooseObservations(
        server: [obs(10)],
        local: [obs(1), obs(2)],
      );
      expect(chosen.source, DelayPredictionSource.server);
      expect(chosen.observations.length, 1);
    });

    test('local observations are the fallback', () {
      final chosen = chooseObservations(server: const [], local: [obs(3)]);
      expect(chosen.source, DelayPredictionSource.local);
      expect(chosen.observations.length, 1);
    });
  });

  group('PassengerPhotoReport JSON', () {
    final crowding = PassengerPhotoReport(
      id: 'local-1',
      trainSlug: '701-subarna-express',
      trainNumber: '701',
      kind: PassengerPhotoKind.crowding,
      coach: 'ক',
      level: CrowdLevel.crowded,
      localPhotoPath: '/docs/passenger_photos/pr-1.jpg',
      reportedAt: DateTime.utc(2026, 12, 2, 10, 30),
      status: PassengerPhotoStatus.pendingUpload,
      deviceId: 'device-123',
      uploadErrorCode: 'NETWORK_ERROR',
    );

    test('crowding report round-trips', () {
      final restored = PassengerPhotoReport.fromJson(crowding.toJson());
      expect(restored.id, 'local-1');
      expect(restored.trainSlug, '701-subarna-express');
      expect(restored.trainNumber, '701');
      expect(restored.kind, PassengerPhotoKind.crowding);
      expect(restored.coach, 'ক');
      expect(restored.level, CrowdLevel.crowded);
      expect(restored.cleanlinessScore, isNull);
      expect(restored.localPhotoPath, '/docs/passenger_photos/pr-1.jpg');
      expect(restored.reportedAt, DateTime.utc(2026, 12, 2, 10, 30));
      expect(restored.status, PassengerPhotoStatus.pendingUpload);
      expect(restored.deviceId, 'device-123');
      expect(restored.uploadErrorCode, 'NETWORK_ERROR');
      expect(restored.isPubliclyVisible, isFalse);
      expect(restored.isValidForUpload, isTrue);
      expect(restored.validationErrorKey, isNull);
    });

    test('cleanliness report round-trips with its score', () {
      final report = PassengerPhotoReport(
        id: 'local-2',
        serverId: 42,
        trainSlug: '701-subarna-express',
        trainNumber: '701',
        kind: PassengerPhotoKind.cleanliness,
        coach: 'all',
        cleanlinessScore: 2,
        localPhotoPath: '/docs/passenger_photos/pr-2.png',
        photoUrl: 'https://amadertrain.site.je/api/v1/passenger-reports/photo/42',
        reportedAt: DateTime.utc(2026, 12, 2, 11),
        status: PassengerPhotoStatus.approved,
        deviceId: 'device-123',
      );
      final restored = PassengerPhotoReport.fromJson(report.toJson());
      expect(restored.serverId, 42);
      expect(restored.kind, PassengerPhotoKind.cleanliness);
      expect(restored.cleanlinessScore, 2);
      expect(restored.level, isNull);
      expect(restored.status, PassengerPhotoStatus.approved);
      expect(restored.isPubliclyVisible, isTrue);
      expect(restored.isValidForUpload, isTrue);
    });

    test('unknown status never parses as public', () {
      final json = crowding.toJson()..['status'] = 'something_new';
      final restored = PassengerPhotoReport.fromJson(json);
      expect(restored.status, PassengerPhotoStatus.pendingUpload);
      expect(restored.isPubliclyVisible, isFalse);
    });

    test('validation flags missing photo, level and score', () {
      final noPhoto = PassengerPhotoReport(
        id: 'x',
        trainSlug: 's',
        trainNumber: '701',
        kind: PassengerPhotoKind.crowding,
        level: CrowdLevel.full,
        reportedAt: DateTime.utc(2026),
        status: PassengerPhotoStatus.pendingUpload,
        deviceId: 'd',
      );
      expect(noPhoto.isValidForUpload, isFalse);
      expect(noPhoto.validationErrorKey, 'photo_need_photo');

      final noLevel = PassengerPhotoReport(
        id: 'x',
        trainSlug: 's',
        trainNumber: '701',
        kind: PassengerPhotoKind.crowding,
        localPhotoPath: '/tmp/p.jpg',
        reportedAt: DateTime.utc(2026),
        status: PassengerPhotoStatus.pendingUpload,
        deviceId: 'd',
      );
      expect(noLevel.validationErrorKey, 'photo_need_level');

      final badScore = PassengerPhotoReport(
        id: 'x',
        trainSlug: 's',
        trainNumber: '701',
        kind: PassengerPhotoKind.cleanliness,
        cleanlinessScore: 6,
        localPhotoPath: '/tmp/p.jpg',
        reportedAt: DateTime.utc(2026),
        status: PassengerPhotoStatus.pendingUpload,
        deviceId: 'd',
      );
      expect(badScore.isValidForUpload, isFalse);
      expect(badScore.validationErrorKey, 'photo_need_score');
    });

    test('fromServerJson maps the server row and absolutises the URL', () {
      final report = PassengerPhotoReport.fromServerJson(
        {
          'id': 7,
          'train_number': '701',
          'train_slug': '701-subarna-express',
          'kind': 'cleanliness',
          'coach': 'খ',
          'level': null,
          'cleanliness_score': 4,
          'photo_url': 'api/v1/passenger-reports/photo/7',
          'reported_at': '2026-12-02T10:30:00Z',
          'status': 'approved',
          'is_user_reported': true,
        },
        baseUrl: 'https://amadertrain.site.je',
      );
      expect(report.id, 'srv-7');
      expect(report.serverId, 7);
      expect(report.kind, PassengerPhotoKind.cleanliness);
      expect(report.coach, 'খ');
      expect(report.cleanlinessScore, 4);
      expect(
        report.photoUrl,
        'https://amadertrain.site.je/api/v1/passenger-reports/photo/7',
      );
      expect(report.status, PassengerPhotoStatus.approved);
      expect(report.isPubliclyVisible, isTrue);
      expect(report.reportedAt, DateTime.utc(2026, 12, 2, 10, 30));
    });
  });

  group('passenger photo upload form fields', () {
    PassengerPhotoReport report({
      required PassengerPhotoKind kind,
      CrowdLevel? level,
      int? score,
    }) =>
        PassengerPhotoReport(
          id: 'local-9',
          trainSlug: '701-subarna-express',
          trainNumber: '701',
          kind: kind,
          coach: 'গ',
          level: level,
          cleanlinessScore: score,
          localPhotoPath: '/tmp/p.jpg',
          reportedAt: DateTime.utc(2026, 12, 2, 10, 30),
          status: PassengerPhotoStatus.pendingUpload,
          deviceId: 'device-123',
        );

    test('crowding sends level and no score', () {
      final fields = buildPassengerPhotoFormFields(
        report(kind: PassengerPhotoKind.crowding, level: CrowdLevel.full),
      );
      expect(fields['kind'], 'crowding');
      expect(fields['level'], 'full');
      expect(fields.containsKey('cleanliness_score'), isFalse);
      expect(fields['coach'], 'গ');
      expect(fields['device_id'], 'device-123');
      expect(fields['reported_at'], '2026-12-02T10:30:00.000Z');
    });

    test('cleanliness sends score and no level', () {
      final fields = buildPassengerPhotoFormFields(
        report(kind: PassengerPhotoKind.cleanliness, score: 3),
      );
      expect(fields['kind'], 'cleanliness');
      expect(fields['cleanliness_score'], '3');
      expect(fields.containsKey('level'), isFalse);
    });

    test('content type and filename follow the extension', () {
      expect(photoContentTypeForPath('/a/b.JPG'), 'image/jpeg');
      expect(photoContentTypeForPath('/a/b.png'), 'image/png');
      expect(photoContentTypeForPath('/a/b.webp'), 'image/webp');
      expect(photoContentTypeForPath('/a/b'), 'image/jpeg');
      expect(photoFilenameForPath('/a/b.png'), 'photo.png');
      expect(photoFilenameForPath('/a/b.webp'), 'photo.webp');
      expect(photoFilenameForPath('/a/b.jpeg'), 'photo.jpg');
    });
  });

  group('parseEnvelope PHP bare-payload compatibility', () {
    test('bare success payload is treated as data', () {
      final envelope = parseEnvelope<Map<String, dynamic>>(
        {
          'user': {'id': 1, 'name': 'Test'},
          'csrf': 'abc',
        },
        (data) => data as Map<String, dynamic>,
      );
      expect(envelope.ok, isTrue);
      expect((envelope.data!['user'] as Map)['id'], 1);
    });

    test('bare error payload still parses as an error', () {
      final envelope = parseEnvelope<Map<String, dynamic>>(
        {
          'error': {'code': 'UNAUTHENTICATED', 'message': 'Log in first.'},
        },
        (data) => data as Map<String, dynamic>,
      );
      expect(envelope.ok, isFalse);
      expect(envelope.error!.code, 'UNAUTHENTICATED');
    });

    test('data without ok is still an error (strict envelope)', () {
      final envelope = parseEnvelope<String>(
        {'data': 'x'},
        (data) => data.toString(),
      );
      expect(envelope.ok, isFalse);
      expect(envelope.error!.code, 'UNKNOWN_ERROR');
    });
  });
}
