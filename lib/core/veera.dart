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

  /// A quotation the AI prepared in this answer (checked by the server). The app works out every price itself.
  final Map<String, dynamic>? quote;
  const VeeraMsg({required this.fromUser, required this.text, required this.ms, this.source = '', this.quote});

  Map<String, dynamic> toJson() => {'u': fromUser, 't': text, 'ms': ms, if (source.isNotEmpty) 's': source, if (quote != null) 'q': quote};
  factory VeeraMsg.fromJson(Map<String, dynamic> j) => VeeraMsg(
        fromUser: j['u'] == true,
        text: '${j['t'] ?? ''}',
        ms: (j['ms'] as num?)?.toInt() ?? 0,
        source: '${j['s'] ?? ''}',
        quote: j['q'] is Map ? (j['q'] as Map).cast<String, dynamic>() : null,
      );
}

/// Veera's text as plain words for reading aloud: no **bold** marks, bullets or heading marks.
String veeraPlainText(String t) {
  final lines = <String>[];
  for (var line in t.replaceAll('\r', '').split('\n')) {
    line = line.replaceFirst(RegExp(r'^\s*#{1,6}\s+'), '').replaceFirst(RegExp(r'^\s*[-*\u2022]\s+'), '');
    lines.add(line.replaceAll('**', '').replaceAll('`', '').trim());
  }
  // one spoken stop between lines, but not a second one after a line that already ends with a mark
  final b = StringBuffer();
  for (final l in lines.where((l) => l.isNotEmpty)) {
    if (b.isNotEmpty) b.write(RegExp(r'[.!?:;,\u0964]$').hasMatch(b.toString()) ? ' ' : '. ');
    b.write(l);
  }
  return b.toString();
}

class VeeraReply {
  final String text;
  final List<String> chips;

  /// True when the phone's answer is complete: worked out from the person's own data, or a greeting. No AI is needed or wanted.
  final bool settled;

