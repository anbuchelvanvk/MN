// v1.5.50: the 9 PM reports. The CEO (and HR) get everyone's; a team lead
// their team's; anyone else their own team's (lead and teammates, not
// another team or outside support). Search by person; the CEO and team
// leads pick several and delete them.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/core/theme/app_theme.dart';
import 'package:mn_family_app/models/chat_message_model.dart';
import 'package:mn_family_app/models/employee_model.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/views/chat/daily_reports_screen.dart';

const ceo = 'ceoofmn@mnjpark.com';
const otm = 'praveenkumarotm@mnj.com'; // team lead of the online team
const os1 = 'kaaviyaos1@mnj.com'; // Kaaviya (65), Sales, on the OTM's team
const ac = 'midhunkumarac@mnj.com'; // outside support

String today() {
  final n = DateTime.now();
  return '${n.year}-${n.month.toString().padLeft(2, '0')}-${n.day.toString().padLeft(2, '0')}';
}

ChatMessage report(String empId, String name, {String? day}) => ChatMessage(
      id: 'DR-${day ?? today()}-$empId',
      senderId: 'MN_DAILY_REPORT',
      senderName: 'Daily Report',
      senderRole: 'Automatic 9 PM report',
      receiverId: ChatMessage.dailyReportsId,
      text: '*$name* - To-do report\n\nOverall: 1 of 2 done',
      timestamp: DateTime.now(),
      reportFor: empId,
      reportDate: day ?? today(),
    );

/// Someone on another team (the offline showroom).
final outsider =
    Employee.simple(id: 'SR-9', name: 'Ravi Showroom', role: 'Salesman').copyWith(dept: 'Offline Department');

Future<EcosystemProvider> as(String email) async {
  final eco = EcosystemProvider();
  await eco.loginWithFirebase(email: email, password: 'x');
  eco.debugAddEmployee(outsider);
  return eco;
}

List<ChatMessage> all() => [
      report('MN-TL1002', 'Praveenkumar M'),
      report('65', 'Kaaviya'),
      report('67', 'Nisha'),
      report('73', 'Bernet Asha'),
      report('EXT-AC', 'Midhun Kumar'),
      report('SR-9', 'Ravi Showroom'),
    ];

Set<String> who(EcosystemProvider eco) => {for (final m in eco.dailyReports) m.reportFor!};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('the CEO gets everyone', () async {
    final eco = await as(ceo);
    eco.debugReceiveChats(all());
    expect(who(eco), {'MN-TL1002', '65', '67', '73', 'EXT-AC', 'SR-9'});
  });

  test('a team lead gets their team only (with the outside support they lead)', () async {
    final eco = await as(otm);
    eco.debugReceiveChats(all());
    expect(who(eco), containsAll(['MN-TL1002', '65', '67', '73', 'EXT-AC']));
    expect(who(eco), isNot(contains('SR-9')), reason: 'not another team');
  });

  test('a team member gets their own team only: no other team, no outside support', () async {
    final eco = await as(os1);
    eco.debugReceiveChats(all());
    expect(who(eco), containsAll(['65', 'MN-TL1002', '67', '73']), reason: 'self, the lead, teammates');
    expect(who(eco), isNot(contains('EXT-AC')), reason: 'outside support');
    expect(who(eco), isNot(contains('SR-9')), reason: 'another team');
    expect(eco.canDeleteReports, isFalse);
    expect(eco.deleteDailyReports(['DR-${today()}-65']), 0);
    // The group's unread count follows what they get.
    expect(eco.getConversation(ChatMessage.dailyReportsId).map((m) => m.reportFor), isNot(contains('SR-9')));
  });

  test('outside support gets only their own', () async {
    final eco = await as(ac);
    eco.debugReceiveChats(all());
    expect(who(eco), isNot(contains('SR-9')));
    expect(who(eco), contains('EXT-AC'));
  });

  test("a team lead's delete removes from their own list; the CEO's for everyone", () async {
    final lead = await as(otm);
    lead.debugReceiveChats(all());
    expect(lead.deletesReportsForEveryone, isFalse);
    expect(lead.deleteDailyReports(['DR-${today()}-65', 'DR-${today()}-67', 'DR-${today()}-SR-9']), 2,
        reason: 'only reports they get');
    expect(who(lead), isNot(contains('65')));
    // Kept after the stream sends them again.
    lead.debugReceiveChats(all());
    expect(who(lead), isNot(contains('67')));

    final boss = await as(ceo);
    boss.debugReceiveChats(all());
    expect(boss.deletesReportsForEveryone, isTrue);
    expect(boss.deleteDailyReports(['DR-${today()}-SR-9']), 1);
    expect(who(boss), isNot(contains('SR-9')));
    expect(who(boss), contains('65'), reason: "the lead's delete did not touch the CEO");
  });

  testWidgets("the header is white on the green bar, with the app's own theme", (tester) async {
    final eco = (await tester.runAsync(() => as(ceo)))!;
    eco.debugReceiveChats(all());
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: eco,
      child: MaterialApp(
        theme: AppThemes.whiteMagentaTheme,
        home: Builder(
          builder: (c) => TextButton(
            onPressed: () => Navigator.push(c, MaterialPageRoute<void>(builder: (_) => const DailyReportsScreen())),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    Color? colorOf(Finder icon) => tester
        .widget<RichText>(find.descendant(of: icon, matching: find.byType(RichText)).first)
        .text
        .style
        ?.color;
    Color? textColor(String t) => tester.renderObject<RenderParagraph>(find.text(t)).text.style?.color;
    expect(textColor('Daily Reports'), Colors.white);
    expect(colorOf(find.descendant(of: find.byType(BackButton), matching: find.byType(Icon))), Colors.white);
    expect(colorOf(find.byIcon(Icons.checklist_rounded)), Colors.white);
    await tester.tap(find.byKey(const Key('reports_select')));
    await tester.pumpAndSettle();
    expect(textColor('1 selected'), Colors.white);
    expect(colorOf(find.byIcon(Icons.close_rounded)), Colors.white);
    expect(colorOf(find.byIcon(Icons.delete_outline_rounded)), Colors.white);
  });

  testWidgets('search one person, long-press to pick several, delete', (tester) async {
    tester.view.physicalSize = const Size(1200, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final eco = (await tester.runAsync(() => as(ceo)))!;
    eco.debugReceiveChats([...all(), report('65', 'Kaaviya', day: '2026-12-01')]);
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: eco,
      child: const MaterialApp(home: DailyReportsScreen()),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Ravi Showroom'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('reports_search')), 'kaav');
    await tester.pumpAndSettle();
    expect(find.text('Kaaviya'), findsNWidgets(2), reason: 'both days');
    expect(find.text('Ravi Showroom'), findsNothing);

    await tester.tap(find.byKey(const Key('reports_day_today')));
    await tester.pumpAndSettle();
    expect(find.text('Kaaviya'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('reports_search')), '');
    await tester.tap(find.byKey(const Key('reports_day_all')));
    await tester.pumpAndSettle();
    await tester.longPress(find.byKey(Key('report_DR-${today()}-SR-9')));
    await tester.pump();
    await tester.tap(find.byKey(Key('report_DR-${today()}-73')));
    await tester.pump();
    expect(find.text('2 selected'), findsOneWidget);
    await tester.tap(find.byKey(const Key('reports_delete')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('reports_confirm_delete')));
    await tester.pumpAndSettle();
    expect(who(eco), isNot(contains('SR-9')));
    expect(who(eco), isNot(contains('73')));
    expect(find.text('Ravi Showroom'), findsNothing);
  });
}
