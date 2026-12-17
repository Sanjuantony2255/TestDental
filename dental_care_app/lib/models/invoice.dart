import 'dart:convert';

class CustomChargeItem {
  final String title;
  final double amount;

  CustomChargeItem({
    required this.title,
    required this.amount,
  });

  Map<String, dynamic> toJson() => {
    'title': title,
    'amount': amount,
  };

  factory CustomChargeItem.fromJson(Map<String, dynamic> json) => CustomChargeItem(
    title: (json['title'] ?? json['name'] ?? json['description'] ?? '').toString(),
    amount: (json['amount'] is num)
        ? (json['amount'] as num).toDouble()
        : double.tryParse((json['amount'] ?? '').toString().replaceAll(RegExp(r'[^0-9.]'), '')) ?? 0.0,
  );
}

/// Carries advance/balance inside Payment Mode, e.g. "Cash (Advance: 500.00, Balance: 1500.00)".
///
/// Older Apps Script deployments have no Advance/Balance columns and silently drop those fields, but they do
/// store Payment Mode. Uploads add the tag and every read strips it, so the amounts reach all devices.
class PaymentTag {
  static final RegExp _re = RegExp(
    r'\s*\(Advance:\s*([\d.]+),\s*Balance:\s*([\d.]+)\)\s*$',
    caseSensitive: false,
  );

  final String mode;
  final bool tagged;
  final double advance;
  final double balance;

  const PaymentTag._(this.mode, this.tagged, this.advance, this.balance);

  factory PaymentTag.parse(String? raw) {
    final text = (raw ?? '').trim();
    final m = _re.firstMatch(text);
    if (m == null) return PaymentTag._(text, false, 0.0, 0.0);
    final base = text.replaceAll(_re, '').trim();
    return PaymentTag._(
      base.isNotEmpty ? base : 'Cash',
      true,
      double.tryParse(m.group(1)!) ?? 0.0,
      double.tryParse(m.group(2)!) ?? 0.0,
    );
  }

  static String encode(String mode, double advance, double balance) {
    final parsed = PaymentTag.parse(mode).mode;
    final base = parsed.isNotEmpty ? parsed : 'Cash';
    if (advance <= 0 && balance <= 0) return base;
    return '$base (Advance: ${advance.toStringAsFixed(2)}, Balance: ${balance.toStringAsFixed(2)})';
  }

  /// Restores advance/balance on every record inside a decoded JSON response, in place.
  static dynamic decodeAll(dynamic node) {
    if (node is List) {
      for (final item in node) {
        decodeAll(item);
      }
    } else if (node is Map) {
      final tag = PaymentTag.parse(node['paymentMode']?.toString());
      if (tag.tagged) {
        double num0(dynamic v) => v is num ? v.toDouble() : (double.tryParse(v?.toString() ?? '') ?? 0.0);
        node['paymentMode'] = tag.mode;
        if (num0(node['advancePayment']) <= 0 && num0(node['balanceRemaining']) <= 0) {
          node['advancePayment'] = tag.advance;
          node['balanceRemaining'] = tag.balance;
        }
      }
      for (final value in node.values) {
        if (value is List || value is Map) decodeAll(value);
      }
    }
    return node;
  }
}

class Invoice {
  final String id;
  final String patientName;
  final String phone;
  final String doctor;
  final String date; // YYYY-MM-DD
  final String address;
  final String opNumber;
  final double consultationCharge;
  final double xrayCharge;
  final double pharmacyCharge;
  final double treatmentCharge;
  final String treatment;
  final int treatmentNos;
  final double treatmentRate;
  final List<CustomChargeItem> customCharges;
  final double totalAmount;
  final double advancePayment;
  final double balanceRemaining;
  final String paymentMode; // 'Cash', 'UPI / Online', 'Card', 'Pending'
  final String notes;

  String get doctorConsulted => doctor;

  /// Same grouping as the website's accounts page. Pending comes first: "UPI (Pending)" is not collected money.
  static String paymentGroup(String mode) {
    final m = mode.toLowerCase();
    if (m.contains('pending')) return 'Pending';
    if (RegExp(r'upi|online|g\s?pay|google\s?pay|phone\s?pe|paytm').hasMatch(m)) return 'UPI';
    if (m.contains('card')) return 'Card';
    if (m.isEmpty || m.contains('cash')) return 'Cash';
    return 'Other';
  }

  Invoice({
    required this.id,
    required this.patientName,
    required this.phone,
    required this.doctor,
    required this.date,
    this.address = '',
    this.opNumber = '',
    this.consultationCharge = 0.0,
    this.xrayCharge = 0.0,
    this.pharmacyCharge = 0.0,
    this.treatmentCharge = 0.0,
    this.treatment = '',
    this.treatmentNos = 1,
    this.treatmentRate = 0.0,
    List<CustomChargeItem>? customCharges,
    required this.totalAmount,
    this.advancePayment = 0.0,
    this.balanceRemaining = 0.0,
    required this.paymentMode,
    this.notes = '',
  }) : customCharges = customCharges ?? [];

