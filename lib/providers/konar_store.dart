import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../models/creative_media_asset_model.dart';
import '../models/employee_model.dart';
import '../models/instant_sale_model.dart';
import '../models/instant_sale_options.dart';
import '../models/konar_models.dart';
import '../models/online_order_model.dart';
import '../models/task_model.dart';
import '../models/workflow_model.dart';
import '../services/firebase_employee_service.dart';
import 'ecosystem_provider.dart';

/// The online team's Konar records (leads, duties, Asset Master, design desk,
/// AC reports, targets) kept in step with the database. Owned by
/// [EcosystemProvider] (`eco.konar`); every change also refreshes screens
/// watching the provider.
class KonarStore extends ChangeNotifier {
  KonarStore(this.eco);

  final EcosystemProvider eco;
  final FirebaseEmployeeService _svc = FirebaseEmployeeService();
  final List<StreamSubscription> _subs = [];

  List<KonarLead> _leads = [];
  List<RecurringDuty> _duties = [];
  List<DesignRequest> _designs = [];
  List<AcReport> _acReports = [];
  List<InstantSale> _sales = [];
  List<InstantScheme> _schemes = [];
  InstantSaleOptions _saleOptions = const InstantSaleOptions();
  KonarSettings _settings = const KonarSettings();

  List<KonarLead> get leads => List.unmodifiable(_leads);
  List<RecurringDuty> get duties => List.unmodifiable(_duties);
  List<DesignRequest> get designs => List.unmodifiable(_designs);
  List<AcReport> get acReports => List.unmodifiable(_acReports);
  List<InstantSale> get instantSales => List.unmodifiable(_sales);
  List<InstantScheme> get instantSchemes => List.unmodifiable(_schemes);
  InstantSaleOptions get saleOptions => _saleOptions;
  KonarSettings get settings => _settings;

  Employee get _me => eco.currentEmployee;
  String get _role => EcosystemProvider.workflowRoleOf(_me);
  /// Unique even when several are made in the same instant (the phone's
  /// clock is not fine enough on its own).
  static int _seq = 0;
  String _id(String prefix) => '$prefix-${DateTime.now().millisecondsSinceEpoch}-${(_seq++).toRadixString(36)}';
  String _nameOf(String id) => eco.allEmployees.where((e) => e.id == id).firstOrNull?.name ?? id;
  String get _nowIso => DateTime.now().toIso8601String();

  // ------------------------------------------------------------ sync ---

  void subscribe() {
    cancel();
    void listen(String col, void Function(List<Map<String, dynamic>>) onRows) {
      try {
        _subs.add(_svc.streamCollection(col).listen(onRows, onError: (e) => debugPrint('$col stream note: $e')));
      } catch (e) {
        debugPrint('$col stream error: $e');
      }
    }

    listen('leads', (rows) {
      _leads = [for (final r in rows) KonarLead.fromMap(r)]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      notifyListeners();
    });
    listen('recurring_duties', (rows) {
      _duties = [for (final r in rows) RecurringDuty.fromMap(r)]..sort((a, b) => a.name.compareTo(b.name));
      notifyListeners();
      ensureScoreDuties();
      syncMyDutyTodos();
    });
    listen('design_requests', (rows) {
      _designs = [for (final r in rows) DesignRequest.fromMap(r)]..sort((a, b) => b.receivedAt.compareTo(a.receivedAt));
      notifyListeners();
    });
    listen('ac_reports', (rows) {
      _acReports = [for (final r in rows) AcReport.fromMap(r)]..sort((a, b) => b.id.compareTo(a.id));
      notifyListeners();
    });
    listen('instant_sales', (rows) {
      _sales = [for (final r in rows) InstantSale.fromMap(r)]..sort(_newestSale);
      notifyListeners();
    });
    listen('scheme_sales', (rows) {
      _schemes = [for (final r in rows) InstantScheme.fromMap(r)]..sort(_newestScheme);
      notifyListeners();
    });
    listen('workflow_templates', (rows) {
      WorkflowTemplate.savedTemplates
        ..clear()
        ..addEntries([
          for (final r in rows)
            if ('${r['key'] ?? r['id'] ?? ''}'.isNotEmpty) MapEntry('${r['key'] ?? r['id']}', WorkflowTemplate.fromMap(r)),
        ]);
      notifyListeners();
    });
    try {
      _subs.add(_svc.streamDoc('app_settings', 'instant_sale').listen((m) {
        _saleOptions = InstantSaleOptions.fromMap(m ?? const {});
        notifyListeners();
      }, onError: (e) => debugPrint('Instant sale options note: $e')));
    } catch (_) {}
    try {
      _subs.add(_svc.streamDoc('app_settings', 'konar').listen((m) {
        _settings = KonarSettings.fromMap(m);
        notifyListeners();
      }, onError: (e) => debugPrint('Konar settings note: $e')));
    } catch (_) {}
  }

  void cancel() {
    for (final s in _subs) {
      s.cancel();
    }
    _subs.clear();
  }

  // ------------------------------------------------------- permissions ---

  bool get isOnlineOrSupport =>
      _me.isCeo || _me.isExternalSupport || _me.dept.toLowerCase().contains('online') || eco.canStartWorkflows;
  bool get canManage => eco.canStartWorkflows; // OTM + CEO
  bool get canAddLeads => const {'OS1', 'OS2', 'OSH', 'OTM', 'CEO'}.contains(_role) || canManage;
  bool get isOsh => _role == 'OSH';
  bool get canAssignLeads => isOsh || canManage;
  bool get isAc => _role == 'AC';

  /// Designers (Konar decision): the OTM and the outside support staff.
  List<Employee> get designers => eco.allEmployees
      .where((e) => !e.isCeo && (e.isOtm || e.isExternalSupport || EcosystemProvider.workflowRoleOf(e) == 'OTM'))
      .toList()
    ..sort((a, b) => a.name.compareTo(b.name));
  bool get isDesigner => designers.any((e) => e.id == _me.id);

  List<Employee> salesPeople([String? brand]) {
    final roles = brand == null ? {'OS1', 'OS2', 'OSH'} : (brand == 'Vadivam' ? {'OS2'} : {'OS1'});
    return eco.allEmployees.where((e) => roles.contains(EcosystemProvider.workflowRoleOf(e))).toList();
  }

  // --------------------------------------------------------------- leads ---

  String? addLead({
    required String customerName,
    String phone = '',
    required String source,
    required String brand,
    String requirement = '',
    bool isAd = false,
    num value = 0,
    DateTime? nextFollowUp,
    String? ownerId,
  }) {
    if (!canAddLeads) return 'Only OS1, OS2, the OSH, the OTM or the CEO add leads.';
    if (customerName.trim().length < 2) return 'Write the customer name.';
    if (!KonarLead.sources.contains(source)) return 'Pick where the lead came from.';
    // Ad leads go to the OSH first, who assigns them (Konar p32).
    final osh = eco.peopleWithRoles(['OSH']);
    final owner = isAd && osh.isNotEmpty ? osh.first : (ownerId ?? _me.id);
    final lead = KonarLead(
      id: _id('LEAD'),
      source: source,
      brand: brand,
      customerName: customerName.trim(),
      requirement: requirement.trim(),
      label: 'New Lead',
      ownerId: owner,
      ownerName: _nameOf(owner),
      nextFollowUp: nextFollowUp,
      value: value,
      isAd: isAd,
      createdBy: _me.id,
      createdByName: _me.name,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      history: [
        {'at': _nowIso, 'by': _me.name, 'text': 'Lead added from $source${isAd ? ' (ad)' : ''}'},
      ],
    );
    _leads.insert(0, lead);
    notifyListeners();
    _svc.saveDoc('leads', lead.id, lead.toMap(), what: 'lead');
    if (phone.trim().isNotEmpty) eco.saveCustomerPhone(lead.id, phone, {owner, _me.id}.toList());
    if (owner != _me.id) {
      eco.postBroadcastNotification(
        title: isAd ? '📣 Ad lead to assign: ${lead.customerName}' : '🧲 New lead for you: ${lead.customerName}',
        content: '${lead.brand} · $source${requirement.trim().isEmpty ? '' : ' · ${requirement.trim()}'}',
        senderName: _me.name,
        senderRole: _me.role,
        targetEmpIds: [owner],
      );
    }
    return null;
  }

  KonarLead? leadById(String id) => _leads.where((l) => l.id == id).firstOrNull;

  bool _canEditLead(KonarLead l) => l.ownerId == _me.id || l.createdBy == _me.id || canAssignLeads;

  /// Change a lead's label, owner (OSH / OTM / CEO), next follow-up, value
  /// or requirement, with a line in its history.
  String? updateLead(
    String id, {
    String? label,
    String? ownerId,
    DateTime? nextFollowUp,
    bool clearFollowUp = false,
    num? value,
    String? note,
  }) {
    final i = _leads.indexWhere((l) => l.id == id);
    if (i == -1) return 'Lead not found.';
    final l = _leads[i];
    if (!_canEditLead(l)) return 'Only the lead owner, the OSH, the OTM or the CEO can change it.';
    if (ownerId != null && ownerId != l.ownerId && !canAssignLeads) return 'Only the OSH, the OTM or the CEO assign leads.';
    if (label != null && !KonarLead.labels.contains(label)) return 'Unknown label.';
    final lines = <String>[
      if (label != null && label != l.label) 'Label: $label',
      if (ownerId != null && ownerId != l.ownerId) 'Assigned to ${_nameOf(ownerId)}',
      if (nextFollowUp != null) 'Follow up ${_fmt(nextFollowUp)}',
      if (value != null && value != l.value) 'Value ₹$value',
      if ((note ?? '').trim().isNotEmpty) note!.trim(),
    ];
    final updated = l.copyWith(
      label: label,
      ownerId: ownerId,
      ownerName: ownerId == null ? null : _nameOf(ownerId),
      nextFollowUp: nextFollowUp,
      clearFollowUp: clearFollowUp,
      value: value,
      history: [
        ...l.history,
        if (lines.isNotEmpty) {'at': _nowIso, 'by': _me.name, 'text': lines.join(' · ')},
      ],
    );
    _leads[i] = updated;
    notifyListeners();
    _svc.saveDoc('leads', id, updated.toMap(), what: 'lead');
    if (ownerId != null && ownerId != l.ownerId) {
      eco.postBroadcastNotification(
        title: '🧲 Lead assigned to you: ${l.customerName}',
        content: '${l.brand} · ${l.source} · ${updated.label}',
        senderName: _me.name,
        senderRole: _me.role,
        targetEmpIds: [ownerId],
      );
    }
    return null;
  }

  /// When an online order was completed (its last ticked checklist item).
  static DateTime? orderFinishedAt(OnlineOrderModel o) {
    DateTime? best;
    for (final c in o.checklist) {
      final d = DateTime.tryParse(c.completedAt ?? '');
      if (d != null && (best == null || d.isAfter(best))) best = d;
    }
    return best;
  }

  /// Old order channels in the Online Orders page.
  static String orderChannelFor(String source) {
    if (source.startsWith('WhatsApp')) return 'WhatsApp';
    if (source == 'Instagram' || source == 'Facebook') return 'Instagram';
    if (source == 'Call / Walk-in') return 'Direct Call';
    return 'Website';
  }

