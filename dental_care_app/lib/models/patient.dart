
import 'invoice.dart';

class VisitRecord {
  final String visitId;
  final String date;
  final String appointmentDate;
  final String timestamp;
  final String doctor;
  final String notes;
  final String chiefComplaint;
  final String treatment;
  final String invoiceId;
  final String status; // 'Pending', 'Invoice Generated', 'Completed'
  final double amount;
  final double consultationCharge;
  final double xrayCharge;
  final double pharmacyCharge;
  final double treatmentCharge;
  final int treatmentNos;
  final double treatmentRate;
  final double advancePayment;
  final double balanceRemaining;
  final String paymentMode;
  final List<CustomChargeItem> customCharges;

  /// IDs of other rows in the sheet that describe this same visit; they are closed together with it.
  final List<String> mergedVisitIds;

  VisitRecord({
    this.visitId = '',
    required this.date,
    String? appointmentDate,
    this.timestamp = '',
    required this.doctor,
    required this.notes,
    this.chiefComplaint = '',
    this.treatment = '',
    required this.invoiceId,
    String? status,
    required this.amount,
    this.consultationCharge = 0.0,
    this.xrayCharge = 0.0,
    this.pharmacyCharge = 0.0,
    this.treatmentCharge = 0.0,
    this.treatmentNos = 1,
    this.treatmentRate = 0.0,
    this.advancePayment = 0.0,
    this.balanceRemaining = 0.0,
    this.paymentMode = 'Cash',
    List<CustomChargeItem>? customCharges,
    this.mergedVisitIds = const [],
  })  : appointmentDate = (appointmentDate != null && appointmentDate.trim().isNotEmpty)
            ? appointmentDate.trim()
            : date,
        status = (status != null && status.trim().isNotEmpty)
            ? status.trim()
            : ((invoiceId.trim().isEmpty && amount <= 0) ? 'Pending' : 'Completed'),
        customCharges = customCharges ?? [];

  /// What was done at this visit. Notes holding only the patient's complaint are not a treatment.
  String get treatmentText =>
      treatment.isNotEmpty ? treatment : (notes.trim() != chiefComplaint.trim() ? notes : '');

  VisitRecord copyWith({
    String? visitId,
    String? date,
    String? appointmentDate,
    String? timestamp,
    String? doctor,
    String? notes,
    String? chiefComplaint,
    String? treatment,
    String? invoiceId,
    String? status,
    double? amount,
    double? consultationCharge,
    double? xrayCharge,
    double? pharmacyCharge,
    double? treatmentCharge,
    int? treatmentNos,
    double? treatmentRate,
    double? advancePayment,
    double? balanceRemaining,
    String? paymentMode,
    List<CustomChargeItem>? customCharges,
    List<String>? mergedVisitIds,
  }) => VisitRecord(
    visitId: visitId ?? this.visitId,
    date: date ?? this.date,
    appointmentDate: appointmentDate ?? this.appointmentDate,
    timestamp: timestamp ?? this.timestamp,
    doctor: doctor ?? this.doctor,
    notes: notes ?? this.notes,
    chiefComplaint: chiefComplaint ?? this.chiefComplaint,
    treatment: treatment ?? this.treatment,
    invoiceId: invoiceId ?? this.invoiceId,
    status: status ?? this.status,
    amount: amount ?? this.amount,
    consultationCharge: consultationCharge ?? this.consultationCharge,
    xrayCharge: xrayCharge ?? this.xrayCharge,
    pharmacyCharge: pharmacyCharge ?? this.pharmacyCharge,
    treatmentCharge: treatmentCharge ?? this.treatmentCharge,
    treatmentNos: treatmentNos ?? this.treatmentNos,
    treatmentRate: treatmentRate ?? this.treatmentRate,
    advancePayment: advancePayment ?? this.advancePayment,
    balanceRemaining: balanceRemaining ?? this.balanceRemaining,
    paymentMode: paymentMode ?? this.paymentMode,
    customCharges: customCharges ?? this.customCharges,
    mergedVisitIds: mergedVisitIds ?? this.mergedVisitIds,
  );

