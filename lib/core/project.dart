/// The steps of a customer's solar project, in the order they happen. Staff move a lead through them (the lead's
/// "Project status"), and the customer sees the same steps on the Project tab.
class ProjectStep {
  final String title;
  final String hint;
  const ProjectStep(this.title, this.hint);
}

const List<ProjectStep> kProjectSteps = [
  ProjectStep('Order confirmed', 'Your order is confirmed and your project is created.'),
  ProjectStep('Site survey', 'Our engineer visits your roof to measure and check it.'),
  ProjectStep('Design and approval', 'The plant design is made and the application goes to the electricity company.'),
  ProjectStep('Material dispatch', 'Panels, inverter and structure are on the way to your site.'),
  ProjectStep('Installation', 'The structure, panels and wiring are being fitted.'),
  ProjectStep('Net meter and inspection', 'The net meter is fitted and the electricity company inspects the plant.'),
  ProjectStep('Plant commissioned', 'Your solar plant is switched on and making power.'),
  ProjectStep('Subsidy', 'The government subsidy is processed to your bank account.'),
];

/// One change of the project status, kept so the customer can see when each step was done.
class ProjectLogEntry {
  final int done; // number of steps finished at that moment
  final int ms;
  final String note;
  const ProjectLogEntry(this.done, this.ms, [this.note = '']);

  Map<String, dynamic> toJson() => {'done': done, 'ms': ms, 'note': note};
  factory ProjectLogEntry.fromJson(Map<String, dynamic> j) =>
      ProjectLogEntry((j['done'] as num?)?.toInt() ?? 0, (j['ms'] as num?)?.toInt() ?? 0, (j['note'] as String?) ?? '');
}

/// What a customer sees of their own project: the server sends this for the leads that carry the customer's mobile number.
class ProjectInfo {
  final String id, name, address, note, ownerName, ownerMobile, ownerDesignation;
  final double kwp;
  final int done; // steps finished, 0..kProjectSteps.length
  final int updatedMs;
  final List<ProjectLogEntry> log;

  const ProjectInfo({
    required this.id,
    this.name = '',
    this.address = '',
    this.note = '',
    this.ownerName = '',
    this.ownerMobile = '',
    this.ownerDesignation = '',
    this.kwp = 0,
    this.done = 0,
    this.updatedMs = 0,
    this.log = const [],
  });

  int get total => kProjectSteps.length;
  bool get complete => done >= total;
  double get fraction => done.clamp(0, total) / total;

  /// The step being worked on now, or null when every step is finished.
  ProjectStep? get current => done >= 0 && done < total ? kProjectSteps[done] : null;

  /// When step [i] (0-based) was finished, from the log: the first change that took the count past it. 0 when unknown.
  int finishedMs(int i) {
    if (i >= done) return 0;
    for (final e in log) {
      if (e.done > i) return e.ms;
    }
    return 0;
  }

  Map<String, dynamic> toJson() => {
        'id': id, 'name': name, 'address': address, 'note': note, 'ownerName': ownerName, 'ownerMobile': ownerMobile,
        'ownerDesignation': ownerDesignation, 'kwp': kwp, 'done': done, 'updatedMs': updatedMs,
        'log': log.map((e) => e.toJson()).toList(),
      };

  factory ProjectInfo.fromJson(Map<String, dynamic> j) {
    final raw = j['log'];
    final log = raw is List ? raw.whereType<Map>().map((e) => ProjectLogEntry.fromJson(e.cast<String, dynamic>())).toList() : <ProjectLogEntry>[];
    log.sort((a, b) => a.ms.compareTo(b.ms));
    return ProjectInfo(
      id: (j['id'] as String?) ?? '',
      name: (j['name'] as String?) ?? '',
      address: (j['address'] as String?) ?? '',
      note: (j['note'] as String?) ?? '',
      ownerName: (j['ownerName'] as String?) ?? '',
      ownerMobile: (j['ownerMobile'] as String?) ?? '',
      ownerDesignation: (j['ownerDesignation'] as String?) ?? '',
      kwp: (j['kwp'] as num?)?.toDouble() ?? 0,
      done: ((j['done'] as num?)?.toInt() ?? 0).clamp(0, kProjectSteps.length),
      updatedMs: (j['updatedMs'] as num?)?.toInt() ?? 0,
      log: log,
    );
  }
}

/// The text of a project update for WhatsApp (staff send it to the customer from the lead).
String projectUpdateText({required String customer, required int done, String note = '', String sender = ''}) {
  final total = kProjectSteps.length;
  final b = StringBuffer('Dear $customer, an update on your Gensolar solar project:\n');
  if (done >= total) {
    b.write('All $total steps are complete.');
  } else if (done <= 0) {
    b.write('Your project is being prepared. Next: ${kProjectSteps[0].title}.');
  } else {
    b.write('Done: ${kProjectSteps[done - 1].title}. Next: ${kProjectSteps[done].title} (step ${done + 1} of $total).');
  }
  if (note.trim().isNotEmpty) b.write('\n${note.trim()}');
  b.write('\nYou can also see your project status in the Gensolar app.');
  if (sender.trim().isNotEmpty) b.write('\n- ${sender.trim()}');
  return b.toString();
}
