import 'dart:convert';
import 'dart:io';

import 'package:dental_care_app/constants/treatments.dart';
import 'package:dental_care_app/models/appointment.dart';
import 'package:dental_care_app/models/invoice.dart';
import 'package:dental_care_app/models/patient.dart';
import 'package:dental_care_app/screens/accounts_screen.dart';
import 'package:dental_care_app/screens/appointments_screen.dart';
import 'package:dental_care_app/screens/doctor_screen.dart';
import 'package:dental_care_app/screens/home_screen.dart';
import 'package:dental_care_app/screens/registration_screen.dart';
import 'package:dental_care_app/screens/search_records_screen.dart';
import 'package:dental_care_app/services/api_service.dart';
import 'package:dental_care_app/services/storage_service.dart';
import 'package:dental_care_app/widgets/invoice_receipt_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

String _day(int offset) => DateFormat('yyyy-MM-dd').format(DateTime.now().add(Duration(days: offset)));

/// A small stand-in for the Google Sheet. No test here can reach the real one.
class _FakeSheet {
  bool offline = false;
  Duration delay = Duration.zero;
  final posts = <Map<String, dynamic>>[];
  final visits = <String, Map<String, dynamic>>{};
  final appointments = <String, Map<String, dynamic>>{};

  Future<http.Response> handle(http.Request req) async {
    if (offline) throw const SocketException('offline');
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    if (req.method == 'POST') {
      final body = req.body.startsWith('{')
          ? Map<String, dynamic>.from(jsonDecode(req.body) as Map)
          : Map<String, dynamic>.from(req.bodyFields);
      posts.add(body);
      return http.Response(jsonEncode(_save(body)), 200);
    }
    const headers = ['OP Number', 'Timestamp', 'Full Name', 'Phone', 'Email', 'DOB', 'Gender', 'Medical History',
      'Drug Allergies', 'Chief Complaint', 'Treatment', 'Last Visit Date', 'Doctor Consulted', 'Total Amount',
      'Advance Payment', 'Balance Remaining', 'Payment Mode', 'Invoice No', 'Visit ID', 'Visit Status', 'Appointment Date'];
    String csv(List<Object?> cells) => cells.map((c) => '"${c ?? ''}"').join(',');
    switch (req.url.queryParameters['sheet']) {
      case 'Patients':
        return http.Response([
          csv(headers),
          for (final v in visits.values)
            csv([v['opNumber'], '${v['date']} 09:00:00', v['fullName'], v['phone'], '', '30 yrs', 'Female',
              v['medicalHistory'], v['drugAllergies'], v['chiefComplaint'], v['treatment'], v['date'], 'Dr. A',
              v['totalAmount'], v['advancePayment'], v['balanceRemaining'], v['paymentMode'], v['invoiceNo'],
              v['visitId'], v['visitStatus'], v['appointmentDate']]),
        ].join('\n'), 200);
      case 'Appointments':
        return http.Response([
          csv(['Appointment ID', 'Patient Name', 'Phone', 'Email', 'Date', 'Time', 'Doctor', 'Reason', 'Status', 'Notes']),
          for (final a in appointments.values)
            csv([a['id'], a['patientName'], a['phone'], '', a['date'], a['time'], a['doctor'], a['reason'], a['status'], '']),
        ].join('\n'), 200);
      case 'Invoices':
        return http.Response('"Invoice No","Date & Time","Patient Name","Phone","Total Amount"', 200);
    }
    return http.Response('', 500);
  }

  Map<String, dynamic> _save(Map<String, dynamic> b) {
    switch (b['action']) {
      case 'addAppointment':
        final id = 'APT-SHEET-${appointments.length + 1}';
        appointments[id] = {...b, 'id': id, 'status': 'Scheduled'};
        return {'status': 'success', 'appointment': {'appointmentId': id}};
      case 'rescheduleAppointment':
      case 'updateAppointmentStatus':
        final a = appointments[b['appointmentId']];
        if (a == null) return {'status': 'error', 'message': 'Appointment not found'};
        a.addAll({
          if (b['newDate'] != null) 'date': b['newDate'],
          if (b['newTime'] != null) 'time': b['newTime'],
          if (b['status'] != null) 'status': b['status'],
        });
        return {'status': 'success'};
      default:
        (visits[b['visitId'] as String] ??= {}).addAll(b);
        return {'status': 'success'};
    }
  }
}

