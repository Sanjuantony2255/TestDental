import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import 'package:printing/printing.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../models/invoice.dart';
import '../theme/app_theme.dart';
import '../constants/invoice_assets.dart';

class InvoiceItemRow {
  final int index;
  final String treatment;
  final int nos;
  final double rate;
  final double amount;

  InvoiceItemRow({
    required this.index,
    required this.treatment,
    required this.nos,
    required this.rate,
    required this.amount,
  });
}

class _DrawnText {
  final pw.MemoryImage image;
  final double width;
  final double height;

  const _DrawnText(this.image, this.width, this.height);
}

class InvoiceReceiptDialog extends StatelessWidget {
  final Invoice invoice;
  final Future<void> Function()? onMarkCompleted;
  final bool isVisitCompleted;

  const InvoiceReceiptDialog({
    super.key,
    required this.invoice,
    this.onMarkCompleted,
    this.isVisitCompleted = false,
  });

  static String formatDate(String d) {
    if (d.isEmpty) return DateFormat('dd/MM/yyyy').format(DateTime.now());
    try {
      final parsed = DateTime.tryParse(d);
      if (parsed != null) {
        return DateFormat('dd/MM/yyyy').format(parsed);
      }
      final parts = d.split(RegExp(r'[-/]'));
      if (parts.length == 3) {
        if (parts[0].length == 4) {
          return '${parts[2].padLeft(2, '0')}/${parts[1].padLeft(2, '0')}/${parts[0]}';
        }
        return '${parts[0].padLeft(2, '0')}/${parts[1].padLeft(2, '0')}/${parts[2]}';
      }
    } catch (_) {}
    return d;
  }

  static String cleanBillNo(String id) {
    if (id.isEmpty) return '1';
    final stripped = id.replaceAll(RegExp(r'^INV-'), '');
    return stripped.isNotEmpty ? stripped : id;
  }

  static List<InvoiceItemRow> getInvoiceItemRows(Invoice inv) {
    final rows = <InvoiceItemRow>[];
    int rIdx = 1;

    final customsSum = inv.customCharges.fold<double>(0.0, (sum, c) => sum + c.amount);
    final otherChargesSum = inv.consultationCharge + inv.xrayCharge + inv.pharmacyCharge + customsSum;

    // Determine primary dental treatment procedure & amount
    final treatDesc = inv.treatment.trim().isNotEmpty
        ? inv.treatment.trim()
        : (inv.notes.trim().isNotEmpty ? inv.notes.trim() : 'Dental Treatment & Procedure');
    final nos = inv.treatmentNos > 0 ? inv.treatmentNos : 1;

    // Exact mathematical reconciliation:
    // If other charges already cover totalAmount, then there is NO treatment charge.
    double tAmt = 0.0;
    if (inv.totalAmount > otherChargesSum + 0.01) {
      tAmt = inv.totalAmount - otherChargesSum;
    } else if (inv.treatmentCharge > 0 && otherChargesSum == 0) {
      tAmt = inv.totalAmount;
    } else if (inv.treatmentCharge > 0 && (otherChargesSum + inv.treatmentCharge - inv.totalAmount).abs() < 0.01) {
      tAmt = inv.treatmentCharge;
    }

    final rate = nos > 0 ? (tAmt / nos) : tAmt;

    if (tAmt > 0) {
      rows.add(InvoiceItemRow(
        index: rIdx++,
        treatment: treatDesc,
        nos: nos,
        rate: rate,
        amount: tAmt,
      ));
    }

    if (inv.consultationCharge > 0) {
      rows.add(InvoiceItemRow(
        index: rIdx++,
        treatment: 'Doctor Consultation Charge',
        nos: 1,
        rate: inv.consultationCharge,
        amount: inv.consultationCharge,
      ));
    }

    if (inv.xrayCharge > 0) {
      rows.add(InvoiceItemRow(
        index: rIdx++,
        treatment: 'X-Ray Examination Charge',
        nos: 1,
        rate: inv.xrayCharge,
        amount: inv.xrayCharge,
      ));
    }

    if (inv.pharmacyCharge > 0) {
      rows.add(InvoiceItemRow(
        index: rIdx++,
        treatment: 'Pharmacy / Medicines Charge',
        nos: 1,
        rate: inv.pharmacyCharge,
        amount: inv.pharmacyCharge,
      ));
    }

    for (final c in inv.customCharges) {
      if (c.amount > 0 || c.title.isNotEmpty) {
        rows.add(InvoiceItemRow(
          index: rIdx++,
          treatment: c.title.isNotEmpty ? c.title : 'Extra Charge',
          nos: 1,
          rate: c.amount,
          amount: c.amount,
        ));
      }
    }

    // Safety fallback: if rows is empty but totalAmount > 0
    if (rows.isEmpty && inv.totalAmount > 0) {
      rows.add(InvoiceItemRow(
        index: 1,
        treatment: treatDesc,
        nos: 1,
        rate: inv.totalAmount,
        amount: inv.totalAmount,
      ));
    }

    // Mathematical guarantee: current rows total MUST match inv.totalAmount exactly
    final currentRowsTotal = rows.fold<double>(0.0, (s, r) => s + r.amount);
    final diff = inv.totalAmount - currentRowsTotal;
    if (diff.abs() > 0.01) {
      final treatIdx = rows.indexWhere((r) =>
          !r.treatment.contains('Examination') &&
          !r.treatment.contains('Pharmacy') &&
          !r.treatment.contains('Consultation') &&
          !inv.customCharges.any((c) => c.title == r.treatment));
      if (treatIdx >= 0) {
        final old = rows[treatIdx];
        final newAmt = old.amount + diff;
        if (newAmt > 0) {
          final newNos = old.nos > 0 ? old.nos : 1;
          rows[treatIdx] = InvoiceItemRow(
            index: old.index,
            treatment: old.treatment,
            nos: newNos,
            rate: newNos > 0 ? (newAmt / newNos) : newAmt,
            amount: newAmt,
          );
        } else {
          rows.removeAt(treatIdx);
        }
      } else if (diff > 0.01) {
        rows.insert(0, InvoiceItemRow(
          index: 1,
          treatment: treatDesc,
          nos: 1,
          rate: diff,
          amount: diff,
        ));
      } else if (diff < -0.01) {
        rows.add(InvoiceItemRow(
          index: rows.length + 1,
          treatment: 'Discount / Adjustment',
          nos: 1,
          rate: diff,
          amount: diff,
        ));
      }
    }

    // Re-index rows sequentially 1..N
    for (int i = 0; i < rows.length; i++) {
      rows[i] = InvoiceItemRow(
        index: i + 1,
        treatment: rows[i].treatment,
        nos: rows[i].nos,
        rate: rows[i].rate,
        amount: rows[i].amount,
      );
    }

    return rows;
  }

