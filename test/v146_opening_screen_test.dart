import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/core/services/opening_quote_service.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/views/shell/opening_quote_screen.dart';
import 'package:mn_family_app/views/splash/opening_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('with no quote set, a built-in one shows and changes each month', () {
    final nov = OpeningQuoteService.monthly(DateTime(2026, 11, 3));
    final novLater = OpeningQuoteService.monthly(DateTime(2026, 11, 29));
    final dec = OpeningQuoteService.monthly(DateTime(2026, 12, 1));
    expect(nov.text, novLater.text, reason: 'same quote all month');
    expect(dec.text, isNot(nov.text), reason: 'a new one next month');
    expect(nov.isCustom, isFalse);
    // A full year uses 12 different quotes.
    final year = {for (var m = 1; m <= 12; m++) OpeningQuoteService.monthly(DateTime(2027, m, 1)).text};
    expect(year.length, 12);
  });

  test('a quote set by the CEO / OTM replaces the monthly one until cleared', () async {
    expect((await OpeningQuoteService.cachedOrMonthly()).isCustom, isFalse);
    await OpeningQuoteService.save(
      text: 'Shine every day.',
      author: 'M N Naveenraaj',
      byEmpId: 'MN-CEO01',
      byName: 'M N Naveenraaj',
    );
    final q = await OpeningQuoteService.cachedOrMonthly();
    expect(q.text, 'Shine every day.');
    expect(q.author, 'M N Naveenraaj');
    expect(q.isCustom, isTrue);
    await OpeningQuoteService.clear(byEmpId: 'MN-CEO01', byName: 'M N Naveenraaj');
    expect((await OpeningQuoteService.cachedOrMonthly()).text, OpeningQuoteService.monthly().text);
  });

  testWidgets('opening screen: logo and quote, then moves on after 6 seconds', (tester) async {
    final saved = OpeningScreen.duration;
    OpeningScreen.duration = const Duration(seconds: 6);
    addTearDown(() => OpeningScreen.duration = saved);
    var done = false;
    await tester.pumpWidget(MaterialApp(home: OpeningScreen(onDone: () => done = true)));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(const Key('opening_logo')), findsOneWidget);
    expect(find.text('MN Family'), findsOneWidget);
    expect(find.text(OpeningQuoteService.monthly().text), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    expect(done, isFalse, reason: 'still showing at 5.5 seconds');
    await tester.pump(const Duration(seconds: 1));
    expect(done, isTrue, reason: 'gone after 6 seconds');
  });

  testWidgets('only the CEO or the OTM can change the quote', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    Future<void> open(String email) async {
      final eco = EcosystemProvider();
      await tester.runAsync(() => eco.loginWithFirebase(email: email, password: 'x'));
      await tester.pumpWidget(ChangeNotifierProvider.value(
        value: eco,
        child: const MaterialApp(home: OpeningQuoteScreen()),
      ));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
    }

    await open('kaaviyaos1@mnj.com');
    expect(find.byKey(const Key('quote_text')), findsNothing);
    expect(find.text('Only the CEO or the OTM can change this'), findsOneWidget);

    await open('praveenkumarotm@mnj.com');
    expect(find.byKey(const Key('quote_text')), findsOneWidget);

    await open('ceoofmn@mnjpark.com');
    await tester.enterText(find.byKey(const Key('quote_text')), 'Work hard, stay kind.');
    await tester.pump();
    await tester.tap(find.byKey(const Key('quote_save')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byKey(const Key('quote_preview')), matching: find.text('Work hard, stay kind.')),
        findsOneWidget);
    expect((await tester.runAsync(OpeningQuoteService.cachedOrMonthly))!.text, 'Work hard, stay kind.');
  });
}
