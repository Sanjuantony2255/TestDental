import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/patient.dart';
import '../models/appointment.dart';
import '../models/invoice.dart';
import '../models/inventory_item.dart';

class ApiService {
  static const String githubCloudDataUrl =
      'https://raw.githubusercontent.com/Sanjuantony2255/manjalydentalcare/main/clinic_data.json';
  static const String spreadsheetId = '1MuzymftW2wzDV5C-ljLKXHo_NyqK6Xxp-PlI7pqbhls';
  static const String defaultScriptUrl =
      'https://script.google.com/macros/s/AKfycbyC1zFwfNFa8w-wLJGdEE9ladkNL2rZk-gIfx68CX76upxyQrI1Lar8Tb6BGEvLX4q0/exec';

  static const String patientsSheetCsvUrl =
      'https://docs.google.com/spreadsheets/d/$spreadsheetId/gviz/tq?tqx=out:csv&headers=1&sheet=Patients';
  static const String appointmentsSheetCsvUrl =
      'https://docs.google.com/spreadsheets/d/$spreadsheetId/gviz/tq?tqx=out:csv&headers=1&sheet=Appointments';
  static const String invoicesSheetCsvUrl =
      'https://docs.google.com/spreadsheets/d/$spreadsheetId/gviz/tq?tqx=out:csv&headers=1&sheet=Invoices';

  // Only the exact demo records shipped with early builds are hidden. A common name or a phone number
  // on its own must never hide a real patient.
  static const _demoNames = {'rajesh kumar', 'ramesh kumar'};
  static const _demoPhones = {'9845012345', '9876543210', '9998887776'};
  static const _demoInvoiceIds = {
    'INV-2026-001', 'INV-20261013-3604', 'INV-20261013-3503', 'INV-20261013-2386', 'INV-20261014-9713',
  };
  static const _demoAppointmentIds = {'APT-20261014-4821', 'APT-20261013-2755'};

  static bool _isDemoIdentity(String name, String phone) {
    final n = name.trim().toLowerCase();
    if (n == 'test patient') return true;
    final digits = phone.replaceAll(RegExp(r'\D'), '');
    final p10 = digits.length >= 10 ? digits.substring(digits.length - 10) : digits;
    return _demoNames.contains(n) && _demoPhones.contains(p10);
  }

  static bool isDummyPatient(String name, String phone, String id) =>
      _isDemoIdentity(name, phone) || phone.trim() == '133564456156' || id == 'PAT-133564456156';

  static bool isDummyAppointment(String id, String name, String phone) =>
      _isDemoIdentity(name, phone) ||
      id.contains('20261024-00') ||
      id.contains('DUMMY') ||
      _demoAppointmentIds.contains(id);

  static bool isDummyInvoice(String id, String name, String phone) =>
      _isDemoIdentity(name, phone) || id.contains('DUMMY') || _demoInvoiceIds.contains(id);

  /// Earlier website versions numbered invoices from a counter that restarted on each page load
  /// (INV-20261215-0002), so different patients share numbers. Real numbers never start with 0. A suffix derived
  /// from the patient separates them, identically here and in the website's clinic-core.js.
  static const phoneError = 'Enter a valid 10-digit mobile number starting with 6, 7, 8 or 9.';

  /// The number to store, or '' when it is not a valid phone number. Accepts +91, 91 or 0 in front of an Indian mobile
  /// number, and other countries only with + or 00. Must match normalizePhone in clinic-core.js.
  static String normalizePhone(String raw) {
    final s = raw.trim().replaceFirst(RegExp(r"^'"), '');
    if (s.isEmpty || RegExp(r'[^\d+\s().-]').hasMatch(s) || s.lastIndexOf('+') > 0) return '';
    var d = _digitsOnly(s);
    final international = s.startsWith('+') || d.startsWith('00');
    if (d.startsWith('00')) d = d.substring(2);
    if (international && !d.startsWith('91')) return RegExp(r'^[1-9]\d{7,14}$').hasMatch(d) ? '+$d' : '';
    if (d.length == 12 && d.startsWith('91')) {
      d = d.substring(2);
    } else if (d.length == 11 && d.startsWith('0')) {
      d = d.substring(1);
    }
    return RegExp(r'^[6-9]\d{9}$').hasMatch(d) && !RegExp(r'^(\d)\1{9}$').hasMatch(d) ? d : '';
  }

  static bool sameDoctor(String a, String b) {
    String key(String d) => d.replaceAll(RegExp(r'\s*\(.*?\)'), '').trim().toLowerCase();
    return key(a).isEmpty || key(b).isEmpty || key(a) == key(b);
  }

  static String distinctInvoiceNo(String invoiceNo, String name, String phone) {
    final raw = invoiceNo.trim();
    final n = name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    if (n.isEmpty || !RegExp(r'^INV-\d{8}-0\d{3}$', caseSensitive: false).hasMatch(raw)) return raw;
    final digits = phone.replaceAll(RegExp(r'\D'), '');
    final p10 = digits.length >= 10 ? digits.substring(digits.length - 10) : digits;
    int h = 0;
    for (final unit in '$n|$p10'.codeUnits) {
      h = (h * 31 + unit) % 1000003;
    }
    return '$raw-${1000 + (h % 9000)}';
  }

  /// Older backends append a second row when an invoice is edited. Keeps only the last row per invoice number.
  static List<VisitRecord> latestVisitPerInvoice(List<VisitRecord> visits) {
    final result = <VisitRecord>[];
    for (final v in visits) {
      final idx = isPlaceholderInvoiceId(v.invoiceId)
          ? -1
          : result.indexWhere((e) => e.invoiceId.trim().toLowerCase() == v.invoiceId.trim().toLowerCase());
      if (idx < 0) {
        result.add(v);
      } else {
        final prev = result[idx];
        result[idx] = v.copyWith(
          visitId: v.visitId.isNotEmpty ? v.visitId : prev.visitId,
          status: visitStatusPriority(prev.status) > visitStatusPriority(v.status) ? prev.status : v.status,
        );
      }
    }
    return result;
  }

  /// Books an appointment in the sheet and clinic calendar. Returns the server's reply, or null when it was not reached.
  static Future<Map<String, dynamic>?> addAppointmentOnline(Appointment apt) {
    final time = normalizeTimeSlot(apt.timeSlot);
    return _postJsonToScript({
      'action': 'addAppointment',
      'patientName': apt.patientName,
      'phone': apt.phone,
      'opNumber': apt.opNumber,
      'doctor': apt.doctor,
      'date': apt.date,
      'time': time,
      'timeSlot': time,
      'reason': apt.reason,
      'notes': apt.notes,
    });
  }

  /// Reschedules an appointment in the sheet and clinic calendar.
  static Future<Map<String, dynamic>?> rescheduleAppointmentOnline(
    String appointmentId,
    String phone,
    String newDate,
    String newTime,
    String doctor,
    String notes,
  ) {
    return _postJsonToScript({
      'action': 'rescheduleAppointment',
      'appointmentId': appointmentId,
      'phone': phone,
      'newDate': newDate,
      'newTime': normalizeTimeSlot(newTime),
      'doctor': doctor,
      'notes': notes,
    });
  }

  /// Updates an appointment's status in the sheet (e.g. Completed / Cancelled / Upcoming).
  static Future<Map<String, dynamic>?> updateAppointmentStatusOnline(
    String appointmentId,
    String newStatus,
  ) {
    return _postJsonToScript({
      'action': 'updateAppointmentStatus',
      'appointmentId': appointmentId,
      'status': newStatus,
    });
  }

  /// Reads any stored time ("14:30", "2:30:00 PM", "02:30 PM") as hours and minutes, or null.
  static (int, int)? _parseTime(String raw) {
    final s = raw.trim().toUpperCase();
    final m = RegExp(r'(\d{1,2}):(\d{2})').firstMatch(s) ?? RegExp(r'^(\d{1,2})()\s*[AP]\.?M').firstMatch(s);
    if (m == null) return null;
    int hour = int.parse(m.group(1)!);
    final minute = int.tryParse(m.group(2) ?? '') ?? 0;
    final isPm = RegExp(r'P\.?M').hasMatch(s);
    final isAm = RegExp(r'A\.?M').hasMatch(s);
    if (isPm && hour < 12) hour += 12;
    if (isAm && hour == 12) hour = 0;
    if (hour > 23 || minute > 59) return null;
    return (hour, minute);
  }

  static bool isTimeSlot(String raw) => _parseTime(raw) != null;

  /// Every time in the app, sheet and calendar is 24-hour ("14:30"). Older app versions stored "02:30 PM".
  static String normalizeTimeSlot(String raw) {
    final (hour, minute) = _parseTime(raw) ?? (10, 0);
    return '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';
  }

