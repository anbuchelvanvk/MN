/// One change made to a saved sale or scheme: who, when and what
/// ("Value: ₹10000 → ₹12000").
class SaleEdit {
  final String by;
  final DateTime at;
  final String what;
  const SaleEdit({required this.by, required this.at, required this.what});

  Map<String, dynamic> toMap() => {'by': by, 'at': at.toIso8601String(), 'what': what};

  static List<SaleEdit> listFrom(Object? v) => [
        for (final x in (v is List ? v : const []))
          if (x is Map)
            SaleEdit(
              by: '${x['by'] ?? ''}',
              at: DateTime.tryParse('${x['at'] ?? ''}') ?? DateTime.now(),
              what: '${x['what'] ?? ''}',
            ),
      ];

  /// What differs between two records' [before] and [after] facts
  /// (label -> text), as one line; '' when nothing does.
  static String describe(Map<String, String> before, Map<String, String> after) => [
        for (final k in {...before.keys, ...after.keys})
          if ((before[k] ?? '').trim() != (after[k] ?? '').trim())
            '$k: ${(before[k] ?? '').trim().isEmpty ? '-' : before[k]!.trim()} → '
                '${(after[k] ?? '').trim().isEmpty ? '-' : after[k]!.trim()}',
      ].join('; ');
}

/// One sale typed on the Instant Sale page. It is saved in the app
/// (`instant_sales`) and a server function adds it as a row on the
/// "Team Score" tab of the online team's sale sheet.
///
/// The incentive follows the sheet's own rules (its "Gold" tab):
///  * one-to-one sale: full tag VA 0.5 %, VA changed 1–3 % 0.35 %, VA changed
///    more 0.15 %, marginal sale 0 %, a reference from the director 0.15 %;
///  * direct sale 0.15 %;
///  * offer sale 0.05 % (direct) or 0.15 % (one to one);
///  * coins: tag VA 2 % gets 0.15 %, 1.5 % gets 0.05 %, below that 0 %;
///  * a scheme member's purchase earns no incentive.
/// It is paid on the value before GST (the sale value less 3 %).
class InstantSale {
  static const brands = ['MN Jewel Park', 'Vadivam'];
  static const metals = ['Gold', 'Silver'];
  static const details = ['Ready Stock', 'Against Order', 'Customized'];
  static const payments = [
    'Cash Free',
    'Cash Free (Link Sent)',
    'UPI (G Pay)',
    'UPI (Phone Pe)',
    'UPI',
    'Bank Transfer',
    'Cash',
    'Card',
    'Nil',
  ];
  static const platforms = ['Website', 'Instagram', 'WhatsApp', 'Mobile App', 'Google', 'Offline', 'Other'];
  static const saleTypes = ['One to one', 'Direct Sale'];

  /// One-to-one sales: how much of the tag's VA (or MC) was kept.
  static const vaLevels = <String, String>{
    'full': 'Full tag (no change)',
    'changed': 'Changed 1% to 3%',
    'more': 'Changed more than that',
    'marginal': 'Marginal sale',
    'reference': "Director's reference",
  };

  /// Coins: the tag's VA.
  static const coinTags = <String, String>{
    '2': 'Tag VA 2%',
    '1.5': 'Tag VA 1.5%',
    'below': 'Below 1.5%',
  };

  /// Products seen on the sheet, offered as quick picks.
  static const productPicks = {
    'Gold': ['Gold Coin', 'Gold Stud', 'Gold Pendant', 'Gold Ring', 'Gold Chain', 'Gold Bracelet', 'Gold Baby Kada',
      'Gold Baby Bracelet', 'Gold Earring', 'Gold Necklace', 'Gold Umbilical Pendant'],
    'Silver': ['Silver Kanti', 'Silver Coin', 'Silver Idol', 'Vel (Silver Idol)', 'Silver Bracelet', 'Silver Stud',
      'Silver Metti', 'Silver Anklet', 'Silver Chain'],
  };

  /// The share of the sale value kept as GST-free value (the sheet's
  /// "without GST value" is the sale value × 0.97).
  static const withoutGstFactor = 0.97;

  final String id;
  final String billNo;
  final DateTime billDate;
  final String brand;
  final num saleValue;
  final String metal;
  final bool isCoin;
  final String product;
  final String detail;
  final String payment;
  final bool oldGold;

  /// Gold: the VA % on the bill (e.g. "13"); silver: the MC per gram ("400").
  final String making;
  final bool isOffer;
  final String platform;
  final String handledById;
  final String handledByName;
  final String saleType;
  final String vaLevel;
  final String coinTag;

