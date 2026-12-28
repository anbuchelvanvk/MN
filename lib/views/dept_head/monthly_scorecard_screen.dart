import 'dart:async';
import '../../core/widgets/skeleton.dart';
import '../../core/widgets/mn_app_bar.dart';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../core/widgets/pillar_kit.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:printing/printing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:provider/provider.dart';
import '../../core/models/daily_scorecard_model.dart';
import '../../core/models/monthly_scorecard_model.dart';
import '../../core/services/monthly_scorecard_pdf_service.dart';
import '../../core/services/daily_scorecard_pdf_service.dart';
import '../../core/services/daily_scorecard_service.dart';
import '../../core/services/scorecard_sync.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/theme/app_colors.dart';
import '../../services/firebase_employee_service.dart';
import '../../core/widgets/online_only_gate.dart';
import '../../providers/ecosystem_provider.dart';
import '../../providers/konar_store.dart';
import '../shell/role_hub_widgets.dart';
import 'scorecard_breakdown_screen.dart';

/// The four member slots stay the same in storage (and on the PDF
/// template); each belongs to a sales role, and the screen shows whoever
/// holds that role now.
const scorecardSlotRoles = {'Gokul': 'OSH', 'Kaaviya': 'OS1', 'Nisha': 'OS2', 'Asha': 'ECE'};

String scorecardSlotName(BuildContext context, String slot) {
  final role = scorecardSlotRoles[slot];
  try {
    final e = context
        .read<EcosystemProvider>()
        .allEmployees
        .where((x) => EcosystemProvider.workflowRoleOf(x) == role)
        .firstOrNull;
    return e == null ? slot : '${e.name.split(' ').first} · $role';
  } catch (_) {
    return slot; // a sheet opened outside the provider: the slot name
  }
}

class MonthlyScorecardScreen extends StatefulWidget {
  const MonthlyScorecardScreen({super.key});

  @override
  State<MonthlyScorecardScreen> createState() => _MonthlyScorecardScreenState();
}

class _MonthlyScorecardScreenState extends State<MonthlyScorecardScreen> {
  Map<String, String> get _slotNames => {
    for (final k in scorecardSlotRoles.keys) k: scorecardSlotName(context, k).split(' · ').first,
  };

  int _selectedMonth = DateTime.now().month;
  int _selectedYear = DateTime.now().year;
  int _publishedDays = 0;

  /// The month's daily scorecards, drafts too (null: could not be loaded).
  List<DailyScorecardModel>? _days;
  late MonthlyScorecardModel _model;
  bool _isLoading = true;

  final NumberFormat _currFmt = NumberFormat.currency(locale: 'en_IN', symbol: 'Rs. ', decimalDigits: 0);

  @override
  void initState() {
    super.initState();
    _loadScorecard();
  }

  Future<void> _loadScorecard() async {
    await _loadStoredScorecard();
    // Channel numbers come from the daily scorecards and the app.
    final year = _selectedYear, month = _selectedMonth;
    final days = await DailyScorecardService.daysForMonth(year, month);
    // Another month was opened meanwhile: its own load fills the page.
    if (!mounted || year != _selectedYear || month != _selectedMonth) return;
    final konar = context.read<EcosystemProvider>().konar;
    setState(() {
      DailyScorecardService.applyToMonthly(_model, days);
      // Sales and the counts the Targets page also shows come from the app.
      _model = ScorecardSync.applyApp(_model, konar);
      _days = days;
      _publishedDays = (days ?? const []).where((d) => d.isPublished).length;
      _isLoading = false;
    });
  }

  Future<void> _loadStoredScorecard() async {
    setState(() => _isLoading = true);
    final key = 'monthly_scorecard_${_selectedYear}_$_selectedMonth';

    // 1. Try remote Firestore load first for cross-device sync
    if (FirebaseEmployeeService.isFirebaseAvailable) {
      try {
        final doc = await FirebaseFirestore.instance
            .collection('monthly_scorecards')
            .doc('${_selectedYear}_$_selectedMonth')
            .get()
            .timeout(const Duration(seconds: 10)); // bad signal: use this phone's copy
        if (doc.exists && doc.data() != null) {
          _model = MonthlyScorecardModel.fromJson(doc.data()!);
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(key, jsonEncode(_model.toJson()));
          if (mounted) setState(() => _isLoading = false);
          return;
        }
      } catch (e) {
        debugPrint('Firestore load monthly scorecard: $e');
      }
    }

    // 2. Fallback to local SharedPreferences
    final prefs = await SharedPreferences.getInstance();
    final jsonStr = prefs.getString(key);

    if (jsonStr != null) {
      try {
        final Map<String, dynamic> data = jsonDecode(jsonStr);
        _model = MonthlyScorecardModel.fromJson(data);
      } catch (_) {
        _model = MonthlyScorecardModel(month: _selectedMonth, year: _selectedYear);
      }
    } else {
      _model = MonthlyScorecardModel(month: _selectedMonth, year: _selectedYear);
    }

    if (mounted) {
      setState(() => _isLoading = false);
    }
  }

