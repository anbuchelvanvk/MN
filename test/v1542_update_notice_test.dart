import 'dart:async';

import 'package:flutter/foundation.dart';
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

  test('Update goes to the store the app came from, never an APK from a store copy', () {
    final i = ReleaseInfo.fromMap({
      'latest': '99.0.0',
      'apkUrl': 'https://x/a.apk',
      'iosUrl': 'https://apps.apple.com/app/id1',
    })!;
    // Website APK: the download.
    expect(i.updateUri(platform: TargetPlatform.android, store: '').toString(), 'https://x/a.apk');
    // Google Play copy: the Play page, not the APK.
    expect(i.updateUri(platform: TargetPlatform.android, store: 'play').toString(), playStoreUrl);
    // iPhone: the App Store page, never the Android file.
    expect(i.updateUri(platform: TargetPlatform.iOS, store: 'appstore').toString(), 'https://apps.apple.com/app/id1');
    expect(i.updateUri(platform: TargetPlatform.iOS, store: '').toString(), 'https://apps.apple.com/app/id1');
    // iPhone with no App Store page yet: nowhere to go.
    final noIos = ReleaseInfo.fromMap({'latest': '99.0.0', 'apkUrl': 'https://x/a.apk'})!;
    expect(noIos.updateUri(platform: TargetPlatform.iOS), isNull);
    // An Android copy from some other store: no APK either.
    expect(i.updateUri(platform: TargetPlatform.android, store: 'appstore'), isNull);
  });

  testWidgets('no update bar on an iPhone until the App Store page is set', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final c = StreamController<ReleaseInfo?>();
    AppUpdateBanner.debugStream = c.stream;
    addTearDown(() {
      AppUpdateBanner.debugStream = null;
      c.close();
    });
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: AppUpdateBanner(child: SizedBox()))));
    c.add(const ReleaseInfo('99.0.0', 'https://x/a.apk'));
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const Key('update_now')), findsNothing);
    c.add(const ReleaseInfo('99.0.0', 'https://x/a.apk', iosUrl: 'https://apps.apple.com/app/id1'));
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const Key('update_now')), findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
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

  testWidgets("what's new: on a small phone with large text the button is still there", (tester) async {
    tester.view.physicalSize = const Size(640, 1136);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    await tester.runAsync(() => WhatsNewSheet.noteStartup(hadSavedLogin: true));
    late BuildContext ctx;
    await tester.pumpWidget(MaterialApp(
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.6)), child: child!),
        home: Builder(builder: (c) {
          ctx = c;
          return const Scaffold();
        })));
    unawaited(WhatsNewSheet.showIfNeeded(ctx));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Got it'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('whats_new')), findsNothing);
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
