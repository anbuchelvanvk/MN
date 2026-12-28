import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mn_family_app/views/auth/forgot_password_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('the reset page says HR or the CEO can verify, and fits a small phone', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: ForgotPasswordScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Verified by HR or the CEO'), findsOneWidget);
    expect(find.textContaining('code to give to HR or the CEO'), findsOneWidget);
    expect(find.text('HR or CEO'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
