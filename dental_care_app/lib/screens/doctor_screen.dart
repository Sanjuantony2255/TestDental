import 'dart:math';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../constants/treatments.dart';
import '../models/invoice.dart';
import '../models/patient.dart';
import '../services/api_service.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';
import '../widgets/invoice_receipt_dialog.dart';

class _DoctorQueueEntry {
  final Patient patient;
  final VisitRecord visit;
  final int visitIndex;

  const _DoctorQueueEntry({
    required this.patient,
    required this.visit,
    this.visitIndex = -1,
  });
}

class DoctorScreen extends StatefulWidget {
  final StorageService storage;

  const DoctorScreen({super.key, required this.storage});

  @override
  State<DoctorScreen> createState() => _DoctorScreenState();
}

class _DoctorQueueBuildResult {
  final List<_DoctorQueueEntry> activeEntries;
  final int completedCount;

  const _DoctorQueueBuildResult({required this.activeEntries, required this.completedCount});
}

class _DoctorScreenState extends State<DoctorScreen> {
  final _searchCtrl = TextEditingController();
  final _manualDoctorFilterCtrl = TextEditingController();
  String _statusFilter = 'All'; // 'All', 'Pending', 'Invoice Generated'
  String _dateMode = 'All Dates'; // 'All Dates', 'Today', 'Tomorrow', 'Yesterday', 'Custom'
  DateTime? _customDate;
  String _selectedDoctorFilter = 'All Doctors';
  bool _syncing = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    _manualDoctorFilterCtrl.dispose();
    super.dispose();
  }

  String _ymdFor(DateTime dt) => DateFormat('yyyy-MM-dd').format(dt);

  String _extractYmd(String raw) {
    return ApiService.normalizeYmd(raw);
  }

  String _effectiveApptDate(VisitRecord v, {Patient? patient}) {
    final cand1 = _extractYmd(v.appointmentDate);
    if (cand1.isNotEmpty) return v.appointmentDate.trim();
    final cand2 = _extractYmd(v.date);
    if (cand2.isNotEmpty) return v.date.trim();
    final cand3 = _extractYmd(v.timestamp);
    if (cand3.isNotEmpty) return v.timestamp.trim();
    if (patient != null) {
      final cand4 = _extractYmd(patient.registrationDate);
      if (cand4.isNotEmpty) return patient.registrationDate.trim();
    }
    return v.appointmentDate.trim().isNotEmpty ? v.appointmentDate.trim() : v.date.trim();
  }

  String _entryYmd(_DoctorQueueEntry entry) {
    final c1 = _extractYmd(entry.visit.appointmentDate);
    if (c1.isNotEmpty) return c1;
    final c2 = _extractYmd(entry.visit.date);
    if (c2.isNotEmpty) return c2;
    final c3 = _extractYmd(entry.visit.timestamp);
    if (c3.isNotEmpty) return c3;
    return _extractYmd(entry.patient.registrationDate);
  }

  String _cleanDoctorLabel(String raw) {
    return raw.replaceAll(RegExp(r'\s*\(.*?\)'), '').trim();
  }

  bool _isRemovedStatus(String status) {
    final s = status.trim().toLowerCase();
    return s == 'removed' || s == 'dismissed' || s == 'queue removed' || s == 'cancelled';
  }

  _DoctorQueueBuildResult _buildQueueEntries() {
    final entries = <_DoctorQueueEntry>[];
    int completedCount = 0;

    for (final patient in widget.storage.patients) {
      if (patient.visits.isNotEmpty) {
        for (int i = 0; i < patient.visits.length; i++) {
          final visit = patient.visits[i];
          if (_isRemovedStatus(visit.status)) continue;
          if (visit.status == 'Completed') {
            completedCount++;
          }
          entries.add(_DoctorQueueEntry(patient: patient, visit: visit, visitIndex: i));
        }
      } else {
        final legacyStatus = patient.totalBilled > 0 ? 'Completed' : 'Pending';
        if (legacyStatus == 'Completed') completedCount++;
        entries.add(
          _DoctorQueueEntry(
            patient: patient,
            visitIndex: -1,
            visit: VisitRecord(
              date: patient.registrationDate,
              appointmentDate: patient.registrationDate,
              doctor: patient.doctor,
              notes: '',
              chiefComplaint: patient.diseaseHistory,
              invoiceId: '',
              status: legacyStatus,
              amount: patient.totalBilled,
            ),
          ),
        );
      }
    }

    int statusRank(String status) {
      if (status == 'Pending') return 0;
      if (status == 'Invoice Generated') return 1;
      return 2;
    }

    entries.sort((a, b) {
      final dateA = _entryYmd(a);
      final dateB = _entryYmd(b);
      final dateCmp = dateB.compareTo(dateA);
      if (dateCmp != 0) return dateCmp;
      final rCmp = statusRank(a.visit.status).compareTo(statusRank(b.visit.status));
      if (rCmp != 0) return rCmp;
      final tsA = ApiService.sortableTimestamp(
          a.visit.timestamp.isNotEmpty ? a.visit.timestamp : (a.visit.date.isNotEmpty ? a.visit.date : a.patient.registrationDate));
      final tsB = ApiService.sortableTimestamp(
          b.visit.timestamp.isNotEmpty ? b.visit.timestamp : (b.visit.date.isNotEmpty ? b.visit.date : b.patient.registrationDate));
      return tsB.compareTo(tsA);
    });
    return _DoctorQueueBuildResult(activeEntries: entries, completedCount: completedCount);
  }

  String _formatDateHeader(String ymd) {
    if (ymd.isEmpty) return 'Other Dates';
    final now = DateTime.now();
    final today = _ymdFor(now);
    final tomorrow = _ymdFor(now.add(const Duration(days: 1)));
    final yesterday = _ymdFor(now.subtract(const Duration(days: 1)));
    String formatted = ymd;
    try {
      formatted = DateFormat('dd MMM yyyy').format(DateTime.parse(ymd));
    } catch (_) {}
    if (ymd == today) return 'Today — $formatted';
    if (ymd == tomorrow) return 'Tomorrow — $formatted';
    if (ymd == yesterday) return 'Yesterday — $formatted';
    return formatted;
  }

  Future<void> _pickCustomDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _customDate ?? now,
      firstDate: DateTime(2020),
      lastDate: now.add(const Duration(days: 365)),
    );
    if (picked != null && mounted) {
      setState(() {
        _customDate = picked;
        _dateMode = 'Custom';
      });
    }
  }

  Future<void> _refreshQueue() async {
    if (_syncing) return;
    setState(() => _syncing = true);
    await widget.storage.syncWithCloud();
    if (mounted) setState(() => _syncing = false);
  }

  Invoice? _findInvoiceForEntry(_DoctorQueueEntry entry) {
    final invId = entry.visit.invoiceId.trim();
    if (invId.isNotEmpty) {
      for (final inv in widget.storage.invoices) {
        if (inv.id == invId) {
          return widget.storage.resolveInvoiceWithStoredData(
            inv.copyWith(
              advancePayment: inv.advancePayment > 0 ? inv.advancePayment : entry.visit.advancePayment,
              balanceRemaining: inv.balanceRemaining > 0 ? inv.balanceRemaining : entry.visit.balanceRemaining,
            ),
            patient: entry.patient,
          );
        }
      }
    }
    if (invId.isEmpty && entry.visit.amount <= 0) return null;

    return widget.storage.resolveInvoiceWithStoredData(
      Invoice(
        id: invId.isNotEmpty ? invId : StorageService.unnumberedInvoiceId(entry.patient, entry.visit),
        patientName: entry.patient.name,
        phone: entry.patient.phone,
        doctor: entry.visit.doctor.isNotEmpty ? entry.visit.doctor : entry.patient.doctor,
        date: entry.visit.date.isNotEmpty ? entry.visit.date : DateFormat('yyyy-MM-dd').format(DateTime.now()),
        address: entry.patient.address,
        opNumber: entry.patient.opNumber,
        consultationCharge: entry.visit.consultationCharge,
        xrayCharge: entry.visit.xrayCharge,
        pharmacyCharge: entry.visit.pharmacyCharge,
        treatmentCharge: entry.visit.treatmentCharge,
        treatment: entry.visit.treatmentText,
        treatmentNos: entry.visit.treatmentNos,
        treatmentRate: entry.visit.treatmentRate,
        customCharges: entry.visit.customCharges,
        totalAmount: entry.visit.amount,
        advancePayment: entry.visit.advancePayment,
        balanceRemaining: entry.visit.balanceRemaining,
        paymentMode: entry.visit.paymentMode,
        notes: entry.visit.notes,
      ),
      patient: entry.patient,
    );
  }

  Future<void> _markCompleted(_DoctorQueueEntry entry) async {
    final ok = await widget.storage.updatePatientVisitStatus(
      patient: entry.patient,
      visitId: entry.visit.visitId,
      invoiceId: entry.visit.invoiceId,
      visitDate: entry.visit.date,
      visitIndex: entry.visitIndex,
      status: 'Completed',
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? '${entry.patient.name} moved to Completed tab & saved in Patient Directory.'
              : '${entry.patient.name} moved to Completed tab (offline sync queued).',
        ),
        backgroundColor: AppTheme.statusSuccess,
      ),
    );
  }

  Future<void> _removeFromDoctorPage(_DoctorQueueEntry entry) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove from Doctor Page?'),
        content: Text(
          'Remove ${entry.patient.name} from the Doctor page queue?\n\n'
          'Patient details and invoices will stay saved in the Patients Directory.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.statusDanger,
              foregroundColor: Colors.white,
            ),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final ok = await widget.storage.updatePatientVisitStatus(
      patient: entry.patient,
      visitId: entry.visit.visitId,
      invoiceId: entry.visit.invoiceId,
      visitDate: entry.visit.date,
      visitIndex: entry.visitIndex,
      status: 'Removed',
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? '${entry.patient.name} removed from Doctor page (kept in Patients Directory).'
              : '${entry.patient.name} removed from Doctor page (sync queued).',
        ),
        backgroundColor: AppTheme.primaryDark,
      ),
    );
  }

  void _openInvoiceDialog(_DoctorQueueEntry entry, Invoice invoice) {
    final resolved = widget.storage.resolveInvoiceWithStoredData(invoice, patient: entry.patient);
    showDialog(
      context: context,
      builder: (_) => InvoiceReceiptDialog(
        invoice: resolved,
        isVisitCompleted: entry.visit.status == 'Completed',
        onMarkCompleted: () async {
          await _markCompleted(
            _DoctorQueueEntry(
              patient: entry.patient,
              visitIndex: entry.visitIndex,
              visit: entry.visit.copyWith(invoiceId: resolved.id),
            ),
          );
        },
      ),
    );
  }

  Future<void> _openTreatmentDialog(_DoctorQueueEntry entry) async {
    final generatedInvoice = await showDialog<Invoice>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _DoctorTreatmentDialog(
        storage: widget.storage,
        patient: entry.patient,
        visit: entry.visit,
        visitIndex: entry.visitIndex,
        existingInvoice: _findInvoiceForEntry(entry),
      ),
    );

    if (!mounted || generatedInvoice == null) return;
    _openInvoiceDialog(
      _DoctorQueueEntry(
        patient: entry.patient,
        visitIndex: entry.visitIndex,
        visit: entry.visit.copyWith(
          invoiceId: generatedInvoice.id,
          status: entry.visit.status == 'Completed' ? 'Completed' : 'Invoice Generated',
        ),
      ),
      generatedInvoice,
    );
  }

  Color _statusBg(String status) {
    if (status == 'Pending') return const Color(0xFFFEF3C7);
    if (status == 'Invoice Generated') return const Color(0xFFDBEAFE);
    return const Color(0xFFD1FAE5);
  }

  Color _statusFg(String status) {
    if (status == 'Pending') return const Color(0xFFB45309);
    if (status == 'Invoice Generated') return const Color(0xFF1D4ED8);
    return const Color(0xFF047857);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.storage,
      builder: (context, _) {
        return _buildQueueContent(context);
      },
    );
  }

  Widget _buildQueueContent(BuildContext context) {
    final built = _buildQueueEntries();
    final allEntries = built.activeEntries;
    final pendingCount = allEntries.where((e) => e.visit.status == 'Pending').length;
    final invoicedCount = allEntries.where((e) => e.visit.status == 'Invoice Generated').length;
    final completedCount = built.completedCount;

    final now = DateTime.now();
    final todayYmd = _ymdFor(now);
    final tomorrowYmd = _ymdFor(now.add(const Duration(days: 1)));
    final yesterdayYmd = _ymdFor(now.subtract(const Duration(days: 1)));
    final customYmd = _customDate != null ? _ymdFor(_customDate!) : '';

    final doctorSet = <String>{'All Doctors'};
    for (final d in kClinicDoctors) {
      if (d != 'Other (Type Manually)') {
        final cleaned = _cleanDoctorLabel(d);
        if (cleaned.isNotEmpty) doctorSet.add(cleaned);
      }
    }
    for (final e in allEntries) {
      final cleaned = _cleanDoctorLabel(e.visit.doctor.isNotEmpty ? e.visit.doctor : e.patient.doctor);
      if (cleaned.isNotEmpty) doctorSet.add(cleaned);
    }
    doctorSet.add('Other (Enter Manually)');
    final doctorOptions = doctorSet.toList();
    if (!doctorOptions.contains(_selectedDoctorFilter)) {
      _selectedDoctorFilter = 'All Doctors';
    }

    final q = _searchCtrl.text.trim().toLowerCase();
    final dateAndDoctorScoped = allEntries.where((entry) {
      final entryYmd = _entryYmd(entry);
      if (_dateMode == 'Today' && entryYmd != todayYmd) return false;
      if (_dateMode == 'Tomorrow' && entryYmd != tomorrowYmd) return false;
      if (_dateMode == 'Yesterday' && entryYmd != yesterdayYmd) return false;
      if (_dateMode == 'Custom' && customYmd.isNotEmpty && entryYmd != customYmd) return false;

      if (_selectedDoctorFilter != 'All Doctors') {
        final docLabel = _cleanDoctorLabel(entry.visit.doctor.isNotEmpty ? entry.visit.doctor : entry.patient.doctor);
        if (_selectedDoctorFilter == 'Other (Enter Manually)') {
          final mq = _manualDoctorFilterCtrl.text.trim().toLowerCase();
          if (mq.isNotEmpty && !docLabel.toLowerCase().contains(mq)) return false;
        } else if (docLabel.toLowerCase() != _selectedDoctorFilter.toLowerCase()) {
          return false;
        }
      }

      if (q.isEmpty) return true;
      final hay = [
        entry.patient.name,
        entry.patient.opNumber,
        entry.patient.phone,
        entry.visit.doctor,
        entry.visit.chiefComplaint,
        entry.visit.treatment,
        entry.visit.notes,
        entry.visit.invoiceId,
      ].join(' ').toLowerCase();
      return hay.contains(q);
    }).toList();

    final scopedPendingCount = dateAndDoctorScoped.where((e) => e.visit.status == 'Pending').length;
    final scopedInvoicedCount = dateAndDoctorScoped.where((e) => e.visit.status == 'Invoice Generated').length;
    final scopedCompletedCount = dateAndDoctorScoped.where((e) => e.visit.status == 'Completed').length;
    final scopedActiveCount = scopedPendingCount + scopedInvoicedCount;
    final isPastDateSelected = _dateMode == 'Yesterday' ||
        (_dateMode == 'Custom' && customYmd.isNotEmpty && customYmd.compareTo(todayYmd) < 0);
    final autoIncludeCompletedForDate = _statusFilter == 'All' && isPastDateSelected;

    final filtered = dateAndDoctorScoped.where((entry) {
      if (_statusFilter == 'All Visits') return true;
      if (_statusFilter == 'All') {
        if (autoIncludeCompletedForDate) return true;
        return entry.visit.status != 'Completed';
      }
      return entry.visit.status == _statusFilter;
    }).toList();

    // Group by Appointment Date
    final dateGroups = <String, List<_DoctorQueueEntry>>{};
    for (final entry in filtered) {
      final ymd = _entryYmd(entry);
      dateGroups.putIfAbsent(ymd, () => []).add(entry);
    }

    return RefreshIndicator(
      onRefresh: _refreshQueue,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [AppTheme.primaryDark, AppTheme.primaryTeal],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Doctor Consultation & Treatment Queue',
                            style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800),
                          ),
                          SizedBox(height: 4),
                          Text(
                            'Click View to enter treatments & generate invoice, Completed to finish, or Remove to clear from Doctor page.',
                            style: TextStyle(color: Colors.white70, fontSize: 12.5),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: _syncing ? null : _refreshQueue,
                      tooltip: 'Sync Queue',
                      icon: _syncing
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          : const Icon(Icons.sync_rounded, color: Colors.white),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    widget.storage.isAdmin
                        ? '👑 Dr. Jeswin (Admin): Full clinical & Accounts access'
                        : '🩺 All Doctors Mode (No Password): All clinical views except Accounts',
                    style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w600),
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _statPill('Pending: $pendingCount', const Color(0xFFFEF3C7), const Color(0xFF92400E)),
                    _statPill('Invoiced: $invoicedCount', const Color(0xFFDBEAFE), const Color(0xFF1E40AF)),
                    _statPill('Completed: $completedCount', const Color(0xFFD1FAE5), const Color(0xFF065F46)),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _searchCtrl,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: 'Search patient name, OP no, phone, complaint...',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _searchCtrl.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear),
                      onPressed: () {
                        _searchCtrl.clear();
                        setState(() {});
                      },
                    )
                  : null,
            ),
          ),
          const SizedBox(height: 10),
          // Appointment Date filter controls
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                ...['All Dates', 'Today', 'Tomorrow', 'Yesterday'].map((mode) {
                  final selected = _dateMode == mode;
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(
                        mode,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: selected ? Colors.white : const Color(0xFF0F172A),
                        ),
                      ),
                      selected: selected,
                      onSelected: (_) => setState(() {
                        _dateMode = mode;
                        _customDate = null;
                      }),
                      backgroundColor: Colors.white,
                      selectedColor: AppTheme.primaryTeal,
                      checkmarkColor: Colors.white,
                      side: BorderSide(color: selected ? AppTheme.primaryDark : const Color(0xFF94A3B8)),
                    ),
                  );
                }),
                ActionChip(
                  avatar: Icon(
                    Icons.calendar_today,
                    size: 15,
                    color: _dateMode == 'Custom' ? Colors.white : AppTheme.primaryDark,
                  ),
                  label: Text(
                    _dateMode == 'Custom' && _customDate != null
                        ? DateFormat('dd MMM yyyy').format(_customDate!)
                        : 'Pick Date',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: _dateMode == 'Custom' ? Colors.white : const Color(0xFF0F172A),
                    ),
                  ),
                  backgroundColor: _dateMode == 'Custom' ? AppTheme.primaryTeal : Colors.white,
                  side: BorderSide(color: _dateMode == 'Custom' ? AppTheme.primaryDark : const Color(0xFF94A3B8)),
                  onPressed: _pickCustomDate,
                ),
                if (_dateMode == 'Custom')
                  IconButton(
                    icon: const Icon(Icons.close, size: 18),
                    tooltip: 'Clear Date Filter',
                    onPressed: () => setState(() {
                      _customDate = null;
                      _dateMode = 'All Dates';
                    }),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            initialValue: _selectedDoctorFilter,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Doctor Filter',
              prefixIcon: Icon(Icons.medical_services_outlined, size: 19),
            ),
            items: doctorOptions
                .map((d) => DropdownMenuItem(value: d, child: Text(d, overflow: TextOverflow.ellipsis)))
                .toList(),
            onChanged: (v) {
              if (v != null) setState(() => _selectedDoctorFilter = v);
            },
          ),
          if (_selectedDoctorFilter == 'Other (Enter Manually)') ...[
            const SizedBox(height: 8),
            TextField(
              controller: _manualDoctorFilterCtrl,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'Type Doctor Name Manually',
                prefixIcon: Icon(Icons.person_search_outlined, size: 19),
              ),
            ),
          ],
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: ['All', 'Pending', 'Invoice Generated', 'Completed', 'All Visits'].map((status) {
                final selected = _statusFilter == status;
                final compLabelCount = _dateMode == 'All Dates' ? completedCount : scopedCompletedCount;
                final labelText = status == 'All'
                    ? 'All Active ($scopedActiveCount)'
                    : (status == 'Invoice Generated'
                        ? 'Invoiced ($scopedInvoicedCount)'
                        : (status == 'Pending'
                            ? 'Pending ($scopedPendingCount)'
                            : (status == 'Completed'
                                ? 'Completed ($compLabelCount)'
                                : 'All Visits (${dateAndDoctorScoped.length})')));
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilterChip(
                    label: Text(
                      labelText,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: selected ? Colors.white : const Color(0xFF0F172A),
                      ),
                    ),
                    selected: selected,
                    onSelected: (_) => setState(() => _statusFilter = status),
                    backgroundColor: Colors.white,
                    selectedColor: status == 'Completed' ? const Color(0xFF16A34A) : AppTheme.primaryTeal,
                    checkmarkColor: Colors.white,
                    side: BorderSide(
                      color: selected
                          ? (status == 'Completed' ? const Color(0xFF15803D) : AppTheme.primaryDark)
                          : const Color(0xFF94A3B8),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 12),
          if (filtered.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  children: [
                    Icon(Icons.medical_information_outlined, size: 44, color: Colors.grey.shade400),
                    const SizedBox(height: 10),
                    Text(
                      allEntries.isEmpty
                          ? 'No active patients in queue. Completed consultations appear in Patients Directory.'
                          : 'No active visits match the selected date or filter.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: AppTheme.textMutedLight, fontSize: 13.5),
                    ),
                  ],
                ),
              ),
            )
          else
            ...dateGroups.entries.expand((group) {
              final groupWidgets = <Widget>[
                Padding(
                  padding: const EdgeInsets.only(top: 6, bottom: 8),
                  child: Row(
                    children: [
                      const Icon(Icons.calendar_month_rounded, size: 17, color: AppTheme.primaryDark),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          _formatDateHeader(group.key),
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.primaryDark,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: AppTheme.primarySubtle,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          '${group.value.length}',
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.primaryDark,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ];
              groupWidgets.addAll(group.value.map((entry) => _buildEntryCard(entry)));
              return groupWidgets;
            }),
        ],
      ),
    );
  }

  Widget _buildEntryCard(_DoctorQueueEntry entry) {
    final hasAllergy = entry.patient.drugAllergies.trim().isNotEmpty &&
        entry.patient.drugAllergies.trim().toLowerCase() != 'none';
    final existingInv = _findInvoiceForEntry(entry);
    final treatmentLabel = entry.visit.treatment.isNotEmpty
        ? entry.visit.treatment
        : entry.visit.notes;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              entry.patient.name,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                color: AppTheme.textMainLight,
                              ),
                            ),
                            if (entry.patient.opNumber.isNotEmpty)
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color: AppTheme.primarySubtle,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  'OP: ${entry.patient.opNumber}',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: AppTheme.primaryDark,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Builder(
                          builder: (_) {
                            final apptDisplay = _effectiveApptDate(entry.visit);
                            final regDisplay = entry.visit.date.trim();
                            final showRegAlso = regDisplay.isNotEmpty && apptDisplay.isNotEmpty && regDisplay != apptDisplay;
                            return Text(
                              '📞 ${entry.patient.phone.isNotEmpty ? entry.patient.phone : 'No Phone'} • 📅 Appt: ${apptDisplay.isNotEmpty ? apptDisplay : 'Not Set'}'
                              '${showRegAlso ? ' (Reg: $regDisplay)' : ''}'
                              '${entry.patient.age > 0 ? ' • ${entry.patient.age}y ${entry.patient.gender}' : ''}',
                              style: const TextStyle(fontSize: 12, color: AppTheme.textMutedLight),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: _statusBg(entry.visit.status),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      entry.visit.status,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: _statusFg(entry.visit.status),
                      ),
                    ),
                  ),
                ],
              ),
              if (hasAllergy) ...[
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF2F2),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFFCA5A5)),
                  ),
                  child: Text(
                    '⚠️ Drug Allergy: ${entry.patient.drugAllergies}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFFB91C1C),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 8),
              if (entry.visit.doctor.isNotEmpty || entry.patient.doctor.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE0F2FE),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFF7DD3FC)),
                  ),
                  child: Text(
                    '🩺 ${entry.visit.doctor.isNotEmpty ? entry.visit.doctor : entry.patient.doctor}',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF0369A1),
                    ),
                  ),
                ),
              if (entry.visit.chiefComplaint.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  'Complaint: ${entry.visit.chiefComplaint}',
                  style: const TextStyle(fontSize: 12.5, color: AppTheme.textMainLight),
                ),
              ],
              if (treatmentLabel.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  'Treatment: $treatmentLabel',
                  style: const TextStyle(fontSize: 12.5, color: AppTheme.primaryDark, fontWeight: FontWeight.w600),
                ),
              ],
              if (entry.visit.amount > 0) ...[
                const SizedBox(height: 4),
                Text(
                  'Total Billed: ₹${entry.visit.amount.toStringAsFixed(2)}'
                  '${entry.visit.balanceRemaining > 0 ? ' (Balance: ₹${entry.visit.balanceRemaining.toStringAsFixed(2)})' : ''}',
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                ),
              ],
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ElevatedButton.icon(
                    onPressed: () => _openTreatmentDialog(entry),
                    icon: const Icon(Icons.visibility_outlined, size: 16),
                    label: const Text('View'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.primaryTeal,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    ),
                  ),
                  if (existingInv != null)
                    OutlinedButton.icon(
                      onPressed: () => _openInvoiceDialog(entry, existingInv),
                      icon: const Icon(Icons.receipt_long_outlined, size: 16),
                      label: const Text('Invoice'),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      ),
                    ),
                  if (entry.visit.status != 'Completed')
                    ElevatedButton.icon(
                      onPressed: () => _markCompleted(entry),
                      icon: const Icon(Icons.check_circle_outline, size: 16),
                      label: const Text('Completed'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.statusSuccess,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      ),
                    ),
                  OutlinedButton.icon(
                    onPressed: () => _removeFromDoctorPage(entry),
                    icon: const Icon(Icons.delete_outline, size: 16),
                    label: const Text('Remove'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppTheme.statusDanger,
                      side: const BorderSide(color: Color(0xFFFCA5A5)),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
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

  Widget _statPill(String text, Color bg, Color fg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(16)),
      child: Text(text, style: TextStyle(color: fg, fontSize: 12, fontWeight: FontWeight.w700)),
    );
  }
}

