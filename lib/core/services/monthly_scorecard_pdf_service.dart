import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:intl/intl.dart';
import '../models/monthly_scorecard_model.dart';

class MonthlyScorecardPdfService {
  static final NumberFormat _currFmt = NumberFormat.currency(locale: 'en_IN', symbol: 'Rs. ', decimalDigits: 0);
  static final NumberFormat _numFmt = NumberFormat('#,##,###');

  static String _formatCurrency(double val) {
    return _currFmt.format(val).replaceAll('Rs.', 'Rs. ');
  }

  static String _formatNum(num val) {
    return _numFmt.format(val);
  }

  static String _formatValue(num val) {
    if (val >= 10000) {
      return '${(val / 1000).toStringAsFixed(0)}k';
    } else if (val >= 1000) {
      if (val % 1000 == 0) return '${(val / 1000).toStringAsFixed(0)}k';
      return '${(val / 1000).toStringAsFixed(1)}k';
    } else if (val >= 0 && val < 10 && val == val.roundToDouble()) {
      return '0${val.toInt()}';
    }
    return val.toString();
  }

  /// Generates the complete PDF using the authentic template from the user
  /// with exact aspect ratio (595.276 x 2229.74 pt), authentic icons, zero extra space,
  /// and dynamic data overlay.
  /// [names] maps a member slot (Gokul, Kaaviya, Nisha, Asha) to the person
  /// holding that role now, for the "best performer" text.
  /// [team] is everyone in the online team (ScorecardSync.teamIn), for the
  /// Performance box; without it the template's four stay.
  static Future<Uint8List> generatePdf(
    MonthlyScorecardModel model, {
    Map<String, String> names = const {},
    List<({String id, String name, String role, num sales, num schemes, num grams})> team = const [],
  }) async {
    Uint8List bgBytes;
    try {
      final data = await rootBundle.load('assets/scorecard_template_bg.png');
      bgBytes = data.buffer.asUint8List();
    } catch (_) {
      final file = File('assets/scorecard_template_bg.png');
      if (file.existsSync()) {
        bgBytes = file.readAsBytesSync();
      } else {
        bgBytes = Uint8List(0);
      }
    }

    pw.Font? ttfRegular;
    pw.Font? ttfBold;
    try {
      final regData = await rootBundle.load('assets/fonts/GoogleSans-Regular.ttf');
      ttfRegular = pw.Font.ttf(regData);
      final boldData = await rootBundle.load('assets/fonts/GoogleSans-Bold.ttf');
      ttfBold = pw.Font.ttf(boldData);
    } catch (_) {
      ttfRegular = pw.Font.helvetica();
      ttfBold = pw.Font.helveticaBold();
    }

    final pdf = pw.Document(
      theme: pw.ThemeData.withFont(
        base: ttfRegular,
        bold: ttfBold,
      ),
    );
    final customFormat = const PdfPageFormat(595.276, 2229.74, marginAll: 0);

    final redColor = PdfColor.fromHex('#DC2626');
    final greenColor = PdfColor.fromHex('#047857');
    final blueColor = PdfColor.fromHex('#1D4ED8');
    final orangeColor = PdfColor.fromHex('#EA580C');

    pw.Widget buildCircleActual(double cx, double top, num actual, num target, {bool isSpecialAmber = false, double fontSize = 14}) {
      PdfColor color;
      if (isSpecialAmber) {
        color = orangeColor;
      } else if (actual < target) {
        color = redColor;
      } else if (actual == target) {
        color = greenColor;
      } else {
        color = blueColor;
      }

      return pw.Positioned(
        left: cx - 28,
        top: top,
        child: pw.SizedBox(
          width: 56,
          child: pw.Column(
            children: [
              pw.Text(
                _formatValue(actual),
                style: pw.TextStyle(fontSize: fontSize, fontWeight: pw.FontWeight.bold, color: color),
              ),
            ],
          ),
        ),
      );
    }

    // The target under the line, over the one printed in the template.
    // [mid] is how far below the actual's top the printed one is centred.
    pw.Widget buildTarget(double cx, double top, num target, {double mid = 33.4, double size = 10.5}) {
      final line = size * 1.27;
      return pw.Positioned(
        left: cx - 23,
        top: top + mid - line / 2,
        child: pw.SizedBox(
          width: 46,
          height: line,
          child: pw.Stack(
            children: [
              // Only as high as the number: the name is printed just below.
              pw.Positioned(
                left: 3,
                top: (line - size) / 2,
                child: pw.Container(
                  width: 40,
                  height: size + 1,
                  // The big circles at the bottom are white inside.
                  color: size > 11 ? PdfColors.white : const PdfColor.fromInt(0xFFF9FAFA),
                ),
              ),
              pw.Center(
                child: pw.Text(
                  target < 10 && target == target.roundToDouble() ? '0${target.toInt()}' : '${target.round()}',
                  style: pw.TextStyle(
                    fontSize: size,
                    fontWeight: pw.FontWeight.bold,
                    color: PdfColor.fromHex('#1B6B47'),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    // Hides a part of the template that is no longer on the scorecard.
    pw.Widget cover(double left, double top, double width, double height) => pw.Positioned(
          left: left,
          top: top,
          child: pw.Container(width: width, height: height, color: const PdfColor.fromInt(0xFFF9FAFA)),
        );

    // Writes a new name over the one printed inside a circle.
    pw.Widget relabel(double cx, double top, String text) => pw.Positioned(
          left: cx - 24,
          top: top,
          child: pw.Container(
            width: 48,
            height: 7,
            color: PdfColors.white,
            alignment: pw.Alignment.center,
            child: pw.Text(text, style: const pw.TextStyle(fontSize: 5, color: PdfColors.grey700)),
          ),
        );

    pw.Widget buildPill(double left, double top, int percentage) {
      // Sector percentage colors:
      // >= 95% is Green, 50% to < 95% is Orange, < 50% is Red
      final color = percentage >= 95
          ? greenColor
          : (percentage >= 50 ? orangeColor : redColor);
      return pw.Positioned(
        left: left,
        top: top,
        child: pw.Container(
          width: 40,
          height: 18,
          decoration: pw.BoxDecoration(
            color: color,
            borderRadius: const pw.BorderRadius.all(pw.Radius.circular(3.5)),
          ),
          child: pw.Center(
            child: pw.Text(
              '$percentage%',
              style: pw.TextStyle(
                fontSize: 9.5,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.white,
              ),
            ),
          ),
        ),
      );
    }

    pdf.addPage(
      pw.Page(
        pageFormat: customFormat,
        build: (pw.Context context) {
          return pw.Stack(
            children: [
              // Solid white page, so shared images are never black/transparent.
              pw.Positioned.fill(child: pw.Container(color: PdfColors.white)),
              // 1. Template Background with Authentic Icons & Design Layout
              if (bgBytes.isNotEmpty)
                pw.Positioned.fill(
                  child: pw.Image(
                    pw.MemoryImage(bgBytes),
                    fit: pw.BoxFit.fill,
                  ),
                ),

              // 2. Date Range Subtitle
              pw.Positioned(
                left: 0,
                right: 0,
                top: 98,
                child: pw.Center(
                  child: pw.Text(
                    model.dateRangeTitle,
                    style: pw.TextStyle(
                      fontSize: 13.5,
                      fontWeight: pw.FontWeight.bold,
                      color: PdfColor.fromHex('#1E293B'),
                    ),
                  ),
                ),
              ),

              // 3. Top 4 Summary Cards Actual Values
              pw.Positioned(
                left: 44.5,
                top: 172,
                child: pw.Text(
                  _formatNum(model.totalSalesActual),
                  style: pw.TextStyle(fontSize: 27, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
                ),
              ),
              pw.Positioned(
                left: 354.2,
                top: 168,
                child: pw.Text(
                  '${model.salesOrdersActual}',
                  style: pw.TextStyle(fontSize: 29, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
                ),
              ),
              pw.Positioned(
                left: 44.1,
                top: 295,
                child: pw.Text(
                  '${model.schemeConversionsActual.toStringAsFixed(3)}G',
                  style: pw.TextStyle(fontSize: 25, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
                ),
              ),
              pw.Positioned(
                left: 298.2,
                top: 295,
                child: pw.Text(
                  _formatNum(model.monthlySchemeActual),
                  style: pw.TextStyle(fontSize: 25, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
                ),
              ),

              // 4. Category Percentage Pills
              buildPill(252, 406, model.instaPercentage),
              buildPill(242, 634, model.webPercentage),
              buildPill(268, 852, model.waPercentage),
              buildPill(278, 1056, model.appPercentage),
              buildPill(228, 1261, model.googlePercentage),
              buildPill(385, 1471, model.osmPercentage),
              buildPill(266, 1698, model.designFeedbackRating),

              // 5. Instagram Metrics
              buildCircleActual(75, 498, model.instaContentReelActual, model.instaContentReelTarget),
              buildCircleActual(162, 498, model.instaProductReelActual, model.instaProductReelTarget),
              buildCircleActual(250, 498, model.instaStoriesActual, model.instaStoriesTarget),
              buildCircleActual(337, 498, model.instaCarouselActual, model.instaCarouselTarget),
              buildCircleActual(425, 498, model.instaCampaignActual, model.instaCampaignTarget),
              buildCircleActual(512, 498, model.instaInfluencerActual, model.instaInfluencerTarget),

              // 6. Website Metrics
              // (Every website listing, both brands, in the first circle.)
              relabel(195.5, 769.5, 'Website Listing'),
              buildCircleActual(195, 730, model.websiteListingActual, model.websiteListingTarget),
              relabel(304.5, 769.5, 'App Listing'),
              buildCircleActual(304, 730, model.appMnListingActual, model.appMnListingTarget),
              buildCircleActual(412, 730, model.webCampaignActual, model.webCampaignTarget),

              // 7. WhatsApp Metrics
              buildCircleActual(159, 938, model.waStoriesActual, model.waStoriesTarget),
              buildCircleActual(260, 938, model.waChannelsActual, model.waChannelsTarget),
              buildCircleActual(357, 938, model.waCampaignActual, model.waCampaignTarget),
              buildCircleActual(463, 938, model.waBroadcastActual, model.waBroadcastTarget),

              // 8. Mobile App Metrics
              // Mobile App: only Campaign and Notification now (App listings
              // are under Listing).
              cover(95, 1116, 217, 112),
              buildCircleActual(370, 1142, model.appCampaignActual, model.appCampaignTarget),
              buildCircleActual(484, 1142, model.appNotificationActual, model.appNotificationTarget),

              // 9. Google Metrics
              buildCircleActual(191, 1354, model.googleBlogsActual, model.googleBlogsTarget, isSpecialAmber: true),
              // Google: Blogs (2 a week, 8 a month) and Campaign; Google
              // listings are under Listing.
              cover(252, 1328, 138, 114),
              buildCircleActual(442, 1354, model.googleCampaignActual, model.googleCampaignTarget),

              // 10. Other Social Media Metrics
              buildCircleActual(119, 1563, model.osmSnapchatActual, model.osmSnapchatTarget),
              buildCircleActual(207, 1563, model.osmPinterestActual, model.osmPinterestTarget),
              buildCircleActual(297, 1563, model.osmShortsActual, model.osmShortsTarget),
              buildCircleActual(384, 1563, model.osmLinkedinActual, model.osmLinkedinTarget),
              buildCircleActual(477, 1563, model.osmXPostActual, model.osmXPostTarget),

              // 11. Designing Response (Placed inside the green box at left: 65.86, top: 1774, width: 88.8)
              pw.Positioned(
                left: 65.86,
                top: 1774,
                child: pw.SizedBox(
                  width: 88.8,
                  child: pw.Center(
                    child: pw.Text(
                      '${model.designResponse}',
                      style: pw.TextStyle(
                        fontSize: 32,
                        fontWeight: pw.FontWeight.bold,
                        color: PdfColors.white,
                      ),
                    ),
                  ),
                ),
              ),

              // 12. Other Targets (5 Bottom Circles)
              buildCircleActual(84, 1898, model.downloadsMnActual, model.downloadsMnTarget, fontSize: 15),
              buildCircleActual(192, 1898, model.downloadsVadivamActual, model.downloadsVadivamTarget, fontSize: 15),
              buildCircleActual(300, 1898, model.followersMnActual, model.followersMnTarget, fontSize: 15),
              buildCircleActual(412, 1898, model.followersVadivamActual, model.followersVadivamTarget, fontSize: 15),
              buildCircleActual(521, 1898, model.googleReviewsActual, model.googleReviewsTarget, fontSize: 15),

              // Every circle's own target.
              for (final (cx, t) in <(double, num)>[
                (75, model.instaContentReelTarget),
                (162, model.instaProductReelTarget),
                (250, model.instaStoriesTarget),
                (337, model.instaCarouselTarget),
                (425, model.instaCampaignTarget),
                (512, model.instaInfluencerTarget),
              ])
                buildTarget(cx, 498, t, mid: 32.1),
              for (final (cx, top, t) in <(double, double, num)>[
                (195, 730, model.websiteListingTarget),
                (304, 730, model.appMnListingTarget),
                (412, 730, model.webCampaignTarget),
                (159, 938, model.waStoriesTarget),
                (260, 938, model.waChannelsTarget),
                (357, 938, model.waCampaignTarget),
                (463, 938, model.waBroadcastTarget),
                (370, 1142, model.appCampaignTarget),
                (484, 1142, model.appNotificationTarget),
                (191, 1354, model.googleBlogsTarget),
                (442, 1354, model.googleCampaignTarget),
                (119, 1563, model.osmSnapchatTarget),
                (207, 1563, model.osmPinterestTarget),
                (297, 1563, model.osmShortsTarget),
                (384, 1563, model.osmLinkedinTarget),
                (477, 1563, model.osmXPostTarget),
              ])
                buildTarget(cx, top, t, mid: top == 1142 || top == 1354 ? 34.4 : 33.4),
              for (final (cx, t) in <(double, num)>[
                (84, model.downloadsMnTarget),
                (192, model.downloadsVadivamTarget),
                (300, model.followersMnTarget),
                (412, model.followersVadivamTarget),
                (521, model.googleReviewsTarget),
              ])
                buildTarget(cx, 1898, t, mid: 46, size: 13),

              // 13. Performance Section
              // Top performer name inside green circle
              pw.Positioned(
                left: 450,
                top: 2088,
                child: pw.SizedBox(
                  width: 100,
                  child: pw.Center(
                    child: pw.Text(
                      names[model.topPerformer] ??
                          (model.topPerformer.isNotEmpty
                              ? model.topPerformer[0].toUpperCase() + model.topPerformer.substring(1)
                              : 'Gokul'),
                      style: pw.TextStyle(fontSize: 14.5, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
                    ),
                  ),
                ),
              ),

              // Member Stats
              if (team.isNotEmpty) _teamPdf(team) else ...[
              // Gokul
              _buildMemberStatPdf(53.9, 2146, model.gokulSales, model.gokulSchemes, model.gokulGold, isTop: model.topPerformer.toLowerCase() == 'gokul'),
              // Kaaviya
              _buildMemberStatPdf(164.2, 2146, model.kaaviyaSales, model.kaaviyaSchemes, model.kaaviyaGold, isTop: model.topPerformer.toLowerCase() == 'kaaviya'),
              // Nisha
              _buildMemberStatPdf(274.6, 2146, model.nishaSales, model.nishaSchemes, model.nishaGold, isTop: model.topPerformer.toLowerCase() == 'nisha'),
              // Asha
              _buildMemberStatPdf(384.6, 2146, model.ashaSales, model.ashaSchemes, model.ashaGold, isTop: model.topPerformer.toLowerCase() == 'asha'),
              ],
            ],
          );
        },
      ),
    );

    return pdf.save();
  }

  /// Everyone in the online team, over the template's four boxes.
  static pw.Widget _teamPdf(
    List<({String id, String name, String role, num sales, num schemes, num grams})> team,
  ) {
    pw.Widget person(({String id, String name, String role, num sales, num schemes, num grams}) p) => pw.SizedBox(
      width: 92,
      height: 46,
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            p.name.trim().split(RegExp(r'\s+')).first,
            maxLines: 1,
            style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold, color: PdfColors.black),
          ),
          pw.Text(
            _formatCurrency(p.sales.toDouble()),
            style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: PdfColor.fromHex('#047857')),
          ),
          pw.Text(
            'Schemes ${_formatCurrency(p.schemes.toDouble())}',
            maxLines: 1,
            style: const pw.TextStyle(fontSize: 7, color: PdfColors.grey700),
          ),
          pw.Text(
            'Gold ${p.grams > 0 ? '${p.grams.toStringAsFixed(3)}g' : '0g'}',
            style: const pw.TextStyle(fontSize: 7, color: PdfColors.grey700),
          ),
        ],
      ),
    );
    return pw.Positioned(
      left: 16,
      top: 2030,
      child: pw.Container(
        width: 414,
        height: 196,
        color: PdfColors.white,
        padding: const pw.EdgeInsets.fromLTRB(24, 6, 8, 0),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text('Performance', style: const pw.TextStyle(fontSize: 17)),
            pw.SizedBox(height: 6),
            // Shrinks to fit when the team is larger than the box.
            pw.Expanded(
              child: pw.FittedBox(
                fit: pw.BoxFit.scaleDown,
                alignment: pw.Alignment.topLeft,
                child: pw.SizedBox(
                  width: 380,
                  child: pw.Wrap(spacing: 4, children: [for (final p in team) person(p)]),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static pw.Widget _buildMemberStatPdf(
    double left,
    double top,
    double sales,
    double schemes,
    double gold, {
    required bool isTop,
  }) {
    final statusColor = isTop ? PdfColor.fromHex('#047857') : PdfColor.fromHex('#DC2626');
    return pw.Positioned(
      left: left,
      top: top,
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            _formatCurrency(sales),
            style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: statusColor),
          ),
          pw.SizedBox(height: 1),
          pw.Text(_formatCurrency(schemes), style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
          pw.SizedBox(height: 1),
          pw.Text(
            gold > 0 ? '${gold.toStringAsFixed(3)}g' : '0g',
            style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey800),
          ),
        ],
      ),
    );
  }
}
