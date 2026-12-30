import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_version.dart';
import '../theme/app_colors.dart';

/// Where this copy of the app came from, set when building:
///   ''         the APK from the website (default)
///   'play'     Google Play  (flutter build appbundle --dart-define=STORE=play)
///   'appstore' Apple's App Store / TestFlight
/// A store copy must only ever be updated by its store, never by a download.
const String appStore = String.fromEnvironment('STORE');

/// This app's Google Play page.
const playStoreUrl = 'https://play.google.com/store/apps/details?id=com.mnjewelpark.mn_family_app';

/// The newest released version, from app_settings/release:
///   { latest: "1.5.42", apkUrl: "https://.../MN-Family.apk", iosUrl: "https://apps.apple.com/..." }
/// (set with tools/publish_release.mjs). The app is sent to phones by hand,
/// so without this nobody on an old version knew a fix was out.
class ReleaseInfo {
  final String latest;
  final String apkUrl;

  /// The App Store or TestFlight page; empty until the iPhone app is listed.
  final String iosUrl;
  const ReleaseInfo(this.latest, this.apkUrl, {this.iosUrl = ''});

  static ReleaseInfo? fromMap(Map<String, dynamic>? m) {
    final latest = '${m?['latest'] ?? ''}'.trim();
    if (latest.isEmpty) return null;
    return ReleaseInfo(latest, '${m?['apkUrl'] ?? ''}'.trim(), iosUrl: '${m?['iosUrl'] ?? ''}'.trim());
  }

  bool get isNewer => compareVersions(appVersion, latest) < 0;

  /// Where the Update button goes on a phone, or null for no update bar:
  ///  - iPhone: the App Store page (never the Android download);
  ///  - Android from Google Play: its Play page (Play forbids other updates);
  ///  - Android from the website: the APK download.
  Uri? updateUri({required TargetPlatform platform, String store = appStore}) {
    String url;
    if (platform == TargetPlatform.iOS) {
      url = iosUrl;
    } else if (platform == TargetPlatform.android) {
      url = store == 'play' ? playStoreUrl : (store.isEmpty ? apkUrl : '');
    } else {
      url = '';
    }
    final uri = url.isEmpty ? null : Uri.tryParse(url);
    return (uri != null && uri.hasScheme) ? uri : null;
  }
}

/// A slim bar above the screen when a newer version is out. Phone: opens the
/// store page or the download (see [ReleaseInfo.updateUri]). Web: reloads
/// (the web app updates itself on reload).
class AppUpdateBanner extends StatefulWidget {
  /// Replaced in tests (no Firebase there).
  @visibleForTesting
  static Stream<ReleaseInfo?>? debugStream;

  /// The screens under the bar.
  final Widget child;

  const AppUpdateBanner({super.key, required this.child});

  @override
  State<AppUpdateBanner> createState() => _AppUpdateBannerState();
}

class _AppUpdateBannerState extends State<AppUpdateBanner> {
  StreamSubscription<ReleaseInfo?>? _sub;
  ReleaseInfo? _info;
  bool _hidden = false;