  Invoice copyWith({
    String? id,
    String? patientName,
    String? phone,
    String? doctor,
    String? date,
    String? address,
    String? opNumber,
    double? consultationCharge,
    double? xrayCharge,
    double? pharmacyCharge,
    double? treatmentCharge,
    String? treatment,
    int? treatmentNos,
    double? treatmentRate,
    List<CustomChargeItem>? customCharges,
    double? totalAmount,
    double? advancePayment,
    double? balanceRemaining,
    String? paymentMode,
    String? notes,
  }) {
    return Invoice(
      id: id ?? this.id,
      patientName: patientName ?? this.patientName,
      phone: phone ?? this.phone,
      doctor: doctor ?? this.doctor,
      date: date ?? this.date,
      address: address ?? this.address,
      opNumber: opNumber ?? this.opNumber,
      consultationCharge: consultationCharge ?? this.consultationCharge,
      xrayCharge: xrayCharge ?? this.xrayCharge,
      pharmacyCharge: pharmacyCharge ?? this.pharmacyCharge,
      treatmentCharge: treatmentCharge ?? this.treatmentCharge,
      treatment: treatment ?? this.treatment,
      treatmentNos: treatmentNos ?? this.treatmentNos,
      treatmentRate: treatmentRate ?? this.treatmentRate,
      customCharges: customCharges ?? List.from(this.customCharges),
      totalAmount: totalAmount ?? this.totalAmount,
      advancePayment: advancePayment ?? this.advancePayment,
      balanceRemaining: balanceRemaining ?? this.balanceRemaining,
      paymentMode: paymentMode ?? this.paymentMode,
      notes: notes ?? this.notes,
    );
  }

