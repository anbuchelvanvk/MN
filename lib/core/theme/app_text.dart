import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'app_colors.dart';

/// The app's text sizes in one place. Use these for new and reworked screens
/// instead of a fresh GoogleFonts.outfit(fontSize: ...) each time, so text
/// stays consistent (the app had grown 39 different sizes) and can be tuned
/// from here.
///
///   Text('Today', style: AppText.heading)
///   Text(note, style: AppText.body.copyWith(color: AppColors.textSecondary))
class AppText {
  AppText._();

  /// Screen titles.
  static TextStyle get title =>
      GoogleFonts.outfit(fontSize: 20, fontWeight: FontWeight.w800, color: AppColors.textPrimary, height: 1.2);

  /// Section headings and card titles.
  static TextStyle get heading =>
      GoogleFonts.outfit(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.textPrimary, height: 1.25);

  /// Normal reading text. 14: comfortable for every age on a phone.
  static TextStyle get body =>
      GoogleFonts.outfit(fontSize: 14, fontWeight: FontWeight.w500, color: AppColors.textPrimary, height: 1.4);

  /// Field names, buttons, tabs.
  static TextStyle get label =>
      GoogleFonts.outfit(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.textPrimary);

  /// Small helper lines under something else (dates, hints). Never smaller.
  static TextStyle get caption =>
      GoogleFonts.outfit(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.textMuted, height: 1.35);

  /// Figures: amounts, counts, scores (digits line up in columns).
  static TextStyle get number => GoogleFonts.outfit(
        fontSize: 16,
        fontWeight: FontWeight.w800,
        color: AppColors.textPrimary,
        fontFeatures: const [FontFeature.tabularFigures()],
      );
}
