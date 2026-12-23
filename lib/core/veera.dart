/// Veera's built-in answers. They work with no network and cost nothing.
/// Employees and customers have separate topic lists: a question is only ever matched against the list of
/// the person who is signed in, so a customer never gets staff answers and a member of staff never gets the customer ones.
library;

enum VeeraRole { employee, customer }

/// One line of the conversation.
class VeeraMsg {
  final bool fromUser;
  final String text;
  final int ms;

  /// 'app' (built-in answer), 'ai' (answered by the real AI on the laptop server) or '' for the person's own words.
  final String source;
  const VeeraMsg({required this.fromUser, required this.text, required this.ms, this.source = ''});

  Map<String, dynamic> toJson() => {'u': fromUser, 't': text, 'ms': ms, if (source.isNotEmpty) 's': source};
  factory VeeraMsg.fromJson(Map<String, dynamic> j) => VeeraMsg(fromUser: j['u'] == true, text: '${j['t'] ?? ''}', ms: (j['ms'] as num?)?.toInt() ?? 0, source: '${j['s'] ?? ''}');
}

class VeeraReply {
  final String text;
  final List<String> chips;

  /// True when the phone's answer is complete: worked out from the person's own data, or a greeting. No AI is needed or wanted.
  final bool settled;
  const VeeraReply(this.text, [this.chips = const [], this.settled = false]);
}

class _Topic {
  final String id;

  /// Word beginnings: "leav" matches leave, leaves, leaving. Two words must follow each other.
  final List<String> keys;
  final String answer;

  /// A line from the person's own data (see [VeeraFacts]) given when the question asks "how many / what is my ...".
  final String? fact;
  final List<String> chips;
  const _Topic(this.id, this.keys, this.answer, {this.fact, this.chips = const []});
}

/// Sentences worked out from what is saved on this phone, keyed by topic. A missing key means "nothing to say".
typedef VeeraFacts = Map<String, String>;

const _statusWords = ['which ', 'how many', 'how much', 'left', 'balance', 'status', 'pending', 'today', 'total', 'count', 'open', 'done', 'my ', 'am i', 'do i have', 'did i'];

// ---------------------------------------------------------------- employees

