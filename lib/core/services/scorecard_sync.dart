import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/konar_models.dart';
import '../../providers/ecosystem_provider.dart';
import '../../providers/konar_store.dart';
import '../../services/firebase_employee_service.dart';
import '../models/daily_scorecard_model.dart';
import '../models/monthly_scorecard_model.dart';
import 'daily_scorecard_service.dart';

/// Keeps the Targets page and the monthly scorecard showing the same
/// numbers for what they both track:
///  * sales value and sales orders come from the app (Instant Sales plus
///    leads converted without one), with the Konar targets;
///  * each sales person's sales come from their sales; scheme joinings
///    (Instant Sale > Schemes) fill one-time deposits (g), monthly scheme
///    value and each person's schemes (₹) and gold (g);
///  * reels, stories, carousels, listings and blogs are the larger of what
///    the published daily scorecards say and what the app counted from
///    finished connected to-dos (so neither page shows less than the other).
class ScorecardSync {
  ScorecardSync._();

  /// Targets-page metric -> monthly scorecard field (without Actual/Target).
  static const metricFields = <String, String>{
    'sales_value': 'totalSales',
    'sales_orders': 'salesOrders',
    'content_reels': 'instaContentReel',
    'product_reels': 'instaProductReel',
    'stories': 'instaStories',
    'carousels': 'instaCarousel',
    // (Website listings: the scorecard counts both brands together; the
    // Targets page keeps MN Jewel Park and Vadivam apart.)
    'blogs': 'googleBlogs',
  };

  /// Daily scorecard item -> monthly scorecard field (without Actual), for
  /// what finished connected to-dos count. Website listings are split by
  /// brand separately.
  static const itemFields = <String, String>{
    'instagram.contentReel': 'instaContentReel',
    'instagram.productReel': 'instaProductReel',
    'instagram.stories': 'instaStories',
    'instagram.carousel': 'instaCarousel',
    'listing.meta': 'metaListing',
    'listing.pinterest': 'osmPinterest',
    'listing.app': 'appMnListing',
    'listing.google': 'googleListing',
    'google.blog': 'googleBlogs',
    'whatsapp.stories': 'waStories',
    'whatsapp.channels': 'waChannels',
    // v1.5.46: the channel to-dos and the OTM's daily duties.
    'whatsapp.campaign': 'waCampaign',
    'instagram.campaign': 'instaCampaign',
    'mobileApp.campaign': 'appCampaign',
    'mobileApp.notification': 'appNotification',
    'google.campaign': 'googleCampaign',
    'otherSocial.snapchat': 'osmSnapchat',
    'otherSocial.shorts': 'osmShorts',
    'otherSocial.linkedin': 'osmLinkedin',
    'otherSocial.xpost': 'osmXPost',
    // v1.5.49: the AC's website campaign duty.
    'website.campaign': 'webCampaign',
  };

  /// Monthly scorecard fields the app fills (locked in its edit sheet while
  /// the app has sales for the month).
  static const salesFields = {
    'totalSalesActual',
    'salesOrdersActual',
    'gokulSales',
    'kaaviyaSales',
    'nishaSales',
    'ashaSales',
  };

  /// Monthly scorecard fields the scheme joinings fill.
  static const schemeFields = {
    'schemeConversionsActual',
    'monthlySchemeActual',
    'gokulSchemes',
    'gokulGold',
    'kaaviyaSchemes',
    'kaaviyaGold',
    'nishaSchemes',
    'nishaGold',
    'ashaSchemes',
    'ashaGold',
  };

  /// Every monthly scorecard number the app counts (sales and schemes).
  /// A number typed for one of these is kept as an extra on top of the
  /// app's count ([MonthlyScorecardModel.appExtras]), so it keeps moving.
  static final appFields = {...salesFields, ...schemeFields};

  /// Monthly scorecard performance slot -> role.
  static const slotRoles = {'gokul': 'OSH', 'kaaviya': 'OS1', 'nisha': 'OS2', 'asha': 'ECE'};

