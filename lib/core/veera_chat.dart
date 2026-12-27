import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'calc.dart';
import 'emp_data.dart';
import 'lead_docs.dart';
import 'leave_rules.dart';
import 'server_client.dart';
import 'store.dart';
import 'veera.dart';

const int kVeeraMaxChars = 1000;
const int _kKeep = 40;

String _n(double v) => v == v.roundToDouble() ? '${v.toInt()}' : v.toStringAsFixed(1);
String _plural(num n, String one, [String? many]) => n == 1 ? one : (many ?? '${one}s');

/// What Veera can say about the signed-in person from the data on this phone.
VeeraFacts veeraFactsOf(AppState s, {DateTime? now}) {
  final t = now ?? DateTime.now();
  final out = <String, String>{};
  final acc = s.account;
  final first = (acc?.name ?? '').trim().split(' ').first;
  if (first.isNotEmpty) out['name'] = first;

  if (s.isEmployee) {
    final emp = s.emp;
    final open = emp.open;
    final today = dayKey(t);
    final worked = emp.workedOn(today);
    String hm(Duration d) => '${d.inHours}h ${(d.inMinutes % 60).toString().padLeft(2, '0')}m';
    if (open != null) {
      out['attendance'] = 'You are checked in since ${clockText(open.inMs)}. Worked so far today: ${hm(worked)}.';
    } else if (emp.sessionsOn(today).isNotEmpty) {
      out['attendance'] = 'You are checked out. Today you worked ${hm(worked)} in all.';
    } else {
      out['attendance'] = 'You have not checked in today.';
    }

    final b = leaveBalance(emp, t);
    final pending = emp.leaves.where((l) => l.status == 'Pending').length;
    out['leaves'] = 'Casual leave left: ${_n(b.casualLeft)}. Sick leave left this month: ${_n(b.sickLeft)}. '
        'Earned leave: ${b.earnedDays} ${_plural(b.earnedDays, 'day')} (${_n(b.overtime)} extra hours worked so far, ${_n(b.toNextEarned)} more for the next day). '
        '${pending == 0 ? 'No leave request is waiting.' : '$pending leave ${_plural(pending, 'request is', 'requests are')} waiting for a decision.'}';

    final openLeads = emp.leads.where((l) => l.stage != 'Won' && l.stage != 'Lost').toList();
    final won = emp.leads.where((l) => l.stage == 'Won').length;
    final lost = emp.leads.where((l) => l.stage == 'Lost').length;
    out['leads'] = emp.leads.isEmpty
        ? 'You have no leads yet. Open Leads on the home page and tap + to add one.'
        : 'You have ${openLeads.length} open ${_plural(openLeads.length, 'lead')} ($won won, $lost lost).';

    final short = <String>[];
    for (final l in openLeads) {
      final p = docProgress(emp.docItemsFor(l.state), l.docs);
      if (!p.complete) short.add('${l.name} (${p.done}/${p.total})');
    }
    out['docs'] = openLeads.isEmpty
        ? 'You have no open leads, so no documents are due.'
        : short.isEmpty
            ? 'All your open leads have every required document. Well done!'
            : '${short.length} of your ${openLeads.length} open ${_plural(openLeads.length, 'lead')} still ${short.length == 1 ? 'needs' : 'need'} documents: ${short.take(4).join(', ')}${short.length > 4 ? ' and more' : ''}.';

    final q = emp.quotes.where((x) {
      final d = DateTime.fromMillisecondsSinceEpoch(x.createdMs);
      return d.year == t.year && d.month == t.month;
    }).length;
    out['quotes'] = 'You made $q ${_plural(q, 'quotation')} this month.';

    if (s.live) {
      final w = emp.pendingCount;
      out['sync'] = w == 0 ? 'Everything on this phone is already saved on the server.' : '$w ${_plural(w, 'item is', 'items are')} waiting on this phone to go to the server. They go by themselves when there is a network.';
    }
  }

  // inverters: the employee's plants, or the customer's own plant
  if (s.isEmployee) {
    final plants = s.fleet;
    if (plants.isEmpty) {
      out['plants'] = 'No inverter plant is added on this phone yet. Open the Inverter tab and tap Add plant.';
    } else {
      var online = 0;
      var kw = 0.0, kwh = 0.0;
      for (final p in plants) {
        final sn = p.snap;
        if (sn == null) continue;
        if (sn.plantStatus.toLowerCase() == 'online') online++;
        kw += sn.currentKw;
        kwh += sn.todayKwh;
      }
      out['plants'] = '${plants.length} ${_plural(plants.length, 'plant')}: $online online. Making ${_n(double.parse(kw.toStringAsFixed(1)))} kW now and ${_n(double.parse(kwh.toStringAsFixed(1)))} kWh today.';
    }
  } else {
    final sn = s.activePlant?.snap;
    out['generation'] = sn == null
        ? 'No inverter is connected yet. Open the Inverter tab and connect yours with the login of its online portal.'
        : 'Your plant is ${sn.plantStatus.isEmpty ? 'in an unknown state' : sn.plantStatus}. Now: ${fmt1(sn.currentKw)} kW. Today: ${fmt1(sn.todayKwh)} kWh. This month: ${fmt1(sn.monthKwh)} kWh. In all: ${fmt1(sn.totalKwh)} kWh.';
    if (s.site.kwp > 0) out['system'] = 'The system size in your estimate is ${_n(s.site.kwp)} kW. Open the Estimator tab to change it.';
  }
  return out;
}

