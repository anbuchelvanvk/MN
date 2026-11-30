import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/views/pillars/health_pillar_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('sleep length works across midnight', () {
    expect(EcosystemProvider.sleepDuration(23 * 60 + 30, 6 * 60 + 45), 7 * 60 + 15); // 11:30 PM -> 6:45 AM
    expect(EcosystemProvider.sleepDuration(22 * 60, 6 * 60), 8 * 60); // 10 PM -> 6 AM
    expect(EcosystemProvider.sleepDuration(60, 8 * 60), 7 * 60); // after midnight: 1 AM -> 8 AM
    expect(EcosystemProvider.sleepDuration(14 * 60, 15 * 60 + 30), 90); // a nap
    expect(EcosystemProvider.sleepDuration(22 * 60, 22 * 60), 0);
  });

  test('a night is filed under the day you woke up', () {
    final eco = EcosystemProvider();
    final wakeDay = DateTime(2026, 12, 1);
    eco.setSleepForWakeDay(wakeDay, bedMinutes: 23 * 60 + 30, wakeMinutes: 6 * 60 + 45);
    expect(eco.getSleepMinutesForDate(wakeDay), 7 * 60 + 15);
    expect(eco.getSleepMinutesForDate(DateTime(2026, 11, 30)), 0, reason: 'not on the day you went to bed');
    final t = eco.getSleepTimesForDate(wakeDay)!;
    expect(t.bed, 23 * 60 + 30);
    expect(t.wake, 6 * 60 + 45);
  });

  testWidgets('Health: log last night with bedtime and wake-up time', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 4000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final eco = EcosystemProvider();
    await tester.runAsync(() => eco.loginWithFirebase(email: 'kaaviyaos1@mnj.com', password: 'x'));
    eco.completeHealthOnboarding(heightCm: 160, weightKg: 58);
    eco.setDailyCalorieTarget(2000);
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: eco,
      child: const MaterialApp(home: HealthPillarScreen()),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Sleep · Last night'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('sleep_edit')));
    await tester.tap(find.byKey(const Key('sleep_edit')));
    await tester.pumpAndSettle();
    expect(find.text("Last night's sleep"), findsOneWidget);
    expect(find.byKey(const Key('sleep_bedtime')), findsOneWidget);
    expect(find.byKey(const Key('sleep_waketime')), findsOneWidget);
    // Defaults: 11:00 PM -> 07:00 AM = 8 hours.
    expect(find.text('8h 0m of sleep'), findsOneWidget);
    await tester.tap(find.byKey(const Key('sleep_save')));
    await tester.pumpAndSettle();
    final today = DateTime.now();
    expect(eco.getSleepMinutesForDate(today), 8 * 60);
    expect(find.textContaining('11:00 PM → 07:00 AM'), findsOneWidget);
  });
}
