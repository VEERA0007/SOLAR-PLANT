import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import '../models/auth_models.dart';
import '../services/quotation_export_service.dart';
import '../services/solar_math.dart';
import '../services/weather_service.dart';
import '../state/app_state.dart';

/// 1. ATTENDANCE WORKSPACE (Attendance w/ 50m Office Geofence + LIVE Front Camera Only | Leaves | Tour Bills)
class AttendanceWorkspaceDialog extends StatefulWidget {
  final AppState state;
  const AttendanceWorkspaceDialog({super.key, required this.state});

  @override
  State<AttendanceWorkspaceDialog> createState() => _AttendanceWorkspaceDialogState();
}

class _AttendanceWorkspaceDialogState extends State<AttendanceWorkspaceDialog>
    with SingleTickerProviderStateMixin {
  late TabController _tabCtrl;
  bool _checkingIn = false;
  String? _statusMsg;

  // Leave form
  String _leaveType = 'Casual Leave';
  final _fromCtrl = TextEditingController(text: DateFormat('yyyy-MM-dd').format(DateTime.now()));
  final _toCtrl = TextEditingController(text: DateFormat('yyyy-MM-dd').format(DateTime.now()));
  final _leaveReasonCtrl = TextEditingController();

  // Tour bill form
  final _siteCtrl = TextEditingController();
  final _kmCtrl = TextEditingController(text: '25');
  final _amtCtrl = TextEditingController(text: '450');
  final _tourNotesCtrl = TextEditingController();
  String _expenseCategory = 'Travel / Fuel';

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _fromCtrl.dispose();
    _toCtrl.dispose();
    _leaveReasonCtrl.dispose();
    _siteCtrl.dispose();
    _kmCtrl.dispose();
    _amtCtrl.dispose();
    _tourNotesCtrl.dispose();
    super.dispose();
  }

  Future<void> _performCheckIn() async {
    setState(() {
      _checkingIn = true;
      _statusMsg = 'Acquiring live GPS coordinates...';
    });

    final pos = await WeatherService.detectCurrentGpsPosition();
    final double lat = pos?.latitude ?? widget.state.weather.latitude;
    final double lng = pos?.longitude ?? widget.state.weather.longitude;
    final dist = haversineDistanceMeters(lat, lng, kOfficeLat, kOfficeLng);
    final inOffice = dist <= kOfficeGeofenceRadiusMeters;

    String? livePhotoPath;
    if (!inOffice) {
      setState(() {
        _statusMsg = 'Outside 50m office premises (${dist.round()}m away). Opening LIVE front camera for face verification...';
      });
      // STRICT REQUIREMENT: LIVE CAMERA ONLY — NO GALLERY/FILE UPLOAD FALLBACK
      final picker = ImagePicker();
      final photo = await picker.pickImage(
        source: ImageSource.camera,
        preferredCameraDevice: CameraDevice.front,
        imageQuality: 78,
      );
      if (photo == null) {
        if (mounted) {
          setState(() {
            _checkingIn = false;
            _statusMsg = 'Live camera face capture is mandatory for field check-in outside the 50m office radius.';
          });
        }
        return;
      }
      livePhotoPath = photo.path;
    }

    final place = await WeatherService.reverseGeocodeCity(lat, lng);
    final now = DateTime.now();
    await widget.state.addAttendanceCheckIn(AttendanceRecord(
      id: 'att_${now.millisecondsSinceEpoch}',
      dateKey: DateFormat('yyyy-MM-dd').format(now),
      checkInTime: DateFormat('hh:mm a').format(now),
      inOffice: inOffice,
      distanceMeters: dist,
      latitude: lat,
      longitude: lng,
      locationLabel: inOffice ? 'In Office Check-In (Hyderabad HQ)' : 'Field Site · $place',
      facePhotoPath: livePhotoPath,
    ));

    if (mounted) {
      setState(() {
        _checkingIn = false;
        _statusMsg = inOffice
            ? 'In Office Check-In confirmed (${dist.round()}m from HQ).'
            : 'Field Check-In confirmed with Live Face Photo & GPS (${dist.round()}m from HQ).';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final openShift = state.activeOpenAttendance;

    return Dialog(
      insetPadding: const EdgeInsets.all(12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 580, maxHeight: 700),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 8, 4),
              child: Row(
                children: [
                  const Icon(Icons.fingerprint_rounded, color: Color(0xFF059669)),
                  const SizedBox(width: 8),
                  const Expanded(child: Text('Attendance, Leaves & Tour Bills', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800))),
                  IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close_rounded)),
                ],
              ),
            ),
            TabBar(
              controller: _tabCtrl,
              tabs: const [
                Tab(text: 'Attendance'),
                Tab(text: 'Leaves'),
                Tab(text: 'Tour Bills'),
              ],
            ),
            Expanded(
              child: TabBarView(
                controller: _tabCtrl,
                children: [
                  // ATTENDANCE TAB
                  ListView(
                    padding: const EdgeInsets.all(14),
                    children: [
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: (openShift != null ? const Color(0xFF059669) : const Color(0xFF0F2942)).withOpacity(0.08),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: const Color(0xFF059669).withOpacity(0.35)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              openShift != null ? 'Active Shift: Checked In at ${openShift.checkInTime}' : 'Ready to Check In',
                              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                            ),
                            const SizedBox(height: 4),
                            const Text(
                              'Within 50m of Office HQ (17.4126, 78.4482): Instant In-Office Check-In.\nOutside 50m: Live Front Camera Face Verification + GPS Recorded.',
                              style: TextStyle(fontSize: 11.5, color: Colors.grey),
                            ),
                            const SizedBox(height: 12),
                            if (openShift == null)
                              FilledButton.icon(
                                onPressed: _checkingIn ? null : _performCheckIn,
                                icon: _checkingIn
                                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                                    : const Icon(Icons.login_rounded),
                                label: const Text('Check In Now (GPS / Live Camera)'),
                              )
                            else
                              FilledButton.icon(
                                style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
                                onPressed: () async {
                                  await state.checkOutActiveAttendance();
                                  setState(() => _statusMsg = 'Checked Out successfully. You can Check In again anytime.');
                                },
                                icon: const Icon(Icons.logout_rounded),
                                label: const Text('Check Out Now'),
                              ),
                            if (_statusMsg != null) ...[
                              const SizedBox(height: 8),
                              Text(_statusMsg!, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF059669))),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      const Text('Attendance History (Stored Locally)', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                      const SizedBox(height: 8),
                      if (state.attendanceRecords.isEmpty)
                        const Text('No check-ins recorded yet.', style: TextStyle(color: Colors.grey, fontSize: 12))
                      else
                        ...state.attendanceRecords.map((r) => Card(
                              margin: const EdgeInsets.only(bottom: 8),
                              child: ListTile(
                                leading: Icon(
                                  r.inOffice ? Icons.apartment_rounded : Icons.camera_front_rounded,
                                  color: r.inOffice ? const Color(0xFF059669) : Colors.blue.shade700,
                                ),
                                title: Text('${r.dateKey} · In: ${r.checkInTime}${r.checkOutTime != null ? ' · Out: ${r.checkOutTime}' : ' (Active)'}', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                                subtitle: Text(
                                  '${r.locationLabel}\nGPS: ${r.latitude?.toStringAsFixed(4) ?? '-'}, ${r.longitude?.toStringAsFixed(4) ?? '-'} (${r.distanceMeters.round()}m)${r.facePhotoPath != null ? ' · Live Face Verified' : ''}',
                                  style: const TextStyle(fontSize: 11),
                                ),
                              ),
                            )),
                    ],
                  ),

                  // LEAVES TAB
                  ListView(
                    padding: const EdgeInsets.all(14),
                    children: [
                      DropdownButtonFormField<String>(
                        value: _leaveType,
                        decoration: const InputDecoration(labelText: 'Leave Type', border: OutlineInputBorder(), isDense: true),
                        items: const ['Casual Leave', 'Sick Leave', 'Earned Leave', 'Comp-Off']
                            .map((t) => DropdownMenuItem(value: t, child: Text(t)))
                            .toList(),
                        onChanged: (v) => setState(() => _leaveType = v ?? 'Casual Leave'),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(child: TextField(controller: _fromCtrl, decoration: const InputDecoration(labelText: 'From Date', border: OutlineInputBorder(), isDense: true))),
                          const SizedBox(width: 8),
                          Expanded(child: TextField(controller: _toCtrl, decoration: const InputDecoration(labelText: 'To Date', border: OutlineInputBorder(), isDense: true))),
                        ],
                      ),
                      const SizedBox(height: 8),
                      TextField(controller: _leaveReasonCtrl, decoration: const InputDecoration(labelText: 'Reason', border: OutlineInputBorder(), isDense: true)),
                      const SizedBox(height: 10),
                      FilledButton(
                        onPressed: () async {
                          if (_leaveReasonCtrl.text.trim().isEmpty) return;
                          await state.addLeaveRequest(LeaveRequest(
                            id: 'lv_${DateTime.now().millisecondsSinceEpoch}',
                            leaveType: _leaveType,
                            fromDate: _fromCtrl.text,
                            toDate: _toCtrl.text,
                            reason: _leaveReasonCtrl.text.trim(),
                          ));
                          _leaveReasonCtrl.clear();
                          setState(() {});
                        },
                        child: const Text('Submit Leave Application'),
                      ),
                      const SizedBox(height: 14),
                      ...state.leaveRequests.map((lv) => Card(
                            child: ListTile(
                              title: Text('${lv.leaveType} (${lv.fromDate} → ${lv.toDate})', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                              subtitle: Text(lv.reason, style: const TextStyle(fontSize: 11.5)),
                              trailing: Chip(label: Text(lv.status, style: const TextStyle(fontSize: 10.5))),
                            ),
                          )),
                    ],
                  ),

                  // TOUR BILLS TAB
                  ListView(
                    padding: const EdgeInsets.all(14),
                    children: [
                      TextField(controller: _siteCtrl, decoration: const InputDecoration(labelText: 'Site / Client Visited', border: OutlineInputBorder(), isDense: true)),
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String>(
                        value: _expenseCategory,
                        decoration: const InputDecoration(labelText: 'Expense Category', border: OutlineInputBorder(), isDense: true),
                        items: const ['Travel / Fuel', 'Food / TA-DA', 'Site Lodging', 'Toll / Parking', 'Site Misc']
                            .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                            .toList(),
                        onChanged: (v) => setState(() => _expenseCategory = v ?? 'Travel / Fuel'),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(child: TextField(controller: _kmCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Distance (km)', border: OutlineInputBorder(), isDense: true))),
                          const SizedBox(width: 8),
                          Expanded(child: TextField(controller: _amtCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Amount (₹)', border: OutlineInputBorder(), isDense: true))),
                        ],
                      ),
                      const SizedBox(height: 8),
                      TextField(controller: _tourNotesCtrl, decoration: const InputDecoration(labelText: 'Bill Notes', border: OutlineInputBorder(), isDense: true)),
                      const SizedBox(height: 10),
                      FilledButton(
                        onPressed: () async {
                          if (_siteCtrl.text.trim().isEmpty) return;
                          await state.addTourBill(TourBillRecord(
                            id: 'tb_${DateTime.now().millisecondsSinceEpoch}',
                            date: DateFormat('yyyy-MM-dd').format(DateTime.now()),
                            siteName: _siteCtrl.text.trim(),
                            expenseCategory: _expenseCategory,
                            distanceKm: double.tryParse(_kmCtrl.text) ?? 0,
                            amountInr: double.tryParse(_amtCtrl.text) ?? 0,
                            notes: _tourNotesCtrl.text.trim(),
                          ));
                          _siteCtrl.clear();
                          _tourNotesCtrl.clear();
                          setState(() {});
                        },
                        child: const Text('Submit Tour Bill Claim'),
                      ),
                      const SizedBox(height: 14),
                      ...state.tourBills.map((tb) => Card(
                            child: ListTile(
                              title: Text('${tb.siteName} · ₹${tb.amountInr.round()}', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                              subtitle: Text('${tb.date} · ${tb.expenseCategory} · ${tb.distanceKm.round()} km', style: const TextStyle(fontSize: 11)),
                              trailing: Chip(label: Text(tb.status, style: const TextStyle(fontSize: 10.5))),
                            ),
                          )),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 2. LEADS CRM WORKSPACE
class LeadsWorkspaceDialog extends StatefulWidget {
  final AppState state;
  const LeadsWorkspaceDialog({super.key, required this.state});

  @override
  State<LeadsWorkspaceDialog> createState() => _LeadsWorkspaceDialogState();
}

class _LeadsWorkspaceDialogState extends State<LeadsWorkspaceDialog> {
  final _nameCtrl = TextEditingController();
  final _mobileCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _kwCtrl = TextEditingController(text: '3.0');
  final _notesCtrl = TextEditingController();

  @override
  void dispose() {
    _nameCtrl.dispose();
    _mobileCtrl.dispose();
    _addressCtrl.dispose();
    _kwCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    const stages = ['New', 'Site Survey', 'Quotation Sent', 'Negotiation', 'Won'];
    return Dialog(
      insetPadding: const EdgeInsets.all(12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 580, maxHeight: 700),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
              child: Row(
                children: [
                  const Icon(Icons.groups_rounded, color: Color(0xFF059669)),
                  const SizedBox(width: 8),
                  const Expanded(child: Text('Solar Leads Pipeline', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800))),
                  IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close_rounded)),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(14),
                children: [
                  TextField(controller: _nameCtrl, decoration: const InputDecoration(labelText: 'Customer Name', border: OutlineInputBorder(), isDense: true)),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(child: TextField(controller: _mobileCtrl, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Mobile Number', border: OutlineInputBorder(), isDense: true))),
                      const SizedBox(width: 8),
                      Expanded(child: TextField(controller: _kwCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Est. kW', border: OutlineInputBorder(), isDense: true))),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(controller: _addressCtrl, decoration: const InputDecoration(labelText: 'Site Place / Address', border: OutlineInputBorder(), isDense: true)),
                  const SizedBox(height: 8),
                  TextField(controller: _notesCtrl, decoration: const InputDecoration(labelText: 'Notes', border: OutlineInputBorder(), isDense: true)),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    onPressed: () async {
                      if (_nameCtrl.text.trim().isEmpty) return;
                      await state.addLead(SolarLead(
                        id: 'ld_${DateTime.now().millisecondsSinceEpoch}',
                        customerName: _nameCtrl.text.trim(),
                        mobileNumber: _mobileCtrl.text.trim(),
                        siteAddress: _addressCtrl.text.trim(),
                        estCapacityKwp: double.tryParse(_kwCtrl.text) ?? 3.0,
                        notes: _notesCtrl.text.trim(),
                        createdAt: DateFormat('dd MMM yyyy').format(DateTime.now()),
                      ));
                      _nameCtrl.clear();
                      _mobileCtrl.clear();
                      _addressCtrl.clear();
                      _notesCtrl.clear();
                      setState(() {});
                    },
                    icon: const Icon(Icons.person_add_alt_1_rounded),
                    label: const Text('Add Solar Lead'),
                  ),
                  const SizedBox(height: 14),
                  if (state.leads.isEmpty)
                    const Text('No leads added yet.', style: TextStyle(color: Colors.grey))
                  else
                    ...state.leads.map((l) => Card(
                          margin: const EdgeInsets.only(bottom: 8),
                          child: Padding(
                            padding: const EdgeInsets.all(10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(child: Text('${l.customerName} (${l.estCapacityKwp} kWp)', style: const TextStyle(fontWeight: FontWeight.w700))),
                                    DropdownButton<String>(
                                      value: stages.contains(l.stage) ? l.stage : 'New',
                                      isDense: true,
                                      items: stages.map((s) => DropdownMenuItem(value: s, child: Text(s, style: const TextStyle(fontSize: 12)))).toList(),
                                      onChanged: (v) async {
                                        if (v != null) {
                                          await state.updateLeadStage(l.id, v);
                                          setState(() {});
                                        }
                                      },
                                    ),
                                  ],
                                ),
                                Text('${l.mobileNumber} · ${l.siteAddress}', style: const TextStyle(fontSize: 11.5, color: Colors.grey)),
                              ],
                            ),
                          ),
                        )),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 3 & 4. UNIFIED QUICK ESTIMATOR & GIVE A QUOTATION WORKSPACE
/// Both output the EXACT same 10-page Gen Solar Official Letterhead PDF & Word (.docx)!
class QuotationWorkspaceDialog extends StatefulWidget {
  final AppState state;
  final bool isQuickEstimatorMode;

  const QuotationWorkspaceDialog({
    super.key,
    required this.state,
    this.isQuickEstimatorMode = false,
  });

  @override
  State<QuotationWorkspaceDialog> createState() => _QuotationWorkspaceDialogState();
}

class _QuotationWorkspaceDialogState extends State<QuotationWorkspaceDialog> {
  final _plantTitleCtrl = TextEditingController();
  final _customerNameCtrl = TextEditingController();
  final _mobileCtrl = TextEditingController();
  final _placeCtrl = TextEditingController(text: 'Hyderabad, Telangana');
  final _monthlyUnitsCtrl = TextEditingController(text: '360');
  final _capacityCtrl = TextEditingController(text: '3.0');
  final _rateCtrl = TextEditingController(text: '62000');

  String _category = 'Residential';
  String _standard = 'DCR';
  String _systemType = 'On-Grid';
  String _phase = '1-Phase';
  bool _exporting = false;

  @override
  void initState() {
    super.initState();
    _syncDefaultTitleAndRate();
  }

  void _syncDefaultTitleAndRate() {
    final kw = double.tryParse(_capacityCtrl.text) ?? 3.0;
    _rateCtrl.text = defaultRatePerKwInr(kw, _standard, _systemType).round().toString();
    if (_plantTitleCtrl.text.trim().isEmpty || _plantTitleCtrl.text.contains('Rooftop Solar Plant')) {
      _plantTitleCtrl.text = buildDefaultPlantTitle(kw, _standard, _systemType);
    }
  }

  UnifiedQuotationPayload _buildPayload() {
    final kw = double.tryParse(_capacityCtrl.text) ?? 3.0;
    final rate = double.tryParse(_rateCtrl.text) ?? defaultRatePerKwInr(kw, _standard, _systemType);
    final units = double.tryParse(_monthlyUnitsCtrl.text) ?? (kw * 120);
    final subsidy = computePmSuryaGharSubsidy(
      capacityKwp: kw,
      consumerCategory: _category,
      moduleStandard: _standard,
    );
    final panelCount = ((kw * 1000) / 550).ceil().clamp(2, 500);
    final qNum = 'GS-${DateFormat('yyMMdd-HHmm').format(DateTime.now())}';
    return UnifiedQuotationPayload(
      quoteNumber: qNum,
      dateLabel: DateFormat('dd MMM yyyy').format(DateTime.now()),
      plantTitle: _plantTitleCtrl.text.trim().isEmpty
          ? buildDefaultPlantTitle(kw, _standard, _systemType)
          : _plantTitleCtrl.text.trim(),
      customerName: _customerNameCtrl.text.trim().isEmpty ? 'Valued Customer' : _customerNameCtrl.text.trim(),
      customerMobile: _mobileCtrl.text.trim().isEmpty ? '+91 90000 00000' : _mobileCtrl.text.trim(),
      sitePlace: _placeCtrl.text.trim().isEmpty ? 'Hyderabad, Telangana' : _placeCtrl.text.trim(),
      consumerCategory: _category,
      moduleStandard: _standard,
      systemType: _systemType,
      phaseType: _phase,
      capacityKwp: kw,
      panelWattageWp: 550,
      panelCount: panelCount,
      ratePerKwInr: rate,
      gstPercent: 8.9,
      subsidyInr: subsidy,
      monthlyUsageKwh: units,
      tariffPerKwh: widget.state.estimatorInputs.tariffPerKwh,
      peakSunHours: widget.state.weather.peakSunHoursEstimated,
    );
  }

  Future<void> _exportAndSave({required bool asWord}) async {
    setState(() => _exporting = true);
    try {
      final payload = _buildPayload();
      await widget.state.saveQuotation(SolarQuotation(
        id: 'qt_${DateTime.now().millisecondsSinceEpoch}',
        quoteNumber: payload.quoteNumber,
        plantTitle: payload.plantTitle,
        customerName: payload.customerName,
        customerMobile: payload.customerMobile,
        siteAddress: payload.sitePlace,
        consumerCategory: payload.consumerCategory,
        moduleStandard: payload.moduleStandard,
        systemType: payload.systemType,
        phaseType: payload.phaseType,
        capacityKwp: payload.capacityKwp,
        ratePerKwInr: payload.ratePerKwInr,
        gstPercent: payload.gstPercent,
        subsidyInr: payload.subsidyInr,
        tariffPerKwh: payload.tariffPerKwh,
        createdAt: payload.dateLabel,
      ));

      if (asWord) {
        await QuotationExportService.exportUnifiedQuotationDocx(payload);
      } else {
        await QuotationExportService.exportUnifiedQuotationPdf(payload);
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  void dispose() {
    _plantTitleCtrl.dispose();
    _customerNameCtrl.dispose();
    _mobileCtrl.dispose();
    _placeCtrl.dispose();
    _monthlyUnitsCtrl.dispose();
    _capacityCtrl.dispose();
    _rateCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = _buildPayload();
    final inr = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);

    return Dialog(
      insetPadding: const EdgeInsets.all(12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 600, maxHeight: 720),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 8, 6),
              child: Row(
                children: [
                  Icon(widget.isQuickEstimatorMode ? Icons.calculate_rounded : Icons.request_quote_rounded, color: const Color(0xFF059669)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      widget.isQuickEstimatorMode ? 'Quick Estimator & 10-Page Quotation' : 'Give a Quotation (Official Gen Solar)',
                      style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
                    ),
                  ),
                  IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close_rounded)),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(14),
                children: [
                  TextField(controller: _plantTitleCtrl, decoration: const InputDecoration(labelText: 'Plant Title (Header)', border: OutlineInputBorder(), isDense: true)),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(child: TextField(controller: _customerNameCtrl, decoration: const InputDecoration(labelText: 'Customer Name', border: OutlineInputBorder(), isDense: true))),
                      const SizedBox(width: 8),
                      Expanded(child: TextField(controller: _mobileCtrl, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Mobile Number', border: OutlineInputBorder(), isDense: true))),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(controller: _placeCtrl, decoration: const InputDecoration(labelText: 'Site Place / Address', border: OutlineInputBorder(), isDense: true)),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _monthlyUnitsCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'Avg Monthly Units (kWh)', border: OutlineInputBorder(), isDense: true),
                          onChanged: (v) {
                            final u = double.tryParse(v);
                            if (u != null && u > 0) {
                              final recKw = ((u / 120.0) * 2).round() / 2.0;
                              _capacityCtrl.text = recKw.clamp(1.0, 500.0).toStringAsFixed(1);
                              _syncDefaultTitleAndRate();
                              setState(() {});
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _capacityCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: const InputDecoration(labelText: 'Capacity (kWp)', border: OutlineInputBorder(), isDense: true),
                          onChanged: (_) => setState(_syncDefaultTitleAndRate),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _rateCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'Rate / kW (₹)', border: OutlineInputBorder(), isDense: true),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      DropdownButton<String>(
                        value: _standard,
                        isDense: true,
                        items: const ['DCR', 'Non-DCR'].map((e) => DropdownMenuItem(value: e, child: Text(e))).toList(),
                        onChanged: (v) => setState(() {
                          _standard = v ?? 'DCR';
                          _syncDefaultTitleAndRate();
                        }),
                      ),
                      DropdownButton<String>(
                        value: _systemType,
                        isDense: true,
                        items: const ['On-Grid', 'Hybrid', 'Off-Grid'].map((e) => DropdownMenuItem(value: e, child: Text(e))).toList(),
                        onChanged: (v) => setState(() {
                          _systemType = v ?? 'On-Grid';
                          _syncDefaultTitleAndRate();
                        }),
                      ),
                      DropdownButton<String>(
                        value: _category,
                        isDense: true,
                        items: const ['Residential', 'Commercial', 'Industrial'].map((e) => DropdownMenuItem(value: e, child: Text(e))).toList(),
                        onChanged: (v) => setState(() => _category = v ?? 'Residential'),
                      ),
                      DropdownButton<String>(
                        value: _phase,
                        isDense: true,
                        items: const ['1-Phase', '3-Phase'].map((e) => DropdownMenuItem(value: e, child: Text(e))).toList(),
                        onChanged: (v) => setState(() => _phase = v ?? '1-Phase'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  // Live Commercial Breakdown Box
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0F2942).withOpacity(0.06),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFF059669).withOpacity(0.4)),
                    ),
                    child: Column(
                      children: [
                        _PriceRow('Basic EPC Cost (${p.capacityKwp} kWp × ${inr.format(p.ratePerKwInr)})', inr.format(p.basicCostInr)),
                        _PriceRow('Composite Solar GST (8.9%)', inr.format(p.gstAmountInr)),
                        _PriceRow('Gross Turnkey Cost', inr.format(p.grossTurnkeyInr), bold: true),
                        _PriceRow('PM Surya Ghar Subsidy (DBT)', p.subsidyInr > 0 ? '- ${inr.format(p.subsidyInr)}' : 'N/A', color: const Color(0xFF059669)),
                        const Divider(),
                        _PriceRow('Net Effective Customer Cost', inr.format(p.netPayableInr), bold: true, color: const Color(0xFF0F2942)),
                        _PriceRow('Est. Generation / Payback', '${p.annualGenKwh.round()} kWh/yr · ${p.paybackYears} yrs'),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: _exporting ? null : () => _exportAndSave(asWord: false),
                          icon: const Icon(Icons.picture_as_pdf_rounded),
                          label: const Text('10-Page PDF'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton.tonalIcon(
                          onPressed: _exporting ? null : () => _exportAndSave(asWord: true),
                          icon: const Icon(Icons.description_rounded),
                          label: const Text('Word (.docx)'),
                        ),
                      ),
                    ],
                  ),
                  if (widget.state.quotations.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    const Text('Recent Quotations', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                    const SizedBox(height: 6),
                    ...widget.state.quotations.take(5).map((q) => Card(
                          child: ListTile(
                            dense: true,
                            title: Text('${q.quoteNumber} · ${q.customerName}', style: const TextStyle(fontWeight: FontWeight.w700)),
                            subtitle: Text('${q.plantTitle} · Net ${inr.format(q.netPayableInr)}'),
                            trailing: Text(q.createdAt, style: const TextStyle(fontSize: 11)),
                          ),
                        )),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PriceRow extends StatelessWidget {
  final String label;
  final String value;
  final bool bold;
  final Color? color;
  const _PriceRow(this.label, this.value, {this.bold = false, this.color});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(child: Text(label, style: TextStyle(fontSize: 12, fontWeight: bold ? FontWeight.w700 : FontWeight.w500))),
          Text(value, style: TextStyle(fontSize: 12.5, fontWeight: bold ? FontWeight.w800 : FontWeight.w600, color: color)),
        ],
      ),
    );
  }
}
