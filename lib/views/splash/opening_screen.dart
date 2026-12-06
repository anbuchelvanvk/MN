import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/services/opening_quote_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/mn_brand_logo.dart';

/// The opening screen: the MN Family logo with a motivational quote below,
/// shown briefly ([duration]) every time the app starts, then [onDone] runs.
class OpeningScreen extends StatefulWidget {
  /// How long the opening screen stays. Tests set it to zero.
  static Duration duration = const Duration(milliseconds: 1500);

  final VoidCallback onDone;
  const OpeningScreen({super.key, required this.onDone});

  @override
  State<OpeningScreen> createState() => _OpeningScreenState();
}

class _OpeningScreenState extends State<OpeningScreen> with SingleTickerProviderStateMixin {
  OpeningQuote? _quote;
  Timer? _timer;
  late final AnimationController _progress;

  @override
  void initState() {
    super.initState();
    _progress = AnimationController(vsync: this, duration: OpeningScreen.duration)..forward();
    _timer = Timer(OpeningScreen.duration, () {
      if (mounted) widget.onDone();
    });
    // Show what this phone already knows at once, then the latest from the
    // server if it arrives while the screen is up.
    OpeningQuoteService.cachedOrMonthly().then((q) {
      if (mounted && _quote == null) setState(() => _quote = q);
    });
    OpeningQuoteService.refresh().then((q) {
      if (mounted) setState(() => _quote = q);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = _quote;
    return Scaffold(
      body: Container(
        width: double.infinity,
        decoration: const BoxDecoration(gradient: AppColors.heroGradient),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(28, 24, 28, 28),
            child: Column(
              children: [
                const Spacer(flex: 3),
                const MnBrandLogo(key: Key('opening_logo'), size: 116, onDark: true, circle: true),
                const SizedBox(height: 18),
                Text(
                  'MN Family',
                  style: GoogleFonts.outfit(fontSize: 32, fontWeight: FontWeight.w800, color: Colors.white),
                ),
                const SizedBox(height: 4),
                Text(
                  'MN Jewel Park',
                  style: GoogleFonts.outfit(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 2,
                    color: Colors.white.withOpacity(0.75),
                  ),
                ),
                const Spacer(flex: 2),
                AnimatedOpacity(
                  duration: const Duration(milliseconds: 400),
                  opacity: q == null ? 0 : 1,
                  child: Container(
                    key: const Key('opening_quote'),
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.12),
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(color: Colors.white.withOpacity(0.22)),
                    ),
                    child: Column(
                      children: [
                        Icon(Icons.format_quote_rounded, color: Colors.white.withOpacity(0.8), size: 30),
                        const SizedBox(height: 6),
                        Text(
                          q?.text ?? '',
                          textAlign: TextAlign.center,
                          style: GoogleFonts.outfit(
                            fontSize: 18,
                            height: 1.4,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                        if ((q?.author ?? '').isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Text(
                            '— ${q!.author}',
                            textAlign: TextAlign.center,
                            style: GoogleFonts.outfit(fontSize: 13.5, color: Colors.white.withOpacity(0.8)),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const Spacer(flex: 2),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: AnimatedBuilder(
                    animation: _progress,
                    builder: (_, __) => LinearProgressIndicator(
                      value: _progress.value,
                      minHeight: 4,
                      backgroundColor: Colors.white.withOpacity(0.18),
                      valueColor: const AlwaysStoppedAnimation(Colors.white),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
