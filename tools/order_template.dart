// ignore_for_file: avoid_print, avoid_relative_lib_imports
// Prints the app's default online-order stages and checklist as JSON, so
// repair scripts create orders exactly like the app does.
//   dart run tools/order_template.dart 2026-12-04
import 'dart:convert';

import '../lib/models/online_order_model.dart';

void main(List<String> args) {
  final base = DateTime.parse(args.isEmpty ? DateTime.now().toIso8601String() : args.first);
  print(jsonEncode({
    'stages': OnlineOrderModel.createDefaultStages(baseDate: base).map((k, v) => MapEntry(k, v.toMap())),
    'checklist': OnlineOrderModel.createDefaultChecklist().map((c) => c.toMap()).toList(),
  }));
}
