import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mn_family_app/core/utils/bullet_text.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/views/notes/personal_notes_screen.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

TextEditingValue at(String text, int from, [int? to]) =>
    TextEditingValue(text: text, selection: TextSelection(baseOffset: from, extentOffset: to ?? from));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('the button bullets the current line and takes it away again', () {
    var v = toggleBullets(at('Milk\nEggs', 6));
    expect(v.text, 'Milk\n• Eggs');
    expect(v.selection.baseOffset, 8, reason: 'the cursor stays at the same letter');
    v = toggleBullets(v);
    expect(v.text, 'Milk\nEggs');
    expect(v.selection.baseOffset, 6);
    expect(toggleBullets(const TextEditingValue()).text, '• ');
    expect(toggleBullets(at('• ab', 0)).selection.baseOffset, 0);
  });

  test('several selected lines are bulleted together', () {
    final v = toggleBullets(at('Milk\n\n• Eggs\nTea', 0, 16));
    expect(v.text, '• Milk\n\n• Eggs\n• Tea');
    expect(v.selection.extentOffset, v.text.length);
    expect(toggleBullets(v).text, 'Milk\n\nEggs\nTea');
  });

  test('Enter goes on with the list, and ends it on an empty bullet', () {
    const f = BulletListFormatter();
    final next = f.formatEditUpdate(at('• Milk', 6), at('• Milk\n', 7));
    expect(next.text, '• Milk\n• ');
    expect(next.selection.baseOffset, 9);
    final ended = f.formatEditUpdate(next, at('• Milk\n• \n', 10));
    expect(ended.text, '• Milk\n');
    expect(ended.selection.baseOffset, 7);
    expect(f.formatEditUpdate(at('Milk', 4), at('Milk\n', 5)).text, 'Milk\n', reason: 'plain lines are left alone');
    expect(f.formatEditUpdate(at('• ab', 3), at('• a\nb', 4)).text, '• a\n• b', reason: 'splitting a point');
  });

  testWidgets('writing a bulleted note and saving it', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final eco = EcosystemProvider();
    await tester.runAsync(() => eco.loginWithFirebase(email: 'praveenkumarotm@mnj.com', password: 'x'));
    eco.addPersonalNote(title: 'Shop', content: 'Milk');
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: eco,
      child: const MaterialApp(home: PersonalNotesScreen()),
    ));
    await tester.pump();
    await tester.tap(find.text('Shop'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit Note').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('note_bullets')));
    await tester.tap(find.byKey(const Key('note_bullets')));
    await tester.pump();
    final field = find.byKey(const Key('note_content'));
    TextEditingController ctrl() => tester.widget<TextField>(field).controller!;
    expect(ctrl().text, '• Milk');
    expect(tester.widget<FilterChip>(find.byKey(const Key('note_bullets'))).selected, isTrue);
    await tester.enterText(field, '• Milk\n');
    await tester.pump();
    expect(ctrl().text, '• Milk\n• ');
    await tester.tap(find.text('Update Note'));
    await tester.pumpAndSettle();
    expect(eco.myPersonalNotes.first.content, '• Milk', reason: 'the empty last bullet is not saved');
    expect(tester.takeException(), isNull);
  });
}
