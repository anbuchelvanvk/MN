import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mn_family_app/models/instant_sale_model.dart';

/// The server works the incentive out again (functions/incentive.js) and the
/// sheet always takes its figures. This builds a wide set of sales and
/// schemes and keeps their incentive in functions/incentive_cases.json.gz (gzip);
/// functions/incentive_test.mjs checks the server gives the same answers.
///
/// Changing an incentive rule in the app changes this file: run
///   flutter test test/v191_server_incentive_parity_test.dart --dart-define=WRITE_CASES=true
/// then copy the same rule into functions/incentive.js until
///   node functions/incentive_test.mjs
/// passes.
void main() {
  const write = bool.fromEnvironment('WRITE_CASES');
  final file = File('functions/incentive_cases.json.gz');

  List<Map<String, dynamic>> saleCases() {
    final out = <Map<String, dynamic>>[];
    var n = 0;
    for (final metal in ['Gold', 'Silver']) {
      for (final kind in ['', 'regular', 'coin', 'offer', 'price', 'reference']) {
        for (final saleType in ['One to one', 'Direct Sale']) {
          for (final detail in ['Ready Stock', 'Against Order']) {
            for (final va in [
              ['18', '18'],
              ['18', '16.5'],
              ['18', '14.9'],
              ['18', '13.5'],
              ['18', '12'],
              ['1.8', '18'],
              ['', '2.1'],
              ['', '1.6'],
              ['', '1'],
              ['17527.28', '12'],
            ]) {
              for (final delivered in [false, true]) {
                for (final silverType in ['', 'jewellery', 'articles']) {
                  if (metal == 'Gold' && silverType.isNotEmpty) continue;
                  for (final price in [
                    [0, 125000],
                    [100000, 100000],
                    [100000, 85000],
                    [100000, 60000],
                  ]) {
                    n++;
                    out.add({
                      'id': 'c$n',
                      'metal': metal,
                      'kind': kind,
                      'saleType': saleType,
                      'detail': detail,
                      'actualVa': va[0],
                      'making': va[1],
                      'delivered': delivered,
                      'silverType': silverType,
                      'fixedPrice': price[0],
                      'saleValue': price[1],
                      'priceOffer': n % 3 == 0,
                      'isOffer': n % 5 == 0,
                      'isCoin': n % 7 == 0,
                      'vaLevel': ['full', 'changed', 'more', 'marginal', 'reference'][n % 5],
                      'coinTag': ['2', '1.5', 'below'][n % 3],
                      'isScheme': n % 97 == 0,
                      'weightMode': n % 2 == 0 ? 'quantity' : 'grams',
                      'grams': 12.345,
                      'gramsEach': 2.5,
                      'quantity': 3,
                    });
                  }
                }
              }
            }
          }
        }
      }
    }
    return out;
  }

  List<Map<String, dynamic>> schemeCases() => [
        for (final scheme in InstantScheme.schemes)
          for (final first in [false, true])
            for (final v in [1000, 2500, 99999, 0])
              {
                'id': 's$scheme$first$v',
                'scheme': scheme,
                'firstTime': first,
                'amount': v,
                'depositValue': v * 7,
                'grams': 1.5,
              },
      ];

  test('server incentive cases match the app (functions/incentive_cases.json.gz)', () {
    final sales = [
      for (final m in saleCases())
        () {
          final s = InstantSale.fromMap(m);
          return {
            'input': m,
            'incentivePct': s.incentivePct,
            'earn': s.earn,
            'incentiveText': s.incentiveText,
            'withoutGst': s.withoutGst,
          };
        }(),
    ];
    final schemes = [
      for (final m in schemeCases())
        () {
          final s = InstantScheme.fromMap(m);
          return {
            'input': m,
            'incentivePct': s.incentivePct,
            'earn': s.earn,
            'withoutGst': s.withoutGst,
          };
        }(),
    ];
    final json = const JsonEncoder().convert({'sales': sales, 'schemes': schemes});
    if (write || !file.existsSync()) {
      file.writeAsBytesSync(gzip.encode(utf8.encode(json)));
    }
    expect(utf8.decode(gzip.decode(file.readAsBytesSync())), json,
        reason: 'The incentive rules changed: regenerate functions/incentive_cases.json.gz (see the top of this file) '
            'and update functions/incentive.js to match.');
  });
}
