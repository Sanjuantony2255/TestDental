import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dental_care_app/models/appointment.dart';
import 'package:dental_care_app/models/invoice.dart';
import 'package:dental_care_app/models/patient.dart';
import 'package:dental_care_app/services/api_service.dart';
import 'package:dental_care_app/services/storage_service.dart';

// Headers of a sheet created before the Advance Payment / Balance Remaining columns existed.
const _invoiceHeader =
    '"Invoice No","Date & Time","Patient Name","Phone","Doctor Consulted","Consultation Charge","X-Ray Charge","Pharmacy Charge","Total Amount","Payment Mode","Google Drive URL","OP Number","Treatment","Treatment Charge","Treatment Nos","Treatment Rate","Custom Charges","Address"';
const _patientHeader =
    '"OP Number","Timestamp","Full Name","Phone","Email","DOB","Gender","Medical History","Disease History","Last Visit Date","Doctor Consulted","Consultation Charge","X-Ray Charge","Pharmacy Charge","Total Amount","Payment Mode","Invoice No","Google Drive Invoice URL"';

String _invoiceRow(String mode, {String name = 'Asha Menon', String phone = '9447000001', String id = 'INV-20261215-1111'}) =>
    '"$id","2026-12-15 10:00:00","$name","$phone","Dr. Jeswin Jose BDS","0","0","0","2000","$mode","","OP-2612-1001","RCT","2000","1","2000","[]","Thrissur"';
String _patientRow(String mode, {String name = 'Asha Menon', String phone = '9447000001', String id = 'INV-20261215-1111'}) =>
    '"OP-2612-1001","2026-12-15 10:00:00","$name","$phone","Thrissur","34","Female","","RCT","2026-12-15","Dr. Jeswin Jose BDS","0","0","0","2000","$mode","$id",""';

MockClient _cloud(List<String> patients, List<String> invoices, {List<Map<String, dynamic>>? posts, Object? directory}) {
  return MockClient((req) async {
    if (req.method == 'POST') {
      posts?.add(Map<String, dynamic>.from(jsonDecode(req.body) as Map));
      return http.Response('{"status":"success"}', 200);
    }
    final sheet = req.url.queryParameters['sheet'];
    if (sheet == 'Patients') return http.Response([_patientHeader, ...patients].join('\n'), 200);
    if (sheet == 'Invoices') return http.Response([_invoiceHeader, ...invoices].join('\n'), 200);
    if (req.url.queryParameters['action'] == 'getPatients' && directory != null) {
      return http.Response(jsonEncode({'status': 'success', 'data': directory}), 200);
    }
    return http.Response('', 500);
  });
}

Future<StorageService> _synced(MockClient client) => http.runWithClient(() async {
      final storage = StorageService();
      expect(await storage.syncWithCloud(), isTrue);
      return storage;
    }, () => client);

