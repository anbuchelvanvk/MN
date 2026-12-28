import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/core/services/push_notification_service.dart';
import 'package:mn_family_app/models/konar_models.dart';
import 'package:mn_family_app/models/task_model.dart';
import 'package:mn_family_app/models/workflow_model.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/views/konar_hub/leads_orders.dart';
import 'package:mn_family_app/views/konar_hub/online_team_hub.dart';
import 'package:mn_family_app/views/workflows/workflow_screens.dart';

const otm = 'praveenkumarotm@mnj.com';
const ceo = 'ceoofmn@mnjpark.com';
const os1 = 'kaaviyaos1@mnj.com';
const osh = 'gokulakrishnanosh@mnj.com';
const ece = 'aashaece@mnj.com';
const ac = 'midhunkumarac@mnj.com';
const mithra = 'mithraassvpe@mnj.com';
const pic = 'data:image/jpeg;base64,AA';

Future<EcosystemProvider> as(String email, [EcosystemProvider? eco]) async {
  final e = eco ?? EcosystemProvider();
  await e.loginWithFirebase(email: email, password: 'x');
  return e;
}

WorkflowStep step(String title, List<String> people,
        {String type = WorkflowStepType.work, bool? photo, List<String> checkers = const []}) =>
    WorkflowStep(title: title, items: const [], assignees: people, type: type, needsPhoto: photo, checkers: checkers);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PushNotificationService.clearTestLogs();
    WorkflowTemplate.savedTemplates.clear();
  });

  group('Custom connected to-do', () {
    test('one-time steps, an approval step, and saving it as a template', () async {
      final eco = await as(otm);
      final steps = [
        step('Book the model', ['33'], photo: false),
        step('Shoot', ['EXT-VPE', '33']),
        step('CEO approval', ['MN-CEO01'], type: WorkflowStepType.approval),
      ];
      expect(eco.createWorkflow(templateKey: WorkflowTemplate.customKey, title: 'Showroom launch', steps: steps), isNull);
      final w = eco.workflows.first;
      expect(w.templateKey, 'custom');
      expect(w.steps[2].isApproval, isTrue);
      expect(w.steps[2].needsPhoto, isFalse);
      expect(eco.saveWorkflowTemplate(name: 'Launch with model', steps: steps), isNull);
      final saved = WorkflowTemplate.all.where((t) => t.saved).single;
      expect(saved.steps.map((s) => s.title), ['Book the model', 'Shoot', 'CEO approval']);
      expect(saved.steps[2].isApproval, isTrue);
      expect(WorkflowTemplate.byKey(saved.key), isNotNull);
      // Staff cannot save templates.
      await as(os1, eco);
      expect(eco.saveWorkflowTemplate(name: 'x', steps: steps), isNotNull);
    });

    test('the approver approves, or sends the work back with a note', () async {
      final eco = await as(otm);
      eco.createWorkflow(templateKey: 'custom', title: 'Banner', steps: [
        step('Design', ['33']),
        step('Approval', ['MN-CEO01'], type: WorkflowStepType.approval),
        step('Publish', ['EXT-OSS'], photo: false),
      ]);
      final id = eco.workflows.first.id;
      await as(mithra, eco);
      expect(eco.markWorkflowStep(id, 0, comment: 'Banner v1', photoDataUrl: pic), isNull);
      await as(ceo, eco);
      expect(eco.sendBackWorkflowStep(id, 1, ''), contains('change'));
      expect(eco.sendBackWorkflowStep(id, 1, 'Make the gold brighter'), isNull);
      var w = eco.workflows.first;
      expect(w.activeIndex, 0, reason: 'back to the design step');
      expect(w.steps[0].doneBy, isEmpty);
      expect(w.steps[0].returnNote, contains('Make the gold brighter'));
      await as(mithra, eco);
      expect(eco.markWorkflowStep(id, 0, comment: 'Banner v2', photoDataUrl: pic), isNull);
      expect(eco.workflows.first.steps[0].returnNote, isEmpty);
      await as(ceo, eco);
      expect(eco.markWorkflowStep(id, 1, comment: 'Approved'), isNull, reason: 'no photo needed to approve');
      w = eco.workflows.first;
      expect(w.activeIndex, 2);
    });
  });

  group('Delete a connected to-do', () {
    test('the OTM deletes it for everyone; staff cannot', () async {
      final eco = await as(otm);
      eco.createWorkflow(
          templateKey: 'custom', title: 'Old banner job', steps: [step('Design', ['33']), step('Post', ['65'])]);
      final id = eco.workflows.first.id;
      await as(mithra, eco);
      expect(eco.markWorkflowStep(id, 0, comment: 'Draft', photoDataUrl: pic), isNull);
      expect(eco.deleteWorkflow(id), contains('OTM'));
      expect(eco.workflows.any((w) => w.id == id), isTrue);
      await as(otm, eco);
      expect(eco.deleteWorkflow(id), isNull);
      expect(eco.workflows.any((w) => w.id == id), isFalse);
      expect(eco.companyNotifications.first.title, contains('Removed'));
      expect(eco.companyNotifications.first.targetEmpIds, ['65'],
          reason: 'only the person working on it now; Mithra had finished her part');
    });

    testWidgets('the roadmap has a Delete button for the OTM', (tester) async {
      await tester.binding.setSurfaceSize(const Size(420, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      late EcosystemProvider eco;
      await tester.runAsync(() async {
        eco = await as(otm);
        eco.createWorkflow(templateKey: 'custom', title: 'Temp job', steps: [step('Do', ['33'])]);
      });
      final id = eco.workflows.first.id;
      await tester.pumpWidget(ChangeNotifierProvider.value(
        value: eco,
        child: MaterialApp(home: Builder(builder: (c) => TextButton(
          onPressed: () => Navigator.push(c, MaterialPageRoute(builder: (_) => WorkflowRoadmapScreen(workflowId: id))),
          child: const Text('open'),
        ))),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('wf_delete')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('wf_delete_confirm')));
      await tester.pumpAndSettle();
      expect(eco.workflows.any((w) => w.id == id), isFalse);
      expect(find.byType(WorkflowRoadmapScreen), findsNothing, reason: 'back to the list');
    });
  });

  group('Lead board', () {
    test('OS1 adds leads; ad leads go to the OSH; converting starts the order', () async {
      final eco = await as(os1);
      final k = eco.konar;
      expect(k.addLead(customerName: '', source: 'Instagram', brand: 'MN Jewel Park'), isNotNull);
      expect(k.addLead(customerName: 'Priya', phone: '98765', source: 'WhatsApp 1', brand: 'MN Jewel Park', requirement: 'Bridal set'),
          isNull);
      expect(k.addLead(customerName: 'Ad person', source: 'Instagram', brand: 'Vadivam', isAd: true), isNull);
      final ad = k.leads.firstWhere((l) => l.isAd);
      expect(ad.ownerId, '6', reason: 'ad leads go to the OSH first');
      final lead = k.leads.firstWhere((l) => l.customerName == 'Priya');
      expect(lead.ownerId, '65');
      expect(k.updateLead(lead.id, ownerId: '67'), contains('OSH'), reason: 'only the OSH / OTM / CEO assign');
      expect(k.updateLead(lead.id, label: 'Hot Lead', nextFollowUp: DateTime.now().subtract(const Duration(minutes: 1))), isNull);
      expect(k.dueFollowUps.map((l) => l.id), contains(lead.id));
      final before = eco.onlineOrders.length;
      expect(k.convertLead(lead.id, value: 120000, category: 'Chain'), isNull);
      final converted = k.leadById(lead.id)!;
      expect(converted.isConverted, isTrue);
      // The order goes to the original Online Orders page (same stages and checklist).
      expect(eco.onlineOrders.length, before + 1);
      final order = eco.onlineOrders.firstWhere((o) => o.orderId == converted.orderId);
      expect(order.customerName, 'Priya');
      expect(order.handledByEmpId, '65', reason: 'the lead owner handles it');
      expect(order.salesChannel, 'WhatsApp');
      expect(order.jewelleryCategory, 'Chain');
      expect(order.checklist, isNotEmpty);
      expect(eco.workflows.where((w) => w.isOrder), isEmpty, reason: 'orders are not workflows');
      expect(k.convertLead(lead.id), contains('already'));
      // The OSH can assign the ad lead.
      await as(osh, eco);
      expect(k.updateLead(ad.id, ownerId: '67'), isNull);
      expect(k.leadById(ad.id)!.ownerName, contains('Nisha'));
    });
  });

  group('Duties on the clock', () {
    test('the owner gets today\'s duty as a to-do that needs a photo', () async {
      final eco = await as(otm);
      final k = eco.konar;
      expect(k.addKonarDuties(), greaterThan(3));
      expect(k.duties.any((d) => d.name.startsWith('Gold rate') && d.times.contains('04:00 PM')), isTrue);
      await as(ece, eco);
      k.syncMyDutyTodos();
      final mine = k.dutyTodosOf('73');
      expect(mine.where((t) => t.title == 'Gold rate: website & app'), hasLength(2), reason: '10:30 AM and 4:00 PM');
      final gold = mine.firstWhere((t) => t.due == '10:30 AM');
      expect(gold.needsPhotoProof, isTrue);
      eco.toggleTaskCompletion(gold.id);
      expect(eco.tasks.firstWhere((t) => t.id == gold.id).isCompleted, isFalse, reason: 'needs the complete box');
      eco.completeTask(gold.id, proofText: 'Updated');
      expect(eco.tasks.firstWhere((t) => t.id == gold.id).isCompleted, isFalse, reason: 'no photo, not done');
      eco.completeTask(gold.id, proofText: 'Updated', photoUrl: pic);
      expect(eco.tasks.firstWhere((t) => t.id == gold.id).isCompleted, isTrue);
      k.syncMyDutyTodos();
      expect(k.dutyTodosOf('73').where((t) => t.title == 'Gold rate: website & app'), hasLength(2), reason: 'never made twice');
    });

    test('every 3 days / weekly duties fall on the right days; yesterday\'s duty is not carried', () {
      final d = RecurringDuty(id: 'D', name: 'Banner', ownerIds: const ['x'], times: const ['12:00 PM'], everyDays: 3, startDay: '2026-12-01');
      expect(d.isDueOn(DateTime(2026, 12, 1)), isTrue);
      expect(d.isDueOn(DateTime(2026, 12, 2)), isFalse);
      expect(d.isDueOn(DateTime(2026, 12, 4)), isTrue);
      final yesterday = DateTime.now().subtract(const Duration(days: 1));
      final t = TaskItem(
        id: 'DUTY-D-${TaskItem.dayKey(yesterday)}-1200PM',
        empId: 'x',
        title: 'Banner',
        category: 'Konar duty',
        isDefaultSop: false,
        assignedByRole: 'system',
        assignedByName: 'Konar duty',
        due: '12:00 PM',
        priority: 'High',
        status: 'pending',
        isImmutable: false,
        forDate: TaskItem.dayKey(yesterday),
      );
      expect(t.isPastDuty(), isTrue);
      expect(t.carriedFrom(), isNull);
    });
  });

  group('Asset Master (= Media Review library)', () {
    test('a content workflow puts its asset in Media Review; publishing takes it out; low stock alerts the OTM', () async {
      final eco = await as(otm);
      final k = eco.konar;
      eco.createWorkflow(templateKey: 'content_reel', title: 'Temple reel', steps: [
        step('Asset Master', ['MN-TL1002'], photo: false),
        step('Content Publishing', ['MN-TL1002'], photo: false),
      ]);
      final id = eco.workflows.first.id;
      expect(k.readyCount('content_reel'), 0);
      eco.markWorkflowStep(id, 0, comment: 'Files in the library');
      final media = eco.mediaAssets.firstWhere((m) => m.id == 'MEDIA-$id');
      expect(media.isApprovedByCeo, isTrue);
      expect(media.category, 'Content Reel');
      expect(k.readyCount('content_reel'), 1);
      expect(k.lowStock.containsKey('content_reel'), isTrue, reason: '1 of 7');
      for (var i = 0; i < 7; i++) {
        eco.addApprovedMediaAsset(id: 'M$i', title: 'Reel $i', category: 'Content Reel');
      }
      expect(k.lowStock.containsKey('content_reel'), isFalse);
      eco.markWorkflowStep(id, 1, comment: 'Posted');
      expect(eco.mediaAssets.firstWhere((m) => m.id == 'MEDIA-$id').isPublished, isTrue);
      expect(k.readyCount('content_reel'), 7);
      k.publishAsset('M0');
      expect(eco.companyNotifications.first.title, contains('Low stock'));
    });
  });

  group('Design desk', () {
    test('24-hour request, delivery, and no new request until rated', () async {
      final eco = await as(mithra);
      final k = eco.konar;
      expect(k.requestDesign(requirement: 'Diwali offer banner, 1080x1080'), isNull);
      final id = k.designs.first.id;
      expect(k.designs.first.dueAt.difference(k.designs.first.receivedAt).inHours, 24);
      expect(k.deliverDesign(id, 'link'), isNotNull, reason: 'Mithra is not a designer');
      await as(otm, eco);
      expect(k.isDesigner, isTrue);
      expect(k.takeDesign(id), isNull);
      expect(k.deliverDesign(id, 'Shared in the design group'), isNull);
      expect(k.designs.first.onTime, isTrue);
      await as(mithra, eco);
      expect(k.myUnratedDesign, isNotNull);
      expect(k.requestDesign(requirement: 'Another banner please'), contains('rate'));
      expect(k.rateDesign(id, team: 5, customer: 4), isNull);
      expect(k.requestDesign(requirement: 'Another banner please'), isNull);
      final m = k.metricsFor(DateTime.now()).firstWhere((x) => x.key == 'design_hours');
      expect(m.lowerIsBetter, isTrue);
      expect(m.met, isTrue);
    });
  });

  group('AC weekly report and targets', () {
    test('only the AC submits; checks the numbers; the CEO is told', () async {
      final eco = await as(os1);
      final k = eco.konar;
      final week = konarWeekKey(DateTime.now());
      final rows = [const AcChannelRow(channel: 'Instagram', allocated: 10000, used: 8000, leads: 40, conversions: 6)];
      expect(k.submitAcReport(week: week, rows: rows), contains('GTM Engineer'));
      await as(ac, eco);
      expect(k.acDueThisWeek, isTrue);
      expect(
          k.submitAcReport(week: week, rows: [const AcChannelRow(channel: 'Google', allocated: 100, used: 200)]),
          contains('more than'));
      expect(k.submitAcReport(week: week, rows: rows, note: 'Reels did well'), isNull);
      expect(k.acDueThisWeek, isFalse);
      expect(eco.companyNotifications.first.targetEmpIds, ['MN-CEO01']);
      expect(k.reportForWeek(week)!.costPerLead, 200);
    });

    test('a converted lead\'s value counts in the sales target the day it is converted', () async {
      final eco = await as(otm);
      final k = eco.konar;
      expect(k.addLead(customerName: 'Sale A', source: 'WhatsApp 1', brand: 'MN Jewel Park', value: 173147.8), isNull);
      expect(k.addLead(customerName: 'Open B', source: 'WhatsApp 1', brand: 'MN Jewel Park', value: 50000), isNull);
      num sales() => k.metricsFor(DateTime.now()).firstWhere((x) => x.key == 'sales_value').actual;
      expect(sales(), 0, reason: 'an open lead is not a sale yet');
      final lead = k.leads.firstWhere((l) => l.customerName == 'Sale A');
      expect(k.convertLead(lead.id), isNull);
      expect(sales(), 173147.8, reason: 'counted at once, before the order is completed');
      expect(k.addLead(customerName: 'App C', source: 'Mobile App', brand: 'MN Jewel Park', value: 1000), isNull);
      num appOrders() => k.metricsFor(DateTime.now()).firstWhere((x) => x.key == 'app_orders').actual;
      expect(appOrders(), 0);
      expect(k.convertLead(k.leads.firstWhere((l) => l.customerName == 'App C').id), isNull);
      expect(appOrders(), 1, reason: 'counted in the month it was converted');
      final lastMonth = DateTime(DateTime.now().year, DateTime.now().month - 1, 5);
      expect(k.metricsFor(lastMonth).firstWhere((x) => x.key == 'sales_value').actual, 0);
    });

    test('targets count finished workflows, leads and orders by themselves', () async {
      final eco = await as(otm);
      eco.createWorkflow(templateKey: 'content_reel', title: 'R1', steps: [step('Do it', ['MN-TL1002'], photo: false)]);
      eco.markWorkflowStep(eco.workflows.first.id, 0, comment: 'done');
      eco.konar.addLead(customerName: 'Lead A', source: 'WhatsApp 2', brand: 'MN Jewel Park');
      eco.konar.addLead(customerName: 'Lead B', source: 'Google', brand: 'MN Jewel Park');
      final m = {for (final x in eco.konar.metricsFor(DateTime.now())) x.key: x};
      expect(m['content_reels']!.actual, 1);
      expect(m['content_reels']!.target, 30);
      expect(m['whatsapp_leads']!.actual, 1);
      expect(m['google_leads']!.actual, 1);
      expect(m['conversations']!.actual, 2);
      expect(eco.konar.dayCounts(DateTime.now())['instagram.contentReel'], 1);
      final people = eco.konar.contributions(DateTime.now());
      expect(people.first.empId, 'MN-TL1002');
      // Targets can be changed by the OTM / CEO only.
      expect(eco.konar.saveSettings(const KonarSettings(targets: {'content_reels': 40})), isNull);
      expect(eco.konar.metricsFor(DateTime.now()).firstWhere((x) => x.key == 'content_reels').target, 40);
      await as(os1, eco);
      expect(eco.konar.saveSettings(const KonarSettings()), isNotNull);
    });
  });

  group('Allocate as group', () {
    test('the same to-do for two or more people, each seeing the group', () async {
      final eco = await as(otm);
      expect(
          eco.assignTaskToGroup(
              empIds: ['65'], title: 'x', category: 'Group To-Do', priority: 'Standard', due: '05:00 PM',
              assignedByRole: 'team_lead', assignedByName: 'OTM'),
          contains('two'));
      expect(
          eco.assignTaskToGroup(
              empIds: ['65', '67', '33'],
              title: 'Diwali stall setup',
              category: 'Group To-Do',
              priority: 'High Priority',
              due: '06:00 PM',
              assignedByRole: 'team_lead',
              assignedByName: 'OTM',
              forDay: DateTime.now().add(const Duration(days: 1))),
          isNull);
      final given = eco.tasks.where((t) => t.title == 'Diwali stall setup').toList();
      expect(given.map((t) => t.empId).toSet(), {'65', '67', '33'});
      expect(given.map((t) => t.id).toSet(), hasLength(3), reason: 'each person has their own copy');
      expect(given.first.groupIds.toSet(), {'65', '67', '33'});
      expect(TaskItem.fromMap(given.first.toMap()).groupIds, hasLength(3), reason: 'saved and read back');
    });
  });

  group('Screens', () {
    testWidgets('Online Team hub shows the targets and every tool', (tester) async {
      await tester.binding.setSurfaceSize(const Size(420, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      late EcosystemProvider eco;
      await tester.runAsync(() async => eco = await as(otm));
      await tester.pumpWidget(ChangeNotifierProvider.value(value: eco, child: const MaterialApp(home: OnlineTeamHubScreen())));
      await tester.pump();
      expect(find.byKey(const Key('konar_targets_card')), findsOneWidget);
      for (final label in ['Targets', 'Lead Board', 'Online Orders', 'Asset Master', 'Duties', 'Design Desk', 'GTM Engineer Report']) {
        expect(find.text(label), findsWidgets, reason: label);
      }
    });

    testWidgets('a lead is added from the Lead Board', (tester) async {
      await tester.binding.setSurfaceSize(const Size(420, 2000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      late EcosystemProvider eco;
      await tester.runAsync(() async => eco = await as(os1));
      await tester.pumpWidget(ChangeNotifierProvider.value(value: eco, child: const MaterialApp(home: LeadBoardScreen())));
      await tester.pump();
      await tester.tap(find.byKey(const Key('lead_add')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('lead_name')), 'Kavya');
      await tester.enterText(find.byKey(const Key('lead_req')), 'Gold chain 10 g');
      await tester.tap(find.byKey(const Key('lead_save')));
      await tester.pumpAndSettle();
      expect(eco.konar.leads.single.customerName, 'Kavya');
      expect(find.text('Kavya'), findsOneWidget);
    });

    testWidgets('the picker offers Custom; a custom step can be an approval', (tester) async {
      await tester.binding.setSurfaceSize(const Size(420, 2600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      late EcosystemProvider eco;
      await tester.runAsync(() async => eco = await as(otm));
      await tester.pumpWidget(ChangeNotifierProvider.value(
        value: eco,
        child: const MaterialApp(home: WorkflowCreateScreen(templateKey: WorkflowTemplate.customKey)),
      ));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('wf_draft_0')), findsNothing, reason: 'no steps until you add them');
      await tester.tap(find.byKey(const Key('wf_add_step_end')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('wf_step_title')), 'Approve the mood board');
      await tester.tap(find.text('Approval'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('wf_step_save')));
      await tester.pumpAndSettle();
      expect(find.text('Approve the mood board'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('wf_pick_0_MN-CEO01')));
      await tester.tap(find.byKey(const Key('wf_pick_0_MN-CEO01')));
      await tester.pump();
      await tester.enterText(find.byKey(const Key('wf_title')), 'Mood board');
      await tester.ensureVisible(find.byKey(const Key('wf_create')));
      await tester.tap(find.byKey(const Key('wf_create')));
      await tester.pumpAndSettle();
      expect(eco.workflows.first.steps.single.isApproval, isTrue);
      expect(find.byType(WorkflowRoadmapScreen), findsOneWidget);
    });
  });
}
