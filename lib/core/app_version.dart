/// The app's version as shown to people (keep in step with `version:` in
/// pubspec.yaml; a test checks they match).
const appVersion = '1.5.48';

/// What changed in this version, shown once after the update ("What's new").
/// Plain words, a few lines, for staff - not for developers.
const releaseNotes = <String>[
  'Connected to-dos: the "due in 5 minutes" alarm now rings for the people the step is waiting on.',
  'Monthly Scorecard: tap a sales box or a circle to see how its number adds up, bill by bill.',
  'Konar duties you mark done stay done.',
  'Messages now show on top of pop-ups, so you can always read them.',
];

/// -1 when [a] is older than [b], 0 when the same, 1 when newer.
/// "1.5.9" < "1.5.10"; missing parts count as 0; anything after "+" or "-"
/// (build number) is ignored.
int compareVersions(String a, String b) {
  List<int> parts(String v) => v
      .trim()
      .split(RegExp(r'[+-]'))
      .first
      .split('.')
      .map((p) => int.tryParse(p.trim()) ?? 0)
      .toList();
  final x = parts(a), y = parts(b);
  for (var i = 0; i < (x.length > y.length ? x.length : y.length); i++) {
    final p = i < x.length ? x[i] : 0, q = i < y.length ? y[i] : 0;
    if (p != q) return p < q ? -1 : 1;
  }
  return 0;
}
