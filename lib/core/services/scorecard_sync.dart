import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/konar_models.dart';
import '../../providers/ecosystem_provider.dart';
import '../../providers/konar_store.dart';
import '../../services/firebase_employee_service.dart';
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
    'listings_mn': 'webMnListing',
    'listings_vadivam': 'webVadivamListing',
    'blogs': 'googleBlogs',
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

  /// Monthly scorecard performance slot -> role.
  static const slotRoles = {'gokul': 'OSH', 'kaaviya': 'OS1', 'nisha': 'OS2', 'asha': 'ECE'};

  /// Puts the app's numbers into [mo] (after the daily scorecards were
  /// applied). Returns the updated model.
  static MonthlyScorecardModel applyApp(MonthlyScorecardModel mo, KonarStore k) {
    final month = DateTime(mo.year, mo.month);
    final m = mo.toJson();
    final metrics = {for (final x in k.metricsFor(month)) x.key: x};
    final keep = mo.targetOverrides;

    // Sales: from the app once it has any sale this month (older months keep
    // what was typed).
    String? slotPerson(String role) =>
        k.eco.allEmployees.where((x) => EcosystemProvider.workflowRoleOf(x) == role).firstOrNull?.id;
    if (k.hasSalesIn(month)) {
      m['totalSalesActual'] = k.salesValueIn(month).toDouble();
      m['salesOrdersActual'] = k.salesCountIn(month);
      for (final e in slotRoles.entries) {
        final who = slotPerson(e.value);
        if (who == null) continue;
        final (sales, _) = k.personSales(who, month);
        m['${e.key}Sales'] = sales.toDouble();
      }
    }
    if (k.hasSchemesIn(month)) {
      final (grams, amount) = k.schemeTotalsIn(month);
      m['schemeConversionsActual'] = grams.toDouble();
      m['monthlySchemeActual'] = amount.toDouble();
      for (final e in slotRoles.entries) {
        final who = slotPerson(e.value);
        if (who == null) continue;
        final (g, a) = k.schemeTotalsIn(month, empId: who);
        m['${e.key}Schemes'] = a.toDouble();
        m['${e.key}Gold'] = g.toDouble();
      }
    }
    if (!keep.contains('totalSalesTarget')) m['totalSalesTarget'] = (metrics['sales_value']?.target ?? 0).toDouble();
    if (!keep.contains('salesOrdersTarget')) m['salesOrdersTarget'] = (metrics['sales_orders']?.target ?? 0).toInt();

    // Channels: never less than the app counted.
    for (final e in metricFields.entries) {
      if (e.key == 'sales_value' || e.key == 'sales_orders') continue;
      final app = metrics[e.key]?.actual.toInt() ?? 0;
      final f = '${e.value}Actual';
      final now = (m[f] as num?)?.toInt() ?? 0;
      if (app > now) m[f] = app;
    }
    final out = MonthlyScorecardModel.fromJson(m);
    out.targetOverrides
      ..clear()
      ..addAll(keep);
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
  static Future<MonthlyScorecardModel> load(int year, int month, KonarStore k) async {
    final mo = await loadStored(year, month);
    final days = await DailyScorecardService.publishedForMonth(year, month);
    DailyScorecardService.applyToMonthly(mo, days);
    return applyApp(mo, k);
  }
}
