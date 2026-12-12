import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/models/employee_model.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/views/ceo/ceo_teams_screen.dart';

Employee person(String id, String name, String dept) => Employee.fromMap({
      'id': id, 'empNo': id, 'name': name, 'role': '$dept Staff', 'roleType': 'employee', 'roleCode': 'GEN',
      'dept': dept, 'status': 'active',
    }, id);

Future<EcosystemProvider> ceo() async {
  final eco = EcosystemProvider();
  await eco.loginWithFirebase(email: 'admin@mnj.com', password: 'x');
  expect(await eco.addDepartment(name: 'Packaging Head'), isNull);
  expect(await eco.addDepartment(name: 'Punchase Department'), isNull);
  expect(await eco.addDepartment(name: 'Order Department'), isNull);
  eco.employees.add(person('4', 'Balaji', 'Packaging Head'));
  return eco;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('only the CEO removes, and never Administration, Online or outside support', () async {
    final eco = await ceo();
    expect(eco.canRemoveDepartment('Packaging Head'), isTrue);
    expect(eco.canRemoveDepartment(Employee.administrationDept), isFalse);
    expect(eco.canRemoveDepartment('Online Department'), isFalse);
    expect(eco.canRemoveDepartment('External Support Staff [Online]'), isFalse);
    expect(eco.canRemoveDepartment('No Such Department'), isFalse);
    eco.employees.add(person('77', 'Staff', 'Order Department'));
    eco.setActiveEmpId('77', fallbackRole: 'employee');
    expect(eco.canRemoveDepartment('Packaging Head'), isFalse);
  });

  test('an empty department goes; one with people needs a move or "remove them too"', () async {
    final eco = await ceo();
    expect(await eco.deleteDepartmentWithWorkflow(deptName: 'Punchase Department', deleteEmployees: true), isNull);
    expect(eco.availableDepartments, isNot(contains('Punchase Department')));
    expect(eco.isDepartmentRemoved('Punchase Department'), isTrue);

    expect(await eco.deleteDepartmentWithWorkflow(deptName: 'Packaging Head', deleteEmployees: true),
        contains('still has 1 staff'));
    expect(await eco.deleteDepartmentWithWorkflow(deptName: 'Packaging Head', deleteEmployees: true, alsoRemoveStaff: true),
        isNull);
    expect(eco.employees.where((e) => e.name == 'Balaji'), isEmpty);
    expect(eco.availableDepartments, isNot(contains('Packaging Head')));

    // Added again later: it is back.
    expect(await eco.addDepartment(name: 'Packaging Head'), isNull);
    expect(eco.availableDepartments, contains('Packaging Head'));
    expect(eco.isDepartmentRemoved('Packaging Head'), isFalse);
  });

  test('moving the people keeps them', () async {
    final eco = await ceo();
    expect(
        await eco.deleteDepartmentWithWorkflow(
            deptName: 'Packaging Head', deleteEmployees: false, reallocateToDept: 'Order Department'),
        isNull);
    expect(eco.employees.firstWhere((e) => e.name == 'Balaji').dept, 'Order Department');
  });

  testWidgets('Departments: the CEO removes a department from its page', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    late EcosystemProvider eco;
    await tester.runAsync(() async => eco = await ceo());

    await tester.pumpWidget(ChangeNotifierProvider.value(
        value: eco,
        child: const MaterialApp(home: CeoTeamsScreen(embedded: true))));
    await tester.pumpAndSettle();
    final list = find.descendant(of: find.byKey(const Key('ceo_departments')), matching: find.byType(Scrollable)).first;
    final card = find.byKey(const Key('dept_card_Packaging Head'));
    await tester.scrollUntilVisible(card.hitTestable(), 200, scrollable: list, maxScrolls: 40);
    await tester.tap(card);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('dept_remove')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Balaji'), findsWidgets);
    await tester.tap(find.byKey(const Key('dept_remove_staff')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('dept_remove_go')));
    await tester.pumpAndSettle();

    expect(eco.availableDepartments, isNot(contains('Packaging Head')));
    expect(eco.employees.where((e) => e.name == 'Balaji'), isEmpty);
    expect(find.byKey(const Key('dept_card_Packaging Head')), findsNothing, reason: 'back on the list, without it');

    // Administration's page has no remove button.
    final admin = find.byKey(Key('dept_card_${Employee.administrationDept}'));
    await tester.scrollUntilVisible(admin.hitTestable(), -200, scrollable: list, maxScrolls: 40);
    await tester.tap(admin);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('dept_remove')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