  /// Gold: the VA on the product's tag (the actual VA), e.g. "13". The VA on
  /// the bill is [making]; how far the bill went below the tag sets the
  /// one-to-one incentive ([goldLevel]).
  final String actualVa;

  /// The kind of sale ([kinds]); '' on older sales (worked out from their
  /// coin / offer / reference ticks).
  final String kind;

  /// Price-based product: its fixed price (₹) and whether an offer is on.
  /// Silver: the full price before any discount (₹), to see how much of it
  /// was paid.
  final num fixedPrice;

  /// Silver: 'jewellery' (paid per gram) or 'articles' (paid in %); '' on
  /// gold and older silver sales.
  final String silverType;
  final bool priceOffer;

  /// A direct sale (website / app) that was not ready stock (against order
  /// ...) becomes a one-to-one sale and earns 0.50% once the customer has
  /// the product: [delivered] is set then ("Customer received it").
  final bool delivered;
  final String deliveredAt;
  final bool isScheme;
  final String schemeName;
  final num schemeValue;

  /// The lead this sale closed, if any (its value is then not counted twice).
  final String leadId;
  final String notes;
  final String createdBy;
  final String createdByName;
  final DateTime createdAt;

  /// Weight: 'grams' (the total typed) or 'quantity' (grams of one piece ×
  /// how many).
  final String weightMode;
  final num grams;
  final int quantity;
  final num gramsEach;

  /// Answers to the questions the CEO / OTM added (question -> answer).
  final Map<String, String> answers;

  /// Photo records (instant_sale_photos ids) the server moves to Drive.
  final List<String> billPhotoIds;
  final List<String> productPhotoIds;

  /// '' (no photos), 'pending', 'added', 'failed' or 'waiting' (Drive is
  /// not set up yet).
  final String photosStatus;
  final String photosError;

  /// Drive files: [{'name': '1935_Bill', 'url': ...}].
  final List<Map<String, String>> photoLinks;

  /// The product's place on its bill: 1 for the first, 2 for another
  /// product on the same bill, ... Each product is its own record and its
  /// own sheet row (under the bill's other rows, with the same Bill No).
  final int lineNo;

  /// Where this product's photo names start ("1935_ProductImage_3" when
  /// two product photos were saved on the bill before).
  final int billPhotoStart;
  final int productPhotoStart;

  /// The changes made after it was saved, oldest first.
  final List<SaleEdit> edits;

  /// '' / 'pending' (waiting for the server), 'retry', 'sending', 'added'
  /// or 'failed'.
  final String sheetStatus;
  final String sheetTab;
  final int? sheetRow;
  final String sheetError;

  const InstantSale({
    required this.id,
    required this.billNo,
    required this.billDate,
    required this.brand,
    required this.saleValue,
    required this.metal,
    this.isCoin = false,
    required this.product,
    required this.detail,
    required this.payment,
    this.oldGold = false,
    this.making = '',
    this.isOffer = false,
    required this.platform,
    required this.handledById,
    required this.handledByName,
    required this.saleType,
    this.vaLevel = 'full',
    this.coinTag = '2',
    this.actualVa = '',
    this.kind = '',
    this.fixedPrice = 0,
    this.priceOffer = false,
    this.silverType = '',
    this.delivered = false,
    this.deliveredAt = '',
    this.isScheme = false,
    this.schemeName = '',
    this.schemeValue = 0,
    this.leadId = '',
    this.notes = '',
    required this.createdBy,
    required this.createdByName,
    required this.createdAt,
    this.sheetStatus = 'pending',
    this.sheetTab = '',
    this.sheetRow,
    this.sheetError = '',
    this.weightMode = 'grams',
    this.grams = 0,
    this.quantity = 1,
    this.gramsEach = 0,
    this.answers = const {},
    this.billPhotoIds = const [],
    this.productPhotoIds = const [],
    this.photosStatus = '',
    this.photosError = '',
    this.photoLinks = const [],
    this.lineNo = 1,
    this.billPhotoStart = 1,
    this.productPhotoStart = 1,
    this.edits = const [],
  });

