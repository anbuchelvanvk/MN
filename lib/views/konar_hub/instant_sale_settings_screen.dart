import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/mn_app_bar.dart';
import '../../core/widgets/pillar_kit.dart';
import '../../models/instant_sale_options.dart';
import '../../providers/ecosystem_provider.dart';

/// The CEO / OTM add or remove the Instant Sale choices, switch optional
/// questions off, and add their own questions (sale or scheme form).
class InstantSaleSettingsScreen extends StatefulWidget {
  const InstantSaleSettingsScreen({super.key});

  @override
  State<InstantSaleSettingsScreen> createState() => _InstantSaleSettingsScreenState();
}

class _InstantSaleSettingsScreenState extends State<InstantSaleSettingsScreen> {
  late Map<String, List<String>> _lists;
  late Set<String> _hidden;
  late List<SaleQuestion> _questions;
  final _adders = <String, TextEditingController>{};
  bool _dirty = false;

  @override
  void initState() {
    super.initState();
    final o = context.read<EcosystemProvider>().konar.saleOptions;
    _lists = {for (final k in InstantSaleOptions.listNames.keys) k: [...o.list(k)]};
    _hidden = {...o.hidden};
    _questions = [...o.questions];
  }

  @override
  void dispose() {
    for (final c in _adders.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _change(VoidCallback f) => setState(() {
        f();
        _dirty = true;
      });

  void _addOption(String key) {
    final c = _adders[key]!;
    final v = c.text.trim();
    if (v.isEmpty) return;
    if (_lists[key]!.any((x) => x.toLowerCase() == v.toLowerCase())) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('"$v" is already there.')));
      return;
    }
    _change(() => _lists[key]!.add(v));
    c.clear();
  }

  void _removeOption(String key, String v) {
    if (_lists[key]!.length <= 1) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Keep at least one choice.')));
      return;
    }
    _change(() => _lists[key]!.remove(v));
  }

  Future<void> _editQuestion([SaleQuestion? q]) async {
    final got = await showModalBottomSheet<SaleQuestion>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _QuestionSheet(question: q),
    );
    if (got == null) return;
    if (_questions.any((x) => x.id != got.id && x.form == got.form && x.label.toLowerCase() == got.label.toLowerCase())) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('That question is already asked.')));
      }
      return;
    }
    _change(() {
      final i = _questions.indexWhere((x) => x.id == got.id);
      if (i >= 0) {
        _questions[i] = got;
      } else {
        _questions.add(got);
      }
    });
  }

  void _save() {
    final eco = context.read<EcosystemProvider>();
    final defaults = InstantSaleOptions.defaultLists;
    // Only lists that differ from the defaults are stored.
    final lists = {
      for (final e in _lists.entries)
        if (e.value.join('\n') != (defaults[e.key] ?? const []).join('\n')) e.key: e.value,
    };
    final err = eco.konar.saveSaleOptions(InstantSaleOptions(lists: lists, hidden: _hidden, questions: _questions));
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err ?? 'Saved for everyone.')));
    if (err == null) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: const MnAppBar(title: 'Instant Sale questions', subtitle: 'Choices and questions for everyone'),
      body: ListView(
        key: const Key('sale_settings_list'),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 28),
        children: [
          Text('Choices', style: kitTitle(16)),
          const SizedBox(height: 6),
          for (final e in InstantSaleOptions.listNames.entries)
            KitCard(
              key: Key('sale_list_${e.key}'),
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(e.value, style: kitTitle(13)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final v in _lists[e.key]!)
                        InputChip(
                          key: Key('sale_opt_${e.key}_$v'),
                          label: Text(v),
                          onDeleted: () => _removeOption(e.key, v),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          key: Key('sale_add_${e.key}'),
                          controller: _adders.putIfAbsent(e.key, TextEditingController.new),
                          onSubmitted: (_) => _addOption(e.key),
                          decoration: const InputDecoration(
                            isDense: true,
                            hintText: 'Add a choice',
                            filled: true,
                            fillColor: Colors.white,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Add',
                        key: Key('sale_add_btn_${e.key}'),
                        icon: const Icon(Icons.add_circle_rounded, color: AppColors.primary),
                        onPressed: () => _addOption(e.key),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          const SizedBox(height: 14),
          Text('Questions asked on a sale', style: kitTitle(16)),
          Text('Bill no, date, brand, value, product, photos and the incentive answers are always asked.',
              style: kitBody(12)),
          const SizedBox(height: 6),
          KitCard(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: [
                for (final e in InstantSaleOptions.optionalQuestions.entries)
                  SwitchListTile(
                    key: Key('sale_ask_${e.key}'),
                    dense: true,
                    title: Text(e.value),
                    value: !_hidden.contains(e.key),
                    onChanged: (v) => _change(() => v ? _hidden.remove(e.key) : _hidden.add(e.key)),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(child: Text('Added questions', style: kitTitle(16))),
              TextButton.icon(
                key: const Key('sale_question_add'),
                onPressed: () => _editQuestion(),
                icon: const Icon(Icons.add_rounded),
                label: const Text('Add a question'),
              ),
            ],
          ),
          Text('Each answer goes to the sheet in its own column, headed with the question.', style: kitBody(12)),
          const SizedBox(height: 6),
          if (_questions.isEmpty)
            Text('None yet.', style: kitBody(13))
          else
            for (final q in _questions)
              KitCard(
                key: Key('sale_question_${q.id}'),
                padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
                onTap: () => _editQuestion(q),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${q.label}${q.required ? ' *' : ''}', style: kitTitle(13)),
                          Text(
                            '${q.form == 'sale' ? 'Sale' : 'Scheme'} form · ${SaleQuestion.types[q.type]}'
                            '${q.type == 'choice' ? ': ${q.options.join(', ')}' : ''}',
                            style: kitBody(12),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Delete',
                      key: Key('sale_question_remove_${q.id}'),
                      icon: const Icon(Icons.delete_outline_rounded, color: Color(0xFFDC2626)),
                      onPressed: () => _change(() => _questions.removeWhere((x) => x.id == q.id)),
                    ),
                  ],
                ),
              ),
          const SizedBox(height: 18),
          FilledButton.icon(
            key: const Key('sale_settings_save'),
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            onPressed: _dirty ? _save : null,
            icon: const Icon(Icons.save_rounded),
            label: const Text('Save for everyone'),
          ),
          TextButton(
            key: const Key('sale_settings_reset'),
            onPressed: () => _change(() {
              _lists = {for (final e in InstantSaleOptions.defaultLists.entries) e.key: [...e.value]};
              _hidden = {};
            }),
            child: const Text('Put the choices back as they were (keeps added questions)'),
          ),
        ],
      ),
    );
  }
}

