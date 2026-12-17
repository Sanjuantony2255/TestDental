import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:http/http.dart' as http;
import '../models/patient.dart';
import '../models/invoice.dart';
import '../services/api_service.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';
import '../widgets/empty_state_view.dart';
import '../widgets/invoice_receipt_dialog.dart';
import 'advance_balance_screen.dart';

class PatientsScreen extends StatefulWidget {
  final StorageService storage;
  final Function(Patient patient)? onBookAppointment;
  final Function(Patient patient)? onSelectPatientForRevisit;

  const PatientsScreen({
    super.key,
    required this.storage,
    this.onBookAppointment,
    this.onSelectPatientForRevisit,
  });

  @override
  State<PatientsScreen> createState() => _PatientsScreenState();
}

class _PatientsScreenState extends State<PatientsScreen> {
  final _searchController = TextEditingController();
  String _activeFilter = 'all'; // 'all', 'male', 'female', 'revisit'

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _callPatient(String phone) async {
    final cleanPhone = phone.replaceAll(RegExp(r'[^0-9+]'), '');
    if (cleanPhone.isEmpty) return;
    final uri = Uri(scheme: 'tel', path: cleanPhone);
    try {
      final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!launched) {
        await launchUrl(uri);
      }
    } catch (_) {
      try {
        await launchUrl(uri);
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Could not open dial pad for $cleanPhone')),
          );
        }
      }
    }
  }

  void _openInvoice(Invoice inv) {
    final resolved = widget.storage.resolveInvoiceWithStoredData(inv);
    showDialog(
      context: context,
      builder: (_) => InvoiceReceiptDialog(invoice: resolved),
    );
  }

  bool _isPlaceholderInvId(String id) {
    final c = InvoiceReceiptDialog.cleanBillNo(id).toLowerCase();
    return c.isEmpty || c == 'sheet' || c == 'inv-sheet';
  }

  Invoice _enrichInvoiceWithPatient(Invoice inv, Patient p) {
    String op = inv.opNumber.isNotEmpty ? inv.opNumber : p.opNumber;
    String addr = inv.address.isNotEmpty ? inv.address : p.address;
    String name = inv.patientName.isNotEmpty ? inv.patientName : p.name;
    String phone = inv.phone.isNotEmpty ? inv.phone : p.phone;
    String doc = inv.doctor.isNotEmpty && !inv.doctor.contains('Attending') ? inv.doctor : p.doctor;
    String treatment = inv.treatment;
    double tCharge = inv.treatmentCharge;
    double consult = inv.consultationCharge;
    double xray = inv.xrayCharge;
    double pharm = inv.pharmacyCharge;
    double advPay = inv.advancePayment;
    double balRem = inv.balanceRemaining;
    List<CustomChargeItem> customs = List.from(inv.customCharges);

    // 1. Try matching with patient visits by non-placeholder invoice ID
    final cleanInvId = InvoiceReceiptDialog.cleanBillNo(inv.id).toLowerCase();
    VisitRecord? matchedVisit;
    if (!_isPlaceholderInvId(inv.id)) {
      for (final v in p.visits) {
        if (_isPlaceholderInvId(v.invoiceId)) continue;
        final cId = InvoiceReceiptDialog.cleanBillNo(v.invoiceId).toLowerCase();
        if (cId == cleanInvId) {
          matchedVisit = v;
          break;
        }
      }
    }
    // Match by date AND amount if not matched by ID yet (handles same-day revisits accurately)
    if (matchedVisit == null) {
      final invYmd = ApiService.normalizeYmd(inv.date);
      for (final v in p.visits) {
        final vYmd = ApiService.normalizeYmd(v.date);
        if ((invYmd.isNotEmpty && vYmd.isNotEmpty && invYmd == vYmd) ||
            (v.date.isNotEmpty && (inv.date == v.date || inv.date.contains(v.date) || v.date.contains(inv.date)))) {
          if ((v.amount - inv.totalAmount).abs() < 1.0) {
            matchedVisit = v;
            break;
          }
        }
      }
    }
    if (matchedVisit == null && p.visits.length == 1 && (p.visits.first.amount - inv.totalAmount).abs() < 1.0) {
      matchedVisit = p.visits.first;
    }

    if (matchedVisit != null) {
      if (consult <= 0 && matchedVisit.consultationCharge > 0) {
        consult = matchedVisit.consultationCharge;
      }
      if (xray <= 0 && matchedVisit.xrayCharge > 0) {
        xray = matchedVisit.xrayCharge;
      }
      if (pharm <= 0 && matchedVisit.pharmacyCharge > 0) {
        pharm = matchedVisit.pharmacyCharge;
      }
      if (treatment.isEmpty && matchedVisit.treatmentText.isNotEmpty) {
        treatment = matchedVisit.treatmentText;
      }
      if (tCharge <= 0 && matchedVisit.treatmentCharge > 0) {
        tCharge = matchedVisit.treatmentCharge;
      }
      if (advPay <= 0 && matchedVisit.advancePayment > 0) {
        advPay = matchedVisit.advancePayment;
      }
      if (balRem <= 0 && matchedVisit.balanceRemaining > 0) {
        balRem = matchedVisit.balanceRemaining;
      }
      if (customs.isEmpty && matchedVisit.customCharges.isNotEmpty) {
        customs = List.from(matchedVisit.customCharges);
      }
    }

    if (treatment.isEmpty && inv.notes.isNotEmpty) {
      treatment = inv.notes;
    }

    final customSum = customs.fold<double>(0.0, (s, c) => s + c.amount);
    final otherKnown = consult + xray + pharm + customSum;

    if (otherKnown >= inv.totalAmount) {
      tCharge = 0.0;
    } else {
      tCharge = inv.totalAmount - otherKnown;
    }

    if (treatment.isEmpty && (tCharge > 0 || inv.totalAmount > otherKnown)) {
      treatment = 'Dental Treatment & Procedure';
    }

    final tNos = inv.treatmentNos > 0 ? inv.treatmentNos : 1;
    final tRate = inv.treatmentRate > 0 ? inv.treatmentRate : (tNos > 0 ? (tCharge / tNos) : tCharge);

    return widget.storage.resolveInvoiceWithStoredData(
      inv.copyWith(
        opNumber: op,
        address: addr,
        patientName: name,
        phone: phone,
        doctor: doc,
        treatment: treatment,
        treatmentCharge: tCharge,
        treatmentNos: tNos,
        treatmentRate: tRate,
        consultationCharge: consult,
        xrayCharge: xray,
        pharmacyCharge: pharm,
        advancePayment: advPay,
        balanceRemaining: balRem,
        customCharges: customs,
      ),
      patient: p,
    );
  }

  List<Invoice> _getInvoicesForPatient(Patient p) {
    final visitInvoiceIds = p.visits
        .where((v) => !_isPlaceholderInvId(v.invoiceId))
        .map((v) => InvoiceReceiptDialog.cleanBillNo(v.invoiceId).toLowerCase())
        .toSet();
    final pOpKey = ApiService.normalizeOpKey(p.opNumber);

    final list = <Invoice>[];
    final seenIds = <String>{};

    for (final rawInv in widget.storage.invoices) {
      final invOpKey = ApiService.normalizeOpKey(rawInv.opNumber);
      if (pOpKey.length >= 2 && invOpKey.length >= 2 && pOpKey != invOpKey) {
        continue;
      }
      final cleanInvId = InvoiceReceiptDialog.cleanBillNo(rawInv.id).toLowerCase();
      final idMatch = !_isPlaceholderInvId(rawInv.id) && visitInvoiceIds.contains(cleanInvId);
      final identityMatch = ApiService.samePatientIdentity(
        p,
        name: rawInv.patientName,
        phone: rawInv.phone,
        opNumber: rawInv.opNumber,
      );
      if (idMatch || identityMatch) {
        final enriched = _enrichInvoiceWithPatient(rawInv, p);
        final lineSum = enriched.consultationCharge +
            enriched.xrayCharge +
            enriched.pharmacyCharge +
            enriched.treatmentCharge +
            enriched.customCharges.fold<double>(0.0, (s, c) => s + c.amount);
        final effectiveAmt = enriched.totalAmount > 0 ? enriched.totalAmount : lineSum;
        if (effectiveAmt <= 0) continue;

        final fixedInv = enriched.totalAmount > 0 ? enriched : enriched.copyWith(totalAmount: lineSum);
        if (!_isPlaceholderInvId(fixedInv.id)) {
          if (seenIds.contains(cleanInvId)) continue;
          seenIds.add(cleanInvId);
        } else {
          final dupByDateAmt = list.any((x) =>
              x.date == fixedInv.date && (x.totalAmount - fixedInv.totalAmount).abs() < 1.0);
          if (dupByDateAmt) continue;
        }
        list.add(fixedInv);
      }
    }

    // Ensure every billed visit (registration and revisit) is always represented in the invoice list without ₹0 ghosts
    for (int vIdx = 0; vIdx < p.visits.length; vIdx++) {
      final v = p.visits[vIdx];
      final vLineSum = v.consultationCharge +
          v.xrayCharge +
          v.pharmacyCharge +
          v.treatmentCharge +
          v.customCharges.fold<double>(0.0, (s, c) => s + c.amount);
      final vEffectiveAmt = v.amount > 0 ? v.amount : vLineSum;
      if (vEffectiveAmt <= 0) continue;

      final validVId = !_isPlaceholderInvId(v.invoiceId);
      final cleanVId = InvoiceReceiptDialog.cleanBillNo(v.invoiceId).toLowerCase();
      final alreadyInList = list.any((inv) {
        final cInv = InvoiceReceiptDialog.cleanBillNo(inv.id).toLowerCase();
        if (validVId && !_isPlaceholderInvId(inv.id)) {
          return cInv == cleanVId;
        }
        final dateSame = v.date.isNotEmpty && (inv.date == v.date || inv.date.contains(v.date) || v.date.contains(inv.date));
        final amtSame = (inv.totalAmount - vEffectiveAmt).abs() < 1.0;
        return dateSame && amtSame;
      });
      if (!alreadyInList) {
        final synInv = _findOrCreateInvoiceForVisit(
          p,
          v.amount > 0 ? v : v.copyWith(amount: vEffectiveAmt),
        );
        if (synInv.totalAmount > 0) {
          list.add(synInv);
        }
      }
    }

    // Sort descending by date first, then ID so latest invoice is always first
    list.sort((a, b) {
      final dCmp = b.date.compareTo(a.date);
      if (dCmp != 0) return dCmp;
      return b.id.compareTo(a.id);
    });
    return list;
  }

  Invoice _findOrCreateInvoiceForVisit(Patient p, VisitRecord v) {
    if (!_isPlaceholderInvId(v.invoiceId)) {
      final cleanVId = InvoiceReceiptDialog.cleanBillNo(v.invoiceId).toLowerCase();
      final found = widget.storage.invoices.where((i) {
        if (_isPlaceholderInvId(i.id)) return false;
        final cleanIId = InvoiceReceiptDialog.cleanBillNo(i.id).toLowerCase();
        return cleanIId == cleanVId || i.id.toLowerCase() == v.invoiceId.toLowerCase();
      });
      if (found.isNotEmpty) {
        return widget.storage.resolveInvoiceWithStoredData(_enrichInvoiceWithPatient(found.first, p), patient: p);
      }
    }

    final match = widget.storage.invoices.where((i) {
      if (!ApiService.samePatientIdentity(p, name: i.patientName, phone: i.phone, opNumber: i.opNumber)) {
        return false;
      }
      final dateMatch = v.date.isNotEmpty && (i.date == v.date || i.date.contains(v.date) || v.date.contains(i.date));
      final amtMatch = (i.totalAmount - v.amount).abs() < 1.0;
      return dateMatch && amtMatch;
    });
    if (match.isNotEmpty) {
      return widget.storage.resolveInvoiceWithStoredData(_enrichInvoiceWithPatient(match.first, p), patient: p);
    }

    final treatmentText = v.treatmentText.isNotEmpty ? v.treatmentText : 'Dental Treatment & Procedure';
    final vConsult = v.consultationCharge;
    final vXray = v.xrayCharge;
    final vPharm = v.pharmacyCharge;
    final vCustoms = v.customCharges;
    final customSum = vCustoms.fold<double>(0.0, (s, c) => s + c.amount);
    final other = vConsult + vXray + vPharm + customSum;
    final tCharge = other >= v.amount ? 0.0 : (v.amount - other);

    return widget.storage.resolveInvoiceWithStoredData(Invoice(
      id: !_isPlaceholderInvId(v.invoiceId)
          ? v.invoiceId
          : StorageService.unnumberedInvoiceId(p, v),
      patientName: p.name,
      phone: p.phone,
      doctor: v.doctor.isNotEmpty ? v.doctor : p.doctor,
      date: v.date,
      consultationCharge: vConsult,
      treatmentCharge: tCharge,
      treatment: treatmentText,
      treatmentNos: 1,
      treatmentRate: tCharge,
      xrayCharge: vXray,
      pharmacyCharge: vPharm,
      customCharges: vCustoms,
      totalAmount: v.amount,
      advancePayment: v.advancePayment,
      balanceRemaining: v.balanceRemaining,
      paymentMode: v.paymentMode.isNotEmpty ? v.paymentMode : 'Cash',
      notes: v.notes,
      address: p.address,
      opNumber: p.opNumber,
    ), patient: p);
  }

  void _showInvoiceSelectorSheet(Patient patient, List<Invoice> invoices) {
    final currency = NumberFormat.currency(locale: 'en_IN', symbol: '₹');

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.65,
          minChildSize: 0.4,
          maxChildSize: 0.92,
          expand: false,
          builder: (_, scrollController) {
            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              child: ListView(
                controller: scrollController,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.grey.shade300,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              patient.name,
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF0F172A),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Invoices & Receipts (${invoices.length} Available)',
                              style: const TextStyle(
                                fontSize: 13,
                                color: Color(0xFF64748B),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (patient.opNumber.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: AppTheme.primarySubtle,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            patient.opNumber,
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                              color: AppTheme.primaryDark,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const Divider(height: 24),
                  ...invoices.asMap().entries.map((entry) {
                    final idx = entry.key;
                    final inv = entry.value;
                    final isReg = (idx == invoices.length - 1);
                    return Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.03),
                            blurRadius: 4,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Wrap(
                                  spacing: 8,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: isReg ? const Color(0xFFE0F2FE) : const Color(0xFFF0FDF4),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        isReg ? '📋 Registration Invoice' : '🔄 Revisit Invoice',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: isReg ? const Color(0xFF0369A1) : const Color(0xFF15803D),
                                        ),
                                      ),
                                    ),
                                    Text(
                                      InvoiceReceiptDialog.cleanBillNo(inv.id),
                                      style: const TextStyle(
                                        fontFamily: 'monospace',
                                        fontWeight: FontWeight.w700,
                                        fontSize: 12,
                                        color: AppTheme.primaryDark,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                currency.format(inv.totalAmount),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 15,
                                  color: AppTheme.primaryTeal,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Date: ${inv.date} • ${inv.doctor}',
                            style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                          ),
                          if (inv.treatment.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              'Treatment: ${inv.treatment}',
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppTheme.primaryTeal),
                            ),
                          ],
                          if (inv.customCharges.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              'Extra: ${inv.customCharges.map((c) => "${c.title}: ₹${c.amount.toStringAsFixed(0)}").join(", ")}',
                              style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                            ),
                          ],
                          if (inv.advancePayment > 0 || inv.balanceRemaining > 0) ...[
                            const SizedBox(height: 3),
                            Text(
                              'Advance: ${currency.format(inv.advancePayment)} • Balance: ${currency.format(inv.balanceRemaining)}',
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFFB45309)),
                            ),
                          ],
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: ElevatedButton.icon(
                                  onPressed: () {
                                    Navigator.pop(ctx);
                                    _openInvoice(inv);
                                  },
                                  icon: const Icon(Icons.receipt_long, size: 14),
                                  label: const Text('Show Invoice'),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: AppTheme.primaryTeal,
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(vertical: 8),
                                    textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              OutlinedButton.icon(
                                onPressed: () => InvoiceReceiptDialog.downloadInvoiceFile(context, inv),
                                icon: const Icon(Icons.download, size: 14),
                                label: const Text('Download'),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: AppTheme.primaryDark,
                                  side: const BorderSide(color: Color(0xFFCBD5E1)),
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                  textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  }),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _showPatientDetailsModal(Patient patient) {
    final currency = NumberFormat.currency(locale: 'en_IN', symbol: '₹');

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => DraggableScrollableSheet(
        initialChildSize: 0.85,
        maxChildSize: 0.95,
        minChildSize: 0.5,
        expand: false,
        builder: (_, scrollController) => SingleChildScrollView(
          controller: scrollController,
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Top Bar with Close
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppTheme.primarySubtle,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      patient.opNumber.isNotEmpty ? 'OP: ${patient.opNumber}' : patient.id,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontWeight: FontWeight.w700,
                        color: AppTheme.primaryDark,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // Patient Avatar & Name
              Row(
                children: [
                  CircleAvatar(
                    radius: 28,
                    backgroundColor: AppTheme.primaryTeal,
                    child: Text(
                      patient.name.isNotEmpty ? patient.name[0].toUpperCase() : 'P',
                      style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700, color: Colors.white),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          patient.name,
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${patient.age > 0 ? '${patient.age} yrs • ' : ''}${patient.gender} • Registered ${patient.registrationDate}',
                          style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),

              // Contact & Fast Action Buttons
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _callPatient(patient.phone),
                      icon: const Icon(Icons.phone, size: 15),
                      label: Text(patient.phone, style: const TextStyle(fontSize: 12)),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        if (widget.onSelectPatientForRevisit != null) {
                          widget.onSelectPatientForRevisit!(patient);
                        }
                      },
                      icon: const Icon(Icons.refresh_rounded, size: 15),
                      label: const Text('Revisit', style: TextStyle(fontSize: 12)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.primaryTeal,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        if (widget.onBookAppointment != null) {
                          widget.onBookAppointment!(patient);
                        }
                      },
                      icon: const Icon(Icons.calendar_today, size: 15),
                      label: const Text('Book', style: TextStyle(fontSize: 12)),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),

              // Medical Profile Card
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Column(
                  children: [
                    _metaRow('OP Number', patient.opNumber.isNotEmpty ? patient.opNumber : 'N/A'),
                    const Divider(height: 16, color: Color(0xFFE2E8F0)),
                    _metaRow('Attending Doctor', patient.doctor),
                    const Divider(height: 16, color: Color(0xFFE2E8F0)),
                    _metaRow(
                      'Medical Conditions',
                      patient.medicalHistory.isNotEmpty ? patient.medicalHistory : 'None',
                    ),
                    const Divider(height: 16, color: Color(0xFFE2E8F0)),
                    _metaRow(
                      'Drug Allergies',
                      patient.drugAllergies.isNotEmpty ? patient.drugAllergies : 'None',
                      isAlert: ApiService.hasMedicalText(patient.drugAllergies),
                    ),
                    const Divider(height: 16, color: Color(0xFFE2E8F0)),
                    _metaRow('Dental Complaint', patient.diseaseHistory),
                    if (patient.address.isNotEmpty) ...[
                      const Divider(height: 16, color: Color(0xFFE2E8F0)),
                      _metaRow('Address', patient.address),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // Stats Row (Visits & Billed)
              Row(
                children: [
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Total Visits', style: TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                          const SizedBox(height: 4),
                          Text(
                            '${patient.totalVisits}',
                            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Lifetime Billed', style: TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                          const SizedBox(height: 4),
                          Text(
                            currency.format(patient.totalBilled),
                            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: AppTheme.primaryTeal),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),

              // Saved Invoices & Bills Section
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    '🧾 Saved Invoices & Bills',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Color(0xFF0F172A)),
                  ),
                  Text(
                    '${_getInvoicesForPatient(patient).length} recorded',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppTheme.primaryTeal),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              Builder(
                builder: (context) {
                  final invoices = _getInvoicesForPatient(patient);
                  if (invoices.isEmpty) {
                    return Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.info_outline, size: 16, color: Color(0xFF64748B)),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              patient.visits.isNotEmpty
                                  ? 'No separate invoice saved yet. Invoices can be viewed from visits below.'
                                  : 'No billing invoices recorded yet for this patient profile.',
                              style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                            ),
                          ),
                        ],
                      ),
                    );
                  }

                  return ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: invoices.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (_, idx) {
                      final inv = invoices[idx];
                      final isReg = (idx == invoices.length - 1);
                      return Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: isReg ? const Color(0xFFE0F2FE) : const Color(0xFFF0FDF4),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: Text(
                                        isReg ? '📋 Registration' : '🔄 Revisit',
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700,
                                          color: isReg ? const Color(0xFF0369A1) : const Color(0xFF15803D),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: AppTheme.primarySubtle,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        inv.id,
                                        style: const TextStyle(
                                          fontFamily: 'monospace',
                                          fontWeight: FontWeight.w700,
                                          fontSize: 11,
                                          color: AppTheme.primaryDark,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                Text(
                                  currency.format(inv.totalAmount),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 14,
                                    color: AppTheme.primaryTeal,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Date: ${inv.date} • ${inv.doctor} • ${inv.balanceRemaining > 0 ? 'Balance due' : 'Paid'} (${inv.paymentMode})',
                              style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                            ),
                            if (inv.treatment.isNotEmpty) ...[
                              const SizedBox(height: 3),
                              Text(
                                'Treatment: ${inv.treatment}',
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppTheme.primaryTeal),
                              ),
                            ],
                            if (inv.customCharges.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                'Extra: ${inv.customCharges.map((c) => "${c.title}: ₹${c.amount.toStringAsFixed(0)}").join(", ")}',
                                style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                              ),
                            ],
                            if (inv.notes.isNotEmpty) ...[
                              const SizedBox(height: 3),
                              Text(
                                inv.notes,
                                style: const TextStyle(fontSize: 12, color: Color(0xFF334155)),
                              ),
                            ],
                            if (inv.advancePayment > 0 || inv.balanceRemaining > 0) ...[
                              const SizedBox(height: 3),
                              Text(
                                'Advance: ${currency.format(inv.advancePayment)} • Balance: ${currency.format(inv.balanceRemaining)}',
                                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFFB45309)),
                              ),
                            ],
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                ElevatedButton.icon(
                                  onPressed: () => _openInvoice(inv),
                                  icon: const Icon(Icons.receipt_long, size: 14),
                                  label: const Text('Show Invoice'),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: AppTheme.primaryTeal,
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                    textStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                    minimumSize: Size.zero,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                OutlinedButton.icon(
                                  onPressed: () => InvoiceReceiptDialog.downloadInvoiceFile(context, inv),
                                  icon: const Icon(Icons.download, size: 14),
                                  label: const Text('Download Invoice'),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: AppTheme.primaryDark,
                                    side: const BorderSide(color: Color(0xFFCBD5E1)),
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                    textStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                    minimumSize: Size.zero,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
                    },
                  );
                },
              ),
              const SizedBox(height: 20),

              // Past Visits Timeline
              const Text(
                'Clinical Visit History',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Color(0xFF0F172A)),
              ),
              const SizedBox(height: 10),

              if (patient.visits.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Text('No recorded previous visits.', style: TextStyle(color: Color(0xFF94A3B8))),
                )
              else
                ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: patient.visits.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (_, idx) {
                    final visit = patient.visits[idx];
                    return Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: const BoxDecoration(
                              color: AppTheme.primarySubtle,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.check, size: 14, color: AppTheme.primaryTeal),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Row(
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: (idx == patient.visits.length - 1) ? const Color(0xFFE0F2FE) : const Color(0xFFF0FDF4),
                                            borderRadius: BorderRadius.circular(4),
                                          ),
                                          child: Text(
                                            (idx == patient.visits.length - 1) ? '📋 Registration Visit' : '🔄 Revisit',
                                            style: TextStyle(
                                              fontSize: 10,
                                              fontWeight: FontWeight.w700,
                                              color: (idx == patient.visits.length - 1) ? const Color(0xFF0369A1) : const Color(0xFF15803D),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        Text(
                                          visit.date,
                                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                                        ),
                                      ],
                                    ),
                                    Text(
                                      currency.format(visit.amount),
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 13,
                                        color: AppTheme.primaryTeal,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  visit.notes,
                                  style: const TextStyle(fontSize: 12, color: Color(0xFF475569)),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  visit.invoiceId.trim().isNotEmpty
                                      ? 'By ${visit.doctor} • Inv #${visit.invoiceId}'
                                      : 'By ${visit.doctor} • Status: ${visit.status}',
                                  style: const TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
                                ),
                                if (visit.advancePayment > 0 || visit.balanceRemaining > 0) ...[
                                  const SizedBox(height: 3),
                                  Text(
                                    'Advance: ${currency.format(visit.advancePayment)} • Balance: ${currency.format(visit.balanceRemaining)}',
                                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFFB45309)),
                                  ),
                                ],
                                const SizedBox(height: 8),
                                if (visit.invoiceId.trim().isNotEmpty || visit.amount > 0)
                                  Row(
                                    children: [
                                      ElevatedButton.icon(
                                        onPressed: () {
                                          final inv = _findOrCreateInvoiceForVisit(patient, visit);
                                          _openInvoice(inv);
                                        },
                                        icon: const Icon(Icons.receipt_long, size: 14),
                                        label: const Text('Show Invoice'),
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: AppTheme.primaryTeal,
                                          foregroundColor: Colors.white,
                                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                          textStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                          minimumSize: Size.zero,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      OutlinedButton.icon(
                                        onPressed: () {
                                          final inv = _findOrCreateInvoiceForVisit(patient, visit);
                                          InvoiceReceiptDialog.downloadInvoiceFile(context, inv);
                                        },
                                        icon: const Icon(Icons.download, size: 14),
                                        label: const Text('Download Invoice'),
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor: AppTheme.primaryDark,
                                          side: const BorderSide(color: Color(0xFFCBD5E1)),
                                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                          textStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                          minimumSize: Size.zero,
                                        ),
                                      ),
                                    ],
                                  )
                                else
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: visit.status.toLowerCase() == 'removed'
                                          ? const Color(0xFFE2E8F0)
                                          : (visit.status.toLowerCase() == 'completed'
                                              ? const Color(0xFFDCFCE7)
                                              : const Color(0xFFFEF3C7)),
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Text(
                                      visit.status.toLowerCase() == 'removed'
                                          ? 'Removed from Doctor Queue'
                                          : (visit.status.toLowerCase() == 'completed'
                                              ? '✅ Completed'
                                              : '⏳ ${visit.status} (Awaiting Doctor Treatment / Billing)'),
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: visit.status.toLowerCase() == 'removed'
                                            ? const Color(0xFF475569)
                                            : (visit.status.toLowerCase() == 'completed'
                                                ? const Color(0xFF15803D)
                                                : const Color(0xFFB45309)),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _metaRow(String label, String value, {bool isAlert = false}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: const TextStyle(fontSize: 12, color: Color(0xFF64748B))),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: isAlert ? const Color(0xFFDC2626) : const Color(0xFF0F172A),
            ),
          ),
        ),
      ],
    );
  }

  void _openImportPatientsSheet() {
    final textCtrl = TextEditingController();
    final urlCtrl = TextEditingController();
    List<Map<String, dynamic>> previewList = [];
    bool isImporting = false;
    bool isFetchingUrl = false;
    String? statusMsg;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          void refreshPreview() {
            setModalState(() {
              final parsed = ApiService.parsePatientsImportText(textCtrl.text);
              bool badPhone(Map<String, dynamic> p) =>
                  p['phone'].toString().isNotEmpty && ApiService.normalizePhone(p['phone'].toString()).isEmpty;
              final skipped = parsed.where(badPhone).toList();
              previewList = [
                for (final p in parsed)
                  if (!badPhone(p)) {...p, 'phone': ApiService.normalizePhone(p['phone'].toString())},
              ];
              statusMsg = skipped.isEmpty
                  ? null
                  : '${skipped.length} row(s) will be skipped because the phone number is not valid: '
                      '${skipped.take(4).map((p) => p['fullName'].toString().isNotEmpty ? p['fullName'] : p['phone']).join(', ')}'
                      '${skipped.length > 4 ? ' ...' : ''}';
            });
          }

          return Padding(
            padding: EdgeInsets.only(
              top: 18,
              left: 18,
              right: 18,
              bottom: MediaQuery.of(ctx).viewInsets.bottom + 18,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        '📥 Import Patients',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
                      ),
                      IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(ctx)),
                    ],
                  ),
                  const Text(
                    'Paste CSV or JSON rows (OP Number, Full Name, Phone, Address, Age, Gender, Doctor, Medical History, Drug Allergies, Chief Complaint) or fetch a CSV link.',
                    style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: urlCtrl,
                          decoration: const InputDecoration(
                            labelText: 'CSV URL (Optional)',
                            hintText: 'https://.../patients.csv',
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: isFetchingUrl
                            ? null
                            : () async {
                                final u = urlCtrl.text.trim();
                                if (u.isEmpty) return;
                                setModalState(() => isFetchingUrl = true);
                                try {
                                  final r = await http.get(Uri.parse(u)).timeout(const Duration(seconds: 12));
                                  if (r.statusCode == 200) {
                                    textCtrl.text = r.body;
                                    refreshPreview();
                                  } else {
                                    setModalState(() => statusMsg = 'Failed to load URL (HTTP ${r.statusCode}).');
                                  }
                                } catch (e) {
                                  setModalState(() => statusMsg = 'Could not fetch CSV URL.');
                                } finally {
                                  setModalState(() => isFetchingUrl = false);
                                }
                              },
                        child: Text(isFetchingUrl ? '...' : 'Fetch'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      OutlinedButton.icon(
                        onPressed: () async {
                          final data = await Clipboard.getData(Clipboard.kTextPlain);
                          if (data?.text != null) {
                            textCtrl.text = data!.text!;
                            refreshPreview();
                          }
                        },
                        icon: const Icon(Icons.content_paste, size: 15),
                        label: const Text('Paste Clipboard', style: TextStyle(fontSize: 12)),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        onPressed: () {
                          textCtrl.text =
                              'OP Number,Full Name,Phone,Address,Age,Gender,Doctor Consulted,Medical History,Drug Allergies,Chief Complaint\n'
                              'OP-2612-101,Asha Nair,9876501234,"Thrissur, Kerala",32,Female,Dr. Jeswin Jose BDS,Diabetes,Penicillin,Tooth pain\n'
                              ',Rahul Menon,9847001122,"Valakkavu, Thrissur",40,Male,Dr. Jeswin Jose BDS,,,';
                          refreshPreview();
                        },
                        icon: const Icon(Icons.description_outlined, size: 15),
                        label: const Text('Sample CSV', style: TextStyle(fontSize: 12)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: textCtrl,
                    maxLines: 6,
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5),
                    decoration: const InputDecoration(
                      labelText: 'CSV or JSON Patient Data',
                      alignLabelWithHint: true,
                      hintText: 'OP Number,Full Name,Phone,Address,Age,Gender,Doctor',
                    ),
                    onChanged: (_) => refreshPreview(),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: previewList.isNotEmpty ? const Color(0xFFF0FDF4) : const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: previewList.isNotEmpty ? const Color(0xFF10B981) : const Color(0xFFE2E8F0),
                      ),
                    ),
                    child: Text(
                      statusMsg ??
                          (previewList.isNotEmpty
                              ? '✓ Ready to import ${previewList.length} patient(s)'
                              : 'Enter or paste CSV/JSON patient rows to preview.'),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: previewList.isNotEmpty ? const Color(0xFF166534) : const Color(0xFF475569),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  ElevatedButton.icon(
                    onPressed: (isImporting || previewList.isEmpty)
                        ? null
                        : () async {
                            setModalState(() => isImporting = true);
                            final res = await ApiService.importPatientsOnline(previewList);
                            if (res['status'] == 'success') {
                              await widget.storage.syncWithCloud();
                              if (!ctx.mounted) return;
                              Navigator.pop(ctx);
                              if (!mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(res['message']?.toString() ?? 'Imported ${previewList.length} patient(s).'),
                                  backgroundColor: AppTheme.primaryTeal,
                                ),
                              );
                            } else {
                              setModalState(() {
                                isImporting = false;
                                statusMsg = res['message']?.toString() ?? 'Import failed.';
                              });
                            }
                          },
                    icon: isImporting
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : const Icon(Icons.cloud_upload_outlined, size: 18),
                    label: Text(isImporting ? 'Importing to Google Sheet...' : 'Import & Sync to Sheet'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.primaryTeal,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.storage,
      builder: (context, _) {
        final allPatients = widget.storage.patients;
        final query = _searchController.text.trim().toLowerCase();
        final qDigits = query.replaceAll(RegExp(r'\D'), '');

        final filtered = allPatients.where((p) {
          final pDigits = p.phone.replaceAll(RegExp(r'\D'), '');
          final matchesQuery = query.isEmpty ||
              p.name.toLowerCase().contains(query) ||
              p.phone.contains(query) ||
              (qDigits.length >= 3 && pDigits.contains(qDigits)) ||
              ApiService.matchesOpQuery(p.opNumber, query) ||
              p.visits.any((v) => ApiService.matchesOpQuery(v.invoiceId, query)) ||
              p.doctor.toLowerCase().contains(query) ||
              p.diseaseHistory.toLowerCase().contains(query) ||
              p.medicalHistory.toLowerCase().contains(query) ||
              p.drugAllergies.toLowerCase().contains(query) ||
              p.address.toLowerCase().contains(query);

          if (!matchesQuery) return false;

          if (_activeFilter == 'male') return p.gender.toLowerCase() == 'male';
          if (_activeFilter == 'female') return p.gender.toLowerCase() == 'female';
          if (_activeFilter == 'revisit') return p.totalVisits > 1;

          return true;
        }).toList()
          ..sort((a, b) {
            String keyFor(Patient p) {
              String best = ApiService.sortableTimestamp(p.registrationDate);
              for (final v in p.visits) {
                final vk = ApiService.sortableTimestamp(
                    v.timestamp.isNotEmpty ? v.timestamp : (v.appointmentDate.isNotEmpty ? v.appointmentDate : v.date));
                if (vk.compareTo(best) > 0) best = vk;
              }
              return best;
            }
            return keyFor(b).compareTo(keyFor(a));
          });

        final totalVisits = allPatients.fold<int>(0, (sum, p) => sum + p.totalVisits);

        return Scaffold(
          appBar: AppBar(
            title: const Text('Registered Patients Directory'),
            actions: [
              TextButton.icon(
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => AdvanceBalanceScreen(storage: widget.storage)),
                  );
                },
                icon: const Icon(Icons.account_balance_wallet_outlined, size: 17, color: AppTheme.primaryTeal),
                label: const Text(
                  'Advances',
                  style: TextStyle(fontWeight: FontWeight.w700, color: AppTheme.primaryTeal),
                ),
              ),
              TextButton.icon(
                onPressed: _openImportPatientsSheet,
                icon: const Icon(Icons.file_upload_outlined, size: 18, color: AppTheme.primaryTeal),
                label: const Text(
                  'Import',
                  style: TextStyle(fontWeight: FontWeight.w700, color: AppTheme.primaryTeal),
                ),
              ),
            ],
          ),
          body: Column(
            children: [
              // Top Stats Banner
              Container(
                color: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(
                  children: [
                    _headerPill('👥 ${allPatients.length} Patients', const Color(0xFF0F766E)),
                    const SizedBox(width: 8),
                    _headerPill('🩺 $totalVisits Total Visits', const Color(0xFF0284C7)),
                  ],
                ),
              ),
              const Divider(height: 1, color: Color(0xFFE2E8F0)),

              // Search Bar & Filter Pills
              Container(
                color: Colors.white,
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Column(
                  children: [
                    TextField(
                      controller: _searchController,
                      decoration: InputDecoration(
                        hintText: 'Search patients by name, phone or OP #...',
                        prefixIcon: const Icon(Icons.search, size: 20),
                        suffixIcon: _searchController.text.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear, size: 18),
                                onPressed: () {
                                  _searchController.clear();
                                  setState(() {});
                                },
                              )
                            : null,
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: 10),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          _filterChip('All', 'all'),
                          const SizedBox(width: 8),
                          _filterChip('Revisit Patients', 'revisit'),
                          const SizedBox(width: 8),
                          _filterChip('Male', 'male'),
                          const SizedBox(width: 8),
                          _filterChip('Female', 'female'),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: Color(0xFFE2E8F0)),

              // Patients List
              Expanded(
                child: filtered.isEmpty
                    ? RefreshIndicator(
                        onRefresh: () => widget.storage.syncWithCloud(),
                        child: const SingleChildScrollView(
                          physics: AlwaysScrollableScrollPhysics(),
                          child: SizedBox(
                            height: 350,
                            child: EmptyStateView(
                              icon: Icons.person_search_outlined,
                              title: 'No Patients Match',
                              message: 'Try adjusting your search query or filter criteria.',
                            ),
                          ),
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: () => widget.storage.syncWithCloud(),
                        child: ListView.separated(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.all(16),
                          itemCount: filtered.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 12),
                          itemBuilder: (context, index) {
                          final p = filtered[index];

                          return Card(
                            child: InkWell(
                              onTap: () => _showPatientDetailsModal(p),
                              borderRadius: BorderRadius.circular(16),
                              child: Padding(
                                padding: const EdgeInsets.all(16),
                                child: Column(
                                  children: [
                                    Row(
                                      children: [
                                        CircleAvatar(
                                          radius: 24,
                                          backgroundColor: AppTheme.primarySubtle,
                                          child: Text(
                                            p.name.isNotEmpty ? p.name[0].toUpperCase() : 'P',
                                            style: const TextStyle(
                                              fontSize: 18,
                                              fontWeight: FontWeight.w700,
                                              color: AppTheme.primaryDark,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 14),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Row(
                                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                                children: [
                                                  Expanded(
                                                    child: Text(
                                                      p.name,
                                                      style: const TextStyle(
                                                        fontSize: 15,
                                                        fontWeight: FontWeight.w700,
                                                        color: Color(0xFF0F172A),
                                                      ),
                                                    ),
                                                  ),
                                                  Text(
                                                    p.opNumber,
                                                    style: const TextStyle(
                                                      fontFamily: 'monospace',
                                                      fontSize: 11,
                                                      fontWeight: FontWeight.w700,
                                                      color: Color(0xFF64748B),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                              const SizedBox(height: 4),
                                              Text(
                                                '${p.phone} • ${p.age > 0 ? '${p.age}y • ' : ''}${p.gender}',
                                                style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                                              ),
                                              const SizedBox(height: 6),
                                              Row(
                                                children: [
                                                  Container(
                                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                                    decoration: BoxDecoration(
                                                      color: const Color(0xFFF1F5F9),
                                                      borderRadius: BorderRadius.circular(6),
                                                    ),
                                                    child: Text(
                                                      '${p.totalVisits} ${p.totalVisits == 1 ? 'visit' : 'visits'}',
                                                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF334155)),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        IconButton(
                                          icon: const Icon(Icons.phone_outlined, size: 20, color: AppTheme.primaryTeal),
                                          tooltip: 'Call Patient',
                                          onPressed: () => _callPatient(p.phone),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 12),
                                    Builder(
                                      builder: (context) {
                                        final patientInvoices = _getInvoicesForPatient(p);
                                        return Row(
                                          children: [
                                            Expanded(
                                              child: ElevatedButton.icon(
                                                onPressed: () {
                                                  final billedVisits = p.visits
                                                      .where((v) => v.invoiceId.trim().isNotEmpty || v.amount > 0)
                                                      .toList();
                                                  if (patientInvoices.length == 1) {
                                                    _openInvoice(patientInvoices.first);
                                                  } else if (patientInvoices.length > 1) {
                                                    _showInvoiceSelectorSheet(p, patientInvoices);
                                                  } else if (billedVisits.length == 1) {
                                                    _openInvoice(_findOrCreateInvoiceForVisit(p, billedVisits.first));
                                                  } else if (billedVisits.length > 1) {
                                                    final visitInvs = billedVisits
                                                        .asMap()
                                                        .entries
                                                        .map((e) => _findOrCreateInvoiceForVisit(p, e.value))
                                                        .toList();
                                                    visitInvs.sort((a, b) {
                                                      final dCmp = b.date.compareTo(a.date);
                                                      return dCmp != 0 ? dCmp : b.id.compareTo(a.id);
                                                    });
                                                    _showInvoiceSelectorSheet(p, visitInvs);
                                                  } else {
                                                    ScaffoldMessenger.of(context).showSnackBar(
                                                      const SnackBar(
                                                        content: Text('No invoice generated yet (awaiting doctor billing).'),
                                                      ),
                                                    );
                                                    _showPatientDetailsModal(p);
                                                  }
                                                },
                                                icon: const Icon(Icons.receipt_long, size: 14),
                                                label: Text(
                                                  patientInvoices.length > 1
                                                      ? 'Show Invoices (${patientInvoices.length})'
                                                      : 'Show Invoice',
                                                ),
                                                style: ElevatedButton.styleFrom(
                                                  backgroundColor: AppTheme.primaryTeal,
                                                  foregroundColor: Colors.white,
                                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                                  textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            OutlinedButton.icon(
                                              onPressed: () => _showPatientDetailsModal(p),
                                              icon: const Icon(Icons.person_search_outlined, size: 14),
                                              label: const Text('View Record'),
                                              style: OutlinedButton.styleFrom(
                                                foregroundColor: AppTheme.primaryDark,
                                                side: const BorderSide(color: Color(0xFFCBD5E1)),
                                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                                textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                              ),
                                            ),
                                          ],
                                        );
                                      },
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _headerPill(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: color),
      ),
    );
  }

  Widget _filterChip(String label, String key) {
    final isSelected = _activeFilter == key;
    return ChoiceChip(
      label: Text(label),
      selected: isSelected,
      onSelected: (_) => setState(() => _activeFilter = key),
      selectedColor: AppTheme.primarySubtle,
      labelStyle: TextStyle(
        fontSize: 12,
        fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
        color: isSelected ? AppTheme.primaryDark : const Color(0xFF475569),
      ),
    );
  }
}
