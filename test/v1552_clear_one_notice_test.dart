// v1.5.52: every notification has its own clear button. It clears that one
// only, for that person only, and it stays cleared when the app opens again
// (today's birthday cards too, which the app itself adds to the list).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/core/widgets/company_notification_sheet.dart';
import 'package:mn_family_app/models/company_notification_models.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';

Future<EcosystemProvider> as(String email) async {
  final eco = EcosystemProvider();
  await eco.loginWithFirebase(email: email, password: 'x');
  return eco;
}

void post(EcosystemProvider eco, String title) =>
    eco.postBroadcastNotification(title: title, content: 'Details', senderName: 'Test', senderRole: 'Test');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('the button clears only its own notification', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0; // a 360-wide phone
    addTearDown(tester.view.reset);
    final eco = await as('nishaos2@mnj.com');
    post(eco, 'Stock count on Friday');
    post(eco, 'Shop opens at ten');
    String id(String title) => eco.companyNotifications.firstWhere((n) => n.title == title).id;
    final friday = id('Stock count on Friday');
    await tester.pumpWidget(
        ChangeNotifierProvider.value(value: eco, child: const MaterialApp(home: Scaffold(body: CompanyNotificationSheet()))));
    await tester.pumpAndSettle();
    expect(find.text('Stock count on Friday'), findsOneWidget);
    await tester.tap(find.byKey(Key('notice_clear_$friday')));
    await tester.pumpAndSettle();
    expect(find.text('Stock count on Friday'), findsNothing);
    expect(find.text('Shop opens at ten'), findsOneWidget);
    expect(find.byType(Dialog), findsNothing, reason: 'clearing does not open it');
    expect(tester.takeException(), isNull);

    // Everyone else still has it.
    await eco.loginWithFirebase(email: 'kaaviyaos1@mnj.com', password: 'x');
    expect(eco.activeCompanyNotifications.map((n) => n.title), contains('Stock count on Friday'));
  });

  test("today's birthday card can be cleared and stays cleared", () async {
    final now = DateTime.now();
    final dob = '${now.day.toString().padLeft(2, '0')}-${now.month.toString().padLeft(2, '0')}-1995';
    Future<EcosystemProvider> open() async {
      final eco = await as('nishaos2@mnj.com');
      final e = eco.allEmployees.firstWhere((e) => e.id == '65');
      eco.debugAddEmployee(e.copyWith(dob: dob));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      return eco;
    }

    Iterable<String> cards(EcosystemProvider eco) => eco.activeCompanyNotifications
        .where((n) => n.type == CompanyNotificationType.birthday && n.id.contains('-65-'))
        .map((n) => n.id);
    final eco = await open();
    expect(cards(eco), hasLength(1));
    eco.dismissNotification(cards(eco).first);
    expect(cards(eco), isEmpty);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(cards(await open()), isEmpty, reason: 'opened again');
  });
}
