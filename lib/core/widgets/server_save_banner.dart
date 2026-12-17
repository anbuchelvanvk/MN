import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import '../../providers/ecosystem_provider.dart';

/// A bar at the top of the app when changes are NOT reaching the server:
/// - this device is signed in to the app but not to the server, or
/// - a save was just refused / failed.
/// Without it, a failed save looked exactly like a saved one.
class ServerSaveBanner extends StatefulWidget {
  final Widget child;

  /// Called when the person taps "Sign in again" (the app signs them out).
  final void Function(BuildContext context)? onSignInAgain;
  const ServerSaveBanner({super.key, required this.child, this.onSignInAgain});

  /// How long the device may stay unlinked before the bar shows
  /// (Firebase restores its sign-in a moment after the app opens).
  static Duration grace = const Duration(seconds: 8);

  @override
  State<ServerSaveBanner> createState() => _ServerSaveBannerState();
}

class _ServerSaveBannerState extends State<ServerSaveBanner> {
  Timer? _timer;
  bool _graceOver = false;
  bool _wasLinked = true;

  void _armGrace() {
    _timer?.cancel();
    _graceOver = false;
    _timer = Timer(ServerSaveBanner.grace, () {
      if (mounted) setState(() => _graceOver = true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    final linked = eco.serverLinked;
    if (!linked && _wasLinked) _armGrace();
    if (linked) {
      _timer?.cancel();
      _graceOver = false;
    }
    _wasLinked = linked;

    String? text;
    var signIn = false;
    if (eco.isLoggedIn && !linked && _graceOver) {
      text = 'Not connected to the server. Changes on this device are not being saved.';
      signIn = true;
    } else if (eco.isLoggedIn && eco.saveProblem != null) {
      text = eco.saveProblem;
      signIn = !linked;
    }
    if (text == null) return widget.child;

    return Column(
      children: [
        Material(
          key: const Key('server_save_banner'),
          color: const Color(0xFFB91C1C),
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
              child: Row(
                children: [
                  const Icon(Icons.cloud_off_rounded, color: Colors.white, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(text,
                        style: GoogleFonts.outfit(fontSize: 13, fontWeight: FontWeight.w600, color: Colors.white)),
                  ),
                  if (signIn && widget.onSignInAgain != null)
                    TextButton(
                      key: const Key('server_sign_in_again'),
                      onPressed: () => widget.onSignInAgain!(context),
                      style: TextButton.styleFrom(foregroundColor: Colors.white),
                      child: const Text('Sign in again'),
                    )
                  else
                    IconButton(
                      tooltip: 'Close',
                      key: const Key('server_save_dismiss'),
                      onPressed: eco.clearSaveProblem,
                      icon: const Icon(Icons.close_rounded, color: Colors.white),
                    ),
                ],
              ),
            ),
          ),
        ),
        Expanded(
          child: MediaQuery.removePadding(context: context, removeTop: true, child: widget.child),
        ),
      ],
    );
  }
}
