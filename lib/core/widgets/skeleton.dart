import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// Grey outlines of the cards that are on their way, gently pulsing, in
/// place of a lone spinner: the screen shows its shape at once and feels
/// faster. Screen readers hear "Loading".
class SkeletonList extends StatefulWidget {
  final int cards;
  final double cardHeight;
  final EdgeInsetsGeometry padding;
  const SkeletonList({super.key, this.cards = 5, this.cardHeight = 76, this.padding = const EdgeInsets.all(16)});

  @override
  State<SkeletonList> createState() => _SkeletonListState();
}

class _SkeletonListState extends State<SkeletonList> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Loading',
      liveRegion: true,
      child: ExcludeSemantics(
        child: FadeTransition(
          opacity: Tween<double>(begin: 0.45, end: 1).animate(_pulse),
          child: ListView.separated(
            padding: widget.padding,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: widget.cards,
            separatorBuilder: (_, __) => const SizedBox(height: 12),
            itemBuilder: (_, i) => Container(
              height: widget.cardHeight,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.pureWhite,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: const BoxDecoration(color: Color(0xFFECE6EE), shape: BoxShape.circle),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        FractionallySizedBox(widthFactor: i.isEven ? 0.7 : 0.55, child: const _Bar(height: 12)),
                        const SizedBox(height: 8),
                        FractionallySizedBox(widthFactor: i.isEven ? 0.45 : 0.6, child: const _Bar(height: 10)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  final double height;
  const _Bar({required this.height});

  @override
  Widget build(BuildContext context) => Container(
        height: height,
        decoration: BoxDecoration(color: const Color(0xFFECE6EE), borderRadius: BorderRadius.circular(6)),
      );
}
