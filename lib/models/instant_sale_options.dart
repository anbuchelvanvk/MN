import 'instant_sale_model.dart';

/// A question the CEO / OTM added to the Instant Sale forms. Its answer goes
/// to the sheet in its own column (headed with the question).
class SaleQuestion {
  static const types = {'text': 'Text', 'number': 'Number', 'choice': 'Choice'};

  final String id;
  final String label;

  /// 'text', 'number' or 'choice'.
  final String type;
  final List<String> options;
  final bool required;

  /// 'sale' or 'scheme'.
  final String form;

  const SaleQuestion({
    required this.id,
    required this.label,
    this.type = 'text',
    this.options = const [],
    this.required = false,
    this.form = 'sale',
  });

  Map<String, dynamic> toMap() =>
      {'id': id, 'label': label, 'type': type, 'options': options, 'required': required, 'form': form};

  factory SaleQuestion.fromMap(Map<String, dynamic> m) => SaleQuestion(
        id: '${m['id'] ?? ''}',
        label: '${m['label'] ?? ''}',
        type: types.containsKey(m['type']) ? '${m['type']}' : 'text',
        options: [for (final o in (m['options'] as List? ?? const [])) '$o'],
        required: m['required'] == true,
        form: m['form'] == 'scheme' ? 'scheme' : 'sale',
      );
}

/// The Instant Sale forms' choices and questions, which the CEO / OTM can
/// change (app_settings/instant_sale): the options of each list, which
/// optional questions are asked, and their own extra questions.
class InstantSaleOptions {
  /// The lists that can be changed, with their names on the settings page.
  static const listNames = <String, String>{
    'brands': 'Brands',
    'productsGold': 'Gold products (quick picks)',
    'productsSilver': 'Silver products (quick picks)',
    'details': 'Details',
    'payments': 'Sale payment modes',
    'platforms': 'Platforms',
    'schemePayments': 'Scheme payment modes',
  };

  static Map<String, List<String>> get defaultLists => {
        'brands': [...InstantSale.brands],
        'productsGold': [...InstantSale.productPicks['Gold']!],
        'productsSilver': [...InstantSale.productPicks['Silver']!],
        'details': [...InstantSale.details],
        'payments': [...InstantSale.payments],
        'platforms': [...InstantSale.platforms],
        'schemePayments': [...InstantScheme.payments],
      };

  /// Questions that can be switched off (the rest are needed for the sheet
  /// and the incentive).
  static const optionalQuestions = <String, String>{
    'lead': 'Did this sale close a lead?',
    'weight': 'Weight (grams or quantity)',
    'detail': 'Details',
    'making': 'VA / MC on the bill',
    'scheme': 'Scheme member?',
    'offer': 'Offer sale?',
    'payment': 'Mode of payment',
    'oldGold': 'Old gold exchanged',
    'platform': 'Which platform',
    'notes': 'Notes',
  };

  final Map<String, List<String>> lists;
  final Set<String> hidden;
  final List<SaleQuestion> questions;

  const InstantSaleOptions({this.lists = const {}, this.hidden = const {}, this.questions = const []});

  /// A list's options (the defaults until it is changed; never empty).
  List<String> list(String key) {
    final l = lists[key];
    return l == null || l.isEmpty ? (defaultLists[key] ?? const []) : l;
  }

  bool asks(String question) => !hidden.contains(question);

  List<SaleQuestion> questionsFor(String form) => questions.where((q) => q.form == form).toList();

  InstantSaleOptions copyWith({Map<String, List<String>>? lists, Set<String>? hidden, List<SaleQuestion>? questions}) =>
      InstantSaleOptions(lists: lists ?? this.lists, hidden: hidden ?? this.hidden, questions: questions ?? this.questions);

  Map<String, dynamic> toMap() => {
        'lists': lists,
        'hidden': hidden.toList()..sort(),
        'questions': [for (final q in questions) q.toMap()],
      };

  factory InstantSaleOptions.fromMap(Map<String, dynamic> m) => InstantSaleOptions(
        lists: {
          for (final e in ((m['lists'] as Map?) ?? const {}).entries)
            '${e.key}': [for (final o in (e.value as List? ?? const [])) '$o'],
        },
        hidden: {for (final h in (m['hidden'] as List? ?? const [])) '$h'},
        questions: [
          for (final q in (m['questions'] as List? ?? const []))
            if (q is Map) SaleQuestion.fromMap(Map<String, dynamic>.from(q)),
        ],
      );
}
