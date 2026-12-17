import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/patient.dart';
import '../models/invoice.dart';
import '../models/appointment.dart';
import '../services/api_service.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';
import '../widgets/invoice_receipt_dialog.dart';
import '../widgets/empty_state_view.dart';
import 'advance_balance_screen.dart';

class SearchRecordsScreen extends StatefulWidget {
  final StorageService storage;
  final Function(Patient patient)? onBookAppointment;
  final Function(Patient patient)? onSelectPatientForRevisit;

  const SearchRecordsScreen({
    super.key,
    required this.storage,
    this.onBookAppointment,
    this.onSelectPatientForRevisit,
  });

  @override
  State<SearchRecordsScreen> createState() => _SearchRecordsScreenState();
}

class _SearchRecordsScreenState extends State<SearchRecordsScreen> {
  final _searchController = TextEditingController();
  String _activeFilter = 'all'; // 'all', 'patients', 'invoices', 'appointments'

  final List<String> _quickSuggestions = [
    'Sanju',
    'Gokul',
    'Manu',
    'RCT',
    'CROWN PFM',
    'POST & CORE',
    'SCALING',
    'CLEAR ALIGNERS',
    'DENTAL IMPLANTS',
  ];

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _callPhone(String phone) async {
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
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Cannot initiate call to $phone')),
        );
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
        if (!_isPlaceholderInvId(rawInv.id)) {
          if (seenIds.contains(cleanInvId)) continue;
          seenIds.add(cleanInvId);
        }
        list.add(_enrichInvoiceWithPatient(rawInv, p));
      }
    }

    // Ensure every visit (registration and revisit) with billing is always represented in the invoice list
    for (int vIdx = 0; vIdx < p.visits.length; vIdx++) {
      final v = p.visits[vIdx];
      final validVId = !_isPlaceholderInvId(v.invoiceId);
      final cleanVId = InvoiceReceiptDialog.cleanBillNo(v.invoiceId).toLowerCase();
      final alreadyInList = list.any((inv) {
        final cInv = InvoiceReceiptDialog.cleanBillNo(inv.id).toLowerCase();
        if (validVId && !_isPlaceholderInvId(inv.id)) {
          return cInv == cleanVId;
        }
        final dateSame = v.date.isNotEmpty && (inv.date == v.date || inv.date.contains(v.date) || v.date.contains(inv.date));
        final amtSame = (inv.totalAmount - v.amount).abs() < 1.0;
        return dateSame && amtSame;
      });
      if (!alreadyInList && (v.amount > 0 || validVId)) {
        final synInv = _findOrCreateInvoiceForVisit(p, v);
        list.add(synInv);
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
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Row(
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
                                  const SizedBox(width: 8),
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

  void _showPatientDetails(Patient patient) {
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
              // Top Bar with OP Number and Close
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
                      onPressed: () => _callPhone(patient.phone),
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
                                    Text(
                                      visit.date,
                                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                                    ),
                                    Text(
                                      currency.format(visit.amount),
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 13,
                                        color: AppTheme.primaryTeal,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Doctor: ${visit.doctor}',
                                  style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  visit.notes,
                                  style: const TextStyle(fontSize: 12, color: Color(0xFF334155)),
                                ),
                                if (visit.invoiceId.isNotEmpty) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    'Invoice: ${visit.invoiceId}',
                                    style: const TextStyle(fontFamily: 'monospace', fontSize: 11, color: Color(0xFF0F766E), fontWeight: FontWeight.w600),
                                  ),
                                ],
                                if (visit.advancePayment > 0 || visit.balanceRemaining > 0) ...[
                                  const SizedBox(height: 3),
                                  Text(
                                    'Advance: ${currency.format(visit.advancePayment)} • Balance: ${currency.format(visit.balanceRemaining)}',
                                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFFB45309)),
                                  ),
                                ],
                                const SizedBox(height: 8),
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

  void _showAppointmentActions(Appointment apt) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  apt.patientName,
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Color(0xFF0F172A)),
                ),
                IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(ctx)),
              ],
            ),
            Text(
              '${apt.timeSlot} • ${apt.date} • ${apt.doctor}',
              style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
            ),
            const SizedBox(height: 8),
            Text(
              'Reason: ${apt.reason}',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF1E293B)),
            ),
            const Divider(height: 24),
            ListTile(
              leading: const Icon(Icons.phone, color: AppTheme.primaryTeal),
              title: Text('Call Patient (${apt.phone})'),
              onTap: () {
                Navigator.pop(ctx);
                _callPhone(apt.phone);
              },
            ),
            ListTile(
              leading: const Icon(Icons.check_circle_outline, color: Color(0xFF16A34A)),
              title: const Text('Mark as Completed'),
              onTap: () async {
                await widget.storage.updateAppointmentStatus(apt.id, 'Completed');
                if (!ctx.mounted) return;
                Navigator.pop(ctx);
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Appointment marked as Completed')),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.cancel_outlined, color: Color(0xFFDC2626)),
              title: const Text('Cancel Appointment'),
              onTap: () async {
                await widget.storage.updateAppointmentStatus(apt.id, 'Cancelled');
                if (!ctx.mounted) return;
                Navigator.pop(ctx);
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Appointment cancelled')),
                );
              },
            ),
          ],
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

  @override
  Widget build(BuildContext context) {
    final currency = NumberFormat.currency(locale: 'en_IN', symbol: '₹');

    return AnimatedBuilder(
      animation: widget.storage,
      builder: (context, _) {
        final query = _searchController.text.trim().toLowerCase();
        final qDigits = query.replaceAll(RegExp(r'\D'), '');

        final allPatients = widget.storage.patients;
        final allInvoices = widget.storage.invoices;
        final allAppointments = widget.storage.appointments;

        // 1. Matched Patients
        final matchedPatients = allPatients.where((p) {
          if (query.isEmpty) return false;
          final pDigits = p.phone.replaceAll(RegExp(r'\D'), '');
          return p.name.toLowerCase().contains(query) ||
              p.phone.contains(query) ||
              (qDigits.length >= 3 && pDigits.contains(qDigits)) ||
              ApiService.matchesOpQuery(p.opNumber, query) ||
              p.visits.any((v) =>
                  ApiService.matchesOpQuery(v.invoiceId, query) || v.treatment.toLowerCase().contains(query)) ||
              p.doctor.toLowerCase().contains(query) ||
              p.diseaseHistory.toLowerCase().contains(query) ||
              p.medicalHistory.toLowerCase().contains(query) ||
              p.drugAllergies.toLowerCase().contains(query) ||
              p.address.toLowerCase().contains(query);
        }).toList();

        // 2. Matched Invoices (resolved so advance & balance are always populated)
        final matchedInvoices = allInvoices.where((inv) {
          if (query.isEmpty) return false;
          final invDigits = inv.phone.replaceAll(RegExp(r'\D'), '');
          final directMatch = inv.id.toLowerCase().contains(query) ||
              ApiService.matchesOpQuery(inv.opNumber, query) ||
              inv.patientName.toLowerCase().contains(query) ||
              inv.phone.contains(query) ||
              (qDigits.length >= 3 && invDigits.contains(qDigits)) ||
              inv.doctor.toLowerCase().contains(query) ||
              inv.paymentMode.toLowerCase().contains(query) ||
              inv.treatment.toLowerCase().contains(query) ||
              inv.notes.toLowerCase().contains(query);

          if (directMatch) return true;

          // Also match if linked patient matches by OP, phone+name, or identity
          return matchedPatients.any((p) =>
              ApiService.samePatientIdentity(p, name: inv.patientName, phone: inv.phone, opNumber: inv.opNumber));
        }).map((inv) => widget.storage.resolveInvoiceWithStoredData(inv)).toList();

        // 3. Matched Appointments
        final matchedAppointments = allAppointments.where((apt) {
          if (query.isEmpty) return false;
          final aptDigits = apt.phone.replaceAll(RegExp(r'\D'), '');
          final directMatch = apt.id.toLowerCase().contains(query) ||
              ApiService.matchesOpQuery(apt.opNumber, query) ||
              apt.patientName.toLowerCase().contains(query) ||
              apt.phone.contains(query) ||
              (qDigits.length >= 3 && aptDigits.contains(qDigits)) ||
              apt.doctor.toLowerCase().contains(query) ||
              apt.reason.toLowerCase().contains(query) ||
              apt.status.toLowerCase().contains(query) ||
              apt.notes.toLowerCase().contains(query) ||
              apt.date.contains(query);

          if (directMatch) return true;

          return matchedPatients.any((p) =>
              ApiService.samePatientIdentity(p, name: apt.patientName, phone: apt.phone));
        }).toList();

        final totalMatches = matchedPatients.length + matchedInvoices.length + matchedAppointments.length;

        return Scaffold(
          appBar: AppBar(
            title: const Text('Search Records & Invoices'),
            actions: [
              if (query.isNotEmpty)
                Center(
                  child: Container(
                    margin: const EdgeInsets.only(right: 14),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppTheme.primarySubtle,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      '$totalMatches Found',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppTheme.primaryDark),
                    ),
                  ),
                ),
            ],
          ),
          body: Column(
            children: [
              // Search Input Bar
              Container(
                color: Colors.white,
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Column(
                  children: [
                    TextField(
                      controller: _searchController,
                      decoration: InputDecoration(
                        hintText: 'Search Name, Phone, OP #, Invoice #, Doctor...',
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

                    // Filter Chips Bar
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          _filterChip('All Records', 'all', totalMatches),
                          const SizedBox(width: 8),
                          _filterChip('Patients', 'patients', matchedPatients.length),
                          const SizedBox(width: 8),
                          _filterChip('Invoices', 'invoices', matchedInvoices.length),
                          const SizedBox(width: 8),
                          _filterChip('Appointments', 'appointments', matchedAppointments.length),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: Color(0xFFE2E8F0)),

              // Main Body Content
              Expanded(
                child: query.isEmpty
                    ? _buildWelcomeGuide()
                    : totalMatches == 0
                        ? EmptyStateView(
                            icon: Icons.search_off_rounded,
                            title: 'No Matching Records Found',
                            message: 'No patient profiles, invoices, or clinical appointments matched "$query".',
                          )
                        : _buildSearchResults(
                            matchedPatients: matchedPatients,
                            matchedInvoices: matchedInvoices,
                            matchedAppointments: matchedAppointments,
                            currency: currency,
                          ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _filterChip(String label, String value, int count) {
    final isSelected = _activeFilter == value;
    final displayLabel = _searchController.text.isNotEmpty ? '$label ($count)' : label;

    return ChoiceChip(
      label: Text(displayLabel),
      selected: isSelected,
      onSelected: (_) => setState(() => _activeFilter = value),
      selectedColor: AppTheme.primarySubtle,
      labelStyle: TextStyle(
        fontSize: 12,
        fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
        color: isSelected ? AppTheme.primaryDark : const Color(0xFF475569),
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: isSelected ? AppTheme.primaryTeal : const Color(0xFFE2E8F0)),
      ),
    );
  }

  Widget _buildWelcomeGuide() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFE2E8F0)),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.02),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppTheme.primarySubtle,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(Icons.manage_search_rounded, color: AppTheme.primaryTeal, size: 26),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Lookup Clinical Records & Files',
                            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Color(0xFF0F172A)),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'Unified patient, billing & calendar search',
                            style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                const Text(
                  'Search across the entire dental database with any of the following:',
                  style: TextStyle(fontSize: 13, color: Color(0xFF334155), fontWeight: FontWeight.w500),
                ),
                const SizedBox(height: 10),
                _guideBullet('👤 Patient Name', 'Search by patient first or last name'),
                _guideBullet('📞 Phone Number', 'Enter 10-digit or partial mobile number'),
                _guideBullet('📋 OP Record Number', 'Search by clinical record number'),
                _guideBullet('🧾 Invoice Number', 'Search by invoice number (e.g. "INV-...")'),
                _guideBullet('🩺 Procedure / Complaint', 'e.g. "Root Canal", "Scaling", "Extraction"'),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // Quick Lookups
          const Text(
            '⚡ Quick Lookups',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Color(0xFF0F172A)),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => AdvanceBalanceScreen(storage: widget.storage)),
              );
            },
            icon: const Icon(Icons.account_balance_wallet_outlined, size: 18, color: AppTheme.primaryTeal),
            label: const Text('View All Advances & Balance Amounts'),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppTheme.primaryDark,
              side: const BorderSide(color: AppTheme.primaryTeal),
              padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 14),
            ),
          ),
          const SizedBox(height: 12),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _quickSuggestions.map((s) {
              return ActionChip(
                avatar: const Icon(Icons.arrow_outward_rounded, size: 14, color: AppTheme.primaryTeal),
                label: Text(s),
                labelStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF1E293B)),
                backgroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                  side: const BorderSide(color: Color(0xFFCBD5E1)),
                ),
                onPressed: () {
                  _searchController.text = s;
                  setState(() {});
                },
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _guideBullet(String title, String example) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('• ', style: TextStyle(fontWeight: FontWeight.bold, color: AppTheme.primaryTeal)),
          Expanded(
            child: RichText(
              text: TextSpan(
                style: const TextStyle(fontSize: 12, color: Color(0xFF475569)),
                children: [
                  TextSpan(text: '$title: ', style: const TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF1E293B))),
                  TextSpan(text: example, style: const TextStyle(fontStyle: FontStyle.italic)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchResults({
    required List<Patient> matchedPatients,
    required List<Invoice> matchedInvoices,
    required List<Appointment> matchedAppointments,
    required NumberFormat currency,
  }) {
    final showPatients = (_activeFilter == 'all' || _activeFilter == 'patients') && matchedPatients.isNotEmpty;
    final showInvoices = (_activeFilter == 'all' || _activeFilter == 'invoices') && matchedInvoices.isNotEmpty;
    final showAppointments = (_activeFilter == 'all' || _activeFilter == 'appointments') && matchedAppointments.isNotEmpty;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // 1. Patients Section
        if (showPatients) ...[
          _sectionHeader('👥 Patient Records (${matchedPatients.length})', AppTheme.primaryTeal),
          const SizedBox(height: 8),
          ...matchedPatients.map((p) => _buildPatientCard(p, currency)),
          const SizedBox(height: 16),
        ],

        // 2. Invoices Section
        if (showInvoices) ...[
          _sectionHeader('🧾 Official Invoices (${matchedInvoices.length})', const Color(0xFF0284C7)),
          const SizedBox(height: 8),
          ...matchedInvoices.map((inv) => _buildInvoiceCard(inv, currency)),
          const SizedBox(height: 16),
        ],

        // 3. Appointments Section
        if (showAppointments) ...[
          _sectionHeader('📅 Clinical Appointments (${matchedAppointments.length})', const Color(0xFF8B5CF6)),
          const SizedBox(height: 8),
          ...matchedAppointments.map((apt) => _buildAppointmentCard(apt)),
          const SizedBox(height: 16),
        ],
      ],
    );
  }

  Widget _sectionHeader(String title, Color color) {
    return Row(
      children: [
        Container(
          width: 4,
          height: 16,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          title,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w800,
            color: color,
            letterSpacing: -0.2,
          ),
        ),
      ],
    );
  }

  Widget _buildPatientCard(Patient p, NumberFormat currency) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        onTap: () => _showPatientDetails(p),
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 22,
                    backgroundColor: AppTheme.primarySubtle,
                    child: Text(
                      p.name.isNotEmpty ? p.name[0].toUpperCase() : 'P',
                      style: const TextStyle(fontWeight: FontWeight.w800, color: AppTheme.primaryDark, fontSize: 18),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                p.name,
                                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Color(0xFF0F172A)),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (p.opNumber.isNotEmpty) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: AppTheme.primarySubtle,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  p.opNumber,
                                  style: const TextStyle(fontFamily: 'monospace', fontSize: 10, fontWeight: FontWeight.w700, color: AppTheme.primaryDark),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${p.age > 0 ? '${p.age} yrs • ' : ''}${p.gender} • ${p.phone}',
                          style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.phone_outlined, color: AppTheme.primaryTeal, size: 20),
                    onPressed: () => _callPhone(p.phone),
                    tooltip: 'Call Patient',
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.medical_services_outlined, size: 14, color: Color(0xFF64748B)),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        p.diseaseHistory.isNotEmpty ? p.diseaseHistory : 'Routine Consultation',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF334155)),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Text(
                      '${p.totalVisits} visit${p.totalVisits > 1 ? 's' : ''} • ${currency.format(p.totalBilled)}',
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppTheme.primaryTeal),
                    ),
                  ],
                ),
              ),
              if (ApiService.hasMedicalText(p.drugAllergies)) ...[
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEE2E2),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.warning_amber_rounded, size: 12, color: Color(0xFFDC2626)),
                      const SizedBox(width: 4),
                      Text(
                        'Allergy: ${p.drugAllergies}',
                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFFDC2626)),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Builder(
                builder: (context) {
                  final patientInvoices = _getInvoicesForPatient(p);
                  return Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: patientInvoices.isEmpty
                              ? null
                              : () {
                                  if (patientInvoices.length == 1) {
                                    _openInvoice(patientInvoices.first);
                                  } else {
                                    _showInvoiceSelectorSheet(p, patientInvoices);
                                  }
                                },
                          icon: const Icon(Icons.receipt_long, size: 14),
                          label: Text(
                            patientInvoices.length > 1
                                ? 'Show Invoices (${patientInvoices.length})'
                                : (patientInvoices.isEmpty ? 'Not Billed Yet' : 'Show Invoice'),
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
                        onPressed: () => _showPatientDetails(p),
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
  }

  Widget _buildInvoiceCard(Invoice inv, NumberFormat currency) {
    final isPending = inv.paymentMode.toLowerCase().contains('pending');

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        onTap: () => _openInvoice(inv),
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: double.infinity,
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        inv.id,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: isPending ? const Color(0xFFFEF3C7) : const Color(0xFFDCFCE7),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        inv.paymentMode.toUpperCase(),
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: isPending ? const Color(0xFF92400E) : const Color(0xFF166534),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      inv.patientName,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                  ),
                  Text(
                    currency.format(inv.totalAmount),
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.primaryTeal,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                '${inv.phone}${inv.opNumber.isNotEmpty ? " • OP: ${inv.opNumber}" : ""} • Doctor: ${inv.doctor}',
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
              const SizedBox(height: 8),
              Row(
                children: [
                  const Icon(Icons.calendar_today, size: 13, color: Color(0xFF94A3B8)),
                  const SizedBox(width: 6),
                  Text(
                    inv.date,
                    style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () => _openInvoice(inv),
                      icon: const Icon(Icons.receipt_long, size: 15),
                      label: const Text('Show Invoice'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.primaryTeal,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 9),
                        textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => InvoiceReceiptDialog.downloadInvoiceFile(context, inv),
                      icon: const Icon(Icons.download, size: 15),
                      label: const Text('Download Invoice'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppTheme.primaryDark,
                        side: const BorderSide(color: Color(0xFFCBD5E1)),
                        padding: const EdgeInsets.symmetric(vertical: 9),
                        textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAppointmentCard(Appointment apt) {
    Color statusBg;
    Color statusColor;
    if (apt.status == 'Completed') {
      statusBg = const Color(0xFFDCFCE7);
      statusColor = const Color(0xFF166534);
    } else if (apt.status == 'Cancelled') {
      statusBg = const Color(0xFFFEE2E2);
      statusColor = const Color(0xFFDC2626);
    } else {
      statusBg = const Color(0xFFE0F2FE);
      statusColor = const Color(0xFF0369A1);
    }

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        onTap: () => _showAppointmentActions(apt),
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      apt.patientName,
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Color(0xFF0F172A)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: statusBg,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      apt.status.toUpperCase(),
                      style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: statusColor),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  const Icon(Icons.access_time_rounded, size: 14, color: AppTheme.primaryTeal),
                  const SizedBox(width: 6),
                  Text(
                    '${apt.timeSlot} • ${apt.date}',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppTheme.primaryDark),
                  ),
                  const SizedBox(width: 12),
                  const Icon(Icons.person_outline, size: 14, color: Color(0xFF64748B)),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      apt.doctor,
                      style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                apt.reason,
                style: const TextStyle(fontSize: 12, color: Color(0xFF334155)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
