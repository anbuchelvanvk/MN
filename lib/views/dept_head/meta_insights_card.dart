import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/models/monthly_scorecard_model.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/pillar_kit.dart';
import '../../services/firebase_employee_service.dart';

/// What Instagram and Meta ads themselves say about a month (the server's
/// functions/meta_insights.js reads them every 4 hours).
class MetaInsights {
  final Map<String, dynamic> data;
  const MetaInsights(this.data);

  static Future<MetaInsights?> load(int year, int month) async {
    if (!FirebaseEmployeeService.isFirebaseAvailable) return null;
    try {
      final doc = await FirebaseFirestore.instance
          .collection('meta_insights')
          .doc('${year}_$month')
          .get()
          .timeout(const Duration(seconds: 10));
      final d = doc.data();
      return d == null ? null : MetaInsights(d);
    } catch (e) {
      debugPrint('Meta insights: $e');
      return null;
    }
  }

  Map? _part(String key) => data[key] as Map?;
  bool hasBrand(String brand) => _part(brand) != null;
  bool get hasAds => _part('ads') != null;

  /// A brand's number ('mn' or 'vadivam'); null when it was never read.
  num? of(String brand, String what) {
    final p = _part(brand);
    if (p == null) return null;
    if (what == 'stories') return (p['stories'] as Map?)?.length ?? 0;
    return p[what] as num?;
  }

  /// Both brands together; null when neither was read.
  num? total(String what) {
    final a = of('mn', what), b = of('vadivam', what);
    return a == null && b == null ? null : (a ?? 0) + (b ?? 0);
  }

  num ads(String what) => (_part('ads')?[what] as num?) ?? 0;

  List<({String name, num spend, bool running})> get campaigns => [
    for (final c in (_part('ads')?['campaigns'] as List?) ?? const [])
      if (c is Map) (name: '${c['name'] ?? ''}', spend: (c['spend'] as num?) ?? 0, running: c['running'] == true),
  ];

  /// The oldest of the parts' times: every number is at least this fresh.
  DateTime? get updatedAt {
    final at = [
      for (final k in const ['mn', 'vadivam', 'ads'])
        if (DateTime.tryParse('${_part(k)?['updatedAt']}') case final d?) d.toLocal(),
    ]..sort();
    return at.firstOrNull;
  }

  bool get lastReadFailed => (data['errors'] as Map?)?.isNotEmpty ?? false;
}

/// The month from Instagram and Meta ads, beside the team's own counts. It
/// only shows: nothing here changes a number on the scorecard.
class MetaInsightsCard extends StatelessWidget {
  final MetaInsights insights;
  final MonthlyScorecardModel model;
  const MetaInsightsCard({super.key, required this.insights, required this.model});

  static final _in = NumberFormat.decimalPattern('en_IN');
  static String _n(num? v) => v == null ? '–' : _in.format(v);
  static String _rupees(num v) => '₹${_in.format(v.round())}';

  @override
  Widget build(BuildContext context) {
    final at = insights.updatedAt;
    final campaigns = insights.campaigns;
    final running = campaigns.where((c) => c.running).length;
    TableRow row(String label, String what, {num? team}) => TableRow(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Text(label, style: kitBody(13)),
        ),
        for (final v in [
          _n(insights.of('mn', what)),
          _n(insights.of('vadivam', what)),
          if (team == null) '' else _n(team),
        ])
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
            child: Text(v, textAlign: TextAlign.right, style: kitTitle(13.5)),
          ),
      ],
    );

    return KitCard(
      key: const Key('meta_insights'),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('From Instagram and Meta ads', style: kitTitle(15)),
          const SizedBox(height: 2),
          Text(
            [
              if (at != null) 'Read ${DateFormat('d MMM, h:mm a').format(at)}',
              if (insights.lastReadFailed) 'some of it could not be read last time',
            ].join(' · '),
            key: const Key('meta_updated'),
            style: kitBody(12),
          ),
          if (insights.hasBrand('mn') || insights.hasBrand('vadivam')) ...[
            const SizedBox(height: 8),
            Table(
              columnWidths: const {
                0: FlexColumnWidth(1.7),
                1: FlexColumnWidth(1.15),
                2: FlexColumnWidth(),
                3: FlexColumnWidth(1.1),
              },
              defaultVerticalAlignment: TableCellVerticalAlignment.middle,
              children: [
                TableRow(
                  children: [
                    const SizedBox.shrink(),
                    for (final h in const ['MN Jewel Park', 'Vadivam', 'Team\'s count'])
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
                        child: Text(h, textAlign: TextAlign.right, style: kitBody(11.5)),
                      ),
                  ],
                ),
                // Instagram does not say content or product: the team's two
                // together.
                row('Reels', 'reels', team: model.instaContentReelActual + model.instaProductReelActual),
                row('Carousels', 'carousels', team: model.instaCarouselActual),
                row('Stories', 'stories', team: model.instaStoriesActual),
                row('Single photos', 'photos'),
                if ((insights.total('videos') ?? 0) > 0) row('Other videos', 'videos'),
                row('New followers', 'newFollowers'),
                row('Unfollowed', 'lostFollowers'),
                if (insights.total('followers') != null) row('Total followers', 'followers'),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Instagram does not mark reels as content or product, so the team\'s count is both together.'
              '${model.year == 2026 && model.month == 12 ? ' Stories are counted only from 30 December: Instagram does not keep older ones.' : ''}',
              key: const Key('meta_note'),
              style: kitBody(12),
            ),
          ],
          if (insights.hasAds) ...[
            const Divider(height: 22),
            Text('Ads', style: kitTitle(14)),
            const SizedBox(height: 4),
            Text(
              'Spent ${_rupees(insights.ads('spend'))} · reached ${_n(insights.ads('reach'))} people · '
              '${_n(insights.ads('clicks'))} clicks',
              key: const Key('meta_ads'),
              style: kitBody(13),
            ),
            if (campaigns.isNotEmpty)
              Theme(
                data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  key: const Key('meta_campaigns'),
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: const EdgeInsets.only(bottom: 4),
                  title: Text(
                    '${campaigns.length} campaign${campaigns.length == 1 ? '' : 's'} this month'
                    '${running > 0 ? ' · $running running now' : ''}',
                    style: kitTitle(13),
                  ),
                  children: [
                    for (final c in campaigns)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: Row(
                          children: [
                            Expanded(child: Text(c.name, style: kitBody(13))),
                            if (c.running) ...[const SizedBox(width: 6), const KitPill('Running', AppColors.primary)],
                            const SizedBox(width: 8),
                            Text(_rupees(c.spend), style: kitTitle(13)),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}