class _CustomChargeRowControllers {
  final TextEditingController titleCtrl;
  final TextEditingController amountCtrl;

  _CustomChargeRowControllers({String title = '', String amount = ''})
      : titleCtrl = TextEditingController(text: title),
        amountCtrl = TextEditingController(text: amount);

  void dispose() {
    titleCtrl.dispose();
    amountCtrl.dispose();
  }
}

class _DoctorTreatmentDialog extends StatefulWidget {
  final StorageService storage;
  final Patient patient;
  final VisitRecord visit;
  final int visitIndex;
  final Invoice? existingInvoice;

  const _DoctorTreatmentDialog({
    required this.storage,
    required this.patient,
    required this.visit,
    this.visitIndex = -1,
    this.existingInvoice,
  });

  @override
  State<_DoctorTreatmentDialog> createState() => _DoctorTreatmentDialogState();
}

class _DoctorTreatmentDialogState extends State<_DoctorTreatmentDialog> {
  final _complaintCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  final _otherDoctorCtrl = TextEditingController();
  final _manualMedicalHistoryCtrl = TextEditingController();
  final _drugAllergiesCtrl = TextEditingController();
  final _manualTreatmentCtrl = TextEditingController();
  final _manualPaymentModeCtrl = TextEditingController();
  final _consultCtrl = TextEditingController(text: '0');
  final _treatmentNosCtrl = TextEditingController(text: '1');
  final _treatmentRateCtrl = TextEditingController(text: '0');
  final _xrayCtrl = TextEditingController(text: '0');
  final _pharmacyCtrl = TextEditingController(text: '0');
  final _advanceCtrl = TextEditingController();

