import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/core/services/notice_links.dart';
import 'package:mn_family_app/core/widgets/company_notification_sheet.dart';
import 'package:mn_family_app/core/widgets/employee_avatar.dart';
import 'package:mn_family_app/core/widgets/person_avatar.dart';
import 'package:mn_family_app/models/company_notification_models.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/views/chat/chat_conversation_screen.dart';

Future<EcosystemProvider> as(String email) async {
  final eco = EcosystemProvider();
  await eco.loginWithFirebase(email: email, password: 'x');
  return eco;
}

String ymd(DateTime d) => '${d.year}_${d.month}_${d.day}';
String iso(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

CompanyNotification celeb(String empId, DateTime day, {String type = 'birthday', bool mine = false}) => CompanyNotification(
      id: 'NOTIF-${mine ? 'MY' : ''}CELEB-$type-$empId-${ymd(day)}',
      title: type == 'birthday' ? '🎂 Birthday Celebration Today!' : '💐 Wedding Anniversary Celebration Today!',
      content: "🎉 Today is Kaaviya's Birthday, wish her the best! 🎂",
      type: type == 'birthday' ? CompanyNotificationType.birthday : CompanyNotificationType.anniversary,
      timestamp: day.add(const Duration(hours: 9)),
      senderName: 'M N Naveenraaj',
      senderRole: 'Managing Director & CEO',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final yesterday = DateTime(now.year, now.month, now.day - 1);
  final twoDaysAgo = DateTime(now.year, now.month, now.day - 2);

  group('Celebration notices stay a day for belated wishes', () {
    test('shown on the day and the day after, gone after that', () {
      expect(celebrationStillShown(today), isTrue);
      expect(celebrationStillShown(yesterday), isTrue);
      expect(celebrationStillShown(twoDaysAgo), isFalse);
      expect(celebrationDay('NOTIF-CELEB-birthday-65-${ymd(yesterday)}', now), yesterday,
          reason: 'the day comes from the id, not the save time');
      expect(celebrationIsBelated('NOTIF-CELEB-birthday-65-${ymd(today)}', now), isFalse);
      expect(celebrationIsBelated('NOTIF-CELEB-birthday-65-${ymd(yesterday)}', now), isTrue);
    });

    test('the day after, the button sends a belated wish', () async {
      final eco = await as('nishaos2@mnj.com');
      final onTheDay = NoticeLinks.of(celeb('65', today), eco)!;
      expect(onTheDay.target, 'wish:birthday:65');
      expect(onTheDay.label, 'Wish in group');

      final nextDay = NoticeLinks.of(celeb('65', yesterday), eco)!;
      expect(nextDay.target, 'wish:birthday:65:belated');
      expect(nextDay.label, 'Send belated wish');

      // Your own day stays "see wishes", even the day after.
      expect(NoticeLinks.of(celeb('65', yesterday, mine: true), eco)!.target, 'group');

      final page = NoticeLinks.pageFor(nextDay.target, eco) as ChatConversationScreen;
      expect(page.initialText, startsWith('🎂 Belated Happy Birthday'));
      final onTime = NoticeLinks.pageFor(onTheDay.target, eco) as ChatConversationScreen;
      expect(onTime.initialText, startsWith('🎂 Happy Birthday'));
      expect(NoticeLinks.wishText('anniversary', 'Ravi', belated: true), startsWith('💐 Belated Happy Wedding Anniversary Ravi!'));
    });

    test('the day after, the notice reads "yesterday"', () {
      final n = celeb('65', yesterday);
      expect(celebrationWording(n, n.title), '🎂 Birthday Celebration Yesterday!');
      expect(celebrationWording(n, n.content), contains("Yesterday was Kaaviya's Birthday, send her a belated wish!"));
      final t = celeb('65', today);
      expect(celebrationWording(t, t.title), t.title);
    });

    test("yesterday's notice is still in the list; older ones are not", () async {
      final eco = await as('nishaos2@mnj.com');
      eco.companyNotifications
        ..add(celeb('65', yesterday))
        ..add(celeb('66', twoDaysAgo));
      final ids = eco.activeCompanyNotifications.map((n) => n.id).toList();
      expect(ids, contains('NOTIF-CELEB-birthday-65-${ymd(yesterday)}'));
      expect(ids, isNot(contains('NOTIF-CELEB-birthday-66-${ymd(twoDaysAgo)}')));
    });
  });

  group('Crown on the photo', () {
    testWidgets('on their birthday or anniversary, their photos wear a crown everywhere', (tester) async {
      late EcosystemProvider eco;
      await tester.runAsync(() async => eco = await as('nishaos2@mnj.com'));
      final people = eco.allEmployees.where((e) => !eco.isCelebratingToday(e.id)).toList();
      final birthday = people[0];
      final married = people[1];
      final plain = people[2];
      birthday.dob = '1995-${iso(today).substring(5)}';
      married.relationshipStatus = 'Married';
      married.anniversaryDate = '2018-${iso(today).substring(5)}';
      eco.notifyListeners();
      expect(eco.isCelebratingToday(birthday.id), isTrue);
      expect(eco.isCelebratingToday(married.id, type: 'anniversary'), isTrue);
      expect(eco.isCelebratingToday(married.id, type: 'birthday'), isFalse);

      Widget host(Widget child) => ChangeNotifierProvider.value(
            value: eco,
            child: MaterialApp(home: Scaffold(body: Center(child: child))),
          );

      await tester.pumpWidget(host(Column(mainAxisSize: MainAxisSize.min, children: [
        const SizedBox(height: 40),
        EmployeeAvatar(crownFor: birthday.id, avatar: '', initials: 'AB', size: 50),
        const SizedBox(height: 40),
        PersonAvatar(empId: married.id, size: 40),
        const SizedBox(height: 40),
        PersonAvatar(empId: plain.id, size: 40),
        PersonAvatar(empId: birthday.id, size: 19), // too small for a crown
      ])));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const Key('birthday_crown')), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('a notice card with likes, comments and the CEO badge fits a narrow phone', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0; // 360 dp wide
    addTearDown(tester.view.reset);
    late EcosystemProvider eco;
    await tester.runAsync(() async => eco = await as('nishaos2@mnj.com'));
    eco.companyNotifications.insert(
      0,
      CompanyNotification(
        id: 'NOTIF-DEED-1',
        title: '🌱 Social deed approved',
        content: 'Planted 20 saplings near the showroom.',
        type: CompanyNotificationType.socialCause,
        timestamp: DateTime.now(),
        senderName: 'M N Naveenraaj',
        senderRole: 'Managing Director & CEO',
        actionTag: 'CAUSE-1',
        likedStaffIds: const ['MN-CEO01', '65', '66', '67', '68', '69', '70', '71', '72', '73', '74', '75'],
      ),
    );
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: eco,
      child: MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(onPressed: () => CompanyNotificationSheet.show(context), child: const Text('bell')),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('bell'));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byKey(const Key('notice_actions_NOTIF-DEED-1')), findsOneWidget);
    expect(find.text('CEO Reacted!'), findsOneWidget);
    expect(find.text('Tap to view deed'), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'no RenderFlex overflow');
  });
}