Patient _patient(String name, String phone, String op, String visitId, {String complaint = '', String allergies = ''}) =>
    Patient(
      id: 'PAT-$op',
      opNumber: op,
      name: name,
      phone: phone,
      age: 30,
      gender: 'Female',
      doctor: 'Dr. A',
      drugAllergies: allergies,
      diseaseHistory: complaint,
      registrationDate: _day(0),
      visits: [
        VisitRecord(visitId: visitId, date: _day(0), doctor: 'Dr. A', notes: complaint, chiefComplaint: complaint, invoiceId: '', amount: 0),
      ],
    );

Invoice _bill(String id, Patient p, double total, double advance, double balance, {String mode = 'Cash'}) => Invoice(
      id: id, patientName: p.name, phone: p.phone, opNumber: p.opNumber, doctor: 'Dr. A', date: _day(0), treatment: 'RCT',
      treatmentCharge: total, treatmentRate: total, totalAmount: total, advancePayment: advance, balanceRemaining: balance,
      paymentMode: mode,
    );

Future<bool> _register(StorageService s, Patient p) async {
  await s.savePatient(p);
  return s.submitOrQueue(p, null, staffIntakeOnly: true, visitId: p.visits.first.visitId, visitStatus: 'Pending',
      chiefComplaint: p.diseaseHistory);
}

