import '../../views/chat/daily_reports_screen.dart';
import 'dart:async';
import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import '../../views/chat/chat_conversation_screen.dart';
import '../../views/konar/konar_book_detail_screen.dart';
import 'package:provider/provider.dart';
import '../../models/company_notification_models.dart';
import '../../providers/ecosystem_provider.dart';
import '../widgets/company_notification_sheet.dart';
import 'notice_links.dart';
import 'workflow_alarm_service.dart';

@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    debugPrint('Background message received: ${message.messageId}');
    final notification = message.notification;
    if (notification != null) return; // Android already shows it.
    final data = message.data;
    final title = data['title'] ?? 'MN Family Alert';
    final body = data['body'] ?? '';
    final isChat = data['type'] == 'chat' || title.contains('💬');
    if (body.isNotEmpty) {
      await PushNotificationService().showNotification(
        id: message.messageId ?? 'BG-${DateTime.now().millisecondsSinceEpoch}',
        payload: data['payload'],
        title: title,
        body: body,
        isChat: isChat,
      );
    }
  } catch (e) {
    debugPrint('Background message error: $e');
  }
}

/// PushNotificationService manages native device push notifications,
/// ensuring alerts appear in the status bar and on the phone lock screen
/// with high importance and public visibility.
class PushNotificationService {
  static final PushNotificationService _instance = PushNotificationService._internal();
  factory PushNotificationService() => _instance;
  PushNotificationService._internal();

  static final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
  static String? _pendingPayload;

  final FlutterLocalNotificationsPlugin _notificationsPlugin = FlutterLocalNotificationsPlugin();
  bool _isInitialized = false;

  // ---- Server push (works while the app is closed) ----
  static bool _appInForeground = true;
  static bool _serverPushReady = false;
  static String? _tokenEmpId;
  static String? _token;
  StreamSubscription<String>? _tokenRefreshSub;
  static _PushLifecycle? _lifecycle;

  /// True when this phone gets server pushes and the app is in the
  /// background: the server push is then the one alert, so the app does not
  /// draw a second copy from its own live data.
  static bool get serverPushCovers => _serverPushReady && !_appInForeground;

  /// iPhone: the person whose token could not be saved yet (tried again
  /// when the app comes back to the front).
  static String? _pendingEmpId;

  /// Saves this phone's push token for [empId] so the server can reach it
  /// even when the app is closed. Safe to call on every sign-in.
  Future<void> registerPushToken(String empId) async {
    final id = empId.trim();
    if (kIsWeb || id.isEmpty || Firebase.apps.isEmpty) return;
    try {
      // Firestore rules need the Firebase sign-in to be restored first.
      if (FirebaseAuth.instance.currentUser == null) {
        await FirebaseAuth.instance
            .authStateChanges()
            .firstWhere((u) => u != null)
            .timeout(const Duration(seconds: 45));
      }
      final messaging = FirebaseMessaging.instance;
      if (!kIsWeb && Platform.isIOS) {
        // iPhone: Firebase can only make a push token after Apple has given
        // the app its APNs token, which can take a few seconds after start.
        String? apns;
        for (var i = 0; i < 10 && apns == null; i++) {
          apns = await messaging.getAPNSToken();
          if (apns == null) await Future<void>.delayed(const Duration(seconds: 3));
        }
        if (apns == null) {
          debugPrint('Push: no APNs token yet (push capability / APNs key); will retry when the app reopens');
          _pendingEmpId = id;
          return;
        }
      }
      final token = await messaging.getToken();
      if (token == null || token.isEmpty) return;
      if (_tokenEmpId != null && _tokenEmpId != id && _token != null) {
        await _removeToken(_tokenEmpId!, _token!);
      }
      _tokenEmpId = id;
      _token = token;
      await _saveToken(id, token);
      _serverPushReady = true;
      _tokenRefreshSub ??= messaging.onTokenRefresh.listen((t) async {
        final owner = _tokenEmpId;
        if (owner == null) return;
        final old = _token;
        _token = t;
        if (old != null && old != t) await _removeToken(owner, old);
        await _saveToken(owner, t);
      });
    } catch (e) {
      debugPrint('Push token register note: $e');
    }
  }

  /// Stops pushes to this phone (call on logout, before signing out).
  Future<void> unregisterPushToken() async {
    final owner = _tokenEmpId;
    final token = _token;
    _tokenEmpId = null;
    _serverPushReady = false;
    if (owner == null || token == null) return;
    await _removeToken(owner, token);
  }

