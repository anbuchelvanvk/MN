import 'dart:async';
import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/mn_app_bar.dart';
import '../../core/widgets/pillar_kit.dart';
import '../../providers/ecosystem_provider.dart';
import '../../services/firebase_employee_service.dart';

final _in = NumberFormat.decimalPattern('en_IN');
String _n(Object? v) => _in.format(((v as num?) ?? 0).round());
String _rs(Object? v) => '₹${_n(v)}';

/// Small amounts (a click costs paise) keep their paise.
String _rsExact(Object? v) => '₹${((v as num?) ?? 0).toStringAsFixed(2)}';
num _num(Object? v) => (v as num?) ?? 0;
List<Map> _list(Object? v) => [
      for (final x in (v as List?) ?? const [])
        if (x is Map) x,
    ];
String _day(Object? iso, [String as = 'd MMM']) {
  final d = DateTime.tryParse('${iso ?? ''}');
  return d == null ? '' : DateFormat(as).format(d.toLocal());
}

Future<void> _openLink(BuildContext context, String link) async {
  final uri = Uri.tryParse(link);
  var ok = false;
  if (uri != null && (uri.scheme == 'https' || uri.scheme == 'http')) {
    try {
      ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }
  if (!ok && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not open the link.')));
  }
}

/// Everything about the Instagram accounts and Meta ads, for the CEO and the
/// OTM. The server reads Meta every 4 hours (functions/meta_analysis.js).
class MetaAnalysisScreen extends StatefulWidget {
  /// Tests give the month's data here instead of Firestore.
  final Map<String, dynamic>? sample;
  const MetaAnalysisScreen({super.key, this.sample});

  @override
  State<MetaAnalysisScreen> createState() => _MetaAnalysisScreenState();
}

class _MetaAnalysisScreenState extends State<MetaAnalysisScreen> {
  static const _tabs = ['Overview', 'Ads', 'MN Jewel Park', 'Vadivam'];
  final DateTime _now = DateTime.now();
  late DateTime _month = DateTime(_now.year, _now.month);
  int _tab = 0;
  Map<String, dynamic>? _data;
  bool _loading = true;
  bool _refreshing = false;
  StreamSubscription? _sub;
  final _scroll = ScrollController();

  bool get _isNow => _month.year == _now.year && _month.month == _now.month;
  bool get _isOldest => !_month.isAfter(DateTime(_now.year, _now.month - 5));

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void dispose() {
    _sub?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  void _listen() {
    _sub?.cancel();
    _data = widget.sample;
    _loading = false;
    if (widget.sample != null || !FirebaseEmployeeService.isFirebaseAvailable) return;
    if (!context.read<EcosystemProvider>().canSeeMetaAnalysis) return;
    _loading = true;
    _sub =
        FirebaseFirestore.instance.collection('meta_analysis').doc('${_month.year}_${_month.month}').snapshots().listen(
      (doc) {
        if (!mounted) return;
        setState(() {
          _data = doc.data();
          _loading = false;
        });
      },
      onError: (Object e) {
        debugPrint('Meta analysis: $e');
        if (mounted) setState(() => _loading = false);
      },
    );
  }

  void _go(int by) => setState(() {
        _month = DateTime(_month.year, _month.month + by);
        _listen();
      });

  /// Another tab starts at its top.
  void _open(int tab) {
    setState(() => _tab = tab);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Future<void> _refresh() async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    var said = 'Could not read Meta now. The last numbers are shown.';
    try {
      final r = await FirebaseFunctions.instanceFor(region: 'asia-south1')
          .httpsCallable('refreshMetaAnalysis', options: HttpsCallableOptions(timeout: const Duration(minutes: 2)))
          .call<Map<String, dynamic>>();
      said = r.data['fresh'] == true ? 'Already up to date (read less than 5 minutes ago).' : 'Updated from Meta.';
    } catch (e) {
      debugPrint('Meta refresh: $e');
    }
    if (!mounted) return;
    setState(() => _refreshing = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(said)));
  }

  @override
  Widget build(BuildContext context) {
    if (!context.watch<EcosystemProvider>().canSeeMetaAnalysis) {
      return Scaffold(
        key: const Key('meta_gate'),
        backgroundColor: AppColors.canvas,
        appBar: const MnAppBar(title: 'Meta Analysis'),
        body: const Padding(
          padding: EdgeInsets.all(20),
          child: KitEmptyState(
            icon: Icons.lock_outline_rounded,
            title: 'For the CEO and the OTM',
            message: 'Accounts, posts and ad spend are shown to them only.',
          ),
        ),
      );
    }
    final d = _data;
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: MnAppBar(
        title: 'Meta Analysis',
        subtitle: 'Instagram, Facebook and Meta ads',
        actions: [
          if (_isNow)
            _refreshing
                ? const Padding(
                    padding: EdgeInsets.all(10),
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    ),
                  )
                : MnGlassIconButton(
                    key: const Key('meta_refresh'),
                    icon: Icons.refresh_rounded,
                    tooltip: 'Read Meta now',
                    onTap: _refresh,
                  ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: ListView(
            // Not a PageStorageKey: the cards inside would read this list's
            // saved scroll position as their own open/closed state and break.
            key: const Key('meta_list'),
            controller: _scroll,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            children: [
              _monthBar(),
              const SizedBox(height: 10),
              KitChoiceChips(
                labels: _tabs,
                selected: _tab,
                onSelected: _open,
              ),
              const SizedBox(height: 14),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.all(40),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (d == null)
                KitEmptyState(
                  icon: Icons.insights_rounded,
                  title: 'Nothing read for ${DateFormat('MMMM y').format(_month)} yet',
                  message: _isNow
                      ? 'Tap the refresh button to read Meta now.'
                      : 'Earlier months come in one at a time, every 4 hours.',
                )
              else
                ..._body(d),
            ],
          ),
        ),
      ),
    );
  }

  Widget _monthBar() {
    final at = _data?['checkedAt'];
    return Row(
      children: [
        IconButton(
          key: const Key('meta_prev'),
          tooltip: 'Earlier month',
          onPressed: _isOldest ? null : () => _go(-1),
          icon: const Icon(Icons.chevron_left_rounded),
        ),
        Expanded(
          child: Column(
            children: [
              Text(DateFormat('MMMM y').format(_month), style: kitTitle(16)),
              if (at != null) Text('Read ${_day(at, 'd MMM, h:mm a')}', style: kitBody(12)),
            ],
          ),
        ),
        IconButton(
          key: const Key('meta_next'),
          tooltip: 'Later month',
          onPressed: _isNow ? null : () => _go(1),
          icon: const Icon(Icons.chevron_right_rounded),
        ),
      ],
    );
  }

  List<Widget> _body(Map<String, dynamic> d) {
    final errors = (d['errors'] as Map?) ?? const {};
    final ads = d['ads'] as Map?;
    final mn = d['mn'] as Map?;
    final vadivam = d['vadivam'] as Map?;
    return [
      if (errors.isNotEmpty) ...[
        const _Notice(
          key: Key('meta_errors'),
          icon: Icons.sync_problem_rounded,
          color: Color(0xFFB45309),
          title: 'Some of it could not be read last time',
          text: 'The numbers from the time before are shown for that part.',
        ),
        const SizedBox(height: 12),
      ],
      ...switch (_tab) {
        0 => _overview(ads, mn, vadivam),
        1 => ads == null ? [_missing('the ad account')] : _AdsView.of(context, ads, isNow: _isNow, month: _month),
        2 => mn == null ? [_missing('MN Jewel Park')] : _account(mn),
        _ => vadivam == null ? [_missing('Vadivam')] : _account(vadivam),
      },
    ];
  }

  Widget _missing(String what) => KitEmptyState(
        icon: Icons.cloud_off_rounded,
        title: 'Nothing from $what yet',
        message: 'It will show here once Meta lets it be read.',
      );

  List<Widget> _overview(Map? ads, Map? mn, Map? vadivam) {
    final campaigns = _list(ads?['campaigns']);
    final running = campaigns.where((c) => c['state'] == 'running').toList();
    final t = (ads?['totals'] as Map?) ?? const {};
    return [
      if (ads != null) ..._AdsView.accountNotice(ads, isNow: _isNow),
      if (ads != null) ...[
        const KitSectionHeader('Ads'),
        const SizedBox(height: 10),
        _Stats([
          (_rs(t['spend']), 'Spent this month'),
          if (_isNow) (_rs((ads['today'] as Map?)?['spend']), 'Spent today'),
          (_n(t['reach']), 'People reached'),
          (_n(t['clicks']), 'Clicks'),
        ]),
        const SizedBox(height: 18),
      ],
      for (final (name, a, tab) in [('MN Jewel Park', mn, 2), ('Vadivam', vadivam, 3)])
        if (a != null) ...[
          KitSectionHeader(
            name,
            trailing: TextButton(onPressed: () => _open(tab), child: const Text('See all')),
          ),
          const SizedBox(height: 10),
          _Stats([
            if (a['followers'] != null) (_n(a['followers']), 'Instagram followers'),
            (_n((a['totals'] as Map?)?['reach']), 'People reached'),
            (_n((a['totals'] as Map?)?['views']), 'Views'),
            ('${_list(a['posts']).length}', 'Posts this month'),
          ]),
          const SizedBox(height: 18),
        ],
      if (_isNow && ads != null) ...[
        KitSectionHeader(
          'Running now',
          subtitle: running.isEmpty ? null : '${running.length} campaign${running.length == 1 ? '' : 's'}',
        ),
        const SizedBox(height: 10),
        if (running.isEmpty)
          const KitEmptyState(
            icon: Icons.campaign_outlined,
            title: 'No campaign is running',
            message: 'A campaign shows here while it is on and spending.',
          )
        else
          for (final c in running) _CampaignCard(c),
      ],
    ];
  }

  List<Widget> _account(Map a) {
    final t = (a['totals'] as Map?) ?? const {};
    final page = a['page'] as Map?;
    final days = _num(t['days']).toInt();
    return [
      if (a['followers'] != null) ...[_profile(a, page), const SizedBox(height: 18)],
      KitSectionHeader(_isNow ? 'This month' : DateFormat('MMMM').format(_month)),
      const SizedBox(height: 10),
      _Stats([
        (_n(t['reach']), 'People reached'),
        (_n(t['views']), 'Views'),
        (_n(t['accounts_engaged']), 'People who engaged'),
        (_n(t['profile_views']), 'Profile visits'),
        (_n(t['website_clicks']), 'Website taps'),
        (_n(t['likes']), 'Likes'),
        (_n(t['comments']), 'Comments'),
        (_n(t['shares']), 'Shares'),
        (_n(t['saves']), 'Saves'),
      ]),
      if (_month.month != 2 && days == 30 && DateUtils.getDaysInMonth(_month.year, _month.month) == 31) ...[
        const SizedBox(height: 6),
        Text('People reached and engaged: Meta counts at most 30 days.', style: kitBody(12)),
      ],
      const SizedBox(height: 18),
      _Panel(
        title: 'People reached each day',
        child: _DayBars(rows: _list(a['daily']), month: _month, show: _n),
      ),
      if (_list(a['ages']).isNotEmpty) _Panel(title: 'Followers by age', child: _Shares(_list(a['ages']), value: 'n')),
      if (_list(a['genders']).isNotEmpty)
        _Panel(title: 'Followers by gender', child: _Shares(_list(a['genders']), value: 'n')),
      if (_list(a['cities']).isNotEmpty)
        _Panel(title: 'Top cities of followers', child: _Shares(_list(a['cities']), value: 'n', ofTotal: false)),
      const SizedBox(height: 4),
      _Posts(key: ValueKey('${a['username']}$_month'), posts: _list(a['posts'])),
    ];
  }

  Widget _profile(Map a, Map? page) {
    final site = '${a['website'] ?? ''}';
    final fb = '${page?['link'] ?? ''}';
    return KitCard(
      key: const Key('meta_profile'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _Picture('${a['picture'] ?? ''}', size: 60, round: true),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${a['name'] ?? ''}', style: kitTitle(16)),
                    Text('@${a['username'] ?? ''}', style: kitBody(13)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _Stats([
            (_n(a['followers']), 'Instagram followers'),
            (_n(a['following']), 'Following'),
            (_n(a['allPosts']), 'Posts in all'),
            if (page != null) (_n(page['followers']), 'Facebook followers'),
          ]),
          if ('${a['bio'] ?? ''}'.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text('${a['bio']}', style: kitBody(13)),
          ],
          const SizedBox(height: 6),
          Wrap(
            spacing: 4,
            children: [
              TextButton.icon(
                onPressed: () => _openLink(context, 'https://www.instagram.com/${a['username']}/'),
                icon: const Icon(Icons.open_in_new_rounded, size: 16),
                label: const Text('Instagram'),
              ),
              if (fb.isNotEmpty)
                TextButton.icon(
                  onPressed: () => _openLink(context, fb),
                  icon: const Icon(Icons.open_in_new_rounded, size: 16),
                  label: const Text('Facebook'),
                ),
              if (site.isNotEmpty)
                TextButton.icon(
                  onPressed: () => _openLink(context, site),
                  icon: const Icon(Icons.link_rounded, size: 16),
                  label: const Text('Link in bio'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The Ads tab.
abstract final class _AdsView {
  /// The account's own state: the limit or a block stops every ad at once.
  static List<Widget> accountNotice(Map ads, {required bool isNow}) {
    if (!isNow) return const [];
    final a = (ads['account'] as Map?) ?? const {};
    final limit = _num(a['limit']), spent = _num(a['spentEver']);
    final status = _num(a['status']).toInt();
    final notice = status != 0 && status != 1
        ? const _Notice(
            key: Key('meta_account_off'),
            icon: Icons.block_rounded,
            color: Color(0xFFDC2626),
            title: 'The ad account is not active',
            text: 'Meta has stopped it or needs a payment. Open Ads Manager to see why.',
          )
        : limit > 0 && spent >= limit
            ? _Notice(
                key: const Key('meta_limit'),
                icon: Icons.warning_amber_rounded,
                color: Color(0xFFDC2626),
                title: 'The account spending limit is used up',
                text:
                    '${_rs(spent)} spent of the ${_rs(limit)} limit. Ads stop until the limit is raised or reset in Meta billing.',
              )
            : limit > 0 && spent >= limit * 0.95
                ? _Notice(
                    key: const Key('meta_limit_near'),
                    icon: Icons.warning_amber_rounded,
                    color: const Color(0xFFB45309),
                    title: 'The account spending limit is almost used up',
                    text: '${_rs(limit - spent)} left of ${_rs(limit)}. Ads stop when it is reached.',
                  )
                : null;
    return notice == null ? const [] : [notice, const SizedBox(height: 14)];
  }

  static List<Widget> of(BuildContext context, Map ads, {required bool isNow, required DateTime month}) {
    final t = (ads['totals'] as Map?) ?? const {};
    final a = (ads['account'] as Map?) ?? const {};
    final today = (ads['today'] as Map?) ?? const {};
    final campaigns = _list(ads['campaigns']);
    final adList = _list(ads['ads']);
    return [
      ...accountNotice(ads, isNow: isNow),
      _Stats([
        (_rs(t['spend']), 'Spent'),
        if (isNow) (_rs(today['spend']), 'Spent today'),
        (_n(t['reach']), 'People reached'),
        (_n(t['impressions']), 'Times shown'),
        (_n(t['clicks']), 'Clicks'),
        (_rsExact(t['cpc']), 'Cost per click'),
        ('${_num(t['ctr'])}%', 'Clicked after seeing'),
        (_rsExact(t['cpm']), 'Cost per 1,000 views'),
        ('${_num(t['frequency'])}', 'Times each person saw it'),
      ]),
      const SizedBox(height: 18),
      if (_results(t).isNotEmpty) ...[
        const KitSectionHeader('What the ads brought'),
        const SizedBox(height: 10),
        _Stats(_results(t)),
        const SizedBox(height: 18),
      ],
      _Panel(
        title: 'Spent each day',
        child: _DayBars(rows: _list(ads['daily']), month: month, show: _rs),
      ),
      KitSectionHeader(
        'Campaigns',
        subtitle: isNow
            ? '${campaigns.where((c) => c['state'] == 'running').length} running of ${campaigns.length} this month'
            : '${campaigns.length} in the month',
      ),
      const SizedBox(height: 10),
      if (campaigns.isEmpty)
        const KitEmptyState(icon: Icons.campaign_outlined, title: 'No campaigns', message: 'Nothing was spent.'),
      for (final c in campaigns) _CampaignCard(c, showState: isNow),
      const SizedBox(height: 10),
      if (adList.isNotEmpty) ...[
        KitSectionHeader('Ads', subtitle: 'Highest spend first'),
        const SizedBox(height: 10),
        for (final x in adList) _AdCard(x),
        const SizedBox(height: 10),
      ],
      _Panel(title: 'Spent by age', child: _Shares(_list(ads['ages']), value: 'spend', money: true)),
      _Panel(title: 'Spent by gender', child: _Shares(_list(ads['genders']), value: 'spend', money: true)),
      _Panel(title: 'Spent by app', child: _Shares(_list(ads['platforms']), value: 'spend', money: true)),
      _Panel(
        title: 'Spent by state (top 10)',
        child: _Shares(_list(ads['regions']), value: 'spend', money: true, ofTotal: false),
      ),
      if (isNow)
        _Panel(
          title: 'Ad account',
          child: Column(
            children: [
              _line('Name', '${a['name'] ?? ''}'),
              _line('State', _num(a['status']) == 1 ? 'Active' : 'Not active'),
              _line('Spent in all', _rs(a['spentEver'])),
              _line('Spending limit', _num(a['limit']) > 0 ? _rs(a['limit']) : 'None'),
              _line('Bill due', _rsExact(a['due'])),
            ],
          ),
        ),
    ];
  }
}

Widget _line(String label, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Text(label, style: kitBody(13))),
          const SizedBox(width: 10),
          Flexible(
            child: Text(value, textAlign: TextAlign.right, style: kitTitle(13.5)),
          ),
        ],
      ),
    );

/// What people did after an ad, only what happened.
List<(String, String)> _results(Map r) => [
      for (final (key, label) in const [
        ('purchases', 'Purchases'),
        ('leads', 'Leads'),
        ('messages', 'Chats started'),
        ('checkouts', 'Checkouts started'),
        ('carts', 'Added to cart'),
        ('landing', 'Opened the website'),
        ('linkClicks', 'Link clicks'),
        ('videoViews', 'Video views'),
        ('engagement', 'Likes, views, taps'),
      ])
        if (_num(r[key]) > 0) (_n(r[key]), label),
      if (_num(r['purchaseValue']) > 0) (_rs(r['purchaseValue']), 'Value of purchases'),
    ];

class _Notice extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String text;
  const _Notice({super.key, required this.icon, required this.color, required this.title, required this.text});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: color.withValues(alpha: 0.4)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: kitTitle(14.5).copyWith(color: color)),
                  const SizedBox(height: 2),
                  Text(text, style: kitBody(13)),
                ],
              ),
            ),
          ],
        ),
      );
}

