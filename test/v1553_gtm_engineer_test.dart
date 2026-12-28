import 'package:flutter_test/flutter_test.dart';
import 'package:mn_family_app/core/role_names.dart';
import 'package:mn_family_app/models/employee_model.dart';
import 'package:mn_family_app/models/konar_tasks_catalog.dart';
import 'package:mn_family_app/models/workflow_model.dart';

void main() {
  test('the saved AC record shows as GTM Engineer and keeps its code', () {
    final e = Employee.fromMap({
      'name': 'Test Person',
      'email': 'someone@test.com',
      'role': 'Online Analytical Consultant',
      'roleType': 'external_support',
      'roleCode': 'AC',
    }, 'EXT-X');
    expect(e.role, 'GTM Engineer');
    expect(e.roleAcronym, 'GTM Engineer');
    expect(e.straightCutRole, 'GTM Engineer');
    expect(e.straightCutDesignation, 'GTM Engineer');
    expect(e.roleCode, 'AC');
  });

  test('someone added as GTM Engineer gets the same duties', () {
    expect(KonarTaskCatalog.resolveRoleCode('GTM Engineer', 'new@test.com', '99'), 'AC');
  });

  test('old saved wording is read with the new name, other text is left alone', () {
    expect(roleText('AC'), 'GTM Engineer');
    expect(roleText('Test (AC)'), 'Test (GTM Engineer)');
    expect(roleText('AC repair in the showroom'), 'AC repair in the showroom');
    expect(roleText('Accountant'), 'Accountant');
    final step = WorkflowStep.fromMap({'title': 'Post', 'items': ['AC: report submitted']});
    expect(step.items, ['GTM Engineer: report submitted']);
  });

  test('no workflow template shows AC any more', () {
    for (final t in WorkflowTemplate.all) {
      final words = [t.description, for (final s in t.steps) ...[s.title, ...s.items]];
      for (final w in words) {
        expect(RegExp(r'\bAC\b').hasMatch(w), isFalse, reason: w);
      }
    }
  });
}
