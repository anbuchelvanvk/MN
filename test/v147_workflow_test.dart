import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/core/services/push_notification_service.dart';
import 'package:mn_family_app/models/workflow_model.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/views/workflows/workflow_screens.dart';

/// Content Reel: step people, by Konar role (VPE, Ass.VPE, CC, OSH, OS1 ...).
const step1 = ['EXT-VPE', '33']; // VPE + Ass.VPE
const step2 = ['EXT-VPE', '65']; // VPE + OS1
const approve = ['MN-CEO01']; // CEO approval (the CEO approves everything)
const step3 = ['EXT-CC'];
const step4 = ['EXT-AC', 'EXT-OSS'];
const step5 = ['6', '67']; // OSH + OS2

Future<EcosystemProvider> otmStartsReel() async {
  final eco = EcosystemProvider();
  await eco.loginWithFirebase(email: 'praveenkumarotm@mnj.com', password: 'x');
  final err = eco.createWorkflow(
    templateKey: 'content_reel',
    title: 'Diwali necklace reel',
    assignees: [step1, step2, approve, step3, step4, step5],
  );
  expect(err, isNull);
  return eco;
}

Future<void> signInAs(EcosystemProvider eco, String email) => eco.loginWithFirebase(email: email, password: 'x');

const pic = 'data:image/jpeg;base64,AA';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PushNotificationService.clearTestLogs();
  });

  test('Content Reel has the Konar steps with the CEO approval before publishing', () {
    final t = WorkflowTemplate.byKey('content_reel')!;
    expect(t.steps.map((s) => s.title), [
      'Content Planning',
      'Content Production',
      'CEO Approval',
      'Asset Master',
      'Content Publishing',
      'Response to Leads',
    ]);
    expect(t.steps.first.roles, ['VPE', 'ASS.VPE', 'OTM', 'CC']);
    expect(WorkflowTemplate.byKey('product_reel'), isNotNull);
  });

  test('only people with the step\'s roles can be picked', () async {
    final eco = EcosystemProvider();
    await signInAs(eco, 'praveenkumarotm@mnj.com');
    final planning = eco.eligibleForWorkflowStep(WorkflowTemplate.byKey('content_reel')!.steps.first);
    final roles = planning.map(EcosystemProvider.workflowRoleOf).toSet();
    expect(roles.difference({'VPE', 'ASS.VPE', 'OTM', 'CC'}), isEmpty);
    expect(planning.any((e) => e.id == '33'), isTrue, reason: 'Mithra is Ass.VPE');
    expect(planning.any((e) => e.id == '65'), isFalse, reason: 'Kaaviya (OS1) is not in planning');
  });

  test('only the OTM or CEO can start one, and every step needs people', () async {
    final eco = EcosystemProvider();
    await signInAs(eco, 'kaaviyaos1@mnj.com');
    expect(eco.canStartWorkflows, isFalse);
    expect(eco.createWorkflow(templateKey: 'content_reel', title: 'x', assignees: [step1, step2, approve, step3, step4, step5]),
        isNotNull);
    await signInAs(eco, 'praveenkumarotm@mnj.com');
    expect(eco.createWorkflow(templateKey: 'content_reel', title: 'x', assignees: [step1, [], approve, step3, step4, step5]),
        contains('Content Production'));
  });

  test('step 1 goes to its people; partly done until all finish; then step 2 unlocks', () async {
    final eco = await otmStartsReel();
    final wf = eco.workflows.first;
    expect(wf.activeIndex, 0);
    expect(wf.stateOf(1), WorkflowStepState.locked);
    // Step 1 people were told (and only they), with who else is on it.
    final started = eco.companyNotifications.firstWhere((n) => n.title.startsWith('🧭 New:'));
    expect(started.title, contains('Diwali necklace reel'));
    expect(started.targetEmpIds.toSet(), step1.toSet());
    expect(started.content, contains('Mithra'));

    // Mithra (Ass.VPE) does her part: partially done.
    await signInAs(eco, 'mithraassvpe@mnj.com');
    expect(eco.myWorkflowActions.map((a) => a.$2), [0]);
    expect(eco.markWorkflowStep(wf.id, 1, comment: 'Planned'), contains('locked'));
    expect(eco.markWorkflowStep(wf.id, 0), contains('comment'), reason: 'everyone writes a comment');
    expect(eco.markWorkflowStep(wf.id, 0, comment: 'Products picked'), isNull,
        reason: 'not the last one, so a photo is optional');
    var w = eco.workflows.first;
    expect(w.stateOf(0), WorkflowStepState.partial);
    expect(w.activeIndex, 0, reason: 'still step 1: the VPE has not finished');
    expect(eco.myWorkflowActions, isEmpty, reason: 'her part is done');

    // Kaaviya is not on step 1.
    await signInAs(eco, 'kaaviyaos1@mnj.com');
    expect(eco.markWorkflowStep(wf.id, 0, comment: 'x'), contains('not part'));
    expect(eco.myWorkflowActions, isEmpty, reason: 'step 2 is still locked for her');

    // Aravinda (VPE) finishes step 1: step 2 unlocks and its people are told.
    await signInAs(eco, 'aravindasamyvpe@mnj.com');
    expect(eco.markWorkflowStep(wf.id, 0, comment: 'Schedule fixed'), contains('photo'),
        reason: 'last one and nobody added a photo yet');
    expect(eco.workflows.first.activeIndex, 0);
    expect(eco.markWorkflowStep(wf.id, 0, comment: 'Schedule fixed', photoDataUrl: pic), isNull);
    w = eco.workflows.first;
    expect(w.stateOf(0), WorkflowStepState.done);
    expect(w.activeIndex, 1);
    expect(eco.companyNotifications.first.title, contains('Your turn'));
    expect(eco.companyNotifications.first.targetEmpIds.toSet(), step2.toSet());

    await signInAs(eco, 'kaaviyaos1@mnj.com');
    expect(eco.myWorkflowActions.map((a) => a.$2), [1], reason: 'now it is in her to-dos');
  });

  test('when the last step is done, the whole workflow is complete', () async {
    final eco = await otmStartsReel();
    final id = eco.workflows.first.id;
    final emails = {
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
    final plan = [step1, step2, approve, step3, step4, step5];
    for (var i = 0; i < plan.length; i++) {
      for (final emp in plan[i]) {
        await signInAs(eco, emails[emp]!);
        expect(eco.markWorkflowStep(id, i, comment: 'Done my part', photoDataUrl: pic), isNull,
            reason: 'step ${i + 1} by $emp');
      }
    }
    final w = eco.workflows.first;
    expect(w.isComplete, isTrue);
    expect(w.stepsDone, 6);
    expect(eco.companyNotifications.first.title, startsWith('✅ Completed'));
    expect(Workflow.fromMap(w.toMap()).isComplete, isTrue, reason: 'saved and read back');
  });

  testWidgets('roadmap: steps, people, and "mark my part done"', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 2600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    late EcosystemProvider eco;
    await tester.runAsync(() async {
      eco = await otmStartsReel();
      await signInAs(eco, 'mithraassvpe@mnj.com');
      // Her target date comes first (connected to-dos ask everyone for one).
      expect(eco.setWorkflowTarget(eco.workflows.first.id, 0, DateTime.now().add(const Duration(hours: 1))), isNull);
    });
    final id = eco.workflows.first.id;
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: eco,
      child: MaterialApp(home: WorkflowRoadmapScreen(workflowId: id)),
    ));
    await tester.pumpAndSettle();
    for (var i = 0; i < 6; i++) {
      expect(find.byKey(Key('wf_step_$i')), findsOneWidget);
    }
    expect(find.text('Locked'), findsNWidgets(5));
    expect(find.text('0 of 6 steps done'), findsOneWidget);
    await tester.tap(find.byKey(const Key('wf_done_0')));
    await tester.pumpAndSettle();
    // The sheet asks for a comment first.
    await tester.tap(find.byKey(const Key('wf_save_done')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Write a short comment'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('wf_comment_field')), 'Picked 3 necklaces');
    await tester.tap(find.byKey(const Key('wf_save_done')));
    await tester.pumpAndSettle();
    expect(find.text('Partially done · 1 of 2'), findsOneWidget);
    expect(find.textContaining('Picked 3 necklaces'), findsOneWidget, reason: 'her comment shows on the step');
    expect(find.textContaining('needs at least one photo'), findsOneWidget);
    expect(find.textContaining('Waiting for 1 more'), findsOneWidget);
  });

  testWidgets('OTM starts a workflow by picking people for each step', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 3200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final eco = EcosystemProvider();
    await tester.runAsync(() => signInAs(eco, 'praveenkumarotm@mnj.com'));
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: eco,
      child: const MaterialApp(home: WorkflowCreateScreen(templateKey: 'blog')),
    ));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('wf_title')), 'Pongal blog');
    await tester.tap(find.byKey(const Key('wf_create')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('wf_error')), findsOneWidget, reason: 'people not picked yet');
    // Google Blog: the OTM gives the assets, the AC writes and publishes.
    for (final (i, who) in [(0, eco.currentEmployee.id), (1, 'EXT-AC')]) {
      final chip = find.byKey(Key('wf_pick_${i}_$who'));
      await tester.ensureVisible(chip);
      await tester.tap(chip);
      await tester.pump();
    }
    await tester.ensureVisible(find.byKey(const Key('wf_create')));
    await tester.tap(find.byKey(const Key('wf_create')));
    await tester.pumpAndSettle();
    expect(eco.workflows.first.title, 'Pongal blog');
    expect(find.byType(WorkflowRoadmapScreen), findsOneWidget);
  });
}
