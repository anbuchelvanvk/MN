import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/models/workflow_model.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/views/dept_head/daily_scorecard_screen.dart';
import 'package:mn_family_app/views/dept_head/team_hub_screen.dart';
import 'package:mn_family_app/views/media/creative_media_review_board_screen.dart';

Future<EcosystemProvider> as(String email) async {
  final eco = EcosystemProvider();
  await eco.loginWithFirebase(email: email, password: 'x');
  return eco;
}

DateTime day(int plus) {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day + plus);
}

/// OS1 (65) has finished step 1; AC (EXT-AC) is on step 2 with OSS
/// (EXT-OSS) checking it; OS2 (67) has step 3, not reached yet.
Workflow wf({DateTime? due}) => Workflow(
      id: 'WF-T',
      templateKey: 'content_reel',
      title: 'Diwali reel',
      createdBy: 'MN-TL1002',
      createdByName: 'Praveen',
      createdAt: DateTime(2026, 1, 1),
      dueDate: due,
      steps: [
        WorkflowStep(title: 'Script', items: const [], assignees: const ['65'], needsPhoto: false,
            doneBy: {'65': DateTime(2026, 1, 2).toIso8601String()}),
        const WorkflowStep(title: 'Shoot', items: [], assignees: ['EXT-AC'], checkers: ['EXT-OSS'], needsPhoto: false),
        const WorkflowStep(title: 'Post', items: [], assignees: ['67'], needsPhoto: false),
      ],
    );

List<String> targetsOf(EcosystemProvider eco, String title) =>
    eco.companyNotifications.firstWhere((n) => n.title == title).targetEmpIds;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('a notice for particular people that ends up with nobody is not sent to everyone', () async {
    final eco = await as('praveenkumarotm@mnj.com');
    final before = eco.companyNotifications.length;
    eco.postBroadcastNotification(title: 'For nobody', content: 'x', senderName: 'a', senderRole: 'b', targetEmpIds: const []);
    eco.postBroadcastNotification(title: 'For blanks', content: 'x', senderName: 'a', senderRole: 'b', targetEmpIds: const ['', ' ']);
    expect(eco.companyNotifications.length, before);
    eco.postBroadcastNotification(title: 'For 65', content: 'x', senderName: 'a', senderRole: 'b', targetEmpIds: const ['65']);
    final n = eco.companyNotifications.first;
    expect(n.isTargetedFor('65'), isTrue);
    expect(n.isTargetedFor('67'), isFalse);
    expect(n.isTargetedFor('EXT-AC'), isFalse);
  });

  test('overdue: only whoever started it, the people on the held-up step and the CEO', () async {
    final eco = await as('praveenkumarotm@mnj.com');
    eco.debugAddWorkflow(wf(due: day(-5)));
    eco.checkOverdueWorkflows();
    final t = targetsOf(eco, '🚨 Overdue: Diwali reel');
    expect(t, containsAll(['MN-TL1002', 'EXT-AC', 'EXT-OSS', 'MN-CEO01']));
    expect(t, isNot(contains('65')), reason: 'OS1 finished their part');
    expect(t, isNot(contains('67')), reason: 'OS2 has not reached their part');
  });

  test('removed: only whoever started it and the people on the step in progress', () async {
    final eco = await as('ceoofmn@mnjpark.com');
    eco.debugAddWorkflow(wf());
    expect(eco.deleteWorkflow('WF-T'), isNull);
    final t = targetsOf(eco, '🗑️ Removed: Diwali reel');
    expect(t.toSet(), {'MN-TL1002', 'EXT-AC', 'EXT-OSS'});
  });

  test('completed: only whoever started it', () async {
    final eco = await as('praveenkumarotm@mnj.com');
    final w = wf();
    eco.debugAddWorkflow(w.copyWith(steps: [
      w.steps[0],
      WorkflowStep(title: 'Shoot', items: const [], assignees: const ['EXT-AC'], needsPhoto: false,
          doneBy: {'EXT-AC': DateTime(2026, 1, 3).toIso8601String()}),
      const WorkflowStep(title: 'Post', items: [], assignees: ['67'], needsPhoto: false),
    ]));
    await eco.loginWithFirebase(email: 'nishaos2@mnj.com', password: 'x');
    expect(eco.markWorkflowStep('WF-T', 2, comment: 'Posted on Instagram'), isNull);
    expect(targetsOf(eco, '✅ Completed: Diwali reel'), ['MN-TL1002']);
  });

  test('Score Card and Media Review: the CEO, the Online Department and outside support only', () async {
    for (final (email, allowed) in [
      ('ceoofmn@mnjpark.com', true),
      ('praveenkumarotm@mnj.com', true),
      ('nishaos2@mnj.com', true),
      ('midhunkumarac@mnj.com', true),
      ('hr@mnj.com', false),
      ('lakshmipriya@mnj.com', false),
      ('accountant@mnj.com', false),
      ('sakthivel@mnjewelpark.com', false),
    ]) {
      final eco = await as(email);
      expect(eco.canSeeOnlineReviews, allowed, reason: '$email (${eco.currentEmployee.dept})');
    }
  });

  testWidgets('team hub: one Team Attendance tile; Scorecard and Media Review only for the online team', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    for (final (email, online) in [('praveenkumarotm@mnj.com', true), ('lakshmipriya@mnj.com', false)]) {
      late EcosystemProvider eco;
      await tester.runAsync(() async => eco = await as(email));
      if (!online && eco.currentEmployee.dept.toLowerCase().contains('online')) continue; // no such login in tests
      await tester.pumpWidget(ChangeNotifierProvider.value(value: eco, child: const MaterialApp(home: TeamHubScreen())));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Absentees'), findsNothing, reason: email);
      expect(find.text('Team Attendance', skipOffstage: false), findsOneWidget, reason: email);
      expect(find.text('Media Review', skipOffstage: false), online ? findsOneWidget : findsNothing, reason: email);
      expect(find.text('Scorecard', skipOffstage: false), online ? findsOneWidget : findsNothing, reason: email);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('opening Scorecard or Media Review from elsewhere shows the lock for other departments', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    late EcosystemProvider eco;
    await tester.runAsync(() async => eco = await as('hr@mnj.com'));
    for (final screen in const <Widget>[ScorecardHubScreen(), CreativeMediaReviewBoardScreen(), DailyScorecardScreen()]) {
      await tester.pumpWidget(ChangeNotifierProvider.value(value: eco, child: MaterialApp(home: screen)));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('online_only_gate')), findsOneWidget, reason: '${screen.runtimeType}');
    }
    expect(tester.takeException(), isNull);
  });
}
