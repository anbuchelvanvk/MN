import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/core/widgets/cross_dept_blocker_section.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';

Future<EcosystemProvider> as(String email) async {
  final eco = EcosystemProvider();
  await eco.loginWithFirebase(email: email, password: 'x');
  return eco;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('a blocker is raised against the real departments only', () async {
    final eco = await as('ceoofmn@mnjpark.com');
    final all = CrossDeptBlockerSection.targetDepartments(eco, 'CEO (Executive Board)');
    expect(all, ['Administration Department', 'External Support Staff [Online]', 'Online Department']);
    for (final mock in ['Workshop', 'Assay & Hallmarking', 'Showroom Sales', 'Vault & Logistics', 'Billing & Accounts']) {
      expect(all, isNot(contains(mock)));
    }
    expect(CrossDeptBlockerSection.targetDepartments(eco, 'Online Department (Team Lead)'),
        isNot(contains('Online Department')), reason: 'not against your own department');
  });

  test('a department the CEO adds can be chosen at once', () async {
    final eco = await as('ceoofmn@mnjpark.com');
    expect(await eco.createNewDepartment('Workshop Department'), isTrue);
    expect(CrossDeptBlockerSection.targetDepartments(eco, 'Online Department'), contains('Workshop Department'));
  });
}