  /// True when no topic matched: the text is only a gentle "I am not sure".
  final bool unknown;
  const VeeraReply(this.text, [this.chips = const [], this.settled = false, this.unknown = false]);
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

// ---------------------------------------------------------------- solar know-how (staff and customers)
// These answer without a network. With the smart answers on, the laptop AI gives the longer, fuller version.

const _solarCommon = <_Topic>[
  _Topic(
    'sys_types',
    ['on grid', 'off grid system', 'types of solar', 'type of solar', 'difference between', 'which system', 'which type', 'grid tie', 'net zero'],
    'There are three kinds of rooftop system.\n'
    '- On-grid: panels, a grid-tie inverter and the DISCOM net meter. No battery, so it stops in a power cut. It is the cheapest, pays back fastest and is the only kind that gets the PM Surya Ghar subsidy.\n'
    '- Off-grid: panels, a charge controller or off-grid inverter and a battery bank. Works with no grid, but the batteries add a lot to the cost.\n'
    '- Hybrid: grid plus a battery. It runs the home in a power cut and still exports, and it costs the most.\n'
    'For most homes with a grid connection, on-grid is the best choice. Choose hybrid only if power cuts are a real problem.',
    chips: ['Panels and roof space', 'Net metering', 'Battery size'],
  ),
  _Topic(
    'sizing',
    ['how many panels', 'number of panels', 'how many solar panels', 'how much roof', 'roof space', 'space needed', 'space required', 'square feet', 'sq ft', 'sqft', 'square meter', 'rule of thumb', 'how big a system', 'kw do i need', 'kw i need', 'kw for my'],
    'Rules of thumb:\n'
    '- 1 kW of panels makes about 4 to 5 units a day, so about 120 to 150 units a month. A quick size is units per month divided by 120. Example: 600 units a month / 120 = 5 kW.\n'
    '- Each kW needs about 8 to 10 square metres (80 to 100 sq ft) of shadow-free roof.\n'
    '- Number of panels = kW x 1000 / panel Wp, rounded up. Example: 5 kW with 540 Wp panels = 9.3, so 10 panels (5.4 kWp).\n'
    'The roof, the electricity connection\'s sanctioned load and the budget can all limit the size. The Estimator tab gives the exact figure for the place.',
    chips: ['System types', 'Estimate a system'],
  ),
  _Topic(
    'install_steps',
    ['installation process', 'install process', 'installation steps', 'steps of installation', 'how is solar installed', 'how long does installation', 'installation time', 'how long will it take', 'installation procedure', 'site survey', 'work flow', 'workflow', 'after order'],
    'Steps of a rooftop installation:\n'
    '1. Site survey: roof type and free area, shadows, tilt and direction, load, phase, meter position.\n'
    '2. Design and quotation: size, panels, inverter, layout and bill of materials.\n'
    '3. Approval: for a home apply on the PM Surya Ghar portal with the electricity connection number so the DISCOM can check feasibility.\n'
    '4. Installation: structure, panels, inverter, cables, earthing and protection.\n'
    '5. Inspection and net meter: the DISCOM inspects and fits the net meter, then a commissioning report is issued.\n'
    '6. Subsidy (homes): after commissioning the customer uploads the report and bank details, and the subsidy comes into the bank account.\n'
    'The physical installation of a home system is usually a few days. The approvals and the net meter take most of the time.',
    chips: ['Net metering', 'Documents'],
  ),
  _Topic(
    'net_metering',
    ['net metering', 'net meter', 'netmeter', 'export power', 'sell power', 'sell electricity', 'excess power', 'feasibility', 'discom approval', 'pm surya ghar portal', 'pmsuryaghar', 'apply for subsidy', 'apply subsidy', 'how to get subsidy', 'subsidy process'],
    'Net metering lets the home send extra solar power to the grid. The DISCOM fits a meter that counts the units imported and the units exported, and the bill is for the net units. Excess units are carried to the next bill as per the DISCOM rules.\n'
    'How to get it for a home:\n'
    '1. Register on the national PM Surya Ghar portal (pmsuryaghar.gov.in) with the electricity connection number and apply for rooftop solar.\n'
    '2. The DISCOM checks feasibility and approves.\n'
    '3. A registered vendor installs the system.\n'
    '4. The installer submits the installation details, and the DISCOM inspects and fits the net meter.\n'
    '5. After the commissioning report, the customer submits bank details and the subsidy is paid into the bank account, usually in about a month.\n'
    'Rules change, so confirm the latest steps on the portal or with the DISCOM.',
    chips: ['Subsidy', 'Installation steps'],
  ),
  _Topic(
    'battery_size',
    ['battery size', 'size a battery', 'size the battery', 'battery capacity', 'battery sizing', 'how many batteries', 'backup hours', 'backup time', 'lithium', 'lead acid', 'tubular', 'inverter battery'],
    'Battery size (kWh) = load that must run on backup (kW) x hours of backup / (usable depth of discharge x efficiency).\n'
    'Example: a 500 W load for 4 hours = 2 kWh. With lithium (LiFePO4) used to about 90 percent depth and 90 percent efficiency, 2 / (0.9 x 0.9) = about 2.5 kWh.\n'
    'Lithium lasts longer and can be used deeper. Lead-acid is used to only about 50 percent, so it needs about twice the rated size. In the Estimator, choose Hybrid or Off-grid and set the backup hours for the battery size it needs.',
    chips: ['System types', 'Estimate a system'],
  ),
  _Topic(
    'protection',
    ['earthing', 'earth pit', 'lightning', 'arrestor', 'spd', 'surge', 'dcdb', 'acdb', 'mcb', 'mccb', 'protection', 'safety', 'safe to', 'shock', 'isolator'],
    'A safe rooftop system has:\n'
    '- DCDB (DC box): string fuses or breaker and a DC surge protector.\n'
    '- ACDB (AC box): AC breaker (MCB or MCCB), AC surge protector and, where needed, an earth-leakage device.\n'
    '- Earthing: panel frames, structure, inverter and both boxes joined to earth pits, with a low earth resistance (typically below 5 ohms, or as the local rule asks).\n'
    '- A lightning arrestor where the building needs one.\n'
    '- UV-resistant double-insulated copper DC cable and good MC4 connectors.\n'
    'Panels make DC voltage whenever there is light, so never touch live connections. Switch off and isolate both AC and DC before any work, and only a trained person should open the boxes.',
    chips: ['Panel cleaning', 'Low output'],
  ),
  _Topic(
    'troubleshoot',
    ['inverter fault', 'inverter error', 'error code', 'fault code', 'no generation', 'zero generation', 'not generating', 'not producing', 'inverter off', 'inverter not', 'tripped', 'ground fault', 'isolation fault', 'grid fault', 'grid fail', 'overvoltage', 'over voltage'],
    'If generation is low or zero, check in this order:\n'
    '1. Is it day time, and are the panels clean and free of new shade?\n'
    '2. Does the inverter show a fault or error code? Note the code and look it up in its manual.\n'
    '3. Is the AC breaker or MCB tripped, and is the grid present? A grid-tie inverter stops when the grid is off or its voltage or frequency is out of range.\n'
    '4. Is the DC isolator on? A loose MC4 connector or a damaged cable can kill a whole string.\n'
    '5. An isolation or earth fault is usually water in a connector or a damaged cable.\n'
    'Do not open the inverter or touch DC cables. If the fault stays, call a technician.',
    chips: ['Panel cleaning', 'Protection and safety'],
  ),
  _Topic(
    'warranty_life',
    ['warranty', 'how long do panels', 'life of panel', 'lifespan', 'life of solar', 'degradation', 'how many years', 'panel life', 'inverter life', 'replace inverter'],
    'Typical figures (check the real datasheet and the quotation):\n'
    '- Panels: product warranty about 10 to 12 years and a performance warranty of about 25 to 30 years. Output falls about 0.5 percent a year, so about 80 to 87 percent is left at the end.\n'
    '- Inverter: usually 5 to 10 years, and it may need replacing once during the life of the plant.\n'
    '- Structure and cables: 20 years or more if the structure is galvanised and the cable is UV resistant.\n'
    'The exact warranty of a job is in its quotation. For a claim, call the Gensolar office.',
    chips: ['Panel cleaning'],
  ),
  _Topic(
    'payback_math',
    ['return on investment', 'roi', 'how much will i save', 'how much saving', 'save per month', 'monthly saving', 'savings per month', 'break even', 'worth it', 'is solar worth', 'pay back', 'how to calculate payback', 'how is payback', 'payback period', 'calculate payback', 'payback formula'],
    'Payback = net cost (after subsidy) / yearly saving.\n'
    'Yearly saving = units the system makes in a year x the tariff the customer would otherwise pay. Example: 5 kW x 1,460 units per kW a year = 7,300 units; at Rs 7 a unit that is about Rs 51,000 a year. If the net cost is Rs 2,00,000, payback is about 4 years.\n'
    'Homes often pay back in about 3 to 5 years, but it depends on the bill, the tariff and the price. The Estimator tab works it out for the real numbers. Panels keep working for 25 years or more.',
    chips: ['Estimate a system', 'Subsidy'],
  ),
  _Topic(
    'quote_contents',
    ['what is in a quotation', 'compare quotation', 'compare quote', 'bill of materials', 'bom ', 'what is included', 'what should a quotation', 'check a quotation'],
    'A good solar quotation lists: system size (kW) and number of panels; panel make, Wp and DCR or non-DCR; inverter make, size and warranty; mounting structure; cables, earthing and protection (DCDB, ACDB, surge protectors); net-meter and approval work; installation and commissioning; what is not included; the warranty; the payment steps; and the subsidy, if any.\n'
    'When comparing two quotations look at the price per kW, the panel and inverter brands, and what is left out. The cheapest is not always the same product.',
    chips: ['Subsidy', 'System types'],
  ),
];

const _employeeSolar = <_Topic>[
  _Topic(
    'dcr_staff',
    ['what is dcr', 'dcr module', 'dcr panel', 'non dcr', 'domestic content'],
    'DCR means the panels are made in India with Indian solar cells. They are needed for the PM Surya Ghar subsidy. Non-DCR panels are open category, usually cost less and get no subsidy. Choose DCR and Non-DCR in the Estimator or on the quotation.',
    chips: ['Subsidy', 'Make a quotation'],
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

    final topics = isStaff ? [..._solarCommon, ..._employeeSolar, ..._employee, if (manager) ..._manager] : [..._solarCommon, ..._customer];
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
            ? 'I am not sure about that one. Try asking about solar installation, sizing, net metering, subsidy, attendance, leaves, leads, documents or quotations. For anything else please ask your manager or the office.'
            : 'I am not sure about that one. I can help with solar questions, the estimator, subsidy, your inverter and panel cleaning. For anything else please call the Gensolar office.',
        starters(role, manager: manager),
        false,
        true,
      );
    }
    final fact = best.fact == null ? null : facts[best.fact!];
    final wantsStatus = _hasAny(q, _statusWords);
    if (fact != null && fact.isNotEmpty && wantsStatus) return VeeraReply(fact, best.chips, true);
    return VeeraReply(best.answer, best.chips);
  }
}