  static Future<void> _saveToken(String empId, String token) async {
    try {
      await FirebaseFirestore.instance.collection('push_tokens').doc(empId).set({
        'tokens': FieldValue.arrayUnion([token]),
        'platform': kIsWeb ? 'web' : Platform.operatingSystem,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (e) {
      debugPrint('Push token save note: $e');
    }
  }

  static Future<void> _removeToken(String empId, String token) async {
    try {
      await FirebaseFirestore.instance.collection('push_tokens').doc(empId).set({
        'tokens': FieldValue.arrayRemove([token]),
      }, SetOptions(merge: true));
    } catch (e) {
      debugPrint('Push token remove note: $e');
    }
  }
  final Set<String> _dispatchedNotificationIds = {};

  // Testing hooks
  static List<Map<String, String>> testNotificationLog = [];

  static const String _channelId = 'mn_family_channel_high';
  static const String _channelName = 'MN Family Official Notifications';
  static const String _channelDescription = 'Official corporate alerts, directives, and reminders';

  static const String _chatChannelId = 'mn_family_channel_chat';
  static const String _chatChannelName = 'MN Family Chat & Messages';
  static const String _chatChannelDescription = 'Instant direct messages, group chat alerts and @mentions';

  /// Deep-link direct navigation handler for tapped notifications
  static void handleNotificationPayload(String? payload) {
    if (payload == null || payload.trim().isEmpty) return;
    final cleanPayload = payload.trim();
    debugPrint('Executing direct deep-link navigation for payload: $cleanPayload');

    final navState = navigatorKey.currentState;
    if (navState == null || navState.context.mounted != true) {
      _pendingPayload = cleanPayload;
      return;
    }

    final context = navState.context;

    // A reminder's alarm: the alarm pop-up shows by itself over the app.
    if (cleanPayload.startsWith('reminder:')) return;

    // A connected to-do alarm: open that to-do.
    final alarmLink = WorkflowAlarmService.linkOf(cleanPayload);
    if (alarmLink != null) {
      final eco = _eco(context);
      if (eco == null || !NoticeLinks.open(navState, alarmLink, eco)) {
        CompanyNotificationSheet.show(context);
      }
      return;
    }

    if (cleanPayload.startsWith('chat:')) {
      // payload format: "chat:PEER_ID|PEER_NAME|PEER_ROLE|IS_GROUP"
      final raw = cleanPayload.substring(5);
      final parts = raw.split('|');
      final peerId = parts.isNotEmpty && parts[0].isNotEmpty ? parts[0] : 'ALL_HANDS';
      final peerName = parts.length > 1 && parts[1].isNotEmpty
          ? parts[1]
          : (peerId == 'ALL_HANDS' ? 'MN All-Hands Workforce' : 'Colleague');
      final peerRole = parts.length > 2 && parts[2].isNotEmpty
          ? parts[2]
          : (peerId == 'ALL_HANDS' ? 'All Employees' : 'Staff');
      final isGroup = parts.length > 3 ? parts[3] == 'true' : peerId == 'ALL_HANDS';
      final initials = peerName.trim().split(' ').map((p) => p.isNotEmpty ? p[0] : '').take(2).join().toUpperCase();

      // The 9 PM reports open their own page (search, pick and delete).
      if (peerId == 'DAILY_REPORTS') {
        navState.push(MaterialPageRoute(builder: (_) => const DailyReportsScreen()));
        return;
      }
      navState.push(
        MaterialPageRoute(
          builder: (_) => ChatConversationScreen(
            peerId: peerId,
            peerName: peerName,
            peerRole: peerRole,
            peerInitials: initials.isNotEmpty ? initials : '??',
            isGroup: isGroup,
          ),
        ),
      );
    } else if (cleanPayload.startsWith('konar_book:')) {
      final rawDept = cleanPayload.substring(11).trim();
      final dept = rawDept.contains(':') ? rawDept.split(':').last : rawDept;
      navState.push(
        MaterialPageRoute(
          builder: (_) => KonarBookDetailScreen(
            department: dept.isNotEmpty ? dept : 'Online Department',
          ),
        ),
      );
    } else if (cleanPayload.startsWith('link:')) {
      final eco = _eco(context);
      if (eco == null || !NoticeLinks.open(navState, cleanPayload.substring(5), eco)) {
        CompanyNotificationSheet.show(context);
      }
    } else if (cleanPayload.startsWith('birthday:')) {
      // Someone's birthday: the group chat with the wish ready to send.
      // "birthday:<type>:<empId>" (or "birthday:<empId>" from older builds).
      final rest = cleanPayload.substring(9);
      final typed = rest.startsWith('birthday:') || rest.startsWith('anniversary:');
      final kind = typed ? rest.substring(0, rest.indexOf(':')) : 'birthday';
      final empId = typed ? rest.substring(rest.indexOf(':') + 1) : rest;
      final eco = _eco(context);
      if (eco == null) {
        CompanyNotificationSheet.show(context);
        return;
      }
      // Tapped after the day itself: a belated wish.
      final belatedTag = eco.isCelebratingToday(empId, type: kind) ? '' : ':belated';
      NoticeLinks.open(navState, empId == eco.activeEmpId ? 'group' : 'wish:$kind:$empId$belatedTag', eco);
    } else if (const {'attendance_sheet_updated', 'permission_accepted', 'leave_accepted'}.contains(cleanPayload)) {
      final eco = _eco(context);
      if (eco == null || !NoticeLinks.open(navState, 'attendance', eco)) CompanyNotificationSheet.show(context);
    } else if (cleanPayload == 'social_cause_pending' || cleanPayload == 'workforce_notice') {
      CompanyNotificationSheet.show(context);
    } else {
      // A notice ("company_notif:<id>" from the server, or its bare id from
      // the app): open the page it is about, else the notices list.
      var id = cleanPayload;
      for (final p in const ['company_notif:', 'notif:', 'alert:']) {
        if (id.startsWith(p)) id = id.substring(p.length);
      }
      openNotice(navState, id);
    }
  }

  static EcosystemProvider? _eco(BuildContext context) {
    try {
      return Provider.of<EcosystemProvider>(context, listen: false);
    } catch (_) {
      return null;
    }
  }

  /// Opens the page notice [id] is about. When the app was closed the notice
  /// may not have loaded yet, so it is read from the database.
  static Future<void> openNotice(NavigatorState navState, String id) async {
    final context = navState.context;
    final eco = _eco(context);
    if (eco == null) return CompanyNotificationSheet.show(context);
    CompanyNotification? notice = eco.companyNotifications.where((n) => n.id == id).firstOrNull;
    if (notice == null && Firebase.apps.isNotEmpty) {
      try {
        final doc = await FirebaseFirestore.instance
            .collection('company_notifications')
            .doc(id)
            .get()
            .timeout(const Duration(seconds: 5));
        final data = doc.data();
        if (data != null) notice = CompanyNotification.fromJson({...data, 'id': doc.id});
      } catch (e) {
        debugPrint('Open notice note: $e');
      }
    }
    if (!navState.mounted) return;
    final link = notice == null ? null : NoticeLinks.of(notice, eco);
    if (link == null || !NoticeLinks.open(navState, link.target, eco)) {
      CompanyNotificationSheet.show(navState.context);
    }
  }

  static void processPendingPayloadIfAny() {
    if (_pendingPayload != null) {
      final payload = _pendingPayload;
      _pendingPayload = null;
      Future.delayed(const Duration(milliseconds: 350), () {
        handleNotificationPayload(payload);
      });
    }
  }

  /// Initialize notification plugin with high-importance lock screen channel
  Future<void> initialize() async {
    if (_isInitialized) return;

    try {
      const AndroidInitializationSettings androidSettings =
          AndroidInitializationSettings('@mipmap/ic_launcher');
      const DarwinInitializationSettings iosSettings = DarwinInitializationSettings(
        requestAlertPermission: true,
        requestBadgePermission: true,
        requestSoundPermission: true,
      );

      const InitializationSettings initSettings = InitializationSettings(
        android: androidSettings,
        iOS: iosSettings,
      );

      await _notificationsPlugin.initialize(
        initSettings,
        onDidReceiveNotificationResponse: (NotificationResponse response) async {
          debugPrint('Push notification tapped with payload: ${response.payload}');
          // A connected to-do alarm's "Remind me in 5 min" / "Dismiss".
          if (await WorkflowAlarmService.handleAction(response)) return;
          if (response.actionId == 'wf_dismiss') return;
          handleNotificationPayload(response.payload);
        },
        onDidReceiveBackgroundNotificationResponse: workflowAlarmBackgroundAction,
      );

      // Listen to native Android notification click events
      if (!kIsWeb && Platform.isAndroid) {
        const MethodChannel clickChannel =
            MethodChannel('com.mnjewelpark.mn_family_app/notification_clicks');
        clickChannel.setMethodCallHandler((call) async {
          if (call.method == 'onNotificationClicked') {
            final payload = call.arguments?.toString();
            handleNotificationPayload(payload);
          }
        });

        try {
          final initialNativePayload =
              await clickChannel.invokeMethod<String>('getInitialNotificationPayload');
          if (initialNativePayload != null && initialNativePayload.isNotEmpty) {
            handleNotificationPayload(initialNativePayload);
          }
        } catch (_) {}

        try {
          final launchDetails = await _notificationsPlugin.getNotificationAppLaunchDetails();
          if (launchDetails?.didNotificationLaunchApp == true &&
              launchDetails?.notificationResponse?.payload != null) {
            handleNotificationPayload(launchDetails!.notificationResponse!.payload);
          }
        } catch (_) {}
      }

      // Create Android High Importance Notification Channel for Lockscreen display
      if (!kIsWeb && Platform.isAndroid) {
        final AndroidFlutterLocalNotificationsPlugin? androidPlugin =
            _notificationsPlugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

        if (androidPlugin != null) {
          // Request POST_NOTIFICATIONS permission on Android 13+
          await androidPlugin.requestNotificationsPermission();

          const AndroidNotificationChannel channel = AndroidNotificationChannel(
            _channelId,
            _channelName,
            description: _channelDescription,
            importance: Importance.max,
            playSound: true,
            enableVibration: true,
            showBadge: true,
          );
          await androidPlugin.createNotificationChannel(channel);

          const AndroidNotificationChannel chatChannel = AndroidNotificationChannel(
            _chatChannelId,
            _chatChannelName,
            description: _chatChannelDescription,
            importance: Importance.max,
            playSound: true,
            enableVibration: true,
            showBadge: true,
          );
          await androidPlugin.createNotificationChannel(chatChannel);
        }
      }

      // Configure Firebase Cloud Messaging for Background & Closed App notifications
      if (!kIsWeb) {
        try {
          if (Firebase.apps.isNotEmpty) {
            FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);
            final messaging = FirebaseMessaging.instance;
            await messaging.requestPermission(
              alert: true,
              badge: true,
              sound: true,
            );
            await messaging.setForegroundNotificationPresentationOptions(
              alert: true,
              badge: true,
              sound: true,
            );
            FirebaseMessaging.onMessage.listen((RemoteMessage message) {
              final notification = message.notification;
              final data = message.data;
              // Server pushes duplicate what the open app already shows.
              if (data['source'] == 'server') return;
              final title = notification?.title ?? data['title'] ?? 'MN Family Alert';
              final body = notification?.body ?? data['body'] ?? '';
              final isChat = data['type'] == 'chat' || title.contains('💬');
              if (body.isNotEmpty) {
                showNotification(
                  id: message.messageId ?? 'FG-${DateTime.now().millisecondsSinceEpoch}',
                  title: title,
                  body: body,
                  isChat: isChat,
                );
              }
            });
            // Tapping a push opens the chat / notices it is about.
            FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
              handleNotificationPayload(message.data['payload']);
            });
            final initial = await messaging.getInitialMessage();
            if (initial != null) {
              handleNotificationPayload(initial.data['payload']);
            }
            _lifecycle ??= _PushLifecycle()..attach();
            // Subscribe to workforce broadcast topic
            await messaging.subscribeToTopic('mn_workforce');
          }
        } catch (fcmError) {
          debugPrint('FirebaseMessaging initialization note: $fcmError');
        }
      }

      _isInitialized = true;
      debugPrint('PushNotificationService initialized with lockscreen visibility.');
    } catch (e) {
      debugPrint('PushNotificationService initialization note: $e');
    }
  }