  @override
  void initState() {
    super.initState();
    Stream<ReleaseInfo?>? stream = AppUpdateBanner.debugStream;
    if (stream == null) {
      try {
        stream = FirebaseFirestore.instance
            .collection('app_settings')
            .doc('release')
            .snapshots()
            .map((s) => ReleaseInfo.fromMap(s.data()));
      } catch (_) {
        stream = null; // no Firebase (tests, first start offline)
      }
    }
    _sub = stream?.listen((i) async {
      if (kIsWeb && i != null && i.isNewer) {
        // Already reloaded once for this version and still behind: the site
        // is not updated yet, so a Reload bar would loop. Stay quiet.
        try {
          final prefs = await SharedPreferences.getInstance();
          if (prefs.getString(_reloadedForKey) == i.latest) i = null;
        } catch (_) {}
      }
      if (mounted) setState(() => _info = i);
    }, onError: (_) {});
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  static const _reloadedForKey = 'update_reloaded_for';

  Future<void> _update() async {
    final info = _info!;
    if (kIsWeb) {
      // The web app is always the newest on the server: a reload picks it up.
      // Remember which version this reload was for: if the site is not on it
      // yet, the bar must not come back after every reload.
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_reloadedForKey, info.latest);
      } catch (_) {}
      await launchUrl(Uri.base, webOnlyWindowName: '_self');
      return;
    }
    final uri = info.updateUri(platform: defaultTargetPlatform);
    if (uri == null) return;
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open the update. Ask HR for the new app.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final info = _info;
    if (_hidden || info == null || !info.isNewer) return widget.child;
    // A phone with nowhere to update from (an iPhone before the App Store
    // page is set) gets no bar.
    if (!kIsWeb && info.updateUri(platform: defaultTargetPlatform) == null) return widget.child;
    return Column(
      children: [
        _bar(info),
        Expanded(child: MediaQuery.removePadding(context: context, removeTop: true, child: widget.child)),
      ],
    );
  }

  Widget _bar(ReleaseInfo info) {
    return Material(
      color: AppColors.magentaPrimary,
      child: SafeArea(
        bottom: false,
        child: Semantics(
          liveRegion: true,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 4, 6),
            child: Row(
              children: [
                const Icon(Icons.system_update_rounded, color: Colors.white, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Version ${info.latest} is ready (you have $appVersion).',
                    style: GoogleFonts.outfit(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ),
                TextButton(
                  key: const Key('update_now'),
                  onPressed: _update,
                  style: TextButton.styleFrom(foregroundColor: Colors.white, minimumSize: const Size(48, 40)),
                  child: Text(kIsWeb ? 'Reload' : 'Update',
                      style: GoogleFonts.outfit(fontWeight: FontWeight.w800, fontSize: 13)),
                ),
                IconButton(
                  tooltip: 'Hide for now',
                  onPressed: () => setState(() => _hidden = true),
                  icon: const Icon(Icons.close_rounded, color: Colors.white, size: 20),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "What's new" once after each update (the notes are inside the app, so it
/// works offline).
class WhatsNewSheet {
  static const _key = 'whats_new_seen_version';

  /// Called at app start, before anyone signs in. This setting is new in
  /// 1.5.42, so phones that had an older version have no value yet, just like
  /// a fresh install. A login saved from before this start tells them apart:
  /// that phone was updated (show the notes); otherwise it is a fresh install
  /// (stay quiet).
  static Future<void> noteStartup({required bool hadSavedLogin}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getString(_key) != null) return;
      await prefs.setString(_key, hadSavedLogin ? '0.0.0' : appVersion);
    } catch (_) {}
  }

  static Future<void> showIfNeeded(BuildContext context) async {
    final prefs = await SharedPreferences.getInstance();
    final seen = prefs.getString(_key);
    await prefs.setString(_key, appVersion);
    // A fresh install has nothing "new" to compare with: stay quiet.
    if (seen == null || seen == appVersion || releaseNotes.isEmpty) return;
    if (!context.mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: AppColors.pureWhite,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 0, 22, 18),
          child: Column(
            key: const Key('whats_new'),
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text("What's new in $appVersion",
                  style: GoogleFonts.outfit(fontSize: 19, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
              const SizedBox(height: 12),
              // Many notes or large text: they scroll, the button stays.
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      for (final n in releaseNotes)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Padding(
                                padding: EdgeInsets.only(top: 2),
                                child: Icon(Icons.check_circle_rounded, size: 18, color: AppColors.magentaPrimary),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(n,
                                    style: GoogleFonts.outfit(fontSize: 14, height: 1.35, color: AppColors.textPrimary)),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 6),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: AppColors.magentaPrimary),
                  onPressed: () => Navigator.pop(ctx),
                  child: Text('Got it', style: GoogleFonts.outfit(fontSize: 15, fontWeight: FontWeight.w700)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