  /// Generates printable standalone HTML matching reference image exactly
  static String generatePrintableHtml(Invoice inv) {
    final esc = const HtmlEscape().convert;
    final items = getInvoiceItemRows(inv);
    final billNo = esc(cleanBillNo(inv.id));
    final dateStr = formatDate(inv.date);

    final itemRowsHtml = items.map((it) {
      return '''<tr>
        <td style="text-align: center; border-left: 1px solid #000; border-right: 1px solid #000; padding: 6px 8px;">${it.index}</td>
        <td style="text-align: left; border-right: 1px solid #000; padding: 6px 8px;">${esc(it.treatment)}</td>
        <td style="text-align: center; border-right: 1px solid #000; padding: 6px 8px;">${it.nos}</td>
        <td style="text-align: right; border-right: 1px solid #000; padding: 6px 8px;">${it.rate.toStringAsFixed(2)}</td>
        <td style="text-align: right; border-right: 1px solid #000; padding: 6px 8px;">${it.amount.toStringAsFixed(2)}</td>
      </tr>''';
    }).join('\n');

    return '''<!DOCTYPE html>
<html>
<head>
    <meta charset="UTF-8">
    <title>Bill No : $billNo</title>
    <style>
        @page { size: A4; margin: 20mm 15mm; }
        body { font-family: Arial, Helvetica, sans-serif; color: #000; background: #fff; margin: 0; padding: 25px; -webkit-print-color-adjust: exact; print-color-adjust: exact; }
        .invoice-box { max-width: 740px; margin: 0 auto; background: #fff; }
        .inv-header { display: flex; justify-content: space-between; align-items: flex-start; margin-bottom: 24px; }
        .clinic-info { text-align: left; }
        .clinic-name { font-size: 19px; font-weight: 700; letter-spacing: 0.5px; text-transform: uppercase; margin: 0 0 6px 0; color: #000; font-family: Arial, sans-serif; }
        .clinic-address { font-size: 13px; color: #111; margin-bottom: 4px; }
        .clinic-mobile { font-size: 13px; color: #111; }
        .clinic-logo-wrap { width: 95px; height: 95px; }
        .clinic-logo { width: 95px; height: 95px; object-fit: contain; }
        
        .inv-meta-row { display: flex; justify-content: space-between; align-items: flex-start; margin-bottom: 20px; font-size: 13.5px; }
        .meta-left { display: flex; flex-direction: column; gap: 4px; }
        .meta-field { display: flex; align-items: baseline; }
        .meta-label { width: 68px; font-weight: 700; }
        .meta-sep { margin-right: 12px; font-weight: 700; }
        .meta-val { font-weight: 500; }
        .meta-right { font-weight: 700; font-size: 13.5px; }
        
        table.inv-table { width: 100%; border-collapse: collapse; border: 1px solid #000; margin-bottom: 12px; }
        table.inv-table th { border: 1px solid #000; padding: 6px 8px; font-size: 13px; font-weight: 700; background: #fff; color: #000; }
        table.inv-table tr.spacer-row td { height: 140px; border-left: 1px solid #000; border-right: 1px solid #000; }
        table.inv-table tr.total-row td { border-top: 1px solid #000; border-bottom: 1px solid #000; border-left: 1px solid #000; border-right: 1px solid #000; padding: 7px 10px; font-weight: 700; font-size: 13.5px; }
        .adv-bal-section { border: 1px solid #000; margin-bottom: 24px; }
        .adv-bal-title { font-size: 11px; font-weight: 700; text-transform: uppercase; letter-spacing: 0.4px; padding: 5px 10px; border-bottom: 1px solid #000; background: #f8fafc; }
        .adv-bal-grid { display: flex; justify-content: space-between; }
        .adv-bal-item { flex: 1; display: flex; justify-content: space-between; align-items: center; padding: 7px 10px; border-right: 1px solid #000; font-size: 12.5px; }
        .adv-bal-item:last-child { border-right: none; }
        .adv-bal-lbl { font-weight: 700; }
        .adv-bal-val { font-weight: 800; }
        
        .inv-footer { display: flex; justify-content: space-between; align-items: center; margin-top: 25px; padding: 0 10px; }
        .hosp-seal-col { width: 140px; text-align: left; }
        .hosp-seal-img { width: 110px; height: 110px; object-fit: contain; }
        .center-text-col { flex: 1; text-align: center; font-size: 12.5px; font-weight: 700; color: #000; padding: 0 15px; }
        .doctor-col { width: 180px; text-align: center; display: flex; flex-direction: column; align-items: center; }
        .sign-img { max-height: 55px; max-width: 120px; object-fit: contain; }
        .drseal-img { max-height: 58px; max-width: 145px; object-fit: contain; margin-top: 4px; }

        @media print {
            body { padding: 0; }
            .invoice-box { max-width: 100%; }
        }
    </style>
</head>
<body onload="window.print()">
    <div class="invoice-box">
        <div class="inv-header">
            <div class="clinic-info">
                <div class="clinic-name">MANJALY MULTI SPECIALITY DENTAL CARE</div>
                <div class="clinic-address">Near MJ Supermarket ,Valakkavu Mulayam p.o,Thrissur,Kerala-680751</div>
                <div class="clinic-mobile">Mobile: 6238497517,9072467117</div>
            </div>
            <div class="clinic-logo-wrap">
                <img src="$kInvoiceLogoBase64" alt="Clinic Logo" class="clinic-logo">
            </div>
        </div>

        <div class="inv-meta-row">
            <div class="meta-left">
                <div class="meta-field">
                    <span class="meta-label">Bill No</span>
                    <span class="meta-sep">:</span>
                    <span class="meta-val">$billNo</span>
                </div>
                <div class="meta-field">
                    <span class="meta-label">Name</span>
                    <span class="meta-sep">:</span>
                    <span class="meta-val">${esc(inv.patientName)}</span>
                </div>
                ${inv.phone.isNotEmpty ? '''<div class="meta-field">
                    <span class="meta-label">Phone</span>
                    <span class="meta-sep">:</span>
                    <span class="meta-val">${esc(inv.phone)}</span>
                </div>''' : ''}
                <div class="meta-field">
                    <span class="meta-label">Address</span>
                    <span class="meta-sep">:</span>
                    <span class="meta-val">${inv.address.isNotEmpty ? esc(inv.address) : '-'}</span>
                </div>
            </div>
            <div class="meta-right" style="text-align: right;">
                <div>Date : $dateStr</div>
                <div style="margin-top: 4px;">OP No : ${inv.opNumber.isNotEmpty ? esc(inv.opNumber) : '-'}</div>
                ${inv.doctorConsulted.isNotEmpty ? '''<div style="margin-top: 4px;">Doctor : ${esc(inv.doctorConsulted)}</div>''' : ''}
            </div>
        </div>

        <table class="inv-table">
            <thead>
                <tr>
                    <th style="width: 5%; text-align: center;">#</th>
                    <th style="width: 55%; text-align: left;">Treatment</th>
                    <th style="width: 10%; text-align: center;">Nos</th>
                    <th style="width: 15%; text-align: right;">Rate</th>
                    <th style="width: 15%; text-align: right;">Amount</th>
                </tr>
            </thead>
            <tbody>
                $itemRowsHtml
                <tr class="spacer-row">
                    <td></td><td></td><td></td><td></td><td></td>
                </tr>
                <tr class="total-row">
                    <td colspan="4" style="text-align: right; border-right: 1px solid #000;">Net Amount Rs:</td>
                    <td style="text-align: right;">${inv.totalAmount.toStringAsFixed(2)}</td>
                </tr>
            </tbody>
        </table>

        <div class="adv-bal-section">
            <div class="adv-bal-title">Advance &amp; Balance Details</div>
            <div class="adv-bal-grid">
                <div class="adv-bal-item">
                    <span class="adv-bal-lbl">Advance Paid Rs:</span>
                    <span class="adv-bal-val">${inv.advancePayment.toStringAsFixed(2)}</span>
                </div>
                <div class="adv-bal-item">
                    <span class="adv-bal-lbl">Balance Remaining Rs:</span>
                    <span class="adv-bal-val">${inv.balanceRemaining.toStringAsFixed(2)}</span>
                </div>
                <div class="adv-bal-item">
                    <span class="adv-bal-lbl">Payment Mode:</span>
                    <span class="adv-bal-val">${esc(inv.paymentMode)}</span>
                </div>
            </div>
        </div>

        <div class="inv-footer">
            <div class="hosp-seal-col">
                <img src="$kInvoiceHospitalSealBase64" alt="Hospital Seal" class="hosp-seal-img">
            </div>
            <div class="center-text-col">
                FOR MANJALY MULTI SPECIALITY DENTAL CARE
            </div>
            <div class="doctor-col">
                <img src="$kInvoiceSignBase64" alt="Doctor Signature" class="sign-img">
                <img src="$kInvoiceDrSealBase64" alt="Doctor Seal" class="drseal-img">
            </div>
        </div>
    </div>
</body>
</html>''';
  }

