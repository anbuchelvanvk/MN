import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// "Removed. [Undo]" at the bottom for a few seconds, after the person
/// removed something by mistake. Replaces "Are you sure? This cannot be
/// undone." style messages where the item can be put back.
void showUndoSnack(BuildContext context, String message, VoidCallback onUndo) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  HapticFeedback.mediumImpact();
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 6),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () {
            HapticFeedback.selectionClick();
            onUndo();
          },
        ),
      ),
    );
}
