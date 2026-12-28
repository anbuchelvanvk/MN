import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mn_family_app/core/services/person_work.dart';
import 'package:mn_family_app/models/employee_model.dart';
import 'package:mn_family_app/models/instant_sale_model.dart';
import 'package:mn_family_app/models/konar_models.dart';
import 'package:mn_family_app/models/workflow_model.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/views/dept_head/team_hub_screen.dart';
import 'package:mn_family_app/views/konar_hub/online_team_hub.dart';
import 'package:mn_family_app/views/shell/role_hubs.dart';
import 'package:mn_family_app/views/team_work/person_work_screen.dart';
import 'package:mn_family_app/views/team_work/team_work_screen.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const ceoEmail = 'ceoofmn@mnjpark.com';
const otmEmail = 'praveenkumarotm@mnj.com';

Future<EcosystemProvider> as(String email) async {
  final eco = EcosystemProvider();
  await eco.loginWithFirebase(email: email, password: 'x');
  return eco;
}

final px = Uint8List.fromList(List.filled(64, 7));
final month = DateTime(DateTime.now().year, DateTime.now().month);

Employee emp(EcosystemProvider eco, String id) => eco.allEmployees.firstWhere((e) => e.id == id);
PersonWork work(EcosystemProvider eco, String id) => PersonWork.of(eco, emp(eco, id), month);
List<String> keys(PersonWork w) => [for (final s in w.sections) s.key];

InstantSale sale(String bill, String handler) => InstantSale(
      id: '',
      billNo: bill,
      billDate: DateTime.now(),
      brand: 'MN Jewel Park',
      saleValue: 25000,
      metal: 'Gold',
      product: 'Gold Stud',
      detail: 'Ready Stock',
      payment: 'Bank Transfer',
      making: '13',
      platform: 'WhatsApp',
      handledById: handler,
      handledByName: 'Kaaviya',
      saleType: 'One to one',
      vaLevel: 'full',
      actualVa: '13',
      grams: 4.5,
      createdBy: handler,
      createdByName: 'Kaaviya',
      createdAt: DateTime.now(),
    );