  Map<String, dynamic> toJson() => {
    'visitId': visitId,
    'date': date,
    'appointmentDate': appointmentDate,
    'timestamp': timestamp,
    'doctor': doctor,
    'notes': notes,
    'chiefComplaint': chiefComplaint,
    'treatment': treatment,
    'invoiceId': invoiceId,
    'status': status,
    'amount': amount,
    'consultationCharge': consultationCharge,
    'xrayCharge': xrayCharge,
    'pharmacyCharge': pharmacyCharge,
    'treatmentCharge': treatmentCharge,
    'treatmentNos': treatmentNos,
    'treatmentRate': treatmentRate,
    'advancePayment': advancePayment,
    'balanceRemaining': balanceRemaining,
    'paymentMode': paymentMode,
    'customCharges': customCharges.map((c) => c.toJson()).toList(),
    if (mergedVisitIds.isNotEmpty) 'mergedVisitIds': mergedVisitIds,
  };

  factory VisitRecord.fromJson(Map<String, dynamic> json) {
    List<CustomChargeItem> customs = [];
    final rawCustom = json['customCharges'];
    if (rawCustom is List) {
      for (final it in rawCustom) {
        if (it is Map) {
          customs.add(CustomChargeItem.fromJson(Map<String, dynamic>.from(it)));
        }
      }
    }
    final invId = (json['invoiceId'] ?? json['invoiceNo'] ?? '').toString();
    final amt = (json['amount'] as num?)?.toDouble() ?? double.tryParse(json['totalAmount']?.toString() ?? '') ?? 0.0;
    final rawStatus = (json['status'] ?? json['visitStatus'] ?? '').toString().trim();
    return VisitRecord(
      visitId: (json['visitId'] ?? '').toString(),
      date: json['date'] ?? '',
      appointmentDate: (json['appointmentDate'] ?? json['date'] ?? '').toString(),
      timestamp: (json['timestamp'] ?? '').toString(),
      doctor: json['doctor'] ?? '',
      notes: json['notes'] ?? '',
      chiefComplaint: (json['chiefComplaint'] ?? '').toString(),
      treatment: (json['treatment'] ?? '').toString(),
      invoiceId: invId,
      status: rawStatus.isNotEmpty ? rawStatus : ((invId.trim().isEmpty && amt <= 0) ? 'Pending' : 'Completed'),
      amount: amt,
      consultationCharge: (json['consultationCharge'] as num?)?.toDouble() ?? double.tryParse(json['consultationCharge']?.toString() ?? '') ?? 0.0,
      xrayCharge: (json['xrayCharge'] as num?)?.toDouble() ?? double.tryParse(json['xrayCharge']?.toString() ?? '') ?? 0.0,
      pharmacyCharge: (json['pharmacyCharge'] as num?)?.toDouble() ?? double.tryParse(json['pharmacyCharge']?.toString() ?? '') ?? 0.0,
      treatmentCharge: (json['treatmentCharge'] as num?)?.toDouble() ?? double.tryParse(json['treatmentCharge']?.toString() ?? '') ?? 0.0,
      treatmentNos: (json['treatmentNos'] as num?)?.toInt() ?? int.tryParse(json['treatmentNos']?.toString() ?? '') ?? 1,
      treatmentRate: (json['treatmentRate'] as num?)?.toDouble() ?? double.tryParse(json['treatmentRate']?.toString() ?? '') ?? 0.0,
      advancePayment: (json['advancePayment'] as num?)?.toDouble() ?? double.tryParse(json['advancePayment']?.toString() ?? '') ?? 0.0,
      balanceRemaining: (json['balanceRemaining'] as num?)?.toDouble() ?? double.tryParse(json['balanceRemaining']?.toString() ?? '') ?? 0.0,
      paymentMode: (json['paymentMode'] ?? 'Cash').toString(),
      customCharges: customs,
      mergedVisitIds: [for (final id in (json['mergedVisitIds'] as List? ?? const [])) id.toString()],
    );
  }
}

