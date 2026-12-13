import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/core/services/push_notification_service.dart';
import 'package:mn_family_app/core/widgets/cross_dept_blocker_section.dart';
import 'package:mn_family_app/models/employee_model.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/views/hr/hr_portal_subpages.dart';
import 'package:mn_family_app/views/workflows/workflow_screens.dart';

const plan = [
  ['EXT-VPE', '33'],
  ['EXT-VPE', '65'],
  ['MN-CEO01'],
  ['EXT-CC'],
  ['EXT-AC', 'EXT-OSS'],
  ['6', '67'],
];
const emails = {
  'EXT-VPE': 'aravindasamyvpe@mnj.com',
  '33': 'mithraassvpe@mnj.com',
  '65': 'kaaviyaos1@mnj.com',
  'EXT-CC': 'samroycc@mnj.com',
  'EXT-AC': 'midhunkumarac@mnj.com',
  'EXT-OSS': 'subashoss@mnj.com',
  '6': 'gokulakrishnanosh@mnj.com',
  '67': 'nishaos2@mnj.com',
  'MN-CEO01': 'ceoofmn@mnjpark.com',
};
const pic = 'data:image/jpeg;base64,AA';

Future<void> signInAs(EcosystemProvider eco, String email) => eco.loginWithFirebase(email: email, password: 'x');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PushNotificationService.clearTestLogs();
  });

  test('a finished connected to-do: its overdue notice goes, and it is never told again', () async {
    final eco = EcosystemProvider();
    await signInAs(eco, 'praveenkumarotm@mnj.com');
    final due = DateTime.now().add(const Duration(days: 1));
    expect(eco.createWorkflow(templateKey: 'content_reel', title: 'Gold rings', assignees: plan, dueDate: due), isNull);
    final id = eco.workflows.first.id;
    final notice = EcosystemProvider.overdueNoticeId(id);

    // Late and not finished: told.
    eco.checkOverdueWorkflows(now: due.add(const Duration(days: 5)));
    expect(eco.companyNotifications.any((n) => n.id == notice), isTrue);

    for (var i = 0; i < plan.length; i++) {
      for (final emp in plan[i]) {
        await signInAs(eco, emails[emp]!);
        expect(eco.markWorkflowStep(id, i, comment: 'Done', photoDataUrl: pic), isNull);
      }
    }
    expect(eco.workflows.first.isComplete, isTrue);
    expect(eco.workflows.first.finishedAt, isNotNull);
    eco.checkOverdueWorkflows(now: due.add(const Duration(days: 6)));
    expect(eco.companyNotifications.any((n) => n.id == notice), isFalse, reason: 'removed once finished');
    expect(eco.activeCompanyNotifications.any((n) => n.id == notice), isFalse);
  });

  testWidgets('a finished connected to-do shows when it was due and when it was done', (tester) async {
    tester.view.physicalSize = const Size(1260, 6000);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    late EcosystemProvider eco;
    late String id;
    await tester.runAsync(() async {
      eco = EcosystemProvider();
      await signInAs(eco, 'praveenkumarotm@mnj.com');
      expect(
          eco.createWorkflow(
              templateKey: 'content_reel', title: 'Gold rings', assignees: plan, dueDate: DateTime.now().add(const Duration(days: 1))),
          isNull);
      id = eco.workflows.first.id;
      for (var i = 0; i < plan.length; i++) {
        for (final emp in plan[i]) {
          await signInAs(eco, emails[emp]!);
          eco.markWorkflowStep(id, i, comment: 'Done', photoDataUrl: pic);
        }
      }
    });
    await tester.pumpWidget(ChangeNotifierProvider.value(
        value: eco, child: MaterialApp(home: WorkflowRoadmapScreen(workflowId: id))));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('wf_done_pill')), findsOneWidget);
    expect(find.byKey(const Key('wf_due_pill')), findsNothing);
    final line = tester.widget<Text>(find.byKey(const Key('wf_finished_line'))).data!;
    expect(line, contains('Due '));
    expect(line, contains('Completed '));
    expect(line, contains('on time'));
  });

  test('a blocker title is the first line, without "Ticket Title:"', () {
    expect(CrossDeptBlockerSection.titleOf('Ticket Title: Lack of HR Support\nRaised By: Praveen'), 'Lack of HR Support');
    expect(CrossDeptBlockerSection.titleOf('\n  Mouse pad not given  \nmore'), 'Mouse pad not given');
    expect(CrossDeptBlockerSection.titleOf(''), 'Blocker ticket');
  });

  testWidgets('blockers: title only until tapped; a resolved one moves to Finished', (tester) async {
    tester.view.physicalSize = const Size(1260, 5000);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    final eco = EcosystemProvider();
    eco.setActiveEmpId('MN-CEO01');
    eco.raiseBlocker(
      raisedByDept: 'Online Department',
      raisedByName: 'Praveen Murali',
      blockingDept: 'Administration Department',
      issue: 'Ticket Title: Lack of HR Support\nRaised By: Praveen Murali\nThe mouse pad was never given.',
      slaDue: '04:00 PM',
    );
    final blk = eco.blockers.first;
    await tester.pumpWidget(ChangeNotifierProvider.value(
        value: eco,
        child: const MaterialApp(
            home: Scaffold(body: SingleChildScrollView(child: CrossDeptBlockerSection(department: 'Online Department', isCeoView: true))))));
    await tester.pumpAndSettle();
    expect(find.text('Lack of HR Support'), findsOneWidget);
    expect(find.byKey(Key('blocker_issue_${blk.id}')), findsNothing, reason: 'only the title until tapped');
    await tester.tap(find.byKey(Key('blocker_card_${blk.id}')));
    await tester.pumpAndSettle();
    expect(find.byKey(Key('blocker_issue_${blk.id}')), findsOneWidget);

    eco.respondToBlocker(blockerId: blk.id, responseText: 'Given today', respondedByName: 'HR');
    eco.resolveBlocker(blk.id);
    await tester.pumpAndSettle();
    expect(find.text('Lack of HR Support'), findsNothing, reason: 'not on the open list any more');
    expect(find.text('Open (0)'), findsOneWidget);
    await tester.ensureVisible(find.text('Finished (1)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Finished (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Lack of HR Support'), findsOneWidget);
    expect(find.text('RESOLVED'), findsOneWidget);
  });

  testWidgets('HR staff directory: each person under their own department', (tester) async {
    tester.view.physicalSize = const Size(1260, 9000);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    late EcosystemProvider eco;
    await tester.runAsync(() async {
      eco = EcosystemProvider();
      await eco.loginWithFirebase(email: 'admin@mnj.com', password: 'x');
    });
    Employee e(String id, String name, String role, String dept) => Employee.fromMap({
          'id': id, 'empNo': id, 'name': name, 'role': role, 'roleType': 'team_lead', 'roleCode': 'GEN',
          'dept': dept, 'status': 'active',
        }, id);
    eco.employees.addAll([
      e('7', 'Mohankumar', 'Accounts Head', 'Accounts Department'),
      e('55', 'Sandhiya', 'Order Head', 'Order Department'),
      e('17', 'Lakshmi Priya', 'Purchase Head', 'Purchase Department'),
    ]);
    await tester.pumpWidget(ChangeNotifierProvider.value(value: eco, child: const MaterialApp(home: HrStaffDirectoryScreen())));
    await tester.pumpAndSettle();
    for (final d in ['Online Department', 'Accounts Department', 'Order Department', 'Purchase Department']) {
      expect(find.byKey(Key('staff_dept_$d')), findsOneWidget, reason: d);
    }
    double y(Finder f) => tester.getTopLeft(f).dy;
    // Mohankumar sits under Accounts, after the Accounts heading and before Order's.
    final mohan = find.text('Mohankumar').first;
    expect(y(mohan), greaterThan(y(find.byKey(const Key('staff_dept_Accounts Department')))));
    expect(y(mohan), lessThan(y(find.byKey(const Key('staff_dept_Order Department')))));
    expect(y(find.byKey(const Key('staff_dept_Online Department'))),
        lessThan(y(find.byKey(const Key('staff_dept_Accounts Department')))),
        reason: 'Online first');
  });
}