  /// A converted lead becomes an order in the Online Orders page (the same
  /// stages and checklist as orders made there), handled by the lead owner
  /// when they are OS1 / OS2, else by the brand's sales person.
  String? convertLead(String id, {String category = 'Pendant', DateTime? delivery, num? value}) {
    final i = _leads.indexWhere((l) => l.id == id);
    if (i == -1) return 'Lead not found.';
    final l = _leads[i];
    if (l.isConverted) return 'This lead is already an order.';
    if (!_canEditLead(l)) return 'Only the lead owner, the OSH, the OTM or the CEO can convert it.';
    final owner = eco.allEmployees.where((e) => e.id == l.ownerId).firstOrNull;
    final ownerRole = owner == null ? '' : EcosystemProvider.workflowRoleOf(owner);
    final vadivam = l.brand == 'Vadivam';
    final handler = (ownerRole == 'OS1' || ownerRole == 'OS2')
        ? owner!
        : (salesPeople(l.brand).firstOrNull ?? owner);
    String day(DateTime d) =>
        '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    var orderId = 'L${DateTime.now().millisecondsSinceEpoch.toString().substring(5)}';
    while (eco.onlineOrders.any((o) => o.orderId.toLowerCase() == orderId.toLowerCase())) {
      orderId = '${orderId}x';
    }
    final order = OnlineOrderModel(
      orderId: orderId,
      customerName: l.customerName,
      salesChannel: orderChannelFor(l.source),
      handledByEmpId: handler?.id ?? (vadivam ? '67' : '65'),
      handledByName: handler?.name ?? (vadivam ? 'Nisha' : 'Kaaviya'),
      brand: l.brand,
      jewelleryCategory: category,
      jewelleryRequirements: {if (l.requirement.isNotEmpty) 'notes': l.requirement, 'fromLead': l.id},
      expectedDeliveryDate: day(delivery ?? DateTime.now().add(const Duration(days: 7))),
      createdAt: day(DateTime.now()),
      stages: OnlineOrderModel.createDefaultStages(),
      checklist: OnlineOrderModel.createDefaultChecklist(),
    );
    if (!eco.createOnlineOrder(order)) return 'Could not create the order.';
    final updated = l.copyWith(
      label: 'Order Confirmation',
      orderId: order.orderId,
      value: value ?? l.value,
      clearFollowUp: true,
      history: [
        ...l.history,
        {'at': _nowIso, 'by': _me.name, 'text': 'Converted to order'},
        {'at': _nowIso, 'by': _me.name, 'text': 'Online order #${order.orderId}'},
      ],
    );
    _leads[i] = updated;
    notifyListeners();
    _svc.saveDoc('leads', id, updated.toMap(), what: 'lead');
    return null;
  }

  /// After an order is deleted its lead is open again and its sale no longer
  /// counts (see [convertedAt]).
  void unlinkDeletedOrder(String orderId) {
    for (var i = 0; i < _leads.length; i++) {
      final l = _leads[i];
      if (l.orderId != orderId) continue;
      final updated = l.copyWith(
        orderId: '',
        history: [
          ...l.history,
          {'at': _nowIso, 'by': _me.name, 'text': 'Order #$orderId deleted'},
        ],
      );
      _leads[i] = updated;
      _svc.saveDoc('leads', l.id, updated.toMap(), what: 'lead');
    }
    notifyListeners();
  }

  /// The OTM or the CEO removes a lead from the Lead Board (with its saved
  /// phone number). A lead with a running order keeps it unless
  /// [withOrder]: then the order goes too. Returns null, or why not.
  String? deleteLead(String id, {bool withOrder = false}) {
    if (!canManage) return 'Only the OTM or the CEO can delete a lead.';
    final i = _leads.indexWhere((l) => l.id == id);
    if (i == -1) return 'Lead not found.';
    final l = _leads[i];
    final hasOrder = l.orderId.isNotEmpty && eco.onlineOrders.any((o) => o.orderId == l.orderId);
    if (hasOrder && withOrder) {
      final err = eco.deleteOnlineOrder(l.orderId);
      if (err != null) return err;
    }
    _leads.removeWhere((x) => x.id == id);
    notifyListeners();
    _svc.deleteDoc('leads', id, what: 'lead');
    _svc.deleteDoc('customer_contacts', id, what: 'phone number');
    return null;
  }

  List<KonarLead> get myLeads => _leads.where((l) => l.ownerId == _me.id).toList();
  List<KonarLead> get dueFollowUps =>
      _leads.where((l) => l.isFollowUpDue() && (l.ownerId == _me.id || canAssignLeads)).toList()
        ..sort((a, b) => a.nextFollowUp!.compareTo(b.nextFollowUp!));
  List<KonarLead> get adLeadsToAssign => _leads.where((l) => l.isAd && !l.isConverted && eco.peopleWithRoles(['OSH']).contains(l.ownerId) && l.label == 'New Lead').toList();

  // ----------------------------------------------------- recurring duties ---

  String? saveDuty({
    String? id,
    required String name,
    String note = '',
    required List<String> ownerIds,
    required List<String> times,
    int everyDays = 1,
    bool needsProof = true,
    bool active = true,
  }) {
    if (!canManage) return 'Only the OTM or the CEO set duties.';
    if (name.trim().isEmpty) return 'Name the duty.';
    if (ownerIds.isEmpty) return 'Pick who does it.';
    if (times.isEmpty) return 'Add at least one time.';
    if (id != null && isScoreDuty(id)) {
      // A scorecard duty stays on: it can only be handed to someone on the
      // online team (e.g. while the OTM is away).
      if (!active) return 'This duty counts on the scorecards and stays on. Hand it to someone else instead.';
      final outside = ownerIds.where((x) => !onlineTeamIds.contains(x));
      if (outside.isNotEmpty) return 'Pick someone from the online team.';
    }
    final existing = id == null ? null : _duties.where((d) => d.id == id).firstOrNull;
    final duty = existing?.copyWith(
          name: name.trim(),
          note: note.trim(),
          ownerIds: ownerIds,
          times: times,
          everyDays: everyDays,
          needsProof: needsProof,
          active: active,
        ) ??
        RecurringDuty(
          id: id ?? _id('DUTY'),
          name: name.trim(),
          note: note.trim(),
          ownerIds: ownerIds,
          times: times,
          everyDays: everyDays,
          startDay: konarDayKey(DateTime.now()),
          needsProof: needsProof,
          active: active,
        );
    _duties = [..._duties.where((d) => d.id != duty.id), duty]..sort((a, b) => a.name.compareTo(b.name));
    notifyListeners();
    _svc.saveDoc('recurring_duties', duty.id, duty.toMap(), what: 'duty');
    syncMyDutyTodos();
    return null;
  }

  void deleteDuty(String id) {
    if (!canManage || isScoreDuty(id)) return;
    _duties.removeWhere((d) => d.id == id);
    notifyListeners();
    _svc.deleteDoc('recurring_duties', id, what: 'duty');
  }

  /// Everyone on the online team (anyone with a Konar role: OTM, OSH, OS1,
  /// OS2, ECE, VPE, Ass.VPE, AC, OSS, DVP, CC).
  Set<String> get onlineTeamIds =>
      eco.peopleWithRoles(['OTM', 'OSH', 'OS1', 'OS2', 'ECE', 'VPE', 'ASS.VPE', 'AC', 'OSS', 'DVP', 'CC']).toSet();

  /// The online team's scorecard duties (reels, stories, campaigns, push
  /// notifications ...) are always there, each with the role that does it:
  /// made by the OTM's or the CEO's phone the first time.
  void ensureScoreDuties() {
    if (!canManage) return;
    for (final e in scoreDuties.entries) {
      if (_duties.any((d) => d.id == e.key) || _scoreDutiesTried.contains(e.key)) continue;
      final owners = eco.peopleWithRoles(e.value.roles);
      if (owners.isEmpty) continue; // nobody in that role yet: try again later
      _scoreDutiesTried.add(e.key);
      final sd = e.value;
      final duty = RecurringDuty(
        id: e.key,
        name: sd.name,
        note: sd.note,
        ownerIds: owners,
        times: [sd.time],
        everyDays: sd.everyDays,
        startDay: konarDayKey(DateTime.now()),
      );
      _duties = [..._duties, duty]..sort((a, b) => a.name.compareTo(b.name));
      notifyListeners();
      // Only if it is not on the server yet (never undoes a hand-over).
      _svc.createDocIfMissing('recurring_duties', duty.id, duty.toMap(), what: 'duty');
    }
    syncMyDutyTodos();
  }

  final Set<String> _scoreDutiesTried = {};

  /// The duties from the Konar book (p22, p26, p33, p35), with owners by role.
  int addKonarDuties() {
    if (!canManage) return 0;
    List<String> by(List<String> roles) => eco.peopleWithRoles(roles);
    final plan = <(String, String, List<String>, List<String>, int)>[
      ('Gold rate: website & app', 'Update the gold rate on the website and the app', by(['ECE']), ['10:30 AM', '04:00 PM'], 1),
      ('Gold rate: WhatsApp channel', 'Post the gold rate on the WhatsApp channel', by(['OSS']), ['10:30 AM', '04:00 PM'], 1),
      ('App push notification', 'Send the day\'s push notification', by(['ECE']), ['11:00 AM'], 1),
      ('Website banner change', 'Change the website banner', by(['ECE']), ['12:00 PM'], 7),
      ('App banner change', 'Change the app banner', by(['ECE']), ['12:00 PM'], 3),
      ('Counter product check', 'Counter-wise product selection with the counter salespeople', by(['VPE', 'ASS.VPE']),
          ['11:30 AM'], 3),
    ];
    var added = 0;
    for (final p in plan) {
      if (_duties.any((d) => d.name == p.$1)) continue;
      if (p.$3.isEmpty) continue;
      if (saveDuty(name: p.$1, note: p.$2, ownerIds: p.$3, times: p.$4, everyDays: p.$5) == null) added++;
    }
    return added;
  }

  /// Puts today's duties of the signed-in person on their to-do list (once:
  /// the to-do id is fixed per duty, day and time).
  void syncMyDutyTodos() {
    final me = _me.id;
    if (me.isEmpty) return;
    final today = DateTime.now();
    for (final d in _duties) {
      if (!d.ownerIds.contains(me) || !d.isDueOn(today)) continue;
      for (final t in d.times) {
        eco.ensureDutyTodo(
          id: d.todoId(today, t),
          title: d.name,
          due: t,
          description: [if (d.note.isNotEmpty) d.note, if (d.needsProof) 'Photo needed as proof.'].join(' '),
          needsProof: d.needsProof,
          locked: isScoreDuty(d.id),
        );
      }
    }
  }

  // --------------------------------------------------------- Asset Master ---
  // The Asset Master is the Media Review board's library (media_assets):
  // CEO-approved = ready stock, published = out. No separate records.

  /// Media category -> Konar asset type (older "Reel" uploads count as
  /// content reels).
  static String? assetTypeOf(CreativeMediaAsset m) => switch (m.category) {
        'Content Reel' || 'Reel' => 'content_reel',
        'Product Reel' => 'product_reel',
        'Story' => 'story',
        'Carousel Post' => 'carousel',
        'Photoshoot' => 'photo',
        _ => null,
      };

  /// Konar asset type -> the category used in Media Review.
  static const categoryOf = {
    'content_reel': 'Content Reel',
    'product_reel': 'Product Reel',
    'story': 'Story',
    'carousel': 'Carousel Post',
    'photo': 'Photoshoot',
  };

