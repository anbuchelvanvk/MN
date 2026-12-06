import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/core/services/notice_links.dart';
import 'package:mn_family_app/core/services/push_notification_service.dart';
import 'package:mn_family_app/core/widgets/cross_dept_blocker_section.dart';
import 'package:mn_family_app/models/workflow_model.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/views/workflows/workflow_screens.dart';

const step1 = ['EXT-VPE', '33'];
const step2 = ['EXT-VPE', '65']; // Kaaviya (OS1) is on step 2
const approve = ['MN-CEO01'];
const step3 = ['EXT-CC'];
const step4 = ['EXT-AC', 'EXT-OSS'];
const step5 = ['6', '67'];

Future<EcosystemProvider> as(String email) async {
  final eco = EcosystemProvider();
  await eco.loginWithFirebase(email: email, password: 'x');
  return eco;
}

DateTime day(DateTime d, int plus) => DateTime(d.year, d.month, d.day + plus);

void phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.reset);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PushNotificationService.clearTestLogs();
  });
  final now = DateTime.now();
  final due = DateTime.now().add(const Duration(hours: 3));

  group('Blocker against one person', () {
    test('the staff list is the chosen department\'s people, and only they and the lead are told', () async {
      final eco = await as('kaaviyaos1@mnj.com');
      final staff = eco.blockerStaff('Administration Department');
      expect(staff, isNotEmpty);
      expect(staff.every((e) => e.worksIn('Administration Department')), isTrue);
      expect(staff.any((e) => e.id == eco.currentEmployee.id), isFalse);
      final target = staff.first;
      final whole = eco.blockerRecipients('Administration Department');

      expect(
        eco.raiseBlocker(
          raisedByDept: 'Online Department',
          raisedByName: 'Kaaviya',
          blockingDept: 'Administration Department',
          issue: 'Boxes not sent',
          dueAt: due,
          againstEmpId: target.id,
        ),
        isNull,
      );
      final b = eco.blockers.first;
      expect(b.againstEmpId, target.id);
      expect(b.againstName, target.name);
      expect(b.againstLabel, 'Administration Department · ${target.name}');
      final n = eco.companyNotifications.firstWhere((n) => n.id == 'NOTIF-BLK-${b.id}');
      expect(n.targetEmpIds, contains(target.id));
      expect(n.targetEmpIds, contains('50'), reason: 'the HR head leads Administration');
      expect(b.answerEmpIds.length, lessThan(whole.length), reason: 'not the whole department');
      expect(n.targetEmpIds, contains('MN-CEO01'), reason: 'the CEO is told too');
      expect(n.title, contains(target.name));
      expect(n.senderName, eco.currentEmployee.name, reason: 'sent in the raiser\'s own name');
    });

    test('someone from another department is refused', () async {
      final eco = await as('kaaviyaos1@mnj.com');
      expect(
        eco.raiseBlocker(
          raisedByDept: 'Online Department',
          raisedByName: 'Kaaviya',
          blockingDept: 'Administration Department',
          issue: 'x',
          dueAt: due,
          againstEmpId: '67',
        ),
        contains('Pick people from'),
      );
    });

    testWidgets('the form shows the sender\'s name and a staff picker for the department', (tester) async {
      phone(tester);
      late EcosystemProvider eco;
      await tester.runAsync(() async => eco = await as('kaaviyaos1@mnj.com'));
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
      expect(tester.takeException(), isNull);
      final sender = tester.widget<Text>(find.byKey(const Key('blocker_sender')));
      expect(sender.textSpan!.toPlainText(), contains(eco.currentEmployee.name));
      final against = tester.widget<DropdownButtonFormField<String>>(find.byKey(const Key('blocker_against')));
      final dept = against.initialValue!;
      final staff = find.byKey(ValueKey('blocker_against_staff_$dept'));
      expect(staff, findsOneWidget);
      expect(find.textContaining('Whole department'), findsOneWidget);
    });
  });

  group('Connected to-do target dates', () {
    Future<EcosystemProvider> start({DateTime? dueDate}) async {
      final eco = await as('praveenkumarotm@mnj.com');
      expect(
        eco.createWorkflow(
          templateKey: 'content_reel',
          title: 'Pongal reel',
          dueDate: dueDate,
          assignees: [step1, step2, approve, step3, step4, step5],
        ),
        isNull,
      );
      return eco;
    }

    test('everyone on it is asked to set their target date', () async {
      final eco = await start(dueDate: day(now, 10));
      final w = eco.workflows.first;
      expect(w.askTargets, isTrue);
      expect(Workflow.fromMap(w.toMap()).askTargets, isTrue);
      final n = eco.companyNotifications.firstWhere((n) => n.id == 'NOTIF-WFTARGET-${w.id}');
      expect(n.targetEmpIds, containsAll(['33', '65', '6', '67']));
      expect(NoticeLinks.of(n, eco)!.target, 'workflow:${w.id}');
      expect(w.missingTargets('65'), [1]);
    });

    test('the target must be within the overall due date', () async {
      final eco = await start(dueDate: day(now, 5));
      final w = eco.workflows.first;
      await eco.loginWithFirebase(email: 'kaaviyaos1@mnj.com', password: 'x');
      expect(eco.setWorkflowTarget(w.id, 1, day(now, 6)), contains('on or before the overall due'));
      expect(eco.setWorkflowTarget(w.id, 1, day(now, -1)), contains('today or a later'));
      expect(eco.setWorkflowTarget(w.id, 0, day(now, 2)), contains('not part of this step'));
      expect(eco.setWorkflowTarget(w.id, 1, day(now, 5)), isNull);
      final saved = eco.workflows.first;
      expect(saved.steps[1].targetOf('65'), day(now, 5));
      expect(saved.missingTargets('65'), isEmpty);
      expect(WorkflowStep.fromMap(saved.steps[1].toMap()).targetOf('65'), day(now, 5));
    });

    test('with no overall due date any future date is fine', () async {
      final eco = await start();
      final w = eco.workflows.first;
      await eco.loginWithFirebase(email: 'kaaviyaos1@mnj.com', password: 'x');
      expect(eco.setWorkflowTarget(w.id, 1, day(now, 90)), isNull);
    });

    test('a person past their own target is late', () {
      final s = WorkflowStep(title: 'x', items: const [], assignees: const ['65'], targets: {'65': '2026-01-10'});
      expect(s.isPersonLate('65', DateTime(2026, 1, 10, 22)), isFalse);
      expect(s.isPersonLate('65', DateTime(2026, 1, 11, 9)), isTrue);
    });
  });

  group('Overdue connected to-dos (alert zone)', () {
    Workflow wf(DateTime? dueDate) => Workflow(
          id: 'WF-OLD',
          templateKey: 'content_reel',
          title: 'Old reel',
          createdBy: 'MN-TL1002',
          createdByName: 'Praveenkumar',
          createdAt: DateTime(2026, 1, 1),
          dueDate: dueDate,
          steps: const [WorkflowStep(title: 'Plan', items: [], assignees: ['65'])],
        );

    test('marked overdue once it is more than 2 days past the overall due date', () {
      final w = wf(DateTime(2026, 3, 10));
      expect(w.isOverdue(DateTime(2026, 3, 11)), isFalse);
      expect(w.isOverdue(DateTime(2026, 3, 12, 23)), isFalse, reason: '2 days late: not yet');
      expect(w.isOverdue(DateTime(2026, 3, 13, 8)), isTrue, reason: '3 days late: overdue');
      expect(w.daysPastDue(DateTime(2026, 3, 13, 8)), 3);
      expect(wf(null).isOverdue(DateTime(2030)), isFalse, reason: 'no overall due date: never overdue');
    });

    test('everyone involved and the CEO are told once', () async {
      final eco = await as('praveenkumarotm@mnj.com');
      eco.debugAddWorkflow(wf(day(now, -5)));
      eco.checkOverdueWorkflows();
      eco.checkOverdueWorkflows();
      final told = eco.companyNotifications.where((n) => n.id == 'NOTIF-WFOVERDUE-WF-OLD').toList();
      expect(told, hasLength(1));
      expect(told.single.targetEmpIds, containsAll(['65', 'MN-TL1002', 'MN-CEO01']));
      expect(told.single.title, '🚨 Overdue: Old reel');
      expect(NoticeLinks.of(told.single, eco)!.target, 'workflow:WF-OLD');
    });

    testWidgets('the list shows an alert zone with the overdue one first', (tester) async {
      phone(tester);
      late EcosystemProvider eco;
      await tester.runAsync(() async => eco = await as('praveenkumarotm@mnj.com'));
      eco.debugAddWorkflow(wf(day(now, -5)));
      await tester.pumpWidget(ChangeNotifierProvider.value(
        value: eco,
        child: const MaterialApp(home: WorkflowListScreen()),
      ));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('wf_alert_zone')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('wf_alert_zone')), matching: find.byKey(const Key('wf_card_WF-OLD'))),
          findsOneWidget);
      expect(find.byKey(const Key('wf_overdue_WF-OLD')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('on the roadmap, your part asks for your target date before "done"', (tester) async {
      phone(tester);
      late EcosystemProvider eco;
      late String id;
      await tester.runAsync(() async {
        eco = await as('praveenkumarotm@mnj.com');
        eco.createWorkflow(templateKey: 'content_reel', title: 'Reel', assignees: [step1, step2, approve, step3, step4, step5]);
        id = eco.workflows.first.id;
        await eco.loginWithFirebase(email: 'mithraassvpe@mnj.com', password: 'x');
      });
      expect(eco.currentEmployee.id, '33');
      await tester.pumpWidget(ChangeNotifierProvider.value(
        value: eco,
        child: MaterialApp(home: WorkflowRoadmapScreen(workflowId: id)),
      ));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('wf_target_0')), findsOneWidget);
      expect(find.text('Set your target date first'), findsOneWidget);
    });
  });
}