Widget app(EcosystemProvider eco, Widget home, {double scale = 1}) => ChangeNotifierProvider.value(
      value: eco,
      child: MaterialApp(
        builder: (c, child) =>
            MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)), child: child!),
        home: home,
      ),
    );

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('each role gets its own sections; orders only for those who handle them', () async {
    final eco = await as(ceoEmail);
    eco.konar.ensureScoreDuties();
    for (final id in ['6', '65', '67', '73']) {
      expect(keys(work(eco, id)), contains('sales'), reason: id);
    }
    for (final e in eco.allEmployees.where((e) => !e.isCeo && !PersonWork.sells(e))) {
      final mine = eco.onlineOrders.any((o) => (o.reallocatedToEmpId ?? o.handledByEmpId) == e.id);
      if (!mine) expect(keys(PersonWork.of(eco, e, month)), isNot(contains('sales')), reason: e.name);
    }
    expect(keys(work(eco, 'EXT-AC')), containsAllInOrder(['campaigns', 'duties']));
    expect(keys(work(eco, 'EXT-VPE')), contains('media'));
  });

  test('Purchase and Accounts people get their own work, not orders', () async {
    final eco = await as(ceoEmail);
    for (final (id, role, dept) in [
      ('17', 'Purchase Head', 'Purchase Department'),
      ('7', 'Accounts Head', 'Accounts Department'),
    ]) {
      eco.debugAddEmployee(
          Employee.fromMap({'name': 'Person $id', 'role': role, 'dept': dept, 'roleType': 'team_lead'}, id));
    }
    expect(keys(work(eco, '17')), ['purchase']);
    expect(keys(work(eco, '7')), ['accounts']);
  });

  test('a sale moves only the seller, against the target set for them', () async {
    final eco = await as(ceoEmail);
    final k = eco.konar;
    expect(k.setPersonTargets('65', {'sales_value': 50000, 'sales_orders': 4}), isNull);
    expect(k.addInstantSale(sale('B1', '65'), billPhotos: [px], productPhotos: [px]), isNull);
    WorkTarget t(String id, String key) => work(eco, id).targets.firstWhere((t) => t.key == key);
    expect(t('65', 'sales_value').actual, 25000);
    expect(t('65', 'sales_value').progress, 0.5);
    expect(t('65', 'sales_orders').target, 4);
    expect(t('67', 'sales_value').actual, 0);
    expect(t('67', 'sales_value').hasTarget, isFalse);
    // Clearing one keeps the other.
    expect(k.setPersonTargets('65', {'sales_value': 0}), isNull);
    expect(t('65', 'sales_value').hasTarget, isFalse);
    expect(t('65', 'sales_orders').target, 4);
    expect(k.settings.target('sales_value'), 5000000, reason: 'the team target is untouched');
  });

  test('sales staff cannot set targets', () async {
    final eco = await as('kaaviyaos1@mnj.com');
    expect(eco.konar.setPersonTargets('65', {'sales_value': 1}), isNotNull);
  });

  test('a daily duty counts against the days it was due', () async {
    final eco = await as(otmEmail);
    eco.konar.debugSetDuties([
      RecurringDuty(
        id: 'konar-push',
        name: 'Push Notification',
        ownerIds: const ['MN-TL1002'],
        times: const ['11:00 AM'],
        startDay: '2026-01-01',
      ),
    ]);
    eco.konar.syncMyDutyTodos();
    final push = eco.tasks.firstWhere((t) => t.id.startsWith('DUTY-konar-push-'));
    expect(eco.recordScoreDuty(push.id, count: 2, photoUrl: 'data:image/jpeg;base64,AAAA'), isNull);
    final t = work(eco, 'MN-TL1002').targets.firstWhere((t) => t.key == 'duty_konar-push');
    final days = DateTime(month.year, month.month + 1, 0).day;
    expect(t.target, days * 3);
    expect(t.actual, 2);
    expect(t.expected, (DateTime.now().day - 1) * 3);
  });

  test('connected to-dos: waiting, later and finished steps', () async {
    final eco = await as(ceoEmail);
    eco.debugAddWorkflow(Workflow(
      id: 'W1',
      templateKey: 'custom',
      title: 'Reel',
      createdBy: 'MN-TL1002',
      createdByName: 'OTM',
      createdAt: DateTime.now(),
      steps: [
        WorkflowStep(
            title: 'Shoot',
            items: const [],
            assignees: const ['EXT-VPE'],
            needsPhoto: false,
            doneBy: {'EXT-VPE': DateTime.now().toIso8601String()}),
        const WorkflowStep(title: 'Edit', items: [], assignees: ['EXT-CC'], needsPhoto: false),
        const WorkflowStep(title: 'Post', items: [], assignees: ['EXT-OSS'], needsPhoto: false),
      ],
    ));
    expect(work(eco, 'EXT-VPE').stepsDone, 1);
    expect(work(eco, 'EXT-CC').waitingSteps.single.step, 'Edit');
    expect(work(eco, 'EXT-OSS').laterSteps.single.step, 'Post');
    expect(work(eco, 'EXT-OSS').waitingSteps, isEmpty);
  });

  test('who sees whom: the CEO everyone, a lead their team, staff nobody', () async {
    final ceo = await as(ceoEmail);
    expect(teamWorkPeople(ceo).length, ceo.employees.where((e) => !e.isCeo).length);
    final otm = await as(otmEmail);
    final team = teamWorkPeople(otm).map((e) => e.id);
    expect(team.first, 'MN-TL1002');
    expect(team, containsAll(['65', 'EXT-AC']));
    expect(team, isNot(contains('50')), reason: 'HR is not on the team');
    expect(teamWorkPeople(await as('kaaviyaos1@mnj.com')), isEmpty);
  });

  testWidgets('every profile and the list fit a small phone with large text', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final eco = await as(ceoEmail);
    eco.konar.ensureScoreDuties();
    eco.konar.setPersonTargets('65', {'sales_value': 1250000});
    await tester.pumpWidget(app(eco, const TeamWorkScreen(), scale: 1.3));
    await tester.pumpAndSettle();
    await tester.drag(find.byKey(const Key('team_work_list')), const Offset(0, -3000));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    for (final e in teamWorkPeople(eco)) {
      await tester.pumpWidget(app(eco, PersonWorkScreen(key: ValueKey(e.id), empId: e.id), scale: 1.3));
      await tester.pumpAndSettle();
      for (var i = 0; i < 6; i++) {
        await tester.drag(find.byKey(const Key('person_work_list')), const Offset(0, -500));
        await tester.pump(const Duration(milliseconds: 400));
      }
      expect(tester.takeException(), isNull, reason: e.name);
    }
  });

  testWidgets('the CEO opens the list, a profile, and sets a target', (tester) async {
    tester.view.physicalSize = const Size(420, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final eco = await as(ceoEmail);
    await tester.pumpWidget(app(eco, const CeoHubScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('team_work_button')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('work_card_65')));
    await tester.tap(find.byKey(const Key('work_card_65')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('work_section_sales')), findsOneWidget);
    await tester.tap(find.byKey(const Key('work_set_targets')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('person_target_sales_value')), '5,00,000');
    await tester.tap(find.byKey(const Key('person_target_save')));
    await tester.pumpAndSettle();
    expect(eco.konar.settings.personTarget('65', 'sales_value'), 500000);
    expect(find.textContaining('/ ₹5,00,000'), findsOneWidget);
  });

  testWidgets('saving the team targets keeps the personal ones', (tester) async {
    tester.view.physicalSize = const Size(420, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final eco = await as(otmEmail);
    eco.konar.setPersonTargets('65', {'leads': 40});
    await tester.pumpWidget(app(eco, const KonarSettingsScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('konar_settings_save')));
    await tester.pump();
    expect(eco.konar.settings.personTarget('65', 'leads'), 40);
  });

  testWidgets('a team lead finds it on My Team; a non-sales profile has no orders', (tester) async {
    tester.view.physicalSize = const Size(420, 5000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final eco = await as(otmEmail);
    await tester.pumpWidget(app(eco, const TeamHubScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('team_work_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('work_card_EXT-AC')));
    await tester.pumpAndSettle();
    expect(find.text('GTM Engineer'), findsWidgets);
    expect(find.byKey(const Key('work_section_campaigns')), findsOneWidget);
    expect(find.byKey(const Key('work_section_sales')), findsNothing);
  });
}