  List<CreativeMediaAsset> get readyAssets =>
      eco.mediaAssets.where((m) => m.isApprovedByCeo && assetTypeOf(m) != null).toList();
  List<CreativeMediaAsset> get publishedAssets =>
      eco.mediaAssets.where((m) => m.isPublished && assetTypeOf(m) != null).toList();

  int readyCount(String type) => readyAssets.where((m) => assetTypeOf(m) == type).length;

  /// Types below the Konar minimum: type -> (ready, minimum).
  Map<String, (int, int)> get lowStock => {
        for (final t in KonarSettings.defaultMinimums.keys)
          if (readyCount(t) < _settings.minimum(t)) t: (readyCount(t), _settings.minimum(t)),
      };

  /// Marks a ready asset published (in Media Review) and alerts the OTM when
  /// that type drops below its minimum.
  String? publishAsset(String mediaId, {String link = ''}) {
    final m = eco.mediaAssets.where((x) => x.id == mediaId).firstOrNull;
    if (m == null) return 'Asset not found.';
    if (!m.isApprovedByCeo) return 'Only CEO-approved assets can be published.';
    final type = assetTypeOf(m);
    final before = type == null ? 0 : readyCount(type);
    eco.markMediaAssetPublished(assetId: mediaId, publishedUrl: link.trim().isEmpty ? 'All platforms' : link.trim());
    if (type == null) return null;
    final min = _settings.minimum(type);
    if (min > 0 && before >= min && readyCount(type) < min) {
      eco.postBroadcastNotification(
        title: '📉 Low stock: ${KonarAsset.types[type]}',
        content: 'Only ${readyCount(type)} ready (minimum $min). Start a new workflow to refill the Asset Master.',
        senderName: 'Asset Master',
        senderRole: 'Konar',
        targetEmpIds: eco.peopleWithRoles(['OTM']),
      );
    }
    return null;
  }

  /// Workflow hooks: the Asset Master step puts the finished asset in Media
  /// Review as CEO-approved (the workflow had the CEO's approval); publishing
  /// marks it published.
  void onStepComplete(Workflow w, int i) {
    final type = KonarAsset.fromTemplate[w.templateKey];
    if (type == null) return;
    final title = w.steps[i].title;
    final id = 'MEDIA-${w.id}';
    if (title == 'Asset Master') {
      eco.addApprovedMediaAsset(
        id: id,
        title: w.title,
        category: categoryOf[type]!,
        description: 'From the connected to-do "${w.title}"',
      );
    } else if (title == 'Content Publishing') {
      if (eco.mediaAssets.any((m) => m.id == id && m.isApprovedByCeo)) publishAsset(id);
    }
  }

  // ------------------------------------------------------------ Design desk ---

  /// p56: someone with a delivered design they have not rated cannot ask
  /// for the next one.
  DesignRequest? get myUnratedDesign =>
      _designs.where((d) => d.requesterId == _me.id && d.awaitingRating).firstOrNull;

  String? requestDesign({required String requirement, String customerName = '', String? team}) {
    final unrated = myUnratedDesign;
    if (unrated != null) return 'Please rate your last design first (${_short(unrated.requirement)}).';
    if (requirement.trim().length < 5) return 'Describe the design you need.';
    final r = DesignRequest(
      id: _id('DSN'),
      requesterId: _me.id,
      requesterName: _me.name,
      team: team ?? (_me.dept.isEmpty ? _me.role : _me.dept),
      requirement: requirement.trim(),
      customerName: customerName.trim(),
      receivedAt: DateTime.now(),
    );
    _designs.insert(0, r);
    notifyListeners();
    _svc.saveDoc('design_requests', r.id, r.toMap(), what: 'design request');
    eco.postBroadcastNotification(
      title: '🎨 New design request (24 h)',
      content: '${_me.name}: ${_short(r.requirement)}',
      senderName: _me.name,
      senderRole: _me.role,
      targetEmpIds: [for (final d in designers) d.id],
    );
    return null;
  }

  String? _updateDesign(String id, DesignRequest Function(DesignRequest) change, {String? Function(DesignRequest)? guard}) {
    final i = _designs.indexWhere((d) => d.id == id);
    if (i == -1) return 'Request not found.';
    final g = guard?.call(_designs[i]);
    if (g != null) return g;
    _designs[i] = change(_designs[i]);
    notifyListeners();
    _svc.saveDoc('design_requests', id, _designs[i].toMap(), what: 'design request');
    return null;
  }

  /// A designer takes the request (or the OTM gives it to one).
  String? takeDesign(String id, {String? designerId}) {
    final who = designerId ?? _me.id;
    if (designerId != null && designerId != _me.id && !canManage) return 'Only the OTM assigns designs.';
    if (!designers.any((e) => e.id == who)) return 'Only the OTM and the outside support staff design.';
    return _updateDesign(id, (d) => d.copyWith(designerId: who, designerName: _nameOf(who), status: 'in_progress'),
        guard: (d) => d.isDelivered ? 'Already delivered.' : null);
  }

  String? deliverDesign(String id, String note) {
    if (!isDesigner && !canManage) return 'Only the OTM and the outside support staff deliver designs.';
    if (note.trim().length < 2) return 'Write what you delivered (link or note).';
    final err = _updateDesign(
      id,
      (d) => d.copyWith(status: 'delivered', deliveredAt: DateTime.now(), deliveryNote: note.trim(),
          designerId: d.designerId.isEmpty ? _me.id : null, designerName: d.designerId.isEmpty ? _me.name : null),
      guard: (d) => d.isDelivered
          ? 'Already delivered.'
          : (d.designerId.isNotEmpty && d.designerId != _me.id && !canManage ? 'Another designer has this one.' : null),
    );
    if (err != null) return err;
    final d = _designs.firstWhere((x) => x.id == id);
    eco.postBroadcastNotification(
      title: '🎨 Your design is ready',
      content: '${_short(d.requirement)} · ${d.onTime ? 'on time' : 'late'}. Please rate it.',
      senderName: _me.name,
      senderRole: _me.role,
      targetEmpIds: [d.requesterId],
    );
    return null;
  }

  String? rateDesign(String id, {required int team, int customer = 0}) {
    if (team < 1 || team > 5) return 'Give 1 to 5 stars.';
    return _updateDesign(id, (d) => d.copyWith(teamRating: team, customerRating: customer),
        guard: (d) => !d.isDelivered
            ? 'Rate it after it is delivered.'
            : (d.requesterId != _me.id && !canManage ? 'Only the person who asked rates it.' : null));
  }

  // ------------------------------------------------------- AC weekly report ---

  bool get canSubmitAc => isAc || canManage;
  AcReport? reportForWeek(String week) => _acReports.where((r) => r.id == week).firstOrNull;
  bool get acDueThisWeek => isAc && reportForWeek(konarWeekKey(DateTime.now())) == null;

  String? submitAcReport({required String week, required List<AcChannelRow> rows, String note = ''}) {
    if (!canSubmitAc) return 'Only the GTM Engineer (or the OTM / CEO) submits this report.';
    if (rows.every((r) => r.allocated == 0 && r.used == 0 && r.leads == 0)) return 'Fill in at least one channel.';
    for (final r in rows) {
      if (r.used > r.allocated && r.allocated > 0) return '${r.channel}: used is more than allocated.';
      if (r.conversions > r.leads) return '${r.channel}: more conversions than leads.';
    }
    final rep = AcReport(
      id: week,
      rows: rows,
      note: note.trim(),
      submittedBy: _me.id,
      submittedByName: _me.name,
      submittedAt: DateTime.now(),
    );
    _acReports = [..._acReports.where((r) => r.id != week), rep]..sort((a, b) => b.id.compareTo(a.id));
    notifyListeners();
    _svc.saveDoc('ac_reports', week, rep.toMap(), what: 'GTM Engineer report');
    eco.postBroadcastNotification(
      title: '📊 GTM Engineer weekly report: week of ${_fmtDay(week)}',
      content: 'Budget ₹${rep.used} of ₹${rep.allocated} · ${rep.leads} leads · ${rep.conversions} conversions',
      senderName: _me.name,
      senderRole: _me.role,
      targetEmpIds: [for (final e in eco.allEmployees) if (e.isCeo) e.id],
    );
    return null;
  }

  // ------------------------------------------------------------ settings ---

  String? saveSettings(KonarSettings s) {
    if (!canManage) return 'Only the OTM or the CEO change targets.';
    _settings = s;
    notifyListeners();
    _svc.saveDoc('app_settings', 'konar', s.toMap(), what: 'Konar targets');
    return null;
  }

  /// The CEO or OTM sets one person's own monthly targets (0 clears one).
  String? setPersonTargets(String empId, Map<String, num> targets) {
    final all = {..._settings.targets};
    for (final e in targets.entries) {
      final key = KonarSettings.personKey(empId, e.key);
      if (e.value > 0) {
        all[key] = e.value;
      } else {
        all.remove(key);
      }
    }
    return saveSettings(KonarSettings(
      targets: all,
      minimums: _settings.minimums,
      googleReviewLink: _settings.googleReviewLink,
      whatsappReply: _settings.whatsappReply,
    ));
  }

  // -------------------------------------------------------- instant sale ---

  static int _newestSale(InstantSale a, InstantSale b) {
    final d = b.billDate.compareTo(a.billDate);
    return d != 0 ? d : b.createdAt.compareTo(a.createdAt);
  }

  /// The sales team (OS1, OS2, the OSH, the e-commerce executive), the OTM
  /// and the CEO type sales on the Instant Sale page.
  bool get canAddInstantSale => canAddLeads || _role == 'ECE';

  /// Who a sale can be handled by: the sales people and the e-commerce
  /// executive.
  /// Who can be picked as "Who handled it": everyone in the online team
  /// (its department, so new members show up by themselves), plus the
  /// sales roles wherever they sit.
  List<Employee> get saleHandlers {
    final out = eco.allEmployees
        .where((e) =>
            !e.isCeo &&
            (e.dept.toLowerCase().contains('online') ||
                const {'OS1', 'OS2', 'OSH', 'ECE', 'OTM'}.contains(EcosystemProvider.workflowRoleOf(e))))
        .toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    return out;
  }

  /// The CEO / OTM change the forms' choices and questions for everyone.
  String? saveSaleOptions(InstantSaleOptions o) {
    if (!canManage) return 'Only the OTM or the CEO change the Instant Sale questions.';
    for (final q in o.questions) {
      if (q.label.trim().isEmpty) return 'Every added question needs a question.';
      if (q.type == 'choice' && q.options.isEmpty) return '"${q.label}" needs at least one choice.';
    }
    _saleOptions = o;
    notifyListeners();
    _svc.saveDoc('app_settings', 'instant_sale', o.toMap(), what: 'Instant Sale questions');
    return null;
  }

  static const maxProductPhotos = 5;
  static const maxBillPhotos = 3;

  /// A photo stored as text must fit in one database record (about 1 MB).
  static const _maxPhotoChars = 900000;

  /// A required added question with no answer, or null.
  String? _missingAnswer(String form, Map<String, String> answers) {
    for (final q in _saleOptions.questionsFor(form)) {
      if (q.required && (answers[q.label] ?? '').trim().isEmpty) return 'Answer "${q.label}".';
    }
    return null;
  }

  /// Saves a sale with its bill and product photos (a bill with one
  /// product); see [addInstantBill].
  String? addInstantSale(
    InstantSale draft, {
    List<Uint8List> billPhotos = const [],
    List<Uint8List> productPhotos = const [],
  }) =>
      addInstantBill([(draft, productPhotos)], billPhotos: billPhotos);