  /// Posts patient registration and invoice to Google Apps Script & Google Sheet and returns decoded JSON on success.
  static Future<Map<String, dynamic>?> syncRegistrationOnlineWithResult(
    Patient patient,
    Invoice? invoice, {
    bool staffIntakeOnly = false,
    String visitId = '',
    String visitStatus = '',
    String chiefComplaint = '',
  }) async {
    try {
      final resolvedAddress = patient.address.isNotEmpty ? patient.address : patient.email;
      final effectiveVisitId = visitId.isNotEmpty
          ? visitId
          : (patient.visits.isNotEmpty ? patient.visits.first.visitId : '');
      final effectiveStatus = visitStatus.isNotEmpty
          ? visitStatus
          : (staffIntakeOnly ? 'Pending' : 'Completed');
      final effectiveComplaint = chiefComplaint.isNotEmpty
          ? chiefComplaint
          : (patient.visits.isNotEmpty && patient.visits.first.chiefComplaint.isNotEmpty
              ? patient.visits.first.chiefComplaint
              : patient.diseaseHistory);
      final response = await http.post(
        Uri.parse(defaultScriptUrl),
        body: {
          'action': 'patientRegistration',
          'staffIntakeOnly': staffIntakeOnly ? 'true' : 'false',
          'skipInvoice': staffIntakeOnly ? 'true' : 'false',
          'visitId': effectiveVisitId,
          'visitStatus': effectiveStatus,
          'fullName': patient.name,
          'name': patient.name,
          'phone': patient.phone,
          'age': patient.age > 0 ? patient.age.toString() : '',
          'dob': patient.dob.isNotEmpty ? patient.dob : (patient.age > 0 ? '${patient.age} yrs' : ''),
          'gender': patient.gender,
          'address': resolvedAddress,
          'email': resolvedAddress,
          'opNumber': patient.opNumber,
          'op': patient.opNumber,
          'doctor': patient.doctor,
          'doctorConsulted': patient.doctor,
          'medicalHistory': patient.medicalHistory,
          'drugAllergies': patient.drugAllergies,
          'chiefComplaint': effectiveComplaint,
          'diseaseHistory': patient.diseaseHistory.isNotEmpty ? patient.diseaseHistory : effectiveComplaint,
          'treatment': invoice != null && invoice.treatment.isNotEmpty ? invoice.treatment : '',
          'treatmentCharge': (invoice?.treatmentCharge ?? 0).toString(),
          'treatmentNos': (invoice?.treatmentNos ?? 1).toString(),
          'treatmentRate': (invoice?.treatmentRate ?? 0).toString(),
          'customCharges': invoice != null ? jsonEncode(invoice.customCharges.map((c) => c.toJson()).toList()) : '[]',
          'consultationCharge': (invoice?.consultationCharge ?? 0).toString(),
          'xrayCharge': (invoice?.xrayCharge ?? 0).toString(),
          'pharmacyCharge': (invoice?.pharmacyCharge ?? 0).toString(),
          'totalAmount': (invoice?.totalAmount ?? 0).toString(),
          'advancePayment': (invoice?.advancePayment ?? 0).toString(),
          'balanceRemaining': (invoice?.balanceRemaining ?? 0).toString(),
          'paymentMode': PaymentTag.encode(
            invoice?.paymentMode ?? 'Cash',
            invoice?.advancePayment ?? 0.0,
            invoice?.balanceRemaining ?? 0.0,
          ),
          'notes': invoice?.notes ?? '',
          'date': invoice?.date ?? patient.registrationDate,
          'appointmentDate': patient.visits.isNotEmpty
              ? patient.visits.first.appointmentDate
              : patient.registrationDate,
          'timestamp': patient.visits.isNotEmpty && patient.visits.first.timestamp.isNotEmpty
              ? patient.visits.first.timestamp
              : (invoice?.date ?? patient.registrationDate),
          'lastVisitDate': invoice?.date ?? patient.registrationDate,
          'invoiceNumber': staffIntakeOnly ? '' : (invoice?.id ?? ''),
          'invoiceNo': staffIntakeOnly ? '' : (invoice?.id ?? ''),
        },
      ).timeout(const Duration(seconds: 12));

      if (response.statusCode == 200) {
        try {
          final decoded = jsonDecode(response.body);
          if (decoded is Map) return Map<String, dynamic>.from(decoded);
        } catch (_) {}
        return {'status': 'success'};
      }
      if (response.statusCode == 302) {
        final loc = response.headers['location'];
        if (loc != null && loc.isNotEmpty) {
          try {
            final redir = await http.get(Uri.parse(loc)).timeout(const Duration(seconds: 8));
            if (redir.statusCode == 200) {
              try {
                final decoded = jsonDecode(redir.body);
                if (decoded is Map) return Map<String, dynamic>.from(decoded);
              } catch (_) {}
              return {'status': 'success'};
            }
          } catch (_) {}
        }
        return {'status': 'success'};
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Doctor completes treatment details and generates invoice for a patient visit.
  static Future<Map<String, dynamic>?> completePatientTreatmentOnline({
    required Patient patient,
    required Invoice invoice,
    String visitId = '',
    String visitStatus = 'Invoice Generated',
    String chiefComplaint = '',
    String appointmentDate = '',
    bool includeMedical = true,
  }) async {
    return _postJsonToScript({
      'action': 'completePatientTreatment',
      'visitId': visitId,
      'visitStatus': visitStatus,
      'opNumber': patient.opNumber,
      'fullName': patient.name,
      'name': patient.name,
      'phone': patient.phone,
      'address': patient.address.isNotEmpty ? patient.address : patient.email,
      'email': patient.email.isNotEmpty ? patient.email : patient.address,
      'age': patient.age > 0 ? patient.age.toString() : '',
      'dob': patient.dob.isNotEmpty ? patient.dob : (patient.age > 0 ? '${patient.age} yrs' : ''),
      'gender': patient.gender,
      if (includeMedical) 'medicalHistory': patient.medicalHistory,
      if (includeMedical) 'drugAllergies': patient.drugAllergies,
      'chiefComplaint': chiefComplaint,
      'diseaseHistory': chiefComplaint.isNotEmpty ? '$chiefComplaint - ${invoice.treatment}' : invoice.treatment,
      'doctorConsulted': invoice.doctor,
      'treatment': invoice.treatment,
      'treatmentCharge': invoice.treatmentCharge,
      'treatmentNos': invoice.treatmentNos,
      'treatmentRate': invoice.treatmentRate,
      'customCharges': invoice.customCharges.map((c) => c.toJson()).toList(),
      'consultationCharge': invoice.consultationCharge,
      'xrayCharge': invoice.xrayCharge,
      'pharmacyCharge': invoice.pharmacyCharge,
      'totalAmount': invoice.totalAmount,
      'advancePayment': invoice.advancePayment,
      'balanceRemaining': invoice.balanceRemaining,
      'paymentMode': PaymentTag.encode(invoice.paymentMode, invoice.advancePayment, invoice.balanceRemaining),
      'notes': invoice.notes,
      'date': invoice.date,
      'appointmentDate': appointmentDate.isNotEmpty ? appointmentDate : invoice.date,
      'timestamp': invoice.date,
      'invoiceNo': invoice.id,
    });
  }

  /// Updates the appointment date of a registered/revisited patient visit in Google Sheets.
  static Future<Map<String, dynamic>?> updatePatientAppointmentDateOnline({
    String visitId = '',
    String invoiceNo = '',
    String opNumber = '',
    String phone = '',
    String fullName = '',
    String previousDate = '',
    required String appointmentDate,
  }) async {
    return _postJsonToScript({
      'action': 'updatePatientAppointmentDate',
      'visitId': visitId,
      'invoiceNo': isPlaceholderInvoiceId(invoiceNo) ? '' : invoiceNo,
      'opNumber': opNumber,
      'phone': phone,
      'fullName': fullName,
      'previousDate': previousDate,
      'appointmentDate': appointmentDate,
    });
  }

  /// Saves Doctor's Medical & Clinical Assessment fields for a patient visit.
  static Future<Map<String, dynamic>?> saveClinicalAssessmentOnline({
    String visitId = '',
    String invoiceNo = '',
    String opNumber = '',
    String phone = '',
    String fullName = '',
    String visitDate = '',
    String doctorConsulted = '',
    String medicalHistory = '',
    String drugAllergies = '',
    String chiefComplaint = '',
  }) async {
    return _postJsonToScript({
      'action': 'saveClinicalAssessment',
      'visitId': visitId,
      'invoiceNo': isPlaceholderInvoiceId(invoiceNo) ? '' : invoiceNo,
      'opNumber': opNumber,
      'phone': phone,
      'fullName': fullName,
      'visitDate': visitDate,
      'doctorConsulted': doctorConsulted,
      'medicalHistory': medicalHistory,
      'drugAllergies': drugAllergies,
      'chiefComplaint': chiefComplaint,
    });
  }

  /// Updates the status of a patient visit (e.g. Pending -> Completed or Removed).
  static Future<Map<String, dynamic>?> updatePatientVisitStatusOnline({
    String visitId = '',
    String invoiceNo = '',
    String opNumber = '',
    String phone = '',
    String fullName = '',
    String visitDate = '',
    String visitStatus = 'Completed',
    bool duplicateOnly = false,
  }) async {
    return _postJsonToScript({
      'action': 'updatePatientVisitStatus',
      if (duplicateOnly) 'duplicateOnly': true,
      'visitId': visitId,
      'invoiceNo': isPlaceholderInvoiceId(invoiceNo) ? '' : invoiceNo,
      'opNumber': opNumber,
      'phone': phone,
      'fullName': fullName,
      'visitDate': visitDate,
      'visitStatus': visitStatus,
    });
  }

  /// Posts patient registration and invoice to Google Apps Script & Google Sheet
  static Future<bool> syncRegistrationOnline(Patient patient, Invoice invoice) async {
    final res = await syncRegistrationOnlineWithResult(patient, invoice);
    return res != null && res['status'] != 'error';
  }

  /// Parses CSV table data handling leading empty cells, quoted fields, and embedded commas/newlines.
  static List<List<String>> _parseCsv(String csv) {
    final List<List<String>> rows = [];
    List<String> row = [];
    final cell = StringBuffer();
    bool inQuotes = false;

    for (int i = 0; i < csv.length; i++) {
      final ch = csv[i];
      if (inQuotes) {
        if (ch == '"') {
          if (i + 1 < csv.length && csv[i + 1] == '"') {
            cell.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          cell.write(ch);
        }
      } else if (ch == '"') {
        inQuotes = true;
      } else if (ch == ',') {
        row.add(cell.toString().trim());
        cell.clear();
      } else if (ch == '\r' || ch == '\n') {
        if (ch == '\r' && i + 1 < csv.length && csv[i + 1] == '\n') i++;
        row.add(cell.toString().trim());
        cell.clear();
        if (row.any((c) => c.isNotEmpty)) {
          rows.add(row);
        }
        row = [];
      } else {
        cell.write(ch);
      }
    }
    if (cell.isNotEmpty || row.isNotEmpty) {
      row.add(cell.toString().trim());
      if (row.any((c) => c.isNotEmpty)) {
        rows.add(row);
      }
    }
    return rows;
  }

  /// Dynamically locates the column index from header row based on pattern priority
  static int _findCol(List<String> headers, List<String> patterns, int fallback, {List<String> excludes = const []}) {
    for (final p in patterns) {
      final lp = p.toLowerCase();
      for (int i = 0; i < headers.length; i++) {
        final h = headers[i].toLowerCase().trim();
        if (excludes.any((ex) => h.contains(ex.toLowerCase()))) continue;
        if (lp == 'id' || lp == 'op') {
          if (h == lp || h.startsWith('$lp ') || h.endsWith(' $lp') || h.contains(' $lp ')) return i;
        } else if (h.contains(lp)) {
          return i;
        }
      }
    }
    return fallback;
  }

  /// Strips non-alphanumeric characters for dash-insensitive OP comparison.
  static String normalizeOpKey(String op) => op.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

  /// Normalizes common date/timestamp strings to yyyy-MM-dd for reliable comparisons.
  static String normalizeYmd(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return '';

    // ISO timestamp with explicit Z or timezone offset: convert to local calendar date
    if (RegExp(r'^\d{4}-\d{2}-\d{2}[T ]\d{2}:\d{2}.*(Z|[+-]\d{2}:?\d{2})$', caseSensitive: false).hasMatch(s)) {
      final isoParsed = DateTime.tryParse(s);
      if (isoParsed != null) {
        final loc = isoParsed.toLocal();
        return '${loc.year.toString().padLeft(4, '0')}-${loc.month.toString().padLeft(2, '0')}-${loc.day.toString().padLeft(2, '0')}';
      }
    }

    final ymdMatch = RegExp(r'^(\d{4})[-/](\d{1,2})[-/](\d{1,2})').firstMatch(s);
    if (ymdMatch != null) {
      final mm = int.tryParse(ymdMatch.group(2)!) ?? 0;
      final dd = int.tryParse(ymdMatch.group(3)!) ?? 0;
      if (mm >= 1 && mm <= 12 && dd >= 1 && dd <= 31) {
        return '${ymdMatch.group(1)}-${mm.toString().padLeft(2, '0')}-${dd.toString().padLeft(2, '0')}';
      }
    }

    // DD/MM/YYYY or MM/DD/YYYY (supports Indian DMY & US Google Sheets CSV MDY)
    final dmyMatch = RegExp(r'^(\d{1,2})[-/](\d{1,2})[-/](\d{4})').firstMatch(s);
    if (dmyMatch != null) {
      final p1 = int.tryParse(dmyMatch.group(1)!) ?? 0;
      final p2 = int.tryParse(dmyMatch.group(2)!) ?? 0;
      int day = p1;
      int month = p2;
      if (p2 > 12 && p1 >= 1 && p1 <= 12) {
        month = p1;
        day = p2;
      } else if (p1 > 12 && p2 >= 1 && p2 <= 12) {
        day = p1;
        month = p2;
      }
      if (month >= 1 && month <= 12 && day >= 1 && day <= 31) {
        return '${dmyMatch.group(3)}-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';
      }
    }

    // Text month formats like "15 Dec 2026" or "Dec 15, 2026"
    const months = <String, int>{
      'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6,
      'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12,
    };
    final dMonY = RegExp(r'(\d{1,2})\s+([A-Za-z]{3,})\s*,?\s*(\d{4})').firstMatch(s);
    if (dMonY != null) {
      final dd = int.tryParse(dMonY.group(1)!) ?? 0;
      final mm = months[dMonY.group(2)!.substring(0, 3).toLowerCase()] ?? 0;
      if (mm >= 1 && dd >= 1 && dd <= 31) {
        return '${dMonY.group(3)}-${mm.toString().padLeft(2, '0')}-${dd.toString().padLeft(2, '0')}';
      }
    }
    final monDY = RegExp(r'([A-Za-z]{3,})\s+(\d{1,2})\s*,?\s*(\d{4})').firstMatch(s);
    if (monDY != null) {
      final mm = months[monDY.group(1)!.substring(0, 3).toLowerCase()] ?? 0;
      final dd = int.tryParse(monDY.group(2)!) ?? 0;
      if (mm >= 1 && dd >= 1 && dd <= 31) {
        return '${monDY.group(3)}-${mm.toString().padLeft(2, '0')}-${dd.toString().padLeft(2, '0')}';
      }
    }

    final parsed = DateTime.tryParse(s);
    if (parsed != null) {
      final loc = parsed.toLocal();
      return '${loc.year.toString().padLeft(4, '0')}-${loc.month.toString().padLeft(2, '0')}-${loc.day.toString().padLeft(2, '0')}';
    }
    return '';
  }

  /// Normalizes date/timestamp strings to sortable 'yyyy-MM-dd HH:mm:ss' for latest-first ordering.
  static String sortableTimestamp(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return '';
    final ymd = normalizeYmd(s);
    if (ymd.isEmpty) return s;
    final tMatch = RegExp(r'(\d{1,2}):(\d{2})(?::(\d{2}))?').firstMatch(s);
    if (tMatch != null) {
      int hh = int.tryParse(tMatch.group(1)!) ?? 0;
      final mm = tMatch.group(2)!.padLeft(2, '0');
      final ss = (tMatch.group(3) ?? '00').padLeft(2, '0');
      if (RegExp(r'pm', caseSensitive: false).hasMatch(s) && hh < 12) hh += 12;
      if (RegExp(r'am', caseSensitive: false).hasMatch(s) && hh == 12) hh = 0;
      return '$ymd ${hh.toString().padLeft(2, '0')}:$mm:$ss';
    }
    return '$ymd 00:00:00';
  }

  /// Priority order for visit statuses so stale CSV rows never downgrade Completed/Removed visits.
  static int visitStatusPriority(String status) {
    final s = status.trim().toLowerCase();
    if (s == 'removed' || s == 'dismissed' || s == 'queue removed') return 3;
    if (s == 'completed') return 2;
    if (s == 'invoice generated' || s == 'invoiced') return 1;
    return 0;
  }

  /// Returns true when an invoice ID is empty or a synthetic CSV placeholder.
  static bool isPlaceholderInvoiceId(String id) {
    final k = id.trim().toLowerCase().replaceAll(RegExp(r'^inv-'), '');
    return k.isEmpty || k == 'sheet' || k == 'inv-sheet';
  }

  /// Matches an OP number against a user search query (exact, substring, or dash/space-insensitive).
  static bool matchesOpQuery(String op, String rawQuery) {
    final opLower = op.trim().toLowerCase();
    final qLower = rawQuery.trim().toLowerCase();
    if (opLower.isEmpty || qLower.isEmpty) return false;
    if (opLower.contains(qLower)) return true;
    final opClean = normalizeOpKey(op);
    final qClean = normalizeOpKey(rawQuery);
    return qClean.length >= 2 && opClean.contains(qClean);
  }

  /// Strips non-digit characters from a phone or identifier string.
  static String _digitsOnly(String val) => val.replaceAll(RegExp(r'\D'), '');

  /// Returns the trailing 10 digits for normalized phone comparisons, or raw digits if shorter.
  static String _last10Digits(String val) {
    final d = _digitsOnly(val);
    return d.length >= 10 ? d.substring(d.length - 10) : d;
  }

  /// Extracts a numeric age from either an explicit age value or a "25 yrs" DOB field.
  static int _extractAge(String dobVal, dynamic ageVal) {
    if (ageVal != null) {
      final parsed = int.tryParse(ageVal.toString().replaceAll(RegExp(r'\D'), ''));
      if (parsed != null && parsed > 0 && parsed < 150) return parsed;
    }
    final dobMatch = RegExp(r'\b(\d{1,3})\s*(?:yrs?|years?)\b', caseSensitive: false).firstMatch(dobVal);
    if (dobMatch != null) {
      final parsed = int.tryParse(dobMatch.group(1)!);
      if (parsed != null && parsed > 0 && parsed < 150) return parsed;
    }
    return 0;
  }

  /// Checks if a patient record matches a name/phone/OP query without confusing family members sharing a phone.
  static bool samePatientIdentity(Patient a, {String name = '', String phone = '', String opNumber = ''}) {
    final qOp = opNumber.trim().toLowerCase();
    final aOp = a.opNumber.trim().toLowerCase();
    if (qOp.isNotEmpty && aOp.isNotEmpty) {
      if (qOp == aOp) return true;
      final qKey = normalizeOpKey(qOp);
      final aKey = normalizeOpKey(aOp);
      if (qKey.length >= 2 && qKey == aKey) return true;
      return false;
    }

    final qName = name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    final aName = a.name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    final qDigits = _digitsOnly(phone);
    final aDigits = _digitsOnly(a.phone);
    final q10 = _last10Digits(phone);
    final a10 = _last10Digits(a.phone);

    final samePhone = (q10.isNotEmpty && a10.isNotEmpty && q10 == a10) ||
        (qDigits.isNotEmpty && aDigits.isNotEmpty && qDigits == aDigits);
    final sameName = qName.isNotEmpty && aName.isNotEmpty && aName == qName;

    if (samePhone && sameName) return true;
    if (samePhone && qName.isEmpty) return true;
    if (aDigits.isEmpty && qDigits.isEmpty && sameName) return true;
    return false;
  }

  /// An ID for a record read from the sheet. Family members share a phone, so the phone alone cannot identify one.
  static String patientRecordId(String opNumber, String name, String phone) {
    if (normalizeOpKey(opNumber).isNotEmpty) return 'PAT-${opNumber.trim()}';
    final cleanName = name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '_');
    return 'PAT-${[_last10Digits(phone), cleanName].where((s) => s.isNotEmpty).join('-')}';
  }

  /// True when two records are the same person. Earlier versions gave a whole family sharing a phone one ID, so an
  /// equal ID only counts when the names agree.
  static bool samePatientRecord(Patient a, Patient b) {
    if (samePatientIdentity(a, name: b.name, phone: b.phone, opNumber: b.opNumber)) return true;
    if (a.id.isEmpty || a.id != b.id) return false;
    String clean(String s) => s.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    return a.name.trim().isEmpty || b.name.trim().isEmpty || clean(a.name) == clean(b.name);
  }

  static bool hasMedicalText(String val) {
    final s = val.trim().toLowerCase();
    return s.isNotEmpty && s != 'none' && s != 'no significant medical history';
  }

  /// Queries the Apps Script search endpoint for matching patients in Google Sheets.
  static Future<List<Patient>> searchPatientsInCloud(String query) async =>
      await searchPatientsInCloudOrNull(query) ?? [];

  /// Same search, but null when the sheet could not be reached, so "not found" and "offline" can be told apart.
  static Future<List<Patient>?> searchPatientsInCloudOrNull(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return [];
    try {
      final uri = Uri.parse(defaultScriptUrl).replace(queryParameters: {
        'action': 'search',
        'query': trimmed,
      });
      final response = await http.get(uri).timeout(const Duration(seconds: 12));
      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        final list = decoded is Map
            ? ((decoded['data'] as List?) ?? (decoded['patients'] as List?) ?? [])
            : (decoded is List ? decoded : []);
        final invList = decoded is Map ? (decoded['invoices'] as List? ?? []) : [];

        final List<Patient> results = [];
        for (final item in list) {
          if (item is! Map) continue;
          final map = Map<String, dynamic>.from(item);
          final name = (map['fullName'] ?? map['patientName'] ?? map['name'] ?? '').toString().trim();
          final phone = (map['phone'] ?? '').toString().trim();
          final op = (map['opNumber'] ?? map['op'] ?? '').toString().trim();
          final dob = (map['dob'] ?? '').toString().trim();
          final addr = (map['address'] ?? map['email'] ?? '').toString().trim();
          if (name.isEmpty && phone.isEmpty && op.isEmpty) continue;

          final age = _extractAge(dob, map['age']);
          final rawGender = (map['gender'] ?? '').toString().trim();
          final gender = rawGender.isNotEmpty ? rawGender : 'Not Specified';
          final doctor = (map['doctorConsulted'] ?? map['doctor'] ?? '').toString().trim();
          final medHistory = (map['medicalHistory'] ?? '').toString().trim();
          final allergies = (map['drugAllergies'] ?? '').toString().trim();
          final disease = (map['diseaseHistory'] ?? '').toString().trim();
          final regDate = (map['registrationDate'] ?? map['timestamp'] ?? map['date'] ?? '').toString().trim();
          final idVal = (map['id'] ?? '').toString().trim();

          final exIdx = results.indexWhere((p) => samePatientIdentity(p, name: name, phone: phone, opNumber: op));
          if (exIdx >= 0) {
            final ex = results[exIdx];
            results[exIdx] = ex.copyWith(
              opNumber: ex.opNumber.isNotEmpty ? ex.opNumber : op,
              age: ex.age > 0 ? ex.age : age,
              dob: ex.dob.isNotEmpty ? ex.dob : dob,
              address: ex.address.isNotEmpty ? ex.address : addr,
              gender: ex.gender.isNotEmpty && ex.gender != 'Not Specified' ? ex.gender : gender,
              medicalHistory: hasMedicalText(ex.medicalHistory) ? ex.medicalHistory : medHistory,
              drugAllergies: hasMedicalText(ex.drugAllergies) ? ex.drugAllergies : allergies,
              diseaseHistory: ex.diseaseHistory.isNotEmpty ? ex.diseaseHistory : disease,
            );
          } else {
            results.add(Patient(
              id: idVal.isNotEmpty ? idVal : patientRecordId(op, name, phone),
              opNumber: op,
              name: name,
              phone: phone,
              dob: dob,
              age: age,
              address: addr,
              gender: gender,
              doctor: doctor,
              medicalHistory: medHistory,
              drugAllergies: allergies,
              diseaseHistory: disease,
              registrationDate: regDate,
            ));
          }
        }

        // Backfill missing OP or address from returned invoices list
        for (final invItem in invList) {
          if (invItem is! Map) continue;
          final iMap = Map<String, dynamic>.from(invItem);
          final iName = (iMap['fullName'] ?? iMap['patientName'] ?? '').toString().trim();
          final iPhone = (iMap['phone'] ?? '').toString().trim();
          final iOp = (iMap['opNumber'] ?? iMap['op'] ?? '').toString().trim();
          final iAddr = (iMap['address'] ?? iMap['email'] ?? '').toString().trim();
          if (iOp.isEmpty && iAddr.isEmpty) continue;
          for (int i = 0; i < results.length; i++) {
            if (samePatientIdentity(results[i], name: iName, phone: iPhone, opNumber: iOp)) {
              results[i] = results[i].copyWith(
                opNumber: results[i].opNumber.isNotEmpty ? results[i].opNumber : iOp,
                address: results[i].address.isNotEmpty ? results[i].address : iAddr,
              );
            }
          }
        }

        return results;
      }
    } catch (_) {}
    return null;
  }

  /// Safely retrieves a cell value from a row avoiding RangeError exceptions
  static String _safeCell(List<String> row, int index) {
    if (index >= 0 && index < row.length) {
      return row[index].trim();
    }
    return '';
  }

  /// Appends a timestamp query parameter to bypass HTTP caching on sync.
  static String _withCacheBuster(String url) {
    final sep = url.contains('?') ? '&' : '?';
    return '$url${sep}_ts=${DateTime.now().millisecondsSinceEpoch}';
  }

  /// Sends a POST JSON payload to Google Apps Script and follows 302 redirects if needed.
  /// Older deployments of Code.gs answer "success" to these requests but save them as a blank registration.
  static const _newerBackendActions = {
    'updatePatientVisitStatus',
    'saveClinicalAssessment',
    'updatePatientAppointmentDate',
    'importPatients',
    'forceDeleteAll',
  };
  static const outdatedBackendMessage =
      'The Google Sheets backend is an old version. Redeploy Code.gs (see README), then try again.';

  /// Null when the backend could not be reached.
  static Future<bool?> backendIsCurrent() async {
    try {
      final res = await http
          .get(Uri.parse(_withCacheBuster('$defaultScriptUrl?action=getVersion')))
          .timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) return null;
      final data = jsonDecode(res.body);
      return data is Map && data['status'] == 'success' && data['version'] is num && (data['version'] as num) >= 2;
    } catch (_) {
      return null;
    }
  }

  static Future<Map<String, dynamic>?> _postJsonToScript(
    Map<String, dynamic> payload, {
    Duration timeout = const Duration(seconds: 20),
  }) async {
    if (_newerBackendActions.contains(payload['action'])) {
      final current = await backendIsCurrent();
      if (current == null) return null;
      if (!current) return {'status': 'error', 'message': outdatedBackendMessage};
    }
    try {
      final response = await http
          .post(
            Uri.parse(defaultScriptUrl),
            headers: {'Content-Type': 'text/plain;charset=utf-8'},
            body: jsonEncode(payload),
          )
          .timeout(timeout);

      if (response.statusCode == 200 && response.body.isNotEmpty) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
      }
      if (response.statusCode == 302) {
        final loc = response.headers['location'];
        if (loc != null && loc.isNotEmpty) {
          final redir = await http.get(Uri.parse(loc)).timeout(const Duration(seconds: 10));
          if (redir.statusCode == 200 && redir.body.isNotEmpty) {
            final decoded = jsonDecode(redir.body);
            if (decoded is Map) return Map<String, dynamic>.from(decoded);
          }
        }
      }
    } catch (_) {}
    return null;
  }

