import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../services/firebase_employee_service.dart';
import '../models/daily_scorecard_model.dart';
import '../models/monthly_scorecard_model.dart';

/// Stores daily scorecards in Firestore (daily_scorecards/{yyyy-mm-dd}) with a
/// local copy, and rolls published days up into the monthly scorecard.
class DailyScorecardService {
  DailyScorecardService._();

  static const collection = 'daily_scorecards';
  static String _key(String id) => 'daily_scorecard_$id';

  static Future<DailyScorecardModel> load(DateTime date) async {
    final id = DailyScorecardModel.idFor(date);
    if (FirebaseEmployeeService.isFirebaseAvailable) {
      try {
        // Bad signal: fall back to this phone's copy after 10 s instead of
        // leaving the screen loading.
        final doc = await FirebaseFirestore.instance.collection(collection).doc(id).get().timeout(const Duration(seconds: 10));
        if (doc.exists && doc.data() != null) {
          final m = DailyScorecardModel.fromJson(doc.data()!);
          await _cache(m);
          return m;
        }
      } catch (e) {
        debugPrint('Load daily scorecard: $e');
      }
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key(id));
      if (raw != null) return DailyScorecardModel.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {}
    return DailyScorecardModel.blank(date);
  }

  static Future<void> _cache(DailyScorecardModel m) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key(m.id), jsonEncode(m.toJson()));
    } catch (_) {}
  }

  /// Saves a draft or the published scorecard. Returns false if it could
  /// only be saved on this phone.
  static Future<bool> save(DailyScorecardModel m) async {
    await _cache(m);
    if (!FirebaseEmployeeService.isFirebaseAvailable) return false;
    try {
      // Merged, so the day's sales the server records (`sales`) stay.
      await FirebaseFirestore.instance.collection(collection).doc(m.id).set(m.toJson(), SetOptions(merge: true));
      return true;
    } catch (e) {
      debugPrint('Save daily scorecard: $e');
      return false;
    }
  }

  /// Published days of a month (drafts never count).
  static Future<List<DailyScorecardModel>> publishedForMonth(int year, int month) async =>
      [for (final d in await daysForMonth(year, month) ?? const <DailyScorecardModel>[]) if (d.isPublished) d];

  /// Every stored day of a month, drafts too: the server's, so every phone
  /// adds up the same days; this phone's copies only when the server cannot
  /// be reached (null when there are none).
  static Future<List<DailyScorecardModel>?> daysForMonth(int year, int month) async {
    List<DailyScorecardModel> sorted(Iterable<DailyScorecardModel> l) =>
        l.toList()..sort((a, b) => a.date.compareTo(b.date));
    if (FirebaseEmployeeService.isFirebaseAvailable) {
      try {
        final snap = await FirebaseFirestore.instance
            .collection(collection)
            .where('year', isEqualTo: year)
            .where('month', isEqualTo: month)
            .get()
            .timeout(const Duration(seconds: 10));
        // An empty answer from the phone's own copy means it is offline.
        if (snap.docs.isNotEmpty || !snap.metadata.isFromCache) {
          return sorted(snap.docs.map((d) => DailyScorecardModel.fromJson(d.data())));
        }
      } catch (e) {
        debugPrint('Load month of daily scorecards: $e');
      }
    }
    final days = <DailyScorecardModel>[];
    try {
      final prefs = await SharedPreferences.getInstance();
      final start = 'daily_scorecard_$year-${month.toString().padLeft(2, '0')}';
      for (final k in prefs.getKeys().where((k) => k.startsWith(start))) {
        days.add(DailyScorecardModel.fromJson(jsonDecode(prefs.getString(k)!) as Map<String, dynamic>));
      }
    } catch (_) {}
    return days.isEmpty ? null : sorted(days);
  }

  /// Fills the monthly scorecard's channel numbers from its days: actual =
  /// each published day's count plus what the app counted on days not
  /// published yet, target = the targets of those same days. A target the
  /// team lead typed in for the month (see
  /// [MonthlyScorecardModel.targetOverrides]) is kept as typed. With no day
  /// to add up, the stored monthly numbers are left as they are.
  /// (ScorecardSync.applyApp then adds what this phone knows is finished and
  /// what was typed for the month.)
  static void applyToMonthly(MonthlyScorecardModel mo, List<DailyScorecardModel>? all) {
    mo.days = all;
    final days = [for (final d in all ?? const <DailyScorecardModel>[]) if (d.inMonth) d];
    if (days.isEmpty) return;
    int done(String c, String i) =>
        days.fold(0, (s, d) => s + ((d.isPublished ? d.item(c, i)?.count : d.item(c, i)?.auto) ?? 0));
    int target(String c, String i) => days.fold(0, (s, d) {
          final x = d.item(c, i);
          return s + (x != null && x.asked ? x.target : 0);
        });
    final keep = mo.targetOverrides;

    void sync(String field, String c, String i, void Function(int) setActual, void Function(int) setTarget) {
      // A number typed for the month stays as typed.
      if (!keep.contains('${field}Actual')) setActual(done(c, i));
      if (!keep.contains('${field}Target')) setTarget(target(c, i));
    }

    sync('instaContentReel', 'instagram', 'contentReel', (v) => mo.instaContentReelActual = v, (v) => mo.instaContentReelTarget = v);
    sync('instaProductReel', 'instagram', 'productReel', (v) => mo.instaProductReelActual = v, (v) => mo.instaProductReelTarget = v);
    sync('instaStories', 'instagram', 'stories', (v) => mo.instaStoriesActual = v, (v) => mo.instaStoriesTarget = v);
    sync('instaCarousel', 'instagram', 'carousel', (v) => mo.instaCarouselActual = v, (v) => mo.instaCarouselTarget = v);
    sync('instaCampaign', 'instagram', 'campaign', (v) => mo.instaCampaignActual = v, (v) => mo.instaCampaignTarget = v);

    sync('webMnListing', 'listing', 'website', (v) => mo.webMnListingActual = v, (v) => mo.webMnListingTarget = v);
    sync('metaListing', 'listing', 'meta', (v) => mo.metaListingActual = v, (v) => mo.metaListingTarget = v);
    sync('osmPinterest', 'listing', 'pinterest', (v) => mo.osmPinterestActual = v, (v) => mo.osmPinterestTarget = v);
    sync('appMnListing', 'listing', 'app', (v) => mo.appMnListingActual = v, (v) => mo.appMnListingTarget = v);
    sync('googleListing', 'listing', 'google', (v) => mo.googleListingActual = v, (v) => mo.googleListingTarget = v);

    sync('webCampaign', 'website', 'campaign', (v) => mo.webCampaignActual = v, (v) => mo.webCampaignTarget = v);

    sync('waStories', 'whatsapp', 'stories', (v) => mo.waStoriesActual = v, (v) => mo.waStoriesTarget = v);
    sync('waChannels', 'whatsapp', 'channels', (v) => mo.waChannelsActual = v, (v) => mo.waChannelsTarget = v);
    sync('waCampaign', 'whatsapp', 'campaign', (v) => mo.waCampaignActual = v, (v) => mo.waCampaignTarget = v);

    sync('appCampaign', 'mobileApp', 'campaign', (v) => mo.appCampaignActual = v, (v) => mo.appCampaignTarget = v);
    sync('appNotification', 'mobileApp', 'notification', (v) => mo.appNotificationActual = v, (v) => mo.appNotificationTarget = v);

    // Blogs: 2 a week, 8 for the month (not the sum of the days' targets).
    sync('googleBlogs', 'google', 'blog', (v) => mo.googleBlogsActual = v,
        (_) => mo.googleBlogsTarget = DailyScorecardModel.monthlyBlogTarget);
    sync('googleCampaign', 'google', 'campaign', (v) => mo.googleCampaignActual = v, (v) => mo.googleCampaignTarget = v);

    sync('osmSnapchat', 'otherSocial', 'snapchat', (v) => mo.osmSnapchatActual = v, (v) => mo.osmSnapchatTarget = v);
    sync('osmShorts', 'otherSocial', 'shorts', (v) => mo.osmShortsActual = v, (v) => mo.osmShortsTarget = v);
    sync('osmLinkedin', 'otherSocial', 'linkedin', (v) => mo.osmLinkedinActual = v, (v) => mo.osmLinkedinTarget = v);
    sync('osmXPost', 'otherSocial', 'xpost', (v) => mo.osmXPostActual = v, (v) => mo.osmXPostTarget = v);

    final published = days.where((d) => d.isPublished).toList();
    if (published.isEmpty) return;
    final responses = published.fold(0, (s, d) => s + d.feedbackResponses);
    if (!keep.contains('designResponse')) mo.designResponse = responses;
    if (!keep.contains('designFeedbackRating')) {
      // Each response counts once; a day without any does not pull the
      // rating up or down.
      mo.designFeedbackRating = responses > 0
          ? (published.fold(0, (s, d) => s + d.feedbackRating * d.feedbackResponses) / responses).round()
          : (published.fold(0, (s, d) => s + d.feedbackRating) / published.length).round();
    }
  }
}