  /// The products already saved on a bill, first to last.
  List<InstantSale> billLines(String brand, String billNo) {
    final key = InstantSale.billKeyOf(brand, billNo);
    return _sales.where((s) => s.billKey == key).toList()..sort((a, b) => a.lineNo.compareTo(b.lineNo));
  }

  /// Bills saved lately (each bill's first product), newest first: the
  /// ones another product can be added to.
  List<InstantSale> recentBills({int days = 60}) {
    final since = DateTime.now().subtract(Duration(days: days));
    final first = <String, InstantSale>{};
    for (final s in _sales) {
      if (s.billDate.isBefore(since)) continue;
      final f = first[s.billKey];
      if (f == null || s.lineNo < f.lineNo) first[s.billKey] = s;
    }
    return first.values.toList()..sort(_newestSale);
  }

  /// What is missing or wrong in one product's answers, or null.
  String? _lineProblem(InstantSale d, String which) {
    if (d.product.trim().isEmpty) return '${which}Write the product.';
    if (d.saleValue <= 0) return '${which}Write the sale value.';
    if (_saleOptions.asks('weight')) {
      if (d.byQuantity) {
        if (d.quantity < 1) return '${which}Write how many pieces.';
        if (d.gramsEach <= 0) return '${which}Write the grams of one piece.';
      } else if (d.grams <= 0) {
        return '${which}Write the total grams.';
      }
    }
    if (!d.isScheme && d.saleKind == 'price' && d.fixedPrice <= 0) return '${which}Write the fixed price.';
    if (!d.isGold && !d.isScheme && d.saleKind != 'price') {
      if (!InstantSale.silverTypes.containsKey(d.silverType)) return '${which}Pick Silver Jewellery or Silver Articles.';
      if (d.fixedPrice <= 0) return '${which}Write the full price before any discount.';
      if (d.silverType == 'jewellery' && d.totalGrams <= 0) return '${which}Write the grams (silver jewellery is paid per gram).';
    }
    if (_saleOptions.asks('making') && d.isGold && !d.isScheme && d.saleKind == 'coin' && d.making.trim().isEmpty) {
      return '${which}Write the VA on the bill.';
    }
    if (_saleOptions.asks('making') && d.isGold && !d.isScheme && d.saleKind == 'regular' &&
        d.saleType == 'One to one') {
      if (InstantSale.vaNotPct(d.actualVa)) {
        return '${which}The actual VA is the % on the tag (e.g. 18), not the rupee value.';
      }
      if (InstantSale.vaNotPct(d.making)) return '${which}The VA on the bill is a % (e.g. 16), not the rupee value.';
      if (InstantSale.goldLevel(d.actualVa, '0') == null) return '${which}Write the actual VA on the tag of the product.';
      if (InstantSale.goldLevel(d.actualVa, d.making) == null) return '${which}Write the VA on the bill.';
      if (InstantSale.billVaAboveTag(d.actualVa, d.making)) {
        return '${which}The VA on the bill (${d.making.replaceAll('%', '').trim()}%) is more than on the tag '
            '(${d.actualVa.replaceAll('%', '').trim()}%). Check both numbers.';
      }
    }
    return null;
  }

  /// Saves one bill: one or more products ([lines]: each product with its
  /// photos), as a new bill, or added to a bill already saved
  /// ([toExistingBill]: same bill number and brand). Each product is its
  /// own record and sheet row; the bill details (number, date, brand, who
  /// handled it, payment, platform, scheme) are the same on every line.
  /// The server puts the photos in the Drive folder and the rows on the
  /// sheet, under the bill's other rows.
  String? addInstantBill(
    List<(InstantSale, List<Uint8List>)> lines, {
    List<Uint8List> billPhotos = const [],
    bool toExistingBill = false,
  }) {
    if (!canAddInstantSale) return 'Only the sales team, the OTM or the CEO add sales.';
    if (lines.isEmpty) return 'Add a product.';
    final head = lines.first.$1;
    final billNo = head.billNo.trim();
    if (billNo.isEmpty) return 'Write the bill number.';
    if (head.handledById.isEmpty) return 'Pick who handled the sale.';
    if (head.billDate.isAfter(DateTime.now().add(const Duration(days: 1)))) return 'The bill date cannot be in the future.';
    final existing = billLines(head.brand, billNo);
    if (!toExistingBill && existing.isNotEmpty) {
      return 'Bill $billNo of ${head.brand} is already added. Pick it under "Existing bill" to add another product.';
    }
    if (toExistingBill && existing.isEmpty) return 'Bill $billNo of ${head.brand} is not saved yet.';
    if (!toExistingBill && head.isScheme && head.schemeValue <= 0) return 'Write the scheme amount used.';
    if (!toExistingBill && billPhotos.isEmpty) return 'Add a photo of the bill.';
    for (var n = 0; n < lines.length; n++) {
      final (d, photos) = lines[n];
      final which = lines.length > 1 ? 'Product ${n + 1}: ' : '';
      final wrong = _lineProblem(d, which);
      if (wrong != null) return wrong;
      if (photos.isEmpty) return '${which}Add at least one photo of the product.';
      if (photos.length > maxProductPhotos) return '${which}Up to $maxProductPhotos product photos.';
    }
    if (billPhotos.length > maxBillPhotos) return 'Up to $maxBillPhotos bill photos.';
    final all = [...billPhotos, for (final l in lines) ...l.$2];
    if (all.any((p) => base64Encode(p).length > _maxPhotoChars)) {
      return 'A photo is too large. Take it again a little farther away.';
    }
    final missing = _missingAnswer('sale', head.answers);
    if (missing != null) return missing;

    // Numbering continues on an existing bill: lines, bill and product photos.
    var lineNo = existing.fold<int>(0, (m, s) => s.lineNo > m ? s.lineNo : m);
    var billStart = existing.fold<int>(0, (n, s) => n + s.billPhotoIds.length) + 1;
    var productStart = existing.fold<int>(0, (n, s) => n + s.productPhotoIds.length) + 1;
    final base = existing.isNotEmpty ? existing.first : head;
    final saved = <InstantSale>[];
    for (var n = 0; n < lines.length; n++) {
      final (d, photos) = lines[n];
      lineNo++;
      final id = _id('SALE');
      final bills = n == 0 ? billPhotos : const <Uint8List>[];
      final billIds = [for (var i = 1; i <= bills.length; i++) '${id}_bill_$i'];
      final productIds = [for (var i = 1; i <= photos.length; i++) '${id}_product_$i'];
      // The photos first (the server reads them when the sale arrives).
      void photo(String pid, String kind, int i, Uint8List bytes) => _svc.saveDoc(
          'instant_sale_photos',
          pid,
          {
            'id': pid,
            'saleId': id,
            'kind': kind,
            'n': i,
            'mime': 'image/jpeg',
            'data': base64Encode(bytes),
            'createdBy': _me.id,
          },
          what: 'photo');
      for (var i = 0; i < bills.length; i++) {
        photo(billIds[i], 'bill', i + 1, bills[i]);
      }
      for (var i = 0; i < photos.length; i++) {
        photo(productIds[i], 'product', i + 1, photos[i]);
      }
      final sale = InstantSale.fromMap({
        ...d.toMap(),
        // The bill's details, the same on every product line.
        'billNo': base.billNo.trim().isEmpty ? billNo : base.billNo.trim(),
        'brand': base.brand,
        'billDate': base.billDate.toIso8601String(),
        'handledById': base.handledById,
        'handledByName': _nameOf(base.handledById),
        'payment': base.payment,
        'oldGold': base.oldGold,
        'platform': base.platform,
        'isScheme': base.isScheme,
        'schemeName': base.schemeName,
        // The scheme amount and the lead belong to the bill's first line.
        'schemeValue': lineNo == 1 ? base.schemeValue : 0,
        'leadId': lineNo == 1 ? base.leadId : '',
        'answers': base.answers,
        'billPhotoIds': billIds,
        'productPhotoIds': productIds,
        'billPhotoStart': billStart,
        'productPhotoStart': productStart,
        'lineNo': lineNo,
        'photosStatus': 'pending',
        'photosError': '',
        'id': id,
        'product': d.product.trim(),
        'createdBy': _me.id,
        'createdByName': _me.name,
        'createdAt': _nowIso,
        'sheetStatus': 'pending',
        'sheetError': '',
      });
      billStart += billIds.length;
      productStart += productIds.length;
      saved.add(sale);
    }
    _sales = [...saved, ..._sales]..sort(_newestSale);
    notifyListeners();
    for (final sale in saved) {
      _svc.saveDoc('instant_sales', sale.id, sale.toMap(), what: 'sale');
    }
    final first = saved.first;
    if (first.handledById != _me.id) {
      final total = saved.fold<num>(0, (s, x) => s + x.saleValue);
      eco.postBroadcastNotification(
        title: '🧾 Sale added for you: ${saved.map((s) => s.product).join(', ')}',
        content: '${first.brand} · bill ${first.billNo} · ${_rupees(total)} · added by ${_me.name}',
        senderName: _me.name,
        senderRole: _me.role,
        targetEmpIds: [first.handledById],
      );
    }
    HapticFeedback.mediumImpact(); // the sale is in: a light buzz
    return null;
  }

  /// "Customer received it": an against-order direct sale became one to one
  /// and now earns 0.50%. The server updates its sheet row.
  String? markSaleDelivered(String id) {
    if (!canAddInstantSale) return 'Only the sales team, the OTM or the CEO update sales.';
    final i = _sales.indexWhere((s) => s.id == id);
    if (i == -1) return 'Sale not found.';
    final s = _sales[i];
    if (!s.awaitsDelivery) return 'This sale is not waiting for delivery.';
    final next = InstantSale.fromMap({...s.toMap(), 'delivered': true, 'deliveredAt': _nowIso});
    final status = _sheetStatusAfterEdit(s.sheetStatus, s.sheetTab);
    final saved = InstantSale.fromMap({...next.toMap(), 'sheetStatus': status, 'sheetError': ''});
    _sales[i] = saved;
    notifyListeners();
    _svc.saveDoc(
        'instant_sales',
        id,
        {
          'delivered': true,
          'deliveredAt': saved.deliveredAt,
          'incentivePct': saved.incentivePct,
          'earn': saved.earn,
          'sheetCells': saved.sheetCells,
          'extraCells': saved.extraCells,
          'sheetStatus': status,
          'sheetError': '',
        },
        merge: true,
        what: 'sale');
    return null;
  }

  /// The OTM or the CEO removes a sale (entered by mistake). Its row on
  /// the sheet is not touched.
  String? deleteInstantSale(String id) {
    if (!canManage) return 'Only the OTM or the CEO removes a sale.';
    if (!_sales.any((s) => s.id == id)) return 'Sale not found.';
    _sales = _sales.where((s) => s.id != id).toList();
    notifyListeners();
    _svc.deleteDoc('instant_sales', id, what: 'sale');
    return null;
  }

  /// Whether I can correct [s]'s VA: the OTM or CEO, or whoever added or
  /// handled it.
  bool canFixSaleVa(InstantSale s) =>
      canManage || s.createdBy == _me.id || s.handledById == _me.id;

