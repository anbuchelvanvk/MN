// v1.5.46: the scorecard's channel items as connected to-dos (OTM gives the
// assets, the runner does it), the OTM's daily push / LinkedIn / X duties,
// blogs at 2 a week (8 a month), the Listing section as on the daily
// scorecard, asking the OTM to change the person, and late parts' reasons.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/core/models/daily_scorecard_model.dart';
import 'package:mn_family_app/core/models/monthly_scorecard_model.dart';
import 'package:mn_family_app/core/services/daily_scorecard_service.dart';
import 'package:mn_family_app/core/services/scorecard_sync.dart';
import 'package:mn_family_app/models/task_model.dart';
import 'package:mn_family_app/models/workflow_model.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/providers/konar_store.dart';
import 'package:mn_family_app/views/workflows/workflow_screens.dart';

Future<EcosystemProvider> as(String email) async {
  final eco = EcosystemProvider();
  await eco.loginWithFirebase(email: email, password: 'x');
  return eco;
}

const otmEmail = 'praveenkumarotm@mnj.com';
const os1Email = 'kaaviyaos1@mnj.com';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('Monthly sections', () {
    test('Listing = Website, App, Meta, Pinterest, Google; Website Campaign apart; App and Google trimmed', () {
      final m = MonthlyScorecardModel(month: 12, year: 2026)
        ..webMnListingActual = 10
        ..webMnListingTarget = 10
        ..appMnListingActual = 10
        ..appMnListingTarget = 10
        ..metaListingActual = 10
        ..metaListingTarget = 10
        ..osmPinterestActual = 1
        ..osmPinterestTarget = 1
        ..googleListingActual = 0
        ..googleListingTarget = 10
        ..webCampaignActual = 1
        ..webCampaignTarget = 2
        ..appMnListingActual = 10
        ..appVadivamListingActual = 0
        ..appVadivamListingTarget = 50
        ..appCampaignActual = 1
        ..appCampaignTarget = 1
        ..appNotificationActual = 1
        ..appNotificationTarget = 1
        ..googleBlogsActual = 8
        ..googleBlogsTarget = 8
        ..googleCampaignActual = 1
        ..googleCampaignTarget = 1;
      expect(m.websiteListingActual, 10, reason: 'every website listing (both brands)');
      expect(m.webPercentage, 80, reason: 'four of five listing items met, Google listing at 0');
      expect(m.webCampaignPercentage, 50);
      expect(m.appPercentage, 100, reason: 'App listings are no longer in Mobile App');
      expect(m.googlePercentage, 100, reason: 'Google listings are under Listing, not Google');
    });

    test('blogs: the month is 8 (2 a week), not the sum of the days', () {
      final days = [
        for (var d = 1; d <= 3; d++) DailyScorecardModel.blank(DateTime(2027, 1, d))..status = 'published',
      ];
      final mo = MonthlyScorecardModel(month: 1, year: 2027);
      DailyScorecardService.applyToMonthly(mo, days);
      expect(mo.googleBlogsTarget, 8);
    });
  });

  group('Daily blogs: 2 a week', () {
    test('the circle shows the week so far out of 2; an old 8-a-day target reads as 2', () {
      final d = DailyScorecardModel.blank(DateTime(2027, 1, 6));
      final blog = d.item('google', 'blog')!;
      expect(blog.weekly, isTrue);
      expect(blog.target, 2);
      blog.auto = 1;
      blog.earlierThisWeek = 1;
      expect(blog.shown, 2);
      expect(blog.met, isTrue);

      final old = DailyScorecardModel.fromJson({
        'year': 2026,
        'month': 12,
        'day': 10,
        'channels': [
          {
            'key': 'google',
            'name': 'Google',
            'weight': 10,
            'targetText': '',
            'items': [
              {'key': 'blog', 'label': 'Blog', 'done': 0, 'target': 8},
            ],
          },
        ],
      });
      expect(old.item('google', 'blog')!.target, 2);
    });

    test('from 18 Dec the channel items are the app\'s count plus what was typed', () {
      final before = DailyScorecardModel.blank(DateTime(2026, 12, 17));
      final after = DailyScorecardModel.blank(DateTime(2026, 12, 18));
      expect(before.item('otherSocial', 'xpost')!.appOnly, isFalse);
      expect(after.item('otherSocial', 'xpost')!.appOnly, isTrue);
      expect(after.item('whatsapp', 'campaign')!.appOnly, isTrue);
    });
  });

  group('Channel to-dos', () {
    test('each is OTM (assets) then the runner, and counts on its scorecard item', () {
      final byKey = {for (final t in WorkflowTemplate.builtIn) t.key: t};
      const runner = {
        'insta_campaign': 'AC',
        'wa_stories': 'OSH',
        'wa_channels': 'OS1',
        'wa_campaign': 'AC',
        'app_campaign': 'AC',
        'blog': 'AC',
        'google_campaign': 'AC',
        'snapchat': 'OSH',
        'shorts': 'VPE',
      };
      for (final e in runner.entries) {
        final t = byKey[e.key];
        expect(t, isNotNull, reason: e.key);
        expect(t!.steps.first.roles, ['OTM'], reason: '${e.key}: the OTM gives the assets');
        expect(t.steps.last.roles, [e.value], reason: '${e.key}: who runs it');
        expect(KonarStore.channelTodoKeys[e.key], isNotNull, reason: '${e.key} counts');
      }
      final done = Workflow(
        id: 'WF-X',
        templateKey: 'wa_campaign',
        title: 'Diwali campaign',
        createdBy: 'x',
        createdByName: 'x',
        createdAt: DateTime(2026, 12, 18),
        steps: const [WorkflowStep(title: 'Assets Ready', items: [], assignees: ['1'], needsPhoto: false)],
      );
      expect(KonarStore.scoreKeysOf(done), ['whatsapp.campaign']);
    });
  });

  group('OTM daily duties', () {
    test('made for the OTM, never deleted, handed only within the online team', () async {
      final eco = await as(otmEmail);
      final k = eco.konar;
      k.ensureScoreDuties();
      for (final e in KonarStore.scoreDuties.entries) {
        final d = k.duties.firstWhere((d) => d.id == e.key);
        expect(d.ownerIds, eco.peopleWithRoles(e.value.roles), reason: '${e.key} for ${e.value.roles}');
      }
      expect(k.duties.firstWhere((d) => d.id == 'konar-push').ownerIds, contains(eco.currentEmployee.id));
      k.deleteDuty('konar-push');
      expect(k.duties.any((d) => d.id == 'konar-push'), isTrue, reason: 'cannot be deleted');
      final push = k.duties.firstWhere((d) => d.id == 'konar-push');
      expect(
        k.saveDuty(id: push.id, name: push.name, ownerIds: push.ownerIds, times: push.times, active: false),
        isNotNull,
        reason: 'stays on',
      );
      expect(k.saveDuty(id: push.id, name: push.name, ownerIds: const ['MN-CEO01'], times: push.times), isNotNull,
          reason: 'someone from the online team only');
      final os1 = eco.peopleWithRoles(const ['OS1']).first;
      expect(k.saveDuty(id: push.id, name: push.name, ownerIds: [os1], times: push.times), isNull,
          reason: 'handed over while the OTM is away');
      expect(k.duties.firstWhere((d) => d.id == 'konar-push').ownerIds, [os1]);
    });

    test('a finished duty counts on the day; its to-do cannot be deleted', () async {
      final eco = await as(otmEmail);
      final k = eco.konar;
      k.ensureScoreDuties();
      final today = DateTime.now();
      final id = k.duties.firstWhere((d) => d.id == 'konar-x').todoId(today, '11:00 AM');
      final todo = eco.tasks.firstWhere((t) => t.id == id);
      expect(todo.isImmutable, isTrue);
      expect(eco.deletePersonalTodo(id), isFalse);
      expect(k.dayCounts(today)['otherSocial.xpost'] ?? 0, 0);
      eco.tasks[eco.tasks.indexOf(todo)] = todo.copyWith(status: 'completed');
      expect(k.dayCounts(today)['otherSocial.xpost'], 1);
      // ... and on the month.
      final mo = ScorecardSync.applyApp(MonthlyScorecardModel(month: today.month, year: today.year), k);
      expect(mo.osmXPostActual, 1);
    });
  });

  group('Change requests and delay reasons', () {
    Workflow wf(String runner, {String? target}) => Workflow(
          id: 'WF-CH',
          templateKey: 'wa_channels',
          title: 'Channel post',
          createdBy: 'MN-TL1002',
          createdByName: 'Praveenkumar',
          createdAt: DateTime(2026, 12, 1),
          steps: [
            WorkflowStep(
              title: 'Channel Post',
              items: const [],
              assignees: [runner],
              needsPhoto: false,
              targets: {if (target != null) runner: target},
            ),
          ],
        );

    test('the person asks with a reason; the OTM accepts, picks who, and both are told', () async {
      final os1 = await as(os1Email);
      final me = os1.currentEmployee.id;
      os1.debugAddWorkflow(wf(me));
      expect(os1.requestWorkflowChange('WF-CH', 0, 'busy'), isNotNull, reason: 'a real reason');
      expect(os1.requestWorkflowChange('WF-CH', 0, 'On leave on Friday for a family function'), isNull);
      final asked = os1.companyNotifications.first;
      expect(asked.title, contains('Change request'));
      expect(asked.targetEmpIds, containsAll(os1.peopleWithRoles(const ['OTM'])));

      final otm = await as(otmEmail);
      otm.debugAddWorkflow(os1.workflows.firstWhere((w) => w.id == 'WF-CH'));
      final other = otm.peopleWithRoles(const ['OSH']).first;
      expect(os1.answerWorkflowChange('WF-CH', 0, me, replacementId: other), isNotNull,
          reason: 'only the OTM or the CEO');
      expect(otm.answerWorkflowChange('WF-CH', 0, me, replacementId: other), isNull);
      final step = otm.workflows.firstWhere((w) => w.id == 'WF-CH').steps.first;
      expect(step.assignees, [other]);
      expect(step.changeRequests, isEmpty);
      final notes = otm.companyNotifications.take(2).toList();
      expect(notes.any((n) => n.targetEmpIds.length == 1 && n.targetEmpIds.first == me), isTrue);
      expect(notes.any((n) => n.targetEmpIds.length == 1 && n.targetEmpIds.first == other), isTrue);
    });

    test('kept on: the request goes and the person is told', () async {
      final otm = await as(otmEmail);
      final os1 = otm.peopleWithRoles(const ['OS1']).first;
      otm.debugAddWorkflow(Workflow.fromMap({
        ...wf(os1).toMap(),
        'id': 'WF-CH',
        'steps': [
          {
            ...wf(os1).steps.first.toMap(),
            'changeRequests': {os1: 'Too many listings this week to finish'},
          },
        ],
      }));
      expect(otm.answerWorkflowChange('WF-CH', 0, os1), isNull);
      final step = otm.workflows.firstWhere((w) => w.id == 'WF-CH').steps.first;
      expect(step.assignees, [os1]);
      expect(step.changeRequests, isEmpty);
    });

    test('past the target: asked for the reason, which the OTM is told and sees', () async {
      final os1 = await as(os1Email);
      final me = os1.currentEmployee.id;
      os1.debugAddWorkflow(wf(me, target: '2026-12-01T10:00:00'));
      final step = os1.workflows.firstWhere((w) => w.id == 'WF-CH').steps.first;
      expect(step.needsDelayReason(me), isTrue);
      os1.checkOverdueWorkflows();
      expect(os1.companyNotifications.any((n) => n.id == EcosystemProvider.lateNoticeId('WF-CH', 0, me)), isTrue);
      expect(os1.setWorkflowDelayReason('WF-CH', 0, 'Photos came late from the studio'), isNull);
      final saved = os1.workflows.firstWhere((w) => w.id == 'WF-CH').steps.first;
      expect(saved.delayReasons[me], 'Photos came late from the studio');
      expect(saved.needsDelayReason(me), isFalse);
      final told = os1.companyNotifications.firstWhere((n) => n.title.contains('Delay reason'));
      expect(told.targetEmpIds, containsAll(os1.peopleWithRoles(const ['OTM'])));
      // Saved and read back.
      expect(WorkflowStep.fromMap(saved.toMap()).delayReasons[me], 'Photos came late from the studio');
    });

    testWidgets('the step shows the late box and the change button; the OTM sees the reason', (tester) async {
      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);
      late EcosystemProvider os1;
      await tester.runAsync(() async => os1 = await as(os1Email));
      final me = os1.currentEmployee.id;
      os1.debugAddWorkflow(wf(me, target: '2026-12-01T10:00:00'));
      await tester.pumpWidget(ChangeNotifierProvider<EcosystemProvider>.value(
        value: os1,
        child: const MaterialApp(home: WorkflowRoadmapScreen(workflowId: 'WF-CH')),
      ));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('wf_late_0')), findsOneWidget);
      expect(find.byKey(const Key('wf_change_ask_0')), findsOneWidget);
      await tester.tap(find.byKey(const Key('wf_delay_reason_0')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('wf_delay_text')), 'Photos came late from the studio');
      await tester.tap(find.byKey(const Key('wf_reason_save')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('wf_late_0')), findsNothing);
      expect(find.byKey(Key('wf_delay_0_$me')), findsOneWidget);
    });
  });

  test('a scorecard duty to-do keeps no delete button', () {
    final t = TaskItem(
      id: 'DUTY-konar-push-2026-12-18-1100AM',
      empId: '1',
      title: 'Push Notification',
      category: 'Konar duty',
      isDefaultSop: false,
      assignedByRole: 'system',
      assignedByName: 'Konar duty',
      due: '11:00 AM',
      priority: 'High Priority',
      status: 'pending',
    );
    expect(KonarStore.dutyScoreKeyOf(t.id), 'mobileApp.notification');
    expect(KonarStore.dutyScoreKeyOf('DUTY-abc-2026-12-18-1100AM'), isNull);
  });
}
