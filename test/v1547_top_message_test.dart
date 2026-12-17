// v1.5.47: a message shown while a pop-up is open appears above the pop-up
// (it was drawn under it: "This duty needs a photo as proof" was hidden).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mn_family_app/core/widgets/top_message_layer.dart';

void main() {
  testWidgets('a SnackBar from inside a bottom sheet shows on top of it', (tester) async {
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => TopMessageLayer(child: child!),
      home: Scaffold(
        bottomNavigationBar: const SizedBox(height: 80, child: Text('nav')),
        body: Builder(
          builder: (page) => Center(
            child: TextButton(
              onPressed: () => showModalBottomSheet<void>(
                context: page,
                isScrollControlled: true,
                // A tall sheet over the whole bottom of the page.
                builder: (sheet) => SizedBox(
                  height: 700,
                  child: Center(
                    child: TextButton(
                      key: const Key('sheet_done'),
                      onPressed: () => ScaffoldMessenger.of(sheet).showSnackBar(
                        const SnackBar(content: Text('This duty needs a photo as proof.')),
                      ),
                      child: const Text('Mark done'),
                    ),
                  ),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sheet_done')));
    await tester.pumpAndSettle();
    // Visible and tappable: nothing covers it.
    expect(find.text('This duty needs a photo as proof.').hitTestable(), findsOneWidget);
    // Shown by the top layer, not by the page under the sheet.
    expect(
      find.descendant(of: find.byKey(const Key('top_message_layer')), matching: find.byType(SnackBar)),
      findsOneWidget,
    );
    expect(find.byType(SnackBar), findsOneWidget, reason: 'shown once, not twice');
    // The sheet is still open underneath.
    expect(find.byKey(const Key('sheet_done')), findsOneWidget);
  });
}