/// One person's conversation with Veera. There is one chat for staff and a separate one for customers: they never share
/// messages, and everything is wiped when somebody signs out of the phone.
class VeeraChat extends ChangeNotifier {
  final VeeraRole role;
  final bool Function() isManager;
  final VeeraFacts Function() facts;

  /// Null when the phone is not connected to the server or the server has no AI key.
  final ServerClient? Function() aiServer;
  SharedPreferences? prefs;

  List<VeeraMsg> messages = [];
  List<String> chips = [];
  bool busy = false;

  /// Told about every new answer (the open chat uses it to read the answer aloud).
  /// [spoken] is true when the question was spoken into the microphone.
  void Function(VeeraMsg reply, {required bool spoken})? onReply;

  /// Read every answer aloud (the speaker button in the chat header). Kept on this phone.
  bool get readAloud => _readAloud ?? prefs?.getBool('veera_read_aloud') ?? false;
  bool? _readAloud;
  set readAloud(bool v) {
    _readAloud = v;
    prefs?.setBool('veera_read_aloud', v);
    notifyListeners();
  }

  /// The AI said no for today (daily limit): built-in answers only until the day ends.
  String _pausedDay = '';
  bool _disposed = false;

  VeeraChat({required this.role, required this.isManager, required this.facts, required this.aiServer, this.prefs}) {
    _load();
  }

  String get _key => 'veera_chat_${role.name}';

  void _load() {
    final raw = prefs?.getString(_key);
    if (raw == null) return;
    try {
      final l = jsonDecode(raw);
      if (l is List) messages = l.whereType<Map>().map((e) => VeeraMsg.fromJson(e.cast<String, dynamic>())).toList();
    } catch (_) {}
  }

  void _save() {
    if (messages.length > _kKeep) messages = messages.sublist(messages.length - _kKeep);
    prefs?.setString(_key, jsonEncode(messages.map((m) => m.toJson()).toList()));
  }

  List<String> get starters => VeeraBrain.starters(role, manager: isManager());

  void clear() {
    messages = [];
    chips = [];
    prefs?.remove(_key);
    notifyListeners();
  }

  /// Wipes the saved conversations of both kinds (used at sign-out).
  static Future<void> wipeSaved(SharedPreferences? p) async {
    for (final r in VeeraRole.values) {
      await p?.remove('veera_chat_${r.name}');
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  Future<void> ask(String text, {bool spoken = false}) async {
    final q = text.trim();
    if (q.isEmpty || busy) return;
    final question = q.length > kVeeraMaxChars ? q.substring(0, kVeeraMaxChars) : q;
    final history = [for (final m in messages.reversed.take(12).toList().reversed) (fromUser: m.fromUser, text: m.text)];
    messages = [...messages, VeeraMsg(fromUser: true, text: question, ms: DateTime.now().millisecondsSinceEpoch)];
    busy = true;
    chips = [];
    notifyListeners();

    final f = facts();
    final built = VeeraBrain.answer(question, role: role, manager: isManager(), facts: f);
    var reply = built.text;
    var source = 'app';
    var outChips = built.chips;
    Map<String, dynamic>? quote;

    // An answer from the person's own data is instant and exact: no AI is needed for it.
    final srv = built.settled ? null : aiServer();
    final today = dayKey(DateTime.now());
    if (srv != null && _pausedDay != today) {
      try {
        final r = await srv.veera(question, history);
        // Belt and braces: the server says which assistant answered. Anything else is thrown away.
        if (r.role == role.name && r.reply.trim().isNotEmpty) {
          reply = r.reply.trim();
          source = 'ai';
          outChips = const [];
          // only staff ever get a quotation card, whatever the server sent
          if (role == VeeraRole.employee) quote = r.quotation;
        }
      } on ServerException catch (e) {
        if (e.code == 'veera_daily_limit') _pausedDay = today;
      } catch (_) {
        // offline or the AI is busy: the built-in answer stands
      }
    }

    // No built-in topic fits and the smart answers are not reachable: say how to get a full answer.
    if (source == 'app' && built.unknown) {
      reply += srv == null
          ? '\n\nFor a full answer to any solar question, connect to the office server with the smart answers switched on.'
          : '\n\nThe smart answer could not be reached just now. Please try again in a moment.';
    }

    final msg = VeeraMsg(fromUser: false, text: reply, ms: DateTime.now().millisecondsSinceEpoch, source: source, quote: quote);
    messages = [...messages, msg];
    chips = outChips;
    busy = false;
    _save();
    notifyListeners();
    onReply?.call(msg, spoken: spoken);
  }
}
