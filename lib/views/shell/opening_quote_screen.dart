import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import '../../core/services/opening_quote_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/mn_app_bar.dart';
import '../../core/widgets/pillar_kit.dart';
import '../../models/employee_model.dart';
import '../../providers/ecosystem_provider.dart';

/// Only the CEO and the OTM set the opening-screen quote.
bool canSetOpeningQuote(Employee e) => e.isCeo || e.isOtm || e.roleCode.toUpperCase() == 'OTM';

/// CEO / OTM: set the motivational quote everyone sees when the app opens.
class OpeningQuoteScreen extends StatefulWidget {
  const OpeningQuoteScreen({super.key});

  @override
  State<OpeningQuoteScreen> createState() => _OpeningQuoteScreenState();
}

class _OpeningQuoteScreenState extends State<OpeningQuoteScreen> {
  final _text = TextEditingController();
  final _author = TextEditingController();
  OpeningQuote? _current;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    OpeningQuoteService.refresh().then((q) {
      if (!mounted) return;
      setState(() {
        _current = q;
        if (q.isCustom) {
          _text.text = q.text;
          _author.text = q.author;
        }
      });
    });
  }

  @override
  void dispose() {
    _text.dispose();
    _author.dispose();
    super.dispose();
  }

  Future<void> _save(Employee me) async {
    final text = _text.text.trim();
    if (text.isEmpty) return;
    setState(() => _busy = true);
    try {
      await OpeningQuoteService.save(text: text, author: _author.text, byEmpId: me.id, byName: me.name);
      if (!mounted) return;
      setState(() => _current = OpeningQuote(text, _author.text.trim(), setBy: me.name));
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Saved. Everyone sees this quote when they open the app.')),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not save: $e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _useMonthly(Employee me) async {
    setState(() => _busy = true);
    try {
      await OpeningQuoteService.clear(byEmpId: me.id, byName: me.name);
      if (!mounted) return;
      _text.clear();
      _author.clear();
      setState(() => _current = OpeningQuoteService.monthly());
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Back to the built-in quote of the month.')),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not change: $e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = context.watch<EcosystemProvider>().currentEmployee;
    final allowed = canSetOpeningQuote(me);
    final cur = _current;
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: const MnAppBar(title: 'Opening Quote', subtitle: 'Shown when anyone opens the app'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          // Preview of what everyone sees now.
          Container(
            key: const Key('quote_preview'),
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
            decoration: BoxDecoration(gradient: AppColors.heroGradient, borderRadius: BorderRadius.circular(22)),
            child: Column(
              children: [
                const Icon(Icons.format_quote_rounded, color: Colors.white70, size: 28),
                const SizedBox(height: 6),
                Text(
                  cur?.text ?? '…',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.outfit(fontSize: 17, height: 1.4, fontWeight: FontWeight.w600, color: Colors.white),
                ),
                if ((cur?.author ?? '').isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text('— ${cur!.author}',
                      style: GoogleFonts.outfit(fontSize: 13, color: Colors.white.withOpacity(0.8))),
                ],
                const SizedBox(height: 10),
                Text(
                  cur == null
                      ? ''
                      : (cur.isCustom ? 'Set by ${cur.setBy}' : 'Built-in quote of the month (none set)'),
                  style: GoogleFonts.outfit(fontSize: 11.5, color: Colors.white70),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          if (!allowed)
            const KitEmptyState(
              icon: Icons.lock_rounded,
              title: 'Only the CEO or the OTM can change this',
              message: 'Everyone sees this quote on the opening screen.',
            )
          else ...[
            const KitSectionHeader('New quote', subtitle: 'Stays until you change it'),
            const SizedBox(height: 10),
            TextField(
              key: const Key('quote_text'),
              controller: _text,
              minLines: 2,
              maxLines: 4,
              maxLength: 160,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'Quote',
                hintText: 'e.g. Together we shine brighter than any jewel.',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 6),
            TextField(
              key: const Key('quote_author'),
              controller: _author,
              maxLength: 40,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'By (optional)',
                hintText: 'e.g. M N Naveenraaj',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              key: const Key('quote_save'),
              onPressed: _busy || _text.text.trim().isEmpty ? null : () => _save(me),
              icon: const Icon(Icons.check_rounded),
              label: const Text('Save for everyone'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              key: const Key('quote_use_monthly'),
              onPressed: _busy || cur == null || !cur.isCustom ? null : () => _useMonthly(me),
              icon: const Icon(Icons.autorenew_rounded),
              label: const Text('Use the built-in monthly quotes'),
            ),
          ],
        ],
      ),
    );
  }
}
