import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dental_care_app/models/patient.dart';
import 'package:dental_care_app/models/appointment.dart';
import 'package:dental_care_app/models/invoice.dart';
import 'package:dental_care_app/services/storage_service.dart';
import 'package:dental_care_app/services/api_service.dart';
import 'package:dental_care_app/constants/treatments.dart';
import 'package:dental_care_app/widgets/invoice_receipt_dialog.dart';
import 'package:dental_care_app/screens/registration_screen.dart';
import 'package:dental_care_app/screens/doctor_screen.dart';
import 'package:dental_care_app/screens/patients_screen.dart';
import 'package:dental_care_app/screens/search_records_screen.dart';
import 'package:dental_care_app/screens/home_screen.dart';
import 'package:dental_care_app/screens/accounts_screen.dart';
import 'package:dental_care_app/screens/advance_balance_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  group('Dental Care App Models & Service Unit Tests', () {
    test('Patient model serialization and deserialization', () {
      final patient = Patient(
        id: 'PAT-TEST-1',
        opNumber: 'OP-999',
        name: 'Test Patient',
        phone: '9845000000',
        gender: 'Male',
        doctor: 'Dr. Jeswin Jose BDS',
        registrationDate: '2026-10-24',
        medicalHistory: 'None',
        totalVisits: 2,
        totalBilled: 1500.0,
      );

      final json = patient.toJson();
      final fromJson = Patient.fromJson(json);

      expect(fromJson.name, 'Test Patient');
      expect(fromJson.phone, '9845000000');
      expect(fromJson.totalBilled, 1500.0);
    });

    test('Invoice calculation and charge validation', () {
      final invoice = Invoice(
        id: 'INV-TEST-001',
        patientName: 'Test Patient',
        phone: '9845000000',
        doctor: 'Dr. Jeswin Jose BDS',
        date: '2026-10-24',
        consultationCharge: 350.0,
        treatmentCharge: 1000.0,
        treatment: 'SCALING & POLISHING',
        xrayCharge: 200.0,
        pharmacyCharge: 450.0,
        customCharges: [
          CustomChargeItem(title: 'Lab Fee', amount: 500.0),
          CustomChargeItem(title: 'Anesthesia Kit', amount: 200.0),
        ],
        totalAmount: 2700.0,
        paymentMode: 'UPI / Online',
      );

      expect(invoice.totalAmount, 2700.0);
      expect(invoice.treatment, 'SCALING & POLISHING');
      expect(invoice.treatmentCharge, 1000.0);
      expect(invoice.customCharges.length, 2);
      expect(invoice.customCharges[0].title, 'Lab Fee');
      expect(invoice.customCharges[0].amount, 500.0);

      final sum = invoice.consultationCharge +
          invoice.treatmentCharge +
          invoice.xrayCharge +
          invoice.pharmacyCharge +
          invoice.customCharges.fold(0.0, (acc, c) => acc + c.amount);
      expect(sum, 2700.0);

      // Verify InvoiceReceiptDialog.getInvoiceItemRows exactly matches totalAmount
      final rows = InvoiceReceiptDialog.getInvoiceItemRows(invoice);
      final rowsSum = rows.fold<double>(0.0, (s, r) => s + r.amount);
      expect(rowsSum, 2700.0);

      // JSON serialization & deserialization check
      final json = invoice.toJson();
      final fromJson = Invoice.fromJson(json);
      expect(fromJson.treatment, 'SCALING & POLISHING');
      expect(fromJson.treatmentCharge, 1000.0);
      expect(fromJson.customCharges.length, 2);
      expect(fromJson.customCharges[1].title, 'Anesthesia Kit');
      expect(fromJson.customCharges[1].amount, 200.0);
      expect(fromJson.totalAmount, 2700.0);
    });

    test('Invoice breakdown reconciles exactly when extra charges match total amount (Vishnu case)', () {
      final invoice = Invoice(
        id: '2026-11171158',
        patientName: 'Vishnu',
        phone: '8921399906',
        doctor: 'Dr. Jeswin Jose BDS',
        date: '17/11/2026',
        consultationCharge: 0.0,
        treatmentCharge: 450.0, // legacy sheet might have mistakenly calculated 450
        xrayCharge: 200.0,
        pharmacyCharge: 200.0,
        customCharges: [
          CustomChargeItem(title: 'SS', amount: 450.0),
        ],
        totalAmount: 850.0,
        paymentMode: 'Cash',
      );

      final rows = InvoiceReceiptDialog.getInvoiceItemRows(invoice);
      final rowsTotal = rows.fold<double>(0.0, (s, r) => s + r.amount);

      // Rows total must equal net amount 850.0 exactly
      expect(rowsTotal, 850.0);
      // There must be 3 rows: X-Ray (200), Pharmacy (200), SS (450)
      expect(rows.length, 3);
      expect(rows.any((r) => r.treatment.contains('Dental Treatment')), false);
      expect(rows.firstWhere((r) => r.treatment.contains('X-Ray')).amount, 200.0);
      expect(rows.firstWhere((r) => r.treatment.contains('Pharmacy')).amount, 200.0);
      expect(rows.firstWhere((r) => r.treatment == 'SS').amount, 450.0);
    });

    test('Appointment model properties', () {
      final apt = Appointment(
        id: 'APT-TEST-01',
        patientName: 'John Doe',
        phone: '9988776655',
        doctor: 'Dr. Jeswin Jose BDS',
        date: '2026-10-25',
        timeSlot: '11:00 AM',
        reason: 'Tooth extraction review',
      );

      expect(apt.status, 'Upcoming');
      apt.status = 'Completed';
      expect(apt.status, 'Completed');
    });

    test('StorageService initializes clean and manages records', () async {
      final storage = StorageService();
      await storage.initialize();

      expect(storage.patients.isEmpty, true);
      expect(storage.appointments.isEmpty, true);
      expect(storage.invoices.isEmpty, true);
      expect(storage.inventory.isEmpty, true);
    });

    test('Revisit for registered patient preserves the single permanent OP number', () async {
      final storage = StorageService();
      await storage.initialize();

      // 1. Initial Registration
      final patient = Patient(
        id: 'PAT-OP-401',
        opNumber: 'OP-401',
        name: 'Vishnu',
        phone: '8921399906',
        gender: 'Male',
        doctor: 'Dr. Jeswin Jose BDS (Doctor)',
        registrationDate: '2026-11-17',
        medicalHistory: 'None',
        totalVisits: 1,
        totalBilled: 850.0,
      );
      await storage.savePatient(patient);

      expect(storage.patients.length, 1);
      expect(storage.patients.first.opNumber, 'OP-401');

      // 2. Adding another character to name ("Vishnu K" vs "Vishnu") with same phone is a NEW patient
      final distinctNamePatient = Patient(
        id: 'PAT-TEMP-999',
        opNumber: 'OP-DIFF-999',
        name: 'Vishnu K',
        phone: '8921399906',
        gender: 'Male',
        doctor: 'Dr. Jeswin Jose BDS (Doctor)',
        registrationDate: '2026-11-18',
        medicalHistory: 'None',
        totalVisits: 1,
        totalBilled: 500.0,
        visits: [
          VisitRecord(
            date: '2026-11-18',
            doctor: 'Dr. Jeswin Jose BDS (Doctor)',
            notes: 'Follow-up consultation',
            invoiceId: 'INV-2026-111801',
            amount: 500.0,
          ),
        ],
      );
      await storage.savePatient(distinctNamePatient);
      expect(storage.patients.length, 2);

      // 3. Revisit for exact same patient name & phone preserves the single permanent OP-401
      final revisitPatient = Patient(
        id: 'PAT-TEMP-998',
        opNumber: 'OP-OTHER-998',
        name: 'Vishnu',
        phone: '8921399906',
        gender: 'Male',
        doctor: 'Dr. Jeswin Jose BDS (Doctor)',
        registrationDate: '2026-11-19',
        medicalHistory: 'None',
        totalVisits: 1,
        totalBilled: 350.0,
        visits: [
          VisitRecord(
            date: '2026-11-19',
            doctor: 'Dr. Jeswin Jose BDS (Doctor)',
            notes: 'Exact revisit',
            invoiceId: 'INV-2026-111901',
            amount: 350.0,
          ),
        ],
      );
      await storage.savePatient(revisitPatient);

      final vishnu = storage.patients.firstWhere((p) => p.name == 'Vishnu');
      expect(storage.patients.length, 2);
      expect(vishnu.opNumber, 'OP-401');
      expect(vishnu.totalVisits, 2);
    });

    test('Search matching finds records by name, normalized phone, and OP number', () async {
      final storage = StorageService();
      await storage.initialize();

      // Add a test patient record to test search functionality
      final testPatient = Patient(
        id: 'PAT-TEST-001',
        opNumber: 'OP-102',
        name: 'Gokul Test',
        phone: '133564456156',
        gender: 'Male',
        doctor: 'Dr. Jeswin Jose BDS',
        registrationDate: '2026-10-24',
        medicalHistory: 'None',
        totalVisits: 1,
        totalBilled: 1000.0,
      );
      await storage.savePatient(testPatient);

      final testInvoice = Invoice(
        id: 'INV-20261014-9713',
        patientName: 'Gokul Test',
        phone: '133564456156',
        doctor: 'Dr. Jeswin Jose BDS',
        date: '2026-10-14',
        consultationCharge: 1000.0,
        totalAmount: 1000.0,
        paymentMode: 'Cash',
      );
      await storage.saveInvoice(testInvoice);

      final testApt = Appointment(
        id: 'APT-TEST-001',
        patientName: 'Gokul Test',
        phone: '133564456156',
        doctor: 'Dr. Jeswin Jose BDS',
        date: '2026-10-25',
        timeSlot: '10:00 AM',
        reason: 'General Consultation & Checkup',
      );
      await storage.saveAppointment(testApt);

      // Search by name
      final nameMatches = storage.patients.where(
        (p) => p.name.toLowerCase().contains('gokul'),
      ).toList();
      expect(nameMatches.isNotEmpty, true);
      expect(nameMatches.first.name, 'Gokul Test');

      // Search by normalized phone digits (e.g. searching '133564456156')
      const qDigits = '133564456156';
      final phoneMatches = storage.patients.where(
        (p) => p.phone.replaceAll(RegExp(r'\D'), '').contains(qDigits),
      ).toList();
      expect(phoneMatches.isNotEmpty, true);
      expect(phoneMatches.first.name, 'Gokul Test');

      // Search by OP number
      final opMatches = storage.patients.where(
        (p) => p.opNumber.toLowerCase().contains('op-102'),
      ).toList();
      expect(opMatches.isNotEmpty, true);
      expect(opMatches.first.name, 'Gokul Test');

      // Search invoice by ID
      final invMatches = storage.invoices.where(
        (i) => i.id.toLowerCase().contains('inv-20261014-9713'),
      ).toList();
      expect(invMatches.isNotEmpty, true);

      // Search appointment by procedure
      final aptMatches = storage.appointments.where(
        (a) => a.reason.toLowerCase().contains('consultation'),
      ).toList();
      expect(aptMatches.isNotEmpty, true);
    });

    test('All requested clinic dental treatments are registered', () {
      expect(kDentalTreatments.contains('POST & CORE'), true);
      expect(kDentalTreatments.contains('CROWN METAL'), true);
      expect(kDentalTreatments.contains('CROWN PFM'), true);
      expect(kDentalTreatments.contains('CROWN PFZ'), true);
      expect(kDentalTreatments.contains('EMAX CROWN, VENEER, INLAY'), true);
      expect(kDentalTreatments.contains('SCALING'), true);
      expect(kDentalTreatments.contains('RCT'), true);
      expect(kDentalTreatments.contains('CLEAR ALIGNERS'), true);
      expect(kDentalTreatments.contains('DENTAL IMPLANTS'), true);
      expect(kDentalTreatments.length, greaterThanOrEqualTo(50));
      expect(kTreatmentSuggestedCharges.containsKey('SCALING'), true);
      expect(kTreatmentSuggestedCharges['SCALING'], 1000.0);
      expect(kTreatmentSuggestedCharges.containsKey('RCT'), true);
      expect(kTreatmentSuggestedCharges['RCT'], 2500.0);
    });

    test('Invoice PDF generation produces valid non-empty PDF bytes', () async {
      final invoice = Invoice(
        id: 'INV-TEST-002',
        patientName: 'John Patient',
        phone: '9845012345',
        doctor: 'Dr. Jeswin Jose BDS',
        date: '2026-10-27',
        consultationCharge: 300.0,
        treatmentCharge: 2500.0,
        treatment: 'ROOT CANAL TREATMENT - RCT',
        xrayCharge: 200.0,
        pharmacyCharge: 150.0,
        customCharges: [
          CustomChargeItem(title: 'Crown Preparation', amount: 1500.0),
        ],
        totalAmount: 4650.0,
        paymentMode: 'UPI / Online',
      );

      final pdfBytes = await InvoiceReceiptDialog.generateInvoicePdfBytes(invoice);
      expect(pdfBytes.isNotEmpty, true);
      expect(pdfBytes.length, greaterThan(100));
      expect(String.fromCharCodes(pdfBytes.sublist(0, 4)), '%PDF');
    });

    test('StorageService userRole toggles between Admin and Staff', () async {
      final storage = StorageService();
      expect(storage.userRole, 'staff');
      expect(storage.isAdmin, false);

      await storage.setUserRole('admin');
      expect(storage.userRole, 'admin');
      expect(storage.isAdmin, true);

      await storage.setUserRole('staff');
      expect(storage.userRole, 'staff');
      expect(storage.isAdmin, false);
    });

    test('savePatient preserves explicit OP number without inventing OP-PAT- IDs', () async {
      final storage = StorageService();
      await storage.savePatient(Patient(
        id: 'PAT-OP-501',
        opNumber: '',
        name: 'Asha Nair',
        phone: '9876501234',
        gender: 'Female',
        doctor: 'Dr. Jeswin Jose BDS',
        registrationDate: '2026-11-20',
      ));

      final blankSaved = storage.patients.firstWhere((p) => p.name == 'Asha Nair');
      expect(blankSaved.opNumber, '');

      await storage.savePatient(Patient(
        id: 'PAT-OP-501',
        opNumber: 'OP-501',
        name: 'Asha Nair',
        phone: '9876501234',
        gender: 'Female',
        doctor: 'Dr. Jeswin Jose BDS',
        registrationDate: '2026-11-21',
      ));

      final saved = storage.patients.firstWhere((p) => p.name == 'Asha Nair');
      expect(saved.opNumber, 'OP-501');

      // Subsequent revisit with blank or changed OP keeps established permanent OP
      await storage.savePatient(Patient(
        id: 'PAT-OP-501',
        opNumber: '',
        name: 'Asha Nair',
        phone: '9876501234',
        gender: 'Female',
        doctor: 'Dr. Jeswin Jose BDS',
        registrationDate: '2026-11-22',
      ));
      final updated = storage.patients.firstWhere((p) => p.name == 'Asha Nair');
      expect(updated.opNumber, 'OP-501');
    });

    test('samePatientIdentity distinguishes different names sharing one phone number', () {
      final spouseA = Patient(
        id: 'PAT-OP-701',
        opNumber: 'OP-701',
        name: 'Rahul Menon',
        phone: '+91 9847001122',
        gender: 'Male',
        doctor: 'Dr. Jeswin Jose BDS',
        registrationDate: '2026-11-01',
      );
      expect(ApiService.samePatientIdentity(spouseA, name: 'Rahul Menon', phone: '9847001122'), true);
      expect(ApiService.samePatientIdentity(spouseA, name: 'Meera Menon', phone: '9847001122'), false);
      expect(ApiService.samePatientIdentity(spouseA, opNumber: 'op-701'), true);
    });

    test('InvoiceReceiptDialog adds discount adjustment when fixed charges exceed totalAmount', () {
      final invWithTreatment = Invoice(
        id: 'INV-DISC-1',
        patientName: 'Test Discount',
        phone: '9999900000',
        doctor: 'Dr. Jeswin Jose BDS',
        date: '2026-11-25',
        consultationCharge: 300.0,
        treatmentCharge: 1000.0,
        treatment: 'SCALING',
        xrayCharge: 200.0,
        pharmacyCharge: 0.0,
        totalAmount: 1300.0,
        paymentMode: 'Cash',
      );
      final adjRows = InvoiceReceiptDialog.getInvoiceItemRows(invWithTreatment);
      expect(adjRows.fold<double>(0.0, (s, r) => s + r.amount), 1300.0);

      final invFixedOnly = Invoice(
        id: 'INV-DISC-2',
        patientName: 'Test Discount Fixed',
        phone: '9999900001',
        doctor: 'Dr. Jeswin Jose BDS',
        date: '2026-11-25',
        consultationCharge: 300.0,
        treatmentCharge: 0.0,
        treatment: 'CONSULTATION',
        xrayCharge: 200.0,
        customCharges: [CustomChargeItem(title: 'CROWN', amount: 1000.0)],
        totalAmount: 1300.0,
        paymentMode: 'Cash',
      );
      final rows = InvoiceReceiptDialog.getInvoiceItemRows(invFixedOnly);
      final sum = rows.fold<double>(0.0, (s, r) => s + r.amount);
      expect(sum, 1300.0);
      expect(rows.any((r) => r.treatment == 'Discount / Adjustment' && r.amount == -200.0), true);
    });

    testWidgets('RegistrationScreen renders Check the Patient button and auto-fills OP/Age/Address on phone/name entry', (WidgetTester tester) async {
      final storage = StorageService();
      await tester.runAsync(() async {
        await storage.savePatient(Patient(
          id: 'PAT-OP-888',
          opNumber: 'OP-888',
          name: 'Sreelakshmi K',
          phone: '9447008899',
          age: 29,
          address: 'Kottayam, Kerala',
          gender: 'Female',
          doctor: 'Dr. Jeswin Jose BDS',
          registrationDate: '2026-11-10',
        ));
      });

      await tester.pumpWidget(MaterialApp(
        home: RegistrationScreen(storage: storage),
      ));
      await tester.pump();

      expect(find.text('Check the Patient'), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextFormField, 'Mobile Phone Number *'), '9447008899');
      await tester.enterText(find.widgetWithText(TextFormField, 'Patient Full Name *'), 'Sreelakshmi K');
      await tester.pump();

      expect(find.text('OP-888'), findsWidgets);

      // Tapping Check the Patient without a matching 10-digit phone or name shows validation prompt locally
      await tester.enterText(find.widgetWithText(TextFormField, 'Mobile Phone Number *'), '123');
      await tester.pump();
      final checkBtn = find.text('Check the Patient');
      await tester.ensureVisible(checkBtn);
      await tester.tap(checkBtn);
      await tester.pump();

      expect(find.textContaining('Please enter Full Name and a 10-digit Phone Number'), findsOneWidget);
    });

    test('matchesOpQuery supports exact, partial, and dash-insensitive OP searches', () {
      expect(ApiService.matchesOpQuery('OP-2612-401', 'OP-2612-401'), true);
      expect(ApiService.matchesOpQuery('OP-2612-401', 'op2612401'), true);
      expect(ApiService.matchesOpQuery('OP-2612-401', '401'), true);
      expect(ApiService.matchesOpQuery('OP-2612-401', '999'), false);
    });

    test('saveInvoice backfills blank patient OP number while keeping existing fixed OP', () async {
      final storage = StorageService();
      await storage.savePatient(Patient(
        id: 'PAT-NO-OP',
        opNumber: '',
        name: 'Kavya Menon',
        phone: '9895112233',
        gender: 'Female',
        doctor: 'Dr. Jeswin Jose BDS',
        registrationDate: '2026-12-01',
      ));

      await storage.saveInvoice(Invoice(
        id: 'INV-2026-9901',
        patientName: 'Kavya Menon',
        phone: '9895112233',
        doctor: 'Dr. Jeswin Jose BDS',
        date: '2026-12-01',
        opNumber: 'OP-2612-7777',
        totalAmount: 500.0,
        paymentMode: 'Cash',
      ));

      final kavya = storage.patients.firstWhere((p) => p.name == 'Kavya Menon');
      expect(kavya.opNumber, 'OP-2612-7777');
    });

    test('updatePatientAndInvoiceOp updates OP number and samePatientIdentity supports dash-insensitive OP', () async {
      final storage = StorageService();
      await storage.savePatient(Patient(
        id: 'PAT-SYNC-1',
        opNumber: 'OP-LOCAL-1',
        name: 'Deepak V',
        phone: '9847112233',
        gender: 'Male',
        doctor: 'Dr. Jeswin Jose BDS',
        registrationDate: '2026-12-02',
      ));
      await storage.saveInvoice(Invoice(
        id: 'INV-SYNC-1',
        patientName: 'Deepak V',
        phone: '9847112233',
        doctor: 'Dr. Jeswin Jose BDS',
        date: '2026-12-02',
        opNumber: 'OP-LOCAL-1',
        totalAmount: 400.0,
        paymentMode: 'Cash',
      ));

      await storage.updatePatientAndInvoiceOp('PAT-SYNC-1', 'INV-SYNC-1', 'OP-2612-9001');
      final pat = storage.patients.firstWhere((p) => p.id == 'PAT-SYNC-1');
      final inv = storage.invoices.firstWhere((i) => i.id == 'INV-SYNC-1');
      expect(pat.opNumber, 'OP-2612-9001');
      expect(inv.opNumber, 'OP-2612-9001');
      expect(ApiService.samePatientIdentity(pat, opNumber: 'op26129001'), true);
    });

    test('parsePatientsImportText parses CSV and JSON rows with manual or blank OP', () {
      const csvInput =
          'OP Number,Full Name,Phone,Address,Age,Gender,Doctor\n'
          'OP-M-101,Neha Raj,9847123456,"Thrissur, Kerala",28,Female,Dr. Jeswin Jose BDS\n'
          ',Arjun K,9847654321,Kochi,35,Male,Dr. Jeswin Jose BDS';
      final csvParsed = ApiService.parsePatientsImportText(csvInput);
      expect(csvParsed.length, 2);
      expect(csvParsed[0]['opNumber'], 'OP-M-101');
      expect(csvParsed[0]['fullName'], 'Neha Raj');
      expect(csvParsed[0]['age'], '28');
      expect(csvParsed[1]['opNumber'], '');
      expect(csvParsed[1]['fullName'], 'Arjun K');

      const jsonInput = '[{"op":"OP-J-5","name":"Meera","phone":"9995001122","age":31}]';
      final jsonParsed = ApiService.parsePatientsImportText(jsonInput);
      expect(jsonParsed.length, 1);
      expect(jsonParsed[0]['opNumber'], 'OP-J-5');
      expect(jsonParsed[0]['fullName'], 'Meera');
    });

    test('clearAllDataLocally removes all patients, invoices, and appointments', () async {
      final storage = StorageService();
      await storage.savePatient(Patient(
        id: 'PAT-DEL-1',
        opNumber: 'OP-DEL-1',
        name: 'Delete Test',
        phone: '9800000001',
        gender: 'Male',
        doctor: 'Dr. Jeswin Jose BDS',
        registrationDate: '2026-12-02',
      ));
      expect(storage.patients.isNotEmpty, true);

      await storage.clearAllDataLocally();
      expect(storage.patients.isEmpty, true);
      expect(storage.invoices.isEmpty, true);
      expect(storage.appointments.isEmpty, true);
    });

    testWidgets('RegistrationScreen shows Enter OP Number Manually switch for new patient', (WidgetTester tester) async {
      final storage = StorageService();
      await tester.pumpWidget(MaterialApp(
        home: RegistrationScreen(storage: storage),
      ));
      await tester.pump();

      expect(find.text('Enter OP Number Manually'), findsOneWidget);

      // Registration page: OP Number must NOT be locked (readOnly == false)
      final opFieldNew = tester.widget<TextField>(
        find.descendant(
          of: find.widgetWithText(TextFormField, 'OP / Record Number'),
          matching: find.byType(TextField),
        ),
      );
      expect(opFieldNew.readOnly, false);

      // Revisit page: OP Number MUST be locked (readOnly == true)
      await tester.tap(find.text('🔄 Revisit Consultation'));
      await tester.pump();

      final opFieldRevisit = tester.widget<TextField>(
        find.descendant(
          of: find.widgetWithText(TextFormField, 'Fixed OP Number (Locked)'),
          matching: find.byType(TextField),
        ),
      );
      expect(opFieldRevisit.readOnly, true);

      // Switching back to New Patient unlocks OP Number again
      await tester.tap(find.text('✨ New Patient'));
      await tester.pump();

      final opFieldUnlockedAgain = tester.widget<TextField>(
        find.descendant(
          of: find.widgetWithText(TextFormField, 'OP / Record Number'),
          matching: find.byType(TextField),
        ),
      );
      expect(opFieldUnlockedAgain.readOnly, false);
    });

    test('Invoice model serializes advancePayment and balanceRemaining and renders in HTML/PDF', () async {
      final inv = Invoice(
        id: 'INV-ADV-01',
        patientName: 'Ananya S',
        phone: '9847005566',
        doctor: 'Dr. Jeswin Jose BDS',
        date: '2026-12-04',
        treatment: 'RCT',
        treatmentCharge: 2500.0,
        consultationCharge: 500.0,
        totalAmount: 3000.0,
        advancePayment: 1200.0,
        balanceRemaining: 1800.0,
        paymentMode: 'UPI / Online',
      );
      final roundTrip = Invoice.fromJson(inv.toJson());
      expect(roundTrip.advancePayment, 1200.0);
      expect(roundTrip.balanceRemaining, 1800.0);

      final html = InvoiceReceiptDialog.generatePrintableHtml(roundTrip);
      expect(html.contains('Advance Paid Rs:'), true);
      expect(html.contains('1200.00'), true);
      expect(html.contains('Balance Remaining Rs:'), true);
      expect(html.contains('1800.00'), true);

      final pdfBytes = await InvoiceReceiptDialog.generateInvoicePdfBytes(roundTrip);
      expect(pdfBytes.isNotEmpty, true);
    });

    testWidgets('RegistrationScreen captures staff intake details only without billing fields', (WidgetTester tester) async {
      final storage = StorageService();
      await tester.runAsync(() async {
        await storage.setUserRole('staff');
      });
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: RegistrationScreen(storage: storage)),
      ));
      await tester.pump();

      expect(find.widgetWithText(TextFormField, 'Mobile Phone Number *'), findsOneWidget);
      expect(find.widgetWithText(TextFormField, 'Patient Full Name *'), findsOneWidget);
      expect(find.text('Save Patient Details'), findsOneWidget);
      expect(find.text('Balance Remaining'), findsNothing);

      // Switch to Revisit mode and confirm Save Revisit Details button is shown
      final revisitTab = find.text('🔄 Revisit Consultation');
      await tester.ensureVisible(revisitTab);
      await tester.tap(revisitTab);
      await tester.pump();
      expect(find.text('Save Revisit Details'), findsOneWidget);
      expect(find.text('Balance Remaining'), findsNothing);
    });

    testWidgets('DoctorScreen View flow calculates Balance Remaining, generates invoice, and marks visit Completed', (WidgetTester tester) async {
      final storage = StorageService();
      await tester.runAsync(() async {
        await storage.clearAllDataLocally();
        await storage.savePatient(Patient(
          id: 'PAT-DOC-1',
          opNumber: 'OP-801',
          name: 'Arun Mathew',
          phone: '9847001122',
          age: 34,
          gender: 'Male',
          doctor: 'Dr. Jeswin Jose BDS (Doctor)',
          registrationDate: '2026-12-08',
          totalVisits: 1,
          totalBilled: 0,
          visits: [
            VisitRecord(
              visitId: 'VIS-20261208-1001',
              date: '2026-12-08',
              doctor: 'Dr. Jeswin Jose BDS (Doctor)',
              notes: 'Staff Intake',
              chiefComplaint: 'Severe toothache in lower molar',
              invoiceId: '',
              status: 'Pending',
              amount: 0,
            ),
          ],
        ));
      });

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: DoctorScreen(storage: storage)),
      ));
      await tester.pump();

      expect(find.text('Arun Mathew'), findsOneWidget);
      expect(find.text('Pending: 1'), findsOneWidget);

      // Scroll down to View button and open modal
      await tester.drag(find.byType(ListView).first, const Offset(0, -320));
      await tester.pumpAndSettle();
      await tester.tap(find.text('View').first);
      await tester.pumpAndSettle();

      expect(find.text('Doctor Treatment & Invoice'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextFormField, '🩺 Consultation Charge (₹)'), '500');
      await tester.enterText(find.widgetWithText(TextFormField, '🦷 Treatment Rate (₹)'), '2000');
      await tester.enterText(find.widgetWithText(TextFormField, 'Advance Payment (₹)'), '1000');
      await tester.pump();

      expect(find.text('₹2500.00'), findsOneWidget);
      expect(find.text('₹1500.00'), findsOneWidget);

      // Generate invoice and verify Mark as Completed appears in InvoiceReceiptDialog
      final genBtn = find.text('Generate Invoice');
      await tester.ensureVisible(genBtn);
      await tester.runAsync(() async {
        await tester.tap(genBtn);
        await Future.delayed(const Duration(milliseconds: 250));
      });
      await tester.pumpAndSettle();

      final invoiceCompletedBtn = find.descendant(
        of: find.byType(InvoiceReceiptDialog),
        matching: find.text('Mark as Completed'),
      );
      expect(invoiceCompletedBtn, findsOneWidget);
      await tester.ensureVisible(invoiceCompletedBtn);
      await tester.runAsync(() async {
        await tester.tap(invoiceCompletedBtn);
        await Future.delayed(const Duration(milliseconds: 250));
      });
      await tester.pumpAndSettle();

      expect(storage.patients.first.visits.first.status, 'Completed');
      expect(storage.invoices.isNotEmpty, true);

      // Close InvoiceReceiptDialog and verify completed patient is removed from DoctorScreen queue only
      final closeBtn = find.descendant(
        of: find.byType(InvoiceReceiptDialog),
        matching: find.text('Close'),
      );
      await tester.ensureVisible(closeBtn);
      await tester.tap(closeBtn);
      await tester.pumpAndSettle();

      expect(find.text('Arun Mathew'), findsNothing);
      expect(find.text('Completed: 1'), findsOneWidget);
      expect(storage.patients.length, 1);

      // Tap Completed (1) tab -> patient moved here rather than being removed/deleted
      await tester.ensureVisible(find.text('Completed (1)'));
      await tester.tap(find.text('Completed (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Arun Mathew'), findsOneWidget);
    });

    test('StorageService supports Staff, All Doctors (without password), and Dr. Jeswin (Admin) roles', () async {
      final storage = StorageService();
      await storage.setUserRole('staff');
      expect(storage.userRole, 'staff');
      expect(storage.isDoctor, false);
      expect(storage.isAdmin, false);
      expect(storage.hasDoctorAccess, false);

      await storage.setUserRole('doctor');
      expect(storage.userRole, 'doctor');
      expect(storage.isDoctor, true);
      expect(storage.isAdmin, false);
      expect(storage.hasDoctorAccess, true);

      await storage.setUserRole('admin');
      expect(storage.userRole, 'admin');
      expect(storage.isAdmin, true);
      expect(storage.hasDoctorAccess, true);

      await storage.setUserRole('staff');
    });

    testWidgets('DoctorScreen supports datewise filtering and removes visit on Completed button tap', (WidgetTester tester) async {
      final storage = StorageService();
      final now = DateTime.now();
      final todayYmd = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
      final prev = now.subtract(const Duration(days: 2));
      final olderYmd = '${prev.year}-${prev.month.toString().padLeft(2, '0')}-${prev.day.toString().padLeft(2, '0')}';

      await tester.runAsync(() async {
        await storage.clearAllDataLocally();
        await storage.setUserRole('doctor');
        await storage.savePatient(Patient(
          id: 'PAT-TODAY',
          opNumber: 'OP-901',
          name: 'Divya Nair',
          phone: '9847111111',
          gender: 'Female',
          doctor: 'Dr. Jeswin Jose BDS (Doctor)',
          registrationDate: todayYmd,
          totalVisits: 1,
          visits: [
            VisitRecord(
              visitId: 'VIS-TODAY-1',
              date: todayYmd,
              doctor: 'Dr. Jeswin Jose BDS (Doctor)',
              notes: 'Intake',
              chiefComplaint: 'Sensitivity',
              invoiceId: '',
              status: 'Pending',
              amount: 0,
            ),
          ],
        ));
        await storage.savePatient(Patient(
          id: 'PAT-OLD',
          opNumber: 'OP-902',
          name: 'Ramesh Babu',
          phone: '9847222222',
          gender: 'Male',
          doctor: 'Dr. Antony Davis BDS (Doctor)',
          registrationDate: olderYmd,
          totalVisits: 1,
          visits: [
            VisitRecord(
              visitId: 'VIS-OLD-1',
              date: olderYmd,
              doctor: 'Dr. Antony Davis BDS (Doctor)',
              notes: 'Intake',
              chiefComplaint: 'Crown follow-up',
              invoiceId: '',
              status: 'Pending',
              amount: 0,
            ),
          ],
        ));
      });

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: DoctorScreen(storage: storage)),
      ));
      await tester.pump();

      // Scroll down to find Ramesh Babu (older date) and verify Today group header
      await tester.drag(find.byType(ListView).first, const Offset(0, -350));
      await tester.pumpAndSettle();
      expect(find.text('Ramesh Babu'), findsOneWidget);

      // Scroll back up to datewise controls
      await tester.drag(find.byType(ListView).first, const Offset(0, 350));
      await tester.pumpAndSettle();
      expect(find.textContaining('Today —'), findsOneWidget);

      // Filter datewise to Today only
      await tester.tap(find.text('Today'));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView).first, const Offset(0, -250));
      await tester.pumpAndSettle();
      expect(find.text('Divya Nair'), findsOneWidget);
      expect(find.text('Ramesh Babu'), findsNothing);

      // Tap Completed on Divya Nair -> removed from DoctorScreen queue only, kept in storage.patients
      await tester.drag(find.byType(ListView).first, const Offset(0, -120));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(find.text('Completed').first);
        await Future.delayed(const Duration(milliseconds: 250));
      });
      await tester.pumpAndSettle();

      expect(find.text('Divya Nair'), findsNothing);
      expect(storage.patients.length, 2);
      final divya = storage.patients.firstWhere((p) => p.id == 'PAT-TODAY');
      expect(divya.visits.first.status, 'Completed');
    });

    testWidgets('DoctorScreen removes only the clicked legacy/empty-visit patient on separate Completed tap', (WidgetTester tester) async {
      final storage = StorageService();
      await tester.runAsync(() async {
        await storage.clearAllDataLocally();
        await storage.savePatient(Patient(
          id: 'PAT-LEG-1',
          opNumber: 'OP-701',
          name: 'Lakshmi Menon',
          phone: '9847333333',
          gender: 'Female',
          doctor: 'Dr. Jeswin Jose BDS (Doctor)',
          registrationDate: '2026-12-08',
          totalVisits: 1,
          visits: [],
        ));
        await storage.savePatient(Patient(
          id: 'PAT-LEG-2',
          opNumber: 'OP-702',
          name: 'Suresh Kumar',
          phone: '9847444444',
          gender: 'Male',
          doctor: 'Dr. Jeswin Jose BDS (Doctor)',
          registrationDate: '2026-12-08',
          totalVisits: 1,
          visits: [],
        ));
      });

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: DoctorScreen(storage: storage)),
      ));
      await tester.pump();

      await tester.drag(find.byType(ListView).first, const Offset(0, -320));
      await tester.pumpAndSettle();

      // Each patient has a separate Completed button; tapping the first removes only that patient
      expect(find.text('Completed'), findsWidgets);
      await tester.runAsync(() async {
        await tester.tap(find.text('Completed').first);
        await Future.delayed(const Duration(milliseconds: 250));
      });
      await tester.pumpAndSettle();

      expect(find.text('Suresh Kumar'), findsNothing);
      expect(find.text('Lakshmi Menon'), findsOneWidget);
      expect(storage.patients.length, 2);
    });

    testWidgets('DoctorScreen supports manual treatment entry via Other (Enter Manually) in Primary Procedure dropdown', (WidgetTester tester) async {
      final storage = StorageService();
      await tester.runAsync(() async {
        await storage.clearAllDataLocally();
        await storage.savePatient(Patient(
          id: 'PAT-MAN-1',
          opNumber: 'OP-705',
          name: 'Anitha Paul',
          phone: '9847555555',
          gender: 'Female',
          doctor: 'Dr. Jeswin Jose BDS (Doctor)',
          registrationDate: '2026-12-08',
          totalVisits: 1,
          visits: [
            VisitRecord(
              visitId: 'VIS-MAN-1',
              date: '2026-12-08',
              doctor: 'Dr. Jeswin Jose BDS (Doctor)',
              notes: 'Intake',
              chiefComplaint: 'Custom crown adjustment',
              invoiceId: '',
              status: 'Pending',
              amount: 0,
            ),
          ],
        ));
      });

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: DoctorScreen(storage: storage)),
      ));
      await tester.pump();

      await tester.drag(find.byType(ListView).first, const Offset(0, -320));
      await tester.pumpAndSettle();
      await tester.tap(find.text('View').first);
      await tester.pumpAndSettle();

      // Select 'Other (Enter Manually)' in Primary Procedure dropdown
      final procDropdown = find.widgetWithText(DropdownButtonFormField<String>, 'Primary Procedure (for Rate & Quantity)');
      await tester.ensureVisible(procDropdown);
      await tester.tap(procDropdown);
      await tester.pumpAndSettle();
      final otherOpt = find.text('Other (Enter Manually)').last;
      await tester.ensureVisible(otherOpt);
      await tester.tap(otherOpt);
      await tester.pumpAndSettle();

      final manualField = find.widgetWithText(TextFormField, 'Enter Treatment / Procedure Manually');
      expect(manualField, findsOneWidget);
      await tester.enterText(manualField, 'CUSTOM ZIRCONIA BRIDGE');
      await tester.enterText(find.widgetWithText(TextFormField, '🦷 Treatment Rate (₹)'), '4500');
      await tester.pump();

      final genBtn = find.text('Generate Invoice');
      await tester.ensureVisible(genBtn);
      await tester.runAsync(() async {
        await tester.tap(genBtn);
        await Future.delayed(const Duration(milliseconds: 250));
      });
      await tester.pumpAndSettle();

      expect(storage.invoices.isNotEmpty, true);
      expect(storage.invoices.first.treatment, 'CUSTOM ZIRCONIA BRIDGE');
      // Still stays in DoctorScreen until Completed button is explicitly clicked
      final closeBtn = find.descendant(
        of: find.byType(InvoiceReceiptDialog),
        matching: find.text('Close'),
      );
      await tester.ensureVisible(closeBtn);
      await tester.tap(closeBtn);
      await tester.pumpAndSettle();
      expect(storage.patients.first.visits.first.status, 'Invoice Generated');
      expect(find.text('Anitha Paul'), findsOneWidget);
    });

    testWidgets('PatientsScreen hides billed amount on patient card and shows correct invoice per patient', (WidgetTester tester) async {
      final storage = StorageService();
      await tester.runAsync(() async {
        await storage.clearAllDataLocally();
        await storage.savePatient(Patient(
          id: 'PAT-OP-A',
          opNumber: 'OP-A',
          name: 'Kiran Raj',
          phone: '9847000011',
          gender: 'Male',
          doctor: 'Dr. Jeswin Jose BDS',
          registrationDate: '2026-12-03',
          totalVisits: 1,
          totalBilled: 1500.0,
          visits: [
            VisitRecord(
              date: '2026-12-03',
              doctor: 'Dr. Jeswin Jose BDS',
              notes: 'SCALING',
              invoiceId: 'INV-20261203-1111',
              amount: 1500.0,
            ),
          ],
        ));
        await storage.savePatient(Patient(
          id: 'PAT-OP-B',
          opNumber: 'OP-B',
          name: 'Meera Raj',
          phone: '9847000011',
          gender: 'Female',
          doctor: 'Dr. Jeswin Jose BDS',
          registrationDate: '2026-12-04',
          totalVisits: 1,
          totalBilled: 350.0,
          visits: [
            VisitRecord(
              date: '2026-12-04',
              doctor: 'Dr. Jeswin Jose BDS',
              notes: 'CONSULTATION',
              invoiceId: 'INV-20261204-2222',
              amount: 350.0,
            ),
          ],
        ));
        await storage.saveInvoice(Invoice(
          id: 'INV-20261203-1111',
          patientName: 'Kiran Raj',
          phone: '9847000011',
          opNumber: 'OP-A',
          doctor: 'Dr. Jeswin Jose BDS',
          date: '2026-12-03',
          treatment: 'SCALING',
          treatmentCharge: 1500.0,
          totalAmount: 1500.0,
          paymentMode: 'Cash',
        ));
        await storage.saveInvoice(Invoice(
          id: 'INV-20261204-2222',
          patientName: 'Meera Raj',
          phone: '9847000011',
          opNumber: 'OP-B',
          doctor: 'Dr. Jeswin Jose BDS',
          date: '2026-12-04',
          consultationCharge: 350.0,
          totalAmount: 350.0,
          paymentMode: 'Cash',
        ));
      });

      await tester.pumpWidget(MaterialApp(
        home: PatientsScreen(storage: storage),
      ));
      await tester.pump();

      // Patient card must NOT show "Billed:" amount
      expect(find.textContaining('Billed:'), findsNothing);
      // Both patients should show single "Show Invoice" button (not cross-linked)
      expect(find.text('Show Invoice'), findsNWidgets(2));

      // Tapping Show Invoice on Meera Raj (first in list) opens INV-20261204-2222 with 350.00
      await tester.tap(find.text('Show Invoice').first);
      await tester.pumpAndSettle();
      expect(find.text('20261204-2222'), findsOneWidget);
      expect(find.text('350.00'), findsWidgets);
    });

    test('ApiService.normalizeYmd and visitStatusPriority handle multiple formats and statuses', () {
      expect(ApiService.normalizeYmd('11/12/2026 10:30:00'), '2026-12-11');
      expect(ApiService.normalizeYmd('2026-12-11 09:00:00'), '2026-12-11');
      expect(ApiService.normalizeYmd('11-12-2026'), '2026-12-11');
      expect(ApiService.visitStatusPriority('Removed'), greaterThan(ApiService.visitStatusPriority('Completed')));
      expect(ApiService.visitStatusPriority('Completed'), greaterThan(ApiService.visitStatusPriority('Invoice Generated')));
      expect(ApiService.visitStatusPriority('Invoice Generated'), greaterThan(ApiService.visitStatusPriority('Pending')));
    });

    testWidgets('DoctorScreen Remove button removes patient from Doctor page only and preserves Patient Directory', (WidgetTester tester) async {
      final storage = StorageService();
      await tester.runAsync(() async {
        await storage.clearAllDataLocally();
        await storage.savePatient(Patient(
          id: 'PAT-REM-1',
          opNumber: 'OP-951',
          name: 'Neha Thomas',
          phone: '9847555555',
          gender: 'Female',
          doctor: 'Dr. Jeswin Jose BDS (Doctor)',
          registrationDate: '2026-12-11',
          totalVisits: 1,
          visits: [
            VisitRecord(
              visitId: 'VIS-REM-1',
              date: '2026-12-11',
              doctor: 'Dr. Jeswin Jose BDS (Doctor)',
              notes: 'Intake',
              chiefComplaint: 'Tooth pain',
              invoiceId: '',
              status: 'Pending',
              amount: 0,
            ),
          ],
        ));
      });

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: DoctorScreen(storage: storage)),
      ));
      await tester.pump();

      await tester.drag(find.byType(ListView).first, const Offset(0, -320));
      await tester.pumpAndSettle();
      expect(find.text('Neha Thomas'), findsOneWidget);

      await tester.tap(find.text('Remove').first);
      await tester.pumpAndSettle();
      expect(find.text('Remove from Doctor Page?'), findsOneWidget);

      await tester.runAsync(() async {
        await tester.tap(find.widgetWithText(ElevatedButton, 'Remove'));
        await Future.delayed(const Duration(milliseconds: 250));
      });
      await tester.pumpAndSettle();

      // Removed from Doctor page active queue & Completed tab, while preserved in storage.patients
      expect(find.text('Neha Thomas'), findsNothing);
      expect(find.text('Completed: 0'), findsOneWidget);
      expect(storage.patients.length, 1);
      expect(storage.patients.first.visits.first.status, 'Removed');

      await tester.ensureVisible(find.text('Completed (0)'));
      await tester.tap(find.text('Completed (0)'));
      await tester.pumpAndSettle();
      expect(find.text('Neha Thomas'), findsNothing);
    });

    testWidgets('DoctorScreen keeps same-day revisit card Pending after earlier visit was Completed or Removed', (WidgetTester tester) async {
      final storage = StorageService();
      const today = '2026-12-11';
      await tester.runAsync(() async {
        await storage.clearAllDataLocally();
        final pat = Patient(
          id: 'PAT-REV-1',
          opNumber: 'OP-960',
          name: 'Sanju Test',
          phone: '8921399907',
          gender: 'Male',
          doctor: 'Dr. Jeswin Jose BDS (Doctor)',
          registrationDate: today,
          totalVisits: 1,
          visits: [
            VisitRecord(
              visitId: 'VIS-REV-1',
              date: today,
              doctor: 'Dr. Jeswin Jose BDS (Doctor)',
              notes: 'First visit',
              chiefComplaint: 'Checkup',
              invoiceId: '',
              status: 'Pending',
              amount: 0,
            ),
          ],
        );
        await storage.savePatient(pat);
        await storage.updatePatientVisitStatus(
          patient: pat,
          visitId: 'VIS-REV-1',
          visitDate: today,
          status: 'Removed',
        );

        // Now register a same-day revisit for the same patient
        await storage.savePatient(Patient(
          id: 'PAT-REV-1',
          opNumber: 'OP-960',
          name: 'Sanju Test',
          phone: '8921399907',
          gender: 'Male',
          doctor: 'Dr. Jeswin Jose BDS (Doctor)',
          registrationDate: today,
          totalVisits: 1,
          visits: [
            VisitRecord(
              visitId: 'VIS-REV-2',
              date: today,
              doctor: 'Dr. Jeswin Jose BDS (Doctor)',
              notes: 'Same-day revisit',
              chiefComplaint: 'Follow up pain',
              invoiceId: '',
              status: 'Pending',
              amount: 0,
            ),
          ],
        ));
      });

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: DoctorScreen(storage: storage)),
      ));
      await tester.pump();

      await tester.drag(find.byType(ListView).first, const Offset(0, -320));
      await tester.pumpAndSettle();

      // Revisit VIS-REV-2 must remain Pending and visible on DoctorScreen, while VIS-REV-1 stays Removed
      expect(find.text('Sanju Test'), findsOneWidget);
      expect(find.text('Pending: 1'), findsOneWidget);
      final savedPat = storage.patients.firstWhere((p) => p.opNumber == 'OP-960');
      expect(savedPat.visits.firstWhere((v) => v.visitId == 'VIS-REV-2').status, 'Pending');
      expect(savedPat.visits.firstWhere((v) => v.visitId == 'VIS-REV-1').status, 'Removed');
    });

    testWidgets('DoctorScreen filters and groups patient cards by Appointment Date (Today vs Tomorrow)', (WidgetTester tester) async {
      String ymd(DateTime d) =>
          '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
      final now = DateTime.now();
      final todayStr = ymd(now);
      final tomorrowStr = ymd(now.add(const Duration(days: 1)));

      final storage = StorageService();
      await tester.runAsync(() async {
        await storage.clearAllDataLocally();
        await storage.savePatient(Patient(
          id: 'PAT-APPT-TMW',
          opNumber: 'OP-971',
          name: 'Meera Tomorrow',
          phone: '9845001122',
          gender: 'Female',
          doctor: 'Dr. Jeswin Jose BDS (Doctor)',
          registrationDate: todayStr,
          totalVisits: 1,
          visits: [
            VisitRecord(
              visitId: 'VIS-TMW-1',
              date: todayStr,
              appointmentDate: tomorrowStr,
              doctor: 'Dr. Jeswin Jose BDS (Doctor)',
              notes: '',
              chiefComplaint: 'Crown fitting',
              invoiceId: '',
              status: 'Pending',
              amount: 0,
            ),
          ],
        ));
        await storage.savePatient(Patient(
          id: 'PAT-APPT-TDY',
          opNumber: 'OP-972',
          name: 'Arun Today',
          phone: '9845003344',
          gender: 'Male',
          doctor: 'Dr. Jeswin Jose BDS (Doctor)',
          registrationDate: todayStr,
          totalVisits: 1,
          visits: [
            VisitRecord(
              visitId: 'VIS-TDY-1',
              date: todayStr,
              appointmentDate: todayStr,
              doctor: 'Dr. Jeswin Jose BDS (Doctor)',
              notes: '',
              chiefComplaint: 'Toothache',
              invoiceId: '',
              status: 'Pending',
              amount: 0,
            ),
          ],
        ));
      });

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: DoctorScreen(storage: storage)),
      ));
      await tester.pump();
      await tester.drag(find.byType(ListView).first, const Offset(0, -320));
      await tester.pumpAndSettle();

      expect(find.text('Meera Tomorrow'), findsOneWidget);
      expect(find.text('Arun Today'), findsOneWidget);

      await tester.drag(find.byType(ListView).first, const Offset(0, 320));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Tomorrow'));
      await tester.tap(find.text('Tomorrow'));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView).first, const Offset(0, -300));
      await tester.pumpAndSettle();

      expect(find.text('Meera Tomorrow'), findsOneWidget);
      expect(find.text('Arun Today'), findsNothing);

      await tester.drag(find.byType(ListView).first, const Offset(0, 300));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Today'));
      await tester.tap(find.text('Today'));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView).first, const Offset(0, -300));
      await tester.pumpAndSettle();

      expect(find.text('Arun Today'), findsOneWidget);
      expect(find.text('Meera Tomorrow'), findsNothing);
    });

    testWidgets('StorageService updatePatientAppointmentDate updates DoctorScreen grouping immediately', (WidgetTester tester) async {
      String ymd(DateTime d) =>
          '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
      final now = DateTime.now();
      final todayStr = ymd(now);
      final tomorrowStr = ymd(now.add(const Duration(days: 1)));

      final storage = StorageService();
      await tester.runAsync(() async {
        await storage.clearAllDataLocally();
        final p = Patient(
          id: 'PAT-UPD-APPT',
          opNumber: 'OP-973',
          name: 'Divya PostDate',
          phone: '9845005566',
          gender: 'Female',
          doctor: 'Dr. Jeswin Jose BDS (Doctor)',
          registrationDate: todayStr,
          totalVisits: 1,
          visits: [
            VisitRecord(
              visitId: 'VIS-UPD-1',
              date: todayStr,
              appointmentDate: todayStr,
              doctor: 'Dr. Jeswin Jose BDS (Doctor)',
              notes: '',
              chiefComplaint: 'Follow up',
              invoiceId: '',
              status: 'Pending',
              amount: 0,
            ),
          ],
        );
        await storage.savePatient(p);
        await storage.updatePatientAppointmentDate(
          patient: p,
          visitId: 'VIS-UPD-1',
          previousDate: todayStr,
          appointmentDate: tomorrowStr,
        );
      });

      expect(storage.patients.first.visits.first.appointmentDate, tomorrowStr);

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: DoctorScreen(storage: storage)),
      ));
      await tester.pump();

      await tester.ensureVisible(find.text('Tomorrow'));
      await tester.tap(find.text('Tomorrow'));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView).first, const Offset(0, -300));
      await tester.pumpAndSettle();

      expect(find.text('Divya PostDate'), findsOneWidget);
    });

    testWidgets('RegistrationScreen shows important Appointment Date picker, post-save update dialog, and fits 360px mobile width', (WidgetTester tester) async {
      String ymd(DateTime d) =>
          '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
      final now = DateTime.now();
      final todayStr = ymd(now);
      final tomorrowStr = ymd(now.add(const Duration(days: 1)));

      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final storage = StorageService();
      await tester.runAsync(() async {
        await storage.clearAllDataLocally();
        await storage.setUserRole('staff');
      });

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: RegistrationScreen(storage: storage)),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Appointment Date *'), findsWidgets);
      expect(find.text('IMPORTANT'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Select Tomorrow appointment date before saving
      await tester.ensureVisible(find.text('Tomorrow'));
      await tester.tap(find.text('Tomorrow'));
      await tester.pumpAndSettle();

      await tester.enterText(find.widgetWithText(TextFormField, 'Mobile Phone Number *'), '9876501234');
      await tester.enterText(find.widgetWithText(TextFormField, 'Patient Full Name *'), 'Rohan MobileTest');

      final saveBtn = find.text('Save Patient Details');
      await tester.scrollUntilVisible(saveBtn, 250, scrollable: find.byType(Scrollable).first);
      await tester.tap(saveBtn);
      await tester.runAsync(() async {
        await Future.delayed(const Duration(milliseconds: 250));
      });
      await tester.pumpAndSettle();

      // Saved with tomorrow appointment date & confirmation dialog opens with post-save Appointment Date controls
      expect(storage.patients.length, 1);
      expect(storage.patients.first.visits.first.appointmentDate, tomorrowStr);
      expect(find.text('Appointment Date (Important)'), findsOneWidget);

      // Update appointment date directly from the post-save confirmation dialog to Today
      final dialogTodayChip = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Today'),
      );
      await tester.ensureVisible(dialogTodayChip);
      await tester.runAsync(() async {
        await tester.tap(dialogTodayChip);
        await Future.delayed(const Duration(milliseconds: 250));
      });
      await tester.pumpAndSettle();

      expect(storage.patients.first.visits.first.appointmentDate, todayStr);
      expect(find.text('Appointment date updated to $todayStr for Doctor page.'), findsOneWidget);
    });

    testWidgets('DoctorScreen renders cleanly on 360px mobile width without layout overflow', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final storage = StorageService();
      await tester.runAsync(() async {
        await storage.clearAllDataLocally();
        await storage.savePatient(Patient(
          id: 'PAT-MOB-1',
          opNumber: 'OP-990',
          name: 'Alexandar Subramanian Mobile',
          phone: '9845009988',
          age: 42,
          gender: 'Male',
          doctor: 'Dr. Jeswin Jose BDS (Doctor)',
          drugAllergies: 'Amoxicillin',
          registrationDate: '2026-12-11',
          totalVisits: 1,
          visits: [
            VisitRecord(
              visitId: 'VIS-MOB-1',
              date: '2026-12-11',
              appointmentDate: '2026-12-12',
              doctor: 'Dr. Jeswin Jose BDS (Doctor)',
              notes: '',
              chiefComplaint: 'Severe molar pain and sensitivity',
              invoiceId: 'INV-990',
              status: 'Invoice Generated',
              amount: 1500,
              balanceRemaining: 500,
            ),
          ],
        ));
      });

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: DoctorScreen(storage: storage)),
      ));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView).first, const Offset(0, -320));
      await tester.pumpAndSettle();

      expect(find.text('Alexandar Subramanian Mobile'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('DoctorScreen Generate Invoice updates existing Pending card in-place (even with empty visitId) without creating duplicate', (WidgetTester tester) async {
      final storage = StorageService();
      const apptDate = '2026-12-15';
      await tester.runAsync(() async {
        await storage.clearAllDataLocally();
        await storage.savePatient(Patient(
          id: 'PAT-MILAN',
          opNumber: 'OP-2525',
          name: 'Milan',
          phone: '8921399905',
          age: 22,
          gender: 'Male',
          doctor: 'Dr. Olevia Emmatty Joseph BDS (Doctor)',
          registrationDate: apptDate,
          totalVisits: 1,
          visits: [
            VisitRecord(
              visitId: '', // simulates cloud-loaded intake visit without Visit ID column
              date: apptDate,
              appointmentDate: apptDate,
              doctor: 'Dr. Olevia Emmatty Joseph BDS (Doctor)',
              notes: '',
              chiefComplaint: 'Checkup',
              invoiceId: '',
              status: 'Pending',
              amount: 0,
            ),
          ],
        ));
      });

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: DoctorScreen(storage: storage)),
      ));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView).first, const Offset(0, -320));
      await tester.pumpAndSettle();

      expect(find.text('Milan'), findsOneWidget);
      expect(find.text('Pending: 1'), findsOneWidget);

      await tester.ensureVisible(find.text('View'));
      await tester.tap(find.text('View'));
      await tester.pumpAndSettle();

      // Select CONSULTATION chip and verify the selected Chip below has dark teal readable text (NOT white)
      await tester.tap(find.text('CONSULTATION').first);
      await tester.pumpAndSettle();
      final selectedChipFinder = find.byType(Chip);
      expect(selectedChipFinder, findsOneWidget);
      final Chip chipWidget = tester.widget(selectedChipFinder);
      final Text chipLabel = chipWidget.label as Text;
      expect(chipLabel.style?.color, isNot(Colors.white));

      // Enter consultation charge 300 and tap Generate Invoice
      await tester.enterText(
        find.widgetWithText(TextFormField, '🩺 Consultation Charge (₹)'),
        '300',
      );
      await tester.pumpAndSettle();

      final genBtn = find.text('Generate Invoice');
      await tester.ensureVisible(genBtn);
      await tester.runAsync(() async {
        await tester.tap(genBtn);
        await Future.delayed(const Duration(milliseconds: 300));
      });
      await tester.pumpAndSettle();

      // Dismiss invoice receipt preview dialog if opened
      if (find.byIcon(Icons.close).evaluate().isNotEmpty) {
        await tester.ensureVisible(find.byIcon(Icons.close).first);
        await tester.tap(find.byIcon(Icons.close).first);
        await tester.pumpAndSettle();
      } else if (find.text('Close').evaluate().isNotEmpty) {
        await tester.ensureVisible(find.text('Close').first);
        await tester.tap(find.text('Close').first);
        await tester.pumpAndSettle();
      }

      // Must still be ONLY ONE visit & ONLY ONE card on DoctorScreen (updated to Invoice Generated)
      expect(storage.patients.length, 1);
      expect(storage.patients.first.visits.length, 1);
      expect(storage.patients.first.visits.first.status, 'Invoice Generated');
      // CONSULTATION quick chip auto-populates ₹300 treatment rate + ₹300 consultation charge = ₹600
      expect(storage.patients.first.visits.first.amount, 600.0);
      expect(find.text('Milan'), findsOneWidget);
      expect(find.text('Pending: 0'), findsOneWidget);
      expect(find.text('Invoiced: 1'), findsOneWidget);
    });

    testWidgets('PatientsScreen filters out ₹0.00 intake placeholders and preserves custom-charge totals without duplicates', (WidgetTester tester) async {
      final storage = StorageService();
      await tester.runAsync(() async {
        await storage.clearAllDataLocally();
        final pat = Patient(
          id: 'PAT-SANJU-DIR',
          opNumber: 'OP-2255',
          name: 'Sanju Test',
          phone: '8921399907',
          gender: 'Male',
          doctor: 'Dr. Jeswin Jose BDS (Doctor)',
          registrationDate: '2026-12-11',
          totalVisits: 2,
          totalBilled: 1550,
          visits: [
            VisitRecord(
              visitId: 'VIS-1',
              date: '2026-12-08',
              appointmentDate: '2026-12-08',
              doctor: 'Dr. Jeswin Jose BDS (Doctor)',
              notes: 'Dental Consultation & Treatment',
              treatment: 'Dental Consultation & Treatment',
              invoiceId: 'INV-20261208-9361',
              status: 'Completed',
              amount: 1300,
            ),
            VisitRecord(
              visitId: 'VIS-2',
              date: '2026-12-08',
              appointmentDate: '2026-12-08',
              doctor: 'Dr. Jeswin Jose BDS (Doctor)',
              notes: 'CROWN PFM',
              treatment: 'CROWN PFM',
              invoiceId: 'INV-20261208-6455',
              status: 'Completed',
              amount: 0, // Zero-rupee phantom intake row
            ),
          ],
        );
        await storage.savePatient(pat);
        // Zero-rupee phantom invoice in invoices list (must be skipped)
        await storage.saveInvoice(Invoice(
          id: 'INV-20261208-6455',
          patientName: 'Sanju Test',
          phone: '8921399907',
          opNumber: 'OP-2255',
          doctor: 'Dr. Jeswin Jose BDS (Doctor)',
          date: '2026-12-08',
          totalAmount: 0,
          paymentMode: 'Cash',
        ));
        // Real invoice
        await storage.saveInvoice(Invoice(
          id: 'INV-20261208-9361',
          patientName: 'Sanju Test',
          phone: '8921399907',
          opNumber: 'OP-2255',
          doctor: 'Dr. Jeswin Jose BDS (Doctor)',
          date: '2026-12-08',
          treatment: 'Dental Consultation & Treatment',
          totalAmount: 1300,
          paymentMode: 'Cash',
        ));
        // Custom-charge invoice whose totalAmount is 0 but customCharges has 250 (must resolve to ₹250.00, not ₹0.00)
        await storage.saveInvoice(Invoice(
          id: 'INV-20261211-8169',
          patientName: 'Sanju Test',
          phone: '8921399907',
          opNumber: 'OP-2255',
          doctor: 'Dr. Jeswin Jose BDS (Doctor)',
          date: '2026-12-11',
          treatment: 'CROWN PFM',
          totalAmount: 0,
          customCharges: [CustomChargeItem(title: 'New', amount: 250)],
          paymentMode: 'Cash',
        ));
      });

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: PatientsScreen(storage: storage)),
      ));
      await tester.pumpAndSettle();

      // Should count ONLY 2 valid billed invoices (not 3)
      expect(find.text('Show Invoices (2)'), findsOneWidget);
      await tester.tap(find.text('Show Invoices (2)'));
      await tester.pumpAndSettle();

      expect(find.textContaining('20261208-6455'), findsNothing);
      expect(find.textContaining('₹0.00'), findsNothing);
      expect(find.textContaining('20261208-9361'), findsOneWidget);
      expect(find.textContaining('20261211-8169'), findsOneWidget);
    });

    testWidgets('StorageService connects future Appointment Dates (> today) to Schedule page and keeps Today off Schedule', (WidgetTester tester) async {
      String ymd(DateTime d) =>
          '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
      final now = DateTime.now();
      final todayStr = ymd(now);
      final tomorrowStr = ymd(now.add(const Duration(days: 1)));
      final nextWeekStr = ymd(now.add(const Duration(days: 5)));

      final storage = StorageService();
      await tester.runAsync(() async {
        await storage.clearAllDataLocally();

        // 1. Today's Appointment Date must NOT connect to Schedule
        final todayPatient = Patient(
          id: 'PAT-SCH-TODAY',
          opNumber: 'OP-981',
          name: 'Walkin Today',
          phone: '9845001010',
          gender: 'Male',
          doctor: 'Dr. Jeswin Jose BDS (Doctor)',
          registrationDate: todayStr,
          totalVisits: 1,
          visits: [
            VisitRecord(
              visitId: 'VIS-SCH-TODAY',
              date: todayStr,
              appointmentDate: todayStr,
              doctor: 'Dr. Jeswin Jose BDS (Doctor)',
              notes: '',
              chiefComplaint: 'Toothache',
              invoiceId: '',
              status: 'Pending',
              amount: 0,
            ),
          ],
        );
        await storage.savePatient(todayPatient);
        expect(storage.appointments.isEmpty, isTrue);

        // 2. Updating post-save Appointment Date to Tomorrow (> today) MUST connect to Schedule
        await storage.updatePatientAppointmentDate(
          patient: todayPatient,
          visitId: 'VIS-SCH-TODAY',
          previousDate: todayStr,
          appointmentDate: tomorrowStr,
        );
        expect(storage.appointments.length, 1);
        expect(storage.appointments.first.patientName, 'Walkin Today');
        expect(storage.appointments.first.date, tomorrowStr);
        expect(storage.appointments.first.status, 'Upcoming');

        // 3. Switching back to Today removes the auto-linked Schedule appointment
        await storage.updatePatientAppointmentDate(
          patient: todayPatient,
          visitId: 'VIS-SCH-TODAY',
          previousDate: tomorrowStr,
          appointmentDate: todayStr,
        );
        expect(storage.appointments.isEmpty, isTrue);

        // 4. Registering/revisiting directly with future Appointment Date (> today) connects automatically
        await storage.savePatient(Patient(
          id: 'PAT-SCH-NEXT',
          opNumber: 'OP-982',
          name: 'Future Revisit',
          phone: '9845002020',
          gender: 'Female',
          doctor: 'Dr. Antony Davis BDS (Doctor)',
          registrationDate: todayStr,
          totalVisits: 1,
          visits: [
            VisitRecord(
              visitId: 'VIS-SCH-NEXT',
              date: nextWeekStr,
              appointmentDate: nextWeekStr,
              doctor: 'Dr. Antony Davis BDS (Doctor)',
              notes: '',
              chiefComplaint: 'Crown Placement',
              invoiceId: '',
              status: 'Pending',
              amount: 0,
            ),
          ],
        ));
        expect(storage.appointments.length, 1);
        expect(storage.appointments.first.patientName, 'Future Revisit');
        expect(storage.appointments.first.date, nextWeekStr);
      });
    });

    testWidgets('DoctorScreen generates invoice with advance amount and PatientsScreen/SearchRecordsScreen/AccountsScreen show Advance & Balance Details section', (WidgetTester tester) async {
      final storage = StorageService();
      await tester.runAsync(() async {
        await storage.clearAllDataLocally();
        await storage.setUserRole('admin');
        await storage.savePatient(Patient(
          id: 'PAT-ADV-TEST',
          opNumber: 'OP-777',
          name: 'Priya Nair',
          phone: '9847112233',
          age: 29,
          gender: 'Female',
          doctor: 'Dr. Jeswin Jose BDS (Doctor)',
          registrationDate: '2026-12-15',
          totalVisits: 1,
          visits: [
            VisitRecord(
              visitId: 'VIS-ADV-1',
              date: '2026-12-15',
              appointmentDate: '2026-12-15',
              doctor: 'Dr. Jeswin Jose BDS (Doctor)',
              notes: 'RCT',
              chiefComplaint: 'Molar pain',
              invoiceId: '',
              status: 'Pending',
              amount: 0,
            ),
          ],
        ));
      });

      // 1. Generate invoice with Advance Payment in DoctorScreen
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: DoctorScreen(storage: storage)),
      ));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView).first, const Offset(0, -320));
      await tester.pumpAndSettle();

      await tester.tap(find.text('View').first);
      await tester.pumpAndSettle();

      await tester.enterText(find.widgetWithText(TextFormField, '🩺 Consultation Charge (₹)'), '300');
      await tester.enterText(find.widgetWithText(TextFormField, '🦷 Treatment Rate (₹)'), '1700');
      await tester.enterText(find.widgetWithText(TextFormField, 'Advance Payment (₹)'), '800');
      await tester.pump();

      expect(find.text('₹2000.00'), findsOneWidget);
      expect(find.text('₹1200.00'), findsOneWidget);

      final genBtn = find.text('Generate Invoice');
      await tester.ensureVisible(genBtn);
      await tester.runAsync(() async {
        await tester.tap(genBtn);
        await Future.delayed(const Duration(milliseconds: 250));
      });
      await tester.pumpAndSettle();

      Future<void> closeInvoiceDialog() async {
        final closeBtn = find.descendant(
          of: find.byType(InvoiceReceiptDialog),
          matching: find.text('Close'),
        );
        await tester.ensureVisible(closeBtn);
        await tester.tap(closeBtn);
        await tester.pumpAndSettle();
      }

      // Verify InvoiceReceiptDialog immediately shows Advance & Balance Details section
      expect(find.text('ADVANCE & BALANCE DETAILS'), findsOneWidget);
      expect(find.text('Advance Paid Rs:'), findsOneWidget);
      expect(find.text('800.00'), findsOneWidget);
      expect(find.text('Balance Remaining Rs:'), findsOneWidget);
      expect(find.text('1200.00'), findsOneWidget);

      await closeInvoiceDialog();

      // Simulate stale cloud invoice missing advance/balance while visit & override have it
      final generatedInv = storage.invoices.first;
      expect(generatedInv.advancePayment, 800.0);
      expect(generatedInv.balanceRemaining, 1200.0);

      // 2. View in PatientsScreen -> tap Show Invoice -> Advance & Balance Details must appear
      await tester.pumpWidget(MaterialApp(
        home: PatientsScreen(storage: storage),
      ));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Show Invoice').first);
      await tester.tap(find.text('Show Invoice').first);
      await tester.pumpAndSettle();
      expect(find.text('ADVANCE & BALANCE DETAILS'), findsOneWidget);
      expect(find.text('800.00'), findsOneWidget);
      expect(find.text('1200.00'), findsOneWidget);

      await closeInvoiceDialog();

      // Also test multi-invoice selector + View Record modal in PatientsScreen
      await tester.runAsync(() async {
        await storage.saveInvoice(Invoice(
          id: 'INV-20261214-9001',
          patientName: 'Priya Nair',
          phone: '9847112233',
          opNumber: 'OP-777',
          doctor: 'Dr. Jeswin Jose BDS',
          date: '2026-12-14',
          treatment: 'SCALING',
          treatmentCharge: 1000.0,
          totalAmount: 1000.0,
          advancePayment: 400.0,
          balanceRemaining: 600.0,
          paymentMode: 'Cash',
        ));
      });
      await tester.pumpWidget(MaterialApp(
        home: PatientsScreen(storage: storage),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Show Invoices (2)'), findsOneWidget);
      await tester.ensureVisible(find.text('Show Invoices (2)'));
      await tester.tap(find.text('Show Invoices (2)'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Advance:'), findsWidgets);
      final patSheetShowInv = find.descendant(
        of: find.byType(DraggableScrollableSheet),
        matching: find.text('Show Invoice'),
      ).first;
      await tester.ensureVisible(patSheetShowInv);
      await tester.tap(patSheetShowInv);
      await tester.pumpAndSettle();
      expect(find.text('ADVANCE & BALANCE DETAILS'), findsOneWidget);
      expect(find.text('800.00'), findsOneWidget);
      expect(find.text('1200.00'), findsOneWidget);
      await closeInvoiceDialog();

      // 3. View in SearchRecordsScreen -> Search by OP -> Show Invoices & Official Invoices -> Advance & Balance Details appears
      await tester.pumpWidget(MaterialApp(
        home: SearchRecordsScreen(storage: storage),
      ));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, 'OP-777');
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Show Invoices (2)'));
      await tester.tap(find.text('Show Invoices (2)'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Advance:'), findsWidgets);
      final searchSheetShowInv = find.descendant(
        of: find.byType(DraggableScrollableSheet),
        matching: find.text('Show Invoice'),
      ).first;
      await tester.ensureVisible(searchSheetShowInv);
      await tester.tap(searchSheetShowInv);
      await tester.pumpAndSettle();
      expect(find.text('ADVANCE & BALANCE DETAILS'), findsOneWidget);
      expect(find.text('800.00'), findsOneWidget);
      expect(find.text('1200.00'), findsOneWidget);
      await closeInvoiceDialog();

      // 4. View in AccountsScreen -> Ledger shows Advance & Balance -> Show Invoice shows Advance & Balance Details
      await tester.pumpWidget(MaterialApp(
        home: AccountsScreen(storage: storage),
      ));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Show Invoice').first);
      expect(find.textContaining('Advance:'), findsWidgets);
      await tester.tap(find.text('Show Invoice').first);
      await tester.pumpAndSettle();
      expect(find.text('ADVANCE & BALANCE DETAILS'), findsOneWidget);
      await closeInvoiceDialog();
    });

    test('InvoiceReceiptDialog renders Advance & Balance Details section for zero and non-zero advance in HTML & PDF', () async {
      final zeroAdv = Invoice(
        id: 'INV-ZERO-1',
        patientName: 'Test Zero',
        phone: '9847000001',
        doctor: 'Dr. Jeswin Jose BDS',
        date: '2026-12-15',
        consultationCharge: 300.0,
        totalAmount: 300.0,
        advancePayment: 0.0,
        balanceRemaining: 0.0,
        paymentMode: 'Cash',
      );
      final htmlZero = InvoiceReceiptDialog.generatePrintableHtml(zeroAdv);
      expect(htmlZero.contains('Advance &amp; Balance Details'), true);
      expect(htmlZero.contains('Advance Paid Rs:'), true);
      expect(htmlZero.contains('Balance Remaining Rs:'), true);
      expect(htmlZero.contains('0.00'), true);
      final pdfZero = await InvoiceReceiptDialog.generateInvoicePdfBytes(zeroAdv);
      expect(pdfZero.isNotEmpty, true);
    });

    testWidgets('HomeScreen and InvoiceReceiptDialog show hospital name and developer name', (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final storage = StorageService();
      await storage.initialize();

      await tester.pumpWidget(MaterialApp(home: HomeScreen(storage: storage)));
      await tester.pumpAndSettle();

      expect(find.text('Manjaly Dental'), findsOneWidget);
      expect(find.text('Multi Speciality Dental Clinic'), findsOneWidget);

      final scaffoldState = tester.firstState<ScaffoldState>(find.byType(Scaffold));
      scaffoldState.openDrawer();
      await tester.pumpAndSettle();

      expect(find.text('Manjaly Dental'), findsNWidgets(2));
      expect(find.text('Multi Speciality Dental Care & Surgery'), findsOneWidget);
      expect(find.text('Developed by Sanju Antony'), findsOneWidget);

      final sampleInv = Invoice(
        id: 'INV-SHOW-1',
        patientName: 'Test Patient',
        phone: '9847000001',
        doctor: 'Dr. Jeswin Jose BDS',
        date: '2026-12-15',
        consultationCharge: 300.0,
        totalAmount: 300.0,
        advancePayment: 100.0,
        balanceRemaining: 200.0,
        paymentMode: 'Cash',
      );
      await tester.pumpWidget(MaterialApp(home: InvoiceReceiptDialog(invoice: sampleInv)));
      await tester.pumpAndSettle();

      expect(find.text('MANJALY MULTI SPECIALITY DENTAL CARE'), findsOneWidget);
      expect(find.text('FOR MANJALY MULTI SPECIALITY DENTAL CARE'), findsOneWidget);
      expect(find.text('ADVANCE & BALANCE DETAILS'), findsOneWidget);

      final html = InvoiceReceiptDialog.generatePrintableHtml(sampleInv);
      expect(html.contains('<title>Bill No :'), true);
      expect(html.contains('MANJALY MULTI SPECIALITY DENTAL CARE'), true);
      expect(html.contains('FOR MANJALY MULTI SPECIALITY DENTAL CARE'), true);
      expect(html.contains('.clinic-name { font-size: 19px; font-weight: 700; letter-spacing: 0.5px; text-transform: uppercase; margin: 0 0 6px 0; color: #000; font-family: Arial, sans-serif; }'), true);
    });

    testWidgets('DoctorScreen and PatientsScreen show latest patient first and AdvanceBalanceScreen shows resolved amounts', (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final storage = StorageService();
      await storage.initialize();
      await storage.clearAllDataLocally();

      final todayYmd = DateTime.now().toIso8601String().substring(0, 10);
      final olderPatient = Patient(
        id: 'PAT-OLD-1',
        opNumber: 'OP-101',
        name: 'Morning Patient',
        phone: '9847000101',
        gender: 'Male',
        doctor: 'Dr. Jeswin Jose BDS',
        registrationDate: '$todayYmd 09:00:00',
        visits: [
          VisitRecord(
            visitId: 'VIS-OLD-1',
            date: todayYmd,
            appointmentDate: todayYmd,
            timestamp: '$todayYmd 09:00:00',
            doctor: 'Dr. Jeswin Jose BDS',
            notes: 'Checkup',
            invoiceId: 'INV-OLD-101',
            status: 'Pending',
            amount: 0.0,
          ),
        ],
      );
      final newerPatient = Patient(
        id: 'PAT-NEW-1',
        opNumber: 'OP-102',
        name: 'Latest Patient',
        phone: '9847000102',
        gender: 'Female',
        doctor: 'Dr. Jeswin Jose BDS',
        registrationDate: '$todayYmd 11:45:00',
        visits: [
          VisitRecord(
            visitId: 'VIS-NEW-1',
            date: todayYmd,
            appointmentDate: todayYmd,
            timestamp: '$todayYmd 11:45:00',
            doctor: 'Dr. Jeswin Jose BDS',
            notes: 'RCT',
            treatment: 'RCT',
            invoiceId: 'INV-NEW-102',
            status: 'Invoice Generated',
            amount: 2500.0,
            consultationCharge: 300.0,
            treatmentCharge: 2200.0,
            advancePayment: 1000.0,
            balanceRemaining: 1500.0,
            paymentMode: 'UPI / Online',
          ),
        ],
      );

      await storage.savePatient(olderPatient);
      await storage.savePatient(newerPatient);
      await storage.saveInvoice(
        Invoice(
          id: 'INV-NEW-102',
          patientName: 'Latest Patient',
          phone: '9847000102',
          opNumber: 'OP-102',
          doctor: 'Dr. Jeswin Jose BDS',
          date: todayYmd,
          consultationCharge: 300.0,
          treatmentCharge: 2200.0,
          treatment: 'RCT',
          totalAmount: 2500.0,
          advancePayment: 1000.0,
          balanceRemaining: 1500.0,
          paymentMode: 'UPI / Online',
        ),
        visitId: 'VIS-NEW-1',
        visitStatus: 'Invoice Generated',
        visitDate: todayYmd,
      );

      // Stale/zero-balance lookup resolves back to 1000 / 1500
      final resolved = storage.resolveInvoiceWithStoredData(
        Invoice(
          id: 'INV-NEW-102',
          patientName: 'Latest Patient',
          phone: '9847000102',
          opNumber: 'OP-102',
          doctor: 'Dr. Jeswin Jose BDS',
          date: todayYmd,
          totalAmount: 2500.0,
          advancePayment: 0.0,
          balanceRemaining: 0.0,
          paymentMode: 'Cash',
        ),
      );
      expect(resolved.advancePayment, 1000.0);
      expect(resolved.balanceRemaining, 1500.0);

      // Even if only advance is present and balance came back 0, balance reconciles to total - advance
      final repairedBal = storage.resolveInvoiceWithStoredData(
        Invoice(
          id: 'INV-REPAIR-1',
          patientName: 'Repair Patient',
          phone: '9847000999',
          doctor: 'Dr. Jeswin Jose BDS',
          date: todayYmd,
          totalAmount: 1800.0,
          advancePayment: 600.0,
          balanceRemaining: 0.0,
          paymentMode: 'UPI / Online',
        ),
      );
      expect(repairedBal.balanceRemaining, 1200.0);

      // DoctorScreen: Today pending vs Invoice Generated order; also two same-status items show latest first
      await tester.pumpWidget(MaterialApp(home: PatientsScreen(storage: storage)));
      await tester.pumpAndSettle();
      final latestY = tester.getTopLeft(find.text('Latest Patient')).dy;
      final morningY = tester.getTopLeft(find.text('Morning Patient')).dy;
      expect(latestY < morningY, true);

      // DoctorScreen: add a second Pending patient later at 12:15 and confirm it renders above Morning Patient (09:00)
      await storage.savePatient(Patient(
        id: 'PAT-NEW-2',
        opNumber: 'OP-103',
        name: 'Noon Pending',
        phone: '9847000103',
        gender: 'Male',
        doctor: 'Dr. Jeswin Jose BDS',
        registrationDate: '$todayYmd 12:15:00',
        visits: [
          VisitRecord(
            visitId: 'VIS-NEW-2',
            date: todayYmd,
            appointmentDate: todayYmd,
            timestamp: '$todayYmd 12:15:00',
            doctor: 'Dr. Jeswin Jose BDS',
            notes: 'Scaling',
            invoiceId: '',
            status: 'Pending',
            amount: 0.0,
          ),
        ],
      ));
      await storage.setUserRole('doctor');
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1.0;
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: DoctorScreen(storage: storage))));
      await tester.pumpAndSettle();
      final noonY = tester.getTopLeft(find.text('Noon Pending')).dy;
      final mornDocY = tester.getTopLeft(find.text('Morning Patient')).dy;
      expect(noonY < mornDocY, true);

      // AdvanceBalanceScreen on 360px width shows Advance Paid & Balance Due and opens InvoiceReceiptDialog
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(MaterialApp(home: AdvanceBalanceScreen(storage: storage)));
      await tester.pumpAndSettle();
      expect(find.text('Total Advance Paid'), findsOneWidget);
      expect(find.text('Total Balance Due'), findsOneWidget);
      expect(find.text('Latest Patient'), findsOneWidget);
      expect(find.textContaining('1,000.00'), findsWidgets);
      expect(find.textContaining('1,500.00'), findsWidgets);

      await tester.tap(find.text('Show Invoice').first);
      await tester.pumpAndSettle();
      expect(find.text('ADVANCE & BALANCE DETAILS'), findsOneWidget);
      expect(find.text('1000.00'), findsOneWidget);
      expect(find.text('1500.00'), findsOneWidget);
    });

    testWidgets('Name with extra character is new patient, Doctor datewise filters work, Accounts toggles Advance & Balance, and Invoice settlement clears stale balance', (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final storage = StorageService();
      await storage.initialize();
      await storage.clearAllDataLocally();
      await storage.setUserRole('doctor');

      final now = DateTime.now();
      final todayYmd = '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
      final yest = now.subtract(const Duration(days: 1));
      final yestYmd = '${yest.year.toString().padLeft(4, '0')}-${yest.month.toString().padLeft(2, '0')}-${yest.day.toString().padLeft(2, '0')}';
      final tom = now.add(const Duration(days: 1));
      final tomYmd = '${tom.year.toString().padLeft(4, '0')}-${tom.month.toString().padLeft(2, '0')}-${tom.day.toString().padLeft(2, '0')}';

      // 1. Date normalization checks (Indian DMY, US Sheet CSV MDY, text month, ISO)
      expect(ApiService.normalizeYmd('12/15/2026'), '2026-12-15');
      expect(ApiService.normalizeYmd('15/12/2026'), '2026-12-15');
      expect(ApiService.normalizeYmd('15 Dec 2026'), '2026-12-15');
      expect(ApiService.normalizeYmd('Dec 15, 2026'), '2026-12-15');

      // 2. Identity check: adding 1 char to patient name with same phone must be treated as NEW patient
      final p1 = Patient(
        id: 'PAT-ID-1',
        opNumber: 'OP-2612-1001',
        name: 'Sanju',
        phone: '9876543210',
        gender: 'Male',
        doctor: 'Dr. Jeswin Jose BDS',
        registrationDate: todayYmd,
        visits: [
          VisitRecord(
            visitId: 'VIS-1',
            date: todayYmd,
            appointmentDate: todayYmd,
            timestamp: '$todayYmd 10:00:00',
            doctor: 'Dr. Jeswin Jose BDS',
            notes: 'Checkup',
            invoiceId: '',
            status: 'Pending',
            amount: 0.0,
          ),
        ],
      );
      expect(ApiService.samePatientIdentity(p1, name: 'Sanjuk', phone: '9876543210'), false);
      expect(ApiService.samePatientIdentity(p1, name: 'Sanju A', phone: '9876543210'), false);
      expect(ApiService.samePatientIdentity(p1, name: 'Sanju', phone: '9876543210'), true);

      await storage.savePatient(p1);
      await storage.savePatient(Patient(
        id: 'PAT-ID-2',
        opNumber: 'OP-2612-1002',
        name: 'Sanjuk',
        phone: '9876543210',
        gender: 'Male',
        doctor: 'Dr. Jeswin Jose BDS',
        registrationDate: yestYmd,
        visits: [
          VisitRecord(
            visitId: 'VIS-2',
            date: yestYmd,
            appointmentDate: yestYmd,
            timestamp: '$yestYmd 11:00:00',
            doctor: 'Dr. Jeswin Jose BDS',
            notes: 'Scaling',
            treatment: 'SCALING & POLISHING',
            invoiceId: 'INV-YEST-1',
            status: 'Completed',
            amount: 1000.0,
            advancePayment: 400.0,
            balanceRemaining: 600.0,
            paymentMode: 'Cash',
          ),
        ],
      ));
      await storage.savePatient(Patient(
        id: 'PAT-ID-3',
        opNumber: 'OP-2612-1003',
        name: 'Tomorrow Visitor',
        phone: '9876543299',
        gender: 'Female',
        doctor: 'Dr. Jeswin Jose BDS',
        registrationDate: tomYmd,
        visits: [
          VisitRecord(
            visitId: 'VIS-3',
            date: tomYmd,
            appointmentDate: tomYmd,
            timestamp: '$tomYmd 09:30:00',
            doctor: 'Dr. Jeswin Jose BDS',
            notes: 'Root Canal',
            invoiceId: '',
            status: 'Pending',
            amount: 0.0,
          ),
        ],
      ));

      expect(storage.patients.length, 3);

      // 3. DoctorScreen datewise filtering: Today vs Yesterday (Completed auto-shown!) vs Tomorrow
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(MaterialApp(home: Scaffold(body: DoctorScreen(storage: storage))));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Today'));
      await tester.pumpAndSettle();
      expect(find.text('Sanju'), findsOneWidget);
      expect(find.text('Tomorrow Visitor'), findsNothing);
      expect(find.text('Sanjuk'), findsNothing);

      await tester.tap(find.text('Yesterday'));
      await tester.pumpAndSettle();
      expect(find.text('Sanjuk'), findsOneWidget);
      expect(find.text('Sanju'), findsNothing);

      await tester.tap(find.text('Tomorrow'));
      await tester.pumpAndSettle();
      expect(find.text('Tomorrow Visitor'), findsOneWidget);
      expect(find.text('Sanju'), findsNothing);

      // 4. Invoice update from Advance 400 / Bal 600 -> Advance 1000 / Bal 0 must NOT retain stale 600 balance
      await storage.saveInvoice(
        Invoice(
          id: 'INV-YEST-1',
          patientName: 'Sanjuk',
          phone: '9876543210',
          doctor: 'Dr. Jeswin Jose BDS',
          date: yestYmd,
          opNumber: 'OP-2612-1002',
          treatmentCharge: 1000.0,
          treatment: 'SCALING & POLISHING',
          totalAmount: 1000.0,
          advancePayment: 1000.0,
          balanceRemaining: 0.0,
          paymentMode: 'UPI / Online',
        ),
        visitId: 'VIS-2',
        visitStatus: 'Completed',
        visitDate: yestYmd,
      );
      final settled = storage.resolveInvoiceWithStoredData(storage.invoices.first);
      expect(settled.advancePayment, 1000.0);
      expect(settled.balanceRemaining, 0.0);

      // 5. AccountsScreen shows Registration-style toggle with Advance & Balance page option
      await tester.pumpWidget(MaterialApp(home: AccountsScreen(storage: storage)));
      await tester.pumpAndSettle();
      expect(find.text('📊 Accounts & Revenue'), findsOneWidget);
      expect(find.text('💰 Advance & Balance'), findsOneWidget);
      await tester.tap(find.text('💰 Advance & Balance'));
      await tester.pumpAndSettle();
      expect(find.text('Total Advance Paid'), findsOneWidget);
      expect(find.text('Total Balance Due'), findsOneWidget);
    });

    testWidgets('AdvanceBalanceScreen Balance Paid settles balance, updates Accounts, and regenerates invoice', (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final storage = StorageService();
      await storage.initialize();
      await storage.clearAllDataLocally();

      final todayYmd = DateTime.now().toIso8601String().substring(0, 10);
      await storage.saveInvoice(
        Invoice(
          id: 'INV-BAL-SETTLE-1',
          patientName: 'Balance Patient',
          phone: '9847001122',
          doctor: 'Dr. Jeswin Jose BDS',
          date: todayYmd,
          opNumber: 'OP-2612-2001',
          treatmentCharge: 1000.0,
          treatment: 'RCT',
          totalAmount: 1000.0,
          advancePayment: 400.0,
          balanceRemaining: 600.0,
          paymentMode: 'Pending',
        ),
      );

      await tester.pumpWidget(MaterialApp(home: AdvanceBalanceScreen(storage: storage)));
      await tester.pumpAndSettle();

      expect(find.text('Balance Due'), findsNWidgets(2));
      expect(find.text('Balance Paid'), findsOneWidget);

      await tester.tap(find.text('Balance Paid'));
      await tester.pumpAndSettle();

      expect(find.text('Settle Balance Payment'), findsOneWidget);
      // Select UPI / Online mode
      await tester.tap(find.text('UPI / Online'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Confirm Balance Paid'));
      await tester.pumpAndSettle();

      // Regenerated invoice dialog opens automatically with 0.00 balance
      expect(find.text('ADVANCE & BALANCE DETAILS'), findsOneWidget);
      final updated = storage.resolveInvoiceWithStoredData(storage.invoices.first);
      expect(updated.advancePayment, 1000.0);
      expect(updated.balanceRemaining, 0.0);
      expect(updated.paymentMode, 'UPI / Online');

      // Accounts summary reflects UPI / Online instead of Pending
      final summary = storage.getAccountsSummary('today');
      expect((summary['upiTotal'] as double), 1000.0);
      expect((summary['pendingTotal'] as double), 0.0);
    });

    testWidgets('Staff sees only Patient Details + Save Patient button, while Doctor sees Medical & Clinical Assessment onwards', (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final storage = StorageService();
      await storage.initialize();
      await storage.clearAllDataLocally();
      await storage.setUserRole('staff');

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: RegistrationScreen(storage: storage)),
      ));
      await tester.pumpAndSettle();

      // Staff sees Patient Details & Save button, NOT Medical & Clinical Assessment onwards
      expect(find.text('1. Patient Demographics & Contact'), findsOneWidget);
      expect(find.text('Save Patient Details'), findsOneWidget);
      expect(find.text('2. Medical & Clinical Assessment'), findsNothing);
      expect(find.text('Systemic Medical Condition'), findsNothing);
      expect(find.text('Drug Allergies (e.g. Penicillin, NSAIDs)'), findsNothing);
      expect(find.text('Chief Complaint'), findsNothing);
      expect(find.text('Attending Doctor *'), findsNothing);

      // Switching to Doctor role immediately reveals pre-assessment Save Patient button AND Section 2 onwards
      await tester.runAsync(() async {
        await storage.setUserRole('doctor');
      });
      await tester.pumpAndSettle();

      expect(find.text('Save Patient'), findsOneWidget);
      expect(find.text('2. Medical & Clinical Assessment'), findsOneWidget);
      expect(find.text('Save Patient & Assessment'), findsOneWidget);
      expect(find.text('Attending Doctor *'), findsOneWidget);

      // Verify Save Patient button sits ABOVE 2. Medical & Clinical Assessment
      final savePatientY = tester.getTopLeft(find.text('Save Patient')).dy;
      final medSectionY = tester.getTopLeft(find.text('2. Medical & Clinical Assessment')).dy;
      final saveAssessmentY = tester.getTopLeft(find.text('Save Patient & Assessment')).dy;
      expect(savePatientY < medSectionY, true);
      expect(medSectionY < saveAssessmentY, true);

      // Switching back to Staff hides Medical & Clinical Assessment onwards again
      await tester.runAsync(() async {
        await storage.setUserRole('staff');
      });
      await tester.pumpAndSettle();

      expect(find.text('2. Medical & Clinical Assessment'), findsNothing);
      expect(find.text('Save Patient Details'), findsOneWidget);
    });

    testWidgets('Doctor can enter and save Medical & Clinical Assessment inside DoctorScreen for Staff-registered patient', (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final storage = StorageService();
      await storage.initialize();
      await storage.clearAllDataLocally();
      await storage.setUserRole('doctor');

      await tester.runAsync(() async {
        await storage.savePatient(Patient(
          id: 'PAT-STF-1',
          opNumber: 'OP-2612-8801',
          name: 'Kavitha StaffIntake',
          phone: '9847008801',
          age: 28,
          gender: 'Female',
          doctor: 'Dr. Jeswin Jose BDS (Doctor)',
          registrationDate: '2026-12-17',
          visits: [
            VisitRecord(
              visitId: 'VIS-STF-1',
              date: '2026-12-17',
              appointmentDate: '2026-12-17',
              doctor: 'Dr. Jeswin Jose BDS (Doctor)',
              notes: '',
              chiefComplaint: '',
              invoiceId: '',
              status: 'Pending',
              amount: 0.0,
            ),
          ],
        ));
      });

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: DoctorScreen(storage: storage)),
      ));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView).first, const Offset(0, -320));
      await tester.pumpAndSettle();

      await tester.tap(find.text('View').first);
      await tester.pumpAndSettle();

      expect(find.text('Medical & Clinical Assessment'), findsOneWidget);
      expect(find.text('Save Assessment'), findsOneWidget);

      final medDropdown = find.widgetWithText(DropdownButtonFormField<String>, 'Systemic Medical Condition');
      await tester.ensureVisible(medDropdown);
      await tester.tap(medDropdown);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Diabetes').last);
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Drug Allergies (e.g. Penicillin, NSAIDs)'),
        'Penicillin',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Chief Complaint / Clinical Findings'),
        'Molar sensitivity',
      );
      await tester.pump();

      final saveAssessBtn = find.text('Save Assessment');
      await tester.ensureVisible(saveAssessBtn);
      await tester.runAsync(() async {
        await tester.tap(saveAssessBtn);
        await Future.delayed(const Duration(milliseconds: 250));
      });
      await tester.pumpAndSettle();

      expect(storage.patients.first.medicalHistory, 'Diabetes');
      expect(storage.patients.first.drugAllergies, 'Penicillin');
      expect(storage.patients.first.visits.first.chiefComplaint, 'Molar sensitivity');
    });
  });
}
