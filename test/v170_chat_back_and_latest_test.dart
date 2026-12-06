import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/views/chat/chat_conversation_screen.dart';
import 'package:mn_family_app/views/chat/chat_hub_screen.dart';
import 'package:mn_family_app/views/chat/floating_chat_window.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(400, 860);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  Widget host(EcosystemProvider eco, FloatingChatStart start) => ChangeNotifierProvider.value(
        value: eco,
        child: MaterialApp(
          home: Builder(
            builder: (ctx) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => FloatingChatWindow.show(ctx, start: start),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );

  testWidgets('back from the group opened by "Type here" goes to All chats, not out of chat', (tester) async {
    phone(tester);
    late EcosystemProvider eco;
    await tester.runAsync(() async {
      eco = EcosystemProvider();
      await eco.loginWithFirebase(email: 'kaaviyaos1@mnj.com', password: 'x');
    });
    await tester.pumpWidget(host(eco, FloatingChatStart.allHands));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byType(ChatConversationScreen), findsOneWidget);

    // The arrow in the chat's bar.
    await tester.tap(find.byIcon(Icons.arrow_back_ios_new_rounded).first);
    await tester.pumpAndSettle();
    expect(find.byType(ChatConversationScreen), findsNothing);
    expect(find.byType(ChatHubScreen), findsOneWidget, reason: 'All chats');

    // Open it again and use the phone's back button: also All chats.
    await tester.pumpWidget(host(eco, FloatingChatStart.allHands));
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.text('open'))).popUntil((r) => r.isFirst);
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(ChatHubScreen), findsOneWidget);
    expect(find.byType(ChatConversationScreen), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a long group chat opens at the latest message', (tester) async {
    phone(tester);
    late EcosystemProvider eco;
    await tester.runAsync(() async {
      eco = EcosystemProvider();
      await eco.loginWithFirebase(email: 'kaaviyaos1@mnj.com', password: 'x');
      for (var i = 1; i <= 60; i++) {
        // Messages of very different lengths, so the list can't guess its height.
        final text = i.isEven ? 'Message $i' : 'Message $i ${'with a much longer body that wraps over lines ' * (i % 5 + 1)}';
        await eco.sendChatMessage(receiverId: 'ALL_HANDS', text: text);
      }
      await eco.sendChatMessage(receiverId: 'ALL_HANDS', text: 'LATEST MESSAGE');
    });
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: eco,
      child: const MaterialApp(
        home: ChatConversationScreen(
          peerId: 'ALL_HANDS',
          peerName: 'MN All-Hands Workforce',
          peerRole: 'All',
          peerInitials: 'ALL',
          isGroup: true,
        ),
      ),
    ));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    final list = tester.state<ScrollableState>(find.byType(Scrollable).last).position;
    expect(list.pixels, closeTo(list.maxScrollExtent, 1), reason: 'at the very bottom');
    expect(find.text('LATEST MESSAGE'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });
}
