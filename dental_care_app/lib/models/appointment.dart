class Appointment {
  final String id;
  final String opNumber;
  final String patientName;
  final String phone;
  final String doctor;
  String date; // YYYY-MM-DD
  String timeSlot; // e.g. 10:30 AM
  final String reason;
  String status; // 'Upcoming', 'Completed', 'Cancelled'
  String notes;

  /// Other bookings of the same patient, doctor and day, hidden behind this one.
  final List<String> duplicateIds;

  Appointment({
    required this.id,
    this.opNumber = '',
    required this.patientName,
    required this.phone,
    required this.doctor,
    required this.date,
    required this.timeSlot,
    this.reason = 'Regular Checkup & Consultation',
    this.status = 'Upcoming',
    this.notes = '',
    this.duplicateIds = const [],
  });

  Appointment copyWith({
    String? id,
    String? opNumber,
    String? doctor,
    String? date,
    String? timeSlot,
    String? status,
    String? notes,
    List<String>? duplicateIds,
  }) => Appointment(
    id: id ?? this.id,
    opNumber: opNumber ?? this.opNumber,
    patientName: patientName,
    phone: phone,
    doctor: doctor ?? this.doctor,
    date: date ?? this.date,
    timeSlot: timeSlot ?? this.timeSlot,
    reason: reason,
    status: status ?? this.status,
    notes: notes ?? this.notes,
    duplicateIds: duplicateIds ?? this.duplicateIds,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'opNumber': opNumber,
    'patientName': patientName,
    'phone': phone,
    'doctor': doctor,
    'date': date,
    'timeSlot': timeSlot,
    'reason': reason,
    'status': status,
    'notes': notes,
    if (duplicateIds.isNotEmpty) 'duplicateIds': duplicateIds,
  };

  factory Appointment.fromJson(Map<String, dynamic> json) => Appointment(
    id: json['id'] ?? '',
    opNumber: json['opNumber'] ?? '',
    patientName: json['patientName'] ?? '',
    phone: json['phone'] ?? '',
    doctor: json['doctor'] ?? 'Dr. Jeswin Jose BDS',
    date: json['date'] ?? '',
    timeSlot: json['timeSlot'] ?? '10:00 AM',
    reason: json['reason'] ?? 'Dental Consultation',
    status: json['status'] ?? 'Upcoming',
    notes: json['notes'] ?? '',
    duplicateIds: [for (final id in (json['duplicateIds'] as List? ?? const [])) id.toString()],
  );
}
