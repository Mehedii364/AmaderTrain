import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:train_tracker_bd/providers/app_state.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('default train colour is the WAFA emerald', () async {
    SharedPreferences.setMockInitialValues({});
    final state = await AppState.load();
    expect(state.trainColor, const Color(0xFF0B3D2E));
  });

  test('setTrainColor persists and survives reload', () async {
    SharedPreferences.setMockInitialValues({});
    final state = await AppState.load();
    await state.setTrainColor(const Color(0xFF1565C0));
    expect(state.trainColor, const Color(0xFF1565C0));
    final reloaded = await AppState.load();
    expect(reloaded.trainColor, const Color(0xFF1565C0));
  });

  test('palette has 8 distinct colours including the default', () {
    expect(AppState.trainColorOptions.length, 8);
    expect(AppState.trainColorOptions.toSet().length, 8);
    expect(
      AppState.trainColorOptions,
      contains(const Color(0xFF0B3D2E)),
    );
  });
}