Future<void> _idle() => Future<void>.delayed(const Duration(milliseconds: 50));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _FakeSheet sheet;
  late StorageService storage;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    sheet = _FakeSheet();
    storage = StorageService();
    await storage.clearAllDataLocally();
  });

  void syncTest(String name, Future<void> Function() body) =>
      test(name, () => http.runWithClient(body, () => MockClient(sheet.handle)));

  group('Sync', () {
    syncTest('settling a balance reaches the sheet and keeps the complaint', () async {
      final p = _patient('Asha', '9000000001', 'OP-1', 'V1', complaint: 'Tooth pain');
      await _register(storage, p);
      await storage.saveInvoiceAndSync(_bill('INV-1', p, 2000, 500, 1500), visitId: 'V1');
      expect(await storage.saveInvoiceAndSync(_bill('INV-1', p, 2000, 2000, 0), visitStatus: 'Completed'), isTrue);
      final row = sheet.visits['V1']!;
      expect([row['balanceRemaining'], row['advancePayment'], row['chiefComplaint']], [0, 2000, 'Tooth pain']);
      expect(sheet.posts.last.containsKey('drugAllergies'), isFalse, reason: 'a payment must not rewrite medical data');
      expect(sheet.visits, hasLength(1));
    });

    syncTest('family members sharing a phone stay separate', () async {
      await _register(storage, _patient('Asha', '9000000001', 'OP-1', 'V1', allergies: 'Penicillin'));
      await _register(storage, _patient('Baby', '9000000001', 'OP-2', 'V2'));
      await storage.clearAllDataLocally();
      expect(await storage.syncWithCloud(), isTrue);
      expect(storage.patients.map((p) => p.id).toSet(), hasLength(2));
      expect(storage.patients.firstWhere((p) => p.name == 'Asha').drugAllergies, 'Penicillin');
      expect(ApiService.hasMedicalText(storage.patients.firstWhere((p) => p.name == 'Baby').drugAllergies), isFalse);
    });

    syncTest('offline work survives a restart, then is sent once, in order', () async {
      sheet.offline = true;
      final p = _patient('Ravi', '9000000002', 'OP-3', 'V3');
      expect(await _register(storage, p), isFalse);
      expect(await storage.saveInvoiceAndSync(_bill('INV-3', p, 1000, 400, 600), visitId: 'V3'), isFalse);
      expect(await storage.syncWithCloud(), isFalse, reason: 'offline must not be reported as synced');
      await storage.initialize();
      expect(storage.patients.single.visits.single.balanceRemaining, 600);
      sheet.offline = false;
      expect(storage.lastSyncOk, isFalse);
      expect(await storage.syncWithCloud(), isTrue);
      expect(storage.lastSyncOk, isTrue);
      await storage.syncWithCloud();
      expect(sheet.posts.map((x) => x['action']), ['patientRegistration', 'completePatientTreatment']);
      expect(storage.patients.single.visits, hasLength(1));
    });

    syncTest('a change made during an upload is kept, and parallel syncs send once', () async {
      sheet.delay = const Duration(milliseconds: 60);
      final first = _register(storage, _patient('One', '9000000004', 'OP-4', 'V4'));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final second = _register(storage, _patient('Two', '9000000005', 'OP-5', 'V5'));
      await Future.wait([first, second, storage.syncWithCloud(), storage.syncWithCloud()]);
      expect(sheet.posts.map((x) => x['visitId']), ['V4', 'V5']);
      expect(storage.patients, hasLength(2));
    });

    syncTest('an offline booking can be rescheduled, then reaches the sheet in 24-hour time', () async {
      sheet.offline = true;
      await storage.saveAppointment(Appointment(
          id: 'APT-LOCAL-1', patientName: 'Nila', phone: '9000000006', doctor: 'Dr. A', date: _day(1), timeSlot: '02:30 PM', reason: 'RCT'));
      await storage.rescheduleAppointment('APT-LOCAL-1', _day(4), '16:00', 'Dr. B', '');
      await _idle();
      await storage.syncWithCloud();
      expect(storage.appointments.single.date, _day(4));
      sheet.offline = false;
      await storage.syncWithCloud();
      await _idle();
      expect(sheet.posts.first['time'], '14:30');
      expect([sheet.appointments.values.single['date'], sheet.appointments.values.single['time']], [_day(4), '16:00']);
      expect(storage.appointments.single.id, 'APT-SHEET-1');
      await storage.updateAppointmentStatus('APT-SHEET-1', 'Cancelled');
      await _idle();
      expect(sheet.appointments.values.single['status'], 'Cancelled');
    });

    syncTest('a bill for an unknown visit does not take over a visit booked for later', () async {
      final p = _patient('Later', '9000000007', 'OP-7', 'V7');
      await storage.savePatient(p.copyWith(visits: [p.visits.single.copyWith(appointmentDate: _day(5), date: _day(5))]));
      await storage.saveInvoice(_bill('INV-7', p, 500, 0, 0), visitId: 'V8');
      final visits = storage.patients.single.visits;
      expect(visits, hasLength(2));
      expect(visits.firstWhere((v) => v.visitId == 'V7').amount, 0);
    });
  });

  test('times are always 24-hour', () {
    const cases = {'2:30 PM': '14:30', '02:30:00 PM': '14:30', '14:30 AM': '14:30', '12:15 AM': '00:15', '9:05': '09:05', '': '10:00'};
    cases.forEach((raw, want) => expect(ApiService.normalizeTimeSlot(raw), want, reason: raw));
    expect(ApiService.isTimeSlot('soon'), isFalse);
  });

  test('treatment names containing commas stay whole', () {
    final name = kDentalTreatments.firstWhere((t) => t.contains(','));
    expect(splitTreatments('RCT, $name, My own work'), ['RCT', name, 'My own work']);
  });

  test('accounts: Monday week, payment groups and categories add up', () async {
    final p = _patient('Acc', '9000000008', 'OP-8', 'V8');
    for (final (i, mode) in ['Google Pay', 'UPI (Pending)', 'Card', 'Cash', 'Bank Transfer'].indexed) {
      await storage.saveInvoice(_bill('INV-A$i', p, 100.0 * (i + 1), 0, 0, mode: mode));
    }
    final s = storage.getAccountsSummary('week');
    expect([s['upiTotal'], s['pendingTotal'], s['cardTotal'], s['cashTotal'], s['otherPaymentTotal']], [100, 200, 300, 400, 500]);
    expect([s['filteredRevenue'], s['treatmentTotal']], [1500, 1500]);
  });

  testWidgets('PDF receipt works with Malayalam, long text and many rows', (tester) async {
    final invoice = Invoice(
      id: 'INV-12/2026', patientName: 'ആശ മേനോൻ', phone: '9000000009', date: _day(0),
      doctor: kClinicDoctors.firstWhere((d) => d.runes.any((r) => r > 0xD00)),
      address: 'A very long house name “quoted” – ' * 8, opNumber: 'OP-9', treatment: 'RCT', treatmentCharge: 1000,
      customCharges: [for (int i = 0; i < 12; i++) CustomChargeItem(title: 'Extra ₹ $i', amount: 10)],
      totalAmount: 1120, advancePayment: 500, balanceRemaining: 620, paymentMode: 'Cash',
    );
    final bytes = await tester.runAsync(() => InvoiceReceiptDialog.generateInvoicePdfBytes(invoice));
    expect(String.fromCharCodes(bytes!.take(5)), '%PDF-');
    expect(InvoiceReceiptDialog.fileBaseName(invoice), isNot(contains('/')));
    expect(InvoiceReceiptDialog.generatePrintableHtml(invoice.copyWith(patientName: '<b>x</b>')), isNot(contains('<b>x</b>')));
  });

  group('Screens', () {
    Future<void> show(WidgetTester tester, Widget screen) async {
      tester.view.physicalSize = const Size(1100, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: screen)));
      await tester.pump();
    }

    testWidgets('the status badge says Offline when a sync fails, and Accounts fits a phone', (tester) async {
      await storage.saveInvoice(_bill('INV-BIG', _patient('Big', '9000000015', 'OP-15', 'V15'), 1234567.5, 0, 0));
      await storage.setUserRole('admin');
      tester.view.physicalSize = const Size(800, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.runAsync(() => http.runWithClient(storage.syncWithCloud, () => MockClient((_) async => http.Response('', 500))));
      await tester.pumpWidget(MaterialApp(home: HomeScreen(storage: storage)));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Offline'), findsOneWidget);
      expect(find.text('Live'), findsNothing);
      tester.view.physicalSize = const Size(375, 3000);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: AccountsScreen(storage: storage))));
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
      await storage.setUserRole('staff');
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('booking form opens prefilled, and refuses a short phone and a bad time', (tester) async {
      await show(tester, AppointmentsScreen(storage: storage, bookFor: _patient('Meera', '9000000010', 'OP-10', 'V10')));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextField, 'Meera'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, '9000000010'), '12345');
      await tester.pump();
      expect(find.widgetWithText(TextField, 'OP-10'), findsNothing, reason: 'the OP belongs to the other phone');
      await tester.tap(find.text('Confirm Appointment & Sync'));
      await tester.pump();
      expect(find.text('Please enter a 10-digit phone number.'), findsOneWidget);
      expect(storage.appointments, isEmpty);
    });

    testWidgets('an overdue appointment can be rescheduled, and a booking can be cancelled', (tester) async {
      await tester.runAsync(() => http.runWithClient(
            () => storage.saveAppointment(Appointment(
                id: 'APT-OLD', patientName: 'Old Visit', phone: '9000000011', doctor: 'Dr. A', date: _day(-3), timeSlot: '14:30', reason: 'RCT')),
            () => MockClient((_) async => http.Response('', 500)),
          ));
      await show(tester, AppointmentsScreen(storage: storage));
      await tester.tap(find.textContaining('All ('));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reschedule'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_day(0)));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(DatePickerDialog), findsOneWidget);
      await tester.tap(find.descendant(of: find.byType(DatePickerDialog), matching: find.text('Cancel')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel Appointment'));
      await tester.pumpAndSettle();
      expect(storage.appointments.single.status, 'Cancelled');
    });

    testWidgets('doctor: an empty bill and an advance above the total are refused', (tester) async {
      await storage.savePatient(_patient('Bill Me', '9000000012', 'OP-12', 'V12'));
      await show(tester, DoctorScreen(storage: storage));
      await tester.tap(find.text('View').first);
      await tester.pumpAndSettle();
      final generate = find.widgetWithText(ElevatedButton, 'Generate Invoice').last;
      await tester.ensureVisible(generate);
      await tester.tap(generate);
      await tester.pump();
      expect(find.textContaining('Enter at least one charge'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextFormField, '🩺 Consultation Charge (₹)'), '1,500.50');
      await tester.enterText(find.widgetWithText(TextFormField, 'Advance Payment (₹)'), '2000');
      await tester.pump();
      expect(find.text('₹1500.50'), findsWidgets);
      await tester.tap(generate);
      await tester.pump();
      expect(find.textContaining('advance cannot be more'), findsOneWidget);
      expect(storage.invoices, isEmpty);
    });

    testWidgets('registration: another name removes the previous patient\'s details', (tester) async {
      await storage.savePatient(_patient('Asha Nair', '9000000013', 'OP-13', 'V13').copyWith(address: 'Old House'));
      await show(tester, RegistrationScreen(storage: storage));
      await tester.enterText(find.widgetWithText(TextFormField, 'Patient Full Name *'), 'Asha Nair');
      await tester.enterText(find.byWidgetPredicate((w) => w is TextField && w.keyboardType == TextInputType.phone), '9000000013');
      await tester.pump();
      expect(find.text('Old House'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextFormField, 'Patient Full Name *'), 'Baby Nair');
      await tester.pump();
      expect(find.text('Old House'), findsNothing);
      expect(find.text('OP-13'), findsNothing);
    });

    testWidgets('search finds a bill by its treatment', (tester) async {
      final p = _patient('Searchable', '9000000014', 'OP-14', 'V14');
      await storage.savePatient(p);
      await storage.saveInvoice(_bill('INV-14', p, 700, 0, 0), visitId: 'V14');
      await show(tester, SearchRecordsScreen(storage: storage));
      await tester.enterText(find.byType(TextField).first, 'rct');
      await tester.pump();
      expect(find.text('Searchable'), findsWidgets);
      expect(find.text('INV-14'), findsWidgets);
    });
  });
}