  /// Puts the app's numbers into [mo] (after the daily scorecards were
  /// applied). Returns the updated model.
  static MonthlyScorecardModel applyApp(MonthlyScorecardModel mo, KonarStore k) {
    final month = DateTime(mo.year, mo.month);
    final m = mo.toJson();
    final metrics = {for (final x in k.metricsFor(month)) x.key: x};
    final keep = {...mo.targetOverrides};
    final extras = {...mo.appExtras};
    // The app's own count of each number it fills this month.
    final appCount = <String, double>{};

    // Sales: from the app once it has any sale this month (older months keep
    // what was typed).
    String? slotPerson(String role) =>
        k.eco.allEmployees.where((x) => EcosystemProvider.workflowRoleOf(x) == role).firstOrNull?.id;
    if (k.hasSalesIn(month)) {
      appCount['totalSalesActual'] = k.salesValueIn(month).toDouble();
      appCount['salesOrdersActual'] = k.salesCountIn(month).toDouble();
      for (final e in slotRoles.entries) {
        final who = slotPerson(e.value);
        if (who == null) continue;
        final (sales, _) = k.personSales(who, month);
        appCount['${e.key}Sales'] = sales.toDouble();
      }
    }
    if (k.hasSchemesIn(month)) {
      final (grams, amount) = k.schemeTotalsIn(month);
      appCount['schemeConversionsActual'] = grams.toDouble();
      appCount['monthlySchemeActual'] = amount.toDouble();
      for (final e in slotRoles.entries) {
        final who = slotPerson(e.value);
        if (who == null) continue;
        final (g, a) = k.schemeTotalsIn(month, empId: who);
        appCount['${e.key}Schemes'] = a.toDouble();
        appCount['${e.key}Gold'] = g.toDouble();
      }
    }
    for (final e in appCount.entries) {
      final f = e.key;
      // Typed before extras existed (the whole number): from now on it is
      // what was typed beyond the app's count, so new records add to it.
      if (keep.remove(f) && !extras.containsKey(f)) {
        final extra = ((m[f] as num?) ?? 0).toDouble() - e.value;
        if (extra.abs() > 1e-9) extras[f] = extra;
      }
      final v = e.value + (extras[f] ?? 0);
      m[f] = f == 'salesOrdersActual' ? v.round().clamp(0, 1 << 31) : (v < 0 ? 0.0 : v);
    }
    if (!keep.contains('totalSalesTarget')) m['totalSalesTarget'] = (metrics['sales_value']?.target ?? 0).toDouble();
    if (!keep.contains('salesOrdersTarget')) m['salesOrdersTarget'] = (metrics['sales_orders']?.target ?? 0).toInt();

    // Channels: never less than the app counted from finished connected
    // to-dos this month.
    final counts = k.monthCounts(month);
    int c(String key) => counts[key] ?? 0;
    final app = <String, int>{
      for (final e in itemFields.entries) e.value: c(e.key),
      // Every website listing (both brands), as on the daily scorecard.
      'webMnListing': c('listing.website'),
      'webVadivamListing': c('listing.websiteVadivam'),
    };
    for (final e in app.entries) {
      final f = '${e.key}Actual';
      final now = (m[f] as num?)?.toInt() ?? 0;
      if (e.value > now) m[f] = e.value;
    }
    // Numbers typed for the month (actuals too) stay as typed.
    final typed = mo.toJson();
    for (final k in keep) {
      if (typed.containsKey(k)) m[k] = typed[k];
    }
    final out = MonthlyScorecardModel.fromJson(m);
    out.targetOverrides
      ..clear()
      ..addAll(keep);
    out.appExtras
      ..clear()
      ..addAll(extras);
    return out;
  }

