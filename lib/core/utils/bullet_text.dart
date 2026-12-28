import 'dart:math' as math;

import 'package:flutter/services.dart';

/// Bullet points in plain text: a line that starts with "• ".
const String bullet = '• ';

/// The start of the line [at] is on, and the end of the line [to] is on.
(int, int) _lines(String text, int at, int to) {
  final start = at == 0 ? 0 : text.lastIndexOf('\n', at - 1) + 1;
  final end = text.indexOf('\n', to);
  return (start, end == -1 ? text.length : end);
}

/// The cursor (or the first selected line) is on a bullet point.
bool isOnBullet(TextEditingValue v) {
  final at = v.selection.isValid ? v.selection.start : v.text.length;
  final (start, _) = _lines(v.text, at, at);
  return v.text.startsWith(bullet, start);
}

/// Makes the line with the cursor (or every selected line) a bullet point;
/// when they all are already, takes the bullets away.
TextEditingValue toggleBullets(TextEditingValue v) {
  final sel = v.selection.isValid ? v.selection : TextSelection.collapsed(offset: v.text.length);
  final (start, end) = _lines(v.text, sel.start, sel.end);
  final lines = v.text.substring(start, end).split('\n');
  final filled = lines.where((l) => l.trim().isNotEmpty);
  final off = filled.isNotEmpty && filled.every((l) => l.startsWith(bullet));

  var from = sel.start, to = sel.end, at = start;
  final out = <String>[];
  for (final l in lines) {
    // Empty lines between selected ones stay empty.
    final skip = l.trim().isEmpty && lines.length > 1;
    final next = skip ? l : (off ? l.substring(bullet.length) : (l.startsWith(bullet) ? l : '$bullet$l'));
    final change = next.length - l.length;
    int moved(int original, int now) =>
        original < at ? now : (change < 0 ? now - math.min(original - at, -change) : now + change);
    from = moved(sel.start, from);
    to = moved(sel.end, to);
    out.add(next);
    at += l.length + 1;
  }
  final text = v.text.replaceRange(start, end, out.join('\n'));
  return TextEditingValue(text: text, selection: TextSelection(baseOffset: from, extentOffset: to));
}

/// Enter on a bullet point starts the next one; Enter on an empty bullet
/// point ends the list.
class BulletListFormatter extends TextInputFormatter {
  const BulletListFormatter();

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final at = newValue.selection.baseOffset;
    if (!newValue.selection.isCollapsed || at < 1 || newValue.text[at - 1] != '\n') return newValue;
    int breaks(String s) => '\n'.allMatches(s).length;
    if (breaks(newValue.text) != breaks(oldValue.text) + 1) return newValue;
    final text = newValue.text;
    final (start, _) = _lines(text, at - 1, at - 1);
    final line = text.substring(start, at - 1);
    if (!line.startsWith(bullet)) return newValue;
    if (line.trim() == bullet.trim()) {
      return TextEditingValue(
          text: text.replaceRange(start, at, ''), selection: TextSelection.collapsed(offset: start));
    }
    return TextEditingValue(
        text: text.replaceRange(at, at, bullet), selection: TextSelection.collapsed(offset: at + bullet.length));
  }
}

/// Without bullet points nothing was written on.
String withoutEmptyBullets(String text) =>
    text.split('\n').where((l) => l.trimRight() != bullet.trim()).join('\n').trim();
