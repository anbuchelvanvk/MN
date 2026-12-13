import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/ecosystem_provider.dart';
import '../theme/app_colors.dart';
import 'mn_app_bar.dart';
import 'pillar_kit.dart';

/// Score Card and Media Review are for the CEO, the Online Department and
/// the outside support staff only. Anyone else who reaches the page (an old
/// link, say) sees this instead of its contents.
Widget? onlineOnlyGate(BuildContext context, String title) {
  if (context.watch<EcosystemProvider>().canSeeOnlineReviews) return null;
  return Scaffold(
    key: const Key('online_only_gate'),
    backgroundColor: AppColors.canvas,
    appBar: MnAppBar(title: title),
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.lock_outline_rounded, size: 48, color: AppColors.textMuted),
            const SizedBox(height: 12),
            Text('For the Online Department', style: kitTitle(17), textAlign: TextAlign.center),
            const SizedBox(height: 6),
            Text('$title is for the CEO, the Online Department and the outside support staff.',
                style: kitBody(13), textAlign: TextAlign.center),
          ],
        ),
      ),
    ),
  );
}
