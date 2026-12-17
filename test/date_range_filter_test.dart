import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:mn_family_app/core/widgets/date_range_sort_bar.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/views/pillars/family_pillar_screen.dart';
import 'package:mn_family_app/views/pillars/health_pillar_screen.dart';
import 'package:mn_family_app/views/pillars/social_cause_pillar_screen.dart';

class _Item {
  final String name;
  final DateTime at;
  final double value;
  _Item(this.name, this.at, this.value);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final now = DateTime(2026, 12, 16, 15, 30);

  group('DateRangeFilter', () {
    test('quick ranges cover the right days, both ends included', () {
      final today = DateRangeFilter.preset('today', now: now);
      expect(today.from, DateTime(2026, 12, 16));
      expect(today.to, DateTime(2026, 12, 16));
      expect(today.dayCount, 1);
      expect(today.label, 'Today');

      final week = DateRangeFilter.preset('7d', now: now);
      expect(week.from, DateTime(2026, 12, 10));
      expect(week.dayCount, 7);
      expect(week.contains(DateTime(2026, 12, 10, 0, 1)), isTrue);
      expect(week.contains(DateTime(2026, 12, 16, 23, 59)), isTrue);
      expect(week.contains(DateTime(2026, 12, 9, 23, 59)), isFalse);

      expect(DateRangeFilter.preset('30d', now: now).dayCount, 30);
      expect(DateRangeFilter.preset('month', now: now).from, DateTime(2026, 12, 1));
      expect(DateRangeFilter.preset('all', now: now).contains(DateTime(2021, 3, 4)), isTrue);
    });

    test('a picked range is swapped if given backwards and labelled by its days', () {
      final f = DateRangeFilter.custom(DateTime(2026, 12, 14, 9), DateTime(2026, 11, 28, 18));
      expect(f.from, DateTime(2026, 11, 28));
      expect(f.to, DateTime(2026, 12, 14));
      expect(f.label, '28 Nov – 14 Dec 2026');
      expect(DateRangeFilter.custom(DateTime(2025, 12, 30), DateTime(2026, 1, 2)).label, '30 Dec 2025 – 2 Jan 2026');
      expect(DateRangeFilter.custom(DateTime(2026, 12, 5), DateTime(2026, 12, 5)).label, '5 Dec 2026');
    });

    test('day counts are right across a clock change and a month end', () {
      final f = DateRangeFilter.custom(DateTime(2026, 3, 25), DateTime(2026, 4, 3));
      expect(f.dayCount, 10);
      expect(f.dayKeys().first, '2026-04-03');
      expect(f.withSort('oldest').dayKeys().first, '2026-03-25');
      expect(f.dayKeys().length, 10);
    });

    test('a long range is cut to the last days allowed', () {
      final f = DateRangeFilter.custom(DateTime(2026, 9, 1), DateTime(2026, 12, 16)).clampedTo(31);
      expect(f.dayCount, 31);
      expect(f.to, DateTime(2026, 12, 16));
      expect(f.from, DateTime(2026, 11, 16));
    });

    test('apply keeps only the chosen days and sorts them', () {
      final items = [
        _Item('old', DateTime(2026, 12, 1, 10), 5),
        _Item('mid', DateTime(2026, 12, 12, 9), 50),
        _Item('new', DateTime(2026, 12, 15, 20), 20),
        _Item('newer', DateTime(2026, 12, 16, 8), 1),
      ];
      final week = DateRangeFilter.preset('7d', now: now);
      expect(week.apply(items, (e) => e.at).map((e) => e.name), ['newer', 'new', 'mid']);
      expect(week.withSort('oldest').apply(items, (e) => e.at).map((e) => e.name), ['mid', 'new', 'newer']);
      expect(
        week
            .withSort('value')
            .apply(items, (e) => e.at, compare: (a, b) => b.value.compareTo(a.value))
            .map((e) => e.name),
        ['mid', 'new', 'newer'],
      );
    });

    test('day headings', () {
      expect(dayHeading(DateTime(2026, 12, 16, 7), now: now), 'Today');
      expect(dayHeading(DateTime(2026, 12, 15), now: now), 'Yesterday');
      expect(dayHeading(DateTime(2026, 12, 14), now: now), 'Mon, 14 Dec 2026');
    });
  });

