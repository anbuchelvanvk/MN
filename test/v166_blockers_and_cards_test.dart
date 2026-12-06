import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/core/services/notice_links.dart';
import 'package:mn_family_app/core/widgets/cross_dept_blocker_section.dart';
import 'package:mn_family_app/models/ecosystem_models.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/views/home/pillar_today_sheet.dart';

Future<EcosystemProvider> as(String email) async {
  final eco = EcosystemProvider();
  await eco.loginWithFirebase(email: email, password: 'x');
  return eco;
}

String dayKey(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

void phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('Home health card', () {
    test('469 steps and nothing else logged is about 1%, not 100%', () async {
      final eco = await as('praveenkumarotm@mnj.com');
      final now = DateTime.now();
      expect(healthTodayPercent(eco, now: now), 0, reason: 'nothing done today');
      eco.dailyStepsMap[dayKey(now)] = 469;
      final pct = healthTodayPercent(eco, now: now);
      expect(pct, lessThanOrEqualTo(2));
      // Every past day having steps (the old "logging consistency") no longer gives 100%.
      for (var d = 1; d < now.day; d++) {
        eco.dailyStepsMap[dayKey(DateTime(now.year, now.month, d))] = 300;
      }
      expect(healthTodayPercent(eco, now: now), pct);
      // Reaching the step goal counts as one of the six goals done.
      eco.dailyStepsMap[dayKey(now)] = eco.dailyStepGoal;
      expect(healthTodayPercent(eco, now: now), 17);
    });
  });

  group('Blocker tickets', () {
    final due = DateTime.now().add(const Duration(hours: 3));

    test('raising one tells the department\'s people and its lead, not the raiser', () async {
      final eco = await as('kaaviyaos1@mnj.com');
      expect(
        eco.raiseBlocker(
          raisedByDept: 'Online Department',
          raisedByName: 'Kaaviya (OS1)',
          blockingDept: 'Administration Department',
          issue: 'Need packing boxes for 3 orders',
          dueAt: due,
        ),
        isNull,
      );
      final b = eco.blockers.first;
      expect(b.raisedByEmpId, eco.currentEmployee.id);
      expect(b.dueAt, due);
      final n = eco.companyNotifications.firstWhere((n) => n.id == 'NOTIF-BLK-${b.id}');
      final admin = [for (final e in eco.allEmployees) if (e.worksIn('Administration Department')) e.id];
      expect(admin, isNotEmpty);
      expect(n.targetEmpIds, containsAll(admin), reason: 'everyone in Administration');
      expect(n.targetEmpIds, contains('50'), reason: 'the HR head');
      expect(n.targetEmpIds, isNot(contains('67')), reason: 'not other Online staff');
      expect(n.targetEmpIds, isNot(contains(eco.currentEmployee.id)));
      expect(n.title, contains('due'));
      expect(NoticeLinks.of(n, eco)!.target, 'blockers');
    });

    test('a due time in the past or an empty problem is refused', () async {
      final eco = await as('kaaviyaos1@mnj.com');
      expect(
          eco.raiseBlocker(
              raisedByDept: 'Online Department',
              raisedByName: 'K',
              blockingDept: 'Administration Department',
              issue: 'x',
              dueAt: DateTime.now().subtract(const Duration(minutes: 1))),
          contains('future'));
      expect(
          eco.raiseBlocker(
              raisedByDept: 'Online Department', raisedByName: 'K', blockingDept: 'Administration Department', issue: ' ', dueAt: due),
          contains('problem'));
    });

    test('past its due time it turns overdue and everyone involved is told once', () async {
      final eco = await as('kaaviyaos1@mnj.com');
      eco.raiseBlocker(
          raisedByDept: 'Online Department',
          raisedByName: 'Kaaviya (OS1)',
          blockingDept: 'Administration Department',
          issue: 'Need boxes',
          dueAt: due);
      final b = eco.blockers.first;
      expect(b.isOverdue, isFalse);
      eco.checkOverdueBlockers(now: due.add(const Duration(minutes: 1)));
      expect(b.isLate, isTrue);
      final late = eco.companyNotifications.where((n) => n.id == 'NOTIF-BLKLATE-${b.id}').toList();
      expect(late, hasLength(1));
      expect(late.single.targetEmpIds, containsAll(['MN-CEO01', eco.currentEmployee.id, '50']));
      expect(late.single.content, contains('must answer why'));
      eco.checkOverdueBlockers(now: due.add(const Duration(minutes: 5)));
      expect(eco.companyNotifications.where((n) => n.id == 'NOTIF-BLKLATE-${b.id}'), hasLength(1));
    });

    test('only the raiser (or the CEO) can delete a ticket', () async {
      final mine = await as('kaaviyaos1@mnj.com');
      mine.raiseBlocker(
          raisedByDept: 'Online Department', raisedByName: 'Kaaviya (OS1)', blockingDept: 'Administration Department', issue: 'Wrong', dueAt: due);
      final b = mine.blockers.first;

      final other = await as('nishaos2@mnj.com');
      other.blockers.insert(0, Blocker.fromMap(b.toMap()));
      expect(other.canDeleteBlocker(other.blockers.first), isFalse);
      expect(other.deleteBlocker(b.id), contains('Only the person who raised it'));

      final ceo = await as('ceoofmn@mnjpark.com');
      ceo.blockers.insert(0, Blocker.fromMap(b.toMap()));
      expect(ceo.canDeleteBlocker(ceo.blockers.first), isTrue);

      expect(mine.deleteBlocker(b.id), isNull);
      expect(mine.blockers.any((x) => x.id == b.id), isFalse);
    });

    test('the raiser is told when the department answers', () async {
      final eco = await as('ceoofmn@mnjpark.com');
      eco.blockers.insert(
          0,
          Blocker(
              id: 'BLK-T1',
              raisedByDept: 'Online Department',
              raisedByName: 'Kaaviya (OS1)',
              blockingDept: 'Administration Department',
              issue: 'Boxes',
              severity: 'Critical SLA',
              status: 'active',
              time: '10:00 AM',
              raisedByEmpId: '65',
              dueAt: due));
      eco.respondToBlocker(blockerId: 'BLK-T1', responseText: 'Sent today', respondedByName: 'Sandhiya');
      expect(eco.companyNotifications.any((n) => n.targetEmpIds.contains('65') && n.title.contains('answered')), isTrue);
      expect(eco.blockers.first.resolvedAt, isNull, reason: 'an answer does not close it');
      expect(eco.resolveBlocker('BLK-T1'), isNull, reason: 'the CEO may close it');
      expect(eco.blockers.first.resolvedAt, isNotNull);
    });
  });

  testWidgets('the Raise Blocker form fits a phone and has a date and a time', (tester) async {
    phone(tester);
    late EcosystemProvider eco;
    await tester.runAsync(() async => eco = await as('praveenkumarotm@mnj.com'));
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: eco,
      child: MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => CrossDeptBlockerSection.showRaiseBlockerDialog(context, defaultFromDept: 'Online Department'),
              child: const Text('raise'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('raise'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'no overflow');
    expect(find.descendant(of: find.byKey(const Key('blocker_from')), matching: find.textContaining('Online Department')),
        findsNothing, reason: 'blocker_from is the Text itself');
    expect(tester.widget<Text>(find.byKey(const Key('blocker_from'))).data, 'Online Department');
    expect(find.byKey(const Key('blocker_due_date')), findsOneWidget);
    expect(find.byKey(const Key('blocker_due_time')), findsOneWidget);
    final against = tester.widget<DropdownButtonFormField<String>>(find.byKey(const Key('blocker_against')));
    expect(against.initialValue, isNot('Online Department'), reason: 'not against your own department');
  });
}