const _employee = <_Topic>[
  _Topic(
    'attendance',
    ['attend', 'check in', 'checkin', 'check out', 'checkout', 'punch', 'office hours', 'in office', 'present'],
    'Open Attendance from the home page and tap Check in when you start and Check out when you finish. The phone\'s location decides if you are in the office or out in the field. Office hours are 9 AM to 6 PM. Time outside those hours counts as extra work.',
    fact: 'attendance',
    chips: ['Leave balance', 'What is overtime?'],
  ),
  _Topic(
    'leaves',
    ['leav', 'holiday', 'casual', 'sick', 'half day', 'time off', 'loss of pay', 'earned'],
    'In Attendance, open Leaves and tap New request. Casual leave: 1 day is added every month and unused days carry forward (it starts again at 1 in January). Sick leave: 1 day a month, not carried forward. Earned leave comes from extra work hours. There are also Half day and Loss of pay. Your manager approves or rejects the request.',
    fact: 'leaves',
    chips: ['What is overtime?', 'Tour bill'],
  ),
  _Topic(
    'overtime',
    ['overtime', 'extra work', 'extra hours', 'earned leave', 'over time'],
    'Hours worked before 9 AM or after 6 PM are extra work. Every 24 hours of extra work gives you 1 day of Earned leave. Your attendance page shows how many hours you have.',
    fact: 'leaves',
    chips: ['Leave balance'],
  ),
  _Topic(
    'tour',
    ['tour', 'travel', 'fuel', 'petrol', 'kilomet', 'km ', 'claim', 'reimburs', 'bill proof'],
    'In Attendance, open Tour bills and add one: date, site, kilometres and photos of the proof. The default rate is Rs 3 for every km. Your manager approves it and then it is marked paid.',
    chips: ['Leave balance', 'Check in'],
  ),
  _Topic(
    'docs',
    ['document', 'upload', 'aadhaar', 'aadhar', 'pan card', 'checklist', 'discom', 'net meter', 'handover', 'subsidy claim'],
    'Open a lead and tap the Documents row. The list depends on the customer\'s state, so check the State on the lead is right. It runs from the quotation to the end of the project. For each step tap it and add a photo, a gallery picture or a file (PDF, picture, Word or Excel, up to 5 MB). It is saved on your phone and goes to the server when there is a network. The quotation you make from the lead is added by itself.',
    fact: 'docs',
    chips: ['Add a lead', 'Make a quotation'],
  ),
  _Topic(
    'quote',
    ['quotation', 'quote', 'proposal', 'give a quo'],
    'Open Give a Quotation on the home page, or tap Quotation on a lead card. Fill in the customer and the system, then make the PDF or the Word file. A quotation made from a lead is saved into that lead\'s Documents.',
    fact: 'quotes',
    chips: ['Documents', 'Quick estimate'],
  ),
  _Topic(
    'leads',
    ['lead', 'customer follow', 'follow up', 'followup', 'enquiry', 'prospect', 'won', 'whatsapp'],
    'Open Leads on the home page and tap + to add one: name, mobile, address, state, size in kW, source and notes. On a lead card you can call or WhatsApp, change the stage (New, Site survey, Quotation sent, Negotiation, Won, Lost), make a quotation and open Documents.',
    fact: 'leads',
    chips: ['Documents', 'Make a quotation'],
  ),
  _Topic(
    'estimate',
    ['estimat', 'system size', 'how many kw', 'bill to', 'units', 'payback', 'roof'],
    'For a quick idea use Quick Estimator on the home page: enter the customer\'s monthly bill and it gives the system size. For the full calculation open the Estimator tab: units or bill, tariff, roof area, system type, DCR or non-DCR and the panel. It shows the size, cost, subsidy, saving and payback.',
    chips: ['Subsidy', 'Make a quotation'],
  ),
  _Topic(
    'subsidy',
    ['subsid', 'surya', 'pm ', 'dcr', 'incentive', 'rebate'],
    'The app uses the central PM Surya Ghar style subsidy for homes: Rs 30,000 per kW up to 2 kW and Rs 18,000 for the 3rd kW, so the most is Rs 78,000. It needs DCR modules. Commercial and industrial roofs get no central subsidy, and a state top-up may apply. Tell the customer to confirm the latest rules.',
    chips: ['Estimate a system', 'Make a quotation'],
  ),
  _Topic(
    'inverter',
    ['inverter', 'plant', 'solis', 'growatt', 'generation', 'live power', 'kwh', 'portal', 'monitor'],
    'Open the Inverter tab and tap Add plant. Enter the login of the inverter company\'s portal (or its API key). The app then reads the live power and energy by itself in the background. If it says it could not read a plant, check the login and the network.',
    fact: 'plants',
    chips: ['Offline use', 'Sign in problem'],
  ),
  _Topic(
    'offline',
    ['offline', 'no network', 'no internet', 'sync', 'not saved', 'server', 'wifi', 'wi fi', 'data not'],
    'The app works without a network and keeps everything on your phone. When the network is back it sends and fetches by itself. You can also tap Sync. A small count shows how many items are waiting to go.',
    fact: 'sync',
    chips: ['Documents', 'Sign in problem'],
  ),
  _Topic(
    'signin',
    ['sign in', 'signin', 'login', 'log in', 'otp', 'code', 'not registered', 'password', 'sms'],
    'Sign in with your registered mobile number and the OTP that arrives by SMS. If the app says the number is not registered or is switched off, the office has to fix it. Please do not share your OTP with anyone.',
    chips: ['Offline use'],
  ),
  _Topic(
    'salary',
    ['salary', 'pay slip', 'payslip', 'payroll', 'wages', 'increment'],
    'Salary and the monthly sheet are not in this app. They are only with the office admin. Please ask the office.',
    chips: ['Leave balance'],
  ),
  _Topic(
    'profile',
    ['profile', 'photo', 'my name', 'designation', 'language', 'settings', 'dark mode', 'theme'],
    'Tap your picture or name on the home page for your profile and photo. Your designation and details are changed only by the office admin. Language and the look of the app are in Settings.',
    chips: ['Sign in problem'],
  ),
];

const _manager = <_Topic>[
  _Topic(
    'approvals',
    ['approv', 'reject', 'decide', 'pending leave', 'team leave', 'team bill', 'reimbursed'],
    'On the home page open Approvals. It lists the leaves and tour bills of your team that are waiting. Open one, add a note if you like, then approve or reject. A tour bill can later be marked as paid.',
    fact: 'approvals',
    chips: ['Team records', 'Shared plants'],
  ),
  _Topic(
    'team',
    ['team', 'staff attendance', 'my people', 'reporting'],
    'As a manager you can see the records of your team (attendance, leaves, tour bills, leads and quotations) and decide their leaves and bills from Approvals.',
    chips: ['Approvals'],
  ),
  _Topic(
    'shared',
    ['shared plant', 'share plant', 'shared', 'share', 'add once', 'every manager', 'same plant', 'again and again'],
    'Inverter plants are shared among managers. Add a plant once and every manager\'s phone gets it when they sign in, and later changes arrive by themselves. Nobody needs to add it again. If you remove a plant it goes for every manager. The logins stay on the laptop server and on managers\' phones, and they leave your phone when you sign out.',
    fact: 'plants',
    chips: ['Inverter plants', 'Approvals'],
  ),
];