  /// Admin Force Delete All sheet data (requires verified admin password).
  static Future<Map<String, dynamic>> forceDeleteAllOnline(String adminPassword) async {
    final res = await _postJsonToScript({
      'action': 'forceDeleteAll',
      'password': adminPassword.trim(),
    });
    if (res == null) {
      return {'status': 'error', 'message': 'Could not reach Google Apps Script. Ensure Code.gs is deployed.'};
    }
    return res;
  }

  /// Imports a list of patient records into Google Sheets via Apps Script.
  static Future<Map<String, dynamic>> importPatientsOnline(List<Map<String, dynamic>> patientsList) async {
    final res = await _postJsonToScript(
      {
        'action': 'importPatients',
        'patients': patientsList,
      },
      timeout: const Duration(seconds: 25),
    );
    if (res == null) {
      return {'status': 'error', 'message': 'Could not reach Google Apps Script. Ensure Code.gs is deployed.'};
    }
    return res;
  }

  /// Parses CSV or JSON text into normalized patient maps for bulk import.
  static List<Map<String, dynamic>> parsePatientsImportText(String rawText) {
    final text = rawText.trim();
    if (text.isEmpty) return [];

    if (text.startsWith('[') || text.startsWith('{')) {
      try {
        final decoded = jsonDecode(text);
        final List rawList = decoded is List
            ? decoded
            : (decoded is Map && decoded['patients'] is List ? decoded['patients'] as List : [decoded]);
        final List<Map<String, dynamic>> out = [];
        for (final it in rawList) {
          if (it is! Map) continue;
          final m = Map<String, dynamic>.from(it);
          final name = (m['fullName'] ?? m['name'] ?? m['patientName'] ?? '').toString().trim();
          final phone = (m['phone'] ?? m['mobile'] ?? '').toString().trim();
          if (name.isEmpty && phone.isEmpty) continue;
          final rawDob = (m['dob'] ?? '').toString().trim();
          final ageInt = _extractAge(rawDob, m['age']);
          out.add({
            'opNumber': (m['opNumber'] ?? m['op'] ?? m['opNo'] ?? '').toString().trim(),
            'fullName': name,
            'phone': phone,
            'address': (m['address'] ?? m['email'] ?? '').toString().trim(),
            'age': ageInt > 0 ? ageInt.toString() : '',
            'dob': ageInt > 0 ? '$ageInt yrs' : rawDob,
            'gender': (m['gender'] ?? 'Not Specified').toString().trim(),
            'doctorConsulted': (m['doctorConsulted'] ?? m['doctor'] ?? 'Dr. Jeswin Jose BDS').toString().trim(),
            'medicalHistory': (m['medicalHistory'] ?? '').toString().trim(),
            'drugAllergies': (m['drugAllergies'] ?? m['allergies'] ?? '').toString().trim(),
            'chiefComplaint': (m['chiefComplaint'] ?? m['complaint'] ?? '').toString().trim(),
            'diseaseHistory': (m['diseaseHistory'] ?? m['treatment'] ?? '').toString().trim(),
          });
        }
        return out;
      } catch (_) {}
    }

    final rows = _parseCsv(text);
    if (rows.isEmpty) return [];
    final first = rows[0];
    // A row holding a phone number is a patient, not a header: "Gopal" and "Thoppumpady" both contain "op".
    final hasHeader = !first.any((c) => _digitsOnly(c).length >= 7) &&
        first.any((h) {
          final l = h.toLowerCase();
          return l.contains('name') || l.contains('phone') || l.contains('mobile') || l.contains('address') ||
              RegExp(r'\bop\b').hasMatch(l);
        });

    int colOp = -1, colName = 0, colPhone = 1, colAddr = 2, colAge = 3, colGender = 4, colDoc = 5, colMed = 6, colDis = 7;
    int colAllergy = -1, colChief = -1;
    if (hasHeader) {
      colOp = _findCol(first, ['op number', 'op no', 'opnum', 'op#', 'patient id', 'op', 'id'], -1, excludes: ['option', 'copy', 'hospital', 'operation', 'stop']);
      colName = _findCol(first, ['full name', 'patient name', 'name'], 0, excludes: ['doctor', 'dentist']);
      colPhone = _findCol(first, ['phone', 'mobile', 'contact', 'cell'], 1);
      colAddr = _findCol(first, ['address', 'place', 'location', 'city', 'email'], -1);
      colAge = _findCol(first, ['age', 'dob', 'birth'], -1);
      colGender = _findCol(first, ['gender', 'sex'], -1);
      colDoc = _findCol(first, ['doctor', 'consulted', 'dentist'], -1, excludes: ['charge', 'fee']);
      colMed = _findCol(first, ['medical'], -1);
      colDis = _findCol(first, ['disease', 'treatment'], -1, excludes: ['charge', 'rate', 'nos']);
      colAllergy = _findCol(first, ['allerg', 'drug'], -1);
      colChief = _findCol(first, ['chief', 'complaint'], -1);
    } else if (first.length >= 2 && RegExp(r'^(op|[a-z]{1,4}-?\d+)', caseSensitive: false).hasMatch(first[0]) && !RegExp(r'^\d{10}$').hasMatch(first[0])) {
      colOp = 0; colName = 1; colPhone = 2; colAddr = 3; colAge = 4; colGender = 5; colDoc = 6; colMed = 7; colDis = 8;
    }

    final List<Map<String, dynamic>> out = [];
    for (int i = hasHeader ? 1 : 0; i < rows.length; i++) {
      final r = rows[i];
      final name = _safeCell(r, colName);
      final phone = _safeCell(r, colPhone);
      if (name.isEmpty && phone.isEmpty) continue;
      final rawAge = colAge >= 0 ? _safeCell(r, colAge) : '';
      final ageInt = _extractAge(rawAge, rawAge);
      out.add({
        'opNumber': colOp >= 0 ? _safeCell(r, colOp) : '',
        'fullName': name,
        'phone': phone,
        'address': colAddr >= 0 ? _safeCell(r, colAddr) : '',
        'age': ageInt > 0 ? ageInt.toString() : '',
        'dob': ageInt > 0 ? '$ageInt yrs' : rawAge,
        'gender': (colGender >= 0 ? _safeCell(r, colGender) : '').isNotEmpty ? _safeCell(r, colGender) : 'Not Specified',
        'doctorConsulted': (colDoc >= 0 ? _safeCell(r, colDoc) : '').isNotEmpty ? _safeCell(r, colDoc) : 'Dr. Jeswin Jose BDS',
        'medicalHistory': colMed >= 0 ? _safeCell(r, colMed) : '',
        'drugAllergies': colAllergy >= 0 ? _safeCell(r, colAllergy) : '',
        'chiefComplaint': colChief >= 0 ? _safeCell(r, colChief) : '',
        'diseaseHistory': colDis >= 0 ? _safeCell(r, colDis) : '',
      });
    }
    return out;
  }