  Future<void> _saveScorecard() async {
    final prefs = await SharedPreferences.getInstance();
    final key = 'monthly_scorecard_${_selectedYear}_$_selectedMonth';
    await prefs.setString(key, jsonEncode(_model.toJson()));

    // 1. Save to Cloud Firestore for cross-device visibility (CEO & Team)
    var saved = false;
    if (FirebaseEmployeeService.isFirebaseAvailable) {
      try {
        await FirebaseFirestore.instance
            .collection('monthly_scorecards')
            .doc('${_selectedYear}_$_selectedMonth')
            // Each field replaced whole (an extra taken off stays off); the
            // server's own fields (salesRecordedAt) are left as they are.
            .set(_model.toJson(), SetOptions(mergeFields: _model.toJson().keys.toList()));
        saved = true;
      } catch (e) {
        // Shows the "Not saved" banner instead of failing quietly.
        FirebaseEmployeeService.reportWriteError('monthly scorecard', e);
      }
    }

    // 2. Tell the CEO and the online team, only once the server has it.
    try {
      if (mounted && saved) {
        context.read<EcosystemProvider>().notifyScorecardUpdated('${_model.monthName} ${_model.year}');
      }
    } catch (_) {}
    if (mounted && !saved && FirebaseEmployeeService.isFirebaseAvailable) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Color(0xFFDC2626),
          content: Text('Not saved to the server. It is kept on this phone; try again.'),
        ),
      );
    }

    if (mounted) {
      setState(() {});
    }
  }

  String _formatCurrency(double val) => _currFmt.format(val).replaceAll('Rs.', 'Rs. ');

  void _changeMonth(int delta) {
    int newMonth = _selectedMonth + delta;
    int newYear = _selectedYear;
    if (newMonth < 1) {
      newMonth = 12;
      newYear--;
    } else if (newMonth > 12) {
      newMonth = 1;
      newYear++;
    }
    setState(() {
      _selectedMonth = newMonth;
      _selectedYear = newYear;
    });
    _loadScorecard();
  }

  void _previewPdf() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: MnAppBar(title: 'Scorecard PDF', subtitle: '${_model.monthName} ${_model.year}'),
          body: PdfPreview(
            build: (format) => MonthlyScorecardPdfService.generatePdf(_model, names: _slotNames),
            allowPrinting: true,
            allowSharing: true,
            canChangeOrientation: false,
            canChangePageFormat: false,
            pdfFileName: 'Monthly_Scorecard_${_model.monthName}_${_model.year}.pdf',
          ),
        ),
      ),
    );
  }

  /// Shares the monthly scorecard as a PNG image.
  Future<void> _shareImage() async {
    try {
      final pdf = await MonthlyScorecardPdfService.generatePdf(_model, names: _slotNames);
      final png = await DailyScorecardPdfService.toPng(pdf, dpi: 110);
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/Monthly_Scorecard_${_model.monthName}_${_model.year}.png');
      await file.writeAsBytes(png);
      await Share.shareXFiles([XFile(file.path)], text: 'Monthly Scorecard ${_model.monthName} ${_model.year}');
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not share the image: $e')));
      }
    }
  }

  Future<void> _downloadPdf() async {
    try {
      final bytes = await MonthlyScorecardPdfService.generatePdf(_model, names: _slotNames);
      final fileName = 'Monthly_Scorecard_${_model.monthName}_${_model.year}.pdf';

      if (kIsWeb) {
        await Printing.sharePdf(bytes: bytes, filename: fileName);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: const Color(0xFF059669),
              content: Text('Scorecard PDF prepared for download ($fileName)'),
            ),
          );
        }
        return;
      }

      Directory? dir;
      try {
        if (!kIsWeb && Platform.isAndroid) {
          dir = await getExternalStorageDirectory() ?? await getApplicationDocumentsDirectory();
        } else {
          dir = await getApplicationDocumentsDirectory();
        }
      } catch (_) {
        dir = await getApplicationDocumentsDirectory();
      }

      final file = File('${dir.path}/$fileName');
      await file.writeAsBytes(bytes);

      // Offer standard share/save flow so user can download to device folder
      await Printing.sharePdf(bytes: bytes, filename: fileName);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFF059669),
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            content: Row(
              children: [
                const Icon(Icons.check_circle_outline, color: Colors.white, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Scorecard PDF saved locally:\n${file.path}',
                    style: GoogleFonts.outfit(fontSize: 12.5, color: Colors.white),
                  ),
                ),
              ],
            ),
            duration: const Duration(seconds: 4),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(backgroundColor: const Color(0xFFDC2626), content: Text('Failed to download PDF: $e')));
      }
    }
  }

  /// Team lead of the online team, or the CEO, can edit the month.
  bool get _canEditMonth {
    final eco = context.read<EcosystemProvider>();
    return eco.canEditDailyScorecard || eco.isCeo || eco.activeRole.toLowerCase() == 'ceo';
  }

  void _openEditModal() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _EditScorecardSheet(
        model: _model,
        publishedDays: _publishedDays,
        salesFromApp: _salesFromApp,
        schemesFromApp: _schemesFromApp,
        onSave: (updated) {
          setState(() {
            _model = updated;
            // Channel actuals always follow the daily scorecards; targets
            // follow them too unless typed in for the month.
            DailyScorecardService.applyToMonthly(_model, _days);
            _model = ScorecardSync.applyApp(_model, context.read<EcosystemProvider>().konar);
          });
          _saveScorecard();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: const Color(0xFF059669),
              behavior: SnackBarBehavior.floating,
              content: Text(
                'Scorecard for ${_model.monthName} updated successfully!',
                style: GoogleFonts.outfit(color: Colors.white),
              ),
            ),
          );
        },
      ),
    );
  }

  /// Whether the app has sales for the month shown (then the sales numbers
  /// follow Instant Sales and converted leads).
  bool get _salesFromApp => context.read<EcosystemProvider>().konar.hasSalesIn(DateTime(_selectedYear, _selectedMonth));
  bool get _schemesFromApp =>
      context.read<EcosystemProvider>().konar.hasSchemesIn(DateTime(_selectedYear, _selectedMonth));

  @override
  Widget build(BuildContext context) {
    final gate = onlineOnlyGate(context, 'Monthly Scorecard');
    if (gate != null) return gate;
    // A sale added (or a to-do finished) while this is open shows at once.
    final konar = context.watch<EcosystemProvider>().konar;
    if (!_isLoading && _model.month == _selectedMonth && _model.year == _selectedYear) {
      _model = ScorecardSync.applyApp(_model, konar);
    }
    if (_isLoading) {
      return Scaffold(
        backgroundColor: const Color(0xFFF8FAFC),
        appBar: const MnAppBar(title: 'Monthly Scorecard'),
        body: const SkeletonList(cardHeight: 96),
      );
    }

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: MnAppBar(
        title: 'Monthly Scorecard',
        subtitle: 'Totals of $_publishedDays published day${_publishedDays == 1 ? '' : 's'}',
        actions: [
          if (_canEditMonth) ...[
            MnGlassIconButton(
              key: const Key('monthly_edit'),
              icon: Icons.edit_rounded,
              tooltip: 'Edit month',
              onTap: _openEditModal,
            ),
            const SizedBox(width: 8),
          ],
          MnGlassIconButton(icon: Icons.image_outlined, tooltip: 'Share as image', onTap: _shareImage),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Month Picker Banner
            _buildMonthPickerBanner(),
            const SizedBox(height: 10),
            _buildSyncBanner(),
            const SizedBox(height: 8),
            const KitHowItWorks(
              title: 'Where the numbers come from',
              steps: [
                'Channel numbers are everything the app counted this month plus what was typed on the published daily scorecards.',
                'Sales and sales orders come from Instant Sale and converted leads, the same as on Targets.',
                'Schemes come from Instant Sale > Schemes: deposits in grams, monthly schemes in rupees.',
                'Work finished in the app counts at once, also on a day that is not published yet.',
                'Tap Edit to type any number for the month: what you type beyond the count is added on top, so it keeps moving with new work. Typed targets stay as typed.',
                'Tap a sales box or a circle to see how its number adds up.',
              ],
            ),
            const SizedBox(height: 14),

            // Top 4 Summary Cards (2x2 Grid)
            _buildTopSummaryCards(),
            const SizedBox(height: 14),

            // Category Breakdown Section
            _buildCategorySection(
              title: 'Instagram',
              percentage: '${_model.instaPercentage}%',
              iconAsset: 'assets/scorecard_icons/icon_instagram.png',
              subtitle: 'Target/day: Content, Product, Stories, Carousel, Influencer, Campaign',
              metrics: [
                _buildCircularMetric(
                  label: 'Content Reel',
                  actual: _model.instaContentReelActual,
                  field: 'instaContentReel',
                  target: _model.instaContentReelTarget,
                  roleTag: 'VPE / OTM',
                ),
                _buildCircularMetric(
                  label: 'Product Reel',
                  actual: _model.instaProductReelActual,
                  field: 'instaProductReel',
                  target: _model.instaProductReelTarget,
                  roleTag: 'Ass.VPE / OTM',
                ),
                _buildCircularMetric(
                  label: 'Stories',
                  actual: _model.instaStoriesActual,
                  field: 'instaStories',
                  target: _model.instaStoriesTarget,
                  roleTag: 'OTM',
                ),
                _buildCircularMetric(
                  label: 'Carousel Post',
                  actual: _model.instaCarouselActual,
                  field: 'instaCarousel',
                  target: _model.instaCarouselTarget,
                  roleTag: 'OTM',
                ),
                _buildCircularMetric(
                  label: 'Active Campaign',
                  actual: _model.instaCampaignActual,
                  field: 'instaCampaign',
                  target: _model.instaCampaignTarget,
                  roleTag: 'OTM / GTM Engineer',
                ),
                _buildCircularMetric(
                  label: 'Influencer',
                  actual: _model.instaInfluencerActual,
                  field: 'instaInfluencer',
                  target: _model.instaInfluencerTarget,
                  roleTag: 'OTM / VPE',
                ),
              ],
            ),
            const SizedBox(height: 12),

            _buildCategorySection(
              title: 'Listing',
              percentage: '${_model.webPercentage}%',
              iconAsset: 'assets/scorecard_icons/icon_website.png',
              subtitle: 'Target/day: Website, App, Meta, Pinterest, Google',
              metrics: [
                _buildCircularMetric(
                  label: 'Website Listing',
                  actual: _model.websiteListingActual,
                  field: 'websiteListing',
                  target: _model.websiteListingTarget,
                  roleTag: 'OTM / ECE',
                ),
                _buildCircularMetric(
                  label: 'App Listing',
                  actual: _model.appMnListingActual,
                  field: 'appMnListing',
                  target: _model.appMnListingTarget,
                  roleTag: 'OTM / ECE',
                ),
                _buildCircularMetric(
                  label: 'Meta Listing',
                  actual: _model.metaListingActual,
                  field: 'metaListing',
                  target: _model.metaListingTarget,
                  roleTag: 'OTM / ECE',
                ),
                _buildCircularMetric(
                  label: 'Pinterest',
                  actual: _model.osmPinterestActual,
                  field: 'osmPinterest',
                  target: _model.osmPinterestTarget,
                  roleTag: 'OTM',
                ),
                _buildCircularMetric(
                  label: 'Google Listing',
                  actual: _model.googleListingActual,
                  field: 'googleListing',
                  target: _model.googleListingTarget,
                  roleTag: 'Ass.VPE / OTM / GTM Engineer',
                ),
              ],
            ),
            const SizedBox(height: 12),

            _buildCategorySection(
              title: 'Website Campaign',
              percentage: '${_model.webCampaignPercentage}%',
              iconAsset: 'assets/scorecard_icons/icon_website.png',
              subtitle: 'Campaigns for the website',
              metrics: [
                _buildCircularMetric(
                  label: 'Campaign',
                  actual: _model.webCampaignActual,
                  field: 'webCampaign',
                  target: _model.webCampaignTarget,
                  roleTag: 'OTM / GTM Engineer',
                ),
              ],
            ),
            const SizedBox(height: 12),

            _buildCategorySection(
              title: 'WhatsApp',
              percentage: '${_model.waPercentage}%',
              iconAsset: 'assets/scorecard_icons/icon_whatsapp.png',
              subtitle: 'Target/day: Stories, Broadcast, Channels, Campaign',
              metrics: [
                _buildCircularMetric(
                  label: 'Stories / Status',
                  actual: _model.waStoriesActual,
                  field: 'waStories',
                  target: _model.waStoriesTarget,
                  roleTag: 'OTM / OSH',
                ),
                _buildCircularMetric(
                  label: 'Channels',
                  actual: _model.waChannelsActual,
                  field: 'waChannels',
                  target: _model.waChannelsTarget,
                  roleTag: 'OTM / OS1',
                ),
                _buildCircularMetric(
                  label: 'Campaign',
                  actual: _model.waCampaignActual,
                  field: 'waCampaign',
                  target: _model.waCampaignTarget,
                  roleTag: 'OTM / GTM Engineer',
                ),
                _buildCircularMetric(
                  label: 'WhatsApp Broadcast',
                  actual: _model.waBroadcastActual,
                  field: 'waBroadcast',
                  target: _model.waBroadcastTarget,
                  roleTag: 'OTM',
                ),
              ],
            ),
            const SizedBox(height: 12),

            _buildCategorySection(
              title: 'Mobile App',
              percentage: '${_model.appPercentage}%',
              iconAsset: 'assets/scorecard_icons/icon_mobile_app.png',
              subtitle: 'Target/day: Campaign, Notification',
              metrics: [
                _buildCircularMetric(
                  label: 'Campaign',
                  actual: _model.appCampaignActual,
                  field: 'appCampaign',
                  target: _model.appCampaignTarget,
                  roleTag: 'OTM / GTM Engineer',
                ),
                _buildCircularMetric(
                  label: 'Notification',
                  actual: _model.appNotificationActual,
                  field: 'appNotification',
                  target: _model.appNotificationTarget,
                  roleTag: 'OTM',
                ),
              ],
            ),
            const SizedBox(height: 12),

            _buildCategorySection(
              title: 'Google',
              percentage: '${_model.googlePercentage}%',
              iconAsset: 'assets/scorecard_icons/icon_google.png',
              subtitle: 'Blogs: 2 a week (8 a month) · Campaign',
              metrics: [
                _buildCircularMetric(
                  label: 'Blogs',
                  actual: _model.googleBlogsActual,
                  field: 'googleBlogs',
                  target: _model.googleBlogsTarget,
                  roleTag: 'OTM / GTM Engineer',
                  isSpecialAmber: true,
                ),
                _buildCircularMetric(
                  label: 'Campaign',
                  actual: _model.googleCampaignActual,
                  field: 'googleCampaign',
                  target: _model.googleCampaignTarget,
                  roleTag: 'OTM / GTM Engineer',
                ),
              ],
            ),
            const SizedBox(height: 12),

            _buildCategorySection(
              title: 'Other Social Media',
              percentage: '${_model.osmPercentage}%',
              iconAsset: 'assets/scorecard_icons/icon_other_social.png',
              subtitle: 'Target/day: Snapchat, Shorts, LinkedIn, X Post',
              metrics: [
                _buildCircularMetric(
                  label: 'Snapchat',
                  actual: _model.osmSnapchatActual,
                  field: 'osmSnapchat',
                  target: _model.osmSnapchatTarget,
                  roleTag: 'OSH',
                ),
                _buildCircularMetric(
                  label: 'Shorts',
                  actual: _model.osmShortsActual,
                  field: 'osmShorts',
                  target: _model.osmShortsTarget,
                  roleTag: 'OTM / VPE',
                ),
                _buildCircularMetric(
                  label: 'LinkedIn',
                  actual: _model.osmLinkedinActual,
                  field: 'osmLinkedin',
                  target: _model.osmLinkedinTarget,
                  roleTag: 'OTM',
                ),
                _buildCircularMetric(
                  label: 'X Post',
                  actual: _model.osmXPostActual,
                  field: 'osmXPost',
                  target: _model.osmXPostTarget,
                  roleTag: 'OTM',
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Designing Section
            _buildDesigningCard(),
            const SizedBox(height: 12),

            // Other Targets
            _buildOtherTargetsCard(),
            const SizedBox(height: 12),

            // Performance Section
            _buildPerformanceCard(),
          ],
        ),
      ),
      bottomNavigationBar: _buildBottomActionBar(),
    );
  }

  /// Says where the numbers come from, with the edit button for the TL / CEO.
  Widget _buildSyncBanner() {
    final typed = _model.targetOverrides.length + _model.appExtras.length;
    final waiting = _model.days?.where((d) => d.inMonth && !d.isPublished).length ?? 0;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      decoration: BoxDecoration(
        color: const Color(0xFFEFF6FF),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFBFDBFE)),
      ),
      child: Row(
        children: [
          const Icon(Icons.sync_rounded, size: 20, color: Color(0xFF1D4ED8)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '${_publishedDays == 0 ? 'No day published yet this month' : 'Totals of $_publishedDays published day${_publishedDays == 1 ? '' : 's'}'}'
              '${waiting > 0 ? ' · $waiting day${waiting == 1 ? '' : 's'} not published yet (only the app\'s count)' : ''}'
              '${typed > 0 ? ' · $typed number${typed == 1 ? '' : 's'} typed for the month' : ''}',
              key: const Key('monthly_sync_note'),
              style: GoogleFonts.outfit(fontSize: 13, height: 1.35, color: const Color(0xFF1E3A8A)),
            ),
          ),
          if (_canEditMonth)
            TextButton.icon(
              key: const Key('monthly_edit_inline'),
              onPressed: _openEditModal,
              icon: const Icon(Icons.edit_rounded, size: 16),
              label: const Text('Edit'),
            ),
        ],
      ),
    );
  }

  Widget _buildMonthPickerBanner() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.pureWhite,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: const [BoxShadow(color: Color(0x060F172A), blurRadius: 8, offset: Offset(0, 2))],
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Previous',
            icon: const Icon(Icons.chevron_left, size: 22, color: Color(0xFF0F172A)),
            onPressed: () => _changeMonth(-1),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              children: [
                Text(
                  '${_model.monthName} ${_model.year}',
                  style: GoogleFonts.outfit(fontSize: 15, fontWeight: FontWeight.bold, color: const Color(0xFF0F172A)),
                ),
                Text(_model.dateRangeTitle, style: GoogleFonts.outfit(fontSize: 12.5, color: const Color(0xFF64748B))),
              ],
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            tooltip: 'Next',
            icon: const Icon(Icons.chevron_right, size: 22, color: Color(0xFF0F172A)),
            onPressed: () => _changeMonth(1),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
          ),
        ],
      ),
    );
  }

  Widget _buildTopSummaryCards() {
    return Column(
      children: [
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _buildTopMetricCard(
                  title: 'Total Sales and Order',
                  field: 'totalSales',
                  value: _formatCurrency(_model.totalSalesActual),
                  target:
                      '${_formatCurrency(_model.totalSalesTarget)}\n(${_formatCurrency(_model.totalSalesTarget / _model.daysInMonth)} Per Day)',
                  isAchieved: _model.totalSalesActual >= _model.totalSalesTarget,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildTopMetricCard(
                  title: 'Sales Order',
                  field: 'salesOrders',
                  value: '${_model.salesOrdersActual}',
                  target:
                      '${_model.salesOrdersTarget} Conversion\n(${(_model.salesOrdersTarget / _model.daysInMonth).toStringAsFixed(0)} Per Day)',
                  isAchieved: _model.salesOrdersActual >= _model.salesOrdersTarget,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _buildTopMetricCard(
                  title: 'Scheme Conversions',
                  field: 'schemeConversions',
                  value: '${_model.schemeConversionsActual.toStringAsFixed(3)}G',
                  target:
                      '${_model.schemeConversionsTarget.toStringAsFixed(3)}G Target\n(${(_model.schemeConversionsTarget / _model.daysInMonth).toStringAsFixed(3)}G Per Day)',
                  isAchieved: _model.schemeConversionsActual >= _model.schemeConversionsTarget,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildTopMetricCard(
                  title: 'Monthly Scheme',
                  field: 'monthlyScheme',
                  value: _formatCurrency(_model.monthlySchemeActual),
                  target:
                      '${_formatCurrency(_model.monthlySchemeTarget)} Target\n(${_formatCurrency(_model.monthlySchemeTarget / _model.daysInMonth)} Per Day)',
                  isAchieved: _model.monthlySchemeActual >= _model.monthlySchemeTarget,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Opens what makes up one number of this month (sales, schemes or a
  /// channel), with the month as it is shown here.
  void _openBreakdown(String field, String title) {
    openHubScreen(
      context,
      ScorecardBreakdownScreen(
        field: field,
        title: title,
        year: _selectedYear,
        month: _selectedMonth,
        model: _model,
        days: _days ?? const [],
      ),
    );
  }

  Widget _buildTopMetricCard({
    required String title,
    required String field,
    required String value,
    required String target,
    required bool isAchieved,
  }) {
    final statusColor = isAchieved ? const Color(0xFF059669) : const Color(0xFFDC2626);
    final statusBg = isAchieved ? const Color(0xFFECFDF5) : const Color(0xFFFEF2F2);
    final radius = BorderRadius.circular(14);

    // Tap: how the number adds up (every bill, lead or scheme joining).
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [BoxShadow(color: statusColor.withOpacity(0.08), blurRadius: 8, offset: const Offset(0, 2))],
      ),
      child: Material(
        color: statusBg,
        shape: RoundedRectangleBorder(borderRadius: radius, side: BorderSide(color: statusColor, width: 1.5)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: Key('monthly_tile_$field'),
          onTap: () => _openBreakdown(field, title),
          child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The title in full, the status under it.
          Text(
            title,
            style: GoogleFonts.outfit(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF1E293B),
              height: 1.2,
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                decoration: BoxDecoration(color: statusColor, borderRadius: BorderRadius.circular(4)),
                child: Text(
                  isAchieved ? 'ACHIEVED' : 'PENDING',
                  style: GoogleFonts.outfit(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.white),
                ),
              ),
              const Spacer(),
              // Tap for the breakdown.
              Icon(Icons.chevron_right_rounded, size: 18, color: statusColor),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: GoogleFonts.outfit(fontSize: 17, fontWeight: FontWeight.w800, color: statusColor),
          ),
          const SizedBox(height: 4),
          Text(
            target,
            style: GoogleFonts.outfit(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: const Color(0xFF475569),
              height: 1.25,
            ),
          ),
        ],
      ),
          ),
        ),
      ),
    );
  }

  Widget _buildCategorySection({
    required String title,
    required String percentage,
    required String iconAsset,
    required String subtitle,
    required List<Widget> metrics,
  }) {
    final int pctVal = int.tryParse(percentage.replaceAll('%', '')) ?? 0;
    // Sector percentage colors: >= 95% Green, 50% to < 95% Orange, < 50% Red
    final Color badgeColor = pctVal >= 95
        ? const Color(0xFF047857)
        : (pctVal >= 50 ? const Color(0xFFEA580C) : const Color(0xFFDC2626));
    final Color badgeBg = pctVal >= 95
        ? const Color(0xFFECFDF5)
        : (pctVal >= 50 ? const Color(0xFFFFF7ED) : const Color(0xFFFEF2F2));

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.pureWhite,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: const [BoxShadow(color: Color(0x060F172A), blurRadius: 8, offset: Offset(0, 2))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: Image.asset(
                  iconAsset,
                  width: 28,
                  height: 28,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => const Icon(Icons.apps, size: 26, color: Color(0xFF0F172A)),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: GoogleFonts.outfit(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: const Color(0xFF0F172A),
                      ),
                    ),
                    Text(
                      subtitle,
                      style: GoogleFonts.outfit(fontSize: 12, color: const Color(0xFF64748B)),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: badgeBg,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: badgeColor, width: 1.2),
                ),
                child: Text(
                  percentage,
                  style: GoogleFonts.outfit(fontSize: 12, fontWeight: FontWeight.w800, color: badgeColor),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(spacing: 12, runSpacing: 12, children: metrics),
        ],
      ),
    );
  }

  Widget _buildCircularMetric({
    required String label,
    required num actual,
    required num target,
    String? field,
    String? roleTag,
    bool isSpecialAmber = false,
  }) {
    final circle = _circle(label: label, actual: actual, target: target, roleTag: roleTag, isSpecialAmber: isSpecialAmber);
    if (field == null || !ScorecardSync.hasBreakdown(field)) return circle;
    // Tap: the daily scorecards day by day and what the app counted.
    return Semantics(
      button: true,
      label: '$label details',
      child: GestureDetector(
        key: Key('monthly_circle_$field'),
        behavior: HitTestBehavior.opaque,
        onTap: () => _openBreakdown(field, label),
        child: circle,
      ),
    );
  }

  Widget _circle({
    required String label,
    required num actual,
    required num target,
    String? roleTag,
    bool isSpecialAmber = false,
  }) {
    Color circleBorderColor;
    Color circleBg;

    if (isSpecialAmber) {
      circleBorderColor = const Color(0xFFD97706);
      circleBg = const Color(0xFFFFFBEB);
    } else if (actual < target) {
      circleBorderColor = const Color(0xFFDC2626);
      circleBg = const Color(0xFFFEF2F2);
    } else if (actual == target) {
      circleBorderColor = const Color(0xFF047857);
      circleBg = const Color(0xFFECFDF5);
    } else {
      circleBorderColor = const Color(0xFF1D4ED8);
      circleBg = const Color(0xFFEFF6FF);
    }

    return SizedBox(
      width: 86,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 66,
            height: 66,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: circleBg,
              border: Border.all(color: circleBorderColor, width: 2.4),
              boxShadow: [
                BoxShadow(color: circleBorderColor.withOpacity(0.14), blurRadius: 6, offset: const Offset(0, 2)),
              ],
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  _formatCompact(actual, padZero: true),
                  style: GoogleFonts.outfit(fontSize: 14.5, fontWeight: FontWeight.w800, color: circleBorderColor),
                ),
                Container(
                  width: 28,
                  height: 1.2,
                  color: circleBorderColor.withOpacity(0.6),
                  margin: const EdgeInsets.symmetric(vertical: 1.5),
                ),
                Text(
                  _formatCompact(target, padZero: true),
                  style: GoogleFonts.outfit(fontSize: 12, fontWeight: FontWeight.w700, color: const Color(0xFF334155)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 5),
          Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.outfit(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF0F172A),
              height: 1.15,
            ),
          ),
          if (roleTag != null && roleTag.isNotEmpty) ...[
            const SizedBox(height: 3),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
              decoration: BoxDecoration(
                color: const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Text(
                roleTag,
                textAlign: TextAlign.center,
                style: GoogleFonts.outfit(fontSize: 10, fontWeight: FontWeight.w600, color: const Color(0xFF64748B)),
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _formatCompact(num val, {bool padZero = true}) {
    if (val >= 10000) {
      return '${(val / 1000).toStringAsFixed(0)}k';
    } else if (val >= 1000) {
      if (val % 1000 == 0) return '${(val / 1000).toStringAsFixed(0)}k';
      return '${(val / 1000).toStringAsFixed(1)}k';
    } else if (padZero && val >= 0 && val < 10 && val == val.roundToDouble()) {
      return '0${val.toInt()}';
    }
    return val.toString();
  }

  Widget _buildDesigningCard() {
    final int dPct = _model.designFeedbackRating;
    final Color dBadgeColor = dPct >= 95
        ? const Color(0xFF047857)
        : (dPct >= 50 ? const Color(0xFFEA580C) : const Color(0xFFDC2626));
    final Color dBadgeBg = dPct >= 95
        ? const Color(0xFFECFDF5)
        : (dPct >= 50 ? const Color(0xFFFFF7ED) : const Color(0xFFFEF2F2));

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.pureWhite,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: const [BoxShadow(color: Color(0x060F172A), blurRadius: 8, offset: Offset(0, 2))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: Image.asset(
                  'assets/scorecard_icons/icon_designing.png',
                  width: 28,
                  height: 28,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => const Icon(Icons.palette, size: 26, color: Color(0xFF0F172A)),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Designing',
                      style: GoogleFonts.outfit(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: const Color(0xFF0F172A),
                      ),
                    ),
                    Text(
                      'Get 100% Feedback Rating',
                      style: GoogleFonts.outfit(fontSize: 12, color: const Color(0xFF64748B)),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: dBadgeBg,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: dBadgeColor, width: 1.2),
                ),
                child: Text(
                  '$dPct%',
                  style: GoogleFonts.outfit(fontSize: 12, fontWeight: FontWeight.w800, color: dBadgeColor),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), color: const Color(0xFF047857)),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        '${_model.designResponse}',
                        style: GoogleFonts.outfit(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.white),
                      ),
                      Text(
                        'Response',
                        style: GoogleFonts.outfit(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: Colors.white.withOpacity(0.9),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'In Design we need to get the customer or Concern team',
                      style: GoogleFonts.outfit(fontSize: 12, color: const Color(0xFF475569)),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        _buildPill('On Time', const Color(0xFF059669)),
                        _buildPill('Quality Design', const Color(0xFF059669)),
                        _buildPill('Design Perfection', const Color(0xFF059669)),
                        _buildPill('${_model.designFeedbackRating}% Feedback', const Color(0xFF1D4ED8)),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPill(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(6)),
      child: Text(
        text,
        style: GoogleFonts.outfit(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.white),
      ),
    );
  }

  Widget _buildOtherTargetsCard() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.pureWhite,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: const [BoxShadow(color: Color(0x060F172A), blurRadius: 8, offset: Offset(0, 2))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Other Targets',
            style: GoogleFonts.outfit(fontSize: 13, fontWeight: FontWeight.bold, color: const Color(0xFF0F172A)),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _buildCircularMetric(
                label: 'MN App Downloads',
                actual: _model.downloadsMnActual,
                field: 'downloadsMn',
                target: _model.downloadsMnTarget,
              ),
              _buildCircularMetric(
                label: 'Vadivam App Downloads',
                actual: _model.downloadsVadivamActual,
                field: 'downloadsVadivam',
                target: _model.downloadsVadivamTarget,
              ),
              _buildCircularMetric(
                label: 'MN Followers',
                actual: _model.followersMnActual,
                field: 'followersMn',
                target: _model.followersMnTarget,
              ),
              _buildCircularMetric(
                label: 'Vadivam Followers',
                actual: _model.followersVadivamActual,
                field: 'followersVadivam',
                target: _model.followersVadivamTarget,
              ),
              _buildCircularMetric(
                label: 'Google Reviews',
                actual: _model.googleReviewsActual,
                field: 'googleReviews',
                target: _model.googleReviewsTarget,
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _capitalizeFirst(String s) {
    if (s.isEmpty) return s;
    return s[0].toUpperCase() + s.substring(1);
  }

  Widget _buildPerformanceCard() {
    // Sold by someone outside the four boxes (e.g. the team lead): shown, so
    // the boxes add up to the totals at the top.
    final others = _salesFromApp
        ? ScorecardSync.othersIn(context.read<EcosystemProvider>().konar, DateTime(_selectedYear, _selectedMonth))
        : (sales: 0, schemes: 0, grams: 0);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Performance',
                  style: GoogleFonts.outfit(fontSize: 13, fontWeight: FontWeight.bold, color: const Color(0xFF0F172A)),
                ),
                const SizedBox(height: 10),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _buildMemberStat(
                        scorecardSlotName(context, 'Gokul'),
                        _model.gokulSales,
                        _model.gokulSchemes,
                        _model.gokulGold,
                      ),
                      const SizedBox(width: 14),
                      _buildMemberStat(
                        scorecardSlotName(context, 'Kaaviya'),
                        _model.kaaviyaSales,
                        _model.kaaviyaSchemes,
                        _model.kaaviyaGold,
                      ),
                      const SizedBox(width: 14),
                      _buildMemberStat(
                        scorecardSlotName(context, 'Nisha'),
                        _model.nishaSales,
                        _model.nishaSchemes,
                        _model.nishaGold,
                      ),
                      const SizedBox(width: 14),
                      _buildMemberStat(
                        scorecardSlotName(context, 'Asha'),
                        _model.ashaSales,
                        _model.ashaSchemes,
                        _model.ashaGold,
                      ),
                      if (others.sales > 0 || others.schemes > 0 || others.grams > 0) ...[
                        const SizedBox(width: 14),
                        KeyedSubtree(
                          key: const Key('monthly_others'),
                          child: _buildMemberStat(
                            'Others',
                            others.sales.toDouble(),
                            others.schemes.toDouble(),
                            others.grams.toDouble(),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          // Large Green Circle for Top Performer
          Container(
            width: 88,
            height: 88,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: Color(0xFF047857),
              boxShadow: [BoxShadow(color: Color(0x33047857), blurRadius: 8, offset: Offset(0, 3))],
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 7,
                  height: 7,
                  decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                ),
                const SizedBox(height: 3),
                Text(
                  _capitalizeFirst(_model.topPerformer),
                  style: GoogleFonts.outfit(fontSize: 13.5, fontWeight: FontWeight.bold, color: Colors.white),
                ),
                const SizedBox(height: 2),
                Text(
                  'Performance is\nhigh',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.outfit(fontSize: 11, color: Colors.white.withOpacity(0.95), height: 1.15),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMemberStat(String name, double sales, double schemes, double gold) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          name,
          style: GoogleFonts.outfit(fontSize: 12, fontWeight: FontWeight.bold, color: const Color(0xFF0F172A)),
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            Container(width: 4, height: 16, color: const Color(0xFF047857)),
            const SizedBox(width: 2),
            Container(width: 4, height: 10, color: const Color(0xFF10B981)),
            const SizedBox(width: 2),
            Container(width: 4, height: 14, color: const Color(0xFF059669)),
            const SizedBox(width: 2),
            Container(width: 4, height: 8, color: const Color(0xFF34D399)),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          _formatCurrency(sales),
          style: GoogleFonts.outfit(fontSize: 11, fontWeight: FontWeight.bold, color: const Color(0xFF047857)),
        ),
        Text(_formatCurrency(schemes), style: GoogleFonts.outfit(fontSize: 11, color: const Color(0xFF64748B))),
        Text(
          gold > 0 ? '${gold.toStringAsFixed(3)}g' : '0g',
          style: GoogleFonts.outfit(fontSize: 11, color: const Color(0xFF475569)),
        ),
      ],
    );
  }

  Widget _buildBottomActionBar() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.pureWhite,
        boxShadow: const [BoxShadow(color: Color(0x100F172A), blurRadius: 10, offset: Offset(0, -3))],
        border: const Border(top: BorderSide(color: Color(0xFFE2E8F0))),
      ),
      child: SafeArea(
        child: Row(
          children: [
            Expanded(
              child: ElevatedButton.icon(
                icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                label: Text('Preview PDF', style: GoogleFonts.outfit(fontWeight: FontWeight.bold, fontSize: 13)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF1E293B),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: _previewPdf,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: ElevatedButton.icon(
                icon: const Icon(Icons.download_rounded, size: 18),
                label: Text('Download PDF', style: GoogleFonts.outfit(fontWeight: FontWeight.bold, fontSize: 13)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFDC2626),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: _downloadPdf,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Comprehensive BottomSheet Modal that lets Praveen Kumar (TL)
/// customize any actual number, target number, or top performer
class _EditScorecardSheet extends StatefulWidget {
  final MonthlyScorecardModel model;
  final ValueChanged<MonthlyScorecardModel> onSave;

  /// Published daily scorecards this month. When above zero, channel actuals
  /// come from them and cannot be typed here.
  final int publishedDays;

  /// The app has sales this month: sales and each person's sales and
  /// schemes come from it and cannot be typed here.
  final bool salesFromApp;

  /// The app has scheme joinings this month: deposits, monthly scheme value
  /// and each person's schemes and gold come from them.
  final bool schemesFromApp;

  const _EditScorecardSheet({
    required this.model,
    required this.onSave,
    this.publishedDays = 0,
    this.salesFromApp = false,
    this.schemesFromApp = false,
  });

  @override
  State<_EditScorecardSheet> createState() => _EditScorecardSheetState();
}

class _EditScorecardSheetState extends State<_EditScorecardSheet> with SingleTickerProviderStateMixin {
  late TabController _tabController;
  late MonthlyScorecardModel _m;
  Set<String> _overrides = {};

  /// Typed on top of the app's count (see MonthlyScorecardModel.appExtras).
  Map<String, double> _extras = {};

  bool _appFilled(String field) =>
      (widget.model.days != null &&
          KonarStore.isAppMonth(DateTime(widget.model.year, widget.model.month)) &&
          field.endsWith('Actual') &&
          ScorecardSync.channelFields.containsKey(field.substring(0, field.length - 6))) ||
      (widget.salesFromApp && ScorecardSync.salesFields.contains(field)) ||
      (widget.schemesFromApp && ScorecardSync.schemeFields.contains(field));
  Set<TextEditingController> _lockedActuals = {};

  // Controllers
  late TextEditingController _totalSalesActual;
  late TextEditingController _totalSalesTarget;
  late TextEditingController _salesOrdersActual;
  late TextEditingController _salesOrdersTarget;
  late TextEditingController _schemeConversionsActual;
  late TextEditingController _schemeConversionsTarget;
  late TextEditingController _monthlySchemeActual;
  late TextEditingController _monthlySchemeTarget;

  // Instagram
  late TextEditingController _instaContentReelActual;
  late TextEditingController _instaContentReelTarget;
  late TextEditingController _instaProductReelActual;
  late TextEditingController _instaProductReelTarget;
  late TextEditingController _instaStoriesActual;
  late TextEditingController _instaStoriesTarget;
  late TextEditingController _instaCarouselActual;
  late TextEditingController _instaCarouselTarget;
  late TextEditingController _instaCampaignActual;
  late TextEditingController _instaCampaignTarget;
  late TextEditingController _instaInfluencerActual;
  late TextEditingController _instaInfluencerTarget;

  // Website
  late TextEditingController _webMnListingActual;
  late TextEditingController _webMnListingTarget;
  late TextEditingController _webVadivamListingActual;
  late TextEditingController _webVadivamListingTarget;
  late TextEditingController _metaListingActual;
  late TextEditingController _metaListingTarget;
  late TextEditingController _webCampaignActual;
  late TextEditingController _webCampaignTarget;

  // WhatsApp
  late TextEditingController _waStoriesActual;
  late TextEditingController _waStoriesTarget;
  late TextEditingController _waChannelsActual;
  late TextEditingController _waChannelsTarget;
  late TextEditingController _waCampaignActual;
  late TextEditingController _waCampaignTarget;
  late TextEditingController _waBroadcastActual;
  late TextEditingController _waBroadcastTarget;

  // Mobile App
  late TextEditingController _appMnListingActual;
  late TextEditingController _appMnListingTarget;
  late TextEditingController _appVadivamListingActual;
  late TextEditingController _appVadivamListingTarget;
  late TextEditingController _appCampaignActual;
  late TextEditingController _appCampaignTarget;
  late TextEditingController _appNotificationActual;
  late TextEditingController _appNotificationTarget;

  // Google
  late TextEditingController _googleBlogsActual;
  late TextEditingController _googleBlogsTarget;
  late TextEditingController _googleListingActual;
  late TextEditingController _googleListingTarget;
  late TextEditingController _googleCampaignActual;
  late TextEditingController _googleCampaignTarget;

  // Other Social Media
  late TextEditingController _osmSnapchatActual;
  late TextEditingController _osmSnapchatTarget;
  late TextEditingController _osmPinterestActual;
  late TextEditingController _osmPinterestTarget;
  late TextEditingController _osmShortsActual;
  late TextEditingController _osmShortsTarget;
  late TextEditingController _osmLinkedinActual;
  late TextEditingController _osmLinkedinTarget;
  late TextEditingController _osmXPostActual;
  late TextEditingController _osmXPostTarget;

  // Designing & Other Targets
  late TextEditingController _designResponse;
  late TextEditingController _designFeedbackRating;
  late TextEditingController _downloadsMnActual;
  late TextEditingController _downloadsMnTarget;
  late TextEditingController _downloadsVadivamActual;
  late TextEditingController _downloadsVadivamTarget;
  late TextEditingController _followersMnActual;
  late TextEditingController _followersMnTarget;
  late TextEditingController _followersVadivamActual;
  late TextEditingController _followersVadivamTarget;
  late TextEditingController _googleReviewsActual;
  late TextEditingController _googleReviewsTarget;

  // Team
  late TextEditingController _gokulSales;
  late TextEditingController _gokulSchemes;
  late TextEditingController _gokulGold;
  late TextEditingController _kaaviyaSales;
  late TextEditingController _kaaviyaSchemes;
  late TextEditingController _kaaviyaGold;
  late TextEditingController _nishaSales;
  late TextEditingController _nishaSchemes;
  late TextEditingController _nishaGold;
  late TextEditingController _ashaSales;
  late TextEditingController _ashaSchemes;
  late TextEditingController _ashaGold;
  late String _topPerformer;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 5, vsync: this);
    _m = widget.model;

    _totalSalesActual = TextEditingController(text: _m.totalSalesActual.toStringAsFixed(0));
    _totalSalesTarget = TextEditingController(text: _m.totalSalesTarget.toStringAsFixed(0));
    _salesOrdersActual = TextEditingController(text: _m.salesOrdersActual.toString());
    _salesOrdersTarget = TextEditingController(text: _m.salesOrdersTarget.toString());
    _schemeConversionsActual = TextEditingController(text: _m.schemeConversionsActual.toString());
    _schemeConversionsTarget = TextEditingController(text: _m.schemeConversionsTarget.toString());
    _monthlySchemeActual = TextEditingController(text: _m.monthlySchemeActual.toStringAsFixed(0));
    _monthlySchemeTarget = TextEditingController(text: _m.monthlySchemeTarget.toStringAsFixed(0));

    _instaContentReelActual = TextEditingController(text: _m.instaContentReelActual.toString());
    _instaContentReelTarget = TextEditingController(text: _m.instaContentReelTarget.toString());
    _instaProductReelActual = TextEditingController(text: _m.instaProductReelActual.toString());
    _instaProductReelTarget = TextEditingController(text: _m.instaProductReelTarget.toString());
    _instaStoriesActual = TextEditingController(text: _m.instaStoriesActual.toString());
    _instaStoriesTarget = TextEditingController(text: _m.instaStoriesTarget.toString());
    _instaCarouselActual = TextEditingController(text: _m.instaCarouselActual.toString());
    _instaCarouselTarget = TextEditingController(text: _m.instaCarouselTarget.toString());
    _instaCampaignActual = TextEditingController(text: _m.instaCampaignActual.toString());
    _instaCampaignTarget = TextEditingController(text: _m.instaCampaignTarget.toString());
    _instaInfluencerActual = TextEditingController(text: _m.instaInfluencerActual.toString());
    _instaInfluencerTarget = TextEditingController(text: _m.instaInfluencerTarget.toString());

    _webMnListingActual = TextEditingController(text: _m.webMnListingActual.toString());
    _webMnListingTarget = TextEditingController(text: _m.webMnListingTarget.toString());
    _webVadivamListingActual = TextEditingController(text: _m.webVadivamListingActual.toString());
    _webVadivamListingTarget = TextEditingController(text: _m.webVadivamListingTarget.toString());
    _metaListingActual = TextEditingController(text: _m.metaListingActual.toString());
    _metaListingTarget = TextEditingController(text: _m.metaListingTarget.toString());
    _webCampaignActual = TextEditingController(text: _m.webCampaignActual.toString());
    _webCampaignTarget = TextEditingController(text: _m.webCampaignTarget.toString());

    _waStoriesActual = TextEditingController(text: _m.waStoriesActual.toString());
    _waStoriesTarget = TextEditingController(text: _m.waStoriesTarget.toString());
    _waChannelsActual = TextEditingController(text: _m.waChannelsActual.toString());
    _waChannelsTarget = TextEditingController(text: _m.waChannelsTarget.toString());
    _waCampaignActual = TextEditingController(text: _m.waCampaignActual.toString());
    _waCampaignTarget = TextEditingController(text: _m.waCampaignTarget.toString());
    _waBroadcastActual = TextEditingController(text: _m.waBroadcastActual.toString());
    _waBroadcastTarget = TextEditingController(text: _m.waBroadcastTarget.toString());

    _appMnListingActual = TextEditingController(text: _m.appMnListingActual.toString());
    _appMnListingTarget = TextEditingController(text: _m.appMnListingTarget.toString());
    _appVadivamListingActual = TextEditingController(text: _m.appVadivamListingActual.toString());
    _appVadivamListingTarget = TextEditingController(text: _m.appVadivamListingTarget.toString());
    _appCampaignActual = TextEditingController(text: _m.appCampaignActual.toString());
    _appCampaignTarget = TextEditingController(text: _m.appCampaignTarget.toString());
    _appNotificationActual = TextEditingController(text: _m.appNotificationActual.toString());
    _appNotificationTarget = TextEditingController(text: _m.appNotificationTarget.toString());

    _googleBlogsActual = TextEditingController(text: _m.googleBlogsActual.toString());
    _googleBlogsTarget = TextEditingController(text: _m.googleBlogsTarget.toString());
    _googleListingActual = TextEditingController(text: _m.googleListingActual.toString());
    _googleListingTarget = TextEditingController(text: _m.googleListingTarget.toString());
    _googleCampaignActual = TextEditingController(text: _m.googleCampaignActual.toString());
    _googleCampaignTarget = TextEditingController(text: _m.googleCampaignTarget.toString());

    _osmSnapchatActual = TextEditingController(text: _m.osmSnapchatActual.toString());
    _osmSnapchatTarget = TextEditingController(text: _m.osmSnapchatTarget.toString());
    _osmPinterestActual = TextEditingController(text: _m.osmPinterestActual.toString());
    _osmPinterestTarget = TextEditingController(text: _m.osmPinterestTarget.toString());
    _osmShortsActual = TextEditingController(text: _m.osmShortsActual.toString());
    _osmShortsTarget = TextEditingController(text: _m.osmShortsTarget.toString());
    _osmLinkedinActual = TextEditingController(text: _m.osmLinkedinActual.toString());
    _osmLinkedinTarget = TextEditingController(text: _m.osmLinkedinTarget.toString());
    _osmXPostActual = TextEditingController(text: _m.osmXPostActual.toString());
    _osmXPostTarget = TextEditingController(text: _m.osmXPostTarget.toString());

    _designResponse = TextEditingController(text: _m.designResponse.toString());
    _designFeedbackRating = TextEditingController(text: _m.designFeedbackRating.toString());

    _downloadsMnActual = TextEditingController(text: _m.downloadsMnActual.toString());
    _downloadsMnTarget = TextEditingController(text: _m.downloadsMnTarget.toString());
    _downloadsVadivamActual = TextEditingController(text: _m.downloadsVadivamActual.toString());
    _downloadsVadivamTarget = TextEditingController(text: _m.downloadsVadivamTarget.toString());
    _followersMnActual = TextEditingController(text: _m.followersMnActual.toString());
    _followersMnTarget = TextEditingController(text: _m.followersMnTarget.toString());
    _followersVadivamActual = TextEditingController(text: _m.followersVadivamActual.toString());
    _followersVadivamTarget = TextEditingController(text: _m.followersVadivamTarget.toString());
    _googleReviewsActual = TextEditingController(text: _m.googleReviewsActual.toString());
    _googleReviewsTarget = TextEditingController(text: _m.googleReviewsTarget.toString());

    _gokulSales = TextEditingController(text: _m.gokulSales.toStringAsFixed(0));
    _gokulSchemes = TextEditingController(text: _m.gokulSchemes.toStringAsFixed(0));
    _gokulGold = TextEditingController(text: _m.gokulGold.toString());
    _kaaviyaSales = TextEditingController(text: _m.kaaviyaSales.toStringAsFixed(0));
    _kaaviyaSchemes = TextEditingController(text: _m.kaaviyaSchemes.toStringAsFixed(0));
    _kaaviyaGold = TextEditingController(text: _m.kaaviyaGold.toString());
    _nishaSales = TextEditingController(text: _m.nishaSales.toStringAsFixed(0));
    _nishaSchemes = TextEditingController(text: _m.nishaSchemes.toStringAsFixed(0));
    _nishaGold = TextEditingController(text: _m.nishaGold.toString());
    _ashaSales = TextEditingController(text: _m.ashaSales.toStringAsFixed(0));
    _ashaSchemes = TextEditingController(text: _m.ashaSchemes.toStringAsFixed(0));
    _ashaGold = TextEditingController(text: _m.ashaGold.toString());
    _topPerformer = _m.topPerformer;
    _overrides = {..._m.targetOverrides};
    _extras = {..._m.appExtras};
    // Every number can be typed; what is changed here is kept for the
    // month (instead of the daily scorecards, Instant Sale and the app).
    _lockedActuals = {};
    _opened = _read().toJson();
  }

  /// The form's numbers as it opened (rounded as shown): only a number that
  /// differs from this was really typed.
  late final Map<String, dynamic> _opened;

  @override
  void dispose() {
    _tabController.dispose();
    _totalSalesActual.dispose();
    _totalSalesTarget.dispose();
    _salesOrdersActual.dispose();
    _salesOrdersTarget.dispose();
    _schemeConversionsActual.dispose();
    _schemeConversionsTarget.dispose();
    _monthlySchemeActual.dispose();
    _monthlySchemeTarget.dispose();
    _instaContentReelActual.dispose();
    _instaContentReelTarget.dispose();
    _instaProductReelActual.dispose();
    _instaProductReelTarget.dispose();
    _instaStoriesActual.dispose();
    _instaStoriesTarget.dispose();
    _instaCarouselActual.dispose();
    _instaCarouselTarget.dispose();
    _instaCampaignActual.dispose();
    _instaCampaignTarget.dispose();
    _instaInfluencerActual.dispose();
    _instaInfluencerTarget.dispose();
    _webMnListingActual.dispose();
    _webMnListingTarget.dispose();
    _webVadivamListingActual.dispose();
    _webVadivamListingTarget.dispose();
    _metaListingActual.dispose();
    _metaListingTarget.dispose();
    _webCampaignActual.dispose();
    _webCampaignTarget.dispose();
    _waStoriesActual.dispose();
    _waStoriesTarget.dispose();
    _waChannelsActual.dispose();
    _waChannelsTarget.dispose();
    _waCampaignActual.dispose();
    _waCampaignTarget.dispose();
    _waBroadcastActual.dispose();
    _waBroadcastTarget.dispose();
    _appMnListingActual.dispose();
    _appMnListingTarget.dispose();
    _appVadivamListingActual.dispose();
    _appVadivamListingTarget.dispose();
    _appCampaignActual.dispose();
    _appCampaignTarget.dispose();
    _appNotificationActual.dispose();
    _appNotificationTarget.dispose();
    _googleBlogsActual.dispose();
    _googleBlogsTarget.dispose();
    _googleListingActual.dispose();
    _googleListingTarget.dispose();
    _googleCampaignActual.dispose();
    _googleCampaignTarget.dispose();
    _osmSnapchatActual.dispose();
    _osmSnapchatTarget.dispose();
    _osmPinterestActual.dispose();
    _osmPinterestTarget.dispose();
    _osmShortsActual.dispose();
    _osmShortsTarget.dispose();
    _osmLinkedinActual.dispose();
    _osmLinkedinTarget.dispose();
    _osmXPostActual.dispose();
    _osmXPostTarget.dispose();
    _designResponse.dispose();
    _designFeedbackRating.dispose();
    _downloadsMnActual.dispose();
    _downloadsMnTarget.dispose();
    _downloadsVadivamActual.dispose();
    _downloadsVadivamTarget.dispose();
    _followersMnActual.dispose();
    _followersMnTarget.dispose();
    _followersVadivamActual.dispose();
    _followersVadivamTarget.dispose();
    _googleReviewsActual.dispose();
    _googleReviewsTarget.dispose();
    _gokulSales.dispose();
    _gokulSchemes.dispose();
    _gokulGold.dispose();
    _kaaviyaSales.dispose();
    _kaaviyaSchemes.dispose();
    _kaaviyaGold.dispose();
    _nishaSales.dispose();
    _nishaSchemes.dispose();
    _nishaGold.dispose();
    _ashaSales.dispose();
    _ashaSchemes.dispose();
    _ashaGold.dispose();
    super.dispose();
  }

  /// The numbers in the form now.
  MonthlyScorecardModel _read() => MonthlyScorecardModel(
      month: _m.month,
      year: _m.year,
      totalSalesActual: double.tryParse(_totalSalesActual.text) ?? _m.totalSalesActual,
      totalSalesTarget: double.tryParse(_totalSalesTarget.text) ?? _m.totalSalesTarget,
      salesOrdersActual: int.tryParse(_salesOrdersActual.text) ?? _m.salesOrdersActual,
      salesOrdersTarget: int.tryParse(_salesOrdersTarget.text) ?? _m.salesOrdersTarget,
      schemeConversionsActual: double.tryParse(_schemeConversionsActual.text) ?? _m.schemeConversionsActual,
      schemeConversionsTarget: double.tryParse(_schemeConversionsTarget.text) ?? _m.schemeConversionsTarget,
      monthlySchemeActual: double.tryParse(_monthlySchemeActual.text) ?? _m.monthlySchemeActual,
      monthlySchemeTarget: double.tryParse(_monthlySchemeTarget.text) ?? _m.monthlySchemeTarget,
      instaContentReelActual: int.tryParse(_instaContentReelActual.text) ?? _m.instaContentReelActual,
      instaContentReelTarget: int.tryParse(_instaContentReelTarget.text) ?? _m.instaContentReelTarget,
      instaProductReelActual: int.tryParse(_instaProductReelActual.text) ?? _m.instaProductReelActual,
      instaProductReelTarget: int.tryParse(_instaProductReelTarget.text) ?? _m.instaProductReelTarget,
      instaStoriesActual: int.tryParse(_instaStoriesActual.text) ?? _m.instaStoriesActual,
      instaStoriesTarget: int.tryParse(_instaStoriesTarget.text) ?? _m.instaStoriesTarget,
      instaCarouselActual: int.tryParse(_instaCarouselActual.text) ?? _m.instaCarouselActual,
      instaCarouselTarget: int.tryParse(_instaCarouselTarget.text) ?? _m.instaCarouselTarget,
      instaCampaignActual: int.tryParse(_instaCampaignActual.text) ?? _m.instaCampaignActual,
      instaCampaignTarget: int.tryParse(_instaCampaignTarget.text) ?? _m.instaCampaignTarget,
      instaInfluencerActual: int.tryParse(_instaInfluencerActual.text) ?? _m.instaInfluencerActual,
      instaInfluencerTarget: int.tryParse(_instaInfluencerTarget.text) ?? _m.instaInfluencerTarget,
      webMnListingActual: int.tryParse(_webMnListingActual.text) ?? _m.webMnListingActual,
      webMnListingTarget: int.tryParse(_webMnListingTarget.text) ?? _m.webMnListingTarget,
      webVadivamListingActual: int.tryParse(_webVadivamListingActual.text) ?? _m.webVadivamListingActual,
      webVadivamListingTarget: int.tryParse(_webVadivamListingTarget.text) ?? _m.webVadivamListingTarget,
      metaListingActual: int.tryParse(_metaListingActual.text) ?? _m.metaListingActual,
      metaListingTarget: int.tryParse(_metaListingTarget.text) ?? _m.metaListingTarget,
      webCampaignActual: int.tryParse(_webCampaignActual.text) ?? _m.webCampaignActual,
      webCampaignTarget: int.tryParse(_webCampaignTarget.text) ?? _m.webCampaignTarget,
      waStoriesActual: int.tryParse(_waStoriesActual.text) ?? _m.waStoriesActual,
      waStoriesTarget: int.tryParse(_waStoriesTarget.text) ?? _m.waStoriesTarget,
      waChannelsActual: int.tryParse(_waChannelsActual.text) ?? _m.waChannelsActual,
      waChannelsTarget: int.tryParse(_waChannelsTarget.text) ?? _m.waChannelsTarget,
      waCampaignActual: int.tryParse(_waCampaignActual.text) ?? _m.waCampaignActual,
      waCampaignTarget: int.tryParse(_waCampaignTarget.text) ?? _m.waCampaignTarget,
      waBroadcastActual: int.tryParse(_waBroadcastActual.text) ?? _m.waBroadcastActual,
      waBroadcastTarget: int.tryParse(_waBroadcastTarget.text) ?? _m.waBroadcastTarget,
      appMnListingActual: int.tryParse(_appMnListingActual.text) ?? _m.appMnListingActual,
      appMnListingTarget: int.tryParse(_appMnListingTarget.text) ?? _m.appMnListingTarget,
      appVadivamListingActual: int.tryParse(_appVadivamListingActual.text) ?? _m.appVadivamListingActual,
      appVadivamListingTarget: int.tryParse(_appVadivamListingTarget.text) ?? _m.appVadivamListingTarget,
      appCampaignActual: int.tryParse(_appCampaignActual.text) ?? _m.appCampaignActual,
      appCampaignTarget: int.tryParse(_appCampaignTarget.text) ?? _m.appCampaignTarget,
      appNotificationActual: int.tryParse(_appNotificationActual.text) ?? _m.appNotificationActual,
      appNotificationTarget: int.tryParse(_appNotificationTarget.text) ?? _m.appNotificationTarget,
      googleBlogsActual: int.tryParse(_googleBlogsActual.text) ?? _m.googleBlogsActual,
      googleBlogsTarget: int.tryParse(_googleBlogsTarget.text) ?? _m.googleBlogsTarget,
      googleListingActual: int.tryParse(_googleListingActual.text) ?? _m.googleListingActual,
      googleListingTarget: int.tryParse(_googleListingTarget.text) ?? _m.googleListingTarget,
      googleCampaignActual: int.tryParse(_googleCampaignActual.text) ?? _m.googleCampaignActual,
      googleCampaignTarget: int.tryParse(_googleCampaignTarget.text) ?? _m.googleCampaignTarget,
      osmSnapchatActual: int.tryParse(_osmSnapchatActual.text) ?? _m.osmSnapchatActual,
      osmSnapchatTarget: int.tryParse(_osmSnapchatTarget.text) ?? _m.osmSnapchatTarget,
      osmPinterestActual: int.tryParse(_osmPinterestActual.text) ?? _m.osmPinterestActual,
      osmPinterestTarget: int.tryParse(_osmPinterestTarget.text) ?? _m.osmPinterestTarget,
      osmShortsActual: int.tryParse(_osmShortsActual.text) ?? _m.osmShortsActual,
      osmShortsTarget: int.tryParse(_osmShortsTarget.text) ?? _m.osmShortsTarget,
      osmLinkedinActual: int.tryParse(_osmLinkedinActual.text) ?? _m.osmLinkedinActual,
      osmLinkedinTarget: int.tryParse(_osmLinkedinTarget.text) ?? _m.osmLinkedinTarget,
      osmXPostActual: int.tryParse(_osmXPostActual.text) ?? _m.osmXPostActual,
      osmXPostTarget: int.tryParse(_osmXPostTarget.text) ?? _m.osmXPostTarget,
      designResponse: int.tryParse(_designResponse.text) ?? _m.designResponse,
      designFeedbackRating: int.tryParse(_designFeedbackRating.text) ?? _m.designFeedbackRating,
      downloadsMnActual: int.tryParse(_downloadsMnActual.text) ?? _m.downloadsMnActual,
      downloadsMnTarget: int.tryParse(_downloadsMnTarget.text) ?? _m.downloadsMnTarget,
      downloadsVadivamActual: int.tryParse(_downloadsVadivamActual.text) ?? _m.downloadsVadivamActual,
      downloadsVadivamTarget: int.tryParse(_downloadsVadivamTarget.text) ?? _m.downloadsVadivamTarget,
      followersMnActual: int.tryParse(_followersMnActual.text) ?? _m.followersMnActual,
      followersMnTarget: int.tryParse(_followersMnTarget.text) ?? _m.followersMnTarget,
      followersVadivamActual: int.tryParse(_followersVadivamActual.text) ?? _m.followersVadivamActual,
      followersVadivamTarget: int.tryParse(_followersVadivamTarget.text) ?? _m.followersVadivamTarget,
      googleReviewsActual: int.tryParse(_googleReviewsActual.text) ?? _m.googleReviewsActual,
      googleReviewsTarget: int.tryParse(_googleReviewsTarget.text) ?? _m.googleReviewsTarget,
      gokulSales: double.tryParse(_gokulSales.text) ?? _m.gokulSales,
      gokulSchemes: double.tryParse(_gokulSchemes.text) ?? _m.gokulSchemes,
      gokulGold: double.tryParse(_gokulGold.text) ?? _m.gokulGold,
      kaaviyaSales: double.tryParse(_kaaviyaSales.text) ?? _m.kaaviyaSales,
      kaaviyaSchemes: double.tryParse(_kaaviyaSchemes.text) ?? _m.kaaviyaSchemes,
      kaaviyaGold: double.tryParse(_kaaviyaGold.text) ?? _m.kaaviyaGold,
      nishaSales: double.tryParse(_nishaSales.text) ?? _m.nishaSales,
      nishaSchemes: double.tryParse(_nishaSchemes.text) ?? _m.nishaSchemes,
      nishaGold: double.tryParse(_nishaGold.text) ?? _m.nishaGold,
      ashaSales: double.tryParse(_ashaSales.text) ?? _m.ashaSales,
      ashaSchemes: double.tryParse(_ashaSchemes.text) ?? _m.ashaSchemes,
      ashaGold: double.tryParse(_ashaGold.text) ?? _m.ashaGold,
      topPerformer: _topPerformer,
      targetOverrides: {..._overrides},
      appExtras: {..._extras},
    );

  void _submit() {
    // A target (or a number the app does not count) changed here is kept for
    // the month as typed. A number the app counts keeps what was typed beyond
    // the count, so new sales, schemes and finished work still add to it.
    final before = _m.toJson();
    final after = _read().toJson();
    final overrides = {..._overrides};
    final extras = {..._extras};
    for (final key in before.keys) {
      if (key == 'targetOverrides' || key == 'appExtras' || after[key] == _opened[key]) continue;
      final v = after[key];
      if (v is num && _appFilled(key)) {
        final was = before[key];
        final appNow = (was is num ? was.toDouble() : 0) - (_m.appExtras[key] ?? 0);
        final extra = v.toDouble() - appNow;
        if (extra.abs() > 1e-9) {
          extras[key] = extra;
        } else {
          extras.remove(key);
        }
      } else {
        overrides.add(key);
      }
      before[key] = v;
    }
    final updated = MonthlyScorecardModel.fromJson(before);
    updated.targetOverrides
      ..clear()
      ..addAll(overrides);
    updated.appExtras
      ..clear()
      ..addAll(extras);

    widget.onSave(updated);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: MediaQuery.of(context).size.height * 0.88,
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Edit Scorecard Data',
                      style: GoogleFonts.outfit(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: const Color(0xFF0F172A),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
                if (widget.publishedDays > 0 ||
                    _overrides.isNotEmpty ||
                    _extras.isNotEmpty ||
                    widget.salesFromApp ||
                    widget.schemesFromApp)
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 6),
                    padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
                    decoration: BoxDecoration(color: const Color(0xFFEFF6FF), borderRadius: BorderRadius.circular(8)),
                    // The button under the text: beside it, large text left no room.
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Numbers fill in by themselves (daily scorecards, Instant Sale, the app). Type a number to '
                          'correct it: what you type beyond the count (e.g. work outside the app) stays added on '
                          'top, and new work keeps counting. Targets stay as typed.'
                          '${_overrides.isEmpty && _extras.isEmpty ? '' : ' ${_overrides.length + _extras.length} '
                              'typed for this month.'}',
                          key: const Key('monthly_edit_note'),
                          style: GoogleFonts.outfit(fontSize: 12.5, color: const Color(0xFF1E3A8A)),
                        ),
                        if (_overrides.isNotEmpty || _extras.isNotEmpty)
                          TextButton(
                            key: const Key('monthly_use_daily_targets'),
                            onPressed: () {
                              setState(() {
                                _overrides.clear();
                                _extras.clear();
                              });
                              // The automatic numbers are put back on save.
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('The typed numbers go back to the automatic ones after you save.'),
                                ),
                              );
                            },
                            child: const Text('Use automatic numbers'),
                          ),
                      ],
                    ),
                  ),
                TabBar(
                  controller: _tabController,
                  isScrollable: true,
                  labelColor: const Color(0xFFDC2626),
                  unselectedLabelColor: const Color(0xFF64748B),
                  indicatorColor: const Color(0xFFDC2626),
                  tabs: const [
                    Tab(text: 'Summary (4)'),
                    Tab(text: 'Social Media'),
                    Tab(text: 'Web & WA & App'),
                    Tab(text: 'Other Targets'),
                    Tab(text: 'Team Performance'),
                  ],
                ),
                const SizedBox(height: 8),
                // Visual Legend Header to distinguish Actual vs Target
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xFF1D4ED8),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: const Text(
                          'ACTUAL',
                          style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                        ),
                      ),
                      const SizedBox(width: 5),
                      Text(
                        'Blue = Achieved',
                        style: GoogleFonts.outfit(
                          fontSize: 12.5,
                          fontWeight: FontWeight.bold,
                          color: const Color(0xFF1E40AF),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xFFB45309),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: const Text(
                          'TARGET',
                          style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                        ),
                      ),
                      const SizedBox(width: 5),
                      Text(
                        'Amber = Goal',
                        style: GoogleFonts.outfit(
                          fontSize: 12.5,
                          fontWeight: FontWeight.bold,
                          color: const Color(0xFF92400E),
                        ),
                      ),
                    ],
                  ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                // Tab 1: Top 4 Summary
                SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      _buildDualInput(
                        title: 'Total Sales and Order',
                        actualLabel: 'Actual (Rs)',
                        actualCtrl: _totalSalesActual,
                        targetLabel: 'Target (Rs)',
                        targetCtrl: _totalSalesTarget,
                      ),
                      _buildDualInput(
                        title: 'Sales Orders',
                        actualLabel: 'Actual Orders',
                        actualCtrl: _salesOrdersActual,
                        targetLabel: 'Target Orders',
                        targetCtrl: _salesOrdersTarget,
                      ),
                      _buildDualInput(
                        title: 'Scheme Conversions',
                        actualLabel: 'Actual (G)',
                        actualCtrl: _schemeConversionsActual,
                        targetLabel: 'Target (G)',
                        targetCtrl: _schemeConversionsTarget,
                      ),
                      _buildDualInput(
                        title: 'Monthly Scheme',
                        actualLabel: 'Actual (Rs)',
                        actualCtrl: _monthlySchemeActual,
                        targetLabel: 'Target (Rs)',
                        targetCtrl: _monthlySchemeTarget,
                      ),
                    ],
                  ),
                ),

                // Tab 2: Social Media (Instagram & Other Social Media)
                SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Instagram',
                        style: GoogleFonts.outfit(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                          color: const Color(0xFF0F172A),
                        ),
                      ),
                      const SizedBox(height: 10),
                      _buildDualInput(
                        title: 'Content Reel',
                        actualLabel: 'Actual Reels',
                        actualCtrl: _instaContentReelActual,
                        targetLabel: 'Target Reels (Days)',
                        targetCtrl: _instaContentReelTarget,
                        roleTag: 'VPE / OTM',
                      ),
                      _buildDualInput(
                        title: 'Product Reel',
                        actualLabel: 'Actual Reels',
                        actualCtrl: _instaProductReelActual,
                        targetLabel: 'Target Reels (Days)',
                        targetCtrl: _instaProductReelTarget,
                        roleTag: 'Ass.VPE / OTM',
                      ),
                      _buildDualInput(
                        title: 'Stories',
                        actualLabel: 'Actual Stories',
                        actualCtrl: _instaStoriesActual,
                        targetLabel: 'Target Stories',
                        targetCtrl: _instaStoriesTarget,
                        roleTag: 'OTM',
                      ),
                      _buildDualInput(
                        title: 'Carousel Post',
                        actualLabel: 'Actual Posts',
                        actualCtrl: _instaCarouselActual,
                        targetLabel: 'Target Posts',
                        targetCtrl: _instaCarouselTarget,
                        roleTag: 'OTM',
                      ),
                      _buildDualInput(
                        title: 'Active Campaign',
                        actualLabel: 'Actual Campaigns',
                        actualCtrl: _instaCampaignActual,
                        targetLabel: 'Target Campaigns',
                        targetCtrl: _instaCampaignTarget,
                        roleTag: 'OTM / GTM Engineer',
                      ),
                      _buildDualInput(
                        title: 'Influencer',
                        actualLabel: 'Actual Collabs',
                        actualCtrl: _instaInfluencerActual,
                        targetLabel: 'Target Collabs',
                        targetCtrl: _instaInfluencerTarget,
                        roleTag: 'OTM / VPE',
                      ),
                      const Divider(height: 28),
                      Text(
                        'Other Social Media',
                        style: GoogleFonts.outfit(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                          color: const Color(0xFF0F172A),
                        ),
                      ),
                      const SizedBox(height: 10),
                      _buildDualInput(
                        title: 'Snapchat',
                        actualLabel: 'Actual Snaps',
                        actualCtrl: _osmSnapchatActual,
                        targetLabel: 'Target Snaps',
                        targetCtrl: _osmSnapchatTarget,
                        roleTag: 'OSH',
                      ),
                      _buildDualInput(
                        title: 'Shorts',
                        actualLabel: 'Actual Shorts',
                        actualCtrl: _osmShortsActual,
                        targetLabel: 'Target Shorts',
                        targetCtrl: _osmShortsTarget,
                        roleTag: 'OTM / VPE',
                      ),
                      _buildDualInput(
                        title: 'LinkedIn',
                        actualLabel: 'Actual Posts',
                        actualCtrl: _osmLinkedinActual,
                        targetLabel: 'Target Posts',
                        targetCtrl: _osmLinkedinTarget,
                        roleTag: 'OTM',
                      ),
                      _buildDualInput(
                        title: 'X Post',
                        actualLabel: 'Actual Posts',
                        actualCtrl: _osmXPostActual,
                        targetLabel: 'Target Posts',
                        targetCtrl: _osmXPostTarget,
                        roleTag: 'OTM',
                      ),
                    ],
                  ),
                ),

                // Tab 3: Web, WhatsApp, App, Google
                SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Listing',
                        style: GoogleFonts.outfit(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                          color: const Color(0xFF0F172A),
                        ),
                      ),
                      const SizedBox(height: 10),
                      _buildDualInput(
                        title: 'MN Listing',
                        actualLabel: 'Actual Listings',
                        actualCtrl: _webMnListingActual,
                        targetLabel: 'Target Listings',
                        targetCtrl: _webMnListingTarget,
                        roleTag: 'OTM / ECE',
                      ),
                      _buildDualInput(
                        title: 'Vadivam Listing',
                        actualLabel: 'Actual Listings',
                        actualCtrl: _webVadivamListingActual,
                        targetLabel: 'Target Listings',
                        targetCtrl: _webVadivamListingTarget,
                        roleTag: 'OTM / ECE',
                      ),
                      _buildDualInput(
                        title: 'Meta Listing',
                        actualLabel: 'Actual Listings',
                        actualCtrl: _metaListingActual,
                        targetLabel: 'Target Listings',
                        targetCtrl: _metaListingTarget,
                        roleTag: 'OTM / ECE',
                      ),
                      _buildDualInput(
                        title: 'Pinterest',
                        actualLabel: 'Actual Pins',
                        actualCtrl: _osmPinterestActual,
                        targetLabel: 'Target Pins',
                        targetCtrl: _osmPinterestTarget,
                        roleTag: 'OTM',
                      ),
                      _buildDualInput(
                        title: 'Campaign',
                        actualLabel: 'Actual Campaigns',
                        actualCtrl: _webCampaignActual,
                        targetLabel: 'Target Campaigns',
                        targetCtrl: _webCampaignTarget,
                        roleTag: 'OTM / GTM Engineer',
                      ),
                      const Divider(height: 28),
                      Text(
                        'WhatsApp',
                        style: GoogleFonts.outfit(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                          color: const Color(0xFF0F172A),
                        ),
                      ),
                      const SizedBox(height: 10),
                      _buildDualInput(
                        title: 'Stories / Status',
                        actualLabel: 'Actual Stories',
                        actualCtrl: _waStoriesActual,
                        targetLabel: 'Target Stories',
                        targetCtrl: _waStoriesTarget,
                        roleTag: 'OTM / OSH',
                      ),
                      _buildDualInput(
                        title: 'Channels',
                        actualLabel: 'Actual Channels',
                        actualCtrl: _waChannelsActual,
                        targetLabel: 'Target Channels',
                        targetCtrl: _waChannelsTarget,
                        roleTag: 'OTM / OS1',
                      ),
                      _buildDualInput(
                        title: 'Campaign',
                        actualLabel: 'Actual Campaigns',
                        actualCtrl: _waCampaignActual,
                        targetLabel: 'Target Campaigns',
                        targetCtrl: _waCampaignTarget,
                        roleTag: 'OTM / GTM Engineer',
                      ),
                      _buildDualInput(
                        title: 'WhatsApp Broadcast',
                        actualLabel: 'Actual Reached',
                        actualCtrl: _waBroadcastActual,
                        targetLabel: 'Target Reached',
                        targetCtrl: _waBroadcastTarget,
                        roleTag: 'OTM',
                      ),
                      const Divider(height: 28),
                      Text(
                        'Mobile App',
                        style: GoogleFonts.outfit(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                          color: const Color(0xFF0F172A),
                        ),
                      ),
                      const SizedBox(height: 10),
                      _buildDualInput(
                        title: 'MN Listing',
                        actualLabel: 'Actual Listings',
                        actualCtrl: _appMnListingActual,
                        targetLabel: 'Target Listings',
                        targetCtrl: _appMnListingTarget,
                        roleTag: 'OTM / ECE',
                      ),
                      _buildDualInput(
                        title: 'Vadivam Listing',
                        actualLabel: 'Actual Listings',
                        actualCtrl: _appVadivamListingActual,
                        targetLabel: 'Target Listings',
                        targetCtrl: _appVadivamListingTarget,
                        roleTag: 'OTM / ECE',
                      ),
                      _buildDualInput(
                        title: 'Campaign',
                        actualLabel: 'Actual Campaigns',
                        actualCtrl: _appCampaignActual,
                        targetLabel: 'Target Campaigns',
                        targetCtrl: _appCampaignTarget,
                        roleTag: 'OTM / GTM Engineer',
                      ),
                      _buildDualInput(
                        title: 'Notification',
                        actualLabel: 'Actual Sent',
                        actualCtrl: _appNotificationActual,
                        targetLabel: 'Target Sent',
                        targetCtrl: _appNotificationTarget,
                        roleTag: 'OTM / ECE',
                      ),
                      const Divider(height: 28),
                      Text(
                        'Google',
                        style: GoogleFonts.outfit(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                          color: const Color(0xFF0F172A),
                        ),
                      ),
                      const SizedBox(height: 10),
                      _buildDualInput(
                        title: 'Blogs',
                        actualLabel: 'Actual Blogs',
                        actualCtrl: _googleBlogsActual,
                        targetLabel: 'Target Blogs',
                        targetCtrl: _googleBlogsTarget,
                        roleTag: 'OTM / OSH',
                      ),
                      _buildDualInput(
                        title: 'Listing',
                        actualLabel: 'Actual Listings',
                        actualCtrl: _googleListingActual,
                        targetLabel: 'Target Listings',
                        targetCtrl: _googleListingTarget,
                        roleTag: 'Ass.VPE / OTM / GTM Engineer',
                      ),
                      _buildDualInput(
                        title: 'Campaign',
                        actualLabel: 'Actual Campaigns',
                        actualCtrl: _googleCampaignActual,
                        targetLabel: 'Target Campaigns',
                        targetCtrl: _googleCampaignTarget,
                        roleTag: 'OTM / GTM Engineer',
                      ),
                    ],
                  ),
                ),

                // Tab 4: Designing & Other Targets
                SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Designing',
                        style: GoogleFonts.outfit(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                          color: const Color(0xFF0F172A),
                        ),
                      ),
                      const SizedBox(height: 10),
                      _buildDualInput(
                        title: 'Design Responses & Feedback',
                        actualLabel: 'Total Responses',
                        actualCtrl: _designResponse,
                        targetLabel: 'Feedback Rating %',
                        targetCtrl: _designFeedbackRating,
                      ),
                      const Divider(height: 28),
                      Text(
                        'Other Targets',
                        style: GoogleFonts.outfit(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                          color: const Color(0xFF0F172A),
                        ),
                      ),
                      const SizedBox(height: 10),
                      _buildDualInput(
                        title: 'MN App Downloads',
                        actualLabel: 'Actual Downloads',
                        actualCtrl: _downloadsMnActual,
                        targetLabel: 'Target Downloads',
                        targetCtrl: _downloadsMnTarget,
                      ),
                      _buildDualInput(
                        title: 'Vadivam App Downloads',
                        actualLabel: 'Actual Downloads',
                        actualCtrl: _downloadsVadivamActual,
                        targetLabel: 'Target Downloads',
                        targetCtrl: _downloadsVadivamTarget,
                      ),
                      _buildDualInput(
                        title: 'MN Followers',
                        actualLabel: 'Actual Followers',
                        actualCtrl: _followersMnActual,
                        targetLabel: 'Target Followers',
                        targetCtrl: _followersMnTarget,
                      ),
                      _buildDualInput(
                        title: 'Vadivam Followers',
                        actualLabel: 'Actual Followers',
                        actualCtrl: _followersVadivamActual,
                        targetLabel: 'Target Followers',
                        targetCtrl: _followersVadivamTarget,
                      ),
                      _buildDualInput(
                        title: 'Google Reviews',
                        actualLabel: 'Actual Reviews',
                        actualCtrl: _googleReviewsActual,
                        targetLabel: 'Target Reviews',
                        targetCtrl: _googleReviewsTarget,
                      ),
                    ],
                  ),
                ),

                // Tab 5: Team Performance
                SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Top Performer Dropdown
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFECFDF5),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFF047857), width: 1.5),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Best Performer (Placed inside Green Circle)',
                              style: GoogleFonts.outfit(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                color: const Color(0xFF047857),
                              ),
                            ),
                            const SizedBox(height: 8),
                            DropdownButtonFormField<String>(
                              value: _topPerformer,
                              decoration: InputDecoration(
                                filled: true,
                                fillColor: Colors.white,
                                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                              ),
                              items: [
                                DropdownMenuItem(value: 'Gokul', child: Text(scorecardSlotName(context, 'Gokul'))),
                                DropdownMenuItem(value: 'Kaaviya', child: Text(scorecardSlotName(context, 'Kaaviya'))),
                                DropdownMenuItem(value: 'Nisha', child: Text(scorecardSlotName(context, 'Nisha'))),
                                DropdownMenuItem(value: 'Asha', child: Text(scorecardSlotName(context, 'Asha'))),
                              ],
                              onChanged: (val) {
                                if (val != null) setState(() => _topPerformer = val);
                              },
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        scorecardSlotName(context, 'Gokul'),
                        style: GoogleFonts.outfit(fontWeight: FontWeight.bold, fontSize: 13),
                      ),
                      const SizedBox(height: 4),
                      _buildTripleInput(
                        'Sales (Rs)',
                        _gokulSales,
                        'Schemes (Rs)',
                        _gokulSchemes,
                        'Gold (g)',
                        _gokulGold,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        scorecardSlotName(context, 'Kaaviya'),
                        style: GoogleFonts.outfit(fontWeight: FontWeight.bold, fontSize: 13),
                      ),
                      const SizedBox(height: 4),
                      _buildTripleInput(
                        'Sales (Rs)',
                        _kaaviyaSales,
                        'Schemes (Rs)',
                        _kaaviyaSchemes,
                        'Gold (g)',
                        _kaaviyaGold,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        scorecardSlotName(context, 'Nisha'),
                        style: GoogleFonts.outfit(fontWeight: FontWeight.bold, fontSize: 13),
                      ),
                      const SizedBox(height: 4),
                      _buildTripleInput(
                        'Sales (Rs)',
                        _nishaSales,
                        'Schemes (Rs)',
                        _nishaSchemes,
                        'Gold (g)',
                        _nishaGold,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        scorecardSlotName(context, 'Asha'),
                        style: GoogleFonts.outfit(fontWeight: FontWeight.bold, fontSize: 13),
                      ),
                      const SizedBox(height: 4),
                      _buildTripleInput('Sales (Rs)', _ashaSales, 'Schemes (Rs)', _ashaSchemes, 'Gold (g)', _ashaGold),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: Color(0xFFE2E8F0))),
            ),
            child: SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFDC2626),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: _submit,
                child: Text(
                  'Save & Update Scorecard',
                  style: GoogleFonts.outfit(fontSize: 14, fontWeight: FontWeight.bold),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDualInput({
    required String title,
    required String actualLabel,
    required TextEditingController actualCtrl,
    required String targetLabel,
    required TextEditingController targetCtrl,
    String? roleTag,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0), width: 1.1),
        boxShadow: const [BoxShadow(color: Color(0x040F172A), blurRadius: 6, offset: Offset(0, 2))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                flex: 3,
                child: Text(
                  title,
                  style: GoogleFonts.outfit(
                    fontSize: 12.5,
                    fontWeight: FontWeight.bold,
                    color: const Color(0xFF0F172A),
                  ),
                ),
              ),
              if (roleTag != null && roleTag.isNotEmpty) ...[
                const SizedBox(width: 6),
                Flexible(
                  flex: 2,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: const Color(0xFFCBD5E1)),
                    ),
                    child: Text(
                      roleTag,
                      style: GoogleFonts.outfit(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF475569),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              // ACTUAL (High Contrast Soft Blue Theme)
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF6FF), // Soft Blue
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFF93C5FD), width: 1.3),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.check_circle, size: 12, color: Color(0xFF1D4ED8)),
                          const SizedBox(width: 4),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                            decoration: BoxDecoration(
                              color: const Color(0xFF1D4ED8),
                              borderRadius: BorderRadius.circular(3),
                            ),
                            child: Text(
                              'ACTUAL',
                              style: GoogleFonts.outfit(fontSize: 11, fontWeight: FontWeight.w800, color: Colors.white),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              actualLabel,
                              style: GoogleFonts.outfit(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF1E40AF),
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        controller: actualCtrl,
                        readOnly: _lockedActuals.contains(actualCtrl),
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        style: GoogleFonts.outfit(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: const Color(0xFF1E3A8A),
                        ),
                        decoration: InputDecoration(
                          isDense: true,
                          filled: true,
                          fillColor: Colors.white,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(7),
                            borderSide: const BorderSide(color: Color(0xFF93C5FD)),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(7),
                            borderSide: const BorderSide(color: Color(0xFF93C5FD)),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(7),
                            borderSide: const BorderSide(color: Color(0xFF1D4ED8), width: 1.5),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              // TARGET (High Contrast Soft Amber Theme)
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFFBEB), // Soft Amber
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFFCD34D), width: 1.3),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.flag, size: 12, color: Color(0xFFB45309)),
                          const SizedBox(width: 4),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                            decoration: BoxDecoration(
                              color: const Color(0xFFB45309),
                              borderRadius: BorderRadius.circular(3),
                            ),
                            child: Text(
                              'TARGET',
                              style: GoogleFonts.outfit(fontSize: 11, fontWeight: FontWeight.w800, color: Colors.white),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              targetLabel,
                              style: GoogleFonts.outfit(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF92400E),
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        controller: targetCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        style: GoogleFonts.outfit(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: const Color(0xFF78350F),
                        ),
                        decoration: InputDecoration(
                          isDense: true,
                          filled: true,
                          fillColor: Colors.white,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(7),
                            borderSide: const BorderSide(color: Color(0xFFFCD34D)),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(7),
                            borderSide: const BorderSide(color: Color(0xFFFCD34D)),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(7),
                            borderSide: const BorderSide(color: Color(0xFFB45309), width: 1.5),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTripleInput(
    String label1,
    TextEditingController ctrl1,
    String label2,
    TextEditingController ctrl2,
    String label3,
    TextEditingController ctrl3,
  ) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: const Color(0xFFECFDF5),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFA7F3D0)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label1,
                    style: GoogleFonts.outfit(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: const Color(0xFF047857),
                    ),
                  ),
                  const SizedBox(height: 4),
                  TextField(
                    controller: ctrl1,
                    readOnly: _lockedActuals.contains(ctrl1),
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    style: GoogleFonts.outfit(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: const Color(0xFF047857),
                    ),
                    decoration: InputDecoration(
                      isDense: true,
                      filled: true,
                      fillColor: Colors.white,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(6),
                        borderSide: const BorderSide(color: Color(0xFFA7F3D0)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: const Color(0xFFEFF6FF),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFBAE6FD)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label2,
                    style: GoogleFonts.outfit(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: const Color(0xFF0284C7),
                    ),
                  ),
                  const SizedBox(height: 4),
                  TextField(
                    controller: ctrl2,
                    readOnly: _lockedActuals.contains(ctrl2),
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    style: GoogleFonts.outfit(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: const Color(0xFF0284C7),
                    ),
                    decoration: InputDecoration(
                      isDense: true,
                      filled: true,
                      fillColor: Colors.white,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(6),
                        borderSide: const BorderSide(color: Color(0xFFBAE6FD)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFFDE68A)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label3,
                    style: GoogleFonts.outfit(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: const Color(0xFFD97706),
                    ),
                  ),
                  const SizedBox(height: 4),
                  TextField(
                    controller: ctrl3,
                    readOnly: _lockedActuals.contains(ctrl3),
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    style: GoogleFonts.outfit(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: const Color(0xFFD97706),
                    ),
                    decoration: InputDecoration(
                      isDense: true,
                      filled: true,
                      fillColor: Colors.white,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(6),
                        borderSide: const BorderSide(color: Color(0xFFFDE68A)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