  Invoice mergeWith(Invoice other) {
    return Invoice(
      id: id.isNotEmpty ? id : other.id,
      patientName: patientName.isNotEmpty ? patientName : other.patientName,
      phone: phone.isNotEmpty ? phone : other.phone,
      doctor: (doctor.isNotEmpty && doctor != 'Dr. Jeswin Jose BDS') ? doctor : other.doctor,
      date: date.isNotEmpty ? date : other.date,
      address: address.isNotEmpty ? address : other.address,
      opNumber: opNumber.isNotEmpty ? opNumber : other.opNumber,
      consultationCharge: consultationCharge > 0 ? consultationCharge : other.consultationCharge,
      xrayCharge: xrayCharge > 0 ? xrayCharge : other.xrayCharge,
      pharmacyCharge: pharmacyCharge > 0 ? pharmacyCharge : other.pharmacyCharge,
      treatmentCharge: treatmentCharge > 0 ? treatmentCharge : other.treatmentCharge,
      treatment: treatment.isNotEmpty ? treatment : other.treatment,
      treatmentNos: treatmentNos > 1 ? treatmentNos : other.treatmentNos,
      treatmentRate: treatmentRate > 0 ? treatmentRate : other.treatmentRate,
      customCharges: customCharges.isNotEmpty ? customCharges : other.customCharges,
      totalAmount: totalAmount > 0 ? totalAmount : other.totalAmount,
      advancePayment: advancePayment > 0 ? advancePayment : other.advancePayment,
      balanceRemaining: balanceRemaining > 0 ? balanceRemaining : other.balanceRemaining,
      paymentMode: (paymentMode.isNotEmpty && paymentMode != 'Cash') ? paymentMode : (other.paymentMode.isNotEmpty ? other.paymentMode : 'Cash'),
      notes: notes.isNotEmpty ? notes : other.notes,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'patientName': patientName,
    'phone': phone,
    'doctor': doctor,
    'date': date,
    'address': address,
    'opNumber': opNumber,
    'consultationCharge': consultationCharge,
    'xrayCharge': xrayCharge,
    'pharmacyCharge': pharmacyCharge,
    'treatmentCharge': treatmentCharge,
    'treatment': treatment,
    'treatmentNos': treatmentNos,
    'treatmentRate': treatmentRate > 0 ? treatmentRate : treatmentCharge,
    'customCharges': customCharges.map((c) => c.toJson()).toList(),
    'totalAmount': totalAmount,
    'advancePayment': advancePayment,
    'balanceRemaining': balanceRemaining,
    'paymentMode': paymentMode,
    'notes': notes,
  };

  factory Invoice.fromJson(Map<String, dynamic> source) {
    final json = source['paymentMode'] == null
        ? source
        : (PaymentTag.decodeAll({...source}) as Map).cast<String, dynamic>();
    double parseNum(dynamic val) {
      if (val == null) return 0.0;
      if (val is num) return val.toDouble();
      final s = val.toString().replaceAll(RegExp(r'[^0-9.]'), '');
      return double.tryParse(s) ?? 0.0;
    }

    final tCharge = parseNum(json['treatmentCharge']);
    final rawNos = json['treatmentNos'];
    final tNos = rawNos is num ? rawNos.toInt() : (int.tryParse(rawNos?.toString() ?? '') ?? 1);
    final rawRate = parseNum(json['treatmentRate']);
    final tRate = rawRate > 0 ? rawRate : (tNos > 0 && tCharge > 0 ? (tCharge / tNos) : tCharge);

    List<CustomChargeItem> parsedCustom = [];
    final rawCustom = json['customCharges'];
    if (rawCustom is List) {
      for (final item in rawCustom) {
        if (item is Map<String, dynamic>) {
          parsedCustom.add(CustomChargeItem.fromJson(item));
        } else if (item is Map) {
          parsedCustom.add(CustomChargeItem.fromJson(Map<String, dynamic>.from(item)));
        }
      }
    } else if (rawCustom is String && rawCustom.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(rawCustom.trim());
        if (decoded is List) {
          for (final item in decoded) {
            if (item is Map) {
              parsedCustom.add(CustomChargeItem.fromJson(Map<String, dynamic>.from(item)));
            }
          }
        }
      } catch (_) {}
    }

    final id = (json['id'] ?? json['invoiceNo'] ?? json['invoiceNumber'] ?? json['billNo'] ?? '').toString();
    final patientName = (json['patientName'] ?? json['fullName'] ?? json['name'] ?? '').toString();
    final phone = (json['phone'] ?? json['mobile'] ?? '').toString();
    final doctor = (json['doctor'] ?? json['doctorConsulted'] ?? 'Dr. Jeswin Jose BDS').toString();
    final date = (json['date'] ?? json['timestamp'] ?? '').toString();
    final address = (json['address'] ?? json['email'] ?? '').toString();
    final opNumber = (json['opNumber'] ?? json['op_number'] ?? json['opNo'] ?? json['op'] ?? '').toString().trim();
    final consultationCharge = parseNum(json['consultationCharge'] ?? json['consultation']);
    final xrayCharge = parseNum(json['xrayCharge'] ?? json['xray']);
    final pharmacyCharge = parseNum(json['pharmacyCharge'] ?? json['pharmacy']);
    final treatment = (json['treatment'] ?? json['procedure'] ?? json['diseaseHistory'] ?? json['notes'] ?? '').toString();
    final totalAmount = parseNum(json['totalAmount'] ?? json['total']);
    final advancePayment = parseNum(json['advancePayment'] ?? json['advancePaid'] ?? json['advance']);
    final rawBalance = json['balanceRemaining'] ?? json['balanceDue'] ?? json['balance'];
    final customSum = parsedCustom.fold<double>(0.0, (s, c) => s + c.amount);
    final resolvedTotal =
        totalAmount > 0 ? totalAmount : (consultationCharge + xrayCharge + pharmacyCharge + tCharge + customSum);
    final paymentMode = (json['paymentMode'] ?? json['payment'] ?? 'Cash').toString();
    final isPendingMode = paymentMode.toLowerCase().contains('pending');
    final parsedBal = rawBalance != null ? parseNum(rawBalance) : -1.0;
    double balanceRemaining = 0.0;
    if (resolvedTotal > 0 && advancePayment >= resolvedTotal) {
      balanceRemaining = 0.0;
    } else if (advancePayment > 0 || isPendingMode) {
      final expectedBal = (resolvedTotal - advancePayment).clamp(0.0, double.infinity);
      balanceRemaining = parsedBal > 0 ? parsedBal.clamp(0.0, expectedBal) : expectedBal;
    } else {
      balanceRemaining = parsedBal > 0 ? parsedBal : 0.0;
    }
    final notes = (json['notes'] ?? '').toString();

    return Invoice(
      id: id,
      patientName: patientName,
      phone: phone,
      doctor: doctor.isNotEmpty ? doctor : 'Dr. Jeswin Jose BDS',
      date: date,
      address: address,
      opNumber: opNumber,
      consultationCharge: consultationCharge,
      xrayCharge: xrayCharge,
      pharmacyCharge: pharmacyCharge,
      treatmentCharge: tCharge,
      treatment: treatment,
      treatmentNos: tNos > 0 ? tNos : 1,
      treatmentRate: tRate,
      customCharges: parsedCustom,
      totalAmount: resolvedTotal,
      advancePayment: advancePayment,
      balanceRemaining: balanceRemaining,
      paymentMode: paymentMode.isNotEmpty ? paymentMode : 'Cash',
      notes: notes,
    );
  }
}