class Patient {
  final String id;
  final String opNumber;
  final String name;
  final String phone;
  final String email;
  final String dob;
  final int age;
  final String gender;
  final String address;
  final String doctor;
  final String medicalHistory;
  final String drugAllergies;
  final String diseaseHistory;
  final String registrationDate;
  int totalVisits;
  double totalBilled;
  List<VisitRecord> visits;

  Patient({
    required this.id,
    required this.opNumber,
    required this.name,
    required this.phone,
    this.email = '',
    this.dob = '',
    this.age = 0,
    required this.gender,
    this.address = '',
    required this.doctor,
    this.medicalHistory = '',
    this.drugAllergies = '',
    this.diseaseHistory = '',
    required this.registrationDate,
    this.totalVisits = 1,
    this.totalBilled = 0.0,
    List<VisitRecord>? visits,
  }) : visits = visits ?? [];

  Patient copyWith({
    String? id,
    String? opNumber,
    String? name,
    String? phone,
    String? email,
    String? dob,
    int? age,
    String? gender,
    String? address,
    String? doctor,
    String? medicalHistory,
    String? drugAllergies,
    String? diseaseHistory,
    String? registrationDate,
    int? totalVisits,
    double? totalBilled,
    List<VisitRecord>? visits,
  }) => Patient(
    id: id ?? this.id,
    opNumber: opNumber ?? this.opNumber,
    name: name ?? this.name,
    phone: phone ?? this.phone,
    email: email ?? this.email,
    dob: dob ?? this.dob,
    age: age ?? this.age,
    gender: gender ?? this.gender,
    address: address ?? this.address,
    doctor: doctor ?? this.doctor,
    medicalHistory: medicalHistory ?? this.medicalHistory,
    drugAllergies: drugAllergies ?? this.drugAllergies,
    diseaseHistory: diseaseHistory ?? this.diseaseHistory,
    registrationDate: registrationDate ?? this.registrationDate,
    totalVisits: totalVisits ?? this.totalVisits,
    totalBilled: totalBilled ?? this.totalBilled,
    visits: visits ?? this.visits,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'opNumber': opNumber,
    'name': name,
    'phone': phone,
    'email': email,
    'dob': dob,
    'age': age,
    'gender': gender,
    'address': address,
    'doctor': doctor,
    'medicalHistory': medicalHistory,
    'drugAllergies': drugAllergies,
    'diseaseHistory': diseaseHistory,
    'registrationDate': registrationDate,
    'totalVisits': totalVisits,
    'totalBilled': totalBilled,
    'visits': visits.map((v) => v.toJson()).toList(),
  };

  factory Patient.fromJson(Map<String, dynamic> json) => Patient(
    id: json['id'] ?? '',
    opNumber: json['opNumber'] ?? '',
    name: json['name'] ?? '',
    phone: json['phone'] ?? '',
    email: json['email'] ?? '',
    dob: json['dob'] ?? '',
    age: (json['age'] as num?)?.toInt() ?? 0,
    gender: json['gender'] ?? 'Not Specified',
    address: json['address'] ?? '',
    doctor: json['doctor'] ?? 'Dr. Jeswin Jose BDS',
    medicalHistory: json['medicalHistory'] ?? '',
    drugAllergies: json['drugAllergies'] ?? '',
    diseaseHistory: json['diseaseHistory'] ?? '',
    registrationDate: json['registrationDate'] ?? '',
    totalVisits: (json['totalVisits'] as num?)?.toInt() ?? 1,
    totalBilled: (json['totalBilled'] as num?)?.toDouble() ?? 0.0,
    visits: (json['visits'] as List<dynamic>?)
            ?.map((e) => VisitRecord.fromJson(e as Map<String, dynamic>))
            .toList() ??
        [],
  );
}
