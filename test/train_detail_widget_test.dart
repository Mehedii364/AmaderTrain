import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:train_tracker_bd/models/train.dart';
import 'package:train_tracker_bd/providers/app_state.dart';
import 'package:train_tracker_bd/screens/train_detail_screen.dart';
import 'package:train_tracker_bd/services/api_service.dart';
import 'package:train_tracker_bd/services/chat_service.dart';
import 'package:train_tracker_bd/services/crowding_service.dart';
import 'package:train_tracker_bd/services/favourites_service.dart';
import 'package:train_tracker_bd/services/local_data_service.dart';
import 'package:train_tracker_bd/services/smart_alert_service.dart';
import 'package:train_tracker_bd/services/trip_budget_service.dart';
import 'package:train_tracker_bd/services/vote_service.dart';
import 'package:train_tracker_bd/services/weather_service.dart';

/// Fake API that returns a train with no schedule — no network involved.
class FakeApiService extends ApiService {
  FakeApiService() : super(dio: Dio());

  @override
  Future<TrainDetail> getTrainDetail(String slug) async {
    return TrainDetail.fromJson({
      'train': {
        'id': 10,
        'slug': slug,
        'train_number': '701',
        'name_en': 'Example Express',
        'name_bn': 'উদাহরণ এক্সপ্রেস',
        'train_type': 'intercity',
        'origin': null,
        'destination': null,
        'off_day': null,
        'schedule_available': false,
        'schedule_updated_at': null,
        'source_name': null,
      },
      'stops': [],
      'fares': [],
      'schedule_available': false,
    });
  }
}

void main() {
  testWidgets(
    'train detail shows "Schedule not available yet" and no times or fares '
    'when schedule_available is false',
    (tester) async {
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AppState>(create: (_) => AppState()),
            Provider<ApiService>.value(value: FakeApiService()),
            ChangeNotifierProvider<FavouritesService>(
              create: (_) => FavouritesService(),
            ),
            Provider<LocalDataService>.value(value: LocalDataService()),
            ChangeNotifierProvider<VoteService>(
              create: (_) => VoteService(),
            ),
            ChangeNotifierProvider<ChatService>(
              create: (_) => ChatService(),
            ),
            // v2.0.7 train-detail cards (coach/crowd hint, budget,
            // weather, smart alerts).
            ChangeNotifierProvider<CrowdingService>(
              create: (_) => CrowdingService(),
            ),
            ChangeNotifierProvider<SmartAlertService>(
              create: (_) => SmartAlertService(),
            ),
            ChangeNotifierProvider<TripBudgetService>(
              create: (_) => TripBudgetService(),
            ),
            Provider<WeatherService>.value(value: WeatherService()),
          ],
          child: const MaterialApp(
            home: TrainDetailScreen(slug: 'example-express'),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // The train identity is shown at the top — assert it before
      // scrolling (the lazy ListView disposes the header once the
      // notice is scrolled into view).
      expect(find.textContaining('Example Express'), findsOneWidget);

      // v2.0.7 added coach/budget/food cards above the
      // no-schedule notice; scroll it into view before asserting.
      // The coach strip adds a horizontal Scrollable, so name the
      // vertical one explicitly (scrollUntilVisible's default
      // byType(Scrollable) would match both).
      await tester.scrollUntilVisible(
        find.text('Schedule not available yet'),
        300,
        scrollable: find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Schedule not available yet'), findsOneWidget);
      // No stops or fares sections appear when there is no schedule.
      expect(find.text('Stops'), findsNothing);
      expect(find.text('Fares'), findsNothing);
      // No "Timetable last checked" line without a schedule.
      expect(find.textContaining('Timetable last checked'), findsNothing);
    },
  );
}