  final List<String> _selectedTreatments = [];
  final List<_CustomChargeRowControllers> _customRows = [];

  static const List<String> _medicalHistoryOptions = [
    'No Significant Medical History',
    'Hypertension',
    'Diabetes',
    'Cardiac Condition',
    'Asthma',
    'Bleeding Disorders',
    'Pregnant / Lactating',
    'Other Condition (Enter Manually)',
  ];

  String _selectedDoctor = kClinicDoctors.first;
  String _medicalHistory = 'No Significant Medical History';
  String? _primaryProcedure;
  String _paymentMode = 'Cash';
  bool _saving = false;
  String? _billError;

  @override
  void initState() {
    super.initState();
    final v = widget.visit;
    final inv = widget.existingInvoice;

    final rawDoc = (inv?.doctor.isNotEmpty == true ? inv!.doctor : (v.doctor.isNotEmpty ? v.doctor : widget.patient.doctor)).trim();
    if (rawDoc.isNotEmpty) {
      if (kClinicDoctors.contains(rawDoc)) {
        _selectedDoctor = rawDoc;
      } else {
        _selectedDoctor = 'Other (Type Manually)';
        _otherDoctorCtrl.text = rawDoc;
      }
    }

    _complaintCtrl.text = v.chiefComplaint.isNotEmpty
        ? v.chiefComplaint
        : (widget.patient.visits.length <= 1 && widget.patient.diseaseHistory != v.treatment
            ? widget.patient.diseaseHistory
            : '');
    _notesCtrl.text = inv?.notes.isNotEmpty == true ? inv!.notes : v.notes;

    final rawMed = widget.patient.medicalHistory.trim();
    if (rawMed.isNotEmpty && rawMed != 'None' && rawMed != 'No Significant Medical History') {
      if (_medicalHistoryOptions.contains(rawMed)) {
        _medicalHistory = rawMed;
      } else {
        _medicalHistory = 'Other Condition (Enter Manually)';
        _manualMedicalHistoryCtrl.text = rawMed;
      }
    }
    final rawAllergy = widget.patient.drugAllergies.trim();
    _drugAllergiesCtrl.text = (rawAllergy.isNotEmpty && rawAllergy.toLowerCase() != 'none') ? rawAllergy : '';

    final initialTreatmentStr = inv?.treatment.isNotEmpty == true ? inv!.treatment : v.treatment;
    if (initialTreatmentStr.isNotEmpty) {
      _selectedTreatments.addAll(splitTreatments(initialTreatmentStr));
      _primaryProcedure = _primaryFor(_selectedTreatments);
    }

    final consult = inv?.consultationCharge ?? v.consultationCharge;
    final xray = inv?.xrayCharge ?? v.xrayCharge;
    final pharm = inv?.pharmacyCharge ?? v.pharmacyCharge;
    final trNos = (inv?.treatmentNos ?? v.treatmentNos) > 0 ? (inv?.treatmentNos ?? v.treatmentNos) : 1;
    final trCharge = inv?.treatmentCharge ?? v.treatmentCharge;
    final trRate = (inv?.treatmentRate ?? v.treatmentRate) > 0
        ? (inv?.treatmentRate ?? v.treatmentRate)
        : (trCharge > 0 ? trCharge / trNos : 0.0);
    final advance = inv?.advancePayment ?? v.advancePayment;

    _consultCtrl.text = _amountText(consult);
    _xrayCtrl.text = _amountText(xray);
    _pharmacyCtrl.text = _amountText(pharm);
    _treatmentNosCtrl.text = trNos.toString();
    _treatmentRateCtrl.text = _amountText(trRate);
    _advanceCtrl.text = advance > 0 ? _amountText(advance) : '';

    final mode = (inv?.paymentMode.isNotEmpty == true ? inv!.paymentMode : v.paymentMode).trim();
    if (['Cash', 'UPI / Online', 'Card', 'Pending'].contains(mode)) {
      _paymentMode = mode;
    } else if (mode.isNotEmpty) {
      _paymentMode = 'Other (Enter Manually)';
      _manualPaymentModeCtrl.text = mode;
    }

    final customs = inv?.customCharges.isNotEmpty == true ? inv!.customCharges : v.customCharges;
    for (final c in customs) {
      _customRows.add(_CustomChargeRowControllers(title: c.title, amount: _amountText(c.amount)));
    }
  }

