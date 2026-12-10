import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/models/employee_model.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/views/employee/employee_profile_screen.dart';

Employee mohan() => Employee.fromMap({
      'id': '7', 'empNo': '7', 'name': 'Mohankumar', 'role': 'Accounts Head', 'roleType': 'team_lead',
      'roleCode': 'GEN', 'dept': 'Accounts Department', 'email': 'accountant@mnj.com', 'status': 'active',
    }, '7');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('ID 7 is the Accounts Head, never HR; a lead shows their own title', () {
    final e = mohan();
    expect(e.isHr, isFalse);
    expect(e.straightCutDesignation, 'Accounts Head');
    expect(e.straightCutRole, 'Accounts Head');
    expect(e.roleAcronym, isNot('GEN'));
    expect(e.roleAcronym, isNot('HR'));
    final generic = Employee.fromMap({'id': '90', 'name': 'X', 'role': 'team_lead', 'roleType': 'team_lead'}, '90');
    expect(generic.straightCutDesignation, 'Team Lead');
  });

  testWidgets("Mohankumar's profile says Accounts Head", (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    late EcosystemProvider eco;
    await tester.runAsync(() async {
      eco = EcosystemProvider();
      await eco.loginWithFirebase(email: 'gokulakrishnanosh@mnj.com', password: 'x');
    });
    eco.employees.add(mohan());
    eco.setActiveEmpId('7', fallbackRole: 'dept_head');
    await tester.pumpWidget(ChangeNotifierProvider.value(value: eco, child: const MaterialApp(home: EmployeeProfileScreen())));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Accounts Head'), findsWidgets);
    expect(find.text('HR Manager'), findsNothing);
  });
}