class _QuestionSheet extends StatefulWidget {
  final SaleQuestion? question;
  const _QuestionSheet({this.question});

  @override
  State<_QuestionSheet> createState() => _QuestionSheetState();
}

class _QuestionSheetState extends State<_QuestionSheet> {
  late final _label = TextEditingController(text: widget.question?.label ?? '');
  late final _options = TextEditingController(text: widget.question?.options.join(', ') ?? '');
  late String _type = widget.question?.type ?? 'text';
  late String _form = widget.question?.form ?? 'sale';
  late bool _required = widget.question?.required ?? false;
  String? _error;

  @override
  void dispose() {
    _label.dispose();
    _options.dispose();
    super.dispose();
  }

  void _done() {
    final label = _label.text.trim();
    final options = [
      for (final o in _options.text.split(',')) if (o.trim().isNotEmpty) o.trim(),
    ];
    if (label.isEmpty) return setState(() => _error = 'Write the question.');
    if (_type == 'choice' && options.isEmpty) return setState(() => _error = 'Write the choices, with commas between.');
    Navigator.pop(
      context,
      SaleQuestion(
        id: widget.question?.id ?? 'q${DateTime.now().millisecondsSinceEpoch}',
        label: label,
        type: _type,
        options: _type == 'choice' ? options : const [],
        required: _required,
        form: _form,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.question == null ? 'Add a question' : 'Change the question', style: kitTitle(16)),
            const SizedBox(height: 10),
            TextField(
              key: const Key('question_label'),
              controller: _label,
              decoration: const InputDecoration(labelText: 'Question (also the sheet column heading)', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 10),
            Text('Asked on', style: kitTitle(13)),
            Wrap(spacing: 6, children: [
              for (final f in const {'sale': 'Sale form', 'scheme': 'Scheme form'}.entries)
                ChoiceChip(
                  key: Key('question_form_${f.key}'),
                  label: Text(f.value),
                  selected: _form == f.key,
                  onSelected: (_) => setState(() => _form = f.key),
                ),
            ]),
            const SizedBox(height: 8),
            Text('Answer', style: kitTitle(13)),
            Wrap(spacing: 6, children: [
              for (final t in SaleQuestion.types.entries)
                ChoiceChip(
                  key: Key('question_type_${t.key}'),
                  label: Text(t.value),
                  selected: _type == t.key,
                  onSelected: (_) => setState(() => _type = t.key),
                ),
            ]),
            if (_type == 'choice') ...[
              const SizedBox(height: 10),
              TextField(
                key: const Key('question_options'),
                controller: _options,
                decoration: const InputDecoration(labelText: 'Choices, with commas between', border: OutlineInputBorder()),
              ),
            ],
            SwitchListTile(
              key: const Key('question_required'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Must be answered'),
              value: _required,
              onChanged: (v) => setState(() => _required = v),
            ),
            if (_error != null) Text(_error!, style: kitBody(12.5).copyWith(color: const Color(0xFFDC2626))),
            const SizedBox(height: 8),
            FilledButton(
              key: const Key('question_done'),
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46)),
              onPressed: _done,
              child: const Text('Done'),
            ),
          ],
        ),
      ),
    );
  }
}
