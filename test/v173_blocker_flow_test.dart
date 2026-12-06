import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/core/services/workflow_alarm_service.dart';
import 'package:mn_family_app/core/widgets/cross_dept_blocker_section.dart';
import 'package:mn_family_app/models/ecosystem_models.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';

Future<EcosystemProvider> as(String email) async {
  final eco = EcosystemProvider();
  await eco.loginWithFirebase(email: email, password: 'x');
  return eco;
}

Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    WorkflowAlarmService.debugScheduled.clear();
  });
  final due = DateTime.now().add(const Duration(hours: 3));

  test('HR raises from Administration Department, not as the CEO; the CEO raises as the CEO', () async {
    final hr = await as('hr@mnj.com');
    expect(hr.blockerFromDept(preferred: 'Executive Board'), 'Administration Department');
    expect(CrossDeptBlockerSection.targetDepartments(hr, 'Administration Department'), isNot(contains('Administration Department')));
    final ceo = await as('ceoofmn@mnjpark.com');
    expect(ceo.blockerFromDept(preferred: 'Executive Board'), 'CEO (Executive Board)');
    final os1 = await as('kaaviyaos1@mnj.com');
    expect(os1.blockerFromDept(preferred: 'Executive Board'), os1.currentEmployee.dept, reason: 'staff raise from their own department');
  });

  test('nobody raises a blocker against their own team', () async {
    final hr = await as('hr@mnj.com');
    expect(
      hr.raiseBlocker(
          raisedByDept: 'Administration Department',
          raisedByName: 'Bharathi Raja V',
          blockingDept: 'Administration Department',
          issue: 'x',
          dueAt: due),
      contains('own team'),
    );
  });

  test('several people at once; they, their lead and the CEO are told; only they and the lead answer', () async {
    final eco = await as('kaaviyaos1@mnj.com');
    final dept = CrossDeptBlockerSection.targetDepartments(eco, 'Sales')
        .firstWhere((d) => eco.blockerStaff(d).length >= 2);
    final staff = eco.blockerStaff(dept);
    final two = [staff[0].id, staff[1].id];
    final lead = eco.blockerRecipients(dept).where((id) => !two.contains(id)).toSet();
    expect(
      eco.raiseBlocker(
        raisedByDept: 'Sales',
        raisedByName: 'Kaaviya',
        blockingDept: dept,
        issue: 'Packing boxes not sent',
        dueAt: due,
        againstEmpIds: two,
      ),
      isNull,
    );
    final b = eco.blockers.first;
    expect(b.againstEmpIds, two);
    expect(b.againstLabel, contains(staff[0].name));
    expect(b.againstLabel, contains(staff[1].name));
    expect(b.answerEmpIds, containsAll(two));
    expect(b.answerEmpIds.toSet().difference(two.toSet()), everyElement(isIn(lead)), reason: 'plus only their lead');
    expect(b.answerEmpIds, isNot(contains('MN-CEO01')));
    final n = eco.companyNotifications.firstWhere((n) => n.id == 'NOTIF-BLK-${b.id}');
    expect(n.targetEmpIds, containsAll({...b.answerEmpIds, 'MN-CEO01'}));
    expect(eco.canAnswerBlocker(b), isFalse, reason: 'the raiser does not answer');
    expect(eco.canResolveBlocker(b), isTrue, reason: 'the raiser closes it');
    // Read back from the server (older single-person tickets still load).
    expect(Blocker.fromMap(b.toMap()).againstEmpIds, two);
    expect(Blocker.fromMap({...b.toMap()..remove('againstEmpIds'), 'againstEmpId': 'X'}).againstEmpIds, ['X']);
  });

  test('they answer; the raiser is not satisfied and sends it back; it stays open until the raiser closes it', () async {
    final raiser = await as('kaaviyaos1@mnj.com');
    raiser.raiseBlocker(
      raisedByDept: 'Online Department',
      raisedByName: 'Kaaviya',
      blockingDept: 'Administration Department',
      issue: 'Boxes',
      dueAt: due,
    );
    final saved = raiser.blockers.first.toMap();

    final hr = await as('hr@mnj.com');
    hr.blockers.insert(0, Blocker.fromMap(saved));
    final b = hr.blockers.first;
    expect(hr.canAnswerBlocker(b), isTrue, reason: 'HR leads Administration');
    expect(hr.canResolveBlocker(b), isFalse, reason: 'the blocking side cannot close it');
    expect(hr.resolveBlocker(b.id), contains('can close it'));
    expect(hr.respondToBlocker(blockerId: b.id, responseText: 'Sending tomorrow', respondedByName: 'Bharathi'), isNull);
    expect(b.isResolved, isFalse);
    expect(b.hasResponse, isTrue);

    raiser.blockers
      ..clear()
      ..add(Blocker.fromMap(b.toMap()));
    final mine = raiser.blockers.first;
    expect(raiser.reopenBlocker(mine.id, ''), contains('still not solved'));
    expect(raiser.reopenBlocker(mine.id, 'Need them today, not tomorrow'), isNull);
    expect(mine.isResolved, isFalse);
    expect(mine.hasResponse, isFalse, reason: 'back to awaiting a reply');
    expect(mine.history.map((h) => h['kind']), ['reply', 'reopen']);
    expect(raiser.companyNotifications.any((n) => n.title.startsWith('🔁 Blocker not solved yet') && n.targetEmpIds.contains('50')),
        isTrue);
    expect(raiser.resolveBlocker(mine.id), isNull);
    expect(mine.isResolved, isTrue);
  });

  test('an unanswered blocker rings an alarm for those who must answer, 5 minutes before it is due', () async {
    final raiser = await as('kaaviyaos1@mnj.com');
    raiser.raiseBlocker(
      raisedByDept: 'Online Department',
      raisedByName: 'Kaaviya',
      blockingDept: 'Administration Department',
      issue: 'Boxes',
      dueAt: due,
    );
    final saved = raiser.blockers.first.toMap();
    expect(raiser.workflowAlarmsFor().where((a) => a.key.startsWith('blk:')), isEmpty, reason: 'not for the raiser');

    final hr = await as('hr@mnj.com');
    hr.blockers.insert(0, Blocker.fromMap(saved));
    final b = hr.blockers.first;
    final alarm = hr.workflowAlarmsFor().firstWhere((a) => a.key.startsWith('blk:${b.id}'));
    expect(alarm.ringAt, due.subtract(const Duration(minutes: 5)));
    expect(alarm.target, 'blockers');
    expect(alarm.body, contains('has no reply yet'));
    expect(alarm.body, contains('Issue: Boxes'));
    hr.respondToBlocker(blockerId: b.id, responseText: 'On it', respondedByName: 'Bharathi');
    await settle();
    expect(hr.workflowAlarmsFor().any((a) => a.key.startsWith('blk:${b.id}')), isFalse, reason: 'answered: no alarm');
  });

  testWidgets('the form lets you pick several people', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    late EcosystemProvider eco;
    await tester.runAsync(() async => eco = await as('hr@mnj.com'));
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: eco,
      child: MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => CrossDeptBlockerSection.showRaiseBlockerDialog(context, defaultFromDept: 'Executive Board'),
              child: const Text('raise'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('raise'));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const Key('blocker_from'))).data, 'Administration Department');
    final against = tester.widget<DropdownButtonFormField<String>>(find.byKey(const Key('blocker_against')));
    expect(against.initialValue, isNot('Administration Department'));
    final staff = eco.blockerStaff(against.initialValue!);
    expect(staff.length, greaterThanOrEqualTo(2));
    for (final e in staff.take(2)) {
      await tester.ensureVisible(find.byKey(Key('blocker_staff_${e.id}')));
      await tester.tap(find.byKey(Key('blocker_staff_${e.id}')));
      await tester.pump();
    }
    final hint = tester.widget<Text>(find.byKey(const Key('blocker_recipients_hint'))).data!;
    expect(hint, contains(staff[0].name.split(' ').first));
    expect(hint, contains(staff[1].name.split(' ').first));
    expect(hint, contains('CEO'));
    expect(tester.takeException(), isNull);
  });
}