  group('DateRangeSortBar', () {
    Future<List<DateRangeFilter>> pumpBar(WidgetTester tester, DateRangeFilter start, {int? maxDays}) async {
      final changes = <DateRangeFilter>[];
      var value = start;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => DateRangeSortBar(
              value: value,
              maxDays: maxDays,
              sortOptions: const [
                DateSortOption.newest,
                DateSortOption.oldest,
                DateSortOption('amount', 'Highest amount'),
              ],
              summary: '3 entries',
              onChanged: (f) {
                changes.add(f);
                setState(() => value = f);
              },
            ),
          ),
        ),
      ));
      return changes;
    }

    testWidgets('quick ranges, sort menu and the From/To pickers', (tester) async {
      final changes = await pumpBar(tester, DateRangeFilter.preset('7d'));
      expect(find.text('Last 7 days'), findsOneWidget);
      expect(find.text('3 entries'), findsOneWidget);

      await tester.tap(find.byKey(const Key('range_preset_30d')));
      await tester.pumpAndSettle();
      expect(changes.last.preset, '30d');
      expect(find.text('Last 30 days'), findsOneWidget);

      await tester.tap(find.byKey(const Key('range_sort')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Highest amount').last);
      await tester.pumpAndSettle();
      expect(changes.last.sort, 'amount');
      expect(changes.last.preset, '30d');

      // From: the picker opens on the current From day; pick the 1st of that month.
      await tester.tap(find.byKey(const Key('range_from')));
      await tester.pumpAndSettle();
      expect(find.text('FROM DATE'), findsOneWidget);
      final from = changes.last.from;
      await tester.tap(find.text('1').first);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(changes.last.preset, 'custom');
      expect(changes.last.from, DateTime(from.year, from.month, 1));
      expect(changes.last.sort, 'amount');

      await tester.tap(find.byKey(const Key('range_to')));
      await tester.pumpAndSettle();
      expect(find.text('TO DATE'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
    });

    testWidgets('a range longer than allowed keeps the last days and says so', (tester) async {
      final changes = await pumpBar(tester, DateRangeFilter.preset('7d'), maxDays: 10);
      await tester.tap(find.byKey(const Key('range_preset_30d')));
      await tester.pumpAndSettle();
      expect(changes.last.dayCount, 10);
      expect(find.textContaining('Up to 10 days at a time'), findsOneWidget);
    });
  });

  group('pages', () {
    Future<EcosystemProvider> signedInAsFirstStaff() async {
      final eco = EcosystemProvider();
      eco.setActiveRole('ceo');
      final first = eco.employees.where((e) => !e.isCeo).first;
      // The page opens on the first staff member: when that is the signed-in
      // person, it shows what they logged in the app.
      eco.setActiveEmpId(first.id);
      return eco;
    }

    Widget host(EcosystemProvider eco, Widget child) =>
        ChangeNotifierProvider<EcosystemProvider>.value(value: eco, child: MaterialApp(home: child));

    testWidgets('Staff Family Time filters by dates and sorts', (tester) async {
      await tester.binding.setSurfaceSize(const Size(420, 2600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final eco = await signedInAsFirstStaff();
      final today = DateTime.now();
      eco.addFamilyActivity(activityName: 'Dinner at home', category: 'Family', hoursSpent: 1, date: today);
      eco.addFamilyActivity(
          activityName: 'Temple visit',
          category: 'Family',
          hoursSpent: 3,
          date: today.subtract(const Duration(days: 3)));
      eco.addFamilyActivity(
          activityName: 'Old trip', category: 'Friends', hoursSpent: 5, date: today.subtract(const Duration(days: 40)));

      await tester.pumpWidget(host(eco, const EmployeeFamilyActivitiesScreen()));
      await tester.pumpAndSettle();

      // Last 7 days by default: the 40-day-old trip is left out.
      expect(find.text('Dinner at home'), findsOneWidget);
      expect(find.text('Temple visit'), findsOneWidget);
      expect(find.text('Old trip'), findsNothing);
      expect(find.text('LOGGED ACTIVITIES (2)'), findsOneWidget);
      expect(find.text('2 entries · ${formatDuration(4)} in all'), findsOneWidget);

      // Newest first, then oldest first.
      double y(String t) => tester.getTopLeft(find.text(t)).dy;
      expect(y('Dinner at home'), lessThan(y('Temple visit')));
      await tester.tap(find.byKey(const Key('range_sort')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Oldest first').last);
      await tester.pumpAndSettle();
      expect(y('Temple visit'), lessThan(y('Dinner at home')));

      // Most time: the longest day first.
      await tester.tap(find.byKey(const Key('range_sort')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Most time').last);
      await tester.pumpAndSettle();
      expect(y('Temple visit'), lessThan(y('Dinner at home')));

      await tester.tap(find.byKey(const Key('range_preset_today')));
      await tester.pumpAndSettle();
      expect(find.text('Temple visit'), findsNothing);
      expect(find.text('LOGGED ACTIVITIES (1)'), findsOneWidget);

      await tester.ensureVisible(find.byKey(const Key('range_preset_all')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('range_preset_all')));
      await tester.pumpAndSettle();
      expect(find.text('Old trip'), findsOneWidget);
      expect(find.text('LOGGED ACTIVITIES (3)'), findsOneWidget);
    });

    testWidgets('Staff Health totals and lists follow the dates', (tester) async {
      await tester.binding.setSurfaceSize(const Size(420, 2600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final eco = await signedInAsFirstStaff();
      final today = DateTime.now();
      eco.addFoodLog(foodName: 'Idli', mealType: 'Breakfast', grams: 100, calories: 200, logDate: today);
      eco.addFoodLog(
          foodName: 'Biryani',
          mealType: 'Lunch',
          grams: 300,
          calories: 600,
          logDate: today.subtract(const Duration(days: 2)));
      eco.addWorkoutLog(
          activityName: 'Morning walk',
          durationMinutes: 30,
          steps: 0,
          distanceKm: 2,
          caloriesBurned: 120,
          intensity: 'Low',
          timeAllocation: 'Morning',
          logDate: today.subtract(const Duration(days: 20)));

      await tester.pumpWidget(host(eco, const EmployeeHealthActivitiesScreen()));
      await tester.pumpAndSettle();

      expect(find.text('CALORIES 7 DAYS'), findsOneWidget);
      expect(find.text('800 kcal'), findsOneWidget);
      expect(find.text('Idli'), findsOneWidget);
      expect(find.text('Biryani'), findsOneWidget);
      expect(find.text('Morning walk'), findsNothing);
      expect(find.text('LOGGED WORKOUTS & EXERCISES (0)'), findsOneWidget);

      await tester.tap(find.byKey(const Key('range_sort')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Most calories').last);
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('Biryani')).dy, lessThan(tester.getTopLeft(find.text('Idli')).dy));

      await tester.tap(find.byKey(const Key('range_preset_30d')));
      await tester.pumpAndSettle();
      expect(find.text('Morning walk'), findsOneWidget);
      expect(find.text('EXERCISE 30 DAYS'), findsOneWidget);
      expect(find.text('30 mins'), findsOneWidget);

      await tester.tap(find.byKey(const Key('range_preset_today')));
      await tester.pumpAndSettle();
      expect(find.text('CALORIES TODAY'), findsOneWidget);
      expect(find.text('Biryani'), findsNothing);
    });

    testWidgets('Social Service has the date filter and sort', (tester) async {
      await tester.binding.setSurfaceSize(const Size(420, 2600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final eco = EcosystemProvider();
      await tester.pumpWidget(host(eco, const SocialCausePillarScreen()));
      await tester.pumpAndSettle();
      expect(find.byType(DateRangeSortBar), findsOneWidget);
      expect(find.text('All dates'), findsOneWidget);
      await tester.tap(find.byKey(const Key('range_preset_today')));
      await tester.pumpAndSettle();
      expect(find.text('Today'), findsWidgets);
    });
  });
}