  static pw.MemoryImage? _safeMemoryImage(String base64Str) {
    try {
      final clean = base64Str.contains(',') ? base64Str.split(',').last : base64Str;
      final bytes = base64Decode(clean.trim());
      if (bytes.isNotEmpty) {
        return pw.MemoryImage(bytes);
      }
    } catch (_) {}
    return null;
  }

  static String _toLatin(String s) => s
      .replaceAll(RegExp('[\u2018\u2019]'), "'")
      .replaceAll(RegExp('[\u201C\u201D]'), '"')
      .replaceAll(RegExp('[\u2013\u2014]'), '-')
      .replaceAll('\u2026', '...')
      .replaceAll('\u2022', '-')
      .replaceAll('\u20B9', 'Rs. ')
      .replaceAll(RegExp('[\u200B-\u200F\uFEFF]'), '');

  static bool _latinOnly(String s) => _toLatin(s).runes.every((r) => r <= 0xFF);

  static Future<_DrawnText> _drawText(String text, double size, double maxWidth, {bool bold = false}) async {
    const scale = 4.0; // sharp in print
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: const Color(0xFF000000),
          fontSize: size,
          fontWeight: bold ? FontWeight.bold : FontWeight.normal,
          fontFamilyFallback: const ['Noto Sans Malayalam', 'Nirmala UI'],
        ),
      ),
      textDirection: ui.TextDirection.ltr,
    )..layout(maxWidth: maxWidth);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(scale);
    painter.paint(canvas, Offset.zero);
    final width = painter.width, height = painter.height;
    painter.dispose();
    final image =
        await recorder.endRecording().toImage(max(1, (width * scale).ceil()), max(1, (height * scale).ceil()));
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return _DrawnText(pw.MemoryImage(png!.buffer.asUint8List()), width, height);
  }

  /// Base name for saved files. A bill number such as "12/2026" must not become a folder.
  static String fileBaseName(Invoice inv) {
    String safe(String s) => s.trim().replaceAll(RegExp(r'\s+'), '_').replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '');
    return ['Invoice', safe(inv.id), safe(inv.patientName)].where((s) => s.isNotEmpty).join('_');
  }

  /// Generates crisp vector PDF matching the reference invoice image exactly
  static Future<Uint8List> generateInvoicePdfBytes(Invoice inv) async {
    final pdf = pw.Document();

    final logoImg = _safeMemoryImage(kInvoiceLogoBase64);
    final signImg = _safeMemoryImage(kInvoiceSignBase64);
    final drSealImg = _safeMemoryImage(kInvoiceDrSealBase64);
    final hospSealImg = _safeMemoryImage(kInvoiceHospitalSealBase64);

    final items = getInvoiceItemRows(inv);
    final billNo = cleanBillNo(inv.id);
    final dateStr = formatDate(inv.date);

    // The PDF's own font has Latin letters only. Other scripts are drawn by the phone's text engine, which also joins
    // and reorders Malayalam letters correctly, and placed as pictures.
    const leftWidth = 250.0, rightWidth = 190.0, treatmentWidth = 290.0;
    final drawn = <String, _DrawnText>{};
    Future<void> draw(String text, double size, double width, {bool bold = false}) async {
      if (!_latinOnly(text)) drawn['$text|$size'] = await _drawText(text, size, width, bold: bold);
    }

    pw.Widget txt(String text, double size, {bool bold = false, pw.TextAlign? align}) {
      final image = drawn['$text|$size'];
      if (image != null) return pw.Image(image.image, width: image.width, height: image.height);
      return pw.Text(
        _toLatin(text),
        textAlign: align,
        style: pw.TextStyle(fontSize: size, fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal),
      );
    }

    final doctorLine = 'Doctor : ${inv.doctorConsulted}';
    await draw(inv.patientName, 10, leftWidth);
    await draw(inv.address, 10, leftWidth);
    await draw(doctorLine, 10, rightWidth, bold: true);
    await draw(inv.paymentMode, 9, 80, bold: true);
    for (final it in items) {
      await draw(it.treatment, 9.5, treatmentWidth);
    }
    final spacer = (120.0 - (items.length - 1) * 22).clamp(8.0, 120.0);

    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.symmetric(horizontal: 36, vertical: 36),
        build: (pw.Context context) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              // 1. Header (Left: Hospital Info, Right: Tooth Logo)
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        'MANJALY MULTI SPECIALITY DENTAL CARE',
                        style: const pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold),
                      ),
                      pw.SizedBox(height: 4),
                      pw.Text(
                        'Near MJ Supermarket ,Valakkavu Mulayam p.o,Thrissur,Kerala-680751',
                        style: const pw.TextStyle(fontSize: 9.5),
                      ),
                      pw.SizedBox(height: 2),
                      pw.Text(
                        'Mobile: 6238497517,9072467117',
                        style: const pw.TextStyle(fontSize: 9.5),
                      ),
                    ],
                  ),
                  if (logoImg != null)
                    pw.Container(
                      width: 65,
                      height: 65,
                      child: pw.Image(logoImg, fit: pw.BoxFit.contain),
                    ),
                ],
              ),
              pw.SizedBox(height: 22),

              // 2. Patient & Bill Metadata
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Expanded(
                    child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Row(children: [
                        pw.Container(
                          width: 55,
                          child: pw.Text('Bill No', style: const pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
                        ),
                        pw.Text(':  ', style: const pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
                        pw.Text(billNo, style: const pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
                      ]),
                      pw.SizedBox(height: 4),
                      pw.Row(children: [
                        pw.Container(
                          width: 55,
                          child: pw.Text('Name', style: const pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
                        ),
                        pw.Text(':  ', style: const pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
                        pw.Expanded(child: pw.Align(alignment: pw.Alignment.centerLeft, child: txt(inv.patientName, 10))),
                      ]),
                      if (inv.phone.isNotEmpty) ...[
                        pw.SizedBox(height: 4),
                        pw.Row(children: [
                          pw.Container(
                            width: 55,
                            child: pw.Text('Phone', style: const pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
                          ),
                          pw.Text(':  ', style: const pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
                          pw.Text(inv.phone, style: const pw.TextStyle(fontSize: 10)),
                        ]),
                      ],
                      pw.SizedBox(height: 4),
                      pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                        pw.Container(
                          width: 55,
                          child: pw.Text('Address', style: const pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
                        ),
                        pw.Text(':  ', style: const pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
                        pw.Expanded(child: pw.Align(alignment: pw.Alignment.centerLeft, child: txt(inv.address, 10))),
                      ]),
                    ],
                  ),
                  ),
                  pw.SizedBox(width: 12),
                  pw.SizedBox(
                    width: rightWidth,
                    child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.end,
                    children: [
                      pw.Text('Date : $dateStr', style: const pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
                      if (inv.opNumber.isNotEmpty) ...[
                        pw.SizedBox(height: 4),
                        pw.Text('OP No : ${inv.opNumber}', style: const pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
                      ],
                      if (inv.doctorConsulted.isNotEmpty) ...[
                        pw.SizedBox(height: 4),
                        txt(doctorLine, 10, bold: true, align: pw.TextAlign.right),
                      ],
                    ],
                  ),
                  ),
                ],
              ),
              pw.SizedBox(height: 16),

              // 3. Treatment Table
              pw.Table(
                border: const pw.TableBorder(
                  top: pw.BorderSide(color: PdfColors.black, width: 1),
                  bottom: pw.BorderSide(color: PdfColors.black, width: 1),
                  left: pw.BorderSide(color: PdfColors.black, width: 1),
                  right: pw.BorderSide(color: PdfColors.black, width: 1),
                  verticalInside: pw.BorderSide(color: PdfColors.black, width: 1),
                ),
                columnWidths: {
                  0: const pw.FixedColumnWidth(26),
                  1: const pw.FlexColumnWidth(5),
                  2: const pw.FixedColumnWidth(38),
                  3: const pw.FixedColumnWidth(65),
                  4: const pw.FixedColumnWidth(75),
                },
                children: [
                  // Table Header
                  pw.TableRow(
                    children: [
                      pw.Padding(
                        padding: const pw.EdgeInsets.symmetric(vertical: 5, horizontal: 4),
                        child: pw.Center(child: pw.Text('#', style: const pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold))),
                      ),
                      pw.Padding(
                        padding: const pw.EdgeInsets.symmetric(vertical: 5, horizontal: 6),
                        child: pw.Text('Treatment', style: const pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold)),
                      ),
                      pw.Padding(
                        padding: const pw.EdgeInsets.symmetric(vertical: 5, horizontal: 4),
                        child: pw.Center(child: pw.Text('Nos', style: const pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold))),
                      ),
                      pw.Padding(
                        padding: const pw.EdgeInsets.symmetric(vertical: 5, horizontal: 6),
                        child: pw.Align(
                          alignment: pw.Alignment.centerRight,
                          child: pw.Text('Rate', style: const pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold)),
                        ),
                      ),
                      pw.Padding(
                        padding: const pw.EdgeInsets.symmetric(vertical: 5, horizontal: 6),
                        child: pw.Align(
                          alignment: pw.Alignment.centerRight,
                          child: pw.Text('Amount', style: const pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold)),
                        ),
                      ),
                    ],
                  ),

                  // Data Rows
                  ...items.map((it) {
                    return pw.TableRow(
                      children: [
                        pw.Padding(
                          padding: const pw.EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                          child: pw.Center(child: pw.Text('${it.index}', style: const pw.TextStyle(fontSize: 9.5))),
                        ),
                        pw.Padding(
                          padding: const pw.EdgeInsets.symmetric(vertical: 6, horizontal: 6),
                          child: pw.Align(alignment: pw.Alignment.centerLeft, child: txt(it.treatment, 9.5)),
                        ),
                        pw.Padding(
                          padding: const pw.EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                          child: pw.Center(child: pw.Text('${it.nos}', style: const pw.TextStyle(fontSize: 9.5))),
                        ),
                        pw.Padding(
                          padding: const pw.EdgeInsets.symmetric(vertical: 6, horizontal: 6),
                          child: pw.Align(
                            alignment: pw.Alignment.centerRight,
                            child: pw.Text(it.rate.toStringAsFixed(2), style: const pw.TextStyle(fontSize: 9.5)),
                          ),
                        ),
                        pw.Padding(
                          padding: const pw.EdgeInsets.symmetric(vertical: 6, horizontal: 6),
                          child: pw.Align(
                            alignment: pw.Alignment.centerRight,
                            child: pw.Text(it.amount.toStringAsFixed(2), style: const pw.TextStyle(fontSize: 9.5)),
                          ),
                        ),
                      ],
                    );
                  }),

                  // Spacer row to match real paper receipt height
                  pw.TableRow(
                    children: [
                      pw.Container(height: spacer),
                      pw.Container(height: spacer),
                      pw.Container(height: spacer),
                      pw.Container(height: spacer),
                      pw.Container(height: spacer),
                    ],
                  ),
                ],
              ),

              // Bottom Net Amount Box
              pw.Container(
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: PdfColors.black, width: 1),
                ),
                child: pw.Row(
                  children: [
                    pw.Expanded(
                      child: pw.Padding(
                        padding: const pw.EdgeInsets.symmetric(vertical: 6, horizontal: 10),
                        child: pw.Align(
                          alignment: pw.Alignment.centerRight,
                          child: pw.Text('Net Amount Rs:', style: const pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
                        ),
                      ),
                    ),
                    pw.Container(
                      width: 76,
                      padding: const pw.EdgeInsets.symmetric(vertical: 6, horizontal: 6),
                      decoration: const pw.BoxDecoration(
                        border: pw.Border(left: pw.BorderSide(color: PdfColors.black, width: 1)),
                      ),
                      child: pw.Align(
                        alignment: pw.Alignment.centerRight,
                        child: pw.Text(inv.totalAmount.toStringAsFixed(2), style: const pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
                      ),
                    ),
                  ],
                ),
              ),
              pw.SizedBox(height: 8),
              // Advance & Balance Details Section
              pw.Container(
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: PdfColors.black, width: 1),
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                  children: [
                    pw.Container(
                      padding: const pw.EdgeInsets.symmetric(vertical: 4, horizontal: 8),
                      decoration: const pw.BoxDecoration(
                        color: PdfColors.grey200,
                        border: pw.Border(bottom: pw.BorderSide(color: PdfColors.black, width: 1)),
                      ),
                      child: pw.Text(
                        'ADVANCE & BALANCE DETAILS',
                        style: const pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold),
                      ),
                    ),
                    pw.Row(
                      children: [
                        pw.Expanded(
                          child: pw.Container(
                            padding: const pw.EdgeInsets.symmetric(vertical: 5, horizontal: 8),
                            decoration: const pw.BoxDecoration(
                              border: pw.Border(right: pw.BorderSide(color: PdfColors.black, width: 1)),
                            ),
                            child: pw.Row(
                              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                              children: [
                                pw.Text('Advance Paid Rs:', style: const pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold)),
                                pw.Text(inv.advancePayment.toStringAsFixed(2), style: const pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold)),
                              ],
                            ),
                          ),
                        ),
                        pw.Expanded(
                          child: pw.Container(
                            padding: const pw.EdgeInsets.symmetric(vertical: 5, horizontal: 8),
                            decoration: const pw.BoxDecoration(
                              border: pw.Border(right: pw.BorderSide(color: PdfColors.black, width: 1)),
                            ),
                            child: pw.Row(
                              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                              children: [
                                pw.Text('Balance Remaining Rs:', style: const pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold)),
                                pw.Text(inv.balanceRemaining.toStringAsFixed(2), style: const pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold)),
                              ],
                            ),
                          ),
                        ),
                        pw.Expanded(
                          child: pw.Container(
                            padding: const pw.EdgeInsets.symmetric(vertical: 5, horizontal: 8),
                            child: pw.Row(
                              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                              children: [
                                pw.Text('Payment Mode:', style: const pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold)),
                                pw.Expanded(
                                  child: pw.Align(
                                    alignment: pw.Alignment.centerRight,
                                    child: txt(inv.paymentMode, 9, bold: true, align: pw.TextAlign.right),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              pw.SizedBox(height: 35),

              // 4. Footer: Hospital Seal, Text, Doctor Sign & Seal
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                crossAxisAlignment: pw.CrossAxisAlignment.center,
                children: [
                  // Left: Hospital Circular Seal
                  pw.Container(
                    width: 95,
                    height: 95,
                    child: hospSealImg != null
                        ? pw.Image(hospSealImg, fit: pw.BoxFit.contain)
                        : pw.SizedBox(),
                  ),

                  // Center: Hospital Name
                  pw.Expanded(
                    child: pw.Center(
                      child: pw.Text(
                        'FOR MANJALY MULTI SPECIALITY DENTAL CARE',
                        textAlign: pw.TextAlign.center,
                        style: const pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold),
                      ),
                    ),
                  ),

                  // Right: Doctor's Signature & Doctor Stamp Seal
                  pw.Container(
                    width: 140,
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.center,
                      children: [
                        if (signImg != null)
                          pw.Container(
                            height: 48,
                            width: 100,
                            child: pw.Image(signImg, fit: pw.BoxFit.contain),
                          ),
                        if (drSealImg != null)
                          pw.Container(
                            height: 48,
                            width: 130,
                            child: pw.Image(drSealImg, fit: pw.BoxFit.contain),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );

    return pdf.save();
  }

  /// Backward compatible alias for downloadInvoicePdf
  static Future<void> downloadInvoiceFile(BuildContext context, Invoice inv) =>
      downloadInvoicePdf(context, inv);

  /// Downloads and saves the PDF invoice file to device Downloads
  static Future<void> downloadInvoicePdf(BuildContext context, Invoice inv) async {
    try {
      final pdfBytes = await generateInvoicePdfBytes(inv);
      final filename = '${fileBaseName(inv)}.pdf';

      final tempDir = Directory.systemTemp;
      final tempFile = File('${tempDir.path}/$filename');
      await tempFile.writeAsBytes(pdfBytes, flush: true);

      bool savedToDownloads = false;
      final candidateDirs = [
        Directory('/storage/emulated/0/Download'),
        Directory('/storage/emulated/0/Downloads'),
        Directory('/sdcard/Download'),
      ];

      for (final dir in candidateDirs) {
        try {
          if (!dir.existsSync()) {
            dir.createSync(recursive: true);
          }
          if (dir.existsSync()) {
            final targetFile = File('${dir.path}/$filename');
            await targetFile.writeAsBytes(pdfBytes, flush: true);
            if (targetFile.existsSync() && targetFile.lengthSync() > 0) {
              savedToDownloads = true;
              break;
            }
          }
        } catch (_) {}
      }

      await Printing.layoutPdf(
        name: fileBaseName(inv),
        onLayout: (format) async => pdfBytes,
      );

      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(savedToDownloads
                ? '✓ Invoice saved to Downloads: $filename'
                : '✓ PDF Invoice ready: $filename'),
            backgroundColor: AppTheme.primaryTeal,
            duration: const Duration(seconds: 4),
            action: SnackBarAction(
              label: 'Share',
              textColor: Colors.white,
              onPressed: () {
                Printing.sharePdf(bytes: pdfBytes, filename: filename);
              },
            ),
          ),
        );
      }
    } catch (e) {
      try {
        final pdfBytes = await generateInvoicePdfBytes(inv);
        final filename = '${fileBaseName(inv)}.pdf';
        final tempFile = File('${Directory.systemTemp.path}/$filename');
        await tempFile.writeAsBytes(pdfBytes, flush: true);
        await Share.shareXFiles(
          [XFile(tempFile.path, mimeType: 'application/pdf', name: filename)],
          subject: 'Invoice: ${inv.id}',
        );
      } catch (fallbackErr) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('PDF Download failed: $e')),
          );
        }
      }
    }
  }

  /// Shares the invoice directly as a PDF document on WhatsApp
  static Future<void> shareInvoicePdfOnWhatsApp(BuildContext context, Invoice inv) async {
    try {
      final pdfBytes = await generateInvoicePdfBytes(inv);
      final filename = '${fileBaseName(inv)}.pdf';

      final tempDir = Directory.systemTemp;
      final tempFile = File('${tempDir.path}/$filename');
      await tempFile.writeAsBytes(pdfBytes, flush: true);

      final items = getInvoiceItemRows(inv);
      final breakdownList = items.map((it) => '• ${it.treatment} (x${it.nos}): Rs. ${it.amount.toStringAsFixed(2)}').toList();

      final text = '''
📍 Near MJ Supermarket, Valakkavu Mulayam p.o, Thrissur, Kerala-680751
📞 Mobile: 6238497517, 9072467117
━━━━━━━━━━━━━━━━━━━━━━━━
🧾 *OFFICIAL PATIENT INVOICE & RECEIPT*
━━━━━━━━━━━━━━━━━━━━━━━━
*Bill No:* ${cleanBillNo(inv.id)}
${inv.opNumber.isNotEmpty ? '*OP No:* ${inv.opNumber}\n' : ''}*Date:* ${formatDate(inv.date)}
*Patient Name:* ${inv.patientName}
${inv.phone.isNotEmpty ? '*Phone:* ${inv.phone}\n' : ''}${inv.doctorConsulted.isNotEmpty ? '*Doctor:* ${inv.doctorConsulted}\n' : ''}${inv.address.isNotEmpty ? '*Address:* ${inv.address}\n' : ''}*TREATMENTS / CHARGES:*
${breakdownList.join('\n')}
────────────────────────
*Net Amount Rs:* ${inv.totalAmount.toStringAsFixed(2)}
*Advance Paid Rs:* ${inv.advancePayment.toStringAsFixed(2)}
*Balance Remaining Rs:* ${inv.balanceRemaining.toStringAsFixed(2)}
*Payment Mode:* ${inv.paymentMode}
━━━━━━━━━━━━━━━━━━━━━━━━
* Valid for all official and claim purposes.
''';

      await Share.shareXFiles(
        [XFile(tempFile.path, mimeType: 'application/pdf', name: filename)],
        text: text,
        subject: 'Dental Care Invoice: ${inv.id}',
      );
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('WhatsApp share failed: $e')),
        );
      }
    }
  }

  /// Print directly to printer
  static Future<void> printInvoice(BuildContext context, Invoice inv) async {
    try {
      final pdfBytes = await generateInvoicePdfBytes(inv);
      await Printing.layoutPdf(
        name: 'Invoice_${inv.id}',
        onLayout: (format) async => pdfBytes,
      );
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Print failed: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = getInvoiceItemRows(invoice);
    final billNo = cleanBillNo(invoice.id);
    final dateStr = formatDate(invoice.date);

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
      backgroundColor: Colors.white,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. Header (Left: Hospital Info, Right: Logo)
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'MANJALY MULTI SPECIALITY DENTAL CARE',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.3,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                        SizedBox(height: 4),
                        Text(
                          'Near MJ Supermarket ,Valakkavu Mulayam p.o,Thrissur,Kerala-680751',
                          style: TextStyle(fontSize: 11, color: Color(0xFF334155)),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Mobile: 6238497517,9072467117',
                          style: TextStyle(fontSize: 11, color: Color(0xFF334155)),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Image.asset(
                    'assets/images/logo.png',
                    width: 58,
                    height: 58,
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => const Icon(Icons.local_hospital, color: AppTheme.primaryTeal, size: 40),
                  ),
                ],
              ),
              const SizedBox(height: 18),

              // 2. Metadata (Bill No, Name, Address & Date)
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 3,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SizedBox(width: 60, child: Text('Bill No', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.black))),
                            const Text(':  ', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.black)),
                            Expanded(child: Text(billNo, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.black), softWrap: true)),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SizedBox(width: 60, child: Text('Name', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.black))),
                            const Text(':  ', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.black)),
                            Expanded(child: Text(invoice.patientName, style: const TextStyle(fontSize: 12, color: Colors.black), softWrap: true)),
                          ],
                        ),
                        if (invoice.phone.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const SizedBox(width: 60, child: Text('Phone', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.black))),
                              const Text(':  ', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.black)),
                              Expanded(child: Text(invoice.phone, style: const TextStyle(fontSize: 12, color: Colors.black), softWrap: true)),
                            ],
                          ),
                        ],
                        const SizedBox(height: 4),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SizedBox(width: 60, child: Text('Address', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.black))),
                            const Text(':  ', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.black)),
                            Expanded(child: Text(invoice.address.isNotEmpty ? invoice.address : '-', style: const TextStyle(fontSize: 12, color: Colors.black), softWrap: true)),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text('Date : $dateStr', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.black), textAlign: TextAlign.right, softWrap: true),
                        const SizedBox(height: 4),
                        Text('OP No : ${invoice.opNumber.isNotEmpty ? invoice.opNumber : '-'}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.black), textAlign: TextAlign.right, softWrap: true),
                        if (invoice.doctorConsulted.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text('Doctor : ${invoice.doctorConsulted}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.black), textAlign: TextAlign.right, softWrap: true),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // 3. Treatment Table
              Container(
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.black, width: 1),
                ),
                child: Column(
                  children: [
                    // Table Header
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                      decoration: const BoxDecoration(
                        border: Border(bottom: BorderSide(color: Colors.black, width: 1)),
                      ),
                      child: const Row(
                        children: [
                          SizedBox(width: 24, child: Center(child: Text('#', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11, color: Colors.black)))),
                          VerticalDivider(width: 8, color: Colors.black),
                          Expanded(child: Text('Treatment', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11, color: Colors.black))),
                          SizedBox(width: 40, child: Center(child: Text('Nos', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11, color: Colors.black)))),
                          SizedBox(width: 65, child: Align(alignment: Alignment.centerRight, child: Text('Rate', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11, color: Colors.black)))),
                          SizedBox(width: 75, child: Align(alignment: Alignment.centerRight, child: Text('Amount', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11, color: Colors.black)))),
                        ],
                      ),
                    ),

                    // Items Rows
                    ...items.map((it) {
                      return Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                        child: Row(
                          children: [
                            SizedBox(width: 24, child: Center(child: Text('${it.index}', style: const TextStyle(fontSize: 11, color: Colors.black)))),
                            Expanded(child: Text(it.treatment, style: const TextStyle(fontSize: 11, color: Colors.black))),
                            SizedBox(width: 40, child: Center(child: Text('${it.nos}', style: const TextStyle(fontSize: 11, color: Colors.black)))),
                            SizedBox(width: 65, child: Align(alignment: Alignment.centerRight, child: Text(it.rate.toStringAsFixed(2), style: const TextStyle(fontSize: 11, color: Colors.black)))),
                            SizedBox(width: 75, child: Align(alignment: Alignment.centerRight, child: Text(it.amount.toStringAsFixed(2), style: const TextStyle(fontSize: 11, color: Colors.black)))),
                          ],
                        ),
                      );
                    }),

                    // Spacer height
                    const SizedBox(height: 70),

                    // Net Amount Row
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      decoration: const BoxDecoration(
                        border: Border(top: BorderSide(color: Colors.black, width: 1)),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Net Amount Rs:',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.black),
                          ),
                          Text(
                            invoice.totalAmount.toStringAsFixed(2),
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              color: Colors.black,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),

              // 3b. Dedicated Advance & Balance Details Section
              Container(
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.black, width: 1),
                  color: const Color(0xFFF8FAFC),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: const BoxDecoration(
                        color: Color(0xFFE2E8F0),
                        border: Border(bottom: BorderSide(color: Colors.black, width: 1)),
                      ),
                      child: const Text(
                        'ADVANCE & BALANCE DETAILS',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.4,
                          color: Colors.black,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      color: Colors.white,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Expanded(
                            child: Text(
                              'Advance Paid Rs:',
                              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Colors.black),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            invoice.advancePayment.toStringAsFixed(2),
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: Colors.black,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: const BoxDecoration(
                        color: Colors.white,
                        border: Border(top: BorderSide(color: Color(0xFFCBD5E1), width: 1)),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Expanded(
                            child: Text(
                              'Balance Remaining Rs:',
                              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Colors.black),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            invoice.balanceRemaining.toStringAsFixed(2),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: invoice.balanceRemaining > 0 ? const Color(0xFFB45309) : Colors.black,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: const BoxDecoration(
                        color: Colors.white,
                        border: Border(top: BorderSide(color: Color(0xFFCBD5E1), width: 1)),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Expanded(
                            child: Text(
                              'Payment Mode:',
                              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Colors.black),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              invoice.paymentMode,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: Colors.black,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // 4. Footer: Hospital Seal, Text & Doctor Sign / Dr Seal
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  // Hospital Seal
                  Image.asset(
                    'assets/images/Hospital Seal.jpg',
                    width: 80,
                    height: 80,
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => Image.asset(
                      'assets/images/hospital_seal.jpg',
                      width: 80,
                      height: 80,
                      fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) => const SizedBox(width: 80, height: 80),
                    ),
                  ),

                  // Center: Hospital Name
                  const Expanded(
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: 6),
                      child: Text(
                        'FOR MANJALY MULTI SPECIALITY DENTAL CARE',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold, color: Colors.black),
                      ),
                    ),
                  ),

                  // Doctor Signature & Seal
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Image.asset(
                        'assets/images/sign.jpg',
                        height: 40,
                        fit: BoxFit.contain,
                        errorBuilder: (_, __, ___) => const SizedBox(height: 40),
                      ),
                      Image.asset(
                        'assets/images/drseal.jpg',
                        height: 42,
                        fit: BoxFit.contain,
                        errorBuilder: (_, __, ___) => Image.asset(
                          'assets/images/seal.jpg',
                          height: 42,
                          fit: BoxFit.contain,
                          errorBuilder: (_, __, ___) => const SizedBox(height: 42),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 20),

              // 5. Action Buttons (Download PDF, Print, Share WhatsApp, Close)
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () => downloadInvoicePdf(context, invoice),
                      icon: const Icon(Icons.picture_as_pdf_rounded, size: 16),
                      label: const Text('Download PDF', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.primaryTeal,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () => printInvoice(context, invoice),
                      icon: const Icon(Icons.print_rounded, size: 16),
                      label: const Text('Print', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0F766E),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () => shareInvoicePdfOnWhatsApp(context, invoice),
                      icon: const Icon(Icons.share_rounded, size: 15),
                      label: const Text('Share PDF on WhatsApp', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF25D366),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        side: const BorderSide(color: Color(0xFFCBD5E1)),
                        foregroundColor: const Color(0xFF475569),
                      ),
                      child: const Text('Close', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                    ),
                  ),
                ],
              ),
              if (onMarkCompleted != null) ...[
                const SizedBox(height: 10),
                _MarkCompletedFooterButton(
                  initialCompleted: isVisitCompleted,
                  onPressed: onMarkCompleted!,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _MarkCompletedFooterButton extends StatefulWidget {
  final bool initialCompleted;
  final Future<void> Function() onPressed;

  const _MarkCompletedFooterButton({
    required this.initialCompleted,
    required this.onPressed,
  });

  @override
  State<_MarkCompletedFooterButton> createState() => _MarkCompletedFooterButtonState();
}

class _MarkCompletedFooterButtonState extends State<_MarkCompletedFooterButton> {
  late bool _completed = widget.initialCompleted;
  bool _saving = false;

  Future<void> _handleTap() async {
    if (_completed || _saving) return;
    setState(() => _saving = true);
    try {
      await widget.onPressed();
      if (mounted) {
        setState(() {
          _completed = true;
          _saving = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton.icon(
        onPressed: _completed || _saving ? null : _handleTap,
        icon: _saving
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
              )
            : Icon(_completed ? Icons.verified_rounded : Icons.check_circle_outline_rounded, size: 18),
        label: Text(
          _completed ? 'Visit Marked as Completed' : 'Mark as Completed',
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
        ),
        style: ElevatedButton.styleFrom(
          backgroundColor: _completed ? const Color(0xFF15803D) : const Color(0xFF16A34A),
          disabledBackgroundColor: const Color(0xFF86EFAC),
          foregroundColor: Colors.white,
          disabledForegroundColor: const Color(0xFF14532D),
          padding: const EdgeInsets.symmetric(vertical: 13),
        ),
      ),
    );
  }
}