  /// What the person typed, in words (label -> text): two of these are
  /// compared to say what an edit changed.
  Map<String, String> get facts => {
        'Bill number': billNo,
        'Bill date': '${_dm(billDate)}/${billDate.year}',
        'Brand': brand,
        'Handled by': handledByName,
        'Payment': paymentText,
        'Platform': platform,
        'Scheme member': schemeText,
        if (isScheme && lineNo == 1) 'Scheme value': '₹$schemeValue',
        'Product': productCell,
        'Metal': metal,
        'Silver type': silverTypes[silverType] ?? '',
        'Kind of sale': kinds[saleKind] ?? saleKind,
        'Value': '₹$saleValue',
        'Stock': detail,
        'Weight': totalGrams > 0 ? gramsText(totalGrams) : '',
        'Actual VA': actualVa.trim(),
        isGold ? 'VA on the bill' : 'MC on the bill': making.trim(),
        'Full / fixed price': fixedPrice > 0 ? '₹$fixedPrice' : '',
        'Offer time': priceOffer ? 'Yes' : '',
        'Sale type': saleType,
        'Notes': notes,
        ...answers,
        'Incentive': isScheme ? '' : '$incentiveText = ₹$earn',
      };

  /// The bill this product is on (bill numbers are per brand).
  String get billKey => billKeyOf(brand, billNo);
  static String billKeyOf(String brand, String billNo) => '${brand.trim()}|${billNo.trim().toLowerCase()}';

  /// A copy for another product line of the same bill.
  InstantSale copyAsLine(Map<String, dynamic> changes) => InstantSale.fromMap({...toMap(), ...changes});

  bool get byQuantity => weightMode == 'quantity';

  /// The total weight: typed, or grams of one piece × quantity.
  num get totalGrams => byQuantity ? (gramsEach * quantity * 1000).round() / 1000 : grams;

  static String gramsText(num g) => '${g.toStringAsFixed(3)} g';

  /// The product as it goes on the sheet: "Gold Stud (2)" for more than one.
  String get productCell {
    final p = product.trim();
    if (!byQuantity || quantity <= 1 || p.endsWith(')')) return p;
    return '$p ($quantity)';
  }

  /// Columns after the sheet's own (Earn Value), each under its heading:
  /// weight, then the added questions. The server adds the photo links.
  List<Map<String, Object>> get extraCells => [
        if (totalGrams > 0) ...[
          {'header': 'Quantity', 'value': byQuantity ? quantity : 1},
          {'header': 'Total Grams', 'value': gramsText(totalGrams)},
        ],
        if (saleKind != 'regular') {'header': 'Sale Kind', 'value': kinds[saleKind]!},
        if (isSilverRule) ...[
          {'header': 'Silver Type', 'value': silverTypes[silverType]!},
          {'header': 'Full Price', 'value': fixedPrice},
          if (paidShare != null) {'header': 'Paid Of Full Price', 'value': '${(paidShare! * 100).floor()}%'},
        ],
        if (saleKind == 'price') ...[
          {'header': 'Fixed Price', 'value': fixedPrice},
          if (priceOffer) {'header': 'Offer Time', 'value': 'Yes'},
        ],
        if (isGold && saleKind == 'regular' && actualVa.trim().isNotEmpty)
          {'header': 'Actual VA', 'value': actualVa.trim().endsWith('%') ? actualVa.trim() : '${actualVa.trim()}%'},
        for (final e in answers.entries)
          if (e.value.trim().isNotEmpty) {'header': e.key, 'value': e.value.trim()},
      ];

  bool get isGold => metal == 'Gold';
  bool get onSheet => sheetStatus == 'added';
  bool get sheetFailed => sheetStatus == 'failed';

  /// The kinds of sale. Each product is exactly one of them, and only that
  /// kind's rule sets the incentive (they are never mixed).
  static const kinds = <String, String>{
    'regular': 'Regular',
    'coin': 'Coin',
    'offer': 'Offer sale',
    'price': 'Price-based product',
    'reference': "Director's reference",
  };

  /// This product's kind ([kind] as saved; older sales from their ticks).
  String get saleKind {
    if (kinds.containsKey(kind)) return kind;
    if (vaLevel == 'reference') return 'reference';
    if (isOffer) return 'offer';
    if (isCoin) return 'coin';
    return 'regular';
  }

  /// Price-based product: sold at the full fixed price (or more).
  bool get atFixedPrice => fixedPrice > 0 && saleValue >= fixedPrice;

  static const silverTypes = <String, String>{'jewellery': 'Silver Jewellery', 'articles': 'Silver Articles'};

  /// A silver sale under the silver rules (jewellery or articles).
  bool get isSilverRule => !isGold && silverTypes.containsKey(silverType) && saleKind != 'price' && !isScheme;

  /// Silver: the share of the full price that was paid (1.0 = 100%), or
  /// null without a full price.
  double? get paidShare => fixedPrice > 0 ? saleValue / fixedPrice : null;

