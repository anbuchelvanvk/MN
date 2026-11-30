import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/models/task_model.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('the day ends at 9 PM (when the report goes out)', () {
    test('before 9 PM new to-dos are for today', () {
      expect(TaskItem.planningDay(DateTime(2026, 12, 1, 20, 59)), DateTime(2026, 12, 1));
      expect(TaskItem.planningDay(DateTime(2026, 12, 1, 0, 5)), DateTime(2026, 12, 1));
    });

    test('from 9 PM they are for tomorrow (also across month and year ends)', () {
      expect(TaskItem.planningDay(DateTime(2026, 12, 1, 21, 0)), DateTime(2026, 12, 2));
      expect(TaskItem.planningDay(DateTime(2026, 11, 30, 23, 46)), DateTime(2026, 12, 1));
      expect(TaskItem.planningDay(DateTime(2026, 12, 31, 22, 0)), DateTime(2027, 1, 1));
    });

    test('an earlier day is moved forward; a later day is kept', () {
      final night = DateTime(2026, 12, 1, 21, 30);
      expect(TaskItem.clampToPlanningDay(DateTime(2026, 12, 1), night), DateTime(2026, 12, 2));
      expect(TaskItem.clampToPlanningDay(null, night), DateTime(2026, 12, 2));
      expect(TaskItem.clampToPlanningDay(DateTime(2026, 12, 5), night), DateTime(2026, 12, 5));
      final morning = DateTime(2026, 12, 1, 9);
      expect(TaskItem.clampToPlanningDay(DateTime(2026, 12, 1), morning), DateTime(2026, 12, 1));
    });

    test('added or assigned now: dated with the planning day, never an earlier one', () async {
      final eco = EcosystemProvider();
      await eco.loginWithFirebase(email: 'praveenkumarotm@mnj.com', password: 'x');
      final planned = TaskItem.dayKey(TaskItem.planningDay());
      eco.addEmployeePersonalTodo(
        empId: eco.activeEmpId,
        title: 'Self note',
        dueTime: '10:00 AM',
        forDay: DateTime.now().subtract(const Duration(days: 3)),
      );
      expect(eco.tasks.firstWhere((t) => t.title == 'Self note').forDate, planned);
      final member = eco.myTeamMembers.firstWhere((e) => e.id != eco.activeEmpId);
      eco.assignTask(
        empId: member.id,
        title: 'Team note',
        category: 'Ops',
        priority: 'High',
        due: '10:00 AM',
        assignedByRole: 'Team Lead',
        assignedByName: 'Praveenkumar M',
      );
      expect(eco.tasks.firstWhere((t) => t.title == 'Team note').forDate, planned);
    });
  });
}