  /// Corrects a saved gold one-to-one sale's VA (tag and bill, in %): the
  /// incentive is worked out again and the sheet row is updated.
  String? correctSaleVa(String id, {required String actualVa, required String billVa}) {
    final i = _sales.indexWhere((s) => s.id == id);
    if (i == -1) return 'Sale not found.';
    final s = _sales[i];
    if (!canFixSaleVa(s)) return 'Only the OTM, the CEO or who added the sale can correct it.';
    if (!s.isGold || s.isScheme || s.saleKind != 'regular' || s.saleType != 'One to one') {
      return 'Only a gold one to one sale is worked out from the VA.';
    }
    final a = actualVa.replaceAll('%', '').trim();
    final b = billVa.replaceAll('%', '').trim();
    if (InstantSale.vaNotPct(a)) return 'The actual VA is the % on the tag (e.g. 18), not the rupee value.';
    if (InstantSale.vaNotPct(b)) return 'The VA on the bill is a % (e.g. 16), not the rupee value.';
    if (InstantSale.goldLevel(a, '0') == null) return 'Write the actual VA on the tag of the product.';
    if (InstantSale.goldLevel(a, b) == null) return 'Write the VA on the bill.';
    if (InstantSale.billVaAboveTag(a, b)) {
      return 'The VA on the bill ($b%) is more than on the tag ($a%). Check both numbers.';
    }
    final status = _sheetStatusAfterEdit(s.sheetStatus, s.sheetTab);
    final saved = InstantSale.fromMap({...s.toMap(), 'actualVa': a, 'making': b, 'sheetStatus': status, 'sheetError': ''});
    final edits = _withEdit(s.edits, s.facts, saved.facts);
    _sales[i] = InstantSale.fromMap({...saved.toMap(), 'edits': edits});
    notifyListeners();
    _svc.saveDoc(
        'instant_sales',
        id,
        {
          'actualVa': a,
          'making': b,
          'edits': edits,
          'incentivePct': saved.incentivePct,
          'earn': saved.earn,
          'sheetCells': saved.sheetCells,
          'extraCells': saved.extraCells,
          'sheetStatus': status,
          'sheetError': '',
        },
        merge: true,
        what: 'sale');
    return null;
  }

  // ------------------------------------------ editing a sale or scheme ---

  /// How the server is asked to bring the sheet row up to date: rewrite the
  /// row that is there, or add it when it never got there.
  static String _sheetStatusAfterEdit(String status, String tab) => switch (status) {
        'failed' || 'retry' => 'retry',
        _ => tab.isEmpty ? 'pending' : 'update',
      };

  static const _maxEdits = 30;

  /// [edits] with one more: what differs between [before] and [after].
  List<Map<String, dynamic>> _withEdit(List<SaleEdit> edits, Map<String, String> before, Map<String, String> after) {
    final all = [...edits, SaleEdit(by: _me.name, at: DateTime.now(), what: SaleEdit.describe(before, after))];
    return [for (final e in all.skip(all.length > _maxEdits ? all.length - _maxEdits : 0)) e.toMap()];
  }

  /// The saved answers with the ones on the form now: an emptied answer
  /// stays as '' (the saved ones are merged), and answers to questions no
  /// longer asked are kept.
  Map<String, String> _editedAnswers(String form, Map<String, String> saved, Map<String, String> typed) => {
        ...saved,
        for (final q in _saleOptions.questionsFor(form))
          if (typed.containsKey(q.label) || saved.containsKey(q.label)) q.label: typed[q.label] ?? '',
      };

  /// The fields of [after] that differ from [before], out of [keys].
  static Map<String, dynamic> _changed(Map<String, dynamic> before, Map<String, dynamic> after, List<String> keys) => {
        for (final k in keys)
          if (jsonEncode(before[k]) != jsonEncode(after[k])) k: after[k],
      };

  /// The bill's details, the same on every product of the bill.
  static const _billFields = [
    'billNo', 'billDate', 'brand', 'billKey', 'payment', 'oldGold', 'platform', 'handledById', 'handledByName',
    'isScheme', 'schemeName', 'schemeValue', 'answers', //
  ];

  /// One product's own details.
  static const _productFields = [
    'saleValue', 'metal', 'isCoin', 'product', 'detail', 'making', 'isOffer', 'saleType', 'vaLevel', 'coinTag',
    'actualVa', 'kind', 'fixedPrice', 'priceOffer', 'silverType', 'notes', 'weightMode', 'grams', 'quantity',
    'gramsEach', 'totalGrams', //
  ];

  static const _schemeFields = [
    'billNo', 'date', 'scheme', 'grams', 'amount', 'payment', 'platform', 'handledById', 'handledByName', 'notes',
    'answers', 'firstTime', 'depositValue', //
  ];

  /// What the server needs to find the row on the sheet once the details
  /// it is found by (bill number, product, value) have changed.
  static Map<String, dynamic> _rowNow(List<Object> cells, List<Map<String, Object>> extras) => {
        'cells': cells,
        'heads': [for (final x in extras) x['header']],
      };

  void _tellHandlers(Set<String> ids, String title, String content) {
    final to = [for (final id in ids) if (id.isNotEmpty && id != _me.id) id];
    if (to.isEmpty) return;
    eco.postBroadcastNotification(
      title: title,
      content: content,
      senderName: _me.name,
      senderRole: _me.role,
      targetEmpIds: to,
    );
  }

  /// Changes a saved sale (one product of a bill): the OTM or CEO, or
  /// whoever added or handled it. The bill's details (number, date, brand,
  /// who handled it, payment, platform, scheme, added questions) change on
  /// every product of the bill. The incentive is worked out again, the
  /// server rewrites the sheet row, and what changed is kept on the sale.
  /// Photos and the lead it closed stay as they are.
  String? editInstantSale(String id, InstantSale draft) {
    final s = _sales.where((x) => x.id == id).firstOrNull;
    if (s == null) return 'Sale not found.';
    if (!canFixSaleVa(s)) return 'Only the OTM, the CEO or who added or handled the sale can change it.';
    final billNo = draft.billNo.trim();
    if (billNo.isEmpty) return 'Write the bill number.';
    if (draft.handledById.isEmpty) return 'Pick who handled the sale.';
    if (draft.billDate.isAfter(DateTime.now().add(const Duration(days: 1)))) return 'The bill date cannot be in the future.';
    if (InstantSale.billKeyOf(draft.brand, billNo) != s.billKey && billLines(draft.brand, billNo).isNotEmpty) {
      return 'Bill $billNo of ${draft.brand} is already added. Check the bill number.';
    }
    if (draft.isScheme && draft.schemeValue <= 0) return 'Write the scheme amount used.';
    final wrong = _lineProblem(draft, '') ?? _missingAnswer('sale', draft.answers);
    if (wrong != null) return wrong;

    final lines = billLines(s.brand, s.billNo);
    final typed = draft.toMap();
    final updates = <(InstantSale, InstantSale, Map<String, dynamic>)>[];
    for (final l in lines) {
      final before = l.toMap();
      final next = InstantSale.fromMap({
        ...before,
        if (l.id == id)
          for (final f in _productFields) f: typed[f],
        for (final f in _billFields) f: typed[f],
        'billNo': billNo,
        'product': (l.id == id ? draft.product : l.product).trim(),
        'handledByName': draft.handledById == l.handledById ? l.handledByName : _nameOf(draft.handledById),
        // The scheme amount belongs to the bill's first product.
        'schemeValue': l.id == lines.first.id && draft.isScheme ? draft.schemeValue : 0,
        'schemeName': draft.isScheme ? draft.schemeName.trim() : '',
        'answers': _editedAnswers('sale', l.answers, draft.answers),
      });
      final changed = _changed(before, next.toMap(), [..._billFields, ..._productFields]);
      if (changed.isEmpty) continue;
      if (!canFixSaleVa(l)) {
        return 'This bill has a product added by ${l.createdByName}. Ask them, the OTM or the CEO to change the bill\'s details.';
      }
      final status = _sheetStatusAfterEdit(l.sheetStatus, l.sheetTab);
      final edits = _withEdit(l.edits, l.facts, next.facts);
      updates.add((
        l,
        InstantSale.fromMap({...next.toMap(), 'edits': edits, 'sheetStatus': status, 'sheetError': ''}),
        {
          ...changed,
          'incentivePct': next.incentivePct,
          'earn': next.earn,
          'sheetCells': next.sheetCells,
          'extraCells': next.extraCells,
          'edits': edits,
          if (l.onSheet) 'sheetOn': _rowNow(l.sheetCells, l.extraCells),
          'sheetStatus': status,
          'sheetError': '',
        },
      ));
    }
    if (updates.isEmpty) return 'Nothing was changed.';
    final saved = {for (final (_, next, _) in updates) next.id: next};
    _sales = [for (final x in _sales) saved[x.id] ?? x]..sort(_newestSale);
    notifyListeners();
    for (final (_, next, fields) in updates) {
      _svc.saveDoc('instant_sales', next.id, fields, merge: true, what: 'sale');
    }
    final shown = updates.firstWhere((u) => u.$1.id == id, orElse: () => updates.first).$2;
    _tellHandlers({s.handledById, shown.handledById}, '✏️ Sale changed: bill ${shown.billNo}',
        '${shown.edits.last.what} · changed by ${_me.name}');
    HapticFeedback.mediumImpact();
    return null;
  }

  /// Whether I can change [s]: the OTM or CEO, or whoever added or handled it.
  bool canEditScheme(InstantScheme s) => canManage || s.createdBy == _me.id || s.handledById == _me.id;

  /// Changes a saved scheme joining; the server rewrites its sheet row.
  String? editSchemeSale(String id, InstantScheme draft) {
    final s = _schemes.where((x) => x.id == id).firstOrNull;
    if (s == null) return 'Scheme not found.';
    if (!canEditScheme(s)) return 'Only the OTM, the CEO or who added or handled the scheme can change it.';
    final wrong = _schemeProblem(draft, exceptId: id);
    if (wrong != null) return wrong;
    final before = s.toMap();
    final typed = draft.toMap();
    final next = InstantScheme.fromMap({
      ...before,
      for (final f in _schemeFields) f: typed[f],
      'billNo': draft.billNo.trim(),
      'handledByName': draft.handledById == s.handledById ? s.handledByName : _nameOf(draft.handledById),
      'answers': _editedAnswers('scheme', s.answers, draft.answers),
    });
    final changed = _changed(before, next.toMap(), _schemeFields);
    if (changed.isEmpty) return 'Nothing was changed.';
    final status = _sheetStatusAfterEdit(s.sheetStatus, s.sheetTab);
    final edits = _withEdit(s.edits, s.facts, next.facts);
    final saved = InstantScheme.fromMap({...next.toMap(), 'edits': edits, 'sheetStatus': status, 'sheetError': ''});
    _schemes = [for (final x in _schemes) x.id == id ? saved : x]..sort(_newestScheme);
    notifyListeners();
    _svc.saveDoc(
        'scheme_sales',
        id,
        {
          ...changed,
          'incentivePct': saved.incentivePct,
          'earn': saved.earn,
          'sheetCells': saved.sheetCells,
          'extraCells': saved.extraCells,
          'edits': edits,
          if (s.onSheet) 'sheetOn': _rowNow(s.sheetCells, s.extraCells),
          'sheetStatus': status,
          'sheetError': '',
        },
        merge: true,
        what: 'scheme');
    _tellHandlers({s.handledById, saved.handledById}, '✏️ Scheme changed: ${saved.billNo}',
        '${saved.edits.last.what} · changed by ${_me.name}');
    HapticFeedback.mediumImpact();
    return null;
  }