  /// Silver: 'full' (100%), 'mid' (80% to 99%) or 'low' (below 80%).
  String get paidBand {
    final p = paidShare;
    if (p == null) return 'low';
    if (p >= 1 - 1e-9) return 'full';
    if (p >= 0.8 - 1e-9) return 'mid';
    return 'low';
  }

  /// Silver: needed help, support or an against order -> one to one.
  bool get silverOneToOne => saleType == 'One to one' || detail != 'Ready Stock';

  /// Silver jewellery: rupees per gram.
  ///  * One to one (or needed help / against order): 100% paid ₹20/g;
  ///    80% to 99% ₹5/g; below 80% nothing.
  ///  * Direct, offer or reference sale at 100%: ₹5/g; customized coin at
  ///    100%: ₹0.25/g; anything less, nothing.
  double? get perGramRate {
    if (!isSilverRule || silverType != 'jewellery') return null;
    final band = paidBand;
    if (silverOneToOne) return band == 'full' ? 20 : (band == 'mid' ? 5 : 0);
    if (band != 'full') return 0;
    return saleKind == 'coin' ? 0.25 : 5;
  }

  /// Silver articles: % of the amount without GST.
  ///  * One to one (or needed help / against order): 100% paid 1.50%;
  ///    80% to 99% 0.75%; below 80% nothing.
  ///  * Direct, offer or reference sale at 100%: 0.25%; less, nothing.
  double? get _silverArticlePct {
    final band = paidBand;
    if (silverOneToOne) return band == 'full' ? 1.5 : (band == 'mid' ? 0.75 : 0);
    return band == 'full' ? 0.25 : 0;
  }

  /// The incentive as the sheet shows it: "0.50%", "₹20 / g", or '' for a
  /// scheme member's purchase.
  String get incentiveText {
    if (isScheme) return '';
    final g = perGramRate;
    if (g != null) return '₹${g == g.roundToDouble() ? g.toInt() : g} / g';
    return pctText(incentivePct ?? 0);
  }

  /// Gold coin: the tag level from the VA on the bill (2% or more, 1.5% to
  /// 1.9%, below 1.5%); silver coins (and older sales) keep the level tapped.
  String get effectiveCoinTag {
    if (!isGold) return coinTag;
    final v = _pctNum(making);
    if (v == null) return coinTag;
    if (v >= 2) return '2';
    if (v >= 1.5) return '1.5';
    return 'below';
  }

  /// The incentive % for this sale (null: a scheme member's, none paid).
  ///  * Price-based product: 1.50% at the full fixed price (0.15% in offer
  ///    time), otherwise 0. Nothing else counts.
  ///  * Director's reference: 0.15%, always.
  ///  * Offer sale: direct 0.05%, one to one 0.15%.
  ///  * Coin: tag VA kept at 2% 0.15%; 1.9% to 1.5% 0.05%; below, 0.
  ///  * Regular: direct sale (ready stock) 0.15%; not ready stock 0.50%
  ///    once delivered (0 until then); one to one: gold from the actual
  ///    and bill VA, silver from the MC level tapped.
  double? get incentivePct {
    if (isScheme) return null;
    if (isSilverRule) return silverType == 'articles' ? _silverArticlePct : null;
    return switch (saleKind) {
      'price' => atFixedPrice ? (priceOffer ? 0.15 : 1.5) : 0,
      'reference' => 0.15,
      _ => incentiveFor(
          isScheme: false,
          isOffer: saleKind == 'offer',
          isCoin: saleKind == 'coin',
          saleType: saleType,
          vaLevel: effectiveVaLevel,
          coinTag: effectiveCoinTag,
          readyStock: detail == 'Ready Stock',
          delivered: delivered,
        ),
    };
  }

  static num? _pctNum(String v) => num.tryParse(v.replaceAll('%', '').replaceAll(',', '').trim());

  /// Gold one-to-one: the level from the tag's VA ([actual]) and the bill's
  /// VA ([bill]). Reduction = actual - bill (in % points):
  ///  * none (the full tag VA)  -> 'full'     0.50%
  ///  * above 0, up to 3        -> 'changed'  0.35%  (even 13% -> 12.9%)
  ///  * above 3, up to 4.5      -> 'more'     0.15%
  ///  * more than 4.5           -> 'marginal' 0%
  /// Null when either is missing.
  static String? goldLevel(String actual, String bill) {
    final a = _pctNum(actual);
    final b = _pctNum(bill);
    if (a == null || b == null || a <= 0) return null;
    final cut = ((a - b) * 1000).round() / 1000;
    if (cut <= 0) return 'full';
    if (cut <= 3) return 'changed';
    if (cut <= 4.5) return 'more';
    return 'marginal';
  }

