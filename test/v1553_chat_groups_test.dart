import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mn_family_app/core/services/notice_links.dart';
import 'package:mn_family_app/models/chat_group_model.dart';
import 'package:mn_family_app/models/chat_message_model.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/views/chat/chat_hub_screen.dart';
import 'package:mn_family_app/views/chat/daily_reports_screen.dart';
import 'package:mn_family_app/views/chat/people_picker.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const ceo = 'ceoofmn@mnjpark.com';
const otm = 'praveenkumarotm@mnj.com';
const sam = 'samroycc@mnj.com';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<EcosystemProvider> app(String email) async {
    final eco = EcosystemProvider();
    await eco.loginWithFirebase(email: email, password: 'x');
    expect(eco.activeEmpId, isNotEmpty);
    return eco;
  }

  /// Signs in as someone else; what is written in the groups stays (as it
  /// does on the server).
  Future<String> become(EcosystemProvider eco, String email) async {
    final said = eco.chatMessages.where((m) => m.isInMadeGroup).toList();
    await eco.loginWithFirebase(email: email, password: 'x');
    final now = eco.chatMessages.map((m) => m.id).toSet();
    eco.chatMessages.addAll(said.where((m) => !now.contains(m.id)));
    return eco.activeEmpId;
  }

  Widget page(EcosystemProvider eco, Widget child, {double scale = 1}) => ChangeNotifierProvider.value(
        value: eco,
        child: MaterialApp(
          home: MediaQuery.withClampedTextScaling(minScaleFactor: scale, maxScaleFactor: scale, child: child),
        ),
      );

  group('groups the CEO makes', () {
    test('invited people are in only after accepting themselves', () async {
      final eco = await app(ceo);
      final otmId = await become(eco, otm);
      await become(eco, ceo);
      final made = eco.createChatGroup('  Diwali  plan ', [otmId, 'EXT-CC', 'nobody', eco.activeEmpId]);
      final g = made.group!;
      expect(g.name, 'Diwali plan');
      expect(g.members, [eco.activeEmpId]);
      expect(g.invited.toSet(), {otmId, 'EXT-CC'}, reason: 'only real people, not the CEO');
      final notice = eco.companyNotifications.first;
      expect(notice.targetEmpIds.toSet(), {otmId, 'EXT-CC'});
      expect(NoticeLinks.of(notice, eco)!.target, 'chats');
      await eco.sendChatMessage(receiverId: g.id, text: 'Welcome');
      expect(eco.getLastMessageWith(g.id)!.id, startsWith('${g.id}~MSG-'));

      await become(eco, otm);
      expect(eco.chatInvites.single.id, g.id);
      expect(eco.myChatGroups, isEmpty);
      expect(eco.getConversation(g.id), isEmpty, reason: 'nothing to read before accepting');
      await eco.sendChatMessage(receiverId: g.id, text: 'Hi');
      expect(eco.chatMessages.where((m) => m.receiverId == g.id), hasLength(1), reason: 'nor to write');
      eco.answerChatInvite(g.id, accept: true);
      expect(eco.chatInvites, isEmpty);
      expect(eco.myChatGroups.single.members, contains(otmId));
      expect(eco.getConversation(g.id).single.text, 'Welcome');
      expect(eco.getUnreadChatCountFor(g.id), 0, reason: 'what was said before joining is not unread');
      await eco.sendChatMessage(receiverId: g.id, text: 'Thank you');

      await become(eco, sam);
      eco.answerChatInvite(g.id, accept: false);
      expect(eco.myChatGroups, isEmpty);
      expect(eco.chatInvites, isEmpty);
      eco.answerChatInvite(g.id, accept: true);
      expect(eco.myChatGroups, isEmpty, reason: 'no coming back without a new invitation');

      await become(eco, ceo);
      expect(eco.getUnreadChatCountFor(g.id), 1);
      expect(eco.chatGroup(g.id)!.declined, ['EXT-CC']);
      expect(eco.inviteToChatGroup(g.id, ['EXT-CC', otmId]), 1, reason: 'asked again; members are not');
    });

    test('only the CEO makes, renames, removes and deletes', () async {
      final eco = await app(otm);
      final otmId = eco.activeEmpId;
      expect(eco.createChatGroup('X', ['EXT-CC']).error, contains('CEO'));
      await become(eco, ceo);
      expect(eco.createChatGroup('', ['EXT-CC']).error, isNotNull);
      expect(eco.createChatGroup('X', const []).error, isNotNull);
      final g = eco.createChatGroup('X', [otmId, 'EXT-CC']).group!;
      await become(eco, otm);
      eco.answerChatInvite(g.id, accept: true);
      expect(eco.renameChatGroup(g.id, 'Mine'), isNotNull);
      expect(eco.inviteToChatGroup(g.id, ['33']), 0);
      eco.removeFromChatGroup(g.id, 'EXT-CC');
      eco.deleteChatGroup(g.id);
      expect(eco.chatGroup(g.id)!.invited, ['EXT-CC']);
      eco.leaveChatGroup(g.id);
      expect(eco.myChatGroups, isEmpty);
      await become(eco, ceo);
      eco.leaveChatGroup(g.id);
      expect(eco.myChatGroups, hasLength(1), reason: 'the CEO deletes the group instead of leaving');
      expect(eco.renameChatGroup(g.id, 'Y'), isNull);
      eco.deleteChatGroup(g.id);
      expect(eco.myChatGroups, isEmpty);
    });

    test('saved and read back', () {
      final g = ChatGroup(
          id: 'GRP-1',
          name: 'A',
          createdBy: 'C',
          createdAt: DateTime(2026, 12, 28),
          members: const ['C'],
          invited: const ['1'],
          joinedAt: {'C': DateTime(2026, 12, 28)});
      final b = ChatGroup.fromMap(g.toMap());
      expect(b.toMap(), g.toMap());
      expect(ChatMessage.isGroupId('GRP-1'), isTrue);
    });

    for (final (w, scale) in [(400.0, 1.0), (320.0, 1.3)]) {
      testWidgets('making one by department, accepting and leaving at $w px', (tester) async {
        await tester.binding.setSurfaceSize(Size(w, 4200));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final eco = (await tester.runAsync(() => app(ceo)))!;
        await tester.pumpWidget(page(eco, const ChatHubScreen(), scale: scale));
        await tester.pump();
        await tester.tap(find.byKey(const Key('new_chat_group')));
        await tester.pumpAndSettle();
        expect(tester.widget<FilledButton>(find.byKey(const Key('group_create'))).onPressed, isNull);
        await tester.enterText(find.byKey(const Key('group_name')), 'Online plan');
        // A whole department, without one of its people.
        await tester.tap(find.byKey(const Key('pick_dept_Online Department')));
        await tester.pump();
        final online = eco.invitablePeople.where((e) => pickerDeptOf(e) == 'Online Department').toList();
        expect(online.length, greaterThan(1));
        await tester.tap(find.byKey(Key('pick_${online.last.id}')));
        await tester.pump();
        expect(tester.takeException(), isNull);
        await tester.tap(find.byKey(const Key('group_create')));
        await tester.pumpAndSettle();
        final g = eco.myChatGroups.single;
        expect(g.invited.toSet(), {for (final e in online.take(online.length - 1)) e.id});
        expect(find.text('Online plan'), findsWidgets);
        expect(find.byType(TextField), findsOneWidget, reason: 'the CEO can write');
        await tester.tap(find.text('Tap to see who is in this group'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Invited, not answered yet'), findsOneWidget);
        expect(find.byKey(const Key('group_delete')), findsOneWidget);
        expect(tester.takeException(), isNull);

        // One of them accepts from the chat list, then leaves.
        expect(g.invited, contains(online.first.id));
        await tester.pumpWidget(const SizedBox());
        final me = online.first;
        await tester.runAsync(() => become(eco, me.email));
        expect(eco.activeEmpId, me.id);
        await tester.pumpWidget(page(eco, const ChatHubScreen(), scale: scale));
        await tester.pump();
        expect(find.byKey(const Key('new_chat_group')), findsNothing);
        expect(find.byKey(Key('chat_group_${g.id}')), findsNothing);
        await tester.tap(find.byKey(Key('group_accept_${g.id}')));
        await tester.pump();
        expect(find.byKey(Key('group_invite_${g.id}')), findsNothing);
        await tester.tap(find.byKey(Key('chat_group_${g.id}')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Tap to see who is in this group'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('group_invite_more')), findsNothing);
        await tester.tap(find.byKey(const Key('group_leave')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('group_confirm')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('not_in_group')), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('who is in Daily Reports', () {
    test('the three are out until added back', () async {
      final eco = await app(ceo);
      for (final id in ['EXT-CC', 'EXT-DVP', 'EXT-OSS']) {
        expect(eco.isInDailyReports(id), isFalse);
      }
      expect(eco.isInDailyReports('33'), isTrue);
      await become(eco, sam);
      expect(eco.iAmInDailyReports, isFalse);
      expect(eco.setDailyReportPeople({'EXT-CC'}), isNotNull, reason: 'not their choice');
      await become(eco, ceo);
      final all = eco.reportPeople.map((e) => e.id).toSet();
      expect(eco.setDailyReportPeople(all.difference({'33'})), isNull);
      expect(eco.isInDailyReports('EXT-CC'), isTrue);
      expect(eco.isInDailyReports('33'), isFalse);
      expect(eco.iAmInDailyReports, isTrue);
    });

    testWidgets('the CEO changes it from the reports page; people taken out do not see the group', (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 4200));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final eco = (await tester.runAsync(() => app(ceo)))!;
      await tester.pumpWidget(page(eco, const DailyReportsScreen()));
      await tester.pump();
      await tester.tap(find.byKey(const Key('reports_people')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('pick_EXT-DVP')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('report_people_save')));
      await tester.pumpAndSettle();
      expect(eco.isInDailyReports('EXT-DVP'), isTrue);
      expect(eco.isInDailyReports('EXT-CC'), isFalse);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() => become(eco, sam));
      await tester.pumpWidget(page(eco, const ChatHubScreen()));
      await tester.pump();
      expect(find.byKey(const Key('open_daily_report_group')), findsNothing);
      await tester.pumpWidget(page(eco, const DailyReportsScreen()));
      await tester.pump();
      expect(find.text('You are not in the Daily Reports group.'), findsOneWidget);
      expect(find.byKey(const Key('reports_people')), findsNothing);
    });
  });
}