  /// The OTM or the CEO removes a scheme (entered by mistake). Its row on
  /// the sheet is not touched.
  String? deleteSchemeSale(String id) {
    if (!canManage) return 'Only the OTM or the CEO removes a scheme.';
    if (!_schemes.any((s) => s.id == id)) return 'Scheme not found.';
    _schemes = _schemes.where((s) => s.id != id).toList();
    notifyListeners();
    _svc.deleteDoc('scheme_sales', id, what: 'scheme');
    return null;
  }

  /// Asks the server to add a sale to the sheet again (after it failed).
  String? retrySaleSheet(String id) {
    final i = _sales.indexWhere((s) => s.id == id);
    if (i == -1) return 'Sale not found.';
    final s = _sales[i];
    if (s.onSheet) return 'It is already on the sheet.';
    _sales[i] = InstantSale.fromMap({...s.toMap(), 'sheetStatus': 'retry', 'sheetError': ''});
    notifyListeners();
    _svc.saveDoc('instant_sales', id, {'sheetStatus': 'retry', 'sheetError': ''}, merge: true, what: 'sale');
    return null;
  }

  /// Sends a sale's photos to the Drive folder again.
  String? retrySalePhotos(String id) {
    final i = _sales.indexWhere((s) => s.id == id);
    if (i == -1) return 'Sale not found.';
    final s = _sales[i];
    if (s.photosStatus != 'failed' && s.photosStatus != 'waiting') return 'The photos are not stuck.';
    _sales[i] = InstantSale.fromMap({...s.toMap(), 'photosStatus': 'retry', 'photosError': ''});
    notifyListeners();
    _svc.saveDoc('instant_sales', id, {'photosStatus': 'retry', 'photosError': ''}, merge: true, what: 'sale');
    return null;
  }

  static int _newestScheme(InstantScheme a, InstantScheme b) {
    final d = b.date.compareTo(a.date);
    return d != 0 ? d : b.createdAt.compareTo(a.createdAt);
  }

  /// What is missing or wrong in a scheme's answers, or null.
  String? _schemeProblem(InstantScheme draft, {String exceptId = ''}) {
    if (draft.billNo.trim().isEmpty) return 'Write the bill or receipt number.';
    if (!InstantScheme.schemes.contains(draft.scheme)) return 'Pick the scheme.';
    if (draft.isDeposit && draft.grams <= 0) return 'Write the grams deposited.';
    if (draft.isDeposit && draft.depositValue <= 0) return 'Write the value of the deposit (₹).';
    if (!draft.isDeposit && draft.amount <= 0) return 'Write the scheme amount.';
    if (draft.handledById.isEmpty) return 'Pick who handled it.';
    if (draft.date.isAfter(DateTime.now().add(const Duration(days: 1)))) return 'The date cannot be in the future.';
    final missing = _missingAnswer('scheme', draft.answers);
    if (missing != null) return missing;
    final dup = _schemes.where((s) => s.id != exceptId && s.billNo.trim().toLowerCase() == draft.billNo.trim().toLowerCase() && s.scheme == draft.scheme);
    if (dup.isNotEmpty) return '${draft.billNo.trim()} (${draft.scheme}) is already added.';
    return null;
  }

  /// Saves a scheme joining; the server then adds it to the month's scheme
  /// tab.
  String? addSchemeSale(InstantScheme draft) {
    if (!canAddInstantSale) return 'Only the sales team, the OTM or the CEO add schemes.';
    final wrong = _schemeProblem(draft);
    if (wrong != null) return wrong;
    final rec = InstantScheme.fromMap({
      ...draft.toMap(),
      'id': _id('SCHEME'),
      'billNo': draft.billNo.trim(),
      'handledByName': _nameOf(draft.handledById),
      'createdBy': _me.id,
      'createdByName': _me.name,
      'createdAt': _nowIso,
      'sheetStatus': 'pending',
      'sheetError': '',
    });
    final saved = InstantScheme.fromMap({...rec.toMap(), 'sheetCells': rec.sheetCells});
    _schemes = [saved, ..._schemes]..sort(_newestScheme);
    notifyListeners();
    _svc.saveDoc('scheme_sales', saved.id, saved.toMap(), what: 'scheme');
    if (saved.handledById != _me.id) {
      eco.postBroadcastNotification(
        title: '🪙 Scheme added for you: ${saved.scheme}',
        content: '${saved.billNo} · ${saved.isDeposit ? '${saved.grams.toStringAsFixed(3)} g' : _rupees(saved.amount)}'
            ' · added by ${_me.name}',
        senderName: _me.name,
        senderRole: _me.role,
        targetEmpIds: [saved.handledById],
      );
    }
    HapticFeedback.mediumImpact();
    return null;
  }

  /// Asks the server to add a scheme to the sheet again.
  String? retrySchemeSheet(String id) {
    final i = _schemes.indexWhere((s) => s.id == id);
    if (i == -1) return 'Scheme not found.';
    if (_schemes[i].onSheet) return 'It is already on the sheet.';
    _schemes[i] = InstantScheme.fromMap({..._schemes[i].toMap(), 'sheetStatus': 'retry', 'sheetError': ''});
    notifyListeners();
    _svc.saveDoc('scheme_sales', id, {'sheetStatus': 'retry', 'sheetError': ''}, merge: true, what: 'scheme');
    return null;
  }

  /// Scheme joinings dated in [month].
  List<InstantScheme> schemesIn(DateTime month) => _schemes.where((s) => sameMonth(s.date, month)).toList();

  /// Scheme conversions through the mobile app in [month]: scheme joinings
  /// paid in the app (Instant Sale > Schemes) or finished "Mobile App
  /// Scheme" workflows, whichever is more (one joining is often both).
  int appSchemesIn(DateTime month) {
    final joined = schemesIn(month).where((s) => s.payment == 'App').length;
    final finished = _finished('app_scheme', month);
    return joined > finished ? joined : finished;
  }

  /// Orders that came through the mobile app in [month]: leads from the app
  /// converted that month and Instant Sale bills from the app (a bill made
  /// for one of those leads counts once).
  int appOrdersIn(DateTime month) {
    final leads = {
      for (final l in _leads)
        if (l.source == 'Mobile App' && sameMonth(convertedAt(l), month)) l.id,
    };
    return {
      for (final id in leads) 'lead|$id',
      for (final s in salesIn(month))
        if (s.platform == 'Mobile App' && !leads.contains(s.leadId)) s.billKey,
    }.length;
  }
  /// The first month the app records sales and schemes (Instant Sale). From
  /// then the app's numbers are the scorecard's, zeros included; earlier
  /// months keep what was typed from the sheet.
  static final appSalesStart = DateTime(2026, 12);
  static bool isAppMonth(DateTime month) => !DateTime(month.year, month.month).isBefore(appSalesStart);

  bool hasSchemesIn(DateTime month) => isAppMonth(month) || schemesIn(month).isNotEmpty;

  /// One-time deposits in [month] (grams) and monthly scheme value (₹).
  (num grams, num amount) schemeTotalsIn(DateTime month, {String? empId}) {
    num g = 0, a = 0;
    for (final s in schemesIn(month).where((s) => empId == null || s.handledById == empId)) {
      if (s.isDeposit) {
        g += s.grams;
      } else {
        a += s.amount;
      }
    }
    return (g, a);
  }

  /// One day's sales (same rule as the month: Instant Sales plus leads
  /// converted without one) and scheme joinings, with each person's share.
  ({int count, num value, num depositGrams, num schemeAmount, int schemes, List<(String, int, num)> people}) dayTotals(
      DateTime day) {
    bool same(DateTime? d) => d != null && d.year == day.year && d.month == day.month && d.day == day.day;
    final billed = {for (final s in _sales) if (s.leadId.isNotEmpty) s.leadId};
    // (who, bill, value): products of one bill are one order.
    final rows = <(String, String, num)>[
      for (final s in _sales.where((s) => same(s.billDate))) (s.handledByName, s.billKey, s.saleValue),
      for (final l in _leads.where((l) => same(convertedAt(l)) && !billed.contains(l.id))) (l.ownerName, 'lead|${l.id}', l.value),
    ];
    final people = <String, (Set<String>, num)>{};
    for (final (name, bill, v) in rows) {
      final p = people[name] ?? (<String>{}, 0);
      people[name] = (p.$1..add(bill), p.$2 + v);
    }
    final sch = _schemes.where((s) => same(s.date)).toList();
    return (
      count: {for (final r in rows) r.$2}.length,
      value: rows.fold<num>(0, (s, r) => s + r.$3),
      depositGrams: sch.where((s) => s.isDeposit).fold<num>(0, (s, x) => s + x.grams),
      schemeAmount: sch.where((s) => !s.isDeposit).fold<num>(0, (s, x) => s + x.amount),
      schemes: sch.length,
      people: [for (final e in people.entries) (e.key, e.value.$1.length, e.value.$2)]..sort((a, b) => b.$3.compareTo(a.$3)),
    );
  }

  /// Sales billed in [month].
  List<InstantSale> salesIn(DateTime month) => _sales.where((s) => sameMonth(s.billDate, month)).toList();

  /// Leads converted in [month] that no Instant Sale closed (so a sale typed
  /// for a lead is counted once).
  List<KonarLead> _unbilledConversions(DateTime month) {
    final billed = {for (final s in _sales) if (s.leadId.isNotEmpty) s.leadId};
    return _leads.where((l) => sameMonth(convertedAt(l), month) && !billed.contains(l.id)).toList();
  }

  /// The month's sales value: every Instant Sale plus leads converted
  /// without one.
  num salesValueIn(DateTime month) =>
      salesIn(month).fold<num>(0, (s, x) => s + x.saleValue) +
      _unbilledConversions(month).fold<num>(0, (s, l) => s + l.value);

  /// How many sales the month had (same rule as [salesValueIn]).
  int salesCountIn(DateTime month) => billsOf(salesIn(month)) + _unbilledConversions(month).length;

  /// How many bills [sales] are on (a bill with three products is one order).
  static int billsOf(Iterable<InstantSale> sales) => {for (final s in sales) s.billKey}.length;

  /// A person's sales value and scheme value in [month].
  (num sales, num schemes) personSales(String empId, DateTime month) {
    num sales = 0, schemes = 0;
    for (final s in salesIn(month).where((s) => s.handledById == empId)) {
      sales += s.saleValue;
      if (s.isScheme) schemes += s.schemeValue;
    }
    for (final l in _unbilledConversions(month).where((l) => l.ownerId == empId)) {
      sales += l.value;
    }
    return (sales, schemes);
  }

  /// Whether the app has any sale for [month] (then the monthly scorecard's
  /// sales numbers follow the app).
  bool hasSalesIn(DateTime month) =>
      isAppMonth(month) || salesIn(month).isNotEmpty || _unbilledConversions(month).isNotEmpty;

  static String _rupees(num v) {
    final s = v.round().toString();
    if (s.length <= 3) return '₹$s';
    final last3 = s.substring(s.length - 3);
    var rest = s.substring(0, s.length - 3);
    final parts = <String>[];
    while (rest.length > 2) {
      parts.insert(0, rest.substring(rest.length - 2));
      rest = rest.substring(0, rest.length - 2);
    }
    if (rest.isNotEmpty) parts.insert(0, rest);
    return '₹${parts.join(',')},$last3';
  }

  // ------------------------------------------------ scorecard breakdowns ---

