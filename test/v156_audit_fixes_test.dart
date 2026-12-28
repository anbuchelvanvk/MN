import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/core/app_version.dart';
import 'package:mn_family_app/core/legal/legal_content.dart';
import 'package:mn_family_app/models/employee_model.dart';
import 'package:mn_family_app/models/task_model.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';

Future<EcosystemProvider> as(String email) async {
  final eco = EcosystemProvider();
  await eco.loginWithFirebase(email: email, password: 'x');
  return eco;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('a group to-do gives each person their own notice', () async {
    final eco = await as('praveenkumarotm@mnj.com');
    eco.assignTaskToGroup(
      empIds: ['65', '67', '33'],
      title: 'Stall setup',
      category: 'Group To-Do',
      priority: 'Standard',
      due: '06:00 PM',
      assignedByRole: 'team_lead',
      assignedByName: 'OTM',
    );
    final notices = eco.companyNotifications.where((n) => n.title.contains('Stall setup')).toList();
    expect(notices, hasLength(3));
    expect(notices.map((n) => n.id).toSet(), hasLength(3), reason: 'ids never repeat, so none overwrites another');
    expect(notices.expand((n) => n.targetEmpIds).toSet(), {'65', '67', '33'});
  });

  test('"to-dos left today" counts only today\'s open ones', () async {
    final eco = await as('kaaviyaos1@mnj.com');
    final before = eco.todayPendingTodosCount;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    eco.addEmployeePersonalTodo(empId: eco.activeEmpId, title: 'Today job', dueTime: '11:59 PM', forDay: today);
    eco.addEmployeePersonalTodo(
        empId: eco.activeEmpId, title: 'Tomorrow job', dueTime: '11:00 AM', forDay: today.add(const Duration(days: 1)));
    final planned = eco.tasks.firstWhere((t) => t.title == 'Today job').plannedDay;
    final isToday = planned != null && planned == today; // after 9 PM it moves to tomorrow
    expect(eco.todayPendingTodosCount, before + (isToday ? 1 : 0));
    if (isToday) {
      final t = eco.tasks.firstWhere((x) => x.title == 'Today job');
      eco.markTaskNotCompleted(t.id, reason: 'Waiting for stock', moveTo: today.add(const Duration(days: 2)));
      expect(eco.todayPendingTodosCount, before, reason: 'a postponed one is not "left today"');
    }
  });

  test('new online orders go to whoever holds OS1 / OS2', () async {
    final eco = await as('praveenkumarotm@mnj.com');
    expect(EcosystemProvider.workflowRoleOf(eco.orderHandlerFor('MN Jewel Park')!), 'OS1');
    expect(EcosystemProvider.workflowRoleOf(eco.orderHandlerFor('Vadivam')!), 'OS2');
  });

  test('role labels are not guessed from parts of words', () async {
    final eco = await as('kaaviyaos1@mnj.com');
    final base = eco.allEmployees.firstWhere((x) => x.id == '65');
    Employee e(String role, {String roleCode = '', String roleType = 'employee'}) => base.copyWith(
          id: 'X1',
          name: 'Test Person',
          role: role,
          roleCode: roleCode,
          roleType: roleType,
          dept: 'Sales',
          email: 'test@mnj.com',
        );
    expect(e('Accountant').roleAcronym, isNot('GTM Engineer'));
    expect(e('Packaging Head').roleAcronym, isNot('GTM Engineer'));
    expect(e('Accounts Clerk').roleAcronym, isNot('CC'));
    expect(e('Store Manager').straightCutRole, isNot('Team Lead'));
    expect(e('Shroff').straightCutRole, isNot('HR Manager'));
    expect(e('Online Analytical Consultant (AC)').roleAcronym, 'GTM Engineer');
    expect(e('Anything', roleCode: 'OSH').roleAcronym, 'OSH');
    expect(e('Team Lead', roleType: 'team_lead').straightCutRole, 'Team Lead');
  });

  test('legal pages have the real contact details, no placeholders', () {
    for (final doc in [privacyPolicy, termsAndConditions]) {
      for (final s in doc.sections) {
        for (final b in s.blocks) {
          if (b is LegalContact) {
            for (final l in b.lines) {
              expect(l.$2.contains('['), isFalse, reason: '${doc.title}: ${l.$1}');
            }
            expect(b.lines.map((l) => l.$2), contains('Naveenraaj MN'));
          }
        }
      }
    }
  });

  test('the version shown in the app matches pubspec.yaml', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final v = RegExp(r'^version:\s*([0-9.]+)', multiLine: true).firstMatch(pubspec)!.group(1);
    expect(appVersion, v);
  });

  test('eSSL sync does not claim success when no device answers', () async {
    final eco = await as('ceoofmn@mnjpark.com');
    final added = await eco.syncFromEsslDevice();
    expect(added, isNull);
    expect(eco.esslConfig.isConnected, isFalse);
  });

  test('a task carries its working department through a postpone copy', () async {
    final eco = await as('kaaviyaos1@mnj.com');
    eco.allEmployees.firstWhere((e) => e.id == '65').secondaryDepts = ['Online Department'];
    eco.setWorkingDept('Online Department');
    eco.addEmployeePersonalTodo(empId: '65', title: 'Online daily', dueTime: '10:00 AM', daily: true);
    final t = eco.tasks.firstWhere((x) => x.title == 'Online daily');
    final now = DateTime.now();
    eco.markTaskNotCompleted(t.id, reason: 'Phone broke', moveTo: DateTime(now.year, now.month, now.day + 1));
    final copy = eco.tasks.firstWhere((x) => x.copyOf == t.id);
    expect(copy.dept, 'Online Department');
    expect(TaskItem.fromMap(copy.toMap()).dept, 'Online Department');
  });
}