  @override
  void dispose() {
    _complaintCtrl.dispose();
    _notesCtrl.dispose();
    _otherDoctorCtrl.dispose();
    _manualMedicalHistoryCtrl.dispose();
    _drugAllergiesCtrl.dispose();
    _manualTreatmentCtrl.dispose();
    _manualPaymentModeCtrl.dispose();
    _consultCtrl.dispose();
    _treatmentNosCtrl.dispose();
    _treatmentRateCtrl.dispose();
    _xrayCtrl.dispose();
    _pharmacyCtrl.dispose();
    _advanceCtrl.dispose();
    for (final r in _customRows) {
      r.dispose();
    }
    super.dispose();
  }

  /// Whole rupees without decimals, paise kept when present, so editing a bill never rounds it.
  static String _amountText(double v) =>
      v <= 0 ? '0' : (v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2));

  static String? _primaryFor(List<String> treatments) => treatments.isEmpty
      ? null
      : (kDentalTreatments.contains(treatments.first) ? treatments.first : 'Other (Enter Manually)');

  double? _readNum(TextEditingController c) {
    final text = c.text.replaceAll(RegExp(r'[,₹\s]'), '');
    return text.isEmpty ? 0.0 : double.tryParse(text);
  }

  double _parseNum(TextEditingController c) => _readNum(c) ?? 0.0;

  /// What is wrong with the entered bill, or null when it can be saved.
  String? _findBillError() {
    final amounts = [
      _consultCtrl, _treatmentRateCtrl, _xrayCtrl, _pharmacyCtrl, _advanceCtrl,
      ..._customRows.map((r) => r.amountCtrl),
    ];
    if (amounts.any((c) => _readNum(c) == null)) return 'One of the amounts is not a number.';
    if (amounts.any((c) => _parseNum(c) < 0)) return 'Amounts cannot be negative.';
    if ((int.tryParse(_treatmentNosCtrl.text.trim()) ?? 0) < 1) return 'Nos must be 1 or more.';
    if (_totalAmount <= 0) return 'Enter at least one charge before generating the invoice.';
    if (_parseNum(_advanceCtrl) > _totalAmount + 0.001) return 'The advance cannot be more than the total due.';
    return null;
  }

  void _removeTreatment(String treatment) {
    _selectedTreatments.remove(treatment);
    if (_primaryProcedure == treatment) _primaryProcedure = _primaryFor(_selectedTreatments);
  }

  int get _treatmentNos => (int.tryParse(_treatmentNosCtrl.text.trim()) ?? 1).clamp(1, 99);

  double get _treatmentCharge => _parseNum(_treatmentRateCtrl) * _treatmentNos;

  double get _customTotal => _customRows.fold<double>(0.0, (s, r) => s + _parseNum(r.amountCtrl));

  double get _totalAmount =>
      _parseNum(_consultCtrl) + _treatmentCharge + _parseNum(_xrayCtrl) + _parseNum(_pharmacyCtrl) + _customTotal;

  double get _balanceRemaining {
    final adv = _parseNum(_advanceCtrl);
    final isPendingMode = _paymentMode.toLowerCase().contains('pending');
    if (adv > 0 || isPendingMode) {
      return max(0.0, _totalAmount - adv);
    }
    return 0.0;
  }

  String get _effectiveDoctor =>
      _selectedDoctor == 'Other (Type Manually)' ? _otherDoctorCtrl.text.trim() : _selectedDoctor;

  String get _effectiveMedicalHistory {
    if (_medicalHistory == 'No Significant Medical History') return '';
    if (_medicalHistory == 'Other Condition (Enter Manually)') {
      return _manualMedicalHistoryCtrl.text.trim();
    }
    return _medicalHistory;
  }

  bool _isManualTreatmentPlaceholder(String val) =>
      val == 'Other (Enter Manually)' || val == 'OTHER / ANY OPTION' || val == 'SELECT ANY OPTION / OTHER';

  void _addTreatment(String treatment) {
    final trimmed = treatment.trim();
    if (trimmed.isEmpty) return;
    setState(() {
      if (_isManualTreatmentPlaceholder(trimmed)) {
        _primaryProcedure = trimmed;
        return;
      }
      if (!_selectedTreatments.contains(trimmed)) {
        _selectedTreatments.add(trimmed);
      }
      _primaryProcedure ??= kDentalTreatments.contains(trimmed) ? trimmed : 'Other (Enter Manually)';
      if (_parseNum(_treatmentRateCtrl) <= 0 && kTreatmentSuggestedCharges.containsKey(trimmed)) {
        _treatmentRateCtrl.text = kTreatmentSuggestedCharges[trimmed]!.toStringAsFixed(0);
      }
    });
  }

  Future<void> _openTreatmentPicker() async {
    final all = kDentalTreatments.toSet().toList();
    String filter = '';
    final picked = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final visible = filter.trim().isEmpty
              ? all
              : all.where((t) => t.toLowerCase().contains(filter.trim().toLowerCase())).toList();
          return AlertDialog(
            title: const Text('Select Dental Treatment'),
            content: SizedBox(
              width: 380,
              height: 400,
              child: Column(
                children: [
                  TextField(
                    autofocus: true,
                    decoration: const InputDecoration(
                      hintText: 'Search or type custom treatment...',
                      prefixIcon: Icon(Icons.search),
                    ),
                    onChanged: (v) => setModalState(() => filter = v),
                  ),
                  const SizedBox(height: 8),
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.edit_note_rounded, color: AppTheme.primaryTeal),
                    title: Text(
                      filter.trim().isNotEmpty
                          ? 'Use custom: "${filter.trim()}"'
                          : 'Enter Custom Treatment Manually...',
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppTheme.primaryDark),
                    ),
                    onTap: () => Navigator.of(ctx).pop(
                      filter.trim().isNotEmpty ? filter.trim() : 'Other (Enter Manually)',
                    ),
                  ),
                  const Divider(height: 8),
                  Expanded(
                    child: ListView.builder(
                      itemCount: visible.length,
                      itemBuilder: (_, idx) {
                        final item = visible[idx];
                        final suggested = kTreatmentSuggestedCharges[item];
                        return ListTile(
                          dense: true,
                          title: Text(item, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                          trailing: suggested != null ? Text('₹${suggested.toStringAsFixed(0)}') : null,
                          onTap: () => Navigator.of(ctx).pop(item),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Close')),
            ],
          );
        },
      ),
    );
    if (picked != null) _addTreatment(picked);
  }

  Future<void> _generateInvoice() async {
    if (_saving) return;
    final billError = _findBillError();
    setState(() {
      _billError = billError;
      _saving = billError == null;
    });
    if (billError != null) return;

    final now = DateTime.now();
    final existingId = widget.visit.invoiceId.trim();
    final invoiceId = !ApiService.isPlaceholderInvoiceId(existingId)
        ? existingId
        : widget.storage.newInvoiceId();
    final visitId = widget.visit.visitId.trim().isNotEmpty
        ? widget.visit.visitId
        : 'VIS-${DateFormat('yyyyMMdd').format(now)}-${1000 + Random().nextInt(9000)}';

    final customTypedTreatment = _manualTreatmentCtrl.text.trim();
    final combinedTreatments = <String>[
      ..._selectedTreatments.where((t) => !_isManualTreatmentPlaceholder(t)),
    ];
    if (customTypedTreatment.isNotEmpty && !combinedTreatments.contains(customTypedTreatment)) {
      combinedTreatments.add(customTypedTreatment);
    }
    final fallbackProcedure = (_primaryProcedure != null && !_isManualTreatmentPlaceholder(_primaryProcedure!))
        ? _primaryProcedure!
        : '';
    final treatmentStr = combinedTreatments.isNotEmpty
        ? combinedTreatments.join(', ')
        : (fallbackProcedure.isNotEmpty ? fallbackProcedure : _notesCtrl.text.trim());
    final effectivePaymentMode = _paymentMode == 'Other (Enter Manually)'
        ? (_manualPaymentModeCtrl.text.trim().isNotEmpty ? _manualPaymentModeCtrl.text.trim() : 'Cash')
        : _paymentMode;
    final customItems = _customRows
        .where((r) => _parseNum(r.amountCtrl) > 0)
        .map((r) => CustomChargeItem(
              // An unnamed charge is part of the total, so it must also be a line on the bill.
              title: r.titleCtrl.text.trim().isNotEmpty ? r.titleCtrl.text.trim() : 'Additional Charge',
              amount: _parseNum(r.amountCtrl),
            ))
        .toList();

    final effectiveVisitDate = widget.visit.appointmentDate.trim().isNotEmpty
        ? widget.visit.appointmentDate.trim()
        : (widget.visit.date.trim().isNotEmpty ? widget.visit.date.trim() : DateFormat('yyyy-MM-dd').format(now));
    final invoice = Invoice(
      id: invoiceId,
      patientName: widget.patient.name,
      phone: widget.patient.phone,
      doctor: _effectiveDoctor.isNotEmpty ? _effectiveDoctor : widget.patient.doctor,
      date: widget.visit.date.isNotEmpty ? widget.visit.date : effectiveVisitDate,
      address: widget.patient.address,
      opNumber: widget.patient.opNumber,
      consultationCharge: _parseNum(_consultCtrl),
      xrayCharge: _parseNum(_xrayCtrl),
      pharmacyCharge: _parseNum(_pharmacyCtrl),
      treatmentCharge: _treatmentCharge,
      treatment: treatmentStr,
      treatmentNos: _treatmentNos,
      treatmentRate: _parseNum(_treatmentRateCtrl),
      customCharges: customItems,
      totalAmount: _totalAmount,
      advancePayment: _parseNum(_advanceCtrl),
      balanceRemaining: _balanceRemaining,
      paymentMode: effectivePaymentMode,
      notes: _notesCtrl.text.trim(),
    );

    await widget.storage.saveInvoiceAndSync(
      invoice,
      visitId: visitId,
      visitStatus: widget.visit.status == 'Completed' ? 'Completed' : 'Invoice Generated',
      visitIndex: widget.visitIndex,
      visitDate: effectiveVisitDate,
      medicalHistory: _effectiveMedicalHistory,
      drugAllergies: _drugAllergiesCtrl.text.trim(),
      chiefComplaint: _complaintCtrl.text.trim(),
    );

    if (!mounted) return;
    setState(() => _saving = false);
    Navigator.of(context).pop(invoice);
  }

  Future<void> _saveAssessmentOnly() async {
    if (_saving) return;
    setState(() => _saving = true);
    final effectiveDoctor = _effectiveDoctor.isNotEmpty ? _effectiveDoctor : widget.patient.doctor;
    final effectiveMedHistory = _effectiveMedicalHistory;
    final effectiveAllergies = _drugAllergiesCtrl.text.trim();
    final effectiveComplaint = _complaintCtrl.text.trim();
    final ok = await widget.storage.saveClinicalAssessment(
      patient: widget.patient,
      visitId: widget.visit.visitId,
      invoiceId: widget.visit.invoiceId,
      visitDate: widget.visit.appointmentDate.isNotEmpty ? widget.visit.appointmentDate : widget.visit.date,
      visitIndex: widget.visitIndex,
      doctor: effectiveDoctor,
      medicalHistory: effectiveMedHistory,
      drugAllergies: effectiveAllergies,
      chiefComplaint: effectiveComplaint,
    );
    if (!mounted) return;
    setState(() => _saving = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'Medical & Clinical Assessment saved for ${widget.patient.name}.'
              : 'Medical & Clinical Assessment saved locally (sync queued).',
        ),
        backgroundColor: AppTheme.primaryTeal,
      ),
    );
  }

  Future<void> _markCompletedDirectly() async {
    if (_saving) return;
    setState(() => _saving = true);
    await widget.storage.saveClinicalAssessment(
      patient: widget.patient,
      visitId: widget.visit.visitId,
      invoiceId: widget.visit.invoiceId,
      visitDate: widget.visit.appointmentDate.isNotEmpty ? widget.visit.appointmentDate : widget.visit.date,
      visitIndex: widget.visitIndex,
      doctor: _effectiveDoctor.isNotEmpty ? _effectiveDoctor : widget.patient.doctor,
      medicalHistory: _effectiveMedicalHistory,
      drugAllergies: _drugAllergiesCtrl.text.trim(),
      chiefComplaint: _complaintCtrl.text.trim(),
    );
    await widget.storage.updatePatientVisitStatus(
      patient: widget.patient,
      visitId: widget.visit.visitId,
      invoiceId: widget.visit.invoiceId,
      visitDate: widget.visit.date,
      visitIndex: widget.visitIndex,
      status: 'Completed',
    );
    if (!mounted) return;
    setState(() => _saving = false);
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('${widget.patient.name} marked as Completed.'),
        backgroundColor: AppTheme.statusSuccess,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasAllergy = widget.patient.drugAllergies.trim().isNotEmpty &&
        widget.patient.drugAllergies.trim().toLowerCase() != 'none';
    final procedures = kDentalTreatments.toSet().toList();
    if (!procedures.contains('Other (Enter Manually)')) {
      procedures.insert(0, 'Other (Enter Manually)');
    }
    if (_primaryProcedure != null && !procedures.contains(_primaryProcedure)) {
      procedures.insert(0, _primaryProcedure!);
    }
    final showManualTreatmentField =
        _primaryProcedure != null && _isManualTreatmentPlaceholder(_primaryProcedure!);

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Doctor Treatment & Invoice',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppTheme.borderLight),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${widget.patient.name} ${widget.patient.opNumber.isNotEmpty ? '(OP: ${widget.patient.opNumber})' : ''}',
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Phone: ${widget.patient.phone} • Age/Gender: ${widget.patient.age} / ${widget.patient.gender} • Appt Date: ${widget.visit.appointmentDate.isNotEmpty ? widget.visit.appointmentDate : widget.visit.date}',
                      style: const TextStyle(fontSize: 12, color: AppTheme.textMutedLight),
                    ),
                    if (widget.patient.medicalHistory.isNotEmpty && widget.patient.medicalHistory != 'None') ...[
                      const SizedBox(height: 4),
                      Text('Medical History: ${widget.patient.medicalHistory}', style: const TextStyle(fontSize: 12)),
                    ],
                    if (hasAllergy) ...[
                      const SizedBox(height: 6),
                      Text(
                        '⚠️ Drug Allergy Alert: ${widget.patient.drugAllergies}',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFFB91C1C)),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                'Medical & Clinical Assessment',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5, color: AppTheme.primaryDark),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: _selectedDoctor,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Consulting Doctor'),
                items: kClinicDoctors
                    .map((d) => DropdownMenuItem(value: d, child: Text(d, overflow: TextOverflow.ellipsis)))
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => _selectedDoctor = v);
                },
              ),
              if (_selectedDoctor == 'Other (Type Manually)') ...[
                const SizedBox(height: 10),
                TextFormField(
                  controller: _otherDoctorCtrl,
                  decoration: const InputDecoration(labelText: 'Doctor Name'),
                ),
              ],
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: _medicalHistory,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Systemic Medical Condition',
                  prefixIcon: Icon(Icons.favorite_border, size: 19),
                ),
                items: _medicalHistoryOptions
                    .map((m) => DropdownMenuItem(value: m, child: Text(m, overflow: TextOverflow.ellipsis)))
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => _medicalHistory = v);
                },
              ),
              if (_medicalHistory == 'Other Condition (Enter Manually)') ...[
                const SizedBox(height: 10),
                TextFormField(
                  controller: _manualMedicalHistoryCtrl,
                  decoration: const InputDecoration(labelText: 'Type Medical Condition Manually'),
                ),
              ],
              const SizedBox(height: 10),
              TextFormField(
                controller: _drugAllergiesCtrl,
                decoration: const InputDecoration(
                  labelText: 'Drug Allergies (e.g. Penicillin, NSAIDs)',
                  prefixIcon: Icon(Icons.warning_amber_rounded, size: 19),
                ),
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _complaintCtrl,
                decoration: const InputDecoration(labelText: 'Chief Complaint / Clinical Findings'),
              ),
              const SizedBox(height: 12),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  const Text('Treatments / Procedures', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
                  TextButton.icon(
                    onPressed: _openTreatmentPicker,
                    icon: const Icon(Icons.add_circle_outline, size: 17),
                    label: const Text('Browse All Treatments'),
                  ),
                ],
              ),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  'CONSULTATION',
                  'SCALING',
                  'COMPOSITE',
                  'RCT',
                  'NORMAL EXTRACTION',
                  'CROWN PFM',
                  'DENTAL RADIOGRAPHS',
                ].map((item) {
                  final selected = _selectedTreatments.contains(item);
                  return FilterChip(
                    label: Text(
                      item,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: selected ? Colors.white : const Color(0xFF0F172A),
                      ),
                    ),
                    selected: selected,
                    backgroundColor: Colors.white,
                    selectedColor: AppTheme.primaryTeal,
                    checkmarkColor: Colors.white,
                    side: BorderSide(color: selected ? AppTheme.primaryDark : const Color(0xFF94A3B8)),
                    onSelected: (on) {
                      setState(() {
                        if (on) {
                          _addTreatment(item);
                        } else {
                          _removeTreatment(item);
                        }
                      });
                    },
                  );
                }).toList(),
              ),
              if (_selectedTreatments.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: _selectedTreatments
                      .map(
                        (t) => Chip(
                          backgroundColor: const Color(0xFFCCFBF1),
                          side: const BorderSide(color: Color(0xFF5EEAD4)),
                          deleteIconColor: const Color(0xFF0F766E),
                          label: Text(
                            t,
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF0F766E),
                            ),
                          ),
                          onDeleted: () => setState(() => _removeTreatment(t)),
                        ),
                      )
                      .toList(),
                ),
              ],
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: ValueKey('primary_$_primaryProcedure'),
                initialValue: _primaryProcedure,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Primary Procedure (for Rate & Quantity)'),
                items: procedures
                    .map((p) => DropdownMenuItem(value: p, child: Text(p, overflow: TextOverflow.ellipsis)))
                    .toList(),
                onChanged: (val) {
                  if (val == null) return;
                  setState(() {
                    _primaryProcedure = val;
                    if (!_isManualTreatmentPlaceholder(val)) {
                      if (!_selectedTreatments.contains(val)) _selectedTreatments.add(val);
                      if (kTreatmentSuggestedCharges.containsKey(val)) {
                        _treatmentRateCtrl.text = kTreatmentSuggestedCharges[val]!.toStringAsFixed(0);
                      }
                    }
                  });
                },
              ),
              if (showManualTreatmentField) ...[
                const SizedBox(height: 10),
                TextFormField(
                  controller: _manualTreatmentCtrl,
                  decoration: InputDecoration(
                    labelText: 'Enter Treatment / Procedure Manually',
                    suffixIcon: IconButton(
                      icon: const Icon(Icons.add_circle, color: AppTheme.primaryTeal),
                      tooltip: 'Add to treatments list',
                      onPressed: () {
                        final txt = _manualTreatmentCtrl.text.trim();
                        if (txt.isNotEmpty) {
                          _addTreatment(txt);
                          _manualTreatmentCtrl.clear();
                        }
                      },
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              LayoutBuilder(
                builder: (context, constraints) {
                  final consultField = TextFormField(
                    controller: _consultCtrl,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(labelText: '🩺 Consultation Charge (₹)'),
                  );
                  final rateField = TextFormField(
                    controller: _treatmentRateCtrl,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(labelText: '🦷 Treatment Rate (₹)'),
                  );
                  final nosField = SizedBox(
                    width: 72,
                    child: TextFormField(
                      controller: _treatmentNosCtrl,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(labelText: 'Nos'),
                    ),
                  );
                  if (constraints.maxWidth < 420) {
                    return Column(
                      children: [
                        consultField,
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(child: rateField),
                            const SizedBox(width: 10),
                            nosField,
                          ],
                        ),
                      ],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(child: consultField),
                      const SizedBox(width: 10),
                      Expanded(child: rateField),
                      const SizedBox(width: 10),
                      nosField,
                    ],
                  );
                },
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _xrayCtrl,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(labelText: 'X-Ray Charge (₹)'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextFormField(
                      controller: _pharmacyCtrl,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(labelText: 'Pharmacy Charge (₹)'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  const Text('Custom Additional Charges', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                  TextButton.icon(
                    onPressed: () => setState(() => _customRows.add(_CustomChargeRowControllers())),
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text('Add Charge'),
                  ),
                ],
              ),
              ..._customRows.asMap().entries.map((entry) {
                final idx = entry.key;
                final row = entry.value;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 2,
                        child: TextFormField(
                          controller: row.titleCtrl,
                          decoration: const InputDecoration(labelText: 'Charge Name'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextFormField(
                          controller: row.amountCtrl,
                          keyboardType: TextInputType.number,
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(labelText: 'Amount (₹)'),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.delete_outline, color: AppTheme.statusDanger),
                        onPressed: () {
                          setState(() {
                            _customRows.removeAt(idx).dispose();
                          });
                        },
                      ),
                    ],
                  ),
                );
              }),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _advanceCtrl,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        labelText: 'Advance Payment (₹)',
                        hintText: '0',
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _paymentMode,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Payment Mode'),
                      items: ['Cash', 'UPI / Online', 'Card', 'Pending', 'Other (Enter Manually)']
                          .map((m) => DropdownMenuItem(value: m, child: Text(m, overflow: TextOverflow.ellipsis)))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setState(() => _paymentMode = v);
                      },
                    ),
                  ),
                ],
              ),
              if (_paymentMode == 'Other (Enter Manually)') ...[
                const SizedBox(height: 10),
                TextFormField(
                  controller: _manualPaymentModeCtrl,
                  decoration: const InputDecoration(labelText: 'Enter Payment Mode Manually'),
                ),
              ],
              const SizedBox(height: 10),
              TextFormField(
                controller: _notesCtrl,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'Clinical Notes / Prescription / Remarks'),
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppTheme.primarySubtle.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppTheme.primaryLight),
                ),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Total Due', style: TextStyle(fontWeight: FontWeight.w700)),
                        Text(
                          '₹${_totalAmount.toStringAsFixed(2)}',
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: AppTheme.primaryDark),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Advance Paid', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                        Text(
                          '₹${_parseNum(_advanceCtrl).toStringAsFixed(2)}',
                          style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: Color(0xFF0F766E)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Balance Remaining', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                        Text(
                          '₹${_balanceRemaining.toStringAsFixed(2)}',
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (_billError != null) ...[
                const SizedBox(height: 10),
                Text(
                  _billError!,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFFB91C1C)),
                ),
              ],
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                alignment: WrapAlignment.end,
                children: [
                  OutlinedButton.icon(
                    onPressed: _saving ? null : _saveAssessmentOnly,
                    icon: const Icon(Icons.save_outlined, size: 17),
                    label: const Text('Save Assessment'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppTheme.primaryDark,
                      side: const BorderSide(color: AppTheme.primaryTeal),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    ),
                  ),
                  if (widget.visit.status != 'Completed')
                    OutlinedButton.icon(
                      onPressed: _saving ? null : _markCompletedDirectly,
                      icon: const Icon(Icons.check_circle_outline, size: 17),
                      label: const Text('Mark as Completed'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF15803D),
                        side: const BorderSide(color: Color(0xFF16A34A)),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      ),
                    ),
                  ElevatedButton.icon(
                    onPressed: _saving ? null : _generateInvoice,
                    icon: _saving
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(Icons.receipt_long_rounded, size: 18),
                    label: Text(widget.existingInvoice != null ? 'Update & View Invoice' : 'Generate Invoice'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.primaryTeal,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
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
}