  /// The highest VA % a tag or bill can have; a bigger number is a rupee
  /// value typed in the VA box by mistake.
  static const maxVaPct = 60;

  /// The bill's VA is more than the tag's: almost always a typo (e.g. 1.8
  /// for 18 on the tag), which would otherwise count as "no reduction" and
  /// pay the highest incentive.
  static bool billVaAboveTag(String actual, String bill) {
    final a = _pctNum(actual);
    final b = _pctNum(bill);
    return a != null && b != null && b > a + 1e-9;
  }

  /// A VA box holding a number that cannot be a VA % (e.g. 17527.28, the
  /// bill value).
  static bool vaNotPct(String v) {
    final n = _pctNum(v);
    return n != null && n > maxVaPct;
  }

  /// A saved gold one-to-one sale whose VA cannot be right (a rupee value in
  /// a VA box), so its incentive is wrong until the VA is corrected.
  bool get vaNeedsFix =>
      isGold && !isScheme && saleKind == 'regular' && saleType == 'One to one' && (vaNotPct(actualVa) || vaNotPct(making));

  /// The level the incentive uses: "Director's reference" when ticked, gold
  /// worked out from the actual and bill VA, otherwise the level tapped
  /// (silver's MC, and older sales).
  String get effectiveVaLevel {
    if (saleKind == 'reference') return 'reference';
    if (isGold && saleKind == 'regular' && actualVa.trim().isNotEmpty) return goldLevel(actualVa, making) ?? vaLevel;
    return vaLevel == 'reference' ? 'full' : vaLevel;
  }

  /// A direct sale that was not ready stock, until the customer has it.
  bool get awaitsDelivery =>
      !isScheme && isGold && saleKind == 'regular' && saleType == 'Direct Sale' && detail != 'Ready Stock' && !delivered;

  /// The sale type for the sheet: a delivered against-order direct sale
  /// became one to one.
  String get saleTypeText {
    if (isScheme) return '';
    if (isSilverRule) return silverOneToOne ? 'One to one' : saleType;
    if (saleType != 'Direct Sale' || saleKind != 'regular' || detail == 'Ready Stock' || !isGold) return saleType;
    return delivered ? 'One to one' : 'Direct Sale (awaiting delivery)';
  }

  static double? incentiveFor({
    required bool isScheme,
    required bool isOffer,
    required bool isCoin,
    required String saleType,
    String vaLevel = 'full',
    String coinTag = '2',
    bool readyStock = true,
    bool delivered = false,
  }) {
    if (isScheme) return null;
    final oneToOne = saleType == 'One to one';
    if (isOffer) return oneToOne ? 0.15 : 0.05;
    if (isCoin) {
      switch (coinTag) {
        case '2':
          return 0.15;
        case '1.5':
          return 0.05;
        default:
          return 0;
      }
    }
    // Direct sale (website / app): ready stock is minimal staff
    // involvement, 0.15%. Otherwise (against order ...) it becomes one to
    // one: 0.50% once the customer has the product, 0 until then.
    if (!oneToOne) return readyStock ? 0.15 : (delivered ? 0.5 : 0);
    switch (vaLevel) {
      case 'full':
        return 0.5;
      case 'changed':
        return 0.35;
      case 'more':
        return 0.15;
      case 'reference':
        return 0.15;
      default:
        return 0; // marginal
    }
  }

  /// The sale value before GST, to two places.
  double get withoutGst => (saleValue * withoutGstFactor * 100).round() / 100;

  /// What the person earns on it, in whole rupees (as the sheet rounds down).
  int get earn {
    final g = perGramRate;
    if (g != null) return (g * totalGrams + 1e-9).floor();
    final p = incentivePct;
    if (p == null) return 0;
    return (withoutGst * p / 100 + 1e-9).floor();
  }

  static String pctText(double p) {
    final s = p.toStringAsFixed(2);
    return '$s%';
  }

