import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/views/splash/opening_screen.dart';

/// Runs before every test file.
///
/// The app's text uses the Outfit font through google_fonts, loaded from
/// assets/google_fonts/ in the background the first time each weight is
/// used. When a weight finished loading after a test had ended, Flutter
/// scheduled a font-change frame with no widgets left, and newer Flutter
/// (3.50+) fails the test for it ("An animation is still running even after
/// the widget tree was disposed"). Loading every weight up front avoids that.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  // Tests never download fonts; the bundled files are used.
  GoogleFonts.config.allowRuntimeFetching = false;
  for (final weight in FontWeight.values) {
    GoogleFonts.outfit(fontWeight: weight);
  }
  await GoogleFonts.pendingFonts();
  // Most tests were written around the old built-in routine lists; keep them
  // on in tests. The app ships with them off (EcosystemProvider
  // .seedStandardTasks); the v142 tests check that.
  EcosystemProvider.seedStandardTasks = true;
  // The sample attendance sheet is November's; load it in any month so
  // attendance tests do not start failing when the month changes.
  EcosystemProvider.seedSampleAttendanceSheet = true;
  // App-level tests go straight to the app; v146 tests the opening screen.
  OpeningScreen.duration = Duration.zero;
  await testMain();
}