  /// The Targets page's metrics with the monthly scorecard's numbers for the
  /// items both show: the actual is the scorecard's (which already includes
  /// the app's count), the target is the scorecard's when one is set.
  static List<KonarMetric> overlay(List<KonarMetric> metrics, MonthlyScorecardModel? mo) {
    if (mo == null) return metrics;
    final m = mo.toJson();
    return [
      for (final x in metrics)
        if (metricFields[x.key] case final f?)
          KonarMetric(
            key: x.key,
            area: x.area,
            label: x.label,
            target: ((m['${f}Target'] as num?) ?? 0) > 0 ? (m['${f}Target'] as num) : x.target,
            actual: ((m['${f}Actual'] as num?) ?? 0) > x.actual ? (m['${f}Actual'] as num) : x.actual,
            unit: x.unit,
            lowerIsBetter: x.lowerIsBetter,
            hasData: x.hasData,
          )
        else
          x,
    ];
  }

  /// The stored monthly scorecard (server first, then this phone), or a new
  /// one.
  static Future<MonthlyScorecardModel> loadStored(int year, int month) async {
    final key = 'monthly_scorecard_${year}_$month';
    if (FirebaseEmployeeService.isFirebaseAvailable) {
      try {
        final doc = await FirebaseFirestore.instance.collection('monthly_scorecards').doc('${year}_$month').get();
        if (doc.exists && doc.data() != null) {
          final mo = MonthlyScorecardModel.fromJson(doc.data()!);
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(key, jsonEncode(mo.toJson()));
          return mo;
        }
      } catch (e) {
        debugPrint('Monthly scorecard load: $e');
      }
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final s = prefs.getString(key);
      if (s != null) return MonthlyScorecardModel.fromJson(jsonDecode(s) as Map<String, dynamic>);
    } catch (_) {}
    return MonthlyScorecardModel(month: month, year: year);
  }

  /// The month as the monthly scorecard shows it: stored numbers, the
  /// published daily scorecards and the app's counts.
  static Future<MonthlyScorecardModel> load(int year, int month, KonarStore k) async =>
      applyApp(await loadWithDays(year, month), k);

  /// The stored month with the published daily scorecards applied, before
  /// the app's counts: pass it to [applyApp] on every rebuild so the numbers
  /// follow new sales and finished to-dos at once.
  static Future<MonthlyScorecardModel> loadWithDays(int year, int month) async => (await loadMonth(year, month)).$1;

  /// [loadWithDays] and the published daily scorecards it used.
  static Future<(MonthlyScorecardModel, List<DailyScorecardModel>)> loadMonth(int year, int month) async {
    final mo = await loadStored(year, month);
    final days = await DailyScorecardService.publishedForMonth(year, month);
    DailyScorecardService.applyToMonthly(mo, days);
    return (mo, days);
  }

  /// The four sales numbers at the top of the monthly scorecard (field ->
  /// title), each with its own breakdown page.
  static const salesBreakdowns = {
    'totalSales': 'Total Sales and Order',
    'salesOrders': 'Sales Order',
    'schemeConversions': 'Scheme Conversions',
    'monthlyScheme': 'Monthly Scheme',
  };

  /// The daily scorecard item ("channel.item") a monthly field adds up, or
  /// null when the month has no daily item for it.
  static String? channelItemOf(String field) {
    if (field == 'webMnListing') return 'listing.website';
    for (final e in itemFields.entries) {
      if (e.value == field) return e.key;
    }
    return null;
  }

  /// Whether a monthly scorecard number has a breakdown page.
  static bool hasBreakdown(String field) => salesBreakdowns.containsKey(field) || channelItemOf(field) != null;

  /// The Targets metrics for [month] exactly as the Targets page and the
  /// monthly scorecard show them ([withDays] from [loadWithDays]; null while
  /// it loads: the app's own counts).
  static List<KonarMetric> metrics(KonarStore k, DateTime month, MonthlyScorecardModel? withDays) =>
      overlay(k.metricsFor(month), withDays == null ? null : applyApp(withDays, k));
}