  static String _dm(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';

  String get vaText {
    if (!isGold) return 'Nil';
    final m = making.trim();
    if (m.isEmpty) return 'Nil';
    return '${m.endsWith('%') ? m : '$m%'}${saleKind == 'offer' || (saleKind == 'price' && priceOffer) ? ' (Offer)' : ''}';
  }

  String get mcText {
    if (isGold) return 'Nil';
    final m = making.trim();
    if (m.isEmpty) return 'Nil';
    return 'Rs. $m / g${saleKind == 'offer' || (saleKind == 'price' && priceOffer) ? ' (Offer)' : ''}';
  }

  String get paymentText => oldGold ? '$payment (old Gold)' : payment;

  String get schemeText => isScheme ? 'Yes${schemeName.trim().isEmpty ? '' : ' (${schemeName.trim()})'}' : 'No';

  /// The row for the sheet, columns C to T (Bill No … Earn Value). The
  /// server puts the next S.No in column B.
  List<Object> get sheetCells {
    return [
      billNo,
      _dm(billDate),
      brand,
      saleValue,
      schemeText,
      isScheme ? schemeValue : 'No',
      productCell,
      detail,
      paymentText,
      vaText,
      mcText,
      platform,
      handledByName.split(' ').first,
      saleTypeText,
      incentiveText,
      saleValue,
      withoutGst,
      isScheme ? '' : earn,
    ];
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'billNo': billNo,
        'billDate': billDate.toIso8601String(),
        'brand': brand,
        'saleValue': saleValue,
        'metal': metal,
        'isCoin': isCoin,
        'product': product,
        'detail': detail,
        'payment': payment,
        'oldGold': oldGold,
        'making': making,
        'isOffer': isOffer,
        'platform': platform,
        'handledById': handledById,
        'handledByName': handledByName,
        'saleType': saleType,
        'vaLevel': vaLevel,
        'coinTag': coinTag,
        'actualVa': actualVa,
        'kind': kind,
        'fixedPrice': fixedPrice,
        'priceOffer': priceOffer,
        'silverType': silverType,
        'delivered': delivered,
        'deliveredAt': deliveredAt,
        'isScheme': isScheme,
        'schemeName': schemeName,
        'schemeValue': schemeValue,
        'leadId': leadId,
        'notes': notes,
        'createdBy': createdBy,
        'createdByName': createdByName,
        'createdAt': createdAt.toIso8601String(),
        'incentivePct': incentivePct,
        'earn': earn,
        'sheetCells': sheetCells,
        'extraCells': extraCells,
        'sheetStatus': sheetStatus,
        'sheetTab': sheetTab,
        if (sheetRow != null) 'sheetRow': sheetRow,
        'sheetError': sheetError,
        'weightMode': weightMode,
        'grams': grams,
        'quantity': quantity,
        'gramsEach': gramsEach,
        'totalGrams': totalGrams,
        'answers': answers,
        'billPhotoIds': billPhotoIds,
        'productPhotoIds': productPhotoIds,
        'photosStatus': photosStatus,
        'photosError': photosError,
        'photoLinks': photoLinks,
        'lineNo': lineNo,
        'billKey': billKey,
        'billPhotoStart': billPhotoStart,
        'productPhotoStart': productPhotoStart,
        'edits': [for (final e in edits) e.toMap()],
      };

  static num _n(Object? v) => v is num ? v : num.tryParse('${v ?? ''}') ?? 0;

  factory InstantSale.fromMap(Map<String, dynamic> m) => InstantSale(
        id: '${m['id'] ?? ''}',
        billNo: '${m['billNo'] ?? ''}',
        billDate: DateTime.tryParse('${m['billDate'] ?? ''}') ?? DateTime.now(),
        brand: '${m['brand'] ?? 'MN Jewel Park'}',
        saleValue: _n(m['saleValue']),
        metal: '${m['metal'] ?? 'Gold'}',
        isCoin: m['isCoin'] == true,
        product: '${m['product'] ?? ''}',
        detail: '${m['detail'] ?? 'Ready Stock'}',
        payment: '${m['payment'] ?? ''}',
        oldGold: m['oldGold'] == true,
        making: '${m['making'] ?? ''}',
        isOffer: m['isOffer'] == true,
        platform: '${m['platform'] ?? ''}',
        handledById: '${m['handledById'] ?? ''}',
        handledByName: '${m['handledByName'] ?? ''}',
        saleType: '${m['saleType'] ?? 'One to one'}',
        vaLevel: '${m['vaLevel'] ?? 'full'}',
        coinTag: '${m['coinTag'] ?? '2'}',
        actualVa: '${m['actualVa'] ?? ''}',
        kind: '${m['kind'] ?? ''}',
        fixedPrice: _n(m['fixedPrice']),
        priceOffer: m['priceOffer'] == true,
        silverType: '${m['silverType'] ?? ''}',
        delivered: m['delivered'] == true,
        deliveredAt: '${m['deliveredAt'] ?? ''}',
        isScheme: m['isScheme'] == true,
        schemeName: '${m['schemeName'] ?? ''}',
        schemeValue: _n(m['schemeValue']),
        leadId: '${m['leadId'] ?? ''}',
        notes: '${m['notes'] ?? ''}',
        createdBy: '${m['createdBy'] ?? ''}',
        createdByName: '${m['createdByName'] ?? ''}',
        createdAt: DateTime.tryParse('${m['createdAt'] ?? ''}') ?? DateTime.now(),
        sheetStatus: '${m['sheetStatus'] ?? 'pending'}',
        sheetTab: '${m['sheetTab'] ?? ''}',
        sheetRow: m['sheetRow'] is num ? (m['sheetRow'] as num).toInt() : null,
        sheetError: '${m['sheetError'] ?? ''}',
        weightMode: m['weightMode'] == 'quantity' ? 'quantity' : 'grams',
        grams: _n(m['grams']),
        quantity: _n(m['quantity']).toInt() < 1 ? 1 : _n(m['quantity']).toInt(),
        gramsEach: _n(m['gramsEach']),
        answers: {for (final e in ((m['answers'] as Map?) ?? const {}).entries) '${e.key}': '${e.value}'},
        billPhotoIds: [for (final x in (m['billPhotoIds'] as List? ?? const [])) '$x'],
        productPhotoIds: [for (final x in (m['productPhotoIds'] as List? ?? const [])) '$x'],
        photosStatus: '${m['photosStatus'] ?? ''}',
        photosError: '${m['photosError'] ?? ''}',
        photoLinks: [
          for (final x in (m['photoLinks'] as List? ?? const []))
            if (x is Map) {for (final e in x.entries) '${e.key}': '${e.value}'},
        ],
        lineNo: _n(m['lineNo']).toInt() < 1 ? 1 : _n(m['lineNo']).toInt(),
        billPhotoStart: _n(m['billPhotoStart']).toInt() < 1 ? 1 : _n(m['billPhotoStart']).toInt(),
        productPhotoStart: _n(m['productPhotoStart']).toInt() < 1 ? 1 : _n(m['productPhotoStart']).toInt(),
        edits: SaleEdit.listFrom(m['edits']),
      );
}

/// One scheme joining typed on the Instant Sale page (Schemes). The server
/// adds it as a row on that month's "Schemes <Month> <Year>" tab (made from
/// the team's scheme sheet).
class InstantScheme {
  static const oneTimeDeposit = 'One Time Deposit';
  static const schemes = [oneTimeDeposit, 'Monthly Scheme (New)', 'Monthly Scheme (Old)'];
  static const payments = ['App', 'Cash', 'UPI', 'Bank Transfer', 'Card'];

