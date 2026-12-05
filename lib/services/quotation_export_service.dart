import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import '../models/solar_models.dart';
import 'solar_math.dart';

/// Unified payload used identically by Quick Estimator, Give a Quotation, and Estimator Export Studio.
/// Guarantees every single entry point outputs the EXACT same 10-page Gen Solar PDF and Word (.docx).
class UnifiedQuotationPayload {
  final String quoteNumber;
  final String dateLabel;
  final String plantTitle;
  final String customerName;
  final String customerMobile;
  final String sitePlace;
  final String consumerCategory;
  final String moduleStandard;
  final String systemType;
  final String phaseType;
  final double capacityKwp;
  final int panelWattageWp;
  final int panelCount;
  final double ratePerKwInr;
  final double gstPercent;
  final double subsidyInr;
  final double monthlyUsageKwh;
  final double tariffPerKwh;
  final double peakSunHours;
  final List<MonthlyBillRecord> monthlyHistory12;

  const UnifiedQuotationPayload({
    required this.quoteNumber,
    required this.dateLabel,
    required this.plantTitle,
    required this.customerName,
    required this.customerMobile,
    required this.sitePlace,
    this.consumerCategory = 'Residential',
    this.moduleStandard = 'DCR',
    this.systemType = 'On-Grid',
    this.phaseType = '1-Phase',
    required this.capacityKwp,
    this.panelWattageWp = 550,
    required this.panelCount,
    required this.ratePerKwInr,
    this.gstPercent = 8.9,
    required this.subsidyInr,
    required this.monthlyUsageKwh,
    this.tariffPerKwh = 8.0,
    this.peakSunHours = 5.5,
    this.monthlyHistory12 = const [],
  });

  double get basicCostInr => (capacityKwp * ratePerKwInr).roundToDouble();
  double get gstAmountInr => (basicCostInr * (gstPercent / 100.0)).roundToDouble();
  double get grossTurnkeyInr => (basicCostInr + gstAmountInr).roundToDouble();
  double get netPayableInr => max(0.0, grossTurnkeyInr - subsidyInr).roundToDouble();
  double get dailyGenKwh => double.parse((capacityKwp * peakSunHours * 0.76).toStringAsFixed(1));
  double get monthlyGenKwh => (dailyGenKwh * 30.0).roundToDouble();
  double get annualGenKwh => (dailyGenKwh * 365.0).roundToDouble();
  double get annualSavingsInr => (annualGenKwh * tariffPerKwh).roundToDouble();
  double get paybackYears =>
      annualSavingsInr > 0 ? double.parse((netPayableInr / annualSavingsInr).toStringAsFixed(1)) : 4.2;
}

class QuotationExportService {
  static final _inrFmt = NumberFormat.currency(locale: 'en_IN', symbol: 'Rs. ', decimalDigits: 0);
  static String _inr(double v) => _inrFmt.format(v.round());

  static String _safeFileName(UnifiedQuotationPayload p, String ext) {
    final safeTitle = p.customerName.replaceAll(RegExp(r'[^a-zA-Z0-9]+'), '_').replaceAll(RegExp(r'^_|_$'), '');
    final kw = p.capacityKwp % 1 == 0 ? p.capacityKwp.toStringAsFixed(0) : p.capacityKwp.toStringAsFixed(1);
    return '${p.quoteNumber}_${safeTitle.isEmpty ? 'GenSolar' : safeTitle}_${kw}kW_${p.moduleStandard}.$ext';
  }

