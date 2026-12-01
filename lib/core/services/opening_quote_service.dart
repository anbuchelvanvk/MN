import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../services/firebase_employee_service.dart';

/// One quote for the opening screen.
class OpeningQuote {
  final String text;
  final String author;

  /// Who set it in the app ("M N Naveenraaj"), empty for the built-in ones.
  final String setBy;
  const OpeningQuote(this.text, this.author, {this.setBy = ''});

  bool get isCustom => setBy.isNotEmpty;
}

/// The motivational quote on the opening screen.
///
/// The CEO or the OTM can set one in the app; it stays until they change or
/// clear it. With none set, a built-in quote is shown that changes each month.
/// The last quote is kept on the phone so the opening screen shows it at once,
/// even offline.
class OpeningQuoteService {
  static const _doc = 'opening_quote';
  static const _col = 'app_settings';
  static const _kText = 'opening_quote_text';
  static const _kAuthor = 'opening_quote_author';
  static const _kBy = 'opening_quote_by';

  /// Built-in quotes: one per month, in order, then round again.
  static const List<OpeningQuote> builtIn = [
    OpeningQuote('Small steps every day add up to big results.', 'MN Family'),
    OpeningQuote('Do your best today; tomorrow will thank you for it.', 'MN Family'),
    OpeningQuote('Every customer we serve well is a story worth telling.', 'MN Family'),
    OpeningQuote('Discipline is choosing what you want most over what you want now.', 'MN Family'),
    OpeningQuote('Together we shine brighter than any jewel.', 'MN Family'),
    OpeningQuote('Finish what you start, and start what matters.', 'MN Family'),
    OpeningQuote('Quality is never an accident; it is the result of care.', 'MN Family'),
    OpeningQuote('A good team lifts each other up.', 'MN Family'),
    OpeningQuote('Progress, not perfection. Keep moving forward.', 'MN Family'),
    OpeningQuote('Your attitude decides how far you will go.', 'MN Family'),
    OpeningQuote('Be the reason someone smiles today.', 'MN Family'),
    OpeningQuote('Dream big, work hard, stay humble.', 'MN Family'),
  ];

  /// The built-in quote for the month of [now].
  static OpeningQuote monthly([DateTime? now]) {
    final n = now ?? DateTime.now();
    return builtIn[(n.year * 12 + n.month - 1) % builtIn.length];
  }

  /// The quote to show right now from what this phone knows (no waiting).
  static Future<OpeningQuote> cachedOrMonthly() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final text = prefs.getString(_kText) ?? '';
      if (text.trim().isNotEmpty) {
        return OpeningQuote(text, prefs.getString(_kAuthor) ?? '', setBy: prefs.getString(_kBy) ?? 'MN Family');
      }
    } catch (_) {}
    return monthly();
  }

  static Future<void> _cache(OpeningQuote? q) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (q == null || !q.isCustom) {
        await prefs.remove(_kText);
        await prefs.remove(_kAuthor);
        await prefs.remove(_kBy);
      } else {
        await prefs.setString(_kText, q.text);
        await prefs.setString(_kAuthor, q.author);
        await prefs.setString(_kBy, q.setBy);
      }
    } catch (_) {}
  }

  /// Reads the quote set by the CEO / OTM from the server (null = none set,
  /// so the monthly one is used). Keeps a copy on the phone.
  static Future<OpeningQuote> refresh({Duration timeout = const Duration(seconds: 4)}) async {
    if (!FirebaseEmployeeService.isFirebaseAvailable) return cachedOrMonthly();
    try {
      final snap = await FirebaseFirestore.instance.collection(_col).doc(_doc).get().timeout(timeout);
      final d = snap.data();
      final text = (d?['text'] ?? '').toString().trim();
      if (text.isEmpty) {
        await _cache(null);
        return monthly();
      }
      final q = OpeningQuote(
        text,
        (d?['author'] ?? '').toString().trim(),
        setBy: (d?['setByName'] ?? 'MN Family').toString(),
      );
      await _cache(q);
      return q;
    } catch (e) {
      debugPrint('Opening quote refresh note: $e');
      return cachedOrMonthly();
    }
  }

  /// CEO / OTM: sets the quote everyone sees on opening the app.
  static Future<void> save({
    required String text,
    required String author,
    required String byEmpId,
    required String byName,
  }) async {
    final q = OpeningQuote(text.trim(), author.trim(), setBy: byName);
    await _cache(q);
    if (!FirebaseEmployeeService.isFirebaseAvailable) return;
    await FirebaseFirestore.instance.collection(_col).doc(_doc).set({
      'text': q.text,
      'author': q.author,
      'setByEmpId': byEmpId,
      'setByName': byName,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  /// CEO / OTM: go back to the built-in monthly quotes.
  static Future<void> clear({required String byEmpId, required String byName}) async {
    await _cache(null);
    if (!FirebaseEmployeeService.isFirebaseAvailable) return;
    await FirebaseFirestore.instance.collection(_col).doc(_doc).set({
      'text': '',
      'author': '',
      'setByEmpId': byEmpId,
      'setByName': byName,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }
}
