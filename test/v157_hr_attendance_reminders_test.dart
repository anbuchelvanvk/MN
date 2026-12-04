import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/core/services/reminder_alarm_service.dart';
import 'package:mn_family_app/models/hr_attendance_sheet_models.dart';
import 'package:mn_family_app/models/reminder_model.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/views/reminders/reminders_screen.dart';

const _months = ['JANUARY', 'FEBRUARY', 'MARCH', 'APRIL', 'MAY', 'JUNE', 'JULY', 'AUGUST', 'SEPTEMBER', 'OCTOBER', 'NOVEMBER', 'DECEMBER'];

/// Last month's sheet, fully marked present ("nil"), for Nisha (67).
HrMonthlyAttendanceSheet lastMonthSheet() {
  final now = DateTime.now();
  final last = DateTime(now.year, now.month - 1, 1);
  return HrMonthlyAttendanceSheet(
    monthTitle: _months[last.month - 1],
    lastUpdated: now,
    rows: [
      HrEmployeeAttendanceRow(
        sNo: 1,
        empNo: '67',
        name: 'Nisha',
        days: {for (var d = 1; d <= 31; d++) d: HrAttendanceDayRecord.parse(d, 'nil')},
      ),
    ],
  );
}

Future<EcosystemProvider> as(String email) async {
  final eco = EcosystemProvider();
  await eco.loginWithFirebase(email: email, password: 'x');
  return eco;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('Attendance', () {
    test('only 2 lates are allowed a month', () {
      expect(HrEmployeeAttendanceRow.maxAllowedLates, 2);
    });

    test('this month\'s days are not read from last month\'s sheet', () {
      final s = lastMonthSheet();
      final row = s.rows.single;
      final now = DateTime.now();
      final lastMonthDay = DateTime(now.year, now.month - 1, 3);
      expect(s.recordOn(row, lastMonthDay), isNotNull, reason: 'a day of the sheet\'s own month is read');
      expect(s.recordOn(row, now), isNull, reason: 'a new month\'s day has no record yet');
    });

    test('the 7-day log shows "Yet to update" for days HR has not filled in', () async {
      final eco = await as('ceoofmn@mnjpark.com');
      eco.setAttendanceSheetForTesting(lastMonthSheet());
      final nisha = eco.allEmployees.firstWhere((e) => e.id == '67');
      final records = eco.getPast7DaysAttendanceForEmployee(nisha.id);
      final now = DateTime.now();
      for (final r in records.where((r) => r.date.month == now.month)) {
        expect(r.status, anyOf('Yet to update', 'Tuesday Week-off'), reason: '${r.date}');
        if (r.status == 'Tuesday Week-off') expect(r.date.weekday, DateTime.tuesday);
      }
    });
  });

  group('HR account is Bharathi Raja V (50)', () {
    test('hr@mnj.com signs in as 50 and is HR by role', () async {
      final eco = await as('hr@mnj.com');
      expect(eco.activeEmpId, '50');
      expect(eco.currentEmployee.name, 'Bharathi Raja V');
      expect(eco.currentEmployee.isHr, isTrue);
      expect(eco.currentEmployee.initials, 'BR');
      expect(EcosystemProvider.corporateRegistry['hr@mnj.com']!.empId, '50');
      expect(EcosystemProvider.corporateRegistry.containsKey('mohankumar'), isFalse,
          reason: 'Mohankumar\'s name must not sign into the HR account');
    });

    test('ID 7 is free (Mohankumar has no account yet) and is not treated as HR', () async {
      final eco = await as('ceoofmn@mnjpark.com');
      expect(eco.findHiredEmployeeByIdOrEmpNo('7'), isNull);
      eco.setActiveRole('hr');
      expect(eco.activeEmpId, '50', reason: 'the HR role finds the HR person, not a fixed id');
    });
  });

  group('Reminder', () {
    test('set, ring, close, reset and delete', () async {
      final eco = await as('kaaviyaos1@mnj.com');
      final store = eco.reminders;
      expect(store.add(title: '', at: DateTime.now().add(const Duration(hours: 1))), isNotNull);
      expect(store.add(title: 'Call Priya', at: DateTime.now().subtract(const Duration(minutes: 1))), contains('future'));
      final at = DateTime.now().add(const Duration(hours: 2));
      expect(store.add(title: 'Call Priya', note: 'About the bridal set', at: at), isNull);
      final r = store.upcoming.single;
      expect(r.empId, '65');
      await Future<void>.delayed(Duration.zero);
      expect(ReminderAlarmService.debugScheduled[r.alarmId], at, reason: 'the phone alarm is set');

      // Its time comes.
      store.debugPut(r.copyWith(at: DateTime.now().subtract(const Duration(seconds: 5))));
      store.checkDue();
      expect(store.ringing.single.status, 'ringing');

      // Reset to later: it waits again.
      final later = DateTime.now().add(const Duration(minutes: 30));
      expect(store.reset(r.id, later), isNull);
      expect(store.ringing, isEmpty);
      await Future<void>.delayed(Duration.zero);
      expect(ReminderAlarmService.debugScheduled[r.alarmId], later);

      // Close: done, alarm off.
      store.debugPut(store.byId(r.id)!.copyWith(at: DateTime.now().subtract(const Duration(seconds: 5))));
      store.close(r.id);
      expect(store.byId(r.id)!.isDone, isTrue);
      expect(store.ringing, isEmpty);
      await Future<void>.delayed(Duration.zero);
      expect(ReminderAlarmService.debugScheduled.containsKey(r.alarmId), isFalse);

      // Delete: gone.
      store.delete(r.id);
      expect(store.byId(r.id), isNull);
    });

    test('a reminder keeps the server push mark when saved (merge)', () {
      final r = Reminder(id: 'R', empId: '65', title: 'x', at: DateTime(2026, 12, 4, 10), createdAt: DateTime(2026));
      expect(r.toMap().containsKey('pushedAtMs'), isFalse);
      expect(r.toMap()['atMs'], DateTime(2026, 12, 4, 10).millisecondsSinceEpoch);
      expect(Reminder.fromMap(r.toMap()).at, r.at);
    });

    testWidgets('the alarm pop-up shows over the app and Close stops it', (tester) async {
      late EcosystemProvider eco;
      await tester.runAsync(() async => eco = await as('kaaviyaos1@mnj.com'));
      eco.reminders.debugPut(Reminder(
        id: 'R-1',
        empId: '65',
        title: 'Post the gold rate',
        at: DateTime.now().subtract(const Duration(seconds: 3)),
        createdAt: DateTime.now(),
      ));
      await tester.pumpWidget(ChangeNotifierProvider.value(
        value: eco,
        child: MaterialApp(
          builder: (context, child) => ReminderAlarmOverlay(child: child!),
          home: const Scaffold(body: Text('home')),
        ),
      ));
      await tester.pump();
      expect(find.byKey(const Key('reminder_alarm_overlay')), findsOneWidget);
      expect(find.text('Post the gold rate'), findsOneWidget);
      await tester.tap(find.byKey(const Key('alarm_close')));
      await tester.pump();
      expect(find.byKey(const Key('reminder_alarm_overlay')), findsNothing);
      expect(eco.reminders.byId('R-1')!.isDone, isTrue);
    });

    testWidgets('a reminder is set from the Reminder window', (tester) async {
      await tester.binding.setSurfaceSize(const Size(420, 1800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      late EcosystemProvider eco;
      await tester.runAsync(() async => eco = await as('kaaviyaos1@mnj.com'));
      await tester.pumpWidget(ChangeNotifierProvider.value(value: eco, child: const MaterialApp(home: RemindersScreen())));
      await tester.pump();
      await tester.tap(find.byKey(const Key('reminder_new')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('reminder_title')), 'Follow up Meena');
      await tester.tap(find.byKey(const Key('reminder_in15')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('reminder_save')));
      await tester.pumpAndSettle();
      expect(eco.reminders.upcoming.single.title, 'Follow up Meena');
      expect(find.text('Follow up Meena'), findsOneWidget);
    });
  });
}