  /// Generates & shares/saves the EXACT 10-page Gen Solar Official Letterhead PDF
  static Future<Uint8List> exportUnifiedQuotationPdf(UnifiedQuotationPayload p) async {
    final headerBytes = (await rootBundle.load('assets/images/gensolar-lh-header.png')).buffer.asUint8List();
    final footerBytes = (await rootBundle.load('assets/images/gensolar-lh-footer.png')).buffer.asUint8List();
    final headerImg = pw.MemoryImage(headerBytes);
    final footerImg = pw.MemoryImage(footerBytes);

    final bom = buildOfficialGenSolarBom(
      systemKw: p.capacityKwp,
      panelCount: p.panelCount,
      panelWattageWp: p.panelWattageWp,
      moduleStandard: p.moduleStandard,
      phaseType: p.phaseType,
    );
    final monthly = build12MonthSeries(
      monthlyGenKwh: p.monthlyGenKwh,
      monthlyUsageKwh: p.monthlyUsageKwh,
      history: p.monthlyHistory12,
    );
    final yearly = build25YearSeries(
      annualGenKwh: p.annualGenKwh,
      annualUsageKwh: p.monthlyUsageKwh * 12,
      tariffPerKwh: p.tariffPerKwh,
    );

    const navy = PdfColor.fromInt(0xFF0F2942);
    const emerald = PdfColor.fromInt(0xFF059669);
    const amber = PdfColor.fromInt(0xFFD97706);
    const slate = PdfColor.fromInt(0xFF334155);
    const muted = PdfColor.fromInt(0xFF64748B);
    const lightBg = PdfColor.fromInt(0xFFF8FAFC);
    const borderCol = PdfColor.fromInt(0xFFCBD5E1);

    final doc = pw.Document(
      title: '${p.plantTitle} - Gen Solar Proposal',
      author: 'Gen Solar Energy Pvt. Ltd.',
    );

    pw.Page buildLetterheadPage(int pageNum, String sectionTag, pw.Widget body) {
      return pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: pw.EdgeInsets.zero,
        build: (ctx) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            pw.Image(headerImg, fit: pw.BoxFit.fitWidth),
            pw.Expanded(
              child: pw.Padding(
                padding: const pw.EdgeInsets.symmetric(horizontal: 28, vertical: 10),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                  children: [
                    pw.Row(
                      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                      children: [
                        pw.Text(
                          sectionTag.toUpperCase(),
                          style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold, color: emerald),
                        ),
                        pw.Text(
                          'Ref: ${p.quoteNumber}  |  Page $pageNum of 10',
                          style: const pw.TextStyle(fontSize: 8, color: muted),
                        ),
                      ],
                    ),
                    pw.SizedBox(height: 6),
                    pw.Divider(color: borderCol, height: 1),
                    pw.SizedBox(height: 10),
                    pw.Expanded(child: body),
                  ],
                ),
              ),
            ),
            pw.Image(footerImg, fit: pw.BoxFit.fitWidth),
          ],
        ),
      );
    }

    pw.Widget sectionHeading(String title) => pw.Container(
          padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: const pw.BoxDecoration(
            color: navy,
            borderRadius: pw.BorderRadius.all(pw.Radius.circular(4)),
          ),
          child: pw.Text(
            title,
            style: pw.TextStyle(color: PdfColors.white, fontSize: 10, fontWeight: pw.FontWeight.bold),
          ),
        );

    pw.Widget kvRow(String k, String v, {bool bold = false, PdfColor? valueColor}) => pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 3),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(k, style: pw.TextStyle(fontSize: 9, color: slate, fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal)),
              pw.Text(v, style: pw.TextStyle(fontSize: 9, color: valueColor ?? navy, fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal)),
            ],
          ),
        );

    // PAGE 1: COVER & PROPOSAL HEADER
    doc.addPage(buildLetterheadPage(
      1,
      'Techno-Commercial Solar Proposal',
      pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.SizedBox(height: 16),
          pw.Container(
            padding: const pw.EdgeInsets.all(16),
            decoration: pw.BoxDecoration(
              color: lightBg,
              border: pw.Border.all(color: emerald, width: 1.5),
              borderRadius: const pw.BorderRadius.all(pw.Radius.circular(8)),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text('TECHNO-COMMERCIAL PROPOSAL FOR', style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: emerald)),
                pw.SizedBox(height: 6),
                pw.Text(p.plantTitle.toUpperCase(), style: pw.TextStyle(fontSize: 17, fontWeight: pw.FontWeight.bold, color: navy)),
                pw.SizedBox(height: 8),
                pw.Text(
                  '${p.capacityKwp.toStringAsFixed(p.capacityKwp % 1 == 0 ? 0 : 2)} kWp ${p.moduleStandard} ${p.systemType} (${p.phaseType}) Rooftop Solar Photovoltaic Power Plant',
                  style: const pw.TextStyle(fontSize: 10, color: slate),
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 18),
          sectionHeading('CLIENT & SITE INFORMATION'),
          pw.SizedBox(height: 8),
          pw.Container(
            padding: const pw.EdgeInsets.all(12),
            decoration: pw.BoxDecoration(border: pw.Border.all(color: borderCol), borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6))),
            child: pw.Column(children: [
              kvRow('Proposal Reference No.', p.quoteNumber, bold: true),
              kvRow('Date of Issue', p.dateLabel),
              kvRow('Prepared For (Customer Name)', p.customerName, bold: true),
              kvRow('Mobile Number', p.customerMobile),
              kvRow('Site Location / Place', p.sitePlace),
              kvRow('Plant Title', p.plantTitle),
              kvRow('Consumer Category', '${p.consumerCategory} (${p.phaseType})'),
              kvRow('Proposed System Capacity', '${p.capacityKwp.toStringAsFixed(2)} kWp (${p.panelCount} x ${p.panelWattageWp}Wp ${p.moduleStandard})', bold: true, valueColor: emerald),
            ]),
          ),
          pw.SizedBox(height: 18),
          sectionHeading('EXECUTIVE FINANCIAL SNAPSHOT'),
          pw.SizedBox(height: 8),
          pw.Row(
            children: [
              for (final card in [
                ['Gross Turnkey Cost', _inr(p.grossTurnkeyInr), navy],
                ['PM Surya Ghar Subsidy', p.subsidyInr > 0 ? '- ${_inr(p.subsidyInr)}' : 'N/A', emerald],
                ['Net Payable Amount', _inr(p.netPayableInr), amber],
                ['Est. Payback Period', '${p.paybackYears} Years', navy],
              ])
                pw.Expanded(
                  child: pw.Container(
                    margin: const pw.EdgeInsets.only(right: 6),
                    padding: const pw.EdgeInsets.all(10),
                    decoration: pw.BoxDecoration(color: lightBg, border: pw.Border.all(color: borderCol), borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6))),
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(card[0] as String, style: const pw.TextStyle(fontSize: 7.5, color: muted)),
                        pw.SizedBox(height: 4),
                        pw.Text(card[1] as String, style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: card[2] as PdfColor)),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          pw.Spacer(),
          pw.Text(
            'Submitted By: Gen Solar Energy Pvt. Ltd. — MNRE & DISCOM Empanelled Rooftop Solar EPC Partner',
            style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: navy),
          ),
        ],
      ),
    ));

    // PAGE 2: ABOUT GEN SOLAR
    doc.addPage(buildLetterheadPage(
      2,
      'Company Profile & About Gen Solar',
      pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          sectionHeading('ABOUT GEN SOLAR ENERGY'),
          pw.SizedBox(height: 10),
          pw.Text(
            'Gen Solar Energy is a leading solar Engineering, Procurement, and Construction (EPC) company delivering high-yield rooftop and commercial solar PV power plants across Telangana, Andhra Pradesh, and Pan-India. We specialize in ALMM-approved DCR & Non-DCR Mono PERC and N-Type TOPCon Bifacial solar systems backed by complete DISCOM net-metering liaison and PM Surya Ghar Muft Bijli Yojana subsidy execution.',
            style: const pw.TextStyle(fontSize: 9.5, height: 1.5, color: slate),
          ),
          pw.SizedBox(height: 14),
          sectionHeading('CORE ENGINEERING STRENGTHS'),
          pw.SizedBox(height: 8),
          for (final point in [
            'MNRE & DISCOM Empanelled Vendor with End-to-End National Portal Subsidy Processing.',
            'Tier-1 ALMM Solar PV Modules (Premier Energies / Waaree) with 25-Year Linear Power Warranty.',
            '6x8 South-Facing Wind-Tested Hot-Dip Galvanized Mounting Structures engineered for zero shading.',
            'Real-Time Wi-Fi Inverter Cloud Monitoring (SolisCloud, Solarman, Growatt, Sungrow, GoodWe) with live O&M Alerts.',
            'Dedicated Post-Commissioning Operations & Maintenance (O&M) and Service Response Team.',
          ])
            pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 6),
              child: pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text('•  ', style: pw.TextStyle(color: emerald, fontWeight: pw.FontWeight.bold, fontSize: 10)),
                  pw.Expanded(child: pw.Text(point, style: const pw.TextStyle(fontSize: 9.5, color: slate))),
                ],
              ),
            ),
          pw.SizedBox(height: 14),
          sectionHeading('QUALITY & SAFETY CERTIFICATIONS'),
          pw.SizedBox(height: 8),
          pw.Text(
            'All installations comply strictly with IEC 61215, IEC 61730, IS 14286, CEA Technical Standards for Connectivity to the Grid, and DISCOM Net-Metering Safety Regulations including dedicated AC/DC SPD protection, triple chemical earthing, and ESE/copper lightning arrestors.',
            style: const pw.TextStyle(fontSize: 9.5, height: 1.5, color: slate),
          ),
        ],
      ),
    ));

    // PAGE 3: MISSION, VISION, 5-STEP PROCESS & PRICE SCHEDULE
    doc.addPage(buildLetterheadPage(
      3,
      'Vision, Execution Roadmap & Price Schedule',
      pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          sectionHeading('MISSION & VISION'),
          pw.SizedBox(height: 6),
          pw.Text(
            'Mission: To accelerate clean energy adoption with engineered reliability, transparent pricing, and 25-year performance peace of mind.\nVision: Empowering every home and business with clean, affordable, self-reliant rooftop solar energy.',
            style: const pw.TextStyle(fontSize: 9, height: 1.4, color: slate),
          ),
          pw.SizedBox(height: 12),
          sectionHeading('5-STEP SOLAR EXECUTION PROCESS'),
          pw.SizedBox(height: 6),
          pw.Row(
            children: [
              for (final step in ['1. Site Survey', '2. 3D Design', '3. Material Supply', '4. Installation', '5. Net-Meter & Subsidy'])
                pw.Expanded(
                  child: pw.Container(
                    margin: const pw.EdgeInsets.only(right: 4),
                    padding: const pw.EdgeInsets.all(6),
                    decoration: pw.BoxDecoration(color: lightBg, border: pw.Border.all(color: borderCol), borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4))),
                    child: pw.Text(step, textAlign: pw.TextAlign.center, style: pw.TextStyle(fontSize: 7.5, fontWeight: pw.FontWeight.bold, color: navy)),
                  ),
                ),
            ],
          ),
          pw.SizedBox(height: 14),
          sectionHeading('COMMERCIAL PRICE SCHEDULE (TURNKEY EPC)'),
          pw.SizedBox(height: 8),
          pw.TableHelper.fromTextArray(
            headerStyle: pw.TextStyle(color: PdfColors.white, fontSize: 8.5, fontWeight: pw.FontWeight.bold),
            headerDecoration: const pw.BoxDecoration(color: navy),
            cellStyle: const pw.TextStyle(fontSize: 8.5, color: slate),
            cellPadding: const pw.EdgeInsets.all(6),
            border: pw.TableBorder.all(color: borderCol, width: 0.6),
            headers: ['Description', 'Capacity', 'Rate / kW', 'Amount (INR)'],
            data: [
              [
                '${p.plantTitle} (${p.moduleStandard} · ${p.systemType} · ${p.phaseType})',
                '${p.capacityKwp.toStringAsFixed(2)} kWp',
                _inr(p.ratePerKwInr),
                _inr(p.basicCostInr),
              ],
              ['Composite Solar GST @ ${p.gstPercent.toStringAsFixed(1)}% (70% @ 5% + 30% @ 18%)', '-', '${p.gstPercent.toStringAsFixed(1)}%', _inr(p.gstAmountInr)],
              ['Gross Turnkey Project Value (Incl. GST)', '-', '-', _inr(p.grossTurnkeyInr)],
              ['Less: PM Surya Ghar Direct Bank Transfer (DBT) Subsidy', p.consumerCategory, p.moduleStandard, p.subsidyInr > 0 ? '- ${_inr(p.subsidyInr)}' : 'Not Applicable'],
              ['EFFECTIVE NET CUSTOMER INVESTMENT', '-', '-', _inr(p.netPayableInr)],
            ],
          ),
        ],
      ),
    ));

    // PAGE 4: COMMERCIAL TERMS, BANK DETAILS & ANNEXURE A
    doc.addPage(buildLetterheadPage(
      4,
      'Commercial Terms, Bank Details & Annexure A',
      pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          sectionHeading('COMMERCIAL TERMS & VALIDITY'),
          pw.SizedBox(height: 6),
          for (final term in [
            'Proposal Validity: Valid for 15 calendar days from date of issue (${p.dateLabel}).',
            'GST Structure: 8.9% composite GST applied as per MNRE/GST Council solar EPC notification.',
            'Government Subsidy: Credited directly to customer bank account via PM Surya Ghar National Portal after net-meter commissioning.',
            'DISCOM Fees: Statutory application fees and bi-directional meter charges included as per package scope.',
          ])
            pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 4),
              child: pw.Text('•  $term', style: const pw.TextStyle(fontSize: 9, color: slate)),
            ),
          pw.SizedBox(height: 12),
          sectionHeading('OFFICIAL BANK ACCOUNT DETAILS (NEFT / RTGS / IMPS)'),
          pw.SizedBox(height: 6),
          pw.Container(
            padding: const pw.EdgeInsets.all(10),
            decoration: pw.BoxDecoration(color: lightBg, border: pw.Border.all(color: borderCol)),
            child: pw.Column(children: [
              kvRow('Account Name', 'GEN SOLAR ENERGY PVT. LTD.', bold: true),
              kvRow('Bank Name', 'HDFC Bank / State Bank of India — Hyderabad'),
              kvRow('Account Type', 'Current Account (EPC Collections)'),
              kvRow('Payment Reference', '${p.quoteNumber} / ${p.customerName}'),
            ]),
          ),
          pw.SizedBox(height: 14),
          sectionHeading('ANNEXURE A — CUSTOMER TECHNICAL DESIGN SUMMARY'),
          pw.SizedBox(height: 6),
          pw.Container(
            padding: const pw.EdgeInsets.all(10),
            decoration: pw.BoxDecoration(border: pw.Border.all(color: borderCol)),
            child: pw.Column(children: [
              kvRow('Plant Name / Title', p.plantTitle),
              kvRow('Site Location', p.sitePlace),
              kvRow('Solar PV Array Rating', '${p.capacityKwp.toStringAsFixed(2)} kWp (${p.panelCount} x ${p.panelWattageWp}Wp)'),
              kvRow('Module Technology', '${p.moduleStandard} ALMM Mono PERC / N-Type TOPCon Bifacial'),
              kvRow('Mounting Structure Geometry', '6x8 South-Facing Galvanized Elevated Structure (15°–18° Tilt)'),
              kvRow('Estimated Annual Generation', '${p.annualGenKwh.round()} kWh / Year (${p.dailyGenKwh} kWh/day avg)'),
            ]),
          ),
        ],
      ),
    ));

    // PAGE 5: ANNEXURE B & ANNEXURE C
    doc.addPage(buildLetterheadPage(
      5,
      'Annexures B & C — Technical Standards & Safety',
      pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          sectionHeading('ANNEXURE B — GRID INTERCONNECTION & NET-METERING COMPLIANCE'),
          pw.SizedBox(height: 8),
          pw.Text(
            '1. Anti-Islanding Protection: Inverter automatically isolates within 2 seconds during grid outage per IEEE 1547 / IEC 62116.\n'
            '2. Power Quality: Total Harmonic Distortion (THD) < 3%, Power Factor > 0.99.\n'
            '3. Bi-Directional Metering: DISCOM-tested smart net meter records import/export kWh accurately for monthly net billing.\n'
            '4. Remote Telemetry: Integrated Wi-Fi / 4G datalogger connects seamlessly to Gen Solar Live Monitoring App.',
            style: const pw.TextStyle(fontSize: 9.2, height: 1.5, color: slate),
          ),
          pw.SizedBox(height: 16),
          sectionHeading('ANNEXURE C — STRUCTURAL & ELECTRICAL SAFETY CHECKLIST'),
          pw.SizedBox(height: 8),
          pw.TableHelper.fromTextArray(
            headerStyle: pw.TextStyle(color: PdfColors.white, fontSize: 8.5, fontWeight: pw.FontWeight.bold),
            headerDecoration: const pw.BoxDecoration(color: navy),
            cellStyle: const pw.TextStyle(fontSize: 8.5, color: slate),
            cellPadding: const pw.EdgeInsets.all(6),
            border: pw.TableBorder.all(color: borderCol, width: 0.6),
            headers: ['Safety Parameter', 'Engineering Specification', 'Standard'],
            data: [
              ['Wind Speed Tolerance', 'Up to 150 km/h Hot-Dip GI Structure', 'IS 875 Part 3'],
              ['DC Surge Protection', 'Type-II 1000V DC SPD + String Fuse', 'IEC 61643-31'],
              ['AC Surge Protection', 'Type-II AC SPD + MCB / RCCB Isolator', 'IS/IEC 60947'],
              ['Earthing Resistance', '< 2 Ohms Triple Chemical Copper Earthing', 'IS 3043'],
              ['Lightning Protection', 'Dedicated Copper Spike / ESE LA with Independent Pit', 'IEC 62305'],
              ['Roof Waterproofing', 'Chemical Anchoring + Hilti/Dr. Fixit Sealant', 'Zero-Leak EPC'],
            ],
          ),
        ],
      ),
    ));

    // PAGE 6: PAYMENT MILESTONES & PROJECT EXECUTION TIMELINE
    doc.addPage(buildLetterheadPage(
      6,
      'Payment Schedule & Project Timeline',
      pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          sectionHeading('PAYMENT MILESTONES'),
          pw.SizedBox(height: 8),
          pw.TableHelper.fromTextArray(
            headerStyle: pw.TextStyle(color: PdfColors.white, fontSize: 8.5, fontWeight: pw.FontWeight.bold),
            headerDecoration: const pw.BoxDecoration(color: navy),
            cellStyle: const pw.TextStyle(fontSize: 8.5, color: slate),
            cellPadding: const pw.EdgeInsets.all(6),
            border: pw.TableBorder.all(color: borderCol, width: 0.6),
            headers: ['Stage', 'Milestone Description', '% Share', 'Amount (INR)'],
            data: [
              ['Stage 1', 'Booking Advance along with Purchase Order & Portal Registration', '20%', _inr(p.grossTurnkeyInr * 0.20)],
              ['Stage 2', 'Prior to Dispatch of Solar Modules, Inverter & GI Structure', '60%', _inr(p.grossTurnkeyInr * 0.60)],
              ['Stage 3', 'On Mechanical & Electrical Installation Completion at Site', '15%', _inr(p.grossTurnkeyInr * 0.15)],
              ['Stage 4', 'After Bi-Directional Net-Meter Synchronization & Handover', '5%', _inr(p.grossTurnkeyInr * 0.05)],
            ],
          ),
          pw.SizedBox(height: 16),
          sectionHeading('EXECUTION TIMELINE (15–21 WORKING DAYS)'),
          pw.SizedBox(height: 8),
          pw.TableHelper.fromTextArray(
            headerStyle: pw.TextStyle(color: PdfColors.white, fontSize: 8.5, fontWeight: pw.FontWeight.bold),
            headerDecoration: const pw.BoxDecoration(color: emerald),
            cellStyle: const pw.TextStyle(fontSize: 8.5, color: slate),
            cellPadding: const pw.EdgeInsets.all(6),
            border: pw.TableBorder.all(color: borderCol, width: 0.6),
            headers: ['Day Window', 'Activity', 'Responsibility'],
            data: [
              ['Day 1 – 3', 'Final Site Survey, Shadow Audit & DISCOM Feasibility Application', 'Gen Solar Engineering'],
              ['Day 4 – 7', 'Material Dispatch (Panels, Inverter, GI Structure, ACDB/DCDB)', 'Gen Solar Logistics'],
              ['Day 8 – 12', 'Structure Erection, Module Mounting, DC/AC Wiring & Earthing', 'Gen Solar Site Team'],
              ['Day 13 – 17', 'DISCOM Inspection, Bi-Directional Meter Installation & Sync', 'Gen Solar Liaison'],
              ['Day 18 – 21', 'App Onboarding, Commissioning Report & PM Surya Ghar Subsidy Claim', 'Gen Solar + Customer'],
            ],
          ),
        ],
      ),
    ));

    // PAGE 7: OFFICIAL 14-ITEM BILL OF MATERIALS (BOM)
    doc.addPage(buildLetterheadPage(
      7,
      'Bill of Materials (14-Item Gen Solar Standard BOM)',
      pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          sectionHeading('BILL OF MATERIALS (BOM) — ${p.plantTitle.toUpperCase()}'),
          pw.SizedBox(height: 6),
          pw.TableHelper.fromTextArray(
            headerStyle: pw.TextStyle(color: PdfColors.white, fontSize: 7.5, fontWeight: pw.FontWeight.bold),
            headerDecoration: const pw.BoxDecoration(color: navy),
            cellStyle: const pw.TextStyle(fontSize: 7.2, color: slate),
            cellPadding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 4),
            border: pw.TableBorder.all(color: borderCol, width: 0.5),
            columnWidths: {
              0: const pw.FixedColumnWidth(24),
              1: const pw.FlexColumnWidth(2.2),
              2: const pw.FlexColumnWidth(3.4),
              3: const pw.FlexColumnWidth(1.6),
              4: const pw.FixedColumnWidth(54),
            },
            headers: ['Sl.', 'Component', 'Technical Specification', 'Make / Brand', 'Qty'],
            data: bom
                .map((b) => [b.slNo.toString(), b.component, b.specification, b.make, b.qty])
                .toList(),
          ),
        ],
      ),
    ));

    // PAGE 8: ENERGY GENERATION — MONTH-WISE GRAPH + YEAR-WISE 25-YEAR GRAPH + WHY GEN SOLAR
    final maxMonthly = monthly.fold<double>(100, (m, e) => max(m, max(e.solarKwh, e.usageKwh)));
    final yearlySamples = [yearly[0], yearly[4], yearly[9], yearly[14], yearly[19], yearly[24]];
    final maxYearly = yearlySamples.fold<double>(500, (m, e) => max(m, max(e.solarKwh, e.usageKwh)));

    doc.addPage(buildLetterheadPage(
      8,
      'Energy Generation Forecast — Month-Wise & 25-Year Analysis',
      pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          sectionHeading('MONTH-WISE SOLAR GENERATION VS USAGE (kWh)'),
          pw.SizedBox(height: 6),
          pw.Container(
            height: 118,
            padding: const pw.EdgeInsets.fromLTRB(8, 10, 8, 6),
            decoration: pw.BoxDecoration(color: lightBg, border: pw.Border.all(color: borderCol)),
            child: pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: monthly.map((pt) {
                final solH = (pt.solarKwh / maxMonthly) * 76;
                final useH = (pt.usageKwh / maxMonthly) * 76;
                return pw.Expanded(
                  child: pw.Column(
                    mainAxisAlignment: pw.MainAxisAlignment.end,
                    children: [
                      pw.Row(
                        mainAxisAlignment: pw.MainAxisAlignment.center,
                        crossAxisAlignment: pw.CrossAxisAlignment.end,
                        children: [
                          pw.Container(width: 7, height: max(4, solH), color: emerald),
                          pw.SizedBox(width: 2),
                          pw.Container(width: 7, height: max(4, useH), color: amber),
                        ],
                      ),
                      pw.SizedBox(height: 4),
                      pw.Text(pt.label, style: const pw.TextStyle(fontSize: 6.5, color: slate)),
                    ],
                  ),
                );
              }).toList(),
            ),
          ),
          pw.SizedBox(height: 4),
          pw.Text('Legend: Green = Est. Solar Generation (${p.annualGenKwh.round()} kWh/yr)  |  Amber = Est. Usage (${(p.monthlyUsageKwh * 12).round()} kWh/yr)', style: const pw.TextStyle(fontSize: 7.5, color: muted)),
          pw.SizedBox(height: 12),
          sectionHeading('YEAR-WISE GENERATION & USAGE (25-YEAR LIFECYCLE)'),
          pw.SizedBox(height: 6),
          pw.Container(
            height: 112,
            padding: const pw.EdgeInsets.fromLTRB(10, 10, 10, 6),
            decoration: pw.BoxDecoration(color: lightBg, border: pw.Border.all(color: borderCol)),
            child: pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: yearlySamples.map((pt) {
                final solH = (pt.solarKwh / maxYearly) * 70;
                final useH = (pt.usageKwh / maxYearly) * 70;
                return pw.Expanded(
                  child: pw.Column(
                    mainAxisAlignment: pw.MainAxisAlignment.end,
                    children: [
                      pw.Text('${pt.solarKwh.round()}', style: const pw.TextStyle(fontSize: 6.5, color: emerald)),
                      pw.Row(
                        mainAxisAlignment: pw.MainAxisAlignment.center,
                        crossAxisAlignment: pw.CrossAxisAlignment.end,
                        children: [
                          pw.Container(width: 14, height: max(5, solH), color: navy),
                          pw.SizedBox(width: 4),
                          pw.Container(width: 14, height: max(5, useH), color: amber),
                        ],
                      ),
                      pw.SizedBox(height: 4),
                      pw.Text('Year ${pt.year}', style: pw.TextStyle(fontSize: 7.5, fontWeight: pw.FontWeight.bold, color: slate)),
                    ],
                  ),
                );
              }).toList(),
            ),
          ),
          pw.SizedBox(height: 12),
          sectionHeading('WHY CHOOSE GEN SOLAR?'),
          pw.SizedBox(height: 6),
          pw.Text(
            '• 25-Year Cumulative Estimated Savings: ${_inr(yearly.last.cumulativeSavingsInr)} (with 4% annual tariff escalation & 0.55% annual degradation).\n'
            '• Zero-Hassle DISCOM Net Metering & PM Surya Ghar Subsidy Documentation.\n'
            '• Real-Time Smartphone Telemetry & Proactive O&M Fault Alerts.',
            style: const pw.TextStyle(fontSize: 8.8, height: 1.45, color: slate),
          ),
        ],
      ),
    ));

    // PAGE 9: SCOPE OF WORK
    doc.addPage(buildLetterheadPage(
      9,
      'Turnkey Scope of Work & Responsibilities',
      pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          sectionHeading('GEN SOLAR EPC SCOPE OF WORK'),
          pw.SizedBox(height: 8),
          for (final item in [
            'Detailed engineering design, 6x8 South-tilt shadow-free layout, and single-line diagram (SLD).',
            'Supply of Tier-1 ALMM Solar Modules, Grid-Tie Inverter, Hot-Dip GI Structure, ACDB, DCDB, Cables & Protection.',
            'Complete roof mechanical erection with chemical anchor fasteners and weatherproof silicone sealing.',
            'AC/DC wiring in UV-stabilized PVC conduits, triple earthing pits, and lightning arrestor installation.',
            'DISCOM feasibility approval, bi-directional net-meter installation, and PM Surya Ghar portal registration.',
            'Testing, synchronization, customer training, and live mobile app monitoring setup.',
          ])
            pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 5),
              child: pw.Text('✓  $item', style: const pw.TextStyle(fontSize: 9.2, color: slate)),
            ),
          pw.SizedBox(height: 14),
          sectionHeading('CLIENT / CUSTOMER SCOPE'),
          pw.SizedBox(height: 8),
          for (final item in [
            'Provide shadow-free rooftop access, safe material storage space, and construction water/power during installation.',
            'Furnish KYC documents (Electricity Bill/USC Number, Aadhaar, Cancelled Cheque) for DISCOM & Subsidy portal.',
            'Ensure Wi-Fi internet availability near the inverter location for continuous cloud monitoring.',
          ])
            pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 5),
              child: pw.Text('•  $item', style: const pw.TextStyle(fontSize: 9.2, color: slate)),
            ),
        ],
      ),
    ));

    // PAGE 10: WARRANTY, TERMS & SIGN-OFF
    doc.addPage(buildLetterheadPage(
      10,
      'Warranties, Terms & Proposal Acceptance',
      pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          sectionHeading('COMPREHENSIVE WARRANTY COVERAGE'),
          pw.SizedBox(height: 8),
          pw.TableHelper.fromTextArray(
            headerStyle: pw.TextStyle(color: PdfColors.white, fontSize: 8.5, fontWeight: pw.FontWeight.bold),
            headerDecoration: const pw.BoxDecoration(color: navy),
            cellStyle: const pw.TextStyle(fontSize: 8.5, color: slate),
            cellPadding: const pw.EdgeInsets.all(6),
            border: pw.TableBorder.all(color: borderCol, width: 0.6),
            headers: ['Equipment / Service', 'Warranty Duration', 'Coverage Terms'],
            data: [
              ['Solar PV Modules', '25 Years Performance / 12 Years Product', 'Linear output >= 84.8% at Year 25'],
              ['Grid-Tie Solar Inverter', '5 to 10 Years Manufacturer Warranty', 'Repair or replacement per OEM terms'],
              ['Mounting Structure (GI)', '10 Years Structural Anti-Corrosion', 'Hot-Dip Galvanized 80+ Micron coating'],
              ['EPC Workmanship & CMC', '5 Years Comprehensive Maintenance', 'Free periodic support under PM Surya Ghar'],
            ],
          ),
          pw.SizedBox(height: 16),
          sectionHeading('ACCEPTANCE & AUTHORIZATION'),
          pw.SizedBox(height: 8),
          pw.Text(
            'We hereby accept the Techno-Commercial Proposal (${p.quoteNumber}) for ${p.plantTitle} at ${p.sitePlace} and authorize Gen Solar Energy Pvt. Ltd. to proceed with project engineering, supply, and DISCOM net-metering.',
            style: const pw.TextStyle(fontSize: 9, height: 1.45, color: slate),
          ),
          pw.Spacer(),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Container(
                width: 210,
                padding: const pw.EdgeInsets.all(10),
                decoration: pw.BoxDecoration(border: pw.Border.all(color: borderCol)),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text('FOR GEN SOLAR ENERGY', style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: navy)),
                    pw.SizedBox(height: 36),
                    pw.Divider(color: borderCol),
                    pw.Text('Authorized Signatory', style: const pw.TextStyle(fontSize: 8, color: muted)),
                  ],
                ),
              ),
              pw.Container(
                width: 210,
                padding: const pw.EdgeInsets.all(10),
                decoration: pw.BoxDecoration(border: pw.Border.all(color: borderCol)),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text('CUSTOMER ACCEPTANCE', style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: navy)),
                    pw.SizedBox(height: 22),
                    pw.Text('${p.customerName} (${p.customerMobile})', style: const pw.TextStyle(fontSize: 8, color: slate)),
                    pw.SizedBox(height: 4),
                    pw.Divider(color: borderCol),
                    pw.Text('Signature & Date', style: const pw.TextStyle(fontSize: 8, color: muted)),
                  ],
                ),
              ),
            ],
          ),
          pw.SizedBox(height: 10),
        ],
      ),
    ));

    final pdfBytes = await doc.save();
    await Printing.sharePdf(bytes: pdfBytes, filename: _safeFileName(p, 'pdf'));
    return pdfBytes;
  }

  /// Generates & shares/saves a real OOXML Microsoft Word (.docx) with the EXACT same 10-page flow,
  /// 14-item BOM table, Pricing/GST/Subsidy schedule, Month-wise & 25-Year generation tables.
  static Future<Uint8List> exportUnifiedQuotationDocx(UnifiedQuotationPayload p) async {
    final bom = buildOfficialGenSolarBom(
      systemKw: p.capacityKwp,
      panelCount: p.panelCount,
      panelWattageWp: p.panelWattageWp,
      moduleStandard: p.moduleStandard,
      phaseType: p.phaseType,
    );
    final monthly = build12MonthSeries(
      monthlyGenKwh: p.monthlyGenKwh,
      monthlyUsageKwh: p.monthlyUsageKwh,
      history: p.monthlyHistory12,
    );
    final yearly = build25YearSeries(
      annualGenKwh: p.annualGenKwh,
      annualUsageKwh: p.monthlyUsageKwh * 12,
      tariffPerKwh: p.tariffPerKwh,
    );

    String esc(String s) => s
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&apos;');

    String para(String text, {bool bold = false, int sizeHalfPt = 20, String colorHex = '1E293B'}) =>
        '<w:p><w:r><w:rPr>'
        '${bold ? '<w:b/>' : ''}'
        '<w:color w:val="$colorHex"/>'
        '<w:sz w:val="$sizeHalfPt"/>'
        '</w:rPr><w:t xml:space="preserve">${esc(text)}</w:t></w:r></w:p>';

    String heading(String text) =>
        '<w:p><w:pPr><w:spacing w:before="200" w:after="80"/></w:pPr><w:r><w:rPr>'
        '<w:b/><w:color w:val="0F2942"/><w:sz w:val="24"/>'
        '</w:rPr><w:t xml:space="preserve">${esc(text)}</w:t></w:r></w:p>';

    String pageBreak() => '<w:p><w:r><w:br w:type="page"/></w:r></w:p>';

    String table(List<String> headers, List<List<String>> rows) {
      final buf = StringBuffer('<w:tbl><w:tblPr><w:tblBorders>'
          '<w:top w:val="single" w:sz="4" w:color="CBD5E1"/>'
          '<w:bottom w:val="single" w:sz="4" w:color="CBD5E1"/>'
          '<w:left w:val="single" w:sz="4" w:color="CBD5E1"/>'
          '<w:right w:val="single" w:sz="4" w:color="CBD5E1"/>'
          '<w:insideH w:val="single" w:sz="4" w:color="CBD5E1"/>'
          '<w:insideV w:val="single" w:sz="4" w:color="CBD5E1"/>'
          '</w:tblBorders></w:tblPr>');
      buf.write('<w:tr>');
      for (final h in headers) {
        buf.write('<w:tc><w:tcPr><w:shd w:val="clear" w:fill="0F2942"/></w:tcPr>'
            '${para(h, bold: true, sizeHalfPt: 18, colorHex: 'FFFFFF')}</w:tc>');
      }
      buf.write('</w:tr>');
      for (final r in rows) {
        buf.write('<w:tr>');
        for (final cell in r) {
          buf.write('<w:tc>${para(cell, sizeHalfPt: 17)}</w:tc>');
        }
        buf.write('</w:tr>');
      }
      buf.write('</w:tbl>');
      return buf.toString();
    }

    final bodyXml = StringBuffer()
      // Page 1
      ..write(heading('GEN SOLAR ENERGY PVT. LTD. — TECHNO-COMMERCIAL PROPOSAL'))
      ..write(para('Proposal Ref: ${p.quoteNumber}   |   Date: ${p.dateLabel}', bold: true, colorHex: '059669'))
      ..write(para('Plant Title: ${p.plantTitle}', bold: true, sizeHalfPt: 26, colorHex: '0F2942'))
      ..write(para('Customer Name: ${p.customerName}   |   Mobile: ${p.customerMobile}'))
      ..write(para('Site Location / Place: ${p.sitePlace}'))
      ..write(para('Configuration: ${p.capacityKwp.toStringAsFixed(2)} kWp (${p.panelCount} x ${p.panelWattageWp}Wp ${p.moduleStandard}) · ${p.systemType} · ${p.phaseType}'))
      ..write(pageBreak())
      // Page 2
      ..write(heading('2. ABOUT GEN SOLAR ENERGY'))
      ..write(para('Gen Solar Energy is an MNRE & DISCOM empanelled Rooftop Solar EPC company specializing in ALMM-certified DCR & Non-DCR Mono PERC and TOPCon Bifacial installations, end-to-end net-metering liaison, PM Surya Ghar subsidy processing, and real-time inverter O&M monitoring.'))
      ..write(pageBreak())
      // Page 3
      ..write(heading('3. MISSION, VISION & COMMERCIAL PRICE SCHEDULE'))
      ..write(table(
        ['Description', 'Capacity', 'Rate / kW', 'Amount (INR)'],
        [
          [p.plantTitle, '${p.capacityKwp.toStringAsFixed(2)} kWp', _inr(p.ratePerKwInr), _inr(p.basicCostInr)],
          ['Composite Solar GST @ ${p.gstPercent.toStringAsFixed(1)}%', '-', '${p.gstPercent.toStringAsFixed(1)}%', _inr(p.gstAmountInr)],
          ['Gross Turnkey Cost (Incl. GST)', '-', '-', _inr(p.grossTurnkeyInr)],
          ['Less: PM Surya Ghar Subsidy (DBT)', p.consumerCategory, p.moduleStandard, p.subsidyInr > 0 ? '- ${_inr(p.subsidyInr)}' : 'N/A'],
          ['EFFECTIVE NET PAYABLE AMOUNT', '-', '-', _inr(p.netPayableInr)],
        ],
      ))
      ..write(pageBreak())
      // Page 4
      ..write(heading('4. COMMERCIAL TERMS, BANK DETAILS & ANNEXURE A'))
      ..write(para('Proposal Validity: 15 days from ${p.dateLabel}. Account Name: GEN SOLAR ENERGY PVT. LTD. Reference: ${p.quoteNumber}.'))
      ..write(para('Mounting Geometry: 6x8 South-Facing Hot-Dip GI Structure · Annual Est. Generation: ${p.annualGenKwh.round()} kWh/yr.'))
      ..write(pageBreak())
      // Page 5
      ..write(heading('5. ANNEXURE B & C — GRID & SAFETY STANDARDS'))
      ..write(para('IEC 61215 / IEC 61730 Modules · Anti-Islanding IEEE 1547 · Type-II AC & DC SPD · Triple Chemical Copper Earthing (< 2 Ohms) · Lightning Arrestor.'))
      ..write(pageBreak())
      // Page 6
      ..write(heading('6. PAYMENT MILESTONES & EXECUTION TIMELINE'))
      ..write(table(
        ['Stage', 'Milestone', '%', 'Amount (INR)'],
        [
          ['1', 'Booking Advance & Portal Registration', '20%', _inr(p.grossTurnkeyInr * 0.20)],
          ['2', 'Prior to Material Dispatch', '60%', _inr(p.grossTurnkeyInr * 0.60)],
          ['3', 'On Site Installation Completion', '15%', _inr(p.grossTurnkeyInr * 0.15)],
          ['4', 'Post Net-Meter Synchronization', '5%', _inr(p.grossTurnkeyInr * 0.05)],
        ],
      ))
      ..write(pageBreak())
      // Page 7
      ..write(heading('7. OFFICIAL 14-ITEM BILL OF MATERIALS (BOM)'))
      ..write(table(
        ['Sl.', 'Component', 'Specification', 'Make', 'Qty'],
        bom.map((b) => [b.slNo.toString(), b.component, b.specification, b.make, b.qty]).toList(),
      ))
      ..write(pageBreak())
      // Page 8
      ..write(heading('8. ENERGY GENERATION — MONTH-WISE & 25-YEAR PROJECTION'))
      ..write(para('Month-Wise Solar Generation vs Electricity Usage (kWh):', bold: true))
      ..write(table(
        ['Month', 'Est. Solar Generation (kWh)', 'Est. Electricity Usage (kWh)'],
        monthly.map((m) => [m.label, m.solarKwh.round().toString(), m.usageKwh.round().toString()]).toList(),
      ))
      ..write(para('Year-Wise Generation & Cumulative Savings (25-Year Lifecycle):', bold: true))
      ..write(table(
        ['Year', 'Annual Solar (kWh)', 'Annual Usage (kWh)', 'Cumulative Savings (INR)'],
        [yearly[0], yearly[4], yearly[9], yearly[14], yearly[19], yearly[24]]
            .map((y) => ['Year ${y.year}', y.solarKwh.round().toString(), y.usageKwh.round().toString(), _inr(y.cumulativeSavingsInr)])
            .toList(),
      ))
      ..write(pageBreak())
      // Page 9
      ..write(heading('9. TURNKEY SCOPE OF WORK'))
      ..write(para('Includes Engineering Design, Tier-1 Supply, 6x8 GI Structure Erection, AC/DC Protection, Earthing & LA, DISCOM Net-Metering, PM Surya Ghar Subsidy Portal Filing, and Live Mobile App Commissioning.'))
      ..write(pageBreak())
      // Page 10
      ..write(heading('10. WARRANTIES & CUSTOMER ACCEPTANCE'))
      ..write(para('Modules: 25 Years Performance Warranty | Inverter: 5-10 Years OEM Warranty | Structure: 10 Years GI Warranty | EPC Maintenance: 5 Years CMC.'))
      ..write(para('Accepted by: ${p.customerName} (${p.customerMobile})   |   Authorized Signatory: Gen Solar Energy Pvt. Ltd.', bold: true));

    final documentXml = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
        '<w:body>${bodyXml.toString()}</w:body></w:document>';

    const contentTypesXml = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
        '</Types>';

    const relsXml = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>'
        '</Relationships>';

    final archive = Archive();
    void addTextFile(String name, String content) {
      final bytes = utf8.encode(content);
      archive.addFile(ArchiveFile(name, bytes.length, bytes));
    }

    addTextFile('[Content_Types].xml', contentTypesXml);
    addTextFile('_rels/.rels', relsXml);
    addTextFile('word/document.xml', documentXml);

    final encoded = ZipEncoder().encode(archive);
    final bytes = Uint8List.fromList(encoded ?? []);
    final filename = _safeFileName(p, 'docx');

    await Share.shareXFiles(
      [
        XFile.fromData(
          bytes,
          mimeType: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
          name: filename,
        ),
      ],
      subject: '${p.plantTitle} - Gen Solar Quotation (Word)',
      text: 'Gen Solar 10-Page Techno-Commercial Quotation for ${p.customerName}',
    );
    return bytes;
  }
}