// ---------------------------------------------------------------- customers

const _customer = <_Topic>[
  _Topic(
    'estimator',
    ['estimat', 'system size', 'how many kw', 'what size', 'bill', 'units', 'payback', 'how much will', 'roof', 'save', 'saving'],
    'Open the Estimator tab. Enter your monthly units or the bill amount (or fetch your bill history), the cost per unit, your roof area, the type of system (on-grid, off-grid or hybrid) and DCR or non-DCR panels. The app then shows the system size in kW, the cost, the subsidy, the monthly saving and the payback time, and can make a PDF.',
    fact: 'system',
    chips: ['Subsidy', 'What is DCR?'],
  ),
  _Topic(
    'subsidy',
    ['subsid', 'surya', 'pm ', 'incentive', 'rebate', 'government'],
    'For homes the app uses the central PM Surya Ghar style subsidy: Rs 30,000 per kW up to 2 kW and Rs 18,000 for the 3rd kW, so the most is Rs 78,000. You need DCR panels and a grid-connected home system. Offices, shops and factories get no central subsidy. Your state may add a top-up. Rules change, so please confirm with Gensolar.',
    chips: ['What is DCR?', 'Estimate my system'],
  ),
  _Topic(
    'dcr',
    ['dcr', 'domestic content', 'non dcr', 'made in india'],
    'DCR panels are made in India with Indian solar cells. They are needed to get the subsidy. Non-DCR panels are open category, usually cost less and get no subsidy. The Estimator has a short DCR guide.',
    chips: ['Subsidy'],
  ),
  _Topic(
    'appliance',
    ['appliance', 'fan', 'ac ', 'fridge', 'tv ', 'light', 'load', 'motor', 'pump', 'geyser', 'watt'],
    'Open Appliance Analysis. Add your fan, lights, AC, fridge and so on with the hours you use them. The app works out your daily units and suggests a system size.',
    chips: ['Estimate my system', 'Battery backup'],
  ),
  _Topic(
    'battery',
    ['battery', 'backup', 'hybrid', 'off grid', 'offgrid', 'power cut', 'night', 'ups'],
    'A normal on-grid system stops in a power cut. For backup choose Hybrid (or Off-grid) in the Estimator and set the backup hours. A battery adds to the cost, and the app shows the battery size it needs.',
    chips: ['Estimate my system'],
  ),
  _Topic(
    'inverter',
    ['inverter', 'live', 'generation', 'generated', 'produc', 'kwh', 'today', 'plant', 'online', 'portal', 'monitor', 'output'],
    'Open the Inverter tab and connect your inverter with the login of its online portal. You then see the live power, today\'s, this month\'s and total energy, and whether the plant is online.',
    fact: 'generation',
    chips: ['Panel cleaning', 'Low output'],
  ),
  _Topic(
    'low',
    ['low output', 'less power', 'less generation', 'not working', 'dropped', 'fault', 'alarm', 'error'],
    'Output drops with cloud, dust or shade. Look at the Inverter tab to see if the plant is online. If the plant shows a fault, or the power stays low on a clear day, please call the Gensolar office. Do not open the inverter yourself.',
    fact: 'generation',
    chips: ['Panel cleaning'],
  ),
  _Topic(
    'cleaning',
    ['clean', 'dust', 'wash', 'maintenance', 'service', 'remind'],
    'Dust lowers the power. Wipe the panels with plain water early in the morning or in the evening, never when they are hot, and never step on them. The Service tab has a Maintenance log and a cleaning reminder.',
    chips: ['Low output', 'Tilt and angle'],
  ),
  _Topic(
    'tilt',
    ['tilt', 'angle', 'level', 'bubble', 'direction', 'azimuth', 'south', 'shade'],
    'The Service tab has Tilt and Angles (the best angle for your place) and a Bubble Level to check your panels or stand are straight.',
    chips: ['Panel cleaning'],
  ),
  _Topic(
    'space',
    ['space weather', 'solar storm', 'sunspot', 'flare', 'kp'],
    'Space Weather is in the Service tab. It shows the sun\'s activity. It does not affect a home solar system in a way you need to act on.',
  ),
  _Topic(
    'settings',
    ['language', 'telugu', 'hindi', 'odia', 'punjabi', 'settings', 'dark', 'theme', 'text size', 'profile'],
    'Open Settings (the gear on the home page) to change the language (Telugu, Hindi, English, Odia or Punjabi) and the look of the app. Your profile is next to it.',
  ),
  _Topic(
    'signin',
    ['sign in', 'signin', 'login', 'log in', 'otp', 'code', 'not registered', 'sms'],
    'Sign in with your registered mobile number and the OTP that comes by SMS. If the app says the number is not registered, call the Gensolar office so they can add it. Please never share your OTP.',
  ),
  _Topic(
    'office',
    ['contact', 'call', 'complaint', 'quotation', 'quote', 'install', 'price', 'cost of', 'order', 'warranty', 'office'],
    'For a quotation, an installation date, a bill, a warranty or a complaint, please call the Gensolar office. I can explain the app, the estimator, the subsidy and your solar system.',
    chips: ['Estimate my system', 'Subsidy'],
  ),
  _Topic(
    'staff_only',
    ['attendance', 'salary', 'leave', 'tour bill', 'lead', 'approval', 'check in'],
    'That part of the app is for Gensolar staff. I can help you with your solar system, the estimator, the subsidy, your inverter and service.',
    chips: ['Estimate my system', 'Subsidy', 'Panel cleaning'],
  ),
];

