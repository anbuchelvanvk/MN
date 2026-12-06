import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/core/services/session_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the saved session is read from the phone alone, so the app opens at once', () async {
    SharedPreferences.setMockInitialValues({});
    expect(await SessionStore.peek(), isNull, reason: 'nobody signed in: login page');

    SharedPreferences.setMockInitialValues({'saved_emp_id': '65', 'saved_role': 'employee', 'saved_email': 'KaaviyaOS1@mnj.com'});
    final s = await SessionStore.peek();
    expect(s!.empId, '65');
    expect(s.role, 'employee');
    expect(s.email, 'kaaviyaos1@mnj.com');
  });
}
