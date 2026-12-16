import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mn_family_app/core/app_version.dart';
import 'package:mn_family_app/core/widgets/app_update_notice.dart';
import 'package:mn_family_app/core/widgets/skeleton.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('compareVersions', () {
    test('compares numbers, not text', () {
      expect(compareVersions('1.5.9', '1.5.10'), lessThan(0));
      expect(compareVersions('1.5.42', '1.5.42'), 0);
      expect(compareVersions('1.6.0', '1.5.99'), greaterThan(0));
      expect(compareVersions('1.5.42+82', '1.5.42'), 0);
      expect(compareVersions('1.5', '1.5.0'), 0);
    });
  });

  test('ReleaseInfo reads the release doc', () {
    expect(ReleaseInfo.fromMap(null), isNull);
    expect(ReleaseInfo.fromMap({'latest': ''}), isNull);
    final i = ReleaseInfo.fromMap({'latest': '99.0.0', 'apkUrl': 'https://x/a.apk'})!;
    expect(i.isNewer, isTrue);
    expect(ReleaseInfo.fromMap({'latest': appVersion})!.isNewer, isFalse);
  });

  testWidgets('update bar shows only for a newer version', (tester) async {
    final c = StreamController<ReleaseInfo?>();
    AppUpdateBanner.debugStream = c.stream;
    addTearDown(() {
      AppUpdateBanner.debugStream = null;
      c.close();
    });
    await tester.pumpWidget(const MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(padding: EdgeInsets.only(top: 24)),
        child: Scaffold(body: AppUpdateBanner(child: _TopInset(key: Key('screen')))),
      ),
    ));
    c.add(const ReleaseInfo(appVersion, ''));
    await tester.pump();
    await tester.pump(); // the stream event lands after the first frame
    expect(find.byKey(const Key('update_now')), findsNothing);
    c.add(const ReleaseInfo('99.0.0', 'https://x/a.apk'));
    await tester.pump();
    await tester.pump(); // the stream event lands after the first frame
    expect(find.byKey(const Key('update_now')), findsOneWidget);
    expect(find.textContaining('99.0.0'), findsOneWidget);
    // The screen under the bar no longer adds the status-bar space again.
    expect(tester.widget<_TopInset>(find.byKey(const Key('screen'))).seen(tester), 0);
  });

  testWidgets("what's new: not on a fresh install, once after an update", (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.runAsync(() => WhatsNewSheet.noteStartup(hadSavedLogin: false)); // fresh install
    late BuildContext ctx;
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (c) {
      ctx = c;
      return const Scaffold();
    })));
    unawaited(WhatsNewSheet.showIfNeeded(ctx)); // waits for the sheet to close
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.byKey(const Key('whats_new')), findsNothing, reason: 'fresh install');

    // A phone updated from 1.5.41 (no setting yet) with someone signed in.
    SharedPreferences.setMockInitialValues({});
    await tester.runAsync(() => WhatsNewSheet.noteStartup(hadSavedLogin: true));
    unawaited(WhatsNewSheet.showIfNeeded(ctx)); // waits for the sheet to close
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.byKey(const Key('whats_new')), findsOneWidget, reason: 'after update');
  });

  testWidgets('loading placeholder is announced as Loading', (tester) async {
    final h = tester.ensureSemantics();
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SkeletonList(cards: 2))));
    expect(find.bySemanticsLabel('Loading'), findsOneWidget);
    h.dispose();
  });
}

/// Shows what top padding the screen under the update bar is given.
class _TopInset extends StatelessWidget {
  const _TopInset({super.key});
  double seen(WidgetTester tester) => MediaQuery.paddingOf(tester.element(find.byWidget(this))).top;
  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}
