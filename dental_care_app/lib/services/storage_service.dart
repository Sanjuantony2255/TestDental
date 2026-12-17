import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/patient.dart';
import '../models/appointment.dart';
import '../models/invoice.dart';
import '../models/inventory_item.dart';
import 'api_service.dart';

class StorageService extends ChangeNotifier {
  /// A random invoice number that no known invoice uses.
  String newInvoiceId() {
    final prefix = 'INV-${DateFormat('yyyyMMdd').format(DateTime.now())}-';
    final used = _invoices.map((i) => i.id.trim().toUpperCase()).toSet();
    String id;
    int tries = 0;
    do {
      id = '$prefix${1000 + Random().nextInt(9000)}';
    } while (used.contains(id) && ++tries < 200);
    return id;
  }

  /// A fixed number for a billed visit whose sheet row has no invoice number. It stays the same after every sync and
  /// differs between visits.
  static String unnumberedInvoiceId(Patient patient, VisitRecord visit) {
    final key = '${visit.visitId}|${patient.name}|${patient.phone}|${visit.date}|${visit.timestamp}|${visit.amount}';
    final hash = key.codeUnits.fold<int>(7, (h, c) => (h * 31 + c) % 1000000);
    return 'INV-${ApiService.normalizeYmd(visit.date).replaceAll('-', '')}-${hash.toString().padLeft(6, '0')}';
  }

  static final StorageService _instance = StorageService._internal();
  factory StorageService() => _instance;
  StorageService._internal();

  final List<Patient> _patients = [];
  final List<Appointment> _appointments = [];
  final List<Invoice> _invoices = [];
  final List<InventoryItem> _inventory = [];
  final List<Map<String, dynamic>> _paymentOverridesMemory = [];

  String _userRole = 'staff'; // Always opens in staff mode
  bool _initialized = false;

  List<Patient> get patients => List.unmodifiable(_patients);
  List<Appointment> get appointments => List.unmodifiable(_appointments);
  List<Invoice> get invoices => List.unmodifiable(_invoices);
  List<InventoryItem> get inventory => List.unmodifiable(_inventory);

  String get userRole => _userRole;
  bool get isAdmin => _userRole == 'admin';
  bool get isDoctor => _userRole == 'doctor';
  bool get hasDoctorAccess => _userRole == 'admin' || _userRole == 'doctor';

  Future<void> setUserRole(String role) async {
    if (role == 'admin' || role == 'doctor' || role == 'staff') {
      _userRole = role;
    } else {
      _userRole = 'staff';
    }
    notifyListeners();
  }

  Future<void> initialize() async {
    if (_initialized) return;

    try {
      final prefs = await SharedPreferences.getInstance();
      // App always opens in staff mode per clinic security requirements
      _userRole = 'staff';
      try {
        await prefs.remove('manjaly_user_role');
      } catch (_) {}

      final patientsJson = prefs.getString('manjaly_patients');
      final appointmentsJson = prefs.getString('manjaly_appointments');
      final invoicesJson = prefs.getString('manjaly_invoices');
      final inventoryJson = prefs.getString('manjaly_inventory');

      if (patientsJson != null && patientsJson.isNotEmpty) {
        final List list = jsonDecode(patientsJson);
        _patients.clear();
        for (final e in list) {
          final p = Patient.fromJson(e);
          if (!ApiService.isDummyPatient(p.name, p.phone, p.id)) {
            _patients.add(p);
          }
        }
      } else {
        _patients.clear();
      }

      if (appointmentsJson != null && appointmentsJson.isNotEmpty) {
        final List list = jsonDecode(appointmentsJson);
        _appointments.clear();
        for (final e in list) {
          final a = Appointment.fromJson(e);
          if (!ApiService.isDummyAppointment(a.id, a.patientName, a.phone)) {
            _appointments.add(a.copyWith(timeSlot: ApiService.normalizeTimeSlot(a.timeSlot)));
          }
        }
      } else {
        _appointments.clear();
      }

      if (invoicesJson != null && invoicesJson.isNotEmpty) {
        final List list = jsonDecode(invoicesJson);
        _invoices.clear();
        for (final e in list) {
          final i = Invoice.fromJson(e);
          if (!ApiService.isDummyInvoice(i.id, i.patientName, i.phone)) {
            _invoices.add(i);
          }
        }
      } else {
        _invoices.clear();
      }

      if (inventoryJson != null && inventoryJson.isNotEmpty) {
        final List list = jsonDecode(inventoryJson);
        _inventory.clear();
        _inventory.addAll(list.map((e) => InventoryItem.fromJson(e)));
      } else {
        _inventory.clear();
      }

      // Sanitize any previously cached dummy entries from local disk
      _patients.removeWhere((p) => ApiService.isDummyPatient(p.name, p.phone, p.id));
      _appointments.removeWhere((a) => ApiService.isDummyAppointment(a.id, a.patientName, a.phone));
      _invoices.removeWhere((i) => ApiService.isDummyInvoice(i.id, i.patientName, i.phone));
      await _applyPendingIntakeVisits(_patients);
      await _applySavedVisitStatusOverrides(_patients);
      await _applySavedAppointmentDateOverrides(_patients);
      await _applySavedPaymentDetailsOverrides(_patients, _invoices);
      _deduplicatePatientVisits(_patients);
      _deduplicateAppointments();
      _sortRecordsNewestFirst();
    } catch (e) {
      _patients.clear();
      _appointments.clear();
      _invoices.clear();
      _inventory.clear();
    }

    _initialized = true;
    notifyListeners();

    // Auto-sync with connected Google Sheet in background
    syncWithCloud();
  }

  /// Finds a patient by identity (OP, or phone and name) and only then by record ID.
  int _indexOfPatient(Patient patient, [List<Patient>? source]) {
    final list = source ?? _patients;
    final exact = list.indexWhere((p) =>
        ApiService.samePatientIdentity(p, name: patient.name, phone: patient.phone, opNumber: patient.opNumber));
    return exact >= 0 ? exact : list.indexWhere((p) => ApiService.samePatientRecord(p, patient));
  }

  static String _visitYmd(VisitRecord v) =>
      ApiService.normalizeYmd(v.appointmentDate.isNotEmpty ? v.appointmentDate : (v.date.isNotEmpty ? v.date : v.timestamp));
  static bool _isUnbilled(VisitRecord v) => v.amount <= 0 && ApiService.isPlaceholderInvoiceId(v.invoiceId);

  /// True when two records describe one visit: the old backend saved every change as another row with the same
  /// registration time, and one patient can be registered twice for the same doctor and day.
  /// Must match isSameVisit in clinic-core.js.
  static bool _isSameVisit(VisitRecord a, VisitRecord b) {
    if (!_isUnbilled(a) && !_isUnbilled(b)) return false;
    if (a.visitId.isNotEmpty && a.visitId == b.visitId) return true;
    String saved(VisitRecord v) {
      final key = ApiService.sortableTimestamp(v.timestamp);
      return key.endsWith(' 00:00:00') ? '' : key;
    }

    if ((a.visitId.isEmpty || b.visitId.isEmpty) && saved(a).isNotEmpty && saved(a) == saved(b)) return true;
    return _isUnbilled(a) &&
        _isUnbilled(b) &&
        _visitYmd(a).isNotEmpty &&
        _visitYmd(a) == _visitYmd(b) &&
        ApiService.visitStatusPriority(a.status) == ApiService.visitStatusPriority(b.status) &&
        ApiService.sameDoctor(a.doctor, b.doctor);
  }

  static VisitRecord _mergeSameVisit(VisitRecord a, VisitRecord b) {
    final keepB = _isUnbilled(a) != _isUnbilled(b) ? _isUnbilled(a) : (a.visitId.isEmpty && b.visitId.isNotEmpty);
    final main = keepB ? b : a, copy = keepB ? a : b;
    // The copy whose date was moved away from the registration day holds the newer appointment date.
    final registered = ApiService.normalizeYmd(main.timestamp);
    final date = main.visitId.isNotEmpty && copy.visitId.isEmpty
        ? _visitYmd(main)
        : copy.visitId.isNotEmpty && main.visitId.isEmpty
            ? _visitYmd(copy)
            : (_visitYmd(b).isNotEmpty && _visitYmd(b) != registered ? _visitYmd(b) : _visitYmd(a));
    final id = main.visitId.isNotEmpty ? main.visitId : copy.visitId;
    String either(String x, String y) => x.trim().isNotEmpty ? x : y;
    return main.copyWith(
      visitId: id,
      appointmentDate: date.isNotEmpty ? date : main.appointmentDate,
      timestamp: either(main.timestamp, copy.timestamp),
      doctor: either(main.doctor, copy.doctor),
      notes: either(main.notes, copy.notes),
      chiefComplaint: either(main.chiefComplaint, copy.chiefComplaint),
      treatment: either(main.treatment, copy.treatment),
      status: ApiService.visitStatusPriority(copy.status) > ApiService.visitStatusPriority(main.status) ? copy.status : main.status,
      // Remembered so that finishing this visit also finishes its copies in the sheet.
      mergedVisitIds: {copy.visitId, ...main.mergedVisitIds, ...copy.mergedVisitIds}.where((i) => i.isNotEmpty && i != id).toList(),
    );
  }

  static List<VisitRecord> _mergeDuplicateVisits(List<VisitRecord> visits) {
    var list = visits;
    int before;
    do {
      before = list.length;
      final out = <VisitRecord>[];
      for (final v in list) {
        final at = out.indexWhere((o) => _isSameVisit(o, v));
        if (at < 0) {
          out.add(v);
        } else {
          out[at] = _mergeSameVisit(out[at], v);
        }
      }
      list = out;
    } while (list.length < before);
    int rank(VisitRecord v) => ApiService.visitStatusPriority(v.status);
    // Copies without an ID, or already removed, of a visit the doctor has finished.
    return list
        .where((v) => !(_isUnbilled(v) &&
            list.any((w) =>
                !identical(w, v) &&
                _visitYmd(w) == _visitYmd(v) &&
                ApiService.sameDoctor(w.doctor, v.doctor) &&
                ((v.visitId.isEmpty && rank(v) == 0 && (!_isUnbilled(w) || rank(w) > 0)) || (rank(v) == 3 && !_isUnbilled(w))))))
        .toList();
  }

  /// The waiting visit this patient already has with this doctor on this date, if any.
  VisitRecord? findPendingVisit(Patient patient, {required String date, required String doctor}) {
    final at = _indexOfPatient(patient);
    if (at < 0) return null;
    final ymd = ApiService.normalizeYmd(date);
    return _patients[at]
        .visits
        .where((v) =>
            v.visitId.isNotEmpty &&
            _isUnbilled(v) &&
            ApiService.visitStatusPriority(v.status) == 0 &&
            _visitYmd(v) == ymd &&
            ApiService.sameDoctor(v.doctor, doctor))
        .firstOrNull;
  }

  /// Closes the hidden copies of a visit that is being completed, billed, removed or moved.
  Future<void> _closeDuplicateVisits(Patient patient, String visitId) async {
    final at = visitId.isEmpty ? -1 : _indexOfPatient(patient);
    if (at < 0) return;
    final visits = _patients[at].visits;
    final vIdx = visits.indexWhere((v) => v.visitId == visitId);
    if (vIdx < 0 || visits[vIdx].mergedVisitIds.isEmpty) return;
    final ids = visits[vIdx].mergedVisitIds;
    visits[vIdx] = visits[vIdx].copyWith(mergedVisitIds: const []);
    visits.removeWhere((v) => ids.contains(v.visitId));
    for (final id in ids) {
      await _saveVisitStatusOverride(patient: patient, visitId: id, status: 'Removed');
      await _removePendingIntakeVisit(patient: patient, visitId: id);
      await queuePendingRegistration(patient, null,
          action: 'updatePatientVisitStatus', visitId: id, visitStatus: 'Removed', duplicateOnly: true);
    }
  }

  static bool _isOpenAppointment(Appointment a) => a.status != 'Cancelled' && a.status != 'Completed';
  /// The booking registration makes by itself, as long as nobody has given it a real time.
  static bool _isAutoBooking(Appointment a) =>
      a.notes.contains('Scheduled via Registration') && ApiService.normalizeTimeSlot(a.timeSlot) == '10:00';

  static bool _isSameBooking(Appointment a, Appointment b) =>
      _isOpenAppointment(a) &&
      _isOpenAppointment(b) &&
      ApiService.normalizeYmd(a.date) == ApiService.normalizeYmd(b.date) &&
      ApiService.sameDoctor(a.doctor, b.doctor) &&
      ApiService.samePatientIdentity(
        Patient(id: '', opNumber: '', name: a.patientName, phone: a.phone, gender: '', doctor: '', registrationDate: ''),
        name: b.patientName,
        phone: b.phone,
      );

  /// One card per patient, doctor and day. The booking made by hand is kept rather than the automatic 10:00 one.
  static List<Appointment> mergeDuplicateAppointments(List<Appointment> list) {
    final out = <Appointment>[];
    for (final a in list) {
      final at = out.indexWhere((o) => _isSameBooking(o, a));
      if (at < 0) {
        out.add(a);
        continue;
      }
      final o = out[at];
      final keepNew = _isAutoBooking(o) != _isAutoBooking(a)
          ? _isAutoBooking(o)
          : (o.id.startsWith('APT-LOCAL-') && !a.id.startsWith('APT-LOCAL-'));
      final main = keepNew ? a : o, copy = keepNew ? o : a;
      out[at] = main.copyWith(
        duplicateIds: {...main.duplicateIds, ...copy.duplicateIds, copy.id}.where((i) => i.isNotEmpty && i != main.id).toList(),
      );
    }
    return out;
  }

  void _deduplicateAppointments() {
    final merged = mergeDuplicateAppointments(_appointments);
    if (merged.length == _appointments.length) return;
    _appointments
      ..clear()
      ..addAll(merged);
  }

  /// An open booking of this patient with the same doctor on the same date. The automatic 10:00 booking made at
  /// registration does not count: it may still be given a real time.
  Appointment? findExistingBooking(Appointment apt) =>
      _appointments.where((a) => a.id != apt.id && !_isAutoBooking(a) && _isSameBooking(a, apt)).firstOrNull;

  Future<void> _closeDuplicateAppointments(int idx) async {
    final ids = _appointments[idx].duplicateIds;
    if (ids.isEmpty) return;
    _appointments[idx] = _appointments[idx].copyWith(duplicateIds: const []);
    for (final id in ids) {
      await _queueAppointment({'type': 'status', 'id': id, 'status': 'Cancelled'});
    }
  }

  void _deduplicatePatientVisits(List<Patient> targetPatients) {
    for (int pIdx = 0; pIdx < targetPatients.length; pIdx++) {
      var pat = targetPatients[pIdx];
      if (pat.visits.length <= 1) continue;
      final merged = _mergeDuplicateVisits(pat.visits);
      if (merged.length != pat.visits.length) {
        pat = pat.copyWith(
          visits: merged,
          totalVisits: merged.length,
          totalBilled: merged.fold<double>(0.0, (s, v) => s + v.amount),
        );
        targetPatients[pIdx] = pat;
      }
      final billedVisits = pat.visits.where((v) => v.amount > 0 || !ApiService.isPlaceholderInvoiceId(v.invoiceId)).toList();
      if (billedVisits.isEmpty) continue;

      final billedVisitIds = billedVisits.map((v) => v.visitId.trim()).where((id) => id.isNotEmpty).toSet();
      final billedDates = billedVisits
          .map((v) => ApiService.normalizeYmd(v.appointmentDate.isNotEmpty ? v.appointmentDate : v.date))
          .where((d) => d.isNotEmpty)
          .toSet();

      final filtered = <VisitRecord>[];
      for (final v in pat.visits) {
        final isUnbilled = v.amount <= 0 && ApiService.isPlaceholderInvoiceId(v.invoiceId);
        if (isUnbilled) {
          final vid = v.visitId.trim();
          final vDate = ApiService.normalizeYmd(v.appointmentDate.isNotEmpty ? v.appointmentDate : v.date);
          final sameVidAsBilled = vid.isNotEmpty && billedVisitIds.contains(vid);
          final ghostEmptyVidSameDate = vid.isEmpty && vDate.isNotEmpty && billedDates.contains(vDate);
          if (sameVidAsBilled || ghostEmptyVidSameDate) {
            continue;
          }
        }
        filtered.add(v);
      }

      if (filtered.length != pat.visits.length) {
        final totBilled = filtered.fold<double>(0.0, (s, v) => s + v.amount);
        targetPatients[pIdx] = pat.copyWith(
          visits: filtered,
          totalVisits: filtered.length,
          totalBilled: totBilled,
        );
      }
    }
  }

