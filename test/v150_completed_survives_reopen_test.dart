import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/models/task_model.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';

/// Close the app and open it again on the same phone: a new app instance,
/// signed in as the same person, then the server sends the saved to-dos
/// exactly as it holds them.
Future<EcosystemProvider> reopen(List<Map<String, dynamic>> savedOnServer) async {
  final eco = EcosystemProvider();
  await eco.loginWithFirebase(email: 'praveenkumarotm@mnj.com', password: 'x');
  await Future<void>.delayed(const Duration(milliseconds: 100)); // saved ticks load
  eco.debugReceivePersonalTodos([for (final m in savedOnServer) TaskItem.fromMap(m)]);
  return eco;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final viaBox in [true, false]) {
    final how = viaBox ? 'the complete box' : 'a quick tick';

    test('a one-off to-do completed with $how stays completed after reopening', () async {
      final eco = EcosystemProvider();
      await eco.loginWithFirebase(email: 'praveenkumarotm@mnj.com', password: 'x');
      eco.addEmployeePersonalTodo(empId: eco.activeEmpId, title: 'Product Reel', dueTime: '11:00 AM',
          forDay: TaskItem.planningDay());
      final t = eco.tasks.firstWhere((x) => x.title == 'Product Reel');
      viaBox ? eco.completeTask(t.id, proofText: 'Done') : eco.toggleTaskCompletion(t.id);
      // What the server holds = what the app saved for this to-do.
      final saved = eco.tasks.firstWhere((x) => x.id == t.id).toMap();
      expect(saved['status'], 'completed');

      final again = await reopen([saved]);
      expect(again.tasks.firstWhere((x) => x.id == t.id).isCompleted, isTrue);
    });

    test('an every-day to-do completed with $how stays completed after reopening', () async {
      final eco = EcosystemProvider();
      await eco.loginWithFirebase(email: 'praveenkumarotm@mnj.com', password: 'x');
      eco.addEmployeePersonalTodo(empId: eco.activeEmpId, title: 'Instagram story', dueTime: '10:00 AM', daily: true);
      final t = eco.tasks.firstWhere((x) => x.title == 'Instagram story');
      // The server keeps the every-day to-do as created ("pending"); today's
      // tick is kept separately.
      final savedOnServer = t.toMap();
      viaBox ? eco.completeTask(t.id, proofText: 'Posted') : eco.toggleTaskCompletion(t.id);
      expect(eco.tasks.firstWhere((x) => x.id == t.id).isCompleted, isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 50)); // tick written

      final again = await reopen([savedOnServer]);
      final back = again.tasks.firstWhere((x) => x.id == t.id);
      expect(back.isCompleted, isTrue, reason: 'today\'s tick is applied again on reopening');
      expect(back.lastCompletedDate, TaskItem.dayKey(DateTime.now()));
    });
  }

  test('un-ticking is remembered too', () async {
    final eco = EcosystemProvider();
    await eco.loginWithFirebase(email: 'praveenkumarotm@mnj.com', password: 'x');
    eco.addEmployeePersonalTodo(empId: eco.activeEmpId, title: 'Carousel', dueTime: '05:00 PM', daily: true);
    final t = eco.tasks.firstWhere((x) => x.title == 'Carousel');
    final savedOnServer = t.toMap();
    eco.completeTask(t.id, proofText: 'Posted');
    eco.revertTask(t.id);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final again = await reopen([savedOnServer]);
    expect(again.tasks.firstWhere((x) => x.id == t.id).isCompleted, isFalse);
  });
}
