import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/core/widgets/add_department_sheet.dart';
import 'package:mn_family_app/models/employee_model.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';

Future<EcosystemProvider> as(String email) async {
  final eco = EcosystemProvider();
  await eco.loginWithFirebase(email: email, password: 'x');
  return eco;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('Departments', () {
    for (final email in ['ceoofmn@mnjpark.com', 'hr@mnj.com']) {
      test('$email can add a department with its details and hire into it', () async {
        final eco = await as(email);
        expect(eco.canAddDepartments, isTrue);
        final lead = eco.allEmployees.firstWhere((e) => e.id == '6');
        expect(await eco.addDepartment(name: '  Showroom   Sales ', description: 'Sells in the showroom', headEmpId: lead.id), isNull);
        expect(eco.availableDepartments, contains('Showroom Sales'));
        final info = eco.departmentInfo('Showroom Sales')!;
        expect(info.description, 'Sells in the showroom');
        expect(info.headName, lead.name);
        expect(eco.departmentsInMyScope, contains('Showroom Sales'), reason: 'can hire into it straight away');
        expect(await eco.addDepartment(name: 'showroom sales'), contains('already exists'));
        expect(await eco.addDepartment(name: ' '), contains('name'));
      });
    }

    test('other staff cannot add departments', () async {
      final eco = await as('kaaviyaos1@mnj.com');
      expect(eco.canAddDepartments, isFalse);
      expect(await eco.addDepartment(name: 'Workshop'), contains('Only the CEO or HR'));
      expect(eco.availableDepartments, isNot(contains('Workshop')));
    });

    testWidgets('the Add department button opens the form and adds it', (tester) async {
      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      late EcosystemProvider eco;
      await tester.runAsync(() async => eco = await as('hr@mnj.com'));
      String? added;
      await tester.pumpWidget(ChangeNotifierProvider.value(
        value: eco,
        child: MaterialApp(home: Scaffold(body: Center(child: AddDepartmentButton(onAdded: (n) => added = n)))),
      ));
      await tester.tap(find.byKey(const Key('add_department_button')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.enterText(find.byKey(const Key('dept_name')), 'Workshop');
      await tester.enterText(find.byKey(const Key('dept_about')), 'Makes and repairs jewellery');
      await tester.tap(find.byKey(const Key('dept_save')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(added, 'Workshop');
      expect(eco.availableDepartments, contains('Workshop'));
    });
  });

  group('HR name', () {
    test('Bharathi Raja V is the HR, with initials BR (never MG / Mohankumar G)', () async {
      final eco = await as('hr@mnj.com');
      expect(eco.currentEmployee.name, 'Bharathi Raja V');
      expect(eco.currentEmployee.initials, 'BR');
      final old = Employee.fromMap({'roleType': 'hr', 'name': '', 'initials': 'MG'});
      expect(old.name, 'Bharathi Raja V');
      expect(old.initials, 'BR');
      expect(Employee.fromMap({'roleType': 'hr', 'name': 'Bharathi Raja V', 'initials': 'MG'}).initials, 'BR');
      expect(Employee.initialsOf('Praveen Murali'), 'PM');
    });
  });
}