  Future<void> _savePendingIntakeVisit(Patient patient, VisitRecord visit) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('manjaly_pending_intake_visits');
      final List<Map<String, dynamic>> list = [];
      if (raw != null && raw.isNotEmpty) {
        final dec = jsonDecode(raw);
        if (dec is List) {
          for (final item in dec) {
            if (item is Map) list.add(Map<String, dynamic>.from(item));
          }
        }
      }
      final vid = visit.visitId.trim();
      final normDate = ApiService.normalizeYmd(visit.date.isNotEmpty ? visit.date : patient.registrationDate);
      final entry = {
        'visitId': vid,
        'visitDate': normDate,
        'patient': patient.toJson(),
        'visit': visit.toJson(),
      };
      list.removeWhere((item) {
        final iVid = (item['visitId'] ?? '').toString().trim();
        return vid.isNotEmpty && iVid.isNotEmpty && iVid == vid;
      });
      list.add(entry);
      final trimmed = list.length > 200 ? list.sublist(list.length - 200) : list;
      await prefs.setString('manjaly_pending_intake_visits', jsonEncode(trimmed));
    } catch (_) {}
  }

  Future<void> _removePendingIntakeVisit({
    required Patient patient,
    String visitId = '',
    String visitDate = '',
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('manjaly_pending_intake_visits');
      if (raw == null || raw.isEmpty) return;
      final dec = jsonDecode(raw);
      if (dec is! List) return;
      final list = dec.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
      final targetVid = visitId.trim();
      final targetDate = ApiService.normalizeYmd(visitDate);
      bool removed = false;
      list.removeWhere((item) {
        final iVid = (item['visitId'] ?? '').toString().trim();
        if (targetVid.isNotEmpty && iVid.isNotEmpty && iVid == targetVid) {
          removed = true;
          return true;
        }
        return false;
      });
      if (!removed) {
        final idx = list.indexWhere((item) {
          final pMap = item['patient'] is Map ? Map<String, dynamic>.from(item['patient'] as Map) : <String, dynamic>{};
          final samePat = ApiService.samePatientIdentity(
            patient,
            name: (pMap['name'] ?? '').toString(),
            phone: (pMap['phone'] ?? '').toString(),
            opNumber: (pMap['opNumber'] ?? '').toString(),
          );
          final iDate = (item['visitDate'] ?? '').toString().trim();
          if (targetVid.isNotEmpty && (item['visitId'] ?? '').toString().trim().isNotEmpty) return false;
          return samePat && (targetDate.isEmpty || iDate.isEmpty || iDate == targetDate);
        });
        if (idx >= 0) {
          list.removeAt(idx);
        } else if (targetVid.isEmpty && targetDate.isEmpty) {
          final latestIdx = list.lastIndexWhere((item) {
            final pMap = item['patient'] is Map ? Map<String, dynamic>.from(item['patient'] as Map) : <String, dynamic>{};
            return ApiService.samePatientIdentity(
              patient,
              name: (pMap['name'] ?? '').toString(),
              phone: (pMap['phone'] ?? '').toString(),
              opNumber: (pMap['opNumber'] ?? '').toString(),
            );
          });
          if (latestIdx >= 0) list.removeAt(latestIdx);
        }
      }
      await prefs.setString('manjaly_pending_intake_visits', jsonEncode(list));
    } catch (_) {}
  }

  Future<void> _applyPendingIntakeVisits(List<Patient> targetPatients) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('manjaly_pending_intake_visits');
      if (raw == null || raw.isEmpty) return;
      final dec = jsonDecode(raw);
      if (dec is! List || dec.isEmpty) return;

      final List<Map<String, dynamic>> savedOverrides = [];
      final rawOv = prefs.getString('manjaly_visit_status_overrides');
      if (rawOv != null && rawOv.isNotEmpty) {
        final decOv = jsonDecode(rawOv);
        if (decOv is List) {
          for (final o in decOv) {
            if (o is Map) savedOverrides.add(Map<String, dynamic>.from(o));
          }
        }
      }

      final Set<String> claimedCloudVisits = {};
      final List<Map<String, dynamic>> remaining = [];

      for (final rawItem in dec) {
        if (rawItem is! Map) continue;
        final item = Map<String, dynamic>.from(rawItem);
        final pMap = item['patient'] is Map ? Map<String, dynamic>.from(item['patient'] as Map) : null;
        final vMap = item['visit'] is Map ? Map<String, dynamic>.from(item['visit'] as Map) : null;
        if (pMap == null || vMap == null) continue;

        final piPat = Patient.fromJson(pMap);
        final piVisit = VisitRecord.fromJson(vMap);
        final piVid = piVisit.visitId.trim();
        final piDate = ApiService.normalizeYmd(piVisit.date.isNotEmpty ? piVisit.date : piPat.registrationDate);

        final hasExplicitOv = piVid.isNotEmpty &&
            savedOverrides.any((ov) => (ov['visitId'] ?? '').toString().trim() == piVid);
        if (hasExplicitOv) continue;

        // The sheet may have assigned another OP number, so the visit itself is the surest match.
        final byVisit = piVid.isEmpty ? -1 : targetPatients.indexWhere((p) => p.visits.any((v) => v.visitId == piVid));
        final pIdx = byVisit >= 0 ? byVisit : _indexOfPatient(piPat, targetPatients);

        if (pIdx < 0) {
          targetPatients.insert(0, piPat);
          remaining.add(item);
          continue;
        }

        final existing = targetPatients[pIdx];
        final visits = List<VisitRecord>.from(existing.visits);
        if (piVid.isNotEmpty) {
          final exactIdx = visits.indexWhere((v) => v.visitId == piVid);
          if (exactIdx >= 0) {
            final cur = visits[exactIdx];
            final updatedAppt = piVisit.appointmentDate.isNotEmpty ? piVisit.appointmentDate : cur.appointmentDate;
            if (ApiService.visitStatusPriority(cur.status) >= 1) {
              if (updatedAppt.isNotEmpty && updatedAppt != cur.appointmentDate) {
                visits[exactIdx] = cur.copyWith(appointmentDate: updatedAppt);
                targetPatients[pIdx] = existing.copyWith(visits: visits);
              }
              continue;
            }
            visits[exactIdx] = cur.copyWith(
              status: 'Pending',
              appointmentDate: updatedAppt,
            );
            targetPatients[pIdx] = existing.copyWith(visits: visits);
            remaining.add(item);
            continue;
          }
        }

        int unbilledIdx = -1;
        for (int vi = 0; vi < visits.length; vi++) {
          final v = visits[vi];
          final claimKey = '${existing.id}_$vi';
          if (claimedCloudVisits.contains(claimKey)) continue;
          if (v.visitId.isNotEmpty && piVid.isNotEmpty && v.visitId != piVid) continue;
          final vInv = v.invoiceId.trim().toLowerCase();
          final ovForInv = !ApiService.isPlaceholderInvoiceId(vInv) &&
              savedOverrides.any((ov) => (ov['invoiceId'] ?? '').toString().trim().toLowerCase() == vInv);
          if (ovForInv) continue;
          final vd = ApiService.normalizeYmd(v.date);
          if ((piDate.isEmpty || vd.isEmpty || vd == piDate) &&
              v.amount <= 0 &&
              ApiService.visitStatusPriority(v.status) < 2) {
            unbilledIdx = vi;
            break;
          }
        }

        if (unbilledIdx >= 0) {
          claimedCloudVisits.add('${existing.id}_$unbilledIdx');
          final cur = visits[unbilledIdx];
          visits[unbilledIdx] = cur.copyWith(
            visitId: cur.visitId.isNotEmpty ? cur.visitId : piVid,
            status: 'Pending',
            appointmentDate: piVisit.appointmentDate.isNotEmpty ? piVisit.appointmentDate : cur.appointmentDate,
            chiefComplaint: cur.chiefComplaint.isNotEmpty ? cur.chiefComplaint : piVisit.chiefComplaint,
          );
        } else {
          visits.insert(0, piVisit.copyWith(status: 'Pending'));
        }
        targetPatients[pIdx] = existing.copyWith(
          visits: visits,
          totalVisits: visits.length,
        );
        remaining.add(item);
      }

      await prefs.setString('manjaly_pending_intake_visits', jsonEncode(remaining));
    } catch (_) {}
  }

  Future<void> _saveVisitStatusOverride({
    required Patient patient,
    String visitId = '',
    String invoiceId = '',
    String visitDate = '',
    required String status,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('manjaly_visit_status_overrides');
      final List<Map<String, dynamic>> list = [];
      if (raw != null && raw.isNotEmpty) {
        final dec = jsonDecode(raw);
        if (dec is List) {
          for (final item in dec) {
            if (item is Map) list.add(Map<String, dynamic>.from(item));
          }
        }
      }
      final normDate = ApiService.normalizeYmd(visitDate);
      final cleanInv = ApiService.isPlaceholderInvoiceId(invoiceId) ? '' : invoiceId.trim();
      final entry = {
        'visitId': visitId.trim(),
        'invoiceId': cleanInv,
        'opNumber': patient.opNumber.trim(),
        'phone': patient.phone.trim(),
        'fullName': patient.name.trim(),
        'visitDate': normDate,
        'visitStatus': status.trim(),
      };
      list.removeWhere((item) {
        final iVid = (item['visitId'] ?? '').toString().trim();
        if (visitId.trim().isNotEmpty && iVid.isNotEmpty && iVid == visitId.trim()) return true;
        // Two known visits, or a change without a date, must not replace what was saved for another visit.
        if (visitId.trim().isNotEmpty && (iVid.isNotEmpty || normDate.isEmpty)) return false;
        final iInv = (item['invoiceId'] ?? '').toString().trim();
        if (cleanInv.isNotEmpty && iInv.isNotEmpty && iInv.toLowerCase() == cleanInv.toLowerCase()) return true;
        final iDate = (item['visitDate'] ?? '').toString().trim();
        final samePat = ApiService.samePatientIdentity(
          patient,
          name: (item['fullName'] ?? '').toString(),
          phone: (item['phone'] ?? '').toString(),
          opNumber: (item['opNumber'] ?? '').toString(),
        );
        return samePat && (normDate.isEmpty || iDate.isEmpty || iDate == normDate);
      });
      list.add(entry);
      final trimmed = list.length > 300 ? list.sublist(list.length - 300) : list;
      await prefs.setString('manjaly_visit_status_overrides', jsonEncode(trimmed));
    } catch (_) {}
  }

  Future<void> _applySavedVisitStatusOverrides(
    List<Patient> targetPatients, [
    List<Map<String, dynamic>> extraUpdates = const [],
  ]) async {
    if (targetPatients.isEmpty) return;
    final List<Map<String, dynamic>> allOverrides = [];
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('manjaly_visit_status_overrides');
      if (raw != null && raw.isNotEmpty) {
        final dec = jsonDecode(raw);
        if (dec is List) {
          for (final item in dec) {
            if (item is Map) allOverrides.add(Map<String, dynamic>.from(item));
          }
        }
      }
    } catch (_) {}
    allOverrides.addAll(extraUpdates);
    if (allOverrides.isEmpty) return;

    for (final su in allOverrides) {
      final targetStatus = (su['visitStatus'] ?? 'Completed').toString().trim();
      if (targetStatus.isEmpty) continue;
      final vid = (su['visitId'] ?? '').toString().trim();
      final invId = (su['invoiceId'] ?? '').toString().trim();
      final vDate = ApiService.normalizeYmd((su['visitDate'] ?? '').toString());
      final op = (su['opNumber'] ?? '').toString().trim();
      final phone = (su['phone'] ?? '').toString().trim();
      final name = (su['fullName'] ?? '').toString().trim();

      final pIdx = targetPatients.indexWhere(
        (p) => ApiService.samePatientIdentity(p, name: name, phone: phone, opNumber: op),
      );
      if (pIdx < 0) continue;

      final pat = targetPatients[pIdx];
      final visits = List<VisitRecord>.from(pat.visits);
      int vIdx = -1;
      if (vid.isNotEmpty) {
        vIdx = visits.indexWhere((v) => v.visitId == vid);
      }
      if (vIdx < 0 && !ApiService.isPlaceholderInvoiceId(invId)) {
        vIdx = visits.indexWhere((v) => v.invoiceId.toLowerCase() == invId.toLowerCase());
      }
      if (vIdx < 0 && vDate.isNotEmpty) {
        vIdx = visits.indexWhere((v) {
          if (vid.isNotEmpty && v.visitId.isNotEmpty && v.visitId != vid) return false;
          if (vid.isEmpty && ApiService.isPlaceholderInvoiceId(invId) && v.visitId.isNotEmpty) return false;
          return ApiService.normalizeYmd(v.date) == vDate &&
              ApiService.visitStatusPriority(v.status) < ApiService.visitStatusPriority(targetStatus);
        });
        if (vIdx < 0) {
          vIdx = visits.indexWhere((v) {
            if (vid.isNotEmpty && v.visitId.isNotEmpty && v.visitId != vid) return false;
            if (vid.isEmpty && ApiService.isPlaceholderInvoiceId(invId) && v.visitId.isNotEmpty) return false;
            return ApiService.normalizeYmd(v.date) == vDate;
          });
        }
      }
      if (vIdx < 0 && visits.isNotEmpty && vid.isEmpty && ApiService.isPlaceholderInvoiceId(invId) && vDate.isEmpty) {
        vIdx = visits.indexWhere((v) => v.visitId.isEmpty);
      }
      if (vIdx >= 0) {
        if (ApiService.visitStatusPriority(targetStatus) >= ApiService.visitStatusPriority(visits[vIdx].status)) {
          visits[vIdx] = visits[vIdx].copyWith(status: targetStatus);
        }
        targetPatients[pIdx] = pat.copyWith(visits: visits);
      } else if (visits.isEmpty) {
        visits.add(VisitRecord(
          visitId: vid,
          date: vDate.isNotEmpty ? vDate : pat.registrationDate,
          appointmentDate: vDate.isNotEmpty ? vDate : pat.registrationDate,
          doctor: pat.doctor,
          notes: '',
          chiefComplaint: pat.diseaseHistory,
          invoiceId: invId,
          status: targetStatus,
          amount: pat.totalBilled,
        ));
        targetPatients[pIdx] = pat.copyWith(visits: visits, totalVisits: visits.length);
      }
    }
  }

  Future<void> _savePaymentDetailsOverride({
    required Invoice invoice,
    String visitId = '',
  }) async {
    try {
      final cleanInv = ApiService.isPlaceholderInvoiceId(invoice.id) ? '' : invoice.id.trim();
      final vid = visitId.trim();
      if (vid.isEmpty && cleanInv.isEmpty && invoice.advancePayment <= 0 && invoice.balanceRemaining <= 0) {
        return;
      }
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('manjaly_payment_details_overrides');
      final List<Map<String, dynamic>> list = [];
      if (raw != null && raw.isNotEmpty) {
        final dec = jsonDecode(raw);
        if (dec is List) {
          for (final item in dec) {
            if (item is Map) list.add(Map<String, dynamic>.from(item));
          }
        }
      }
      final normDate = ApiService.normalizeYmd(invoice.date);
      final entry = {
        'visitId': vid,
        'invoiceId': cleanInv,
        'opNumber': invoice.opNumber.trim(),
        'phone': invoice.phone.trim(),
        'fullName': invoice.patientName.trim(),
        'visitDate': normDate,
        'totalAmount': invoice.totalAmount,
        'advancePayment': invoice.advancePayment,
        'balanceRemaining': invoice.balanceRemaining,
        'paymentMode': invoice.paymentMode,
        'updatedAt': DateTime.now().millisecondsSinceEpoch,
      };
      String cleanInvKey(String s) => s.trim().toLowerCase().replaceAll(RegExp(r'^inv-'), '');
      final entryInvKey = cleanInvKey(cleanInv);
      list.removeWhere((item) {
        final iVid = (item['visitId'] ?? '').toString().trim();
        if (vid.isNotEmpty && iVid.isNotEmpty && iVid == vid) return true;
        final iInvKey = cleanInvKey((item['invoiceId'] ?? '').toString());
        if (entryInvKey.isNotEmpty && iInvKey.isNotEmpty && iInvKey == entryInvKey) return true;
        final iDate = (item['visitDate'] ?? '').toString().trim();
        final iTot = (item['totalAmount'] as num?)?.toDouble() ?? 0.0;
        final iName = (item['fullName'] ?? '').toString().trim().toLowerCase();
        final iPhone = (item['phone'] ?? '').toString().replaceAll(RegExp(r'\D'), '');
        final pPhone = invoice.phone.replaceAll(RegExp(r'\D'), '');
        final sameName = iName.isNotEmpty && iName == invoice.patientName.trim().toLowerCase();
        final samePhone = iPhone.isNotEmpty && pPhone.isNotEmpty &&
            (iPhone == pPhone || (iPhone.length >= 10 && pPhone.length >= 10 && iPhone.substring(iPhone.length - 10) == pPhone.substring(pPhone.length - 10)));
        return (sameName && (samePhone || pPhone.isEmpty)) &&
            (normDate.isEmpty || iDate.isEmpty || iDate == normDate) &&
            (iTot - invoice.totalAmount).abs() < 1.0;
      });
      list.add(entry);
      final trimmed = list.length > 300 ? list.sublist(list.length - 300) : list;
      _paymentOverridesMemory
        ..clear()
        ..addAll(trimmed);
      await prefs.setString('manjaly_payment_details_overrides', jsonEncode(trimmed));
    } catch (_) {}
  }

  Future<void> _applySavedPaymentDetailsOverrides(
    List<Patient> targetPatients,
    List<Invoice> targetInvoices,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('manjaly_payment_details_overrides');
      if (raw == null || raw.isEmpty) return;
      final dec = jsonDecode(raw);
      if (dec is! List || dec.isEmpty) return;

      final now = DateTime.now().millisecondsSinceEpoch;
      const recentWindowMs = 10 * 60 * 1000;
      final remaining = <Map<String, dynamic>>[];

      String cleanInvKey(String s) => s.trim().toLowerCase().replaceAll(RegExp(r'^inv-'), '');

      for (final rawItem in dec) {
        if (rawItem is! Map) continue;
        final ov = Map<String, dynamic>.from(rawItem);
        final vid = (ov['visitId'] ?? '').toString().trim();
        final invId = (ov['invoiceId'] ?? '').toString().trim();
        final ovInvKey = cleanInvKey(invId);
        final vDate = ApiService.normalizeYmd((ov['visitDate'] ?? '').toString());
        final op = (ov['opNumber'] ?? '').toString().trim();
        final phone = (ov['phone'] ?? '').toString().trim();
        final name = (ov['fullName'] ?? '').toString().trim();
        final ovTot = (ov['totalAmount'] as num?)?.toDouble() ?? 0.0;
        final ovAdv = (ov['advancePayment'] as num?)?.toDouble() ?? 0.0;
        final ovBal = (ov['balanceRemaining'] as num?)?.toDouble() ?? 0.0;
        final ovMode = (ov['paymentMode'] ?? '').toString().trim();
        final updatedAt = (ov['updatedAt'] as num?)?.toInt() ?? 0;
        final isRecent = (now - updatedAt) < recentWindowMs;
        bool matchedCloudExact = false;

        for (int i = 0; i < targetInvoices.length; i++) {
          final inv = targetInvoices[i];
          final cInvKey = cleanInvKey(inv.id);
          final idMatch = ovInvKey.isNotEmpty && cInvKey.isNotEmpty && ovInvKey == cInvKey;
          final cDate = ApiService.normalizeYmd(inv.date);
          final fallbackMatch = ovInvKey.isEmpty &&
              ApiService.samePatientIdentity(
                Patient(id: '', opNumber: op, name: name, phone: phone, gender: '', doctor: '', registrationDate: ''),
                name: inv.patientName,
                phone: inv.phone,
                opNumber: inv.opNumber,
              ) &&
              (vDate.isEmpty || cDate.isEmpty || vDate == cDate) &&
              (ovTot <= 0 || (inv.totalAmount - ovTot).abs() < 1.0);
          if (!idMatch && !fallbackMatch) continue;

          if ((inv.advancePayment - ovAdv).abs() < 0.01 && (inv.balanceRemaining - ovBal).abs() < 0.01) {
            matchedCloudExact = true;
            continue;
          }
          if ((inv.advancePayment <= 0 && inv.balanceRemaining <= 0 && (ovAdv > 0 || ovBal > 0)) || isRecent) {
            targetInvoices[i] = inv.copyWith(
              advancePayment: ovAdv,
              balanceRemaining: ovBal,
              paymentMode: (ovMode.isNotEmpty && inv.paymentMode == 'Cash' && ovMode != 'Cash') ? ovMode : inv.paymentMode,
            );
          }
        }

        for (int pIdx = 0; pIdx < targetPatients.length; pIdx++) {
          final pat = targetPatients[pIdx];
          if (!ApiService.samePatientIdentity(pat, name: name, phone: phone, opNumber: op)) continue;
          final visits = List<VisitRecord>.from(pat.visits);
          bool pChanged = false;
          for (int vIdx = 0; vIdx < visits.length; vIdx++) {
            final v = visits[vIdx];
            final vInvKey = cleanInvKey(v.invoiceId);
            final idMatch = (vid.isNotEmpty && v.visitId == vid) ||
                (ovInvKey.isNotEmpty && vInvKey.isNotEmpty && ovInvKey == vInvKey);
            final vd = ApiService.normalizeYmd(v.date);
            final fallbackMatch = vid.isEmpty && ovInvKey.isEmpty &&
                (vDate.isEmpty || vd.isEmpty || vDate == vd) &&
                (ovTot <= 0 || (v.amount - ovTot).abs() < 1.0);
            if (!idMatch && !fallbackMatch) continue;

            if ((v.advancePayment - ovAdv).abs() < 0.01 && (v.balanceRemaining - ovBal).abs() < 0.01) {
              matchedCloudExact = true;
              continue;
            }
            if ((v.advancePayment <= 0 && v.balanceRemaining <= 0 && (ovAdv > 0 || ovBal > 0)) || isRecent) {
              visits[vIdx] = v.copyWith(
                advancePayment: ovAdv,
                balanceRemaining: ovBal,
                paymentMode: (ovMode.isNotEmpty && v.paymentMode == 'Cash' && ovMode != 'Cash') ? ovMode : v.paymentMode,
              );
              pChanged = true;
            }
          }
          if (pChanged) {
            targetPatients[pIdx] = pat.copyWith(visits: visits);
          }
        }

        if (!matchedCloudExact && (ovAdv > 0 || ovBal > 0 || isRecent)) {
          remaining.add(ov);
        }
      }

      await prefs.setString('manjaly_payment_details_overrides', jsonEncode(remaining));
      _paymentOverridesMemory
        ..clear()
        ..addAll(remaining);
    } catch (_) {}
  }

  /// Synchronously resolves any Invoice against stored invoices, patient visits, and payment overrides
  /// so Advance Paid, Balance Remaining, Total Amount, and charge breakdown never drop to 0.
  Invoice resolveInvoiceWithStoredData(Invoice inv, {Patient? patient}) {
    String cleanInvKey(String s) => s.trim().toLowerCase().replaceAll(RegExp(r'^inv-'), '');
    bool isPlaceholder(String s) {
      final k = cleanInvKey(s);
      return k.isEmpty || k == 'sheet' || k == 'inv-sheet';
    }

    final invKey = cleanInvKey(inv.id);
    final hasValidKey = !isPlaceholder(inv.id);
    final invYmd = ApiService.normalizeYmd(inv.date);

    // 1. Find matching patient profile
    Patient? pat = patient;
    if (pat == null) {
      for (final p in _patients) {
        if (ApiService.samePatientIdentity(p, name: inv.patientName, phone: inv.phone, opNumber: inv.opNumber)) {
          pat = p;
          break;
        }
      }
    }

    // 2. Find matching stored invoice in _invoices
    Invoice? storedInv;
    if (hasValidKey) {
      for (final si in _invoices) {
        if (!isPlaceholder(si.id) && cleanInvKey(si.id) == invKey) {
          storedInv = si;
          break;
        }
      }
    }
    if (storedInv == null) {
      for (final si in _invoices) {
        if (hasValidKey && !isPlaceholder(si.id) && cleanInvKey(si.id) != invKey) continue;
        final samePat = pat != null
            ? ApiService.samePatientIdentity(pat, name: si.patientName, phone: si.phone, opNumber: si.opNumber)
            : (si.patientName.trim().toLowerCase() == inv.patientName.trim().toLowerCase() &&
                si.patientName.trim().isNotEmpty);
        if (!samePat) continue;
        final sYmd = ApiService.normalizeYmd(si.date);
        final dateOk = invYmd.isEmpty || sYmd.isEmpty || invYmd == sYmd;
        final amtOk = inv.totalAmount <= 0 || si.totalAmount <= 0 || (inv.totalAmount - si.totalAmount).abs() < 1.0;
        if (dateOk && amtOk) {
          storedInv = si;
          break;
        }
      }
    }

    // 3. Find matching visit on patient
    VisitRecord? matchedVisit;
    if (pat != null) {
      if (hasValidKey) {
        for (final v in pat.visits) {
          if (!isPlaceholder(v.invoiceId) && cleanInvKey(v.invoiceId) == invKey) {
            matchedVisit = v;
            break;
          }
        }
      }
      if (matchedVisit == null) {
        for (final v in pat.visits) {
          if (hasValidKey && !isPlaceholder(v.invoiceId) && cleanInvKey(v.invoiceId) != invKey) continue;
          final vYmd = ApiService.normalizeYmd(v.date);
          final vApptYmd = ApiService.normalizeYmd(v.appointmentDate);
          final dateMatch = invYmd.isEmpty || vYmd == invYmd || vApptYmd == invYmd;
          final amtMatch = inv.totalAmount <= 0 || v.amount <= 0 || (v.amount - inv.totalAmount).abs() < 1.0;
          if (dateMatch && amtMatch && (v.amount > 0 || v.advancePayment > 0 || v.balanceRemaining > 0)) {
            matchedVisit = v;
            break;
          }
        }
      }
      if (matchedVisit == null) {
        for (final v in pat.visits) {
          if (hasValidKey && !isPlaceholder(v.invoiceId) && cleanInvKey(v.invoiceId) != invKey) continue;
          if (inv.totalAmount > 0 && (v.amount - inv.totalAmount).abs() < 1.0 && (v.advancePayment > 0 || v.balanceRemaining > 0)) {
            matchedVisit = v;
            break;
          }
        }
      }
      if (matchedVisit == null && pat.visits.length == 1 &&
          !(hasValidKey && !isPlaceholder(pat.visits.first.invoiceId) && cleanInvKey(pat.visits.first.invoiceId) != invKey) &&
          (inv.totalAmount <= 0 || (pat.visits.first.amount - inv.totalAmount).abs() < 1.0)) {
        matchedVisit = pat.visits.first;
      }
    }

    // 4. Find matching in-memory payment override
    Map<String, dynamic>? matchedOv;
    for (final ov in _paymentOverridesMemory.reversed) {
      final ovKey = cleanInvKey((ov['invoiceId'] ?? '').toString());
      if (hasValidKey && ovKey.isNotEmpty && ovKey != invKey) continue;
      if (hasValidKey && ovKey.isNotEmpty && ovKey == invKey) {
        matchedOv = ov;
        break;
      }
      final ovName = (ov['fullName'] ?? '').toString().trim();
      final ovPhone = (ov['phone'] ?? '').toString().trim();
      final ovOp = (ov['opNumber'] ?? '').toString().trim();
      final samePat = pat != null
          ? ApiService.samePatientIdentity(pat, name: ovName, phone: ovPhone, opNumber: ovOp)
          : (ovName.toLowerCase() == inv.patientName.trim().toLowerCase() && ovName.isNotEmpty);
      if (!samePat) continue;
      final ovDate = ApiService.normalizeYmd((ov['visitDate'] ?? '').toString());
      final ovTot = (ov['totalAmount'] as num?)?.toDouble() ?? 0.0;
      if ((invYmd.isEmpty || ovDate.isEmpty || invYmd == ovDate) &&
          (inv.totalAmount <= 0 || ovTot <= 0 || (inv.totalAmount - ovTot).abs() < 1.0)) {
        matchedOv = ov;
        break;
      }
    }

    double pickPos(List<double> cands) {
      for (final c in cands) {
        if (c > 0) return c;
      }
      return 0.0;
    }

    final total = pickPos([
      inv.totalAmount,
      storedInv?.totalAmount ?? 0.0,
      matchedVisit?.amount ?? 0.0,
      (matchedOv?['totalAmount'] as num?)?.toDouble() ?? 0.0,
    ]);
    final consult = pickPos([
      inv.consultationCharge,
      storedInv?.consultationCharge ?? 0.0,
      matchedVisit?.consultationCharge ?? 0.0,
    ]);
    final xray = pickPos([
      inv.xrayCharge,
      storedInv?.xrayCharge ?? 0.0,
      matchedVisit?.xrayCharge ?? 0.0,
    ]);
    final pharm = pickPos([
      inv.pharmacyCharge,
      storedInv?.pharmacyCharge ?? 0.0,
      matchedVisit?.pharmacyCharge ?? 0.0,
    ]);
    final customs = inv.customCharges.isNotEmpty
        ? inv.customCharges
        : (storedInv != null && storedInv.customCharges.isNotEmpty
            ? storedInv.customCharges
            : (matchedVisit?.customCharges ?? const <CustomChargeItem>[]));
    final customSum = customs.fold<double>(0.0, (s, c) => s + c.amount);
    final known = consult + xray + pharm + customSum;
    final tCharge = known >= total ? 0.0 : (total - known);

    final ovAdv = (matchedOv?['advancePayment'] as num?)?.toDouble() ?? 0.0;
    final ovBal = (matchedOv?['balanceRemaining'] as num?)?.toDouble() ?? 0.0;
    final ovTot = (matchedOv?['totalAmount'] as num?)?.toDouble() ?? 0.0;
    final ovMode = (matchedOv?['paymentMode'] ?? '').toString().trim();
    final ovUpdatedAt = (matchedOv?['updatedAt'] as num?)?.toInt() ?? 0;
    final isOvRecent = matchedOv != null &&
        (DateTime.now().millisecondsSinceEpoch - ovUpdatedAt) < (30 * 60 * 1000) &&
        (ovTot <= 0 || (ovTot - total).abs() < 1.0);

    bool hasPay(double a, double b, String m) => a > 0 || b > 0 || m.toLowerCase().contains('pending');

    double adv = inv.advancePayment;
    double bal = inv.balanceRemaining;
    String mode = inv.paymentMode;

    if (isOvRecent) {
      adv = ovAdv;
      bal = ovBal;
      if (ovMode.isNotEmpty) mode = ovMode;
    } else if (hasPay(inv.advancePayment, inv.balanceRemaining, inv.paymentMode)) {
      adv = inv.advancePayment;
      bal = inv.balanceRemaining;
      mode = inv.paymentMode;
    } else if (storedInv != null && hasPay(storedInv.advancePayment, storedInv.balanceRemaining, storedInv.paymentMode)) {
      adv = storedInv.advancePayment;
      bal = storedInv.balanceRemaining;
      if (storedInv.paymentMode.isNotEmpty) mode = storedInv.paymentMode;
    } else if (matchedVisit != null && hasPay(matchedVisit.advancePayment, matchedVisit.balanceRemaining, matchedVisit.paymentMode)) {
      adv = matchedVisit.advancePayment;
      bal = matchedVisit.balanceRemaining;
      if (matchedVisit.paymentMode.isNotEmpty) mode = matchedVisit.paymentMode;
    } else if (matchedOv != null) {
      adv = ovAdv;
      bal = ovBal;
      if (ovMode.isNotEmpty) mode = ovMode;
    }

    if (mode == 'Cash' || mode.isEmpty) {
      if (storedInv != null && storedInv.paymentMode.isNotEmpty && storedInv.paymentMode != 'Cash') {
        mode = storedInv.paymentMode;
      } else if (matchedVisit != null && matchedVisit.paymentMode.isNotEmpty && matchedVisit.paymentMode != 'Cash') {
        mode = matchedVisit.paymentMode;
      } else if (ovMode.isNotEmpty) {
        mode = ovMode;
      }
    }

    if (total > 0 && adv >= total) {
      bal = 0.0;
    } else if ((adv > 0 || mode.toLowerCase().contains('pending')) && bal <= 0) {
      bal = (total - adv).clamp(0.0, double.infinity);
    } else if (adv > 0 && adv + bal > total + 0.01) {
      bal = (total - adv).clamp(0.0, double.infinity);
    }

    final op = inv.opNumber.isNotEmpty
        ? inv.opNumber
        : (storedInv?.opNumber.isNotEmpty == true ? storedInv!.opNumber : (pat?.opNumber ?? ''));
    final addr = inv.address.isNotEmpty
        ? inv.address
        : (storedInv?.address.isNotEmpty == true ? storedInv!.address : (pat?.address ?? ''));
    final treat = inv.treatment.isNotEmpty
        ? inv.treatment
        : (storedInv?.treatment.isNotEmpty == true
            ? storedInv!.treatment
            : ((matchedVisit != null && matchedVisit.treatmentText.isNotEmpty)
                ? matchedVisit.treatmentText
                : ''));
    final tNos = inv.treatmentNos > 0 ? inv.treatmentNos : (storedInv?.treatmentNos ?? 1);
    final tRate = inv.treatmentRate > 0 ? inv.treatmentRate : (tNos > 0 ? (tCharge / tNos) : tCharge);

    return inv.copyWith(
      opNumber: op,
      address: addr,
      treatment: treat,
      treatmentCharge: tCharge,
      treatmentNos: tNos,
      treatmentRate: tRate,
      consultationCharge: consult,
      xrayCharge: xray,
      pharmacyCharge: pharm,
      customCharges: customs,
      totalAmount: total,
      advancePayment: adv,
      balanceRemaining: bal,
      paymentMode: mode.isNotEmpty ? mode : 'Cash',
    );
  }

  void _sortRecordsNewestFirst() {
    String visitKey(VisitRecord v) => ApiService.sortableTimestamp(
        v.timestamp.isNotEmpty ? v.timestamp : (v.appointmentDate.isNotEmpty ? v.appointmentDate : v.date));
    for (int i = 0; i < _patients.length; i++) {
      final p = _patients[i];
      if (p.visits.length > 1) {
        final sorted = List<VisitRecord>.from(p.visits)
          ..sort((a, b) => visitKey(b).compareTo(visitKey(a)));
        _patients[i] = p.copyWith(visits: sorted);
      }
    }
    String patientKey(Patient p) {
      String best = ApiService.sortableTimestamp(p.registrationDate);
      for (final v in p.visits) {
        final vk = visitKey(v);
        if (vk.compareTo(best) > 0) best = vk;
      }
      return best;
    }
    _patients.sort((a, b) => patientKey(b).compareTo(patientKey(a)));
    _invoices.sort((a, b) {
      final dCmp = ApiService.sortableTimestamp(b.date).compareTo(ApiService.sortableTimestamp(a.date));
      if (dCmp != 0) return dCmp;
      return b.id.compareTo(a.id);
    });
  }

  Future<void> _saveAppointmentDateOverride({
    required Patient patient,
    String visitId = '',
    String invoiceId = '',
    String previousDate = '',
    required String appointmentDate,
  }) async {
    try {
      final normAppt = ApiService.normalizeYmd(appointmentDate);
      if (normAppt.isEmpty) return;
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('manjaly_appointment_date_overrides');
      final List<Map<String, dynamic>> list = [];
      if (raw != null && raw.isNotEmpty) {
        final dec = jsonDecode(raw);
        if (dec is List) {
          for (final item in dec) {
            if (item is Map) list.add(Map<String, dynamic>.from(item));
          }
        }
      }
      final normPrev = ApiService.normalizeYmd(previousDate);
      final cleanInv = ApiService.isPlaceholderInvoiceId(invoiceId) ? '' : invoiceId.trim();
      final entry = {
        'visitId': visitId.trim(),
        'invoiceId': cleanInv,
        'opNumber': patient.opNumber.trim(),
        'phone': patient.phone.trim(),
        'fullName': patient.name.trim(),
        'previousDate': normPrev,
        'appointmentDate': normAppt,
      };
      list.removeWhere((item) {
        final iVid = (item['visitId'] ?? '').toString().trim();
        if (visitId.trim().isNotEmpty && iVid.isNotEmpty && iVid == visitId.trim()) return true;
        final iInv = (item['invoiceId'] ?? '').toString().trim();
        if (cleanInv.isNotEmpty && iInv.isNotEmpty && iInv.toLowerCase() == cleanInv.toLowerCase()) return true;
        final iDate = (item['previousDate'] ?? '').toString().trim();
        final samePat = ApiService.samePatientIdentity(
          patient,
          name: (item['fullName'] ?? '').toString(),
          phone: (item['phone'] ?? '').toString(),
          opNumber: (item['opNumber'] ?? '').toString(),
        );
        return samePat && (normPrev.isEmpty || iDate.isEmpty || iDate == normPrev);
      });
      list.add(entry);
      final trimmed = list.length > 300 ? list.sublist(list.length - 300) : list;
      await prefs.setString('manjaly_appointment_date_overrides', jsonEncode(trimmed));
    } catch (_) {}
  }

  Future<void> _applySavedAppointmentDateOverrides(
    List<Patient> targetPatients, [
    List<Map<String, dynamic>> extraUpdates = const [],
    bool fromCloud = false,
  ]) async {
    if (targetPatients.isEmpty) return;
    const key = 'manjaly_appointment_date_overrides';
    final allOverrides = [...await _readQueue(key), ...extraUpdates];
    // Once the sheet shows the new date the override is done; kept longer, it would undo later changes made elsewhere.
    final settled = <String>{};
    if (allOverrides.isEmpty) return;

    for (final ov in allOverrides) {
      final apptDate = ApiService.normalizeYmd((ov['appointmentDate'] ?? '').toString());
      if (apptDate.isEmpty) continue;
      final vid = (ov['visitId'] ?? '').toString().trim();
      final invId = (ov['invoiceId'] ?? '').toString().trim();
      final prevDate = ApiService.normalizeYmd((ov['previousDate'] ?? '').toString());
      final op = (ov['opNumber'] ?? '').toString().trim();
      final phone = (ov['phone'] ?? '').toString().trim();
      final name = (ov['fullName'] ?? '').toString().trim();

      final pIdx = targetPatients.indexWhere(
        (p) => ApiService.samePatientIdentity(p, name: name, phone: phone, opNumber: op),
      );
      if (pIdx < 0) continue;

      final pat = targetPatients[pIdx];
      final visits = List<VisitRecord>.from(pat.visits);
      int vIdx = -1;
      if (vid.isNotEmpty) {
        vIdx = visits.indexWhere((v) => v.visitId == vid);
      }
      if (vIdx < 0 && !ApiService.isPlaceholderInvoiceId(invId)) {
        vIdx = visits.indexWhere((v) => v.invoiceId.toLowerCase() == invId.toLowerCase());
      }
      if (vIdx < 0 && prevDate.isNotEmpty) {
        vIdx = visits.indexWhere((v) {
          if (vid.isNotEmpty && v.visitId.isNotEmpty && v.visitId != vid) return false;
          final vd = ApiService.normalizeYmd(v.appointmentDate.isNotEmpty ? v.appointmentDate : v.date);
          return vd == prevDate || ApiService.normalizeYmd(v.date) == prevDate;
        });
      }
      if (vIdx < 0 && visits.length == 1 && (vid.isEmpty || visits.first.visitId.isEmpty)) {
        vIdx = 0;
      }
      if (vIdx >= 0) {
        if (ApiService.normalizeYmd(visits[vIdx].appointmentDate) == apptDate) settled.add(jsonEncode(ov));
        visits[vIdx] = visits[vIdx].copyWith(appointmentDate: apptDate);
        targetPatients[pIdx] = pat.copyWith(visits: visits);
      } else if (visits.isEmpty) {
        visits.add(VisitRecord(
          visitId: vid,
          date: prevDate.isNotEmpty ? prevDate : pat.registrationDate,
          appointmentDate: apptDate,
          doctor: pat.doctor,
          notes: '',
          chiefComplaint: pat.diseaseHistory,
          invoiceId: invId,
          status: 'Pending',
          amount: pat.totalBilled,
        ));
        targetPatients[pIdx] = pat.copyWith(visits: visits, totalVisits: visits.length);
      }
    }
    if (fromCloud && settled.isNotEmpty) {
      await _editQueue(key, (queue) => queue.removeWhere((ov) => settled.contains(jsonEncode(ov))));
    }
  }

  static const _queueKey = 'manjaly_pending_registrations';
  static const _appointmentQueueKey = 'manjaly_pending_appointments';

  int _queueChanges = 0;

  Future<List<Map<String, dynamic>>> _readQueue(String key) async =>
      _decodeQueue((await SharedPreferences.getInstance()).getString(key));

  List<Map<String, dynamic>> _decodeQueue(String? raw) {
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return decoded.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    } catch (_) {
      return [];
    }
  }

  /// Changes a stored queue in one step. Nothing is awaited between reading and writing, so an entry added while
  /// another is being uploaded is never overwritten.
  Future<void> _editQueue(String key, void Function(List<Map<String, dynamic>> queue) change) async {
    final prefs = await SharedPreferences.getInstance();
    final queue = _decodeQueue(prefs.getString(key));
    change(queue);
    if (key == _queueKey || key == _appointmentQueueKey) _queueChanges++;
    await prefs.setString(key, jsonEncode(queue));
  }

  String _newQueueId() => '${DateTime.now().microsecondsSinceEpoch}-${Random().nextInt(1 << 30)}';

  /// Queues a registration or treatment/status update for Google Sheets. Returns the queue entry's ID.
  Future<String> queuePendingRegistration(
    Patient patient,
    Invoice? invoice, {
    String action = 'patientRegistration',
    bool staffIntakeOnly = false,
    String visitId = '',
    String invoiceNo = '',
    String visitStatus = '',
    String visitDate = '',
    String appointmentDate = '',
    String chiefComplaint = '',
    bool includeMedical = true,
    bool duplicateOnly = false,
  }) async {
    String keyOf(Map<String, dynamic> e) {
      final action = e['action'] ?? 'patientRegistration';
      final vid = (e['visitId'] ?? '').toString();
      if (vid.isNotEmpty) return '${action}_$vid';
      final inv = e['invoice'] is Map ? (e['invoice']['id'] ?? '').toString() : '';
      final no = inv.isNotEmpty ? inv : (e['invoiceNo'] ?? '').toString();
      if (no.isNotEmpty) return '${action}_$no';
      final pat = e['patient'] is Map ? e['patient'] as Map : const {};
      return '${action}_${pat['id']}_${pat['name']}_${e['visitDate'] ?? ''}';
    }

    final entry = <String, dynamic>{
      'qid': _newQueueId(),
      'action': action,
      'staffIntakeOnly': staffIntakeOnly,
      'visitId': visitId,
      'invoiceNo': invoiceNo,
      'visitStatus': visitStatus,
      'visitDate': visitDate,
      'appointmentDate': appointmentDate,
      'chiefComplaint': chiefComplaint,
      'includeMedical': includeMedical,
      if (duplicateOnly) 'duplicateOnly': true,
      'patient': patient.toJson(),
      if (invoice != null) 'invoice': invoice.toJson(),
    };
    await _editQueue(_queueKey, (queue) {
      queue.removeWhere((e) => keyOf(e) == keyOf(entry));
      queue.add(entry);
    });
    return entry['qid'] as String;
  }

  /// Stores a change on this phone first, then sends everything waiting in order. True when this change reached the
  /// sheet; otherwise it stays queued for the next sync, even if the app is closed.
  Future<bool> submitOrQueue(
    Patient patient,
    Invoice? invoice, {
    String action = 'patientRegistration',
    bool staffIntakeOnly = false,
    String visitId = '',
    String invoiceNo = '',
    String visitStatus = '',
    String visitDate = '',
    String appointmentDate = '',
    String chiefComplaint = '',
    bool includeMedical = true,
  }) async {
    final qid = await queuePendingRegistration(
      patient,
      invoice,
      action: action,
      staffIntakeOnly: staffIntakeOnly,
      visitId: visitId,
      invoiceNo: invoiceNo,
      visitStatus: visitStatus,
      visitDate: visitDate,
      appointmentDate: appointmentDate,
      chiefComplaint: chiefComplaint,
      includeMedical: includeMedical,
    );
    final wasRunning = _flushRunning != null;
    await flushPendingRegistrations();
    Future<bool> waiting() async => (await _readQueue(_queueKey)).any((e) => e['qid'] == qid);
    if (wasRunning && await waiting()) await flushPendingRegistrations();
    return !await waiting();
  }

  Future<void>? _flushRunning;

  /// Sends queued registrations, treatments and status updates in order. Only one run is active at a time.
  Future<void> flushPendingRegistrations() =>
      _flushRunning ??= _runFlush().whenComplete(() => _flushRunning = null);

  Future<void> _runFlush() async {
    try {
      await _editQueue(_queueKey, (queue) {
        for (final e in queue) {
          e['qid'] ??= _newQueueId(); // entries written by older versions
        }
      });
      final tried = <String>{};
      final blockedVisits = <String>{};
      while (true) {
        // Read again every time: entries may have been added or replaced during the last upload.
        final item = (await _readQueue(_queueKey)).where((e) => !tried.contains(e['qid'])).firstOrNull;
        if (item == null) return;
        final qid = item['qid'] as String;
        tried.add(qid);
        final vid = (item['visitId'] ?? '').toString();
        // Later changes to a visit only make sense after the earlier ones arrived.
        if (vid.isNotEmpty && blockedVisits.contains(vid)) continue;

        Map<String, dynamic>? res;
        Patient? p;
        Invoice? inv;
        try {
          p = Patient.fromJson(Map<String, dynamic>.from(item['patient'] as Map));
          inv = item['invoice'] is Map ? Invoice.fromJson(Map<String, dynamic>.from(item['invoice'] as Map)) : null;
          res = await _sendQueued(item, p, inv);
        } catch (e) {
          debugPrint('Queued upload failed: $e');
          res = {'status': 'error'};
        }
        if (res == null) return; // offline: keep everything, in order
        if (res['status'] == 'error') {
          if (vid.isNotEmpty) blockedVisits.add(vid);
          continue;
        }
        await _editQueue(_queueKey, (queue) => queue.removeWhere((e) => e['qid'] == qid));
        final serverOp =
            (res['invoice'] is Map ? res['invoice']['opNumber'] : res['opNumber'])?.toString().trim() ?? '';
        if (p != null && serverOp.isNotEmpty && serverOp != p.opNumber) {
          await updatePatientAndInvoiceOp(p.id, inv?.id ?? '', serverOp, patient: p);
        }
      }
    } catch (e) {
      debugPrint('Queue flush stopped: $e');
    }
  }

  Future<Map<String, dynamic>?> _sendQueued(Map<String, dynamic> item, Patient p, Invoice? inv) {
    String text(String key) => (item[key] ?? '').toString();
    final vid = text('visitId');
    final vStatus = text('visitStatus');
    final invoiceNo = text('invoiceNo').isNotEmpty ? text('invoiceNo') : (inv?.id ?? '');
    switch ((item['action'] ?? 'patientRegistration').toString()) {
      case 'updatePatientVisitStatus':
        return ApiService.updatePatientVisitStatusOnline(
          visitId: vid,
          invoiceNo: invoiceNo,
          opNumber: p.opNumber,
          phone: p.phone,
          fullName: p.name,
          visitDate: text('visitDate'),
          visitStatus: vStatus.isNotEmpty ? vStatus : 'Completed',
          duplicateOnly: item['duplicateOnly'] == true,
        );
      case 'updatePatientAppointmentDate':
        return ApiService.updatePatientAppointmentDateOnline(
          visitId: vid,
          invoiceNo: invoiceNo,
          opNumber: p.opNumber,
          phone: p.phone,
          fullName: p.name,
          previousDate: text('visitDate'),
          appointmentDate: ApiService.normalizeYmd(text('appointmentDate')),
        );
      case 'saveClinicalAssessment':
        return ApiService.saveClinicalAssessmentOnline(
          visitId: vid,
          invoiceNo: invoiceNo,
          opNumber: p.opNumber,
          phone: p.phone,
          fullName: p.name,
          visitDate: text('visitDate'),
          doctorConsulted: p.doctor,
          medicalHistory: p.medicalHistory,
          drugAllergies: p.drugAllergies,
          chiefComplaint: text('chiefComplaint'),
        );
      case 'completePatientTreatment' when inv != null:
        return ApiService.completePatientTreatmentOnline(
          patient: p,
          invoice: inv,
          visitId: vid,
          visitStatus: vStatus.isNotEmpty ? vStatus : 'Invoice Generated',
          chiefComplaint: text('chiefComplaint'),
          appointmentDate: ApiService.normalizeYmd(text('appointmentDate')),
          includeMedical: item['includeMedical'] != false,
        );
      default:
        return ApiService.syncRegistrationOnlineWithResult(
          p,
          inv,
          staffIntakeOnly: item['staffIntakeOnly'] == true,
          visitId: vid,
          visitStatus: vStatus,
          chiefComplaint: text('chiefComplaint'),
        );
    }
  }

  /// Updates local patient and invoice OP number when Google Sheets returns a canonical fixed OP.
  Future<void> updatePatientAndInvoiceOp(
    String patientId,
    String invoiceId,
    String opNumber, {
    Patient? patient,
  }) async {
    final trimmedOp = opNumber.trim();
    if (trimmedOp.isEmpty) return;
    bool changed = false;
    final pIdx = patient != null ? _indexOfPatient(patient) : _patients.indexWhere((p) => p.id == patientId);
    if (pIdx >= 0) {
      final old = patient ?? _patients[pIdx];
      _patients[pIdx] = _patients[pIdx].copyWith(opNumber: trimmedOp);
      changed = true;
      await _renameStoredOp(old, trimmedOp);
    }
    final iIdx = invoiceId.isEmpty ? -1 : _invoices.indexWhere((i) => i.id == invoiceId);
    if (iIdx >= 0) {
      _invoices[iIdx] = _invoices[iIdx].copyWith(opNumber: trimmedOp);
      changed = true;
    }
    if (changed) {
      await _persist();
      notifyListeners();
    }
  }

  /// Waiting uploads and saved local changes still name the old OP number; left so, they would no longer match.
  Future<void> _renameStoredOp(Patient old, String newOp) async {
    String clean(String s) => s.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    final oldKey = ApiService.normalizeOpKey(old.opNumber);
    for (final key in const [
      _queueKey,
      'manjaly_pending_intake_visits',
      'manjaly_visit_status_overrides',
      'manjaly_appointment_date_overrides',
      'manjaly_payment_details_overrides',
    ]) {
      await _editQueue(key, (queue) {
        for (final item in queue) {
          final holder = item['patient'] is Map ? item['patient'] as Map : item;
          final name = (holder['name'] ?? holder['fullName'] ?? '').toString();
          final op = (holder['opNumber'] ?? '').toString();
          if (clean(name).isEmpty || clean(name) != clean(old.name)) continue;
          if (op.trim().isNotEmpty && ApiService.normalizeOpKey(op) != oldKey) continue;
          if (op.trim().isEmpty && (holder['phone'] ?? '').toString() != old.phone) continue;
          holder['opNumber'] = newOp;
          if (item['invoice'] is Map) (item['invoice'] as Map)['opNumber'] = newOp;
        }
      });
    }
  }

  /// Clears all local clinic records including all invoices and details (used after Admin Force Delete All).
  Future<void> clearAllDataLocally() async {
    _patients.clear();
    _appointments.clear();
    _invoices.clear();
    _paymentOverridesMemory.clear();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('manjaly_patients');
      await prefs.remove('manjaly_appointments');
      await prefs.remove('manjaly_invoices');
      await prefs.remove(_queueKey);
      await prefs.remove(_appointmentQueueKey);
      await prefs.remove('manjaly_visit_status_overrides');
      await prefs.remove('manjaly_appointment_date_overrides');
      await prefs.remove('manjaly_pending_intake_visits');
      await prefs.remove('manjaly_payment_details_overrides');
    } catch (_) {}
    await _persist();
    notifyListeners();
  }

  /// Syncs app state directly with connected Google Sheet cloud database
  ///
  /// One sync runs at a time. A request made meanwhile waits for a fresh run, since the current one may have read
  /// the sheet before the caller's change arrived.
  Future<bool> syncWithCloud() {
    final running = _syncRunning;
    if (running == null) {
      return _syncRunning = _runSync().then((ok) {
        if (_lastSyncOk != ok) {
          _lastSyncOk = ok;
          notifyListeners();
        }
        return ok;
      }).whenComplete(() => _syncRunning = null);
    }
    return _syncNext ??= running.then((_) {
      _syncNext = null;
      return syncWithCloud();
    });
  }

  /// Result of the latest sync: null until the first one finishes.
  bool? get lastSyncOk => _lastSyncOk;
  bool? _lastSyncOk;

  Future<bool>? _syncRunning;
  Future<bool>? _syncNext;

  Future<bool> _runSync() async {
    try {
      await flushPendingRegistrations();
      await flushPendingAppointments();
      // Something saved while the sheet was being read may be missing from that copy, so read it again.
      int seen;
      int reads = 0;
      Map<String, dynamic> data;
      do {
        seen = _queueChanges;
        data = await ApiService.fetchCloudData();
      } while (seen != _queueChanges && ++reads < 3);
      final cloudPatients = data['patients'] as List<Patient>? ?? [];
      final cloudAppointments = data['appointments'] as List<Appointment>? ?? [];
      final cloudInvoices = data['invoices'] as List<Invoice>? ?? [];
      final cloudInventory = data['inventory'] as List<InventoryItem>? ?? [];
      final bool patientsCloudOk = data['patientsCloudOk'] == true;
      final bool appointmentsCloudOk = data['appointmentsCloudOk'] == true;
      final bool invoicesCloudOk = data['invoicesCloudOk'] == true;

      // Load any still-unsynced offline registrations & status/date overrides so they are not lost while offline
      final List<(Patient, String)> pendingPatients = [];
      final List<Patient> pendingAssessments = [];
      final List<Invoice> pendingInvoices = [];
      final List<Map<String, dynamic>> pendingStatusUpdates = [];
      final List<Map<String, dynamic>> pendingDateUpdates = [];
      try {
        final prefs = await SharedPreferences.getInstance();
        final rawPending = prefs.getString(_queueKey);
        if (rawPending != null && rawPending.isNotEmpty) {
          final decoded = jsonDecode(rawPending);
          if (decoded is List) {
            for (final item in decoded) {
              if (item is Map) {
                final act = (item['action'] ?? 'patientRegistration').toString();
                if (act == 'updatePatientVisitStatus') {
                  final pMap = item['patient'] is Map ? Map<String, dynamic>.from(item['patient'] as Map) : <String, dynamic>{};
                  final invMap = item['invoice'] is Map ? Map<String, dynamic>.from(item['invoice'] as Map) : <String, dynamic>{};
                  pendingStatusUpdates.add({
                    'visitId': (item['visitId'] ?? '').toString(),
                    'invoiceId': (invMap['id'] ?? item['invoiceNo'] ?? '').toString(),
                    'opNumber': (pMap['opNumber'] ?? '').toString(),
                    'phone': (pMap['phone'] ?? '').toString(),
                    'fullName': (pMap['name'] ?? '').toString(),
                    'visitDate': (item['visitDate'] ?? '').toString(),
                    'visitStatus': (item['visitStatus'] ?? 'Completed').toString(),
                  });
                  continue;
                }
                if (act == 'updatePatientAppointmentDate') {
                  final pMap = item['patient'] is Map ? Map<String, dynamic>.from(item['patient'] as Map) : <String, dynamic>{};
                  final invMap = item['invoice'] is Map ? Map<String, dynamic>.from(item['invoice'] as Map) : <String, dynamic>{};
                  pendingDateUpdates.add({
                    'visitId': (item['visitId'] ?? '').toString(),
                    'invoiceId': (invMap['id'] ?? item['invoiceNo'] ?? '').toString(),
                    'opNumber': (pMap['opNumber'] ?? '').toString(),
                    'phone': (pMap['phone'] ?? '').toString(),
                    'fullName': (pMap['name'] ?? '').toString(),
                    'previousDate': (item['visitDate'] ?? '').toString(),
                    'appointmentDate': ApiService.normalizeYmd((item['appointmentDate'] ?? '').toString()),
                  });
                  continue;
                }
                if (item['patient'] is! Map) continue;
                final queuedPatient = Patient.fromJson(Map<String, dynamic>.from(item['patient'] as Map));
                if (act == 'saveClinicalAssessment') {
                  pendingAssessments.add(queuedPatient);
                  continue;
                }
                pendingPatients.add((queuedPatient, (item['visitId'] ?? '').toString()));
                if (item['invoice'] is Map && item['staffIntakeOnly'] != true) {
                  pendingInvoices.add(Invoice.fromJson(Map<String, dynamic>.from(item['invoice'] as Map)));
                }
              }
            }
          }
        }
      } catch (_) {}

      // Purge any dummy data
      _patients.removeWhere((p) => ApiService.isDummyPatient(p.name, p.phone, p.id));
      _appointments.removeWhere((a) => ApiService.isDummyAppointment(a.id, a.patientName, a.phone));
      _invoices.removeWhere((i) => ApiService.isDummyInvoice(i.id, i.patientName, i.phone));

      // Helper function to clean invoice ID for reliable matching
      String cleanInvId(String s) => s.trim().toLowerCase().replaceAll(RegExp(r'^inv-'), '');

      if (patientsCloudOk) {
        final mergedPatients = List<Patient>.from(cloudPatients);
        final localVisits = {
          for (final p in _patients)
            for (final v in p.visits)
              if (v.visitId.isNotEmpty) v.visitId: v,
        };
        for (final (pp, queuedVisitId) in pendingPatients) {
          final byVisit = queuedVisitId.isEmpty
              ? -1
              : mergedPatients.indexWhere((p) => p.visits.any((v) => v.visitId == queuedVisitId));
          final exIdx = byVisit >= 0 ? byVisit : _indexOfPatient(pp, mergedPatients);
          if (exIdx >= 0) {
            final ex = mergedPatients[exIdx];
            final mergedVisits = List<VisitRecord>.from(ex.visits);
            for (final queued in pp.visits) {
              if (queuedVisitId.isNotEmpty && queued.visitId != queuedVisitId) continue;
              // This phone's copy is newer than both the sheet and the snapshot taken when the upload was queued.
              final pv = localVisits[queued.visitId] ?? queued;
              final pClean = cleanInvId(pv.invoiceId);
              final at = mergedVisits.indexWhere((v) =>
                  (pv.visitId.isNotEmpty && v.visitId == pv.visitId) ||
                  (!ApiService.isPlaceholderInvoiceId(pv.invoiceId) && cleanInvId(v.invoiceId) == pClean));
              if (at >= 0) {
                mergedVisits[at] = pv;
              } else {
                mergedVisits.insert(0, pv);
              }
            }
            mergedPatients[exIdx] = ex.copyWith(
              opNumber: ex.opNumber.isNotEmpty ? ex.opNumber : pp.opNumber,
              totalVisits: mergedVisits.length,
              visits: mergedVisits,
            );
          } else {
            mergedPatients.insert(0, pp);
          }
        }
        for (final pa in pendingAssessments) {
          final at = _indexOfPatient(pa, mergedPatients);
          if (at < 0) continue;
          mergedPatients[at] = mergedPatients[at].copyWith(
            doctor: pa.doctor,
            medicalHistory: pa.medicalHistory,
            drugAllergies: pa.drugAllergies,
          );
        }
        _patients.clear();
        _patients.addAll(mergedPatients);
      }
      await _applyPendingIntakeVisits(_patients);
      await _applySavedVisitStatusOverrides(_patients, pendingStatusUpdates);
      await _applySavedAppointmentDateOverrides(_patients, pendingDateUpdates, patientsCloudOk);
      _deduplicatePatientVisits(_patients);

      if (appointmentsCloudOk) {
        // Bookings and changes that have not reached the sheet yet stay as they are on this phone.
        final waitingIds = (await _readQueue(_appointmentQueueKey)).map((op) => (op['id'] ?? '').toString()).toSet();
        final waiting = _appointments.where((a) => waitingIds.contains(a.id)).toList();
        _appointments.clear();
        for (final ca in cloudAppointments) {
          if (waiting.any((a) => a.id == ca.id)) continue;
          String aptOp = ca.opNumber;
          if (aptOp.isEmpty) {
            final pMatch = _patients.where((p) => ApiService.samePatientIdentity(p, name: ca.patientName, phone: ca.phone));
            if (pMatch.isNotEmpty && pMatch.first.opNumber.isNotEmpty) {
              aptOp = pMatch.first.opNumber;
            }
          }
          _appointments.add(ca.copyWith(opNumber: aptOp));
        }
        _appointments.insertAll(0, waiting);
        _deduplicateAppointments();
      }

      final mergedInvoices = invoicesCloudOk
          ? List<Invoice>.from(cloudInvoices)
          : List<Invoice>.from(_invoices);
      if (invoicesCloudOk) {
        for (final pi in pendingInvoices) {
          final pClean = cleanInvId(pi.id);
          if (pi.totalAmount <= 0) continue;
          final cloudIdx = pClean.isEmpty ? -1 : mergedInvoices.indexWhere((ci) => cleanInvId(ci.id) == pClean);
          if (cloudIdx >= 0) {
            mergedInvoices[cloudIdx] = pi;
          } else {
            mergedInvoices.insert(0, pi);
          }
        }
      }

      // Backfill patient OP/address from invoices when cloud patient record lacks OP
      for (final inv in mergedInvoices) {
        if (inv.opNumber.isEmpty && inv.address.isEmpty) continue;
        for (int pIdx = 0; pIdx < _patients.length; pIdx++) {
          final pat = _patients[pIdx];
          if (ApiService.samePatientIdentity(pat, name: inv.patientName, phone: inv.phone, opNumber: inv.opNumber)) {
            if ((pat.opNumber.isEmpty && inv.opNumber.isNotEmpty) || (pat.address.isEmpty && inv.address.isNotEmpty)) {
              _patients[pIdx] = pat.copyWith(
                opNumber: pat.opNumber.isNotEmpty ? pat.opNumber : inv.opNumber,
                address: pat.address.isNotEmpty ? pat.address : inv.address,
              );
            }
            break;
          }
        }
      }

      // Cross-enrich any invoice missing opNumber, address, treatment, or charges from patient directory
      for (int i = 0; i < mergedInvoices.length; i++) {
        var inv = mergedInvoices[i];
        final pMatch = _patients.where((p) {
          return ApiService.samePatientIdentity(
            p,
            name: inv.patientName,
            phone: inv.phone,
            opNumber: inv.opNumber,
          );
        });

        if (pMatch.isNotEmpty) {
          final pat = pMatch.first;
          var updated = false;
          String newOp = inv.opNumber;
          String newAddr = inv.address;
          String newTreatment = inv.treatment;
          double newTreatmentCharge = inv.treatmentCharge;
          double newConsult = inv.consultationCharge;
          double newXray = inv.xrayCharge;
          double newPharm = inv.pharmacyCharge;
          double newAdvance = inv.advancePayment;
          double newBalance = inv.balanceRemaining;

          if (newOp.isEmpty && pat.opNumber.isNotEmpty) {
            newOp = pat.opNumber;
            updated = true;
          }
          if (newAddr.isEmpty && pat.address.isNotEmpty) {
            newAddr = pat.address;
            updated = true;
          }

          final cleanId = cleanInvId(inv.id);
          final validCleanId = cleanId.isNotEmpty && cleanId != 'sheet' && cleanId != 'inv-sheet';
          VisitRecord? matchedVisit;
          if (validCleanId) {
            for (final v in pat.visits) {
              final vClean = cleanInvId(v.invoiceId);
              if (vClean.isNotEmpty && vClean != 'sheet' && vClean != 'inv-sheet' && vClean == cleanId) {
                matchedVisit = v;
                break;
              }
            }
          }
          if (matchedVisit == null) {
            final invYmd = ApiService.normalizeYmd(inv.date);
            for (final v in pat.visits) {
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
          if (matchedVisit == null && pat.visits.length == 1 && (pat.visits.first.amount - inv.totalAmount).abs() < 1.0) {
            matchedVisit = pat.visits.first;
          }

          List<CustomChargeItem> updatedCustoms = List.from(inv.customCharges);

          if (matchedVisit != null) {
            if (newConsult <= 0 && matchedVisit.consultationCharge > 0) {
              newConsult = matchedVisit.consultationCharge;
              updated = true;
            }
            if (newXray <= 0 && matchedVisit.xrayCharge > 0) {
              newXray = matchedVisit.xrayCharge;
              updated = true;
            }
            if (newPharm <= 0 && matchedVisit.pharmacyCharge > 0) {
              newPharm = matchedVisit.pharmacyCharge;
              updated = true;
            }
            if (newTreatment.isEmpty && matchedVisit.treatmentText.isNotEmpty) {
              newTreatment = matchedVisit.treatmentText;
              updated = true;
            }
            if (newTreatmentCharge <= 0 && matchedVisit.treatmentCharge > 0) {
              newTreatmentCharge = matchedVisit.treatmentCharge;
              updated = true;
            }
            if (newAdvance <= 0 && newBalance <= 0 && (matchedVisit.advancePayment > 0 || matchedVisit.balanceRemaining > 0)) {
              newAdvance = matchedVisit.advancePayment;
              newBalance = matchedVisit.balanceRemaining;
              updated = true;
            }
            if (inv.totalAmount > 0 && newAdvance >= inv.totalAmount && newBalance != 0.0) {
              newBalance = 0.0;
              updated = true;
            } else if (newAdvance > 0 && newBalance <= 0 && inv.totalAmount > newAdvance) {
              newBalance = (inv.totalAmount - newAdvance).clamp(0.0, double.infinity);
              updated = true;
            }
            if (updatedCustoms.isEmpty && matchedVisit.customCharges.isNotEmpty) {
              updatedCustoms = List.from(matchedVisit.customCharges);
              updated = true;
            }
          }

          if (newTreatment.isEmpty && inv.notes.isNotEmpty) {
            newTreatment = inv.notes;
            updated = true;
          }

          final known = newConsult + newXray + newPharm + updatedCustoms.fold<double>(0.0, (s, c) => s + c.amount);
          if (known >= inv.totalAmount) {
            if (newTreatmentCharge > 0) {
              newTreatmentCharge = 0.0;
              updated = true;
            }
          } else {
            final expectedTreatment = inv.totalAmount - known;
            if ((newTreatmentCharge - expectedTreatment).abs() > 0.01) {
              newTreatmentCharge = expectedTreatment;
              updated = true;
            }
          }

          if (newTreatment.isEmpty && (newTreatmentCharge > 0 || inv.totalAmount > known)) {
            newTreatment = 'Dental Treatment & Procedure';
            updated = true;
          }

          if (updated) {
            mergedInvoices[i] = inv.copyWith(
              opNumber: newOp,
              address: newAddr,
              treatment: newTreatment,
              treatmentCharge: newTreatmentCharge,
              consultationCharge: newConsult,
              xrayCharge: newXray,
              pharmacyCharge: newPharm,
              advancePayment: newAdvance,
              balanceRemaining: newBalance,
              customCharges: updatedCustoms,
            );
          }
        }
      }

      await _applySavedPaymentDetailsOverrides(_patients, mergedInvoices);

      // Ensure matching visits also reflect invoice advance/balance if sheet visit lacked them
      for (final inv in mergedInvoices) {
        if (inv.advancePayment <= 0 && inv.balanceRemaining <= 0) continue;
        final pIdx = _patients.indexWhere((p) => ApiService.samePatientIdentity(
              p,
              name: inv.patientName,
              phone: inv.phone,
              opNumber: inv.opNumber,
            ));
        if (pIdx < 0) continue;
        final pat = _patients[pIdx];
        final visits = List<VisitRecord>.from(pat.visits);
        final cId = cleanInvId(inv.id);
        final invYmd = ApiService.normalizeYmd(inv.date);
        bool changed = false;
        for (int vi = 0; vi < visits.length; vi++) {
          final v = visits[vi];
          final vId = cleanInvId(v.invoiceId);
          final idMatch = cId.isNotEmpty && cId != 'sheet' && cId != 'inv-sheet' && vId == cId;
          final dateAmtMatch = invYmd.isNotEmpty && ApiService.normalizeYmd(v.date) == invYmd && (v.amount - inv.totalAmount).abs() < 1.0;
          if (idMatch || (dateAmtMatch && v.advancePayment <= 0 && v.balanceRemaining <= 0)) {
            visits[vi] = v.copyWith(
              advancePayment: inv.advancePayment,
              balanceRemaining: inv.balanceRemaining,
              paymentMode: inv.paymentMode,
            );
            changed = true;
          }
        }
        if (changed) {
          _patients[pIdx] = pat.copyWith(visits: visits);
        }
      }

      _invoices.clear();
      _invoices.addAll(mergedInvoices);
      _sortRecordsNewestFirst();

      // Sync Inventory from Google Sheet
      _inventory.clear();
      _inventory.addAll(cloudInventory);

      await _persist();
      notifyListeners();
      return patientsCloudOk;
    } catch (e) {
      debugPrint('Cloud sync notice: $e');
      return false;
    }
  }

  /// Alias for backward compatibility
  Future<bool> syncWithGoogleSheet() async {
    return syncWithCloud();
  }

  // --- CRUD Operations ---

  Future<void> savePatient(Patient patient) async {
    final pDigits = patient.phone.replaceAll(RegExp(r'\D'), '');
    final p10 = pDigits.length >= 10 ? pDigits.substring(pDigits.length - 10) : '';
    final pName = patient.name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    final pOp = patient.opNumber.trim().toLowerCase();

    final idx = _patients.indexWhere((p) {
      if (p.id.isNotEmpty && p.id == patient.id && ApiService.samePatientRecord(p, patient)) return true;
      final cDigits = p.phone.replaceAll(RegExp(r'\D'), '');
      final c10 = cDigits.length >= 10 ? cDigits.substring(cDigits.length - 10) : '';
      final cName = p.name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
      final cOp = p.opNumber.trim().toLowerCase();

      final phoneMatch = (p10.isNotEmpty && c10.isNotEmpty && p10 == c10) ||
          (pDigits.isNotEmpty && cDigits.isNotEmpty && pDigits == cDigits);
      // The same OP on a different name is a clash between two people, not the same patient.
      if (pOp.isNotEmpty && pOp == cOp && (pName.isEmpty || cName.isEmpty || pName == cName)) return true;

      if (phoneMatch) {
        if (pName.isEmpty || cName.isEmpty || pName == cName) {
          return true;
        }
      }

      return false;
    });
    if (idx >= 0) {
      final existing = _patients[idx];
      // Preserve established OP for existing patient; otherwise adopt incoming OP entered at registration.
      final effectiveOp = existing.opNumber.isNotEmpty
          ? existing.opNumber
          : patient.opNumber;
      final mergedVisits = List<VisitRecord>.from(existing.visits);
      int newlyAddedVisits = 0;
      double newlyAddedBilled = 0.0;
      for (final nv in patient.visits.reversed) {
        final vIdx = mergedVisits.indexWhere((ev) =>
            (nv.visitId.isNotEmpty && ev.visitId.isNotEmpty && ev.visitId == nv.visitId) ||
            (nv.invoiceId.isNotEmpty && ev.invoiceId.isNotEmpty && ev.invoiceId == nv.invoiceId));
        if (vIdx >= 0) {
          mergedVisits[vIdx] = nv;
        } else {
          mergedVisits.insert(0, nv);
          newlyAddedVisits++;
          newlyAddedBilled += nv.amount;
        }
      }
      final mergedTotalBilled = mergedVisits.fold<double>(0.0, (s, v) => s + v.amount);
      final minExpectedVisits = patient.visits.isEmpty ? (existing.totalVisits + 1) : (existing.totalVisits + newlyAddedVisits);
      final effectiveTotalVisits = mergedVisits.length > minExpectedVisits ? mergedVisits.length : minExpectedVisits;
      final minExpectedBilled = existing.totalBilled + (patient.visits.isEmpty ? patient.totalBilled : newlyAddedBilled);
      final effectiveTotalBilled = mergedTotalBilled > minExpectedBilled ? mergedTotalBilled : minExpectedBilled;
      final movedPatient = Patient(
        id: existing.id.isNotEmpty ? existing.id : patient.id,
        opNumber: effectiveOp,
        name: patient.name.isNotEmpty ? patient.name : existing.name,
        phone: patient.phone.isNotEmpty ? patient.phone : existing.phone,
        email: patient.email.isNotEmpty ? patient.email : existing.email,
        dob: patient.dob.isNotEmpty ? patient.dob : existing.dob,
        age: patient.age > 0 ? patient.age : existing.age,
        gender: patient.gender.isNotEmpty ? patient.gender : existing.gender,
        address: patient.address.isNotEmpty ? patient.address : existing.address,
        doctor: patient.doctor.isNotEmpty ? patient.doctor : existing.doctor,
        medicalHistory: patient.medicalHistory.isNotEmpty ? patient.medicalHistory : existing.medicalHistory,
        drugAllergies: patient.drugAllergies.isNotEmpty ? patient.drugAllergies : existing.drugAllergies,
        diseaseHistory: patient.diseaseHistory.isNotEmpty ? patient.diseaseHistory : existing.diseaseHistory,
        registrationDate: patient.registrationDate.isNotEmpty ? patient.registrationDate : existing.registrationDate,
        totalVisits: effectiveTotalVisits,
        totalBilled: effectiveTotalBilled,
        visits: mergedVisits,
      );
      _patients.removeAt(idx);
      _patients.insert(0, movedPatient);
      if (effectiveOp.isNotEmpty) {
        for (int i = 0; i < _invoices.length; i++) {
          final inv = _invoices[i];
          if (inv.opNumber.isEmpty &&
              ApiService.samePatientIdentity(movedPatient, name: inv.patientName, phone: inv.phone)) {
            _invoices[i] = inv.copyWith(opNumber: effectiveOp);
          }
        }
      }
    } else {
      _patients.insert(0, patient);
    }
    for (final v in patient.visits) {
      if (v.status.trim().toLowerCase() == 'pending') {
        await _savePendingIntakeVisit(patient, v);
        await syncIntakeAppointmentToSchedule(patient: patient, visit: v);
      }
    }
    _deduplicatePatientVisits(_patients);
    await _persist();
    notifyListeners();
  }

  /// Automatically connects future Appointment Dates (> today, i.e., next day onwards) to the Schedule page.
  /// Today's / walk-in dates are intentionally NOT added to the Schedule page.
  Future<void> syncIntakeAppointmentToSchedule({
    required Patient patient,
    required VisitRecord visit,
  }) async {
    final todayYmd = DateFormat('yyyy-MM-dd').format(DateTime.now());
    final rawAppt = visit.appointmentDate.trim().isNotEmpty ? visit.appointmentDate : visit.date;
    final apptYmd = ApiService.normalizeYmd(rawAppt);
    final vid = visit.visitId.trim();
    final refTag = vid.isNotEmpty ? 'VisitRef:$vid' : '';

    final refIdx = refTag.isNotEmpty ? _appointments.indexWhere((a) => a.notes.contains(refTag)) : -1;

    if (apptYmd.isEmpty || apptYmd.compareTo(todayYmd) <= 0) {
      // Do not connect today's or past dates to Schedule; clean up if an earlier future draft was moved back to Today.
      if (refIdx >= 0 && _appointments[refIdx].status != 'Completed' && _appointments[refIdx].status != 'Cancelled') {
        await _withdrawAppointment(_appointments[refIdx].id);
      }
      return;
    }

    final samePatDateIdx = _appointments.indexWhere((a) =>
        a.status != 'Cancelled' &&
        ApiService.normalizeYmd(a.date) == apptYmd &&
        ApiService.samePatientIdentity(patient, name: a.patientName, phone: a.phone, opNumber: a.opNumber));

    final effectiveDoc = visit.doctor.trim().isNotEmpty
        ? visit.doctor.trim()
        : (patient.doctor.trim().isNotEmpty ? patient.doctor.trim() : 'Dr. Jeswin Jose BDS');
    final reason = visit.chiefComplaint.trim().isNotEmpty
        ? visit.chiefComplaint.trim()
        : (patient.diseaseHistory.trim().isNotEmpty ? patient.diseaseHistory.trim() : 'Follow-up / Consultation');
    final notesText = refTag.isNotEmpty ? 'Scheduled via Registration ($refTag)' : 'Scheduled via Registration';

    if (refIdx >= 0) {
      final existing = _appointments[refIdx];
      if (ApiService.normalizeYmd(existing.date) != apptYmd || existing.status == 'Cancelled') {
        await rescheduleAppointment(existing.id, apptYmd, existing.timeSlot, effectiveDoc, notesText);
      }
      return;
    }

    if (samePatDateIdx >= 0) {
      return;
    }

    final apt = Appointment(
      id: 'APT-LOCAL-${vid.isNotEmpty ? vid : DateTime.now().millisecondsSinceEpoch}',
      opNumber: patient.opNumber,
      patientName: patient.name,
      phone: patient.phone,
      doctor: effectiveDoc,
      date: apptYmd,
      timeSlot: '10:00',
      reason: reason,
      status: 'Upcoming',
      notes: notesText,
    );
    await saveAppointment(apt);
  }

  Future<void> saveAppointment(Appointment apt) async {
    final normalized = apt.copyWith(timeSlot: ApiService.normalizeTimeSlot(apt.timeSlot));
    final idx = _appointments.indexWhere((a) => a.id == apt.id);
    if (idx >= 0) {
      _appointments[idx] = normalized;
    } else {
      _appointments.insert(0, normalized);
    }
    await _persist();
    notifyListeners();
    await _queueAppointment({'type': 'add', 'id': apt.id, 'appointment': normalized.toJson()});
  }

  Future<void> updateAppointmentStatus(String id, String newStatus) async {
    final idx = _appointments.indexWhere((a) => a.id == id);
    if (idx < 0) return;
    await _closeDuplicateAppointments(idx);
    _appointments[idx] = _appointments[idx].copyWith(status: newStatus);
    await _persist();
    notifyListeners();
    await _queueAppointment({'type': 'status', 'id': id, 'status': newStatus});
  }

  Future<void> rescheduleAppointment(String id, String newDate, String newTime, String doctor, String notes) async {
    final idx = _appointments.indexWhere((a) => a.id == id);
    if (idx < 0) return;
    await _closeDuplicateAppointments(idx);
    final apt = _appointments[idx];
    final time = ApiService.normalizeTimeSlot(newTime);
    final closed = apt.status == 'Cancelled' || apt.status == 'Completed';
    final changed = apt.copyWith(
      date: newDate,
      timeSlot: time,
      doctor: doctor.trim().isNotEmpty ? doctor.trim() : apt.doctor,
      notes: notes,
      status: closed ? 'Upcoming' : apt.status,
    );
    _appointments[idx] = changed;
    await _persist();
    notifyListeners();
    await _queueAppointment({
      'type': 'reschedule',
      'id': id,
      'phone': apt.phone,
      'date': newDate,
      'time': time,
      'doctor': changed.doctor,
      'notes': notes,
    });
  }

  /// Takes back a booking made from registration when the visit moves to today: dropped if it never left this phone,
  /// cancelled in the sheet otherwise.
  Future<void> _withdrawAppointment(String id) async {
    bool neverSent = false;
    await _editQueue(_appointmentQueueKey, (queue) {
      neverSent = queue.any((op) => op['id'] == id && op['type'] == 'add' && op['qid'] != _sendingAppointment);
      if (neverSent) queue.removeWhere((op) => op['id'] == id);
    });
    _appointments.removeWhere((a) => a.id == id);
    await _persist();
    notifyListeners();
    if (!neverSent) await _queueAppointment({'type': 'status', 'id': id, 'status': 'Cancelled'});
  }

  Future<void> _queueAppointment(Map<String, dynamic> op) async {
    await _editQueue(_appointmentQueueKey, (queue) => queue.add({'qid': _newQueueId(), ...op}));
    // Sent in the background: the screen already shows the change and it is safely stored.
    flushPendingAppointments().then((sent) {
      if (sent) syncWithCloud();
    });
  }

  String? _sendingAppointment;
  Future<bool>? _appointmentFlush;

  /// Sends queued bookings and changes in order, one run at a time. True when anything reached the sheet.
  Future<bool> flushPendingAppointments() =>
      _appointmentFlush ??= _runAppointmentFlush().whenComplete(() => _appointmentFlush = null);

  Future<bool> _runAppointmentFlush() async {
    bool sent = false;
    try {
      final tried = <String>{};
      final blocked = <String>{};
      while (true) {
        final op = (await _readQueue(_appointmentQueueKey)).where((e) => !tried.contains(e['qid'])).firstOrNull;
        if (op == null) return sent;
        final qid = op['qid'] as String;
        final id = (op['id'] ?? '').toString();
        tried.add(qid);
        if (blocked.contains(id)) continue;
        String text(String key) => (op[key] ?? '').toString();

        _sendingAppointment = qid;
        final res = switch (op['type']) {
          'add' => await ApiService.addAppointmentOnline(
              Appointment.fromJson(Map<String, dynamic>.from(op['appointment'] as Map))),
          'reschedule' => await ApiService.rescheduleAppointmentOnline(
              id, text('phone'), text('date'), text('time'), text('doctor'), text('notes')),
          _ => await ApiService.updateAppointmentStatusOnline(id, text('status')),
        };
        if (res == null) return sent; // offline: keep the rest, in order
        // A booking deleted from the sheet can never be updated, so retrying it would be endless.
        final gone = RegExp('not found', caseSensitive: false).hasMatch((res['message'] ?? '').toString());
        if (res['status'] == 'error' && !gone) {
          blocked.add(id);
          continue;
        }
        final sheetId = op['type'] == 'add' && res['appointment'] is Map
            ? (res['appointment']['appointmentId'] ?? '').toString()
            : '';
        // Rename before anything is awaited, so a change made right now already uses the sheet's ID.
        if (sheetId.isNotEmpty && sheetId != id) {
          final idx = _appointments.indexWhere((a) => a.id == id);
          if (idx >= 0) {
            final renamed = _appointments[idx].copyWith(id: sheetId);
            _appointments.removeWhere((a) => a.id == id || a.id == sheetId);
            _appointments.insert(min(idx, _appointments.length), renamed);
          }
        }
        await _editQueue(_appointmentQueueKey, (queue) {
          queue.removeWhere((e) => e['qid'] == qid);
          if (sheetId.isNotEmpty) {
            for (final e in queue) {
              if (e['id'] == id) e['id'] = sheetId;
            }
          }
        });
        await _persist();
        notifyListeners();
        sent = true;
      }
    } catch (e) {
      debugPrint('Appointment queue stopped: $e');
      return sent;
    } finally {
      _sendingAppointment = null;
    }
  }

  Future<void> saveInvoice(
    Invoice invoice, {
    String visitId = '',
    String? visitStatus,
    int visitIndex = -1,
    String visitDate = '',
    String? medicalHistory,
    String? drugAllergies,
    String? chiefComplaint,
  }) async {
    final idx = _invoices.indexWhere((i) => i.id == invoice.id);
    if (idx >= 0) {
      _invoices[idx] = invoice;
    } else {
      _invoices.insert(0, invoice);
    }

    final normTargetDate = ApiService.normalizeYmd(visitDate.isNotEmpty ? visitDate : invoice.date);
    String resolvedEffectiveApptDate = normTargetDate;
    String resolvedVisitId = visitId.trim();

    // Also update or link to existing patient safely without cross-linking different patients
    int pIdx = _patients.indexWhere((p) {
      final inv10 = invoice.phone.replaceAll(RegExp(r'\D'), '');
      final p10 = p.phone.replaceAll(RegExp(r'\D'), '');
      final invTail = inv10.length >= 10 ? inv10.substring(inv10.length - 10) : inv10;
      final pTail = p10.length >= 10 ? p10.substring(p10.length - 10) : p10;
      final phoneSame = invTail.isNotEmpty && pTail.isNotEmpty && invTail == pTail;
      final nameSame = invoice.patientName.isNotEmpty &&
          p.name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ') ==
              invoice.patientName.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
      final opSame = invoice.opNumber.isNotEmpty &&
          p.opNumber.trim().toLowerCase() == invoice.opNumber.trim().toLowerCase();
      return nameSame && (phoneSame || opSame || invoice.phone.trim().isEmpty);
    });
    if (pIdx < 0 && invoice.opNumber.trim().isNotEmpty) {
      pIdx = _patients.indexWhere((p) => ApiService.samePatientIdentity(p, opNumber: invoice.opNumber));
    }
    if (pIdx >= 0) {
      if (_patients[pIdx].opNumber.isEmpty && invoice.opNumber.isNotEmpty) {
        _patients[pIdx] = _patients[pIdx].copyWith(opNumber: invoice.opNumber);
      }
      final visits = _patients[pIdx].visits;
      int existingVisitIdx = -1;
      if (resolvedVisitId.isNotEmpty) {
        existingVisitIdx = visits.indexWhere((v) => v.visitId == resolvedVisitId);
      }
      if (existingVisitIdx < 0 && invoice.id.isNotEmpty && !ApiService.isPlaceholderInvoiceId(invoice.id)) {
        existingVisitIdx = visits.indexWhere((v) => v.invoiceId == invoice.id);
      }
      if (existingVisitIdx < 0 && visitIndex >= 0 && visitIndex < visits.length) {
        final cand = visits[visitIndex];
        final cStat = cand.status.trim().toLowerCase();
        final otherVisit = resolvedVisitId.isNotEmpty && cand.visitId.isNotEmpty && cand.visitId != resolvedVisitId;
        if (!otherVisit && cStat != 'completed' && cStat != 'removed') {
          existingVisitIdx = visitIndex;
        }
      }
      if (existingVisitIdx < 0 && normTargetDate.isNotEmpty) {
        existingVisitIdx = visits.indexWhere((v) {
          if (resolvedVisitId.isNotEmpty && v.visitId.isNotEmpty) return false;
          final st = v.status.trim().toLowerCase();
          final vd = ApiService.normalizeYmd(v.appointmentDate.isNotEmpty ? v.appointmentDate : v.date);
          return (vd == normTargetDate || ApiService.normalizeYmd(v.date) == normTargetDate) &&
              v.amount <= 0 &&
              ApiService.isPlaceholderInvoiceId(v.invoiceId) &&
              st != 'completed' &&
              st != 'removed';
        });
      }
      if (existingVisitIdx < 0 && resolvedVisitId.isEmpty) {
        // A waiting visit may take this bill, but never one booked for a later day.
        existingVisitIdx = visits.indexWhere((v) =>
            v.status.trim().toLowerCase() == 'pending' &&
            v.amount <= 0 &&
            (normTargetDate.isEmpty ||
                ApiService.normalizeYmd(v.appointmentDate.isNotEmpty ? v.appointmentDate : v.date)
                        .compareTo(normTargetDate) <=
                    0) &&
            ApiService.isPlaceholderInvoiceId(v.invoiceId));
      }

      if (existingVisitIdx < 0) {
        final newV = VisitRecord(
          visitId: resolvedVisitId,
          date: invoice.date,
          appointmentDate: resolvedEffectiveApptDate.isNotEmpty ? resolvedEffectiveApptDate : invoice.date,
          timestamp: DateFormat('yyyy-MM-dd HH:mm:ss').format(DateTime.now()),
          doctor: invoice.doctor,
          notes: invoice.notes.isNotEmpty ? invoice.notes : (invoice.treatment.isNotEmpty ? invoice.treatment : 'Clinical consultation & billing'),
          treatment: invoice.treatment,
          invoiceId: invoice.id,
          status: visitStatus ?? 'Completed',
          amount: invoice.totalAmount,
          consultationCharge: invoice.consultationCharge,
          xrayCharge: invoice.xrayCharge,
          pharmacyCharge: invoice.pharmacyCharge,
          treatmentCharge: invoice.treatmentCharge,
          treatmentNos: invoice.treatmentNos,
          treatmentRate: invoice.treatmentRate,
          advancePayment: invoice.advancePayment,
          balanceRemaining: invoice.balanceRemaining,
          paymentMode: invoice.paymentMode,
          customCharges: invoice.customCharges,
        );
        visits.insert(0, newV);
      } else {
        final ev = visits[existingVisitIdx];
        if (ev.visitId.trim().isNotEmpty && resolvedVisitId.isEmpty) {
          resolvedVisitId = ev.visitId.trim();
        }
        final keptApptDate = ev.appointmentDate.trim().isNotEmpty
            ? ev.appointmentDate.trim()
            : (resolvedEffectiveApptDate.isNotEmpty ? resolvedEffectiveApptDate : ev.date);
        resolvedEffectiveApptDate = ApiService.normalizeYmd(keptApptDate);
        final nextStatus = visitStatus ?? (ev.status == 'Completed' ? 'Completed' : 'Invoice Generated');
        visits[existingVisitIdx] = ev.copyWith(
          visitId: ev.visitId.trim().isNotEmpty ? ev.visitId : resolvedVisitId,
          appointmentDate: keptApptDate,
          doctor: invoice.doctor.isNotEmpty ? invoice.doctor : ev.doctor,
          chiefComplaint: (chiefComplaint != null && chiefComplaint.isNotEmpty) ? chiefComplaint : ev.chiefComplaint,
          notes: invoice.treatment.isNotEmpty ? invoice.treatment : (invoice.notes.isNotEmpty ? invoice.notes : ev.notes),
          treatment: invoice.treatment.isNotEmpty ? invoice.treatment : ev.treatment,
          invoiceId: invoice.id.isNotEmpty ? invoice.id : ev.invoiceId,
          status: nextStatus,
          consultationCharge: invoice.consultationCharge,
          xrayCharge: invoice.xrayCharge,
          pharmacyCharge: invoice.pharmacyCharge,
          treatmentCharge: invoice.treatmentCharge,
          treatmentNos: invoice.treatmentNos,
          treatmentRate: invoice.treatmentRate,
          advancePayment: invoice.advancePayment,
          balanceRemaining: invoice.balanceRemaining,
          paymentMode: invoice.paymentMode,
          customCharges: invoice.customCharges,
          amount: invoice.totalAmount,
        );
      }
      _patients[pIdx].totalVisits = visits.length;
      _patients[pIdx].totalBilled = visits.fold<double>(0.0, (s, v) => s + v.amount);
      _patients[pIdx] = _patients[pIdx].copyWith(
        doctor: invoice.doctor.isNotEmpty ? invoice.doctor : _patients[pIdx].doctor,
        medicalHistory: medicalHistory ?? _patients[pIdx].medicalHistory,
        drugAllergies: drugAllergies ?? _patients[pIdx].drugAllergies,
        diseaseHistory:
            (chiefComplaint != null && chiefComplaint.isNotEmpty) ? chiefComplaint : _patients[pIdx].diseaseHistory,
      );
    }

    final targetPatient = pIdx >= 0
        ? _patients[pIdx]
        : Patient(
            id: '',
            opNumber: invoice.opNumber,
            name: invoice.patientName,
            phone: invoice.phone,
            gender: '',
            doctor: invoice.doctor,
            registrationDate: invoice.date,
          );
    final effectiveStatus = visitStatus ?? 'Invoice Generated';
    await _savePaymentDetailsOverride(
      invoice: invoice,
      visitId: resolvedVisitId,
    );
    await _saveVisitStatusOverride(
      patient: targetPatient,
      visitId: resolvedVisitId,
      invoiceId: invoice.id,
      visitDate: resolvedEffectiveApptDate.isNotEmpty ? resolvedEffectiveApptDate : invoice.date,
      status: effectiveStatus,
    );
    await _removePendingIntakeVisit(
      patient: targetPatient,
      visitId: resolvedVisitId,
      visitDate: resolvedEffectiveApptDate.isNotEmpty ? resolvedEffectiveApptDate : invoice.date,
    );
    _deduplicatePatientVisits(_patients);
    await _persist();
    notifyListeners();
  }

  /// Saves a bill on this phone and sends it to the sheet. False when it is waiting for a connection.
  Future<bool> saveInvoiceAndSync(
    Invoice invoice, {
    String visitId = '',
    String? visitStatus,
    int visitIndex = -1,
    String visitDate = '',
    String? medicalHistory,
    String? drugAllergies,
    String? chiefComplaint,
  }) async {
    final billed = Patient(
      id: '',
      opNumber: invoice.opNumber,
      name: invoice.patientName,
      phone: invoice.phone,
      address: invoice.address,
      gender: '',
      doctor: invoice.doctor,
      registrationDate: invoice.date,
    );
    final before = _indexOfPatient(billed);
    if (visitId.isEmpty && before >= 0) {
      visitId = _patients[before]
              .visits
              .where((v) => v.invoiceId == invoice.id || unnumberedInvoiceId(_patients[before], v) == invoice.id)
              .firstOrNull
              ?.visitId ??
          '';
    }
    await _closeDuplicateVisits(billed, visitId);
    await saveInvoice(
      invoice,
      visitId: visitId,
      visitStatus: visitStatus,
      visitIndex: visitIndex,
      visitDate: visitDate,
      medicalHistory: medicalHistory,
      drugAllergies: drugAllergies,
      chiefComplaint: chiefComplaint,
    );
    final pIdx = _indexOfPatient(billed);
    final patient = pIdx >= 0 ? _patients[pIdx] : billed;
    final visit = patient.visits
        .where((v) => v.invoiceId == invoice.id || (visitId.isNotEmpty && v.visitId == visitId))
        .firstOrNull;
    return submitOrQueue(
      patient,
      invoice,
      action: 'completePatientTreatment',
      visitId: visit != null && visit.visitId.isNotEmpty ? visit.visitId : visitId,
      visitStatus: visit?.status ?? visitStatus ?? 'Invoice Generated',
      appointmentDate: visit?.appointmentDate ?? visitDate,
      chiefComplaint: chiefComplaint ?? visit?.chiefComplaint ?? '',
      // Settling a balance must not rewrite the medical record.
      includeMedical: medicalHistory != null || drugAllergies != null,
    );
  }

  /// Saves Doctor's Medical & Clinical Assessment fields locally and syncs to Google Sheets.
  Future<bool> saveClinicalAssessment({
    required Patient patient,
    String visitId = '',
    String invoiceId = '',
    String visitDate = '',
    int visitIndex = -1,
    required String doctor,
    required String medicalHistory,
    required String drugAllergies,
    required String chiefComplaint,
  }) async {
    final normDate = ApiService.normalizeYmd(visitDate);
    final pIdx = _indexOfPatient(patient);
    Patient updatedPat = patient.copyWith(
      doctor: doctor.isNotEmpty ? doctor : patient.doctor,
      medicalHistory: medicalHistory,
      drugAllergies: drugAllergies,
      diseaseHistory: chiefComplaint.isNotEmpty ? chiefComplaint : patient.diseaseHistory,
    );
    if (pIdx >= 0) {
      final pat = _patients[pIdx];
      final visits = List<VisitRecord>.from(pat.visits);
      int vIdx = -1;
      if (visitId.isNotEmpty) {
        vIdx = visits.indexWhere((v) => v.visitId == visitId);
      }
      if (vIdx < 0 && !ApiService.isPlaceholderInvoiceId(invoiceId)) {
        vIdx = visits.indexWhere((v) => v.invoiceId == invoiceId);
      }
      if (vIdx < 0 && normDate.isNotEmpty) {
        vIdx = visits.indexWhere((v) => ApiService.normalizeYmd(v.appointmentDate.isNotEmpty ? v.appointmentDate : v.date) == normDate);
      }
      // An unknown visit must not change another visit that has its own ID.
      bool mayBeSame(VisitRecord v) => visitId.isEmpty || v.visitId.isEmpty;
      if (vIdx < 0 && visitIndex >= 0 && visitIndex < visits.length && mayBeSame(visits[visitIndex])) {
        vIdx = visitIndex;
      }
      if (vIdx < 0 && visits.length == 1 && mayBeSame(visits.first)) {
        vIdx = 0;
      }
      if (vIdx >= 0) {
        visits[vIdx] = visits[vIdx].copyWith(
          doctor: doctor.isNotEmpty ? doctor : visits[vIdx].doctor,
          chiefComplaint: chiefComplaint,
        );
      }
      updatedPat = pat.copyWith(
        doctor: doctor.isNotEmpty ? doctor : pat.doctor,
        medicalHistory: medicalHistory,
        drugAllergies: drugAllergies,
        diseaseHistory: chiefComplaint.isNotEmpty ? chiefComplaint : pat.diseaseHistory,
        visits: visits,
      );
      _patients[pIdx] = updatedPat;
      await _persist();
      notifyListeners();
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('manjaly_pending_intake_visits');
      if (raw != null && raw.isNotEmpty) {
        final dec = jsonDecode(raw);
        if (dec is List) {
          bool changed = false;
          final updated = dec.map((rawItem) {
            if (rawItem is! Map) return rawItem;
            final item = Map<String, dynamic>.from(rawItem);
            final iVid = (item['visitId'] ?? '').toString().trim();
            final pMap = item['patient'] is Map ? Map<String, dynamic>.from(item['patient'] as Map) : <String, dynamic>{};
            final samePat = ApiService.samePatientIdentity(
              updatedPat,
              name: (pMap['name'] ?? '').toString(),
              phone: (pMap['phone'] ?? '').toString(),
              opNumber: (pMap['opNumber'] ?? '').toString(),
            );
            if ((visitId.isNotEmpty && iVid == visitId) || (visitId.isEmpty && samePat)) {
              pMap['doctor'] = updatedPat.doctor;
              pMap['medicalHistory'] = updatedPat.medicalHistory;
              pMap['drugAllergies'] = updatedPat.drugAllergies;
              pMap['diseaseHistory'] = updatedPat.diseaseHistory;
              item['patient'] = pMap;
              if (item['visit'] is Map) {
                final vMap = Map<String, dynamic>.from(item['visit'] as Map);
                vMap['doctor'] = doctor.isNotEmpty ? doctor : (vMap['doctor'] ?? '');
                vMap['chiefComplaint'] = chiefComplaint;
                item['visit'] = vMap;
              }
              changed = true;
            }
            return item;
          }).toList();
          if (changed) {
            await prefs.setString('manjaly_pending_intake_visits', jsonEncode(updated));
          }
        }
      }
    } catch (_) {}

    return submitOrQueue(
      updatedPat,
      null,
      action: 'saveClinicalAssessment',
      visitId: visitId,
      invoiceNo: invoiceId,
      visitDate: normDate,
      chiefComplaint: chiefComplaint,
    );
  }

  /// Updates a specific visit's status (e.g. 'Pending' -> 'Invoice Generated' -> 'Completed' / 'Removed') and syncs online.
  Future<bool> updatePatientVisitStatus({
    required Patient patient,
    String visitId = '',
    String invoiceId = '',
    String visitDate = '',
    int visitIndex = -1,
    String status = 'Completed',
  }) async {
    await _closeDuplicateVisits(patient, visitId);
    final normDate = ApiService.normalizeYmd(visitDate);
    final pIdx = _indexOfPatient(patient);
    if (pIdx >= 0) {
      final visits = _patients[pIdx].visits;
      int vIdx = -1;
      if (visitId.isNotEmpty) {
        vIdx = visits.indexWhere((v) => v.visitId == visitId);
      }
      if (vIdx < 0 && !ApiService.isPlaceholderInvoiceId(invoiceId)) {
        vIdx = visits.indexWhere((v) => v.invoiceId == invoiceId);
      }
      if (vIdx < 0 && normDate.isNotEmpty) {
        vIdx = visits.indexWhere((v) =>
            ApiService.normalizeYmd(v.date) == normDate &&
            ApiService.visitStatusPriority(v.status) < ApiService.visitStatusPriority(status));
        if (vIdx < 0) {
          vIdx = visits.indexWhere((v) => ApiService.normalizeYmd(v.date) == normDate);
        }
      }
      // An unknown visit must not change another visit that has its own ID.
      bool mayBeSame(VisitRecord v) => visitId.isEmpty || v.visitId.isEmpty;
      if (vIdx < 0 && visitIndex >= 0 && visitIndex < visits.length && mayBeSame(visits[visitIndex])) {
        vIdx = visitIndex;
      }
      if (vIdx < 0 && visits.length == 1 && mayBeSame(visits.first)) {
        vIdx = 0;
      }
      if (vIdx >= 0) {
        visits[vIdx] = visits[vIdx].copyWith(status: status);
      } else {
        // Legacy patient with empty visits list: record the visit status explicitly so Queue updates cleanly
        visits.insert(
          0,
          VisitRecord(
            visitId: visitId,
            date: normDate.isNotEmpty
                ? normDate
                : (_patients[pIdx].registrationDate.isNotEmpty
                    ? _patients[pIdx].registrationDate
                    : DateFormat('yyyy-MM-dd').format(DateTime.now())),
            doctor: _patients[pIdx].doctor,
            notes: '',
            chiefComplaint: _patients[pIdx].diseaseHistory,
            invoiceId: invoiceId,
            status: status,
            amount: _patients[pIdx].totalBilled,
          ),
        );
      }
      await _persist();
      notifyListeners();
    }

    await _saveVisitStatusOverride(
      patient: patient,
      visitId: visitId,
      invoiceId: invoiceId,
      visitDate: normDate,
      status: status,
    );
    await _removePendingIntakeVisit(
      patient: patient,
      visitId: visitId,
      visitDate: normDate,
    );

    return submitOrQueue(
      patient,
      null,
      action: 'updatePatientVisitStatus',
      visitId: visitId,
      invoiceNo: invoiceId,
      visitStatus: status,
      visitDate: normDate,
    );
  }

  /// Updates the explicit Appointment Date on a patient's visit (or latest visit) and syncs to Google Sheets.
  Future<bool> updatePatientAppointmentDate({
    required Patient patient,
    String visitId = '',
    String invoiceId = '',
    String previousDate = '',
    int visitIndex = -1,
    required String appointmentDate,
  }) async {
    final normApptDate = ApiService.normalizeYmd(appointmentDate);
    if (normApptDate.isEmpty) return false;
    await _closeDuplicateVisits(patient, visitId);
    final normPrevDate = ApiService.normalizeYmd(previousDate);

    final pIdx = _indexOfPatient(patient);
    if (pIdx >= 0) {
      final pat = _patients[pIdx];
      final visits = List<VisitRecord>.from(pat.visits);
      int vIdx = -1;
      if (visitId.isNotEmpty) {
        vIdx = visits.indexWhere((v) => v.visitId == visitId);
      }
      if (vIdx < 0 && !ApiService.isPlaceholderInvoiceId(invoiceId)) {
        vIdx = visits.indexWhere((v) => v.invoiceId == invoiceId);
      }
      if (vIdx < 0 && normPrevDate.isNotEmpty) {
        vIdx = visits.indexWhere((v) {
          final vd = ApiService.normalizeYmd(v.appointmentDate.isNotEmpty ? v.appointmentDate : v.date);
          return vd == normPrevDate || ApiService.normalizeYmd(v.date) == normPrevDate;
        });
      }
      // An unknown visit must not change another visit that has its own ID.
      bool mayBeSame(VisitRecord v) => visitId.isEmpty || v.visitId.isEmpty;
      if (vIdx < 0 && visitIndex >= 0 && visitIndex < visits.length && mayBeSame(visits[visitIndex])) {
        vIdx = visitIndex;
      }
      if (vIdx < 0 && visits.length == 1 && mayBeSame(visits.first)) {
        vIdx = 0;
      }
      if (vIdx >= 0) {
        visits[vIdx] = visits[vIdx].copyWith(appointmentDate: normApptDate);
        _patients[pIdx] = pat.copyWith(visits: visits);
      } else {
        visits.insert(
          0,
          VisitRecord(
            visitId: visitId,
            date: normPrevDate.isNotEmpty ? normPrevDate : pat.registrationDate,
            appointmentDate: normApptDate,
            doctor: pat.doctor,
            notes: '',
            chiefComplaint: pat.diseaseHistory,
            invoiceId: invoiceId,
            status: 'Pending',
            amount: pat.totalBilled,
          ),
        );
        _patients[pIdx] = pat.copyWith(visits: visits, totalVisits: visits.length);
      }
      await _persist();
      notifyListeners();
    }

    await _saveAppointmentDateOverride(
      patient: patient,
      visitId: visitId,
      invoiceId: invoiceId,
      previousDate: normPrevDate,
      appointmentDate: normApptDate,
    );

    // Also update any matching pending intake visit record so it carries the updated appointmentDate
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('manjaly_pending_intake_visits');
      if (raw != null && raw.isNotEmpty) {
        final dec = jsonDecode(raw);
        if (dec is List) {
          bool changed = false;
          final updated = dec.map((rawItem) {
            if (rawItem is! Map) return rawItem;
            final item = Map<String, dynamic>.from(rawItem);
            final iVid = (item['visitId'] ?? '').toString().trim();
            final pMap = item['patient'] is Map ? Map<String, dynamic>.from(item['patient'] as Map) : <String, dynamic>{};
            final samePat = ApiService.samePatientIdentity(
              patient,
              name: (pMap['name'] ?? '').toString(),
              phone: (pMap['phone'] ?? '').toString(),
              opNumber: (pMap['opNumber'] ?? '').toString(),
            );
            final matchByVid = visitId.isNotEmpty && iVid.isNotEmpty && iVid == visitId;
            final matchByPat = visitId.isEmpty && samePat;
            if ((matchByVid || matchByPat) && item['visit'] is Map) {
              final vMap = Map<String, dynamic>.from(item['visit'] as Map);
              vMap['appointmentDate'] = normApptDate;
              item['visit'] = vMap;
              changed = true;
            }
            return item;
          }).toList();
          if (changed) {
            await prefs.setString('manjaly_pending_intake_visits', jsonEncode(updated));
          }
        }
      }
    } catch (_) {}

    // Sync Schedule page connection: only future dates (> today) connect to Schedule; today walk-ins stay off Schedule.
    VisitRecord updatedVisitRef = VisitRecord(
      visitId: visitId,
      date: normPrevDate.isNotEmpty ? normPrevDate : normApptDate,
      appointmentDate: normApptDate,
      doctor: patient.doctor,
      notes: '',
      chiefComplaint: patient.diseaseHistory,
      invoiceId: invoiceId,
      status: 'Pending',
      amount: 0,
    );
    if (pIdx >= 0 && _patients[pIdx].visits.isNotEmpty) {
      final matched = _patients[pIdx].visits.where((v) =>
          (visitId.isNotEmpty && v.visitId == visitId) ||
          ApiService.normalizeYmd(v.appointmentDate.isNotEmpty ? v.appointmentDate : v.date) == normApptDate);
      if (matched.isNotEmpty) {
        updatedVisitRef = matched.first;
      }
    }
    await syncIntakeAppointmentToSchedule(patient: pIdx >= 0 ? _patients[pIdx] : patient, visit: updatedVisitRef);
    return submitOrQueue(
      patient,
      null,
      action: 'updatePatientAppointmentDate',
      visitId: visitId,
      invoiceNo: invoiceId,
      visitDate: normPrevDate,
      appointmentDate: normApptDate,
    );
  }

  Future<void> adjustStock(String itemId, int delta) async {
    final idx = _inventory.indexWhere((i) => i.id == itemId);
    if (idx >= 0) {
      final current = _inventory[idx].quantity;
      final updated = (current + delta).clamp(0, 99999);
      _inventory[idx].quantity = updated;
      await _persist();
      notifyListeners();
    }
  }

  Future<void> saveInventoryItem(InventoryItem item) async {
    final idx = _inventory.indexWhere((i) => i.id == item.id);
    if (idx >= 0) {
      _inventory[idx] = item;
    } else {
      _inventory.insert(0, item);
    }
    await _persist();
    notifyListeners();
  }

  // --- Financial Analytics Calculations ---

  Map<String, dynamic> getAccountsSummary(String period) {
    // Periods: 'today', 'week', 'month', 'all'
    final now = DateTime.now();
    final todayStr = DateFormat('yyyy-MM-dd').format(now);

    // The week runs from Monday to today, as on the website.
    final mondayStr = DateFormat('yyyy-MM-dd').format(DateTime(now.year, now.month, now.day - (now.weekday - 1)));
    final monthPrefix = DateFormat('yyyy-MM').format(now);
    bool inPeriod(Invoice inv, String p) {
      final ymd = ApiService.normalizeYmd(inv.date);
      switch (p) {
        case 'today':
          return ymd == todayStr;
        case 'week':
          return ymd.isNotEmpty && ymd.compareTo(mondayStr) >= 0 && ymd.compareTo(todayStr) <= 0;
        case 'month':
          return ymd.startsWith(monthPrefix);
        default:
          return true;
      }
    }

    final filteredInvoices = _invoices.where((i) => inPeriod(i, period)).toList();

    double totalRevenue = 0.0;
    double consultationTotal = 0.0;
    double xrayTotal = 0.0;
    double pharmacyTotal = 0.0;
    double treatmentTotal = 0.0;
    double otherTotal = 0.0;

    double cashTotal = 0.0;
    double upiTotal = 0.0;
    double cardTotal = 0.0;
    double pendingTotal = 0.0;
    double otherPaymentTotal = 0.0;

    for (var inv in filteredInvoices) {
      totalRevenue += inv.totalAmount;
      consultationTotal += inv.consultationCharge;
      xrayTotal += inv.xrayCharge;
      pharmacyTotal += inv.pharmacyCharge;

      final customSum = inv.customCharges.fold<double>(0.0, (s, c) => s + c.amount);
      otherTotal += customSum;
      treatmentTotal += max(
        0.0,
        inv.totalAmount - inv.consultationCharge - inv.xrayCharge - inv.pharmacyCharge - customSum,
      );

      switch (Invoice.paymentGroup(inv.paymentMode)) {
        case 'UPI':
          upiTotal += inv.totalAmount;
        case 'Card':
          cardTotal += inv.totalAmount;
        case 'Pending':
          pendingTotal += inv.totalAmount;
        case 'Other':
          otherPaymentTotal += inv.totalAmount;
        default:
          cashTotal += inv.totalAmount;
      }
    }

    // Overall metrics for the 4 stat cards
    double dailyTotal = 0;
    int dailyVisits = 0;
    double weeklyTotal = 0;
    int weeklyVisits = 0;
    double monthlyTotal = 0;
    int monthlyVisits = 0;
    double lifetimeTotal = 0;
    int lifetimeVisits = _invoices.length;

    for (var inv in _invoices) {
      lifetimeTotal += inv.totalAmount;
      if (inPeriod(inv, 'today')) {
        dailyTotal += inv.totalAmount;
        dailyVisits++;
      }
      if (inPeriod(inv, 'week')) {
        weeklyTotal += inv.totalAmount;
        weeklyVisits++;
      }
      if (inPeriod(inv, 'month')) {
        monthlyTotal += inv.totalAmount;
        monthlyVisits++;
      }
    }

    return {
      'dailyTotal': dailyTotal,
      'dailyVisits': dailyVisits,
      'weeklyTotal': weeklyTotal,
      'weeklyVisits': weeklyVisits,
      'monthlyTotal': monthlyTotal,
      'monthlyVisits': monthlyVisits,
      'lifetimeTotal': lifetimeTotal,
      'lifetimeVisits': lifetimeVisits,
      // Active period breakdown
      'filteredRevenue': totalRevenue,
      'filteredVisits': filteredInvoices.length,
      'consultationTotal': consultationTotal,
      'xrayTotal': xrayTotal,
      'pharmacyTotal': pharmacyTotal,
      'treatmentTotal': treatmentTotal,
      'otherTotal': otherTotal,
      'cashTotal': cashTotal,
      'upiTotal': upiTotal,
      'cardTotal': cardTotal,
      'pendingTotal': pendingTotal,
      'otherPaymentTotal': otherPaymentTotal,
      'invoices': filteredInvoices,
    };
  }

  // Stock summary
  Map<String, dynamic> getStockSummary() {
    int totalItems = _inventory.length;
    int lowStockCount = _inventory.where((i) => i.isLowStock).length;
    int expiringSoonCount = _inventory.where((i) => i.isExpiringSoon).length;
    double totalValuation = _inventory.fold(0.0, (acc, i) => acc + (i.unitPrice * i.quantity));

    return {
      'totalItems': totalItems,
      'lowStockCount': lowStockCount,
      'expiringSoonCount': expiringSoonCount,
      'totalValuation': totalValuation,
    };
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('manjaly_patients', jsonEncode(_patients.map((p) => p.toJson()).toList()));
      await prefs.setString('manjaly_appointments', jsonEncode(_appointments.map((a) => a.toJson()).toList()));
      await prefs.setString('manjaly_invoices', jsonEncode(_invoices.map((i) => i.toJson()).toList()));
      await prefs.setString('manjaly_inventory', jsonEncode(_inventory.map((i) => i.toJson()).toList()));
    } catch (e) {
      debugPrint('Persistence error: $e');
    }
  }
}