class _Panel extends StatelessWidget {
  final String title;
  final Widget child;
  const _Panel({required this.title, required this.child});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: KitCard(
          child: SizedBox(
            width: double.infinity,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [Text(title, style: kitTitle(14.5)), const SizedBox(height: 10), child],
            ),
          ),
        ),
      );
}

/// Numbers with their names, two or more a row.
class _Stats extends StatelessWidget {
  final List<(String, String)> stats;
  const _Stats(this.stats);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) {
          final perRow = (box.maxWidth / 150).floor().clamp(2, 5);
          return Column(
            children: [
              for (var i = 0; i < stats.length; i += perRow) ...[
                if (i > 0) const SizedBox(height: 8),
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var j = i; j < i + perRow; j++) ...[
                        if (j > i) const SizedBox(width: 8),
                        Expanded(
                          child: j < stats.length
                              ? KitMiniStat(value: stats[j].$1, label: stats[j].$2, color: AppColors.primary)
                              : const SizedBox.shrink(),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          );
        },
      );
}

/// One bar a day. Tap or slide over it to read a day.
class _DayBars extends StatefulWidget {
  final List<Map> rows;
  final DateTime month;
  final String Function(Object?) show;
  const _DayBars({required this.rows, required this.month, required this.show});

  @override
  State<_DayBars> createState() => _DayBarsState();
}

class _DayBarsState extends State<_DayBars> {
  int? _at;

  @override
  Widget build(BuildContext context) {
    final count = DateUtils.getDaysInMonth(widget.month.year, widget.month.month);
    final by = {for (final r in widget.rows) DateTime.tryParse('${r['d']}')?.day: _num(r['v'])};
    final values = [for (var i = 1; i <= count; i++) by[i] ?? 0];
    final top = values.fold<num>(0, math.max);
    if (top == 0) return Text('Nothing in this month.', style: kitBody(13));
    final at = _at ?? values.indexOf(top);
    String day(int i) => DateFormat('d MMM').format(DateTime(widget.month.year, widget.month.month, i + 1));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${day(at)}: ${widget.show(values[at])}${_at == null ? ' (highest)' : ''}',
          key: const Key('meta_day_value'),
          style: kitBody(13),
        ),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (context, box) {
            void pick(Offset p) {
              final i = (p.dx / box.maxWidth * count).floor().clamp(0, count - 1);
              if (i != _at) setState(() => _at = i);
            }

            return MouseRegion(
              onHover: (e) => pick(e.localPosition),
              onExit: (_) => setState(() => _at = null),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (e) => pick(e.localPosition),
                onHorizontalDragUpdate: (e) => pick(e.localPosition),
                child: SizedBox(
                  height: 120,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (var i = 0; i < count; i++)
                        Expanded(
                          child: Container(
                            margin: const EdgeInsets.symmetric(horizontal: 1),
                            height: math.max(values[i] / top * 120, values[i] > 0 ? 2 : 0),
                            decoration: BoxDecoration(
                              color: AppColors.primary.withValues(alpha: i == at ? 1 : 0.45),
                              borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
        const Divider(height: 1),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            for (final i in [0, count ~/ 2, count - 1]) Text(day(i), style: kitBody(12)),
          ],
        ),
      ],
    );
  }
}

/// Names with a bar and a number: ages, cities, states.
class _Shares extends StatelessWidget {
  final List<Map> rows;
  final String value;
  final bool money;

  /// The rows are all of it, so each also has its share.
  final bool ofTotal;
  const _Shares(this.rows, {required this.value, this.money = false, this.ofTotal = true});

  static String _name(String k) => switch (k) {
        'F' || 'female' => 'Women',
        'M' || 'male' => 'Men',
        'U' || 'unknown' || 'Unknown' => 'Not known',
        'instagram' => 'Instagram',
        'facebook' => 'Facebook',
        'whatsapp' => 'WhatsApp',
        'messenger' => 'Messenger',
        'threads' => 'Threads',
        'audience_network' => 'Other apps and sites',
        _ => k,
      };

  @override
  Widget build(BuildContext context) {
    final list = rows.where((r) => _num(r[value]) >= (money ? 0.5 : 1)).toList();
    if (list.isEmpty) return Text('Nothing to show.', style: kitBody(13));
    final top = list.map((r) => _num(r[value])).reduce(math.max);
    final all = rows.fold<num>(0, (s, r) => s + _num(r[value]));
    return Column(
      children: [
        for (final r in list)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(child: Text(_name('${r['k']}'), style: kitBody(13))),
                    const SizedBox(width: 8),
                    Text(
                      '${money ? _rs(r[value]) : _n(r[value])}'
                      '${ofTotal ? ' · ${(_num(r[value]) / all * 100).round()}%' : ''}',
                      style: kitTitle(13),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                KitBar(progress: _num(r[value]) / top, color: AppColors.primary, height: 6),
              ],
            ),
          ),
      ],
    );
  }
}

