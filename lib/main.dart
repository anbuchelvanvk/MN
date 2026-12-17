import 'views/reminders/reminders_screen.dart';
import 'package:flutter/material.dart';
import 'dart:ui' show PlatformDispatcher;
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart' show kDebugMode, kIsWeb;
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:firebase_core/firebase_core.dart';
import 'firebase_options.dart';
import 'core/theme/app_colors.dart';
import 'core/theme/app_theme.dart';
import 'core/services/network_connectivity_service.dart';
import 'core/services/push_notification_service.dart';
import 'core/services/session_store.dart';
import 'core/widgets/internet_connection_banner.dart';
import 'core/widgets/app_notification_host.dart';
import 'core/widgets/top_message_layer.dart';
import 'core/widgets/app_update_notice.dart';
import 'providers/ecosystem_provider.dart';
import 'views/auth/login_screen.dart';
import 'views/shell/main_shell.dart';
import 'views/splash/opening_screen.dart';
import 'core/widgets/server_save_banner.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // The app font (Outfit) is bundled in assets/google_fonts, so text looks
  // right from the first launch, even offline.
  GoogleFonts.config.allowRuntimeFetching = false;
  // Web: build the accessibility tree from the start. Flutter web leaves it
  // off until someone finds a hidden "Enable accessibility" button, so screen
  // readers and browser zoom tools saw an empty page.
  if (kIsWeb) SemanticsBinding.instance.ensureSemantics();
  
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    // Crash reports from staff phones: before this, a crash on someone's
    // phone was never seen by anyone. Phones only (no Crashlytics on web),
    // and not in debug runs.
    if (!kIsWeb && !kDebugMode) {
      // A screen error (a picture that failed to load, a layout problem) is
      // reported but is not a crash: the app keeps running. Only errors that
      // nothing caught count as crashes.
      FlutterError.onError = FirebaseCrashlytics.instance.recordFlutterError;
      PlatformDispatcher.instance.onError = (error, stack) {
        FirebaseCrashlytics.instance.recordError(error, stack, fatal: true);
        return true;
      };
    }
  } catch (e) {
    debugPrint('Firebase initialization status: $e');
  }

  // Initialize Network Connectivity Monitoring
  NetworkConnectivityService().initialize();

  // Open at once with the session saved on this phone (stays logged in until
  // the user taps Logout). Firebase sign-in, the server's copy of the login
  // and push setup are checked in the background after the first screen
  // shows (see _MnFamilyAppState._finishStartup), so nothing waits on the
  // network before the app appears.
  String? initialEmpId;
  String? initialRole;
  final saved = await SessionStore.peek();
  await WhatsNewSheet.noteStartup(hadSavedLogin: saved != null);
  if (saved != null) {
    initialEmpId = saved.empId;
    initialRole = saved.role;
  }

  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      systemNavigationBarColor: AppColors.pureWhite,
      systemNavigationBarIconBrightness: Brightness.dark,
    ),
  );

  final ecoProvider = EcosystemProvider();
  if (initialEmpId != null && initialEmpId.isNotEmpty) {
    ecoProvider.setLoggedIn(true);
    // setActiveEmpId already loads the pillars; keep the saved role if the
    // staff directory has not streamed in yet.
    ecoProvider.setActiveEmpId(initialEmpId, fallbackRole: initialRole);
  } else {
    ecoProvider.setLoggedIn(false);
  }

  runApp(
    ChangeNotifierProvider<EcosystemProvider>.value(
      value: ecoProvider,
      child: MnFamilyApp(
        initialEmpId: initialEmpId,
        initialRole: initialRole,
      ),
    ),
  );
}

class MnFamilyApp extends StatefulWidget {
  final String? initialEmpId;
  final String? initialRole;

  const MnFamilyApp({
    super.key,
    this.initialEmpId,
    this.initialRole,
  });

  @override
  State<MnFamilyApp> createState() => _MnFamilyAppState();
}

class _MnFamilyAppState extends State<MnFamilyApp> with WidgetsBindingObserver {
  /// The opening screen (logo + quote) shows first, briefly.
  bool _opening = OpeningScreen.duration > Duration.zero;

  /// Who is signed in (starts as the session saved on this phone).
  late String? _empId = widget.initialEmpId;
  late String? _role = widget.initialRole;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Process a deep-link notification payload once, after the first frame
    WidgetsBinding.instance.addPostFrameCallback((_) {
      PushNotificationService.processPendingPayloadIfAny();
      _finishStartup();
    });
  }

  /// After the first screen is up: confirm the sign-in with Firebase (and the
  /// server's employee ID), then set up push. Corrects the screen only if
  /// something changed.
  Future<void> _finishStartup() async {
    RestoredSession? session;
    var checked = false;
    try {
      session = await SessionStore.restore();
      checked = true;
    } catch (_) {}
    if (!mounted) return;
    final eco = Provider.of<EcosystemProvider>(context, listen: false);
    if (checked) {
      if (session == null && _empId != null) {
        // The saved sign-in is no longer valid: back to the login page.
        eco.setLoggedIn(false);
        PushNotificationService.navigatorKey.currentState?.popUntil((r) => r.isFirst);
        setState(() {
          _empId = null;
          _role = null;
        });
      } else if (session != null && (session.empId != _empId || session.role != _role)) {
        eco.setLoggedIn(true);
        eco.setActiveEmpId(session.empId, fallbackRole: session.role);
        if (session.role != _role) PushNotificationService.navigatorKey.currentState?.popUntil((r) => r.isFirst);
        setState(() {
          _empId = session!.empId;
          _role = session.role;
        });
      }
    }
    try {
      await PushNotificationService().requestAllPriorPermissions(empId: _empId);
    } catch (_) {}
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Closing or hiding the app: save today's to-do summary at once, so
    // history and the 9 PM report have the very last tick.
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      final eco = Provider.of<EcosystemProvider>(context, listen: false);
      if (eco.isLoggedIn) eco.saveDaySummaryNow();
      return;
    }
    if (state == AppLifecycleState.resumed) {
      final eco = Provider.of<EcosystemProvider>(context, listen: false);
      if (!eco.isLoggedIn) return;
      eco.checkAndResetDailySops();
      eco.checkAndDispatchCelebrations();
      eco.syncAutoSteps();
    }
  }

  Widget _resolveHomeScreen() {
    if (_empId == null || _empId!.isEmpty) {
      return const LoginScreen();
    }
    if (_empId == 'MN-CEO01') {
      return const MainShell(role: 'ceo');
    }
    return MainShell.forRole(_role);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MN Family',
      navigatorKey: PushNotificationService.navigatorKey,
      debugShowCheckedModeBanner: false,
      theme: AppThemes.burgundySandTheme,
      // A notification tapped to open the app still opens its chat: it is
      // pushed on top, and the home underneath swaps in after the opening.
      home: _opening
          ? OpeningScreen(onDone: () => setState(() => _opening = false))
          : _resolveHomeScreen(),
      builder: (context, child) => AppNotificationHost(
        child: InternetConnectionBanner(
          // Red bar when changes are not reaching the server.
          child: ServerSaveBanner(
            onSignInAgain: (_) {
              final nav = PushNotificationService.navigatorKey.currentContext;
              if (nav != null) SessionManager.logout(nav);
            },
            // A due reminder rings over every page.
            child: ReminderAlarmOverlay(child: TopMessageLayer(child: child!)),
          ),
        ),
      ),
    );
  }
}