  final String id;
  final String billNo;
  final DateTime date;
  final String scheme;

  /// One-time deposit: grams of gold.
  final num grams;

  /// Monthly scheme: the amount (₹).
  final num amount;
  final String payment;
  final String platform;
  final String handledById;
  final String handledByName;
  final String notes;
  final String createdBy;
  final String createdByName;
  final DateTime createdAt;
  final String sheetStatus;
  final String sheetTab;
  final int? sheetRow;
  final String sheetError;

  /// Answers to the questions the CEO / OTM added (question -> answer).
  final Map<String, String> answers;

  /// First time in any scheme at MN Jewel Park (5%), or already a scheme
  /// customer (2.5%).
  final bool firstTime;

  /// One-time deposit: its rupee value (the incentive is worked out on it).
  final num depositValue;

  /// The changes made after it was saved, oldest first.
  final List<SaleEdit> edits;

  const InstantScheme({
    required this.id,
    required this.billNo,
    required this.date,
    required this.scheme,
    this.grams = 0,
    this.amount = 0,
    required this.payment,
    required this.platform,
    required this.handledById,
    required this.handledByName,
    this.notes = '',
    required this.createdBy,
    required this.createdByName,
    required this.createdAt,
    this.sheetStatus = 'pending',
    this.sheetTab = '',
    this.sheetRow,
    this.sheetError = '',
    this.answers = const {},
    this.firstTime = false,
    this.depositValue = 0,
    this.edits = const [],
  });

  /// What the person typed, in words (see [InstantSale.facts]).
  Map<String, String> get facts => {
        'Bill / receipt number': billNo,
        'Date': _dmy(date),
        'Scheme': scheme,
        'Gold deposited': isDeposit ? '${grams.toStringAsFixed(3)} g' : '',
        'Deposit value': isDeposit ? '₹$depositValue' : '',
        'Scheme amount': isDeposit ? '' : '₹$amount',
        'First time in a scheme': firstTime ? 'Yes' : 'No',
        'Handled by': handledByName,
        'Payment': payment,
        'Platform': platform,
        'Notes': notes,
        ...answers,
        'Incentive': '${InstantSale.pctText(incentivePct)} = ₹$earn',
      };