  /// Dispatch a push notification to the device.
  /// Uses NotificationVisibility.public to ensure it is displayed on the lock screen.
  Future<void> showNotification({
    required String id,
    required String title,
    required String body,
    String? payload,
    bool isChat = false,
    String? actionLabel,
  }) async {
    // Record for testing verification
    testNotificationLog.add({
      'id': id,
      'title': title,
      'body': body,
      if (actionLabel != null) 'action': actionLabel,
    });

    // Avoid duplicate pushes for the exact same notification ID
    if (_dispatchedNotificationIds.contains(id)) return;
    _dispatchedNotificationIds.add(id);

    if (!_isInitialized) {
      await initialize();
    }
    if (!_isInitialized) {
      // In test or non-supported platform environments, testNotificationLog is preserved
      return;
    }

    try {
      final bigTextStyleInformation = BigTextStyleInformation(
        body,
        htmlFormatBigText: true,
        contentTitle: title,
        htmlFormatContentTitle: true,
        summaryText: isChat ? 'MN Team Chat' : 'MN Family Alert',
        htmlFormatSummaryText: true,
      );

      final AndroidNotificationDetails androidDetails = AndroidNotificationDetails(
        isChat ? _chatChannelId : _channelId,
        isChat ? _chatChannelName : _channelName,
        channelDescription: isChat ? _chatChannelDescription : _channelDescription,
        importance: Importance.max,
        priority: Priority.high,
        styleInformation: bigTextStyleInformation,
        // NotificationVisibility.public displays the full notification on the lock screen even when locked
        visibility: NotificationVisibility.public,
        playSound: true,
        enableVibration: true,
        ticker: isChat ? 'New Chat Message' : 'MN Family Alert',
        icon: '@mipmap/ic_launcher',
        // A button on the notification that opens the page it is about.
        actions: actionLabel == null
            ? null
            : [AndroidNotificationAction('open_page', actionLabel, showsUserInterface: true)],
      );

      // iPhone: show the banner and play the sound even while the app is open.
      const DarwinNotificationDetails iosDetails = DarwinNotificationDetails(
        presentAlert: true,
        presentBanner: true,
        presentList: true,
        presentBadge: true,
        presentSound: true,
        interruptionLevel: InterruptionLevel.active,
      );

      final NotificationDetails platformDetails = NotificationDetails(
        android: androidDetails,
        iOS: iosDetails,
      );

      final int notificationId = id.hashCode & 0x7FFFFFFF;

      await _notificationsPlugin.show(
        notificationId,
        title,
        body,
        platformDetails,
        payload: payload ?? id,
      );
    } catch (e) {
      debugPrint('PushNotificationService showNotification note: $e');
    }
  }