void _expectAmounts(StorageService s, double advance, double balance, String mode) {
  expect(s.invoices, hasLength(1));
  expect(s.patients, hasLength(1));
  expect(s.patients.first.visits, hasLength(1));
  final visit = s.patients.first.visits.first;
  final shown = s.resolveInvoiceWithStoredData(s.invoices.first);
  for (final got in [
    [s.invoices.first.advancePayment, s.invoices.first.balanceRemaining, s.invoices.first.paymentMode],
    [visit.advancePayment, visit.balanceRemaining, visit.paymentMode],
    [shown.advancePayment, shown.balanceRemaining, shown.paymentMode],
  ]) {
    expect(got, [advance, balance, mode]);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  const partPaid = 'Cash (Advance: 500.00, Balance: 1500.00)';

  test('Advance and balance from another device show when the sheet has no such columns', () async {
    final s = await _synced(_cloud([_patientRow(partPaid)], [_invoiceRow(partPaid)]));
    _expectAmounts(s, 500, 1500, 'Cash');
  });

  test('Apps Script directory response is decoded the same way', () async {
    final directory = [
      {
        'fullName': 'Asha Menon',
        'phone': '9447000001',
        'opNumber': 'OP-2612-1001',
        'latestVisit': '2026-12-15 10:00:00',
        'visits': [
          {'timestamp': '2026-12-15 10:00:00', 'invoiceNo': 'INV-20261215-1111', 'treatment': 'RCT', 'totalAmount': 2000, 'paymentMode': partPaid}
        ],
      }
    ];
    final s = await _synced(_cloud([], [_invoiceRow(partPaid)], directory: directory));
    _expectAmounts(s, 500, 1500, 'Cash');
  });

  test('The last sheet row wins after a further payment, full settlement or clearing', () async {
    const more = 'Card (Advance: 1200.00, Balance: 800.00)';
    _expectAmounts(
        await _synced(_cloud([_patientRow(partPaid), _patientRow(more)], [_invoiceRow(partPaid), _invoiceRow(more)])), 1200, 800, 'Card');
    const settled = 'Cash (Advance: 2000.00, Balance: 0.00)';
    _expectAmounts(
        await _synced(_cloud([_patientRow(partPaid), _patientRow(settled)], [_invoiceRow(partPaid), _invoiceRow(settled)])), 2000, 0, 'Cash');
    _expectAmounts(
        await _synced(_cloud([_patientRow(partPaid), _patientRow('Cash')], [_invoiceRow(partPaid), _invoiceRow('Cash')])), 0, 0, 'Cash');
  });

  test('Uploads carry the amounts both as fields and inside Payment Mode', () async {
    final posts = <Map<String, dynamic>>[];
    await http.runWithClient(
      () => ApiService.completePatientTreatmentOnline(
        patient: Patient(
            id: 'P1', opNumber: 'OP-1', name: 'Asha Menon', phone: '9447000001', gender: 'Female', doctor: 'Dr', registrationDate: '2026-12-15'),
        invoice: Invoice(
            id: 'INV-1', patientName: 'Asha Menon', phone: '9447000001', doctor: 'Dr', date: '2026-12-15',
            totalAmount: 2000, advancePayment: 500, balanceRemaining: 1500, paymentMode: 'Cash'),
      ),
      () => _cloud([], [], posts: posts),
    );
    expect(posts.single['advancePayment'], 500);
    expect(posts.single['balanceRemaining'], 1500);
    expect(posts.single['paymentMode'], partPaid);
  });

  test('Real patients are not hidden by the demo-record filter', () async {
    final s = await _synced(_cloud(
      [_patientRow('Cash', name: 'Rajesh Kumar')],
      [_invoiceRow('Cash', name: 'Rajesh Kumar')],
    ));
    expect(s.patients, hasLength(1));
    expect(s.invoices, hasLength(1));
    expect(ApiService.isDummyPatient('Anil', '9876543210', ''), isFalse);
    expect(ApiService.isDummyPatient('Rajesh Kumar', '9876543210', ''), isTrue);
  });

  test('Patients sharing an old repeated invoice number stay separate', () async {
    const id = 'INV-20261215-0002';
    const other = 'Card (Advance: 700.00, Balance: 1300.00)';
    final s = await _synced(_cloud(
      [
        _patientRow(partPaid, id: id),
        _patientRow(other, id: id, name: 'Binu Raj', phone: '9447000002').replaceFirst('OP-2612-1001', 'OP-2612-1002'),
      ],
      [
        _invoiceRow(partPaid, id: id),
        _invoiceRow(other, id: id, name: 'Binu Raj', phone: '9447000002').replaceFirst('OP-2612-1001', 'OP-2612-1002'),
      ],
    ));
    expect({for (final i in s.invoices) i.patientName: i.advancePayment}, {'Asha Menon': 500, 'Binu Raj': 700});
    // Same value as in tests/advance-balance.test.js: website and app must agree.
    expect(ApiService.distinctInvoiceNo(id, 'Asha  Menon', '+91 9447000001'), 'INV-20261215-0002-5676');
    expect(ApiService.distinctInvoiceNo('INV-20261215-1234', 'Asha Menon', '9447000001'), 'INV-20261215-1234');
  });

  test('PaymentTag leaves ordinary payment modes alone', () {
    expect(PaymentTag.encode('Cash', 0, 0), 'Cash');
    expect(PaymentTag.encode(partPaid, 500, 1500), partPaid);
    expect(PaymentTag.parse('Cheque (SBI)').mode, 'Cheque (SBI)');
    expect(Invoice.fromJson({'id': 'INV-1', 'totalAmount': 2000, 'paymentMode': partPaid}).balanceRemaining, 1500);
  });

  test('An old backend never receives requests it would save as blank registrations', () async {
    for (final version in [null, 2]) {
      final posts = <String>[];
      final client = MockClient((req) async {
        if (req.method == 'POST') {
          posts.add((jsonDecode(req.body) as Map)['action'].toString());
          return http.Response('{"status":"success"}', 200);
        }
        return http.Response(
            version == null ? '{"status":"error","message":"Invalid action parameter"}' : '{"status":"success","version":$version}', 200);
      });
      final res = await http.runWithClient(
          () => ApiService.updatePatientVisitStatusOnline(
              visitId: 'V1', phone: '9447000001', fullName: 'Asha Menon', visitStatus: 'Completed'),
          () => client);
      expect(res?['status'], version == null ? 'error' : 'success');
      expect(posts, version == null ? isEmpty : ['updatePatientVisitStatus']);
    }
  });

  test('The first booking is shown when the Appointments sheet has no header row', () async {
    final client = MockClient((req) async => req.url.queryParameters['sheet'] == 'Appointments'
        ? http.Response(
            '"APT-1","Vidya Phone","9447000002","","2099-01-05","10:00","Dr. A","RCT","Scheduled","","2026-12-04 18:07:56",""\n'
            '"APT-2","Second","9447000003","","2099-01-06","11:00","Dr. A","RCT","Scheduled","","2026-12-04 18:07:56",""',
            200)
        : http.Response('', 500));
    final data = await http.runWithClient(ApiService.fetchCloudData, () => client);
    expect((data['appointments'] as List).map((a) => a.patientName), ['Vidya Phone', 'Second']);
  });

  group('duplicate cards', () {
    const row = '"OP-7","2099-01-17 17:20:26","Asha Nair","9876501234","","30 yrs","Female","","","LAST","DOC","0","0","0","0","Cash","",""';
    String visit(String date, [String doctor = 'Dr. Jeswin Jose BDS']) => row.replaceFirst('LAST', date).replaceFirst('DOC', doctor);
    List<VisitRecord> waiting(StorageService s) =>
        s.patients.expand((p) => p.visits).where((v) => v.status == 'Pending').toList();
    Patient asha(String visitId, {String doctor = 'Dr. Jeswin Jose BDS', String time = '17:20:26'}) => Patient(
          id: 'PAT-OP-7',
          opNumber: 'OP-7',
          name: 'Asha Nair',
          phone: '9876501234',
          gender: 'Female',
          doctor: doctor,
          registrationDate: '2099-01-17',
          visits: [
            VisitRecord(
                visitId: visitId, date: '2099-01-17', timestamp: '2099-01-17 $time', doctor: doctor, notes: '', invoiceId: '', status: 'Pending', amount: 0)
          ],
        );

    test('a date change stored as a second row shows as one card on the new date, on every phone', () async {
      final cloud = _cloud([visit('2099-01-17'), visit('2099-01-25', 'Dr. Jeswin Jose BDS (Doctor)')], []);
      await http.runWithClient(() async {
        final s = StorageService();
        await s.clearAllDataLocally();
        await s.syncWithCloud();
        expect(waiting(s).map((v) => v.appointmentDate), ['2099-01-25']);
        // The phone that registered the visit still has its own copy.
        await s.clearAllDataLocally();
        await s.savePatient(asha('V1'));
        await s.updatePatientAppointmentDate(
            patient: s.patients.single, visitId: 'V1', previousDate: '2099-01-17', appointmentDate: '2099-01-25');
        await s.syncWithCloud();
        expect(waiting(s).map((v) => v.appointmentDate), ['2099-01-25']);
        final card = waiting(s).single;
        await s.updatePatientVisitStatus(patient: s.patients.single, visitId: card.visitId, visitDate: card.date, status: 'Completed');
        await s.syncWithCloud();
        expect(waiting(s), isEmpty, reason: 'the copy does not come back');
      }, () => cloud);
    });

    test('two registrations for one doctor and day show once and are closed together', () async {
      await http.runWithClient(() async {
        final s = StorageService();
        await s.clearAllDataLocally();
        await s.savePatient(asha('V1'));
        expect(s.findPendingVisit(asha(''), date: '2099-01-17', doctor: 'Dr. Jeswin Jose BDS (Doctor)')?.visitId, 'V1');
        expect(s.findPendingVisit(asha(''), date: '2099-01-18', doctor: 'Dr. Jeswin Jose BDS'), isNull);
        await s.savePatient(asha('V2', time: '18:00:00'));
        expect(waiting(s), hasLength(1));
        expect(waiting(s).single.mergedVisitIds, hasLength(1));
        await s.savePatient(asha('V3', doctor: 'Dr. Other', time: '19:00:00'));
        expect(waiting(s), hasLength(2), reason: 'another doctor is another visit');
        await s.updatePatientVisitStatus(
            patient: s.patients.single,
            visitId: waiting(s).firstWhere((v) => v.mergedVisitIds.isNotEmpty).visitId,
            visitDate: '2099-01-17',
            status: 'Completed');
        await s.syncWithCloud();
        expect(waiting(s).map((v) => v.visitId), ['V3']);
      }, () => MockClient((_) async => http.Response('', 500)));
    });

    test('appointments: one card per patient, doctor and day', () {
      Appointment apt(String id, {String name = 'Asha Nair', String doctor = 'Dr. A', String date = '2099-01-17', String status = 'Upcoming', String notes = ''}) =>
          Appointment(id: id, patientName: name, phone: '9876501234', doctor: doctor, date: date, timeSlot: '10:00', status: status, notes: notes);
      final list = StorageService.mergeDuplicateAppointments([
        apt('A1', notes: 'Scheduled via Registration (VisitRef:V1)'),
        apt('A2', doctor: 'Dr. A (Doctor)'),
        apt('A3', doctor: 'Dr. B'),
        apt('A4', date: '2099-01-18'),
        apt('A5', name: 'Ravi Nair'),
        apt('A6', status: 'Cancelled'),
      ]);
      expect(list.map((a) => a.id), ['A2', 'A3', 'A4', 'A5', 'A6']);
      expect(list.first.duplicateIds, ['A1']);
    });

    test('a second booking for the same doctor and day is found', () async {
      await http.runWithClient(() async {
        final s = StorageService();
        await s.clearAllDataLocally();
        Appointment apt(String id, String time, {String doctor = 'Dr. A', String notes = ''}) => Appointment(
            id: id, patientName: 'Asha Nair', phone: '9876501234', doctor: doctor, date: '2099-01-17', timeSlot: time, notes: notes);
        const auto = 'Scheduled via Registration (VisitRef:V1)';
        await s.saveAppointment(apt('A1', '10:00', notes: auto));
        expect(s.findExistingBooking(apt('A2', '15:30')), isNull, reason: 'the automatic booking may get a real time');
        await s.saveAppointment(apt('A1', '15:30', notes: auto));
        expect(s.findExistingBooking(apt('A2', '16:00'))?.id, 'A1');
        expect(s.findExistingBooking(apt('A2', '16:00', doctor: 'Dr. B')), isNull);
      }, () => MockClient((_) async => http.Response('', 500)));
    });
  });

  test('Phone numbers (same cases in data-integrity.test.js)', () {
    const cases = {
      '9876501234': '9876501234', '+91 98765 01234': '9876501234', '919876501234': '9876501234', '09876501234': '9876501234',
      '98765-01234': '9876501234', '+971 50 123 4567': '+971501234567', '0097150 1234567': '+971501234567', '': '', '987650123': '',
      '98765012345': '', '5876501234': '', '9999999999': '', '98765abc34': '', '98+76501234': '', '+91 12345 67890': '',
    };
    cases.forEach((raw, want) => expect(ApiService.normalizePhone(raw), want, reason: raw));
  });
}
