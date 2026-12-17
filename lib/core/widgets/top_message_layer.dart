import 'package:flutter/material.dart';

/// Shows every SnackBar above all pages, pop-ups and dialogs.
///
/// Flutter shows a SnackBar only in the outermost Scaffold. Each page's
/// Scaffold sits under the navigator, so a message shown while a bottom
/// sheet or dialog is open ("This duty needs a photo as proof...") was
/// drawn under the pop-up and could not be seen. This transparent Scaffold
/// wraps the navigator, making it the outermost one: messages now appear on
/// top of everything. It draws nothing else and resizes for the keyboard
/// the same way the pages did, so messages stay above the keyboard too.
class TopMessageLayer extends StatelessWidget {
  final Widget child;
  const TopMessageLayer({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: const Key('top_message_layer'),
      backgroundColor: Colors.transparent,
      body: child,
    );
  }
}