  /// Specialized instant push notification for chat messages & mentions
  Future<void> showChatNotification({
    required String id,
    required String senderName,
    required String message,
    required bool isGroup,
    String? groupName,
    String? payload,
  }) async {
    final title = isGroup ? '💬 $senderName (${groupName ?? 'MN All-Hands'})' : '💬 $senderName';
    await showNotification(
      id: id,
      title: title,
      body: message,
      payload: payload,
      isChat: true,
    );
  }

  /// Reset testing logs
  static void clearTestLogs() {
    testNotificationLog.clear();
  }

  static const MethodChannel _backgroundChannel =
      MethodChannel('com.mnjewelpark.mn_family_app/background_permissions');

  /// Check whether battery optimization is ignored (unrestricted background)
  Future<bool> isBatteryOptimizationIgnored() async {
    if (kIsWeb || !Platform.isAndroid) return true;
    try {
      final res = await _backgroundChannel.invokeMethod<bool>('isBatteryOptimizationIgnored');
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Request exemption from battery optimizations (pops Android system dialog)
  Future<bool> requestIgnoreBatteryOptimizations() async {
    if (kIsWeb || !Platform.isAndroid) return true;
    try {
      final res = await _backgroundChannel.invokeMethod<bool>('requestIgnoreBatteryOptimizations');
      return res ?? false;
    } catch (e) {
      debugPrint('Battery optimization request note: $e');
      return false;
    }
  }

  /// Sync active logged-in employee ID to Android native preferences
  Future<void> syncActiveUserToNative(String empId, String empName) async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _backgroundChannel.invokeMethod('syncActiveUser', {
        'empId': empId,
        'empName': empName,
      });
    } catch (e) {
      debugPrint('Sync active user to native note: $e');
    }
  }