  /// Every order in [month]'s sales, newest first: each Instant Sale bill
  /// (its products together) and each lead converted without one. Adds up
  /// to exactly [salesValueIn] and [salesCountIn].
  List<KonarSalesOrder> salesOrdersIn(DateTime month) {
    final bills = <String, List<InstantSale>>{};
    for (final s in salesIn(month)) {
      bills.putIfAbsent(s.billKey, () => []).add(s);
    }
    final out = <KonarSalesOrder>[
      for (final e in bills.entries) KonarSalesOrder.bill(e.key, e.value),
      for (final l in _unbilledConversions(month)) KonarSalesOrder.lead(l, convertedAt(l) ?? l.updatedAt),
    ];
    out.sort((a, b) => b.date.compareTo(a.date));
    return out;
  }

  /// What the app counted for scorecard item [key] ("channel.item") in
  /// [month], one line per finished to-do, listing or duty, newest first.
  /// Adds up to [monthCounts]' number for [key].
  List<({String title, int count, DateTime at, String? workflowId})> itemEntriesIn(String key, DateTime month) {
    final out = <({String title, int count, DateTime at, String? workflowId})>[];
    for (final w in eco.workflows) {
      for (final (k, n, at) in scoreEntriesOf(w)) {
        if (k == key && n > 0 && sameMonth(at, month)) out.add((title: w.title, count: n, at: at, workflowId: w.id));
      }
    }
    for (final t in eco.tasks) {
      final day = DateTime.tryParse(t.forDate ?? '');
      if (dutyScoreKeyOf(t.id) != key || day == null || t.scoreCount <= 0) continue;
      final at = DateTime(day.year, day.month, day.day, 12);
      final extra = [
        if (t.spend != null) '₹${t.spend} spent',
        if (t.leads != null) '${t.leads} leads',
      ];
      final title = extra.isEmpty ? t.title : '${t.title} · ${extra.join(' · ')}';
      if (sameMonth(at, month)) out.add((title: title, count: t.scoreCount, at: at, workflowId: null));
    }
    out.sort((a, b) => b.at.compareTo(a.at));
    return out;
  }

  // --------------------------------------------------- one person's month ---

  /// The workflow steps [empId] finished (or checked) in [month], newest first.
  List<({String workflowId, String workflow, String step, DateTime at})> stepsBy(String empId, DateTime month) {
    final out = <({String workflowId, String workflow, String step, DateTime at})>[];
    for (final w in eco.workflows) {
      for (final s in w.steps) {
        for (final v in [s.doneBy[empId], s.checkedBy[empId]]) {
          final at = DateTime.tryParse(v ?? '');
          if (at != null && sameMonth(at, month)) {
            out.add((workflowId: w.id, workflow: w.title, step: s.title, at: at));
          }
        }
      }
    }
    out.sort((a, b) => b.at.compareTo(a.at));
    return out;
  }

  /// The leads [empId] added or owns that were active in [month], ranked:
  /// converted first (biggest value first), then the open ones by how far
  /// along they are, then closed ones.
  List<KonarLead> leadsOf(String empId, DateTime month) {
    final mine = _leads
        .where((l) =>
            (l.createdBy == empId || l.ownerId == empId) &&
            (sameMonth(l.createdAt, month) || sameMonth(convertedAt(l), month) || sameMonth(l.updatedAt, month)))
        .toList();
    int stage(KonarLead l) {
      if (sameMonth(convertedAt(l), month) || l.isConverted) return 0;
      if (l.label == 'Not Interested') return 3;
      if (l.isClosed) return 2;
      return 1;
    }

    mine.sort((a, b) {
      final s = stage(a).compareTo(stage(b));
      if (s != 0) return s;
      final v = b.value.compareTo(a.value);
      if (v != 0) return v;
      final la = KonarLead.labels.indexOf(a.label), lb = KonarLead.labels.indexOf(b.label);
      if (la != lb) return lb.compareTo(la);
      return b.updatedAt.compareTo(a.updatedAt);
    });
    return mine;
  }

  /// [empId]'s sales in [month], biggest first.
  List<InstantSale> salesBy(String empId, DateTime month) =>
      salesIn(month).where((s) => s.handledById == empId).toList()..sort((a, b) => b.saleValue.compareTo(a.saleValue));

  // ------------------------------------------------------------- targets ---

  int _finished(String key, DateTime month, {String? brand}) => eco.workflows
      .where((w) =>
          w.templateKey == key && sameMonth(w.finishedAt, month) && (brand == null || w.brand == brand))
      .length;

  /// When this lead was converted to a sale (null if it was not).
  static DateTime? convertedAt(KonarLead l) {
    for (final h in l.history.reversed) {
      final text = h['text'] ?? '';
      // Its order was deleted later: the sale no longer counts.
      if (text.startsWith('Order #') && text.endsWith(' deleted')) return null;
      if (text == 'Converted to order') return DateTime.tryParse(h['at'] ?? '');
    }
    return null;
  }

  /// This month's Konar targets with what the app counted.
  List<KonarMetric> metricsFor(DateTime month) {
    final t = _settings.target;
    // Orders come from the Online Orders page (online_orders).
    final orders = eco.onlineOrders;
    final finishedOrders = orders.where((o) => o.status == 'completed' && sameMonth(orderFinishedAt(o), month)).toList();
    final monthLeads = _leads.where((l) => sameMonth(l.createdAt, month)).toList();
    // A sale counts in the month its lead was converted (not only once the
    // order is completed), so the target moves the day a sale is made.
    final convertedLeads = _leads.where((l) => sameMonth(convertedAt(l), month)).toList();
    final converted = convertedLeads.length;
    final delivered = _designs.where((d) => d.isDelivered && sameMonth(d.deliveredAt, month)).toList();
    final avgHours = delivered.isEmpty
        ? 0
        : (delivered.fold<double>(0, (s, d) => s + (d.hoursTaken ?? 0)) / delivered.length * 10).round() / 10;
    final acWeeks = _acReports.where((r) => sameMonth(DateTime.tryParse(r.id), month)).length;
    // Website listings: the numbers entered at each listing's Listing step.
    final listed = monthCounts(month);
    int listings(String brand) => brand == 'Vadivam'
        ? listed['listing.websiteVadivam'] ?? 0
        : (listed['listing.website'] ?? 0) - (listed['listing.websiteVadivam'] ?? 0);
    return [
      KonarMetric(
          key: 'sales_value',
          area: 'Sales',
          label: 'Order & sale value',
          target: t('sales_value'),
          // Instant Sales plus leads converted without one.
          actual: salesValueIn(month),
          unit: '₹'),
      KonarMetric(key: 'sales_orders', area: 'Sales', label: 'Sales orders', target: t('sales_orders'), actual: salesCountIn(month)),
      KonarMetric(key: 'conversations', area: 'Sales', label: 'New conversations', target: t('conversations'), actual: monthLeads.length),
      KonarMetric(key: 'conversions', area: 'Sales', label: 'Leads converted', target: t('conversions'), actual: converted),
      KonarMetric(
          key: 'happy_customers',
          area: 'Sales',
          label: 'Happy customers',
          target: t('happy_customers'),
          actual: finishedOrders.length),
      KonarMetric(
          key: 'content_reels', area: 'Instagram', label: 'Content reels', target: t('content_reels'), actual: _finished('content_reel', month)),
      KonarMetric(
          key: 'product_reels', area: 'Instagram', label: 'Product reels', target: t('product_reels'), actual: _finished('product_reel', month)),
      KonarMetric(key: 'stories', area: 'Instagram', label: 'Stories', target: t('stories'), actual: _finished('stories', month)),
      KonarMetric(key: 'carousels', area: 'Instagram', label: 'Carousel posts', target: t('carousels'), actual: _finished('carousel', month)),
      KonarMetric(key: 'listings_mn', area: 'Website', label: 'MN Jewel Park listings', target: t('listings_mn'), actual: listings('MN Jewel Park')),
      KonarMetric(key: 'listings_vadivam', area: 'Website', label: 'Vadivam listings', target: t('listings_vadivam'), actual: listings('Vadivam')),
      KonarMetric(
          key: 'online_orders',
          area: 'Website',
          label: 'Online orders',
          target: t('online_orders'),
          actual: orders.where((o) => sameMonth(DateTime.tryParse(o.createdAt), month)).length),
      KonarMetric(
          key: 'whatsapp_leads',
          area: 'WhatsApp',
          label: 'WhatsApp enquiries',
          target: t('whatsapp_leads'),
          actual: monthLeads.where((l) => l.source.startsWith('WhatsApp')).length),
      KonarMetric(
          key: 'app_orders',
          area: 'Mobile app',
          label: 'App orders',
          target: t('app_orders'),
          actual: appOrdersIn(month)),
      KonarMetric(
          key: 'schemes',
          area: 'Mobile app',
          label: 'Scheme conversions',
          target: t('schemes'),
          actual: appSchemesIn(month)),
      KonarMetric(
          key: 'google_leads',
          area: 'Google',
          label: 'Google leads',
          target: t('google_leads'),
          actual: monthLeads.where((l) => l.source == 'Google').length),
      KonarMetric(key: 'blogs', area: 'Google', label: 'SEO blogs', target: t('blogs'), actual: _finished('blog', month)),
      KonarMetric(
          key: 'design_hours',
          area: 'Design',
          label: 'Average design time',
          target: t('design_hours'),
          actual: avgHours,
          unit: 'h',
          lowerIsBetter: true,
          hasData: delivered.isNotEmpty),
      KonarMetric(key: 'ac_reports', area: 'Reports', label: 'GTM Engineer weekly reports', target: t('ac_reports'), actual: acWeeks),
    ];
  }

  /// The scorecard items ("channel.item") a connected to-do counts for. The
  /// server (functions/scorecard_sales.js) uses the same rules. Reels,
  /// stories and carousels count once when finished; a listing counts the
  /// numbers entered at its Listing step (an older one without numbers: one
  /// per platform when finished). WhatsApp, blogs and Google are typed.
  /// 'listing.websiteVadivam' is only for the monthly Vadivam listing.
  static List<String> scoreKeysOf(Workflow w) {
    switch (w.templateKey) {
      case 'content_reel':
        return ['instagram.contentReel'];
      case 'product_reel':
        return ['instagram.productReel'];
      case 'stories':
        return ['instagram.stories'];
      case 'carousel':
        return ['instagram.carousel'];
      case 'website_listing':
        final platforms = w.listingPlatformsUsed;
        return [
          for (final p in platforms) 'listing.${p.toLowerCase()}',
          if (w.brand == 'Vadivam' && platforms.contains('Website')) 'listing.websiteVadivam',
        ];
    }
    final k = channelTodoKeys[w.templateKey];
    return k == null ? const [] : [k];
  }

  /// Connected to-do type -> the scorecard item one finished adds to (the
  /// server's functions/scorecard_sales.js has the same list).
  static const channelTodoKeys = {
    'blog': 'google.blog',
    'insta_campaign': 'instagram.campaign',
    'wa_stories': 'whatsapp.stories',
    'wa_channels': 'whatsapp.channels',
    'wa_campaign': 'whatsapp.campaign',
    'app_campaign': 'mobileApp.campaign',
    'google_campaign': 'google.campaign',
    'snapchat': 'otherSocial.snapchat',
    'shorts': 'otherSocial.shorts',
  };