class _Picture extends StatelessWidget {
  final String url;
  final double size;
  final bool round;
  const _Picture(this.url, {required this.size, this.round = false});

  @override
  Widget build(BuildContext context) {
    // Meta's picture links expire: an icon stands in until the next reading.
    final none = Container(
      width: size,
      height: size,
      color: AppColors.surfaceAlt,
      child: const Icon(Icons.image_outlined, color: AppColors.textMuted),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(round ? size : 12),
      child: url.isEmpty
          ? none
          : Image.network(
              url,
              width: size,
              height: size,
              fit: BoxFit.cover,
              cacheWidth: (size * 3).round(),
              errorBuilder: (_, _, _) => none,
            ),
    );
  }
}

/// A campaign; tap for everything about it.
class _CampaignCard extends StatelessWidget {
  final Map c;
  final bool showState;
  const _CampaignCard(this.c, {this.showState = true});

  static const _goals = {
    'OUTCOME_SALES': 'Sales',
    'OUTCOME_TRAFFIC': 'Website visits',
    'OUTCOME_ENGAGEMENT': 'Engagement',
    'OUTCOME_LEADS': 'Leads',
    'OUTCOME_AWARENESS': 'Awareness',
    'OUTCOME_APP_PROMOTION': 'App installs',
    'LINK_CLICKS': 'Website visits',
    'MESSAGES': 'Messages',
    'CONVERSIONS': 'Sales',
    'POST_ENGAGEMENT': 'Engagement',
    'LEAD_GENERATION': 'Leads',
    'APP_INSTALLS': 'App installs',
  };

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (c['state']) {
      'running' => ('Running', AppColors.primary),
      'idle' => ('On, not spending', const Color(0xFFB45309)),
      'paused' => ('Paused', AppColors.textMuted),
      _ => ('Ended', AppColors.textMuted),
    };
    final goal = _goals[c['objective']] ?? '';
    final perDay = _num(c['perDay']), lifetime = _num(c['lifetime']);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: KitCard(
        key: Key('meta_campaign_${c['id']}'),
        padding: EdgeInsets.zero,
        child: Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            // Its own place to remember that it was opened.
            key: PageStorageKey('meta_campaign_open_${c['id']}'),
            tilePadding: const EdgeInsets.fromLTRB(14, 6, 12, 6),
            childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
            title: Text('${c['name']}', style: kitTitle(14)),
            subtitle: Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (showState) KitPill(label, color),
                  Text('${_rs(c['spend'])} spent · ${_n(c['clicks'])} clicks', style: kitBody(12.5)),
                ],
              ),
            ),
            children: [
              if (goal.isNotEmpty) _line('Goal', goal),
              if (perDay > 0) _line('Budget', '${_rs(perDay)} a day'),
              if (lifetime > 0) _line('Budget', '${_rs(lifetime)} in all'),
              if (showState) _line('Spent today', _rs(c['today'])),
              if (_day(c['starts']).isNotEmpty) _line('Started', _day(c['starts'], 'd MMM y')),
              if (_day(c['ends']).isNotEmpty) _line('Ends', _day(c['ends'], 'd MMM y')),
              ..._numbers(c),
            ],
          ),
        ),
      ),
    );
  }
}