  /// Start 24/7 background keep-alive sync
  Future<void> startBackgroundSync() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _backgroundChannel.invokeMethod('startBackgroundSync');
    } catch (e) {
      debugPrint('Start background sync note: $e');
    }
  }

  /// Request all prior permissions (Notifications + Battery Exemption + Native Sync)
  Future<void> requestAllPriorPermissions({String? empId, String? empName}) async {
    await initialize();
    if (!kIsWeb && Platform.isAndroid) {
      // No automatic "ignore battery optimisation" request: Google Play only
      // allows that for a few kinds of apps. Pushes arrive anyway (FCM).
      if (empId != null && empId.isNotEmpty) {
        await syncActiveUserToNative(empId, empName ?? empId);
      }
      await startBackgroundSync();
    }
  }
}

/// Tracks whether the app is on screen.
class _PushLifecycle with WidgetsBindingObserver {
  void attach() => WidgetsBinding.instance.addObserver(this);

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    PushNotificationService._appInForeground = state == AppLifecycleState.resumed;
    final pending = PushNotificationService._pendingEmpId;
    if (state == AppLifecycleState.resumed && pending != null && !PushNotificationService._serverPushReady) {
      PushNotificationService._pendingEmpId = null;
      PushNotificationService().registerPushToken(pending);
    }
  }
}