  /// Fetches live data from GitHub Cloud repository AND Google Sheet cloud
  static Future<Map<String, dynamic>> fetchCloudData() async {
    final List<Patient> patients = [];
    final List<Appointment> appointments = [];
    final List<Invoice> invoices = [];
    final List<InventoryItem> inventory = [];
    final Set<String> sheetInvoiceIds = {};
    bool patientsCloudOk = false;
    bool appointmentsCloudOk = false;
    bool invoicesCloudOk = false;

    // Direct Google Apps Script and Google Sheet fetching only (no static dummy data)
    // 1. Fetch Google Apps Script live Patients
    final List<Patient> livePatients = [];
    bool livePatientsEmpty = false;
    bool liveInvoicesEmpty = false;
    try {
      final res = await http.get(Uri.parse(_withCacheBuster('$defaultScriptUrl?action=getPatients'))).timeout(const Duration(seconds: 10));
      if (res.statusCode == 200 && res.body.isNotEmpty) {
        final data = jsonDecode(res.body);
        if (data is Map && data['status'] == 'success' && data['data'] is List) {
          patientsCloudOk = true;
          PaymentTag.decodeAll(data['data']);
          final listData = data['data'] as List;
          final repTotalInv = data['totalInvoices'];
          if (listData.isEmpty) {
            livePatientsEmpty = true;
            if (repTotalInv is num && repTotalInv == 0) {
              liveInvoicesEmpty = true;
            }
          }
          for (final item in listData) {
            final name = item['fullName']?.toString().trim() ?? '';
            final phone = item['phone']?.toString().trim() ?? '';
            if (name.isEmpty && phone.isEmpty) continue;
            if (isDummyPatient(name, phone, '')) continue;

            final email = item['email']?.toString().trim() ?? '';
            final rawAddr = item['address']?.toString().trim() ?? '';
            final resolvedAddr = rawAddr.isNotEmpty ? rawAddr : email;
            final dob = item['dob']?.toString().trim() ?? '';
            final parsedAge = _extractAge(dob, item['age']);
            final rawGender = item['gender']?.toString().trim() ?? '';
            final gender = rawGender.isNotEmpty ? rawGender : 'Not Specified';
            final doctor = item['doctorConsulted']?.toString().trim() ?? 'Dr. Jeswin Jose BDS';
            final medHistory = item['medicalHistory']?.toString().trim() ?? 'None';
            final drugAllergies = item['drugAllergies']?.toString().trim() ?? '';
            final diseaseHistory = item['diseaseHistory']?.toString().trim() ?? '';
            final latestVisit = item['latestVisit']?.toString().trim() ?? '';
            final visitsCount = (item['visitsCount'] as num?)?.toInt() ?? 1;
            final totalBilled = (item['totalBilled'] as num?)?.toDouble() ?? 0.0;

            String effectiveOp = item['opNumber']?.toString().trim() ?? '';
            if (effectiveOp.isEmpty && item['visits'] is List) {
              for (final v in item['visits']) {
                if (v is Map) {
                  final vOp = (v['opNumber'] ?? v['op'] ?? '').toString().trim();
                  if (vOp.isNotEmpty) {
                    effectiveOp = vOp;
                    break;
                  }
                }
              }
            }

            final List<VisitRecord> visits = [];
            if (item['visits'] is List) {
              for (final v in item['visits']) {
                if (v is Map) {
                  final rawVDate = v['date']?.toString() ?? v['timestamp']?.toString() ?? latestVisit;
                  final vDate = normalizeYmd(rawVDate).isNotEmpty ? normalizeYmd(rawVDate) : latestVisit;
                  // Older rows have no Appointment Date: the old backend kept it as the Last Visit Date.
                  final vApptDate = [v['appointmentDate'], v['lastVisitDate'], vDate]
                      .map((d) => normalizeYmd((d ?? '').toString()))
                      .firstWhere((d) => d.isNotEmpty, orElse: () => vDate);
                  final vDoc = v['doctor']?.toString() ?? v['doctorConsulted']?.toString() ?? doctor;
                  final vTreatDesc = v['treatment']?.toString() ?? v['notes']?.toString() ?? v['diseaseHistory']?.toString() ?? diseaseHistory;
                  final vNotes = v['notes']?.toString() ?? vTreatDesc;
                  final vChief = (v['chiefComplaint'] ?? '').toString();
                  final vIdStr = (v['visitId'] ?? '').toString().trim();
                  final vInvNo = distinctInvoiceNo(v['invoiceId']?.toString() ?? v['invoiceNo']?.toString() ?? '', name, phone);
                  final vTot = (v['amount'] as num?)?.toDouble() ?? (v['totalAmount'] as num?)?.toDouble() ?? 0.0;
                  final rawVStatus = (v['visitStatus'] ?? v['status'] ?? '').toString().trim();
                  final hasValidVInv = !isPlaceholderInvoiceId(vInvNo);
                  final vStatusStr = rawVStatus.isNotEmpty
                      ? rawVStatus
                      : ((vTot <= 0 && (!hasValidVInv || vTreatDesc.trim().isEmpty)) ? 'Pending' : 'Completed');
                  final vConsult = (v['consultationCharge'] as num?)?.toDouble() ?? double.tryParse(v['consultationCharge']?.toString() ?? '') ?? 0.0;
                  final vXray = (v['xrayCharge'] as num?)?.toDouble() ?? double.tryParse(v['xrayCharge']?.toString() ?? '') ?? 0.0;
                  final vPharm = (v['pharmacyCharge'] as num?)?.toDouble() ?? double.tryParse(v['pharmacyCharge']?.toString() ?? '') ?? 0.0;
                  final vAdvance = (v['advancePayment'] as num?)?.toDouble() ?? double.tryParse((v['advancePayment'] ?? v['advancePaid'] ?? v['advance'])?.toString() ?? '') ?? 0.0;
                  final rawVBalance = v['balanceRemaining'] ?? v['balanceDue'] ?? v['balance'];
                  final vPayMode = v['paymentMode']?.toString() ?? 'Cash';

                  List<CustomChargeItem> vCustoms = [];
                  final rawCustom = v['customCharges'];
                  if (rawCustom is List) {
                    for (final ci in rawCustom) {
                      if (ci is Map) vCustoms.add(CustomChargeItem.fromJson(Map<String, dynamic>.from(ci)));
                    }
                  } else if (rawCustom is String && rawCustom.isNotEmpty) {
                    try {
                      final dec = jsonDecode(rawCustom);
                      if (dec is List) {
                        for (final ci in dec) {
                          if (ci is Map) vCustoms.add(CustomChargeItem.fromJson(Map<String, dynamic>.from(ci)));
                        }
                      }
                    } catch (_) {}
                  }

                  final customSum = vCustoms.fold<double>(0.0, (s, c) => s + c.amount);
                  final otherSum = vConsult + vXray + vPharm + customSum;
                  double vTreatCharge = (v['treatmentCharge'] as num?)?.toDouble() ?? double.tryParse(v['treatmentCharge']?.toString() ?? '') ?? 0.0;
                  if (vTreatCharge <= 0 && vTot > otherSum) {
                    vTreatCharge = vTot - otherSum;
                  }
                  final effectiveVTot = vTot > 0 ? vTot : (vConsult + vXray + vPharm + vTreatCharge + customSum);
                  final rawBalDouble = (rawVBalance != null && rawVBalance.toString().trim().isNotEmpty)
                      ? ((rawVBalance is num) ? rawVBalance.toDouble() : (double.tryParse(rawVBalance.toString()) ?? 0.0))
                      : -1.0;
                  final double vBalance = (rawBalDouble > 0 || vAdvance >= effectiveVTot || (rawBalDouble == 0 && vAdvance <= 0))
                      ? (rawBalDouble < 0 ? 0.0 : rawBalDouble)
                      : (vAdvance > 0 ? (effectiveVTot - vAdvance).clamp(0.0, double.infinity) : 0.0);
                  final vTreatNos = (v['treatmentNos'] as num?)?.toInt() ?? int.tryParse(v['treatmentNos']?.toString() ?? '') ?? 1;
                  final vTreatRate = (v['treatmentRate'] as num?)?.toDouble() ?? double.tryParse(v['treatmentRate']?.toString() ?? '') ?? (vTreatNos > 0 ? (vTreatCharge / vTreatNos) : vTreatCharge);
                  final vTs = (v['timestamp'] ?? v['date'] ?? latestVisit).toString().trim();

                  visits.add(VisitRecord(
                    visitId: vIdStr,
                    date: vApptDate.isNotEmpty ? vApptDate : vDate,
                    appointmentDate: vApptDate,
                    timestamp: vTs,
                    doctor: vDoc,
                    notes: vTreatDesc.isNotEmpty ? vTreatDesc : vNotes,
                    chiefComplaint: vChief,
                    treatment: vTreatDesc,
                    invoiceId: vInvNo.isNotEmpty ? vInvNo : (vStatusStr == 'Pending' ? '' : 'INV-SHEET'),
                    status: vStatusStr,
                    amount: effectiveVTot,
                    consultationCharge: vConsult,
                    xrayCharge: vXray,
                    pharmacyCharge: vPharm,
                    treatmentCharge: vTreatCharge,
                    treatmentNos: vTreatNos > 0 ? vTreatNos : 1,
                    treatmentRate: vTreatRate,
                    advancePayment: vAdvance,
                    balanceRemaining: vBalance,
                    paymentMode: vPayMode,
                    customCharges: vCustoms,
                  ));

                  if (effectiveVTot > 0 && vInvNo.isNotEmpty && !vInvNo.toLowerCase().contains('sheet') && !isDummyInvoice(vInvNo, name, phone)) {
                    final visitInv = Invoice(
                      id: vInvNo,
                      patientName: name,
                      phone: phone,
                      doctor: vDoc,
                      date: vDate,
                      address: resolvedAddr,
                      opNumber: effectiveOp,
                      consultationCharge: vConsult,
                      xrayCharge: vXray,
                      pharmacyCharge: vPharm,
                      treatmentCharge: vTreatCharge,
                      treatment: vTreatDesc,
                      treatmentNos: vTreatNos > 0 ? vTreatNos : 1,
                      treatmentRate: vTreatRate,
                      customCharges: vCustoms,
                      totalAmount: effectiveVTot,
                      advancePayment: vAdvance,
                      balanceRemaining: vBalance,
                      paymentMode: vPayMode,
                      notes: vNotes,
                    );
                    final exIdx = invoices.indexWhere((it) => it.id.toLowerCase() == visitInv.id.toLowerCase());
                    if (exIdx >= 0) {
                      invoices[exIdx] = invoices[exIdx].copyWith(
                        treatment: invoices[exIdx].treatment.isNotEmpty ? invoices[exIdx].treatment : visitInv.treatment,
                        treatmentCharge: invoices[exIdx].treatmentCharge > 0 ? invoices[exIdx].treatmentCharge : visitInv.treatmentCharge,
                        treatmentNos: invoices[exIdx].treatmentNos > 0 ? invoices[exIdx].treatmentNos : visitInv.treatmentNos,
                        treatmentRate: invoices[exIdx].treatmentRate > 0 ? invoices[exIdx].treatmentRate : visitInv.treatmentRate,
                        consultationCharge: invoices[exIdx].consultationCharge > 0 ? invoices[exIdx].consultationCharge : visitInv.consultationCharge,
                        xrayCharge: invoices[exIdx].xrayCharge > 0 ? invoices[exIdx].xrayCharge : visitInv.xrayCharge,
                        pharmacyCharge: invoices[exIdx].pharmacyCharge > 0 ? invoices[exIdx].pharmacyCharge : visitInv.pharmacyCharge,
                        customCharges: invoices[exIdx].customCharges.isNotEmpty ? invoices[exIdx].customCharges : visitInv.customCharges,
                        totalAmount: visitInv.totalAmount,
                        advancePayment: visitInv.advancePayment,
                        balanceRemaining: visitInv.balanceRemaining,
                        paymentMode: visitInv.paymentMode,
                        opNumber: invoices[exIdx].opNumber.isNotEmpty ? invoices[exIdx].opNumber : visitInv.opNumber,
                        address: invoices[exIdx].address.isNotEmpty ? invoices[exIdx].address : visitInv.address,
                      );
                    } else {
                      invoices.add(visitInv);
                    }
                  }
                }
              }
            }

            final latestVisits = latestVisitPerInvoice(visits);
            visits
              ..clear()
              ..addAll(latestVisits);

            final existingLiveIdx = livePatients.indexWhere(
              (p) => samePatientIdentity(p, name: name, phone: phone, opNumber: effectiveOp),
            );
            if (existingLiveIdx >= 0) {
              final ex = livePatients[existingLiveIdx];
              final isNewer = latestVisit.isNotEmpty && (ex.registrationDate.isEmpty || latestVisit.compareTo(ex.registrationDate) >= 0);
              final mergedVisits = [...ex.visits];
              for (final nv in visits) {
                final dupIdx = mergedVisits.indexWhere((ev) {
                  if (ev.visitId.isNotEmpty && nv.visitId.isNotEmpty && ev.visitId == nv.visitId) return true;
                  if (!isPlaceholderInvoiceId(ev.invoiceId) &&
                      !isPlaceholderInvoiceId(nv.invoiceId) &&
                      ev.invoiceId.toLowerCase() == nv.invoiceId.toLowerCase()) {
                    return true;
                  }
                  return (!ev.visitId.isNotEmpty || !nv.visitId.isNotEmpty) &&
                      ev.date.isNotEmpty &&
                      ev.date == nv.date &&
                      (ev.amount - nv.amount).abs() < 0.5;
                });
                if (dupIdx < 0) {
                  mergedVisits.add(nv);
                } else {
                  final existingV = mergedVisits[dupIdx];
                  if (visitStatusPriority(nv.status) > visitStatusPriority(existingV.status)) {
                    mergedVisits[dupIdx] = existingV.copyWith(
                      status: nv.status,
                      visitId: existingV.visitId.isNotEmpty ? existingV.visitId : nv.visitId,
                    );
                  } else if (existingV.visitId.isEmpty && nv.visitId.isNotEmpty) {
                    mergedVisits[dupIdx] = existingV.copyWith(visitId: nv.visitId);
                  }
                }
              }
              livePatients[existingLiveIdx] = Patient(
                id: ex.id,
                opNumber: ex.opNumber.isNotEmpty ? ex.opNumber : effectiveOp,
                name: ex.name,
                phone: ex.phone.isNotEmpty ? ex.phone : phone,
                email: email.isNotEmpty && (ex.email.isEmpty || isNewer) ? email : ex.email,
                dob: dob.isNotEmpty && (ex.dob.isEmpty || isNewer) ? dob : ex.dob,
                age: parsedAge > 0 && (ex.age == 0 || isNewer) ? parsedAge : ex.age,
                gender: gender != 'Not Specified' && (ex.gender == 'Not Specified' || isNewer) ? gender : ex.gender,
                address: resolvedAddr.isNotEmpty && (ex.address.isEmpty || isNewer) ? resolvedAddr : ex.address,
                doctor: doctor.isNotEmpty && (ex.doctor.isEmpty || isNewer) ? doctor : ex.doctor,
                medicalHistory: medHistory.isNotEmpty && medHistory != 'None' ? medHistory : ex.medicalHistory,
                drugAllergies: hasMedicalText(drugAllergies) ? drugAllergies : ex.drugAllergies,
                diseaseHistory: diseaseHistory.isNotEmpty && isNewer ? diseaseHistory : ex.diseaseHistory,
                registrationDate: isNewer ? latestVisit : ex.registrationDate,
                totalVisits: mergedVisits.length,
                totalBilled: ex.totalBilled + totalBilled,
                visits: mergedVisits,
              );
            } else {
              livePatients.add(Patient(
                id: patientRecordId(effectiveOp, name, phone),
                opNumber: effectiveOp,
                name: name,
                phone: phone,
                email: email,
                dob: dob,
                age: parsedAge,
                gender: gender,
                address: resolvedAddr,
                doctor: doctor,
                medicalHistory: medHistory,
                drugAllergies: drugAllergies,
                diseaseHistory: diseaseHistory,
                registrationDate: latestVisit,
                totalVisits: visitsCount,
                totalBilled: totalBilled,
                visits: visits,
              ));
            }
          }
        }
      }
    } catch (_) {}

    patients.addAll(livePatients);

    // 2. Always fetch Google Sheet Patients CSV and merge so OP Number / ID / Address / Age from the sheet are never skipped
    if (!livePatientsEmpty) {
      try {
      final res = await http.get(Uri.parse(_withCacheBuster(patientsSheetCsvUrl))).timeout(const Duration(seconds: 10));
      if (res.statusCode == 200 && res.body.isNotEmpty) {
        patientsCloudOk = true;
        final rows = _parseCsv(res.body);
        if (rows.isNotEmpty) {
          final headers = rows[0];
          final hasHeader = headers.any((h) =>
              h.toLowerCase().contains('time') ||
              h.toLowerCase().contains('name') ||
              h.toLowerCase().contains('phone') ||
              h.toLowerCase().contains('op'));

          final colTime = _findCol(headers, ['timestamp', 'time', 'date'], 0, excludes: ['last visit', 'lastvisit']);
          int colOp = _findCol(headers, ['op number', 'op no', 'opnum', 'op#', 'patient id', 'op'], -1, excludes: ['option', 'copy', 'hospital', 'operation', 'stop']);
          final int colIdFallback = headers.indexWhere((h) => h.toLowerCase().trim() == 'id');
          if (colOp == -1) colOp = colIdFallback;
            final colName = _findCol(headers, ['full name', 'patient name', 'name'], 1, excludes: ['doctor', 'dentist']);
            final colPhone = _findCol(headers, ['phone', 'mobile', 'contact'], 2);
            final colAddress = _findCol(headers, ['address', 'place', 'location', 'city'], -1);
            final colEmail = _findCol(headers, ['email', 'mail'], 3);
            final colDob = _findCol(headers, ['dob', 'birth', 'age'], 4);
            final colGender = _findCol(headers, ['gender', 'sex'], 5);
            final colDoctor = _findCol(headers, ['doctor', 'attending', 'consulted'], 6, excludes: ['charge', 'fee', 'amount']);
            final colMedHist = _findCol(headers, ['medical'], 7);
            final colAllergies = _findCol(headers, ['allerg', 'drug'], 8);
            final colChief = _findCol(headers, ['chief', 'complaint'], -1);
            final colDisease = _findCol(headers, ['disease', 'complaint'], 9);
            final colTreatment = _findCol(headers, ['treatment name', 'treatment procedure', 'treatment'], -1, excludes: ['charge', 'rate', 'nos', 'cost', 'fee', 'amount']);
            final colTreatmentCharge = _findCol(headers, ['treatment charge', 'procedure charge', 'treatment fee'], -1);
            final colConsult = _findCol(headers, ['consultation charge', 'consult charge', 'consultation fee', 'consult fee', 'consultation', 'consult'], 10, excludes: ['doctor', 'dentist']);
            final colXray = _findCol(headers, ['xray', 'x-ray'], 11);
            final colPharm = _findCol(headers, ['pharm', 'medicin'], 12);
            final colCustom = _findCol(headers, ['custom charges', 'custom', 'extra'], -1);
            final colTotal = _findCol(headers, ['total', 'amount'], 13);
            final colAdvance = _findCol(headers, ['advance payment', 'advance paid', 'advance'], -1);
            final colBalance = _findCol(headers, ['balance remaining', 'balance due', 'balance'], -1);
            final colPayMode = _findCol(headers, ['payment mode', 'mode', 'payment'], -1, excludes: ['advance']);
            final colInv = _findCol(headers, ['invoice'], 16, excludes: ['drive', 'url']);
            final colVisitId = _findCol(headers, ['visit id', 'visitid'], -1);
            final colVisitStatus = _findCol(headers, ['visit status', 'status'], -1);
            final colApptDate = _findCol(headers, ['appointment date', 'appt date'], -1);
            final colLastVisit = _findCol(headers, ['last visit', 'lastvisit'], -1);

            final List<Patient> csvPatients = [];
            final startIdx = hasHeader ? 1 : 0;
            for (int i = startIdx; i < rows.length; i++) {
              final r = rows[i];
              if (r.isEmpty) continue;
              final timestamp = _safeCell(r, colTime);
              if (timestamp.toLowerCase().contains('timestamp')) continue;
              final name = _safeCell(r, colName);
              final phone = _safeCell(r, colPhone);
              final rawOpPrimary = colOp >= 0 ? _safeCell(r, colOp) : '';
              final rawOp = rawOpPrimary.isNotEmpty
                  ? rawOpPrimary
                  : (colIdFallback >= 0 && colIdFallback != colOp ? _safeCell(r, colIdFallback) : '');
              if (name.isEmpty && phone.isEmpty && rawOp.isEmpty) continue;
              if (isDummyPatient(name, phone, '')) continue;

              final email = _safeCell(r, colEmail);
              final addrRaw = colAddress >= 0 ? _safeCell(r, colAddress) : '';
              final resolvedAddr = addrRaw.isNotEmpty ? addrRaw : email;
              final dob = _safeCell(r, colDob);
              final parsedAge = _extractAge(dob, null);
              final gender = _safeCell(r, colGender).isNotEmpty ? _safeCell(r, colGender) : 'Not Specified';
              final rawDoc = _safeCell(r, colDoctor);
              final doctor = rawDoc.isNotEmpty ? rawDoc : 'Dr. Jeswin Jose BDS';
              final medHistory = _safeCell(r, colMedHist).isNotEmpty ? _safeCell(r, colMedHist) : 'None';
              final drugAllergies = _safeCell(r, colAllergies).isNotEmpty ? _safeCell(r, colAllergies) : 'None';
              final disease = _safeCell(r, colDisease);
              final treatVal = colTreatment >= 0 ? _safeCell(r, colTreatment) : disease;
              final chiefComp = colChief >= 0 ? _safeCell(r, colChief) : '';
              // The complaint is not a treatment; receipts must never list it as one.
              final treatNotes = treatVal.isNotEmpty ? treatVal : (chiefComp.isNotEmpty ? '' : 'Clinical Dental Checkup');

              final cCharge = colConsult >= 0 ? (double.tryParse(_safeCell(r, colConsult).replaceAll(RegExp(r'[^0-9.]'), '')) ?? 0.0) : 0.0;
              final xCharge = colXray >= 0 ? (double.tryParse(_safeCell(r, colXray).replaceAll(RegExp(r'[^0-9.]'), '')) ?? 0.0) : 0.0;
              final pCharge = colPharm >= 0 ? (double.tryParse(_safeCell(r, colPharm).replaceAll(RegExp(r'[^0-9.]'), '')) ?? 0.0) : 0.0;
              double tCharge = colTreatmentCharge >= 0 ? (double.tryParse(_safeCell(r, colTreatmentCharge).replaceAll(RegExp(r'[^0-9.]'), '')) ?? 0.0) : 0.0;

              List<CustomChargeItem> customs = [];
              if (colCustom >= 0) {
                final rawCust = _safeCell(r, colCustom);
                if (rawCust.isNotEmpty) {
                  try {
                    final dec = jsonDecode(rawCust);
                    if (dec is List) {
                      for (final it in dec) {
                        if (it is Map) customs.add(CustomChargeItem.fromJson(Map<String, dynamic>.from(it)));
                      }
                    }
                  } catch (_) {}
                }
              }

              final custSum = customs.fold<double>(0.0, (s, c) => s + c.amount);
              final rawTotal = _safeCell(r, colTotal).replaceAll(RegExp(r'[^0-9.]'), '');
              final known = cCharge + xCharge + pCharge + custSum;
              double totalAmt = double.tryParse(rawTotal) ?? (known + tCharge);

              if (tCharge <= 0 && totalAmt > known) {
                tCharge = totalAmt - known;
              }

              final rawInv = distinctInvoiceNo(_safeCell(r, colInv), name, phone);
              final rawVisitId = colVisitId >= 0 ? _safeCell(r, colVisitId) : '';
              final rawVisitStatus = colVisitStatus >= 0 ? _safeCell(r, colVisitStatus) : '';
              final hasValidCsvInv = !isPlaceholderInvoiceId(rawInv);
              final visitStatus = rawVisitStatus.isNotEmpty
                  ? rawVisitStatus
                  : ((totalAmt <= 0 && (!hasValidCsvInv || treatVal.trim().isEmpty)) ? 'Pending' : 'Completed');
              final invNo = rawInv.isNotEmpty ? rawInv : (visitStatus == 'Pending' ? '' : 'INV-SHEET');
              double advAmt = colAdvance >= 0 ? (double.tryParse(_safeCell(r, colAdvance).replaceAll(RegExp(r'[^0-9.]'), '')) ?? 0.0) : 0.0;
              final rawBalCell = colBalance >= 0 ? _safeCell(r, colBalance).replaceAll(RegExp(r'[^0-9.]'), '') : '';
              double parsedBalCell = rawBalCell.isNotEmpty ? (double.tryParse(rawBalCell) ?? 0.0) : -1.0;
              final payTag = PaymentTag.parse(colPayMode >= 0 ? _safeCell(r, colPayMode) : '');
              final payMode = payTag.mode.isNotEmpty ? payTag.mode : 'Cash';
              final isPendingPayMode = payMode.toLowerCase().contains('pending');
              if (payTag.tagged && advAmt <= 0 && parsedBalCell <= 0) {
                advAmt = payTag.advance;
                parsedBalCell = payTag.balance;
              }
              double balAmt = 0.0;
              if (totalAmt > 0 && advAmt >= totalAmt) {
                balAmt = 0.0;
              } else if (advAmt > 0 || isPendingPayMode) {
                final expectedBal = (totalAmt - advAmt).clamp(0.0, double.infinity);
                balAmt = parsedBalCell > 0 ? parsedBalCell.clamp(0.0, expectedBal) : expectedBal;
              } else {
                balAmt = parsedBalCell > 0 ? parsedBalCell : 0.0;
              }

              final normVisitDate = normalizeYmd(timestamp);
              // Older rows have no Appointment Date: the old backend kept it as the Last Visit Date.
              var rawApptCell = colApptDate >= 0 ? normalizeYmd(_safeCell(r, colApptDate)) : '';
              if (rawApptCell.isEmpty && colLastVisit >= 0) rawApptCell = normalizeYmd(_safeCell(r, colLastVisit));
              final visitDate = rawApptCell.isNotEmpty
                  ? rawApptCell
                  : (normVisitDate.isNotEmpty ? normVisitDate : timestamp.split(' ').first);
              final visit = VisitRecord(
                visitId: rawVisitId,
                date: visitDate,
                appointmentDate: visitDate,
                timestamp: timestamp.isNotEmpty ? timestamp : visitDate,
                doctor: doctor,
                notes: visitStatus == 'Pending' ? chiefComp : treatNotes,
                chiefComplaint: chiefComp,
                treatment: treatVal,
                invoiceId: invNo,
                status: visitStatus,
                amount: totalAmt,
                consultationCharge: cCharge,
                xrayCharge: xCharge,
                pharmacyCharge: pCharge,
                treatmentCharge: tCharge,
                advancePayment: advAmt,
                balanceRemaining: balAmt,
                paymentMode: payMode,
                customCharges: customs,
              );

              final effectiveOp = rawOp;

              final existingIdx = csvPatients.indexWhere(
                (p) => samePatientIdentity(p, name: name, phone: phone, opNumber: rawOp),
              );

              if (existingIdx >= 0) {
                final ex = csvPatients[existingIdx];
                final isNewer = visitDate.isNotEmpty && (ex.registrationDate.isEmpty || visitDate.compareTo(ex.registrationDate) >= 0);
                final preservedOp = ex.opNumber.isNotEmpty ? ex.opNumber : effectiveOp;
                ex.visits.add(visit);
                csvPatients[existingIdx] = Patient(
                  id: ex.id,
                  opNumber: preservedOp,
                  name: ex.name,
                  phone: ex.phone,
                  email: email.isNotEmpty && (ex.email.isEmpty || isNewer) ? email : ex.email,
                  dob: dob.isNotEmpty && (ex.dob.isEmpty || isNewer) ? dob : ex.dob,
                  age: parsedAge > 0 && (ex.age == 0 || isNewer) ? parsedAge : ex.age,
                  gender: gender != 'Not Specified' && (ex.gender == 'Not Specified' || isNewer) ? gender : ex.gender,
                  address: resolvedAddr.isNotEmpty && (ex.address.isEmpty || isNewer) ? resolvedAddr : ex.address,
                  doctor: doctor.isNotEmpty && (ex.doctor.isEmpty || isNewer) ? doctor : ex.doctor,
                  medicalHistory: medHistory != 'None' && medHistory.isNotEmpty ? medHistory : ex.medicalHistory,
                  drugAllergies: drugAllergies != 'None' && drugAllergies.isNotEmpty ? drugAllergies : ex.drugAllergies,
                  diseaseHistory: disease.isNotEmpty && isNewer ? disease : ex.diseaseHistory,
                  registrationDate: isNewer ? visitDate : ex.registrationDate,
                  totalVisits: ex.visits.length,
                  totalBilled: ex.totalBilled + totalAmt,
                  visits: ex.visits,
                );
              } else {
                csvPatients.add(Patient(
                  id: patientRecordId(effectiveOp, name, phone),
                  opNumber: effectiveOp,
                  name: name,
                  phone: phone,
                  email: email,
                  dob: dob,
                  age: parsedAge,
                  gender: gender,
                  address: resolvedAddr,
                  doctor: doctor,
                  medicalHistory: medHistory,
                  drugAllergies: drugAllergies,
                  diseaseHistory: disease,
                  registrationDate: visitDate,
                  totalVisits: 1,
                  totalBilled: totalAmt,
                  visits: [visit],
                ));
              }
            }
            for (int i = 0; i < csvPatients.length; i++) {
              final latest = latestVisitPerInvoice(csvPatients[i].visits);
              if (latest.length != csvPatients[i].visits.length) {
                csvPatients[i] = csvPatients[i].copyWith(
                  visits: latest,
                  totalVisits: latest.length,
                  totalBilled: latest.fold<double>(0.0, (s, v) => s + v.amount),
                );
              }
            }
            if (csvPatients.isNotEmpty) {
              if (patients.isEmpty) {
                patients.addAll(csvPatients);
              } else {
                for (final cp in csvPatients) {
                  final idx = patients.indexWhere(
                    (p) => samePatientIdentity(p, name: cp.name, phone: cp.phone, opNumber: cp.opNumber),
                  );
                  if (idx >= 0) {
                    final ex = patients[idx];
                    final mergedVisits = [...ex.visits];
                    for (final cv in cp.visits) {
                      final dupIdx = mergedVisits.indexWhere((ev) {
                        if (ev.visitId.isNotEmpty && cv.visitId.isNotEmpty && ev.visitId == cv.visitId) return true;
                        if (!isPlaceholderInvoiceId(ev.invoiceId) &&
                            !isPlaceholderInvoiceId(cv.invoiceId) &&
                            ev.invoiceId.toLowerCase() == cv.invoiceId.toLowerCase()) {
                          return true;
                        }
                        return (!ev.visitId.isNotEmpty || !cv.visitId.isNotEmpty) &&
                            ev.date.isNotEmpty &&
                            ev.date == cv.date &&
                            (ev.amount - cv.amount).abs() < 0.5;
                      });
                      if (dupIdx < 0) {
                        mergedVisits.add(cv);
                      } else {
                        final existingV = mergedVisits[dupIdx];
                        if (visitStatusPriority(cv.status) > visitStatusPriority(existingV.status)) {
                          mergedVisits[dupIdx] = existingV.copyWith(
                            status: cv.status,
                            visitId: existingV.visitId.isNotEmpty ? existingV.visitId : cv.visitId,
                          );
                        } else if (existingV.visitId.isEmpty && cv.visitId.isNotEmpty) {
                          mergedVisits[dupIdx] = existingV.copyWith(visitId: cv.visitId);
                        }
                      }
                    }
                    patients[idx] = ex.copyWith(
                      opNumber: ex.opNumber.isNotEmpty ? ex.opNumber : cp.opNumber,
                      address: ex.address.isNotEmpty ? ex.address : cp.address,
                      email: ex.email.isNotEmpty ? ex.email : cp.email,
                      dob: ex.dob.isNotEmpty ? ex.dob : cp.dob,
                      age: ex.age > 0 ? ex.age : cp.age,
                      gender: ex.gender.isNotEmpty && ex.gender != 'Not Specified' ? ex.gender : cp.gender,
                      doctor: ex.doctor.isNotEmpty && !ex.doctor.contains('Attending') ? ex.doctor : cp.doctor,
                      medicalHistory: hasMedicalText(ex.medicalHistory) ? ex.medicalHistory : cp.medicalHistory,
                      drugAllergies: hasMedicalText(ex.drugAllergies) ? ex.drugAllergies : cp.drugAllergies,
                      totalVisits: mergedVisits.length,
                      visits: mergedVisits,
                    );
                  } else {
                    patients.add(cp);
                  }
                }
              }
            }
        }
      }
    } catch (_) {}
    }

    // 3. Fetch Google Sheet Appointments CSV directly + Apps Script status
    try {
      final res = await http.get(Uri.parse(_withCacheBuster(appointmentsSheetCsvUrl))).timeout(const Duration(seconds: 10));
      if (res.statusCode == 200 && res.body.isNotEmpty) {
        appointmentsCloudOk = true;
        final rows = _parseCsv(res.body);
        if (rows.isNotEmpty) {
          // Sheets made by older versions have no header row: the first row is already a booking.
          final hasHeader = !_safeCell(rows[0], 0).toUpperCase().startsWith('APT-');
          final headers = hasHeader ? rows[0] : <String>[];

          final colId = _findCol(headers, ['appointment', 'id', 'booking'], 0);
          final colName = _findCol(headers, ['patient', 'name'], 1);
          final colPhone = _findCol(headers, ['phone', 'mobile'], 2);
          final colDate = _findCol(headers, ['date', 'day'], 4);
          final colTime = _findCol(headers, ['time', 'slot'], 5);
          final colDoctor = _findCol(headers, ['doctor'], 6);
          final colReason = _findCol(headers, ['reason', 'procedure', 'purpose'], 7);
          final colStatus = _findCol(headers, ['status'], 8);
          final colNotes = _findCol(headers, ['note', 'remark'], 11);

          final startIdx = hasHeader ? 1 : 0;
          for (int i = startIdx; i < rows.length; i++) {
            final r = rows[i];
            if (r.isEmpty) continue;
            final aptId = _safeCell(r, colId);
            if (aptId.toLowerCase().contains('appointment') && hasHeader) continue;
            final pName = _safeCell(r, colName);
            final phone = _safeCell(r, colPhone);
            if (pName.isEmpty && phone.isEmpty) continue;
            if (isDummyAppointment(aptId, pName, phone)) continue;

            final dateStr = normalizeYmd(_safeCell(r, colDate));
            if (dateStr.isEmpty) continue;
            final timeSlot = normalizeTimeSlot(_safeCell(r, colTime));
            final rawDoc = _safeCell(r, colDoctor);
            final doctor = rawDoc.isNotEmpty ? rawDoc : 'Dr. Jeswin Jose BDS';
            final rawReason = _safeCell(r, colReason);
            final reason = rawReason.isNotEmpty ? rawReason : 'General Consultation & Checkup';
            final rawStatus = _safeCell(r, colStatus);
            final status = rawStatus.isNotEmpty ? rawStatus : 'Upcoming';
            final notes = _safeCell(r, colNotes);

            final apt = Appointment(
              id: aptId,
              patientName: pName,
              phone: phone,
              doctor: doctor,
              date: dateStr,
              timeSlot: timeSlot,
              reason: reason,
              status: status == 'Scheduled' ? 'Upcoming' : status,
              notes: notes,
            );

            final existingIdx = appointments.indexWhere((a) => a.id == apt.id);
            if (existingIdx >= 0) {
              appointments[existingIdx] = apt;
            } else {
              appointments.add(apt);
            }
          }
        }
      }
    } catch (_) {}

    // Apps Script appointments for latest statuses
    try {
      final res = await http.get(Uri.parse(_withCacheBuster('$defaultScriptUrl?action=getAppointments&type=all'))).timeout(const Duration(seconds: 10));
      if (res.statusCode == 200 && res.body.isNotEmpty) {
        final data = jsonDecode(res.body);
        if (data is Map && data['status'] == 'success' && data['data'] is List) {
          appointmentsCloudOk = true;
          for (final item in data['data']) {
            final aptId = item['appointmentId']?.toString().trim() ?? '';
            final pName = item['patientName']?.toString().trim() ?? '';
            final phone = item['phone']?.toString().trim() ?? '';
            if (aptId.isEmpty || isDummyAppointment(aptId, pName, phone)) continue;

            final existingIdx = appointments.indexWhere((a) => a.id == aptId);
            if (existingIdx >= 0) {
              if (item['status'] != null) {
                final st = item['status'].toString().trim();
                appointments[existingIdx].status = st == 'Scheduled' ? 'Upcoming' : st;
              }
            } else {
              final rawDate = normalizeYmd(item['date']?.toString() ?? '');
              if (rawDate.isNotEmpty) {
                final st = (item['status'] ?? 'Upcoming').toString().trim();
                appointments.add(Appointment(
                  id: aptId,
                  patientName: pName,
                  phone: phone,
                  doctor: (item['doctor'] ?? 'Dr. Jeswin Jose BDS').toString().trim(),
                  date: rawDate,
                  timeSlot: normalizeTimeSlot((item['time'] ?? '').toString()),
                  reason: (item['reason'] ?? 'General Consultation & Checkup').toString().trim(),
                  status: st == 'Scheduled' ? 'Upcoming' : st,
                  notes: (item['notes'] ?? '').toString().trim(),
                ));
              }
            }
          }
        }
      }
    } catch (_) {}

    // 4. Fetch Google Sheet Invoices CSV & Accounts
    if (liveInvoicesEmpty) {
      invoicesCloudOk = true;
    } else {
    try {
      final res = await http.get(Uri.parse(_withCacheBuster(invoicesSheetCsvUrl))).timeout(const Duration(seconds: 10));
      if (res.statusCode == 200 && res.body.isNotEmpty) {
        invoicesCloudOk = true;
        final rows = _parseCsv(res.body);
        if (rows.isNotEmpty) {
          final headers = rows[0];
          final hasHeader = headers.any((h) =>
              h.toLowerCase().contains('invoice') ||
              h.toLowerCase().contains('name') ||
              h.toLowerCase().contains('bill') ||
              h.toLowerCase().contains('date'));

          final colId = _findCol(headers, ['invoice no', 'invoice number', 'invoice', 'inv', 'bill', 'id'], 0);
          final colOp = _findCol(headers, ['op number', 'op no', 'opnum', 'op#', 'patient id', 'op'], -1, excludes: ['option', 'copy', 'hospital', 'operation', 'stop']);
          final colDate = _findCol(headers, ['date', 'time', 'timestamp'], -1);
          final colName = _findCol(headers, ['patient name', 'full name', 'patient', 'name'], -1);
          final colPhone = _findCol(headers, ['phone', 'mobile', 'contact', 'cell'], -1);
          final colDoctor = _findCol(headers, ['doctor', 'dentist', 'attending', 'consulted'], -1, excludes: ['charge', 'fee', 'amount']);
          final colTreatment = _findCol(headers, ['treatment name', 'treatment procedure', 'treatment'], -1, excludes: ['charge', 'rate', 'nos', 'cost', 'fee', 'amount']);
          final colTreatmentCharge = _findCol(headers, ['treatment charge', 'procedure charge', 'treatment fee'], -1);
          final colTreatmentNos = _findCol(headers, ['treatment nos', 'nos', 'qty', 'quantity'], -1);
          final colTreatmentRate = _findCol(headers, ['treatment rate', 'rate', 'unit price'], -1);
          final colConsult = _findCol(headers, ['consultation charge', 'consult charge', 'consultation fee', 'consultation', 'consult'], -1, excludes: ['doctor', 'dentist']);
          final colXray = _findCol(headers, ['xray', 'x-ray'], -1);
          final colPharm = _findCol(headers, ['pharm', 'medicin', 'medicine'], -1);
          final colCustom = _findCol(headers, ['custom charges', 'custom', 'extra'], -1);
          final colTotal = _findCol(headers, ['total amount', 'total', 'amount', 'fee'], -1);
          final colAdvance = _findCol(headers, ['advance payment', 'advance paid', 'advance'], -1);
          final colBalance = _findCol(headers, ['balance remaining', 'balance due', 'balance'], -1);
          final colPayMode = _findCol(headers, ['payment mode', 'payment', 'mode', 'method'], -1);
          final colAddress = _findCol(headers, ['address', 'place', 'location', 'city'], -1);

          final startIdx = hasHeader ? 1 : 0;
          for (int i = startIdx; i < rows.length; i++) {
            final r = rows[i];
            if (r.isEmpty) continue;

            String invId = _safeCell(r, colId);
            if (invId.toLowerCase().contains('invoice') && hasHeader) continue;

            // Handle column fallback if header is absent
            String rawOp = colOp >= 0 ? _safeCell(r, colOp) : '';
            String rawDate = colDate >= 0 ? _safeCell(r, colDate) : '';
            String pName = colName >= 0 ? _safeCell(r, colName) : '';
            String phone = colPhone >= 0 ? _safeCell(r, colPhone) : '';
            String rawDoc = colDoctor >= 0 ? _safeCell(r, colDoctor) : '';
            String rawTreatment = colTreatment >= 0 ? _safeCell(r, colTreatment) : '';
            String rawTreatmentCharge = colTreatmentCharge >= 0 ? _safeCell(r, colTreatmentCharge) : '';
            String rawTreatmentNos = colTreatmentNos >= 0 ? _safeCell(r, colTreatmentNos) : '';
            String rawTreatmentRate = colTreatmentRate >= 0 ? _safeCell(r, colTreatmentRate) : '';
            String rawConsult = colConsult >= 0 ? _safeCell(r, colConsult) : '';
            String rawXray = colXray >= 0 ? _safeCell(r, colXray) : '';
            String rawPharm = colPharm >= 0 ? _safeCell(r, colPharm) : '';
            String rawCustom = colCustom >= 0 ? _safeCell(r, colCustom) : '';
            String rawTotal = colTotal >= 0 ? _safeCell(r, colTotal) : '';
            String rawAdvance = colAdvance >= 0 ? _safeCell(r, colAdvance) : '';
            String rawBalance = colBalance >= 0 ? _safeCell(r, colBalance) : '';
            String rawPayMode = colPayMode >= 0 ? _safeCell(r, colPayMode) : '';
            String rawAddress = colAddress >= 0 ? _safeCell(r, colAddress) : '';

            // Handle legacy 11 or 12 column format without headers
            if (!hasHeader) {
              if (r.length >= 12) {
                // 0: inv, 1: op, 2: date, 3: name, 4: phone, 5: doc, 6: consult, 7: xray, 8: pharm, 9: total, 10: mode
                rawOp = _safeCell(r, 1);
                rawDate = _safeCell(r, 2);
                pName = _safeCell(r, 3);
                phone = _safeCell(r, 4);
                rawDoc = _safeCell(r, 5);
                rawConsult = _safeCell(r, 6);
                rawXray = _safeCell(r, 7);
                rawPharm = _safeCell(r, 8);
                rawTotal = _safeCell(r, 9);
                rawPayMode = _safeCell(r, 10);
              } else if (r.length >= 10) {
                // 0: inv, 1: date, 2: name, 3: phone, 4: doc, 5: consult, 6: xray, 7: pharm, 8: total, 9: mode
                rawDate = _safeCell(r, 1);
                pName = _safeCell(r, 2);
                phone = _safeCell(r, 3);
                rawDoc = _safeCell(r, 4);
                rawConsult = _safeCell(r, 5);
                rawXray = _safeCell(r, 6);
                rawPharm = _safeCell(r, 7);
                rawTotal = _safeCell(r, 8);
                rawPayMode = _safeCell(r, 9);
              }
            }

            if (pName.isEmpty && phone.isEmpty && invId.isEmpty) continue;
            invId = distinctInvoiceNo(invId, pName, phone);
            if (isDummyInvoice(invId, pName, phone)) continue;

            String dateStr = rawDate;
            final dMatch = RegExp(r'^(\d{1,2})[\/\-](\d{1,2})[\/\-](\d{4})').firstMatch(dateStr);
            if (dMatch != null) {
              final normalized = normalizeYmd(dateStr);
              if (normalized.isNotEmpty) dateStr = normalized;
            } else if (dateStr.length >= 10 && RegExp(r'^\d{4}-\d{2}-\d{2}').hasMatch(dateStr)) {
              dateStr = dateStr.substring(0, 10);
            }

            final doctor = rawDoc.isNotEmpty ? rawDoc : 'Dr. Jeswin Jose BDS';
            final consult = double.tryParse(rawConsult.replaceAll(RegExp(r'[^0-9.]'), '')) ?? 0.0;
            final xray = double.tryParse(rawXray.replaceAll(RegExp(r'[^0-9.]'), '')) ?? 0.0;
            final pharm = double.tryParse(rawPharm.replaceAll(RegExp(r'[^0-9.]'), '')) ?? 0.0;
            final tCharge = double.tryParse(rawTreatmentCharge.replaceAll(RegExp(r'[^0-9.]'), '')) ?? 0.0;
            final tNos = int.tryParse(rawTreatmentNos.replaceAll(RegExp(r'[^0-9]'), '')) ?? 1;
            final tRate = double.tryParse(rawTreatmentRate.replaceAll(RegExp(r'[^0-9.]'), '')) ?? (tNos > 0 && tCharge > 0 ? (tCharge / tNos) : tCharge);

            List<CustomChargeItem> customs = [];
            if (rawCustom.isNotEmpty) {
              try {
                final dec = jsonDecode(rawCustom);
                if (dec is List) {
                  for (final item in dec) {
                    if (item is Map) customs.add(CustomChargeItem.fromJson(Map<String, dynamic>.from(item)));
                  }
                }
              } catch (_) {}
            }

            final rawTot = double.tryParse(rawTotal.replaceAll(RegExp(r'[^0-9.]'), ''));
            final payTag = PaymentTag.parse(rawPayMode);
            double advAmt = double.tryParse(rawAdvance.replaceAll(RegExp(r'[^0-9.]'), '')) ?? 0.0;
            final customSum = customs.fold<double>(0.0, (s, c) => s + c.amount);
            final total = (rawTot != null && rawTot > 0) ? rawTot : (consult + xray + pharm + tCharge + customSum);
            if (total <= 0) continue;
            final cleanBalStr = rawBalance.replaceAll(RegExp(r'[^0-9.]'), '');
            double parsedBalInv = cleanBalStr.isNotEmpty ? (double.tryParse(cleanBalStr) ?? 0.0) : -1.0;
            if (payTag.tagged && advAmt <= 0 && parsedBalInv <= 0) {
              advAmt = payTag.advance;
              parsedBalInv = payTag.balance;
            }
            final balAmt = (parsedBalInv > 0 || advAmt >= total || (parsedBalInv == 0 && advAmt <= 0))
                ? (parsedBalInv < 0 ? 0.0 : parsedBalInv)
                : (advAmt > 0 ? (total - advAmt).clamp(0.0, double.infinity) : 0.0);
            final payMode = payTag.mode.isNotEmpty ? payTag.mode : 'Cash';

            final knownCharges = consult + xray + pharm + customSum;
            double resolvedTreatmentCharge = tCharge;
            if (knownCharges >= total) {
              resolvedTreatmentCharge = 0.0;
            } else {
              resolvedTreatmentCharge = total - knownCharges;
            }
            String resolvedTreatment = rawTreatment;
            if (resolvedTreatment.isEmpty) {
              final cleanIId = invId.replaceAll(RegExp(r'^INV-'), '').toLowerCase().trim();
              for (final p in patients) {
                for (final v in p.visits) {
                  final cleanVId = v.invoiceId.replaceAll(RegExp(r'^INV-'), '').toLowerCase().trim();
                  if (cleanVId.isNotEmpty && cleanIId.isNotEmpty && cleanVId == cleanIId) {
                    if (v.notes.isNotEmpty) resolvedTreatment = v.notes;
                    break;
                  }
                }
                if (resolvedTreatment.isNotEmpty) break;
              }
            }
            if (resolvedTreatment.isEmpty) {
              resolvedTreatment = 'Dental Treatment & Procedure';
            }
            final resolvedRate = tRate > 0 ? tRate : (tNos > 0 ? (resolvedTreatmentCharge / tNos) : resolvedTreatmentCharge);

            final inv = Invoice(
              id: invId,
              patientName: pName,
              phone: phone,
              doctor: doctor,
              date: dateStr,
              address: rawAddress,
              opNumber: rawOp,
              consultationCharge: consult,
              xrayCharge: xray,
              pharmacyCharge: pharm,
              treatmentCharge: resolvedTreatmentCharge,
              treatment: resolvedTreatment,
              treatmentNos: tNos > 0 ? tNos : 1,
              treatmentRate: resolvedRate,
              customCharges: customs,
              totalAmount: total,
              advancePayment: advAmt,
              balanceRemaining: balAmt,
              paymentMode: payMode,
            );

            final existingIdx = invoices.indexWhere((it) => it.id.toLowerCase() == inv.id.toLowerCase());
            final isRepeatedRow = !sheetInvoiceIds.add(inv.id.toLowerCase());
            if (existingIdx >= 0) {
              final cur = invoices[existingIdx];
              // Advance, balance and mode always move together; the last sheet row for an invoice is the current one.
              final hasPay = inv.advancePayment > 0 ||
                  inv.balanceRemaining > 0 ||
                  inv.paymentMode.toLowerCase().contains('pending');
              final pay = (hasPay || isRepeatedRow) ? inv : cur;
              invoices[existingIdx] = inv.copyWith(
                treatment: inv.treatment.isNotEmpty ? inv.treatment : cur.treatment,
                treatmentCharge: inv.treatmentCharge > 0 ? inv.treatmentCharge : cur.treatmentCharge,
                consultationCharge: inv.consultationCharge > 0 ? inv.consultationCharge : cur.consultationCharge,
                xrayCharge: inv.xrayCharge > 0 ? inv.xrayCharge : cur.xrayCharge,
                pharmacyCharge: inv.pharmacyCharge > 0 ? inv.pharmacyCharge : cur.pharmacyCharge,
                advancePayment: pay.advancePayment,
                balanceRemaining: pay.balanceRemaining,
                paymentMode: pay.paymentMode,
                opNumber: inv.opNumber.isNotEmpty ? inv.opNumber : cur.opNumber,
                address: inv.address.isNotEmpty ? inv.address : cur.address,
                notes: inv.notes.isNotEmpty ? inv.notes : cur.notes,
                customCharges: inv.customCharges.isNotEmpty ? inv.customCharges : cur.customCharges,
              );
            } else {
              invoices.add(inv);
            }
          }
        }
      }
    } catch (_) {}
    }

    // Bidirectional OP & address enrichment between Patients and Invoices sheets
    for (int i = 0; i < invoices.length; i++) {
      final inv = invoices[i];
      if (inv.opNumber.isEmpty) continue;
      final pIdx = patients.indexWhere((p) => samePatientIdentity(p, name: inv.patientName, phone: inv.phone, opNumber: inv.opNumber));
      if (pIdx >= 0 && patients[pIdx].opNumber.isEmpty) {
        patients[pIdx] = patients[pIdx].copyWith(
          opNumber: inv.opNumber,
          address: patients[pIdx].address.isNotEmpty ? patients[pIdx].address : inv.address,
        );
      }
    }
    for (int i = 0; i < invoices.length; i++) {
      final inv = invoices[i];
      if (inv.opNumber.isNotEmpty && inv.address.isNotEmpty) continue;
      final pIdx = patients.indexWhere((p) => samePatientIdentity(p, name: inv.patientName, phone: inv.phone, opNumber: inv.opNumber));
      if (pIdx >= 0) {
        final pat = patients[pIdx];
        if ((inv.opNumber.isEmpty && pat.opNumber.isNotEmpty) || (inv.address.isEmpty && pat.address.isNotEmpty)) {
          invoices[i] = inv.copyWith(
            opNumber: inv.opNumber.isNotEmpty ? inv.opNumber : pat.opNumber,
            address: inv.address.isNotEmpty ? inv.address : pat.address,
          );
        }
      }
    }

    // 5. Fetch Google Apps Script live Pharmacy Stock
    try {
      final res = await http.get(Uri.parse('$defaultScriptUrl?action=getPharmacyStock')).timeout(const Duration(seconds: 10));
      if (res.statusCode == 200 && res.body.isNotEmpty) {
        final data = jsonDecode(res.body);
        if (data is Map && data['status'] == 'success' && data['data'] is List) {
          for (final it in data['data']) {
            final id = it['itemId']?.toString().trim() ?? '';
            final name = it['itemName']?.toString().trim() ?? '';
            if (id.isEmpty && name.isEmpty) continue;

            final invItem = InventoryItem(
              id: id.isNotEmpty ? id : 'MED-${inventory.length + 1001}',
              name: name,
              category: it['category']?.toString() ?? 'Medicines',
              batch: it['batchNo']?.toString() ?? 'AMX-2026-A1',
              expiryDate: it['expiryDate']?.toString() ?? '2027-12-31',
              unitPrice: (it['unitPrice'] as num?)?.toDouble() ?? 10.0,
              quantity: (it['quantity'] as num?)?.toInt() ?? 100,
              minStockThreshold: (it['minThreshold'] as num?)?.toInt() ?? 20,
            );

            final existingIdx = inventory.indexWhere((x) => x.id == invItem.id);
            if (existingIdx >= 0) {
              inventory[existingIdx] = invItem;
            } else {
              inventory.add(invItem);
            }
          }
        }
      }
    } catch (_) {}

    // Enrich appointments with patient OP numbers for OP-based search
    for (int i = 0; i < appointments.length; i++) {
      final apt = appointments[i];
      if (apt.opNumber.isNotEmpty) continue;
      final pMatch = patients.where((p) => samePatientIdentity(p, name: apt.patientName, phone: apt.phone));
      if (pMatch.isNotEmpty && pMatch.first.opNumber.isNotEmpty) {
        appointments[i] = Appointment(
          id: apt.id,
          opNumber: pMatch.first.opNumber,
          patientName: apt.patientName,
          phone: apt.phone,
          doctor: apt.doctor,
          date: apt.date,
          timeSlot: apt.timeSlot,
          reason: apt.reason,
          status: apt.status,
          notes: apt.notes,
        );
      }
    }

    // Final strict filter: remove any dummy test data
    patients.removeWhere((p) => isDummyPatient(p.name, p.phone, p.id));
    appointments.removeWhere((a) => isDummyAppointment(a.id, a.patientName, a.phone));
    invoices.removeWhere((i) => isDummyInvoice(i.id, i.patientName, i.phone));

    // Sort visits, patients, and invoices newest-first cleanly
    for (int i = 0; i < patients.length; i++) {
      final p = patients[i];
      if (p.visits.length > 1) {
        final sortedVisits = List<VisitRecord>.from(p.visits)
          ..sort((a, b) {
            final kA = sortableTimestamp(a.timestamp.isNotEmpty ? a.timestamp : (a.appointmentDate.isNotEmpty ? a.appointmentDate : a.date));
            final kB = sortableTimestamp(b.timestamp.isNotEmpty ? b.timestamp : (b.appointmentDate.isNotEmpty ? b.appointmentDate : b.date));
            return kB.compareTo(kA);
          });
        patients[i] = p.copyWith(visits: sortedVisits);
      }
    }
    String patientSortKey(Patient p) {
      String best = sortableTimestamp(p.registrationDate);
      for (final v in p.visits) {
        final vk = sortableTimestamp(v.timestamp.isNotEmpty ? v.timestamp : (v.appointmentDate.isNotEmpty ? v.appointmentDate : v.date));
        if (vk.compareTo(best) > 0) best = vk;
      }
      return best;
    }
    patients.sort((a, b) => patientSortKey(b).compareTo(patientSortKey(a)));
    invoices.sort((a, b) {
      final dCmp = sortableTimestamp(b.date).compareTo(sortableTimestamp(a.date));
      if (dCmp != 0) return dCmp;
      return b.id.compareTo(a.id);
    });

    return {
      'patients': patients,
      'appointments': appointments,
      'invoices': invoices,
      'inventory': inventory,
      'patientsCloudOk': patientsCloudOk,
      'appointmentsCloudOk': appointmentsCloudOk,
      'invoicesCloudOk': invoicesCloudOk,
    };
  }

  /// Alias for backward compatibility
  static Future<Map<String, dynamic>> fetchGoogleSheetData() async {
    return fetchCloudData();
  }
}