List<Widget> _numbers(Map r) => [
      _line('People reached', _n(r['reach'])),
      _line('Times shown', _n(r['impressions'])),
      _line('Clicks', '${_n(r['clicks'])} (${_num(r['ctr'])}%)'),
      _line('Cost per click', _rsExact(r['cpc'])),
      for (final (v, l) in _results(r)) _line(l, v),
    ];

class _AdCard extends StatelessWidget {
  final Map a;
  const _AdCard(this.a);

  @override
  Widget build(BuildContext context) {
    final link = '${a['link'] ?? ''}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: KitCard(
        padding: EdgeInsets.zero,
        child: Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            key: PageStorageKey('meta_ad_open_${a['id']}'),
            tilePadding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
            childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
            leading: _Picture('${a['thumb'] ?? ''}', size: 52),
            title: Text('${a['name']}', style: kitTitle(13.5)),
            subtitle: Text(
              '${_rs(a['spend'])} spent · ${_n(a['clicks'])} clicks${a['on'] == true ? ' · On' : ''}',
              style: kitBody(12.5),
            ),
            children: [
              _line('Campaign', '${a['campaign']}'),
              ..._numbers(a),
              if (link.isNotEmpty)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => _openLink(context, link),
                    icon: const Icon(Icons.open_in_new_rounded, size: 16),
                    label: const Text('See the post'),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The month's posts with their results.
class _Posts extends StatefulWidget {
  final List<Map> posts;
  const _Posts({super.key, required this.posts});

  @override
  State<_Posts> createState() => _PostsState();
}

class _PostsState extends State<_Posts> {
  static const _sorts = [('Newest', 'at'), ('Most views', 'views'), ('Most reached', 'reach'), ('Most likes', 'likes')];
  int _sort = 0;
  int _shown = 10;

  @override
  Widget build(BuildContext context) {
    final by = _sorts[_sort].$2;
    final posts = [...widget.posts]
      ..sort((a, b) => by == 'at' ? '${b['at']}'.compareTo('${a['at']}') : _num(b[by]).compareTo(_num(a[by])));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        KitSectionHeader('Posts', subtitle: '${posts.length} in the month · tap one to open it'),
        const SizedBox(height: 10),
        if (posts.isEmpty)
          const KitEmptyState(icon: Icons.photo_library_outlined, title: 'No posts', message: 'Nothing was posted.')
        else ...[
          KitChoiceChips(
            labels: [for (final s in _sorts) s.$1],
            selected: _sort,
            onSelected: (i) => setState(() => _sort = i),
          ),
          const SizedBox(height: 10),
          for (final p in posts.take(_shown)) _post(p),
          if (posts.length > _shown)
            Center(
              child: TextButton(
                key: const Key('meta_more_posts'),
                onPressed: () => setState(() => _shown += 20),
                child: Text('Show more (${posts.length - _shown} left)'),
              ),
            ),
        ],
      ],
    );
  }

  Widget _post(Map p) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: KitCard(
          key: Key('meta_post_${p['id']}'),
          padding: const EdgeInsets.all(10),
          onTap: () => _openLink(context, '${p['link']}'),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Picture('${p['thumb'] ?? ''}', size: 72),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${p['kind']} · ${_day(p['at'], 'd MMM, h:mm a')}', style: kitTitle(13)),
                    const SizedBox(height: 2),
                    Text('${p['caption']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: kitBody(12.5)),
                    const SizedBox(height: 6),
                    Text(
                      [
                        if (p['views'] != null) '${_n(p['views'])} views',
                        if (p['reach'] != null) '${_n(p['reach'])} reached',
                        '${_n(p['likes'])} likes',
                        '${_n(p['comments'])} comments',
                        if (_num(p['shares']) > 0) '${_n(p['shares'])} shares',
                        if (_num(p['saves']) > 0) '${_n(p['saves'])} saves',
                      ].join(' · '),
                      style: kitBody(12.5).copyWith(color: AppColors.primary, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
}