// ---------------------------------------------------------------- the brain

String _norm(String s) => ' ${s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9\u0900-\u0dff ]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim()} ';

bool _hasAny(String padded, List<String> words) => words.any((w) => padded.contains(w.startsWith(' ') ? w : ' $w'));

class VeeraBrain {
  /// The suggestions shown on an empty chat.
  static List<String> starters(VeeraRole role, {bool manager = false}) => role == VeeraRole.customer
      ? const ['Estimate my system', 'Subsidy', 'Panel cleaning', 'My inverter']
      : manager
          ? const ['Leave balance', 'Add a lead', 'Documents', 'Approvals']
          : const ['Check in', 'Leave balance', 'Add a lead', 'Documents'];

  static String greeting(VeeraRole role, String name) {
    final who = name.trim().isEmpty ? '' : ', ${name.trim().split(' ').first}';
    return role == VeeraRole.customer
        ? 'Hi$who! I am Veera. Ask me about your solar system, the estimator, the subsidy, your inverter or cleaning.'
        : 'Hi$who! I am Veera. Ask me about attendance, leaves, tour bills, leads, documents, quotations or inverters.';
  }

  /// The built-in answer. [facts] are lines worked out from this phone's own data.
  static VeeraReply answer(String question, {required VeeraRole role, bool manager = false, VeeraFacts facts = const {}}) {
    final q = _norm(question);
    if (q.trim().isEmpty) return VeeraReply(greeting(role, ''), starters(role, manager: manager));

    final isStaff = role == VeeraRole.employee;
    final words = q.trim().split(' ');
    const hello = {'hi', 'hii', 'hiii', 'hello', 'hey', 'namaste', 'namaskar', 'namaskaram', 'vanakkam'};
    if (words.length <= 3 && (hello.contains(words.first) || _hasAny(q, ['good morning', 'good evening', 'good afternoon']))) {
      return VeeraReply(greeting(role, facts['name'] ?? ''), starters(role, manager: manager), true);
    }
    if (words.length <= 5 && _hasAny(q, ['thank', 'bye'])) {
      return const VeeraReply('You are welcome! Ask me anything else whenever you need.', [], true);
    }
    const aboutMe = {'help', 'veera', 'help me', 'menu'};
    if (aboutMe.contains(q.trim()) || _hasAny(q, ['who are you', 'what can you do', 'what do you do', 'your name'])) {
      return VeeraReply(
        isStaff
            ? 'I am Veera, the helper inside this app. I can explain attendance, leaves, tour bills, leads, documents, quotations and inverters, and tell you where you stand today. Tap one below or type your question.'
            : 'I am Veera, the helper inside this app. I can explain the estimator, the subsidy, your inverter and how to look after your panels. Tap one below or type your question.',
        starters(role, manager: manager),
        true,
      );
    }

    final topics = isStaff ? [..._employee, if (manager) ..._manager] : _customer;
    _Topic? best;
    var bestScore = 0;
    for (final t in topics) {
      var score = 0;
      for (final k in t.keys) {
        if (_hasAny(q, [k])) score += k.trim().contains(' ') ? 3 : 2;
      }
      if (score > bestScore) {
        best = t;
        bestScore = score;
      }
    }
    if (best == null) {
      return VeeraReply(
        isStaff
            ? 'I am not sure about that one. Try asking about attendance, leaves, tour bills, leads, documents, quotations or inverters. For anything else please ask your manager or the office.'
            : 'I am not sure about that one. I can help with the estimator, subsidy, your inverter and panel cleaning. For anything else please call the Gensolar office.',
        starters(role, manager: manager),
      );
    }
    final fact = best.fact == null ? null : facts[best.fact!];
    final wantsStatus = _hasAny(q, _statusWords);
    if (fact != null && fact.isNotEmpty && wantsStatus) return VeeraReply(fact, best.chips, true);
    return VeeraReply(best.answer, best.chips);
  }
}