  /// The rupee value the incentive is on: the monthly amount, or the
  /// deposit's value.
  num get schemeValue => isDeposit ? depositValue : amount;

  /// Without GST, the same way as sales (the sheet's 97%).
  double get withoutGst => (schemeValue * InstantSale.withoutGstFactor * 100).round() / 100;

  /// 5% for a first-time scheme customer, 2.5% for one already in a scheme.
  double get incentivePct => firstTime ? 5 : 2.5;
  int get earn => (withoutGst * incentivePct / 100 + 1e-9).floor();

  /// The added questions' answers, each in its own column after Notes, then
  /// the incentive columns.
  List<Map<String, Object>> get extraCells => [
        for (final e in answers.entries)
          if (e.value.trim().isNotEmpty) {'header': e.key, 'value': e.value.trim()},
        {'header': 'First Time Customer', 'value': firstTime ? 'Yes' : 'No'},
        if (isDeposit) {'header': 'Deposit Value', 'value': depositValue},
        {'header': 'Without GST', 'value': withoutGst},
        {'header': 'Incentive', 'value': InstantSale.pctText(incentivePct)},
        {'header': 'Earn Value', 'value': earn},
      ];

  bool get isDeposit => scheme == oneTimeDeposit;
  bool get onSheet => sheetStatus == 'added';
  bool get sheetFailed => sheetStatus == 'failed';

  /// "80.230 g" for a deposit, the amount for a monthly scheme.
  Object get valueCell => isDeposit ? '${grams.toStringAsFixed(3)} g' : amount;

  static String _dmy(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  /// Columns C to J (Bill No … Notes); the server puts the S.No in B.
  List<Object> get sheetCells =>
      [billNo, _dmy(date), scheme, valueCell, payment, platform, handledByName.split(' ').first, notes];

  Map<String, dynamic> toMap() => {
        'id': id,
        'billNo': billNo,
        'date': date.toIso8601String(),
        'scheme': scheme,
        'grams': grams,
        'amount': amount,
        'payment': payment,
        'platform': platform,
        'handledById': handledById,
        'handledByName': handledByName,
        'notes': notes,
        'createdBy': createdBy,
        'createdByName': createdByName,
        'createdAt': createdAt.toIso8601String(),
        'sheetCells': sheetCells,
        'extraCells': extraCells,
        'answers': answers,
        'firstTime': firstTime,
        'depositValue': depositValue,
        'edits': [for (final e in edits) e.toMap()],
        'incentivePct': incentivePct,
        'earn': earn,
        'sheetStatus': sheetStatus,
        'sheetTab': sheetTab,
        if (sheetRow != null) 'sheetRow': sheetRow,
        'sheetError': sheetError,
      };

  static num _n(Object? v) => v is num ? v : num.tryParse('${v ?? ''}') ?? 0;

  factory InstantScheme.fromMap(Map<String, dynamic> m) => InstantScheme(
        id: '${m['id'] ?? ''}',
        billNo: '${m['billNo'] ?? ''}',
        date: DateTime.tryParse('${m['date'] ?? ''}') ?? DateTime.now(),
        scheme: '${m['scheme'] ?? oneTimeDeposit}',
        grams: _n(m['grams']),
        amount: _n(m['amount']),
        payment: '${m['payment'] ?? 'App'}',
        platform: '${m['platform'] ?? ''}',
        handledById: '${m['handledById'] ?? ''}',
        handledByName: '${m['handledByName'] ?? ''}',
        notes: '${m['notes'] ?? ''}',
        createdBy: '${m['createdBy'] ?? ''}',
        createdByName: '${m['createdByName'] ?? ''}',
        createdAt: DateTime.tryParse('${m['createdAt'] ?? ''}') ?? DateTime.now(),
        sheetStatus: '${m['sheetStatus'] ?? 'pending'}',
        sheetTab: '${m['sheetTab'] ?? ''}',
        sheetRow: m['sheetRow'] is num ? (m['sheetRow'] as num).toInt() : null,
        sheetError: '${m['sheetError'] ?? ''}',
        answers: {for (final e in ((m['answers'] as Map?) ?? const {}).entries) '${e.key}': '${e.value}'},
        firstTime: m['firstTime'] == true,
        depositValue: InstantSale._n(m['depositValue']),
        edits: SaleEdit.listFrom(m['edits']),
      );
}
