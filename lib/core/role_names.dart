/// The names people see for role codes.
///
/// The code "AC" is what saved records, the database rules and the server
/// know this role by (duties, workflow steps, the weekly report). It stays as
/// it is; everywhere a person reads it, the role is "GTM Engineer".
library;

const String gtmEngineer = 'GTM Engineer';

/// What to show for [code]: "AC" is "GTM Engineer", the rest are as they are.
String roleCodeName(String code) => code.trim().toUpperCase() == 'AC' ? gtmEngineer : code;

final RegExp _oldTitle = RegExp(r'(online\s+)?analytical consultant(\s*\(AC\))?', caseSensitive: false);

/// [text] saved under the role's old name, with today's name. Only wording
/// that is surely the role is changed ("AC repair" stays).
String roleText(String text) {
  if (text.trim() == 'AC') return gtmEngineer;
  return text
      .replaceAll(_oldTitle, gtmEngineer)
      .replaceAll('(AC)', '($gtmEngineer)')
      .replaceAll('AC: report', '$gtmEngineer: report')
      .replaceAll('submitted by AC', 'submitted by $gtmEngineer')
      .replaceAll('with AC for', 'with $gtmEngineer for')
      .replaceAll('AC weekly report', '$gtmEngineer weekly report');
}