  /// The online team's daily duties that count on the scorecards: duty id
  /// -> what it is, its scorecard item and the role that does it. Each one
  /// is a personal to-do every day; its count (how many were done) adds to
  /// that day's item. The server (functions/scorecard_sales.js
  /// SCORE_DUTIES) has the same list.
  static const scoreDuties = <String, ScoreDuty>{
    'konar-product-reel': ScoreDuty('Instagram Product Reel', 'instagram.productReel', ['OTM']),
    'konar-insta-story': ScoreDuty('Instagram Story', 'instagram.stories', ['OTM'], target: 3),
    'konar-carousel': ScoreDuty('Instagram Carousel Post', 'instagram.carousel', ['OTM']),
    'konar-insta-campaign':
        ScoreDuty('Instagram Active Campaign', 'instagram.campaign', ['AC'], target: 2, campaign: true),
    'konar-web-campaign': ScoreDuty('Website Active Campaign', 'website.campaign', ['AC'], campaign: true),
    'konar-wa-story': ScoreDuty('WhatsApp Story', 'whatsapp.stories', ['OSH'], target: 3),
    'konar-wa-channel': ScoreDuty('WhatsApp Channel Post', 'whatsapp.channels', ['OS1'], target: 2),
    'konar-wa-campaign': ScoreDuty('WhatsApp Active Campaign', 'whatsapp.campaign', ['AC'], campaign: true),
    'konar-app-campaign': ScoreDuty('Mobile App Active Campaign', 'mobileApp.campaign', ['AC'], campaign: true),
    'konar-push': ScoreDuty('Push Notification', 'mobileApp.notification', ['OTM'], target: 3),
    'konar-blog': ScoreDuty('Google Blog', 'google.blog', ['AC'], everyDays: 3),
    'konar-google-campaign': ScoreDuty('Google Active Campaign', 'google.campaign', ['AC'], campaign: true),
    'konar-snapchat': ScoreDuty('Snapchat', 'otherSocial.snapchat', ['OSH'], target: 2),
    'konar-shorts': ScoreDuty('YouTube Shorts', 'otherSocial.shorts', ['OTM'], target: 2),
    'konar-linkedin': ScoreDuty('LinkedIn Post', 'otherSocial.linkedin', ['OTM']),
    'konar-x': ScoreDuty('X Post', 'otherSocial.xpost', ['OTM']),
  };

  /// The scorecard duty a to-do belongs to (by its id), if any.
  static ScoreDuty? scoreDutyOf(String todoId) {
    for (final e in scoreDuties.entries) {
      if (todoId.startsWith('DUTY-${e.key}-')) return e.value;
    }
    return null;
  }

  /// The scorecard item a duty to-do counts for (by its id), if any.
  static String? dutyScoreKeyOf(String todoId) => scoreDutyOf(todoId)?.key;

  /// Connected to-do types that became the duties above: one finished from
  /// [dutiesTakeOverFrom] no longer counts (the duty's to-do does).
  static const takenOverByDuties = WorkflowTemplate.nowDailyDuties;
  static final dutiesTakeOverFrom = DateTime(2026, 12, 19);

  /// A duty that counts on the scorecards (never deleted; the OTM or CEO
  /// can hand it to someone else on the team).
  static bool isScoreDuty(String dutyId) => scoreDuties.containsKey(dutyId);

  /// What [w] adds to the scorecards: (item, how many, on which day).
  static List<(String, int, DateTime)> scoreEntriesOf(Workflow w) {
    if (w.isOrder) return const [];
    if (w.isListing && w.hasListingCounts && w.listingAt != null) {
      final at = w.listingAt!;
      return [
        for (final p in w.listingPlatformsUsed) ('listing.${p.toLowerCase()}', w.listingDone[p] ?? 0, at),
        if (w.brand == 'Vadivam' && w.listingPlatformsUsed.contains('Website'))
          ('listing.websiteVadivam', w.listingDone['Website'] ?? 0, at),
      ];
    }
    final f = w.finishedAt;
    if (f == null) return const [];
    if (takenOverByDuties.contains(w.templateKey) && !f.isBefore(dutiesTakeOverFrom)) return const [];
    return [for (final k in scoreKeysOf(w)) (k, 1, f)];
  }

  Map<String, int> _counts(bool Function(DateTime at) when) {
    final out = <String, int>{};
    for (final w in eco.workflows) {
      for (final (k, n, at) in scoreEntriesOf(w)) {
        if (n <= 0 || !when(at)) continue;
        out[k] = (out[k] ?? 0) + n;
      }
    }
    // The online team's scorecard duties: how many each one's to-do counted.
    for (final t in eco.tasks) {
      final k = dutyScoreKeyOf(t.id);
      final day = DateTime.tryParse(t.forDate ?? '');
      if (k == null || day == null || t.scoreCount <= 0 || !when(DateTime(day.year, day.month, day.day, 12))) continue;
      out[k] = (out[k] ?? 0) + t.scoreCount;
    }
    return out;
  }

  /// What the app counted on each day of [month] (day of the month ->
  /// scorecard item -> number), read once.
  Map<int, Map<String, int>> dayCountsIn(DateTime month) {
    final out = <int, Map<String, int>>{};
    void add(String k, int n, DateTime at) {
      if (n <= 0 || !sameMonth(at, month)) return;
      final day = out.putIfAbsent(at.day, () => {});
      day[k] = (day[k] ?? 0) + n;
    }

    for (final w in eco.workflows) {
      for (final (k, n, at) in scoreEntriesOf(w)) {
        add(k, n, at);
      }
    }
    for (final t in eco.tasks) {
      final k = dutyScoreKeyOf(t.id);
      final day = DateTime.tryParse(t.forDate ?? '');
      if (k != null && day != null) add(k, t.scoreCount, day);
    }
    return out;
  }

  /// What the app counted for one day, by scorecard item ("channel.item").
  Map<String, int> dayCounts(DateTime day) => _counts((f) => konarDayKey(f) == konarDayKey(day));

  /// What the app counted in [month], by scorecard item.
  Map<String, int> monthCounts(DateTime month) => _counts((f) => sameMonth(f, month));

  /// Who moved which number this month.
  List<KonarContribution> contributions(DateTime month) {
    final out = <KonarContribution>[];
    for (final e in eco.allEmployees) {
      var steps = 0;
      var orders = 0;
      for (final w in eco.workflows) {
        for (final s in w.steps) {
          for (final v in [
            for (final x in s.doneBy.entries) if (x.key == e.id) x.value,
            for (final x in s.checkedBy.entries) if (x.key == e.id) x.value,
          ]) {
            if (sameMonth(DateTime.tryParse(v), month)) steps++;
          }
        }
      }
      orders = eco.onlineOrders
          .where((o) =>
              o.status == 'completed' &&
              sameMonth(orderFinishedAt(o), month) &&
              (o.reallocatedToEmpId ?? o.handledByEmpId) == e.id)
          .length;
      final leads = _leads.where((l) => l.createdBy == e.id && sameMonth(l.createdAt, month)).length;
      final designs = _designs.where((d) => d.designerId == e.id && d.isDelivered && sameMonth(d.deliveredAt, month)).length;
      final duties = eco.tasks
          .where((t) => t.empId == e.id && t.id.startsWith('DUTY-') && t.isCompleted && sameMonth(DateTime.tryParse(t.forDate ?? ''), month))
          .length;
      final conversions = _leads.where((l) => l.ownerId == e.id && sameMonth(convertedAt(l), month)).length;
      final sold = salesIn(month).where((s) => s.handledById == e.id).toList();
      final c = KonarContribution(
        empId: e.id,
        name: e.name,
        stepsDone: steps,
        leadsAdded: leads,
        ordersDone: orders,
        designsDelivered: designs,
        dutiesDone: duties,
        conversions: conversions,
        sales: billsOf(sold),
        salesValue: sold.fold<num>(0, (s, x) => s + x.saleValue),
        earn: sold.fold<int>(0, (s, x) => s + x.earn),
        schemes: schemesIn(month).where((s) => s.handledById == e.id).length,
      );
      if (c.total > 0) out.add(c);
    }
    out.sort(KonarContribution.byResults);
    return out;
  }

  // ------------------------------------------------------------- helpers ---

  static String _short(String s) => s.length > 60 ? '${s.substring(0, 57)}...' : s;
  static const _m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  static String _fmt(DateTime d) {
    final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
    return '${d.day} ${_m[d.month - 1]} $h:${d.minute.toString().padLeft(2, '0')} ${d.hour >= 12 ? 'PM' : 'AM'}';
  }

  static String _fmtDay(String key) {
    final d = DateTime.tryParse(key);
    return d == null ? key : '${d.day} ${_m[d.month - 1]}';
  }

  /// For tests: the duties as if they came from the server.
  @visibleForTesting
  void debugSetDuties(List<RecurringDuty> duties) => _duties = [...duties];

  /// For tests: today's to-dos made from duties for [empId].
  @visibleForTesting
  List<TaskItem> dutyTodosOf(String empId) => eco.tasks.where((t) => t.empId == empId && t.id.startsWith('DUTY-')).toList();
}

/// One order in a month's sales: an Instant Sale bill (all its products) or
/// a lead converted without a bill.
class KonarSalesOrder {
  final String key;
  final DateTime date;
  final num value;

  /// The bill's products (empty for a lead).
  final List<InstantSale> products;
  final KonarLead? lead;

  /// Who sold it (names joined when a bill's products were sold by more
  /// than one person).
  final List<String> people;
  final String platform;

  const KonarSalesOrder._(this.key, this.date, this.value, this.products, this.lead, this.people, this.platform);

  factory KonarSalesOrder.bill(String key, List<InstantSale> products) {
    final ps = [...products]..sort((a, b) => a.lineNo.compareTo(b.lineNo));
    return KonarSalesOrder._(
      key,
      ps.map((p) => p.billDate).reduce((a, b) => a.isBefore(b) ? a : b),
      ps.fold<num>(0, (s, p) => s + p.saleValue),
      ps,
      null,
      [for (final n in {for (final p in ps) p.handledByName}) n],
      ps.first.platform,
    );
  }

  factory KonarSalesOrder.lead(KonarLead l, DateTime at) =>
      KonarSalesOrder._('lead|${l.id}', at, l.value, const [], l, [l.ownerName], l.source);

  bool get isLead => lead != null;

  /// "Bill 123 · MN Jewel Park", or the lead's customer.
  String get title => isLead
      ? lead!.customerName
      : 'Bill ${products.first.billNo}${products.first.brand.isEmpty ? '' : ' · ${products.first.brand}'}';
}

/// A daily duty that counts on the scorecards ([KonarStore.scoreDuties]).
class ScoreDuty {
  /// The to-do's title.
  final String name;

  /// The scorecard item ("channel.item") its count adds to.
  final String key;

  /// The Konar roles that do it.
  final List<String> roles;

  /// How many make the day's target (the to-do is done at this count).
  final int target;

  /// Every day, or every few days (blogs: 2 a week).
  final int everyDays;

  /// An active campaign: today's spend and leads are noted too.
  final bool campaign;

  final String time;

  const ScoreDuty(
    this.name,
    this.key,
    this.roles, {
    this.target = 1,
    this.everyDays = 1,
    this.campaign = false,
    this.time = '11:00 AM',
  });

  String get note => [
        target > 1 ? '$target a day; tap to add each one (you can go past $target).' : 'Every day.',
        if (campaign) "Note today's spend and the leads it brought.",
        'Counts on the daily and monthly scorecard.',
      ].join(' ');
}
