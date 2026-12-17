import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../models/patient.dart';
import '../services/storage_service.dart';
import '../services/api_service.dart';
import '../theme/app_theme.dart';
import '../constants/treatments.dart';

class RegistrationScreen extends StatefulWidget {
  final StorageService storage;
  final VoidCallback? onNavigateToAppointments;
  final VoidCallback? onNavigateToDoctor;
  final Patient? initialPatient;

  const RegistrationScreen({
    super.key,
    required this.storage,
    this.onNavigateToAppointments,
    this.onNavigateToDoctor,
    this.initialPatient,
  });

  @override
  State<RegistrationScreen> createState() => _RegistrationScreenState();
}

class _RegistrationScreenState extends State<RegistrationScreen> {
  final _formKey = GlobalKey<FormState>();

  bool _isRevisit = false;
  bool _isAlreadyRegistered = false;
  bool _opAutoFilled = false;
  bool _manualOpMode = false;
  bool _isCheckingPatient = false;
  String? _checkStatusMessage;
  bool _checkStatusSuccess = false;
  String? _suggestedOpNumber;
  String? _suggestedPatientName;
  DateTime _selectedDate = DateTime.now();
  final _dateController = TextEditingController();
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _opController = TextEditingController();
  final _ageController = TextEditingController();
  final _emailController = TextEditingController();
  final _addressController = TextEditingController();
  final _chiefComplaintController = TextEditingController();
  final _drugAllergiesController = TextEditingController();
  bool _isSubmitting = false;
  bool _requireAssessmentValidation = false;

  @override
  void initState() {
    super.initState();
    _dateController.text = DateFormat('yyyy-MM-dd').format(_selectedDate);
    widget.storage.addListener(_onStorageUpdated);
    if (widget.initialPatient != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _populatePatientData(widget.initialPatient!);
        }
      });
    }
  }

  void _onStorageUpdated() {
    if (!mounted) return;
    if (_phoneController.text.trim().isNotEmpty || _nameController.text.trim().isNotEmpty) {
      if (_opController.text.trim().isEmpty || _ageController.text.trim().isEmpty || _addressController.text.trim().isEmpty) {
        _checkExistingPatient();
      }
    }
  }

  /// Text filled in from a found patient. It goes again when another name or phone is entered, unless edited.
  final Map<TextEditingController, String> _autoFilled = {};

  void _autofill(TextEditingController ctrl, String text) {
    ctrl.text = text;
    _autoFilled[ctrl] = text;
  }

  void _dropAutofill() {
    _autoFilled.forEach((ctrl, text) {
      if (text.isNotEmpty && ctrl.text == text) ctrl.clear();
    });
    if (_autoFilled.containsKey(_drugAllergiesController)) _medicalHistory = _medicalHistoryOptions.first;
    _autoFilled.clear();
  }

  void _setGender(String value) {
    final g = value.trim();
    if (g.isEmpty || g == 'Not Specified') return;
    const standard = ['Male', 'Female', 'Other'];
    final known = standard.where((s) => s.toLowerCase() == g.toLowerCase()).firstOrNull;
    _gender = known ?? 'Other';
    _manualGenderController.text = known == null ? g : '';
  }

  /// Shows the stored medical record, so saving a revisit keeps it.
  void _fillMedical(Patient existing) {
    _autofill(
      _drugAllergiesController,
      ApiService.hasMedicalText(existing.drugAllergies) ? existing.drugAllergies : '',
    );
    final history = existing.medicalHistory.trim();
    if (!ApiService.hasMedicalText(history)) {
      _medicalHistory = _medicalHistoryOptions.first;
      _manualMedicalHistoryController.clear();
    } else if (_medicalHistoryOptions.contains(history)) {
      _medicalHistory = history;
    } else {
      _medicalHistory = 'Other Condition (Enter Manually)';
      _manualMedicalHistoryController.text = history;
    }
  }

  String _gender = 'Male';
  final _manualGenderController = TextEditingController();
  String _doctor = kClinicDoctors[0];
  final _manualDoctorController = TextEditingController();
  String _medicalHistory = 'No Significant Medical History';
  final _manualMedicalHistoryController = TextEditingController();

  final List<String> _medicalHistoryOptions = [
    'No Significant Medical History',
    'Hypertension',
    'Diabetes',
    'Cardiac Condition',
    'Asthma',
    'Bleeding Disorders',
    'Pregnant / Lactating',
    'Other Condition (Enter Manually)',
  ];

  @override
  void dispose() {
    widget.storage.removeListener(_onStorageUpdated);
    _dateController.dispose();
    _nameController.dispose();
    _phoneController.dispose();
    _opController.dispose();
    _ageController.dispose();
    _emailController.dispose();
    _addressController.dispose();
    _chiefComplaintController.dispose();
    _drugAllergiesController.dispose();
    _manualGenderController.dispose();
    _manualDoctorController.dispose();
    _manualMedicalHistoryController.dispose();
    super.dispose();
  }

  Future<void> _selectRegistrationDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2000), // allows selecting previous dates
      lastDate: DateTime(2100),
      helpText: 'SELECT APPOINTMENT DATE',
    );
    if (picked != null) {
      setState(() {
        _selectedDate = picked;
        _dateController.text = DateFormat('yyyy-MM-dd').format(picked);
      });
    }
  }

  void _setAppointmentDateOffset(int days) {
    final target = DateTime.now().add(Duration(days: days));
    setState(() {
      _selectedDate = target;
      _dateController.text = DateFormat('yyyy-MM-dd').format(target);
    });
  }

  void _checkExistingPatient() {
    final qDigits = _phoneController.text.replaceAll(RegExp(r'\D'), '');
    final q10 = qDigits.length >= 10 ? qDigits.substring(qDigits.length - 10) : '';
    final nameVal = _nameController.text.trim();
    final opQuery = _opController.text.trim();
    final opKey = ApiService.normalizeOpKey(opQuery);

    List<Patient> matches = [];
    if (_isRevisit) {
      if (q10.isNotEmpty) {
        matches = widget.storage.patients.where((p) =>
          ApiService.samePatientIdentity(p, name: nameVal, phone: _phoneController.text)
        ).toList();
      } else if (opKey.length >= 3 && !_opAutoFilled && nameVal.isEmpty) {
        matches = widget.storage.patients.where((p) {
          final pKey = ApiService.normalizeOpKey(p.opNumber);
          return p.opNumber.trim().isNotEmpty &&
              (p.opNumber.trim().toLowerCase() == opQuery.toLowerCase() || pKey == opKey);
        }).toList();
      }
    } else if (q10.isNotEmpty && nameVal.length >= 2) {
      // On New Patient registration page, require both phone and exact/matching name
      // so family members sharing a phone number do not collide or auto-lock OP.
      final cleanQName = nameVal.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
      matches = widget.storage.patients.where((p) {
        final pName = p.name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
        return pName == cleanQName &&
            ApiService.samePatientIdentity(p, name: nameVal, phone: _phoneController.text);
      }).toList();
    }

    if (matches.isNotEmpty) {
      String op = '';
      int bestAge = 0;
      String bestAddr = '';
      final matched = matches.firstWhere(
        (p) => p.opNumber.trim().isNotEmpty,
        orElse: () => matches.first,
      );
      for (final m in matches) {
        if (op.isEmpty && m.opNumber.trim().isNotEmpty) op = m.opNumber.trim();
        if (bestAge == 0 && m.age > 0) bestAge = m.age;
        if (bestAddr.isEmpty && m.address.trim().isNotEmpty) bestAddr = m.address.trim();
      }
      final hasUserTypedOp = _opController.text.trim().isNotEmpty && !_opAutoFilled;
      setState(() {
        _isAlreadyRegistered = true;
        _suggestedOpNumber = op.isNotEmpty ? op : null;
        _suggestedPatientName = matched.name;
        if (op.isNotEmpty && (_isRevisit || !hasUserTypedOp)) {
          _opController.text = op;
          _opAutoFilled = true;
        }
        if (_ageController.text.trim().isEmpty && bestAge > 0) {
          _autofill(_ageController, bestAge.toString());
        }
        if (_addressController.text.trim().isEmpty && bestAddr.isNotEmpty) {
          _autofill(_addressController, bestAddr);
        }
        if (!_autoFilled.containsKey(_drugAllergiesController) && _drugAllergiesController.text.trim().isEmpty) {
          _fillMedical(matched);
        }
      });
      if (_isRevisit && nameVal.isEmpty) {
        _populatePatientData(matched.copyWith(
          opNumber: op.isNotEmpty ? op : matched.opNumber,
          age: bestAge > 0 ? bestAge : matched.age,
          address: bestAddr.isNotEmpty ? bestAddr : matched.address,
        ));
      }
      return;
    }

    // A revisit with the same name and a new phone number is still the same patient.
    final samePerson = _isRevisit &&
        nameVal.isNotEmpty &&
        nameVal.toLowerCase() == (_suggestedPatientName ?? '').trim().toLowerCase();
    if (_isAlreadyRegistered && !samePerson) {
      setState(() {
        _dropAutofill();
        _isAlreadyRegistered = false;
        _suggestedOpNumber = null;
        _suggestedPatientName = null;
        if (_opAutoFilled) {
          _opController.clear();
          _opAutoFilled = false;
        }
      });
    }
  }

  /// Checks Google Sheets & local patient directory by matching Name + Phone (or OP Number), then autofills OP, Age & Address.
  Future<void> _handleCheckPatientPressed() async {
    final nameVal = _nameController.text.trim();
    final phoneVal = _phoneController.text.trim();
    final opVal = _opController.text.trim();
    final qDigits = phoneVal.replaceAll(RegExp(r'\D'), '');
    final q10 = qDigits.length >= 10 ? qDigits.substring(qDigits.length - 10) : '';
    final opOnlyLookup = opVal.length >= 3 && nameVal.isEmpty && qDigits.isEmpty;

    if (!opOnlyLookup && (nameVal.length < 2 || q10.length < 10)) {
      setState(() {
        _checkStatusSuccess = false;
        _checkStatusMessage = 'Please enter Full Name and a 10-digit Phone Number to check the patient.';
      });
      return;
    }

    setState(() {
      _isCheckingPatient = true;
      _checkStatusMessage = null;
    });

    try {
      Patient? matched;

      // 1. Query cloud search by phone or OP first for fresh sheet data
      final cloudQuery = q10.isNotEmpty ? q10 : opVal;
      final cloudResults = await ApiService.searchPatientsInCloudOrNull(cloudQuery);
      final offline = cloudResults == null;
      final cloudMatches = (cloudResults ?? <Patient>[]).where((p) =>
        opOnlyLookup
            ? ApiService.samePatientIdentity(p, opNumber: opVal)
            : ApiService.samePatientIdentity(p, name: nameVal, phone: phoneVal)
      ).toList();

      if (cloudMatches.isNotEmpty) {
        matched = cloudMatches.firstWhere(
          (p) => p.opNumber.trim().isNotEmpty,
          orElse: () => cloudMatches.first,
        );
      }

      // 2. Sync full sheet directory if not found yet (or to enrich missing OP/age/address)
      if (matched == null || matched.opNumber.trim().isEmpty || matched.age == 0 || matched.address.trim().isEmpty) {
        await widget.storage.syncWithCloud();
        final localMatches = widget.storage.patients.where((p) =>
          opOnlyLookup
              ? ApiService.samePatientIdentity(p, opNumber: opVal)
              : ApiService.samePatientIdentity(p, name: nameVal, phone: phoneVal)
        ).toList();
        if (localMatches.isNotEmpty) {
          final bestLocal = localMatches.firstWhere(
            (p) => p.opNumber.trim().isNotEmpty,
            orElse: () => localMatches.first,
          );
          if (matched == null) {
            matched = bestLocal;
          } else {
            matched = matched.copyWith(
              opNumber: matched.opNumber.trim().isNotEmpty ? matched.opNumber : bestLocal.opNumber,
              phone: matched.phone.isNotEmpty ? matched.phone : bestLocal.phone,
              email: matched.email.isNotEmpty ? matched.email : bestLocal.email,
              dob: matched.dob.isNotEmpty ? matched.dob : bestLocal.dob,
              age: matched.age > 0 ? matched.age : bestLocal.age,
              address: matched.address.trim().isNotEmpty ? matched.address : bestLocal.address,
              gender: matched.gender != 'Not Specified' ? matched.gender : bestLocal.gender,
              doctor: matched.doctor.isNotEmpty ? matched.doctor : bestLocal.doctor,
              medicalHistory:
                  ApiService.hasMedicalText(matched.medicalHistory) ? matched.medicalHistory : bestLocal.medicalHistory,
              drugAllergies:
                  ApiService.hasMedicalText(matched.drugAllergies) ? matched.drugAllergies : bestLocal.drugAllergies,
            );
          }
        }
      }

      if (!mounted) return;

      if (matched != null) {
        final op = matched.opNumber.trim();
        final filledParts = <String>[];
        setState(() {
          _isRevisit = true;
          _isAlreadyRegistered = true;
          _suggestedPatientName = matched!.name;
          _suggestedOpNumber = op.isNotEmpty ? op : null;
          if (_nameController.text.trim().isEmpty && matched.name.trim().isNotEmpty) {
            _nameController.text = matched.name.trim();
          }
          if (_phoneController.text.trim().isEmpty && matched.phone.trim().isNotEmpty) {
            _phoneController.text = matched.phone.trim();
          }
          if (op.isNotEmpty) {
            _opController.text = op;
            _opAutoFilled = true;
            filledParts.add('OP: $op');
          }
          if (matched.age > 0) {
            _autofill(_ageController, matched.age.toString());
            filledParts.add('Age: ${matched.age}');
          }
          if (matched.address.trim().isNotEmpty) {
            _autofill(_addressController, matched.address.trim());
            filledParts.add('Address');
          }
          _setGender(matched.gender);
          _fillMedical(matched);
          _checkStatusSuccess = true;
          _checkStatusMessage = filledParts.isNotEmpty
              ? 'Existing patient found (${matched.name})! Auto-filled ${filledParts.join(', ')}.'
              : 'Existing patient found (${matched.name}), but OP, Age, and Address are blank in sheet.';
        });
      } else {
        setState(() {
          _checkStatusSuccess = false;
          _checkStatusMessage = offline
              ? 'Could not reach the sheet, and this phone has no saved record of this patient. Try again when online.'
              : 'No existing patient found matching Name "$nameVal" & Phone "$phoneVal".';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _checkStatusSuccess = false;
          _checkStatusMessage = 'Could not reach sheet right now; checked local records.';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _isCheckingPatient = false);
      }
    }
  }

  void _onPhoneChanged(String val) {
    _checkExistingPatient();
  }

  void _onNameChanged(String val) {
    _checkExistingPatient();
  }

  void _populatePatientData(Patient existing) {
    String op = existing.opNumber.trim();
    if (op.isEmpty) {
      for (final p in widget.storage.patients) {
        if (p.opNumber.trim().isNotEmpty &&
            ApiService.samePatientIdentity(p, name: existing.name, phone: existing.phone)) {
          op = p.opNumber.trim();
          break;
        }
      }
    }
    setState(() {
      _isRevisit = true;
      _isAlreadyRegistered = true;
      _suggestedOpNumber = op.isNotEmpty ? op : null;
      _suggestedPatientName = existing.name;
      _nameController.text = existing.name;
      _phoneController.text = existing.phone;
      if (op.isNotEmpty) {
        _opController.text = op;
        _opAutoFilled = true;
      } else if (_opAutoFilled) {
        _opController.clear();
        _opAutoFilled = false;
      }
      _autofill(_ageController, existing.age > 0 ? existing.age.toString() : '');
      _autofill(_emailController, existing.email);
      _autofill(_addressController, existing.address);
      _gender = 'Male';
      _manualGenderController.clear();
      _setGender(existing.gender);
      final existingDoc = existing.doctor.isNotEmpty ? existing.doctor : kClinicDoctors[0];
      if (kClinicDoctors.contains(existingDoc)) {
        _doctor = existingDoc;
      } else {
        _doctor = 'Other (Type Manually)';
        _manualDoctorController.text = existingDoc;
      }
      if (existing.diseaseHistory.contains(' - ')) {
        final parts = existing.diseaseHistory.split(' - ');
        _autofill(_chiefComplaintController, parts[0].trim());
      } else {
        _chiefComplaintController.text = '';
      }
      _fillMedical(existing);
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Already registered patient recognized: ${existing.name} ($op)'),
        backgroundColor: AppTheme.primaryTeal,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  void _openPatientLookupModal() {
    final searchCtrl = TextEditingController();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final query = searchCtrl.text.trim().toLowerCase();
          final qDigits = query.replaceAll(RegExp(r'\D'), '');

          final matched = widget.storage.patients.where((p) {
            if (query.isEmpty) return true;
            final pDigits = p.phone.replaceAll(RegExp(r'\D'), '');
            return p.name.toLowerCase().contains(query) ||
                p.phone.contains(query) ||
                (qDigits.length >= 3 && pDigits.contains(qDigits)) ||
                p.opNumber.toLowerCase().contains(query) ||
                p.doctor.toLowerCase().contains(query);
          }).toList();

          return Padding(
            padding: EdgeInsets.only(
              top: 20,
              left: 20,
              right: 20,
              bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
            ),
            child: SizedBox(
              height: MediaQuery.of(ctx).size.height * 0.65,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Select Patient for Revisit',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Color(0xFF0F172A)),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: searchCtrl,
                    autofocus: true,
                    decoration: InputDecoration(
                      hintText: 'Search by Name, Phone, or OP #...',
                      prefixIcon: const Icon(Icons.search, size: 20),
                      suffixIcon: searchCtrl.text.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear, size: 18),
                              onPressed: () {
                                searchCtrl.clear();
                                setModalState(() {});
                              },
                            )
                          : null,
                    ),
                    onChanged: (_) => setModalState(() {}),
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: matched.isEmpty
                        ? const Center(child: Text('No matching registered patients found.'))
                        : ListView.separated(
                            itemCount: matched.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 8),
                            itemBuilder: (context, idx) {
                              final p = matched[idx];
                              return ListTile(
                                leading: CircleAvatar(
                                  backgroundColor: AppTheme.primarySubtle,
                                  child: Text(
                                    p.name.isNotEmpty ? p.name[0].toUpperCase() : 'P',
                                    style: const TextStyle(fontWeight: FontWeight.w700, color: AppTheme.primaryDark),
                                  ),
                                ),
                                title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF0F172A))),
                                subtitle: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('${p.opNumber} • ${p.phone}', style: const TextStyle(fontSize: 12, color: Color(0xFF475569))),
                                    if (p.doctor.isNotEmpty) ...[
                                      const SizedBox(height: 4),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFE0F2FE),
                                          borderRadius: BorderRadius.circular(6),
                                          border: Border.all(color: const Color(0xFF7DD3FC)),
                                        ),
                                        child: Text(
                                          '🩺 ${p.doctor}',
                                          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFF0369A1)),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                  side: const BorderSide(color: Color(0xFFE2E8F0)),
                                ),
                                onTap: () {
                                  Navigator.pop(ctx);
                                  _populatePatientData(p);
                                },
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _submitForm({bool patientDetailsOnly = false}) async {
    _requireAssessmentValidation = !patientDetailsOnly && widget.storage.hasDoctorAccess;
    if (!_formKey.currentState!.validate()) return;

    final isPatientOnly = patientDetailsOnly || !widget.storage.hasDoctorAccess;
    setState(() => _isSubmitting = true);

    final now = DateTime.now();
    final selectedDateStr = _dateController.text.trim().isNotEmpty
        ? _dateController.text.trim()
        : DateFormat('yyyy-MM-dd').format(_selectedDate);
    var visitId = 'VIS-${DateFormat('yyyyMMdd').format(now)}-${1000 + (now.millisecondsSinceEpoch % 9000)}';

    final qDigits = _phoneController.text.replaceAll(RegExp(r'\D'), '');
    final q10 = qDigits.length >= 10 ? qDigits.substring(qDigits.length - 10) : '';

    // 1. Check returning patient identity by Phone + Name first
    final enteredOp = _opController.text.trim();
    final cleanInputName = _nameController.text.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    Patient existing = Patient(id: '', opNumber: '', name: '', phone: '', gender: '', doctor: '', registrationDate: '');
    if (q10.isNotEmpty) {
      final identityMatches = widget.storage.patients.where((p) {
        if (!_isRevisit && enteredOp.isNotEmpty && p.opNumber.trim().isNotEmpty &&
            ApiService.normalizeOpKey(p.opNumber) != ApiService.normalizeOpKey(enteredOp)) {
          final pCleanName = p.name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
          if (pCleanName != cleanInputName) return false;
        }
        return ApiService.samePatientIdentity(p, name: _nameController.text, phone: _phoneController.text);
      }).toList();
      if (identityMatches.isNotEmpty) {
        existing = identityMatches.firstWhere(
          (p) => p.opNumber.trim().isNotEmpty,
          orElse: () => identityMatches.first,
        );
      }
    }

    // 2. Enforce unique OP number per customer
    if (enteredOp.isNotEmpty) {
      final opKey = ApiService.normalizeOpKey(enteredOp);
      final opOwner = widget.storage.patients.firstWhere(
        (p) => p.opNumber.trim().isNotEmpty &&
            (p.opNumber.trim().toLowerCase() == enteredOp.toLowerCase() ||
                (opKey.isNotEmpty && ApiService.normalizeOpKey(p.opNumber) == opKey)),
        orElse: () => Patient(id: '', opNumber: '', name: '', phone: '', gender: '', doctor: '', registrationDate: ''),
      );
      if (opOwner.id.isNotEmpty) {
        final ownerName = opOwner.name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
        final samePerson = ApiService.samePatientIdentity(
              opOwner,
              name: _nameController.text,
              phone: _phoneController.text,
            ) ||
            // A returning patient may have a new phone number.
            (_isRevisit && ownerName == cleanInputName);
        if (!samePerson) {
          setState(() => _isSubmitting = false);
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('OP Number "$enteredOp" is already assigned to ${opOwner.name}. Please enter a unique OP Number or clear it to auto-assign.'),
                backgroundColor: Colors.red.shade700,
              ),
            );
          }
          return;
        }
        if (existing.id.isEmpty) {
          existing = opOwner;
        }
      }
    }

    // 3. Resolve fixed OP: keep existing permanent OP if established, else keep user-entered OP, else generate unique OP
    String opNumber = '';
    if (existing.id.isNotEmpty && existing.opNumber.trim().isNotEmpty) {
      _isRevisit = true;
      opNumber = existing.opNumber.trim();
    } else if (existing.id.isNotEmpty) {
      _isRevisit = true;
      opNumber = enteredOp;
    } else {
      opNumber = enteredOp;
    }

    if (opNumber.isEmpty) {
      final pfx = DateFormat('yyMM').format(now);
      final usedOps = widget.storage.patients
          .map((p) => p.opNumber.trim().toLowerCase())
          .where((o) => o.isNotEmpty)
          .toSet();
      int seq = 1000 + (now.millisecondsSinceEpoch % 9000);
      for (int attempt = 0; attempt < 50; attempt++) {
        final candidate = 'OP-$pfx-${seq + attempt}';
        if (!usedOps.contains(candidate.toLowerCase())) {
          opNumber = candidate;
          break;
        }
      }
      if (opNumber.isEmpty) {
        opNumber = 'OP-$pfx-${now.millisecondsSinceEpoch % 100000}';
      }
    }
    _opController.text = opNumber;

    final patientId = existing.id.isNotEmpty
        ? existing.id
        : (opNumber.isNotEmpty
            ? 'PAT-$opNumber'
            : 'PAT-${DateFormat('ddHHmm').format(now)}');

    final effectiveDoctor = isPatientOnly
        ? (existing.id.isNotEmpty && existing.doctor.isNotEmpty ? existing.doctor : kClinicDoctors[0])
        : (_doctor == 'Other (Type Manually)'
            ? (_manualDoctorController.text.trim().isNotEmpty
                ? _manualDoctorController.text.trim()
                : 'Attending Doctor')
            : _doctor);

    var complaintVal = isPatientOnly ? '' : _chiefComplaintController.text.trim();

    // Already waiting for this doctor on this date: update that visit instead of adding a second card.
    final waitingVisit = widget.storage.findPendingVisit(
      Patient(
        id: '',
        opNumber: opNumber,
        name: _nameController.text.trim(),
        phone: ApiService.normalizePhone(_phoneController.text),
        gender: '',
        doctor: '',
        registrationDate: '',
      ),
      date: selectedDateStr,
      doctor: effectiveDoctor,
    );
    if (waitingVisit != null) {
      visitId = waitingVisit.visitId;
      if (complaintVal.isEmpty) complaintVal = waitingVisit.chiefComplaint;
    }

    final newVisit = VisitRecord(
      visitId: visitId,
      date: selectedDateStr,
      appointmentDate: selectedDateStr,
      timestamp: waitingVisit != null && waitingVisit.timestamp.isNotEmpty
          ? waitingVisit.timestamp
          : DateFormat('yyyy-MM-dd HH:mm:ss').format(now),
      doctor: effectiveDoctor,
      notes: complaintVal,
      chiefComplaint: complaintVal,
      treatment: '',
      invoiceId: '',
      status: 'Pending',
      amount: 0.0,
    );

    final effectiveGender = _gender == 'Other' && _manualGenderController.text.trim().isNotEmpty
        ? _manualGenderController.text.trim()
        : _gender;
    final effectiveMedHistory = isPatientOnly
        ? (existing.id.isNotEmpty ? existing.medicalHistory : '')
        : (_medicalHistory == 'No Significant Medical History'
            ? ''
            : (_medicalHistory == 'Other Condition (Enter Manually)'
                ? _manualMedicalHistoryController.text.trim()
                : _medicalHistory));
    final effectiveAllergies = isPatientOnly
        ? (existing.id.isNotEmpty ? existing.drugAllergies : '')
        : _drugAllergiesController.text.trim();

    final patient = Patient(
      id: patientId,
      opNumber: opNumber,
      name: _nameController.text.trim(),
      phone: ApiService.normalizePhone(_phoneController.text),
      email: _emailController.text.trim(),
      age: int.tryParse(_ageController.text.trim()) ?? 0,
      gender: effectiveGender,
      address: _addressController.text.trim(),
      doctor: effectiveDoctor,
      medicalHistory: effectiveMedHistory,
      drugAllergies: effectiveAllergies,
      diseaseHistory: complaintVal,
      registrationDate: selectedDateStr,
      totalVisits: 1,
      totalBilled: 0.0,
      visits: [newVisit],
    );

    // Save locally immediately for Doctor
    await widget.storage.savePatient(patient);

    // Sync online with Google Sheet (staff intake only, no invoice yet). It waits on this phone until it arrives.
    widget.storage
        .submitOrQueue(
      patient,
      null,
      action: 'patientRegistration',
      staffIntakeOnly: true,
      visitId: visitId,
      visitStatus: 'Pending',
      chiefComplaint: complaintVal,
    )
        .then((sent) {
      if (sent) widget.storage.syncWithCloud();
    });

    setState(() => _isSubmitting = false);

    if (!mounted) return;

    final savedName = patient.name;
    final savedOp = patient.opNumber;
    final wasRevisit = _isRevisit;
    String activeApptDate = selectedDateStr;
    bool updatingAppt = false;
    String? apptSavedNotice;

    // Reset Form for next patient
    _resetForm();

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          Future<void> applyPostSaveApptDate(DateTime dt) async {
            final newYmd = DateFormat('yyyy-MM-dd').format(dt);
            final prevYmd = activeApptDate;
            setDialogState(() {
              updatingAppt = true;
              apptSavedNotice = null;
            });
            await widget.storage.updatePatientAppointmentDate(
              patient: patient,
              visitId: visitId,
              previousDate: prevYmd,
              appointmentDate: newYmd,
            );
            if (!ctx.mounted) return;
            setDialogState(() {
              activeApptDate = newYmd;
              updatingAppt = false;
              apptSavedNotice = 'Appointment date updated to $newYmd for Doctor page.';
            });
          }

          final todayStr = DateFormat('yyyy-MM-dd').format(DateTime.now());
          final tomorrowStr = DateFormat('yyyy-MM-dd').format(DateTime.now().add(const Duration(days: 1)));

          return AlertDialog(
            scrollable: true,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: const BoxDecoration(
                    color: Color(0xFFECFDF5),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.check_circle, color: AppTheme.primaryTeal, size: 26),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    waitingVisit != null
                        ? 'Already Waiting – Visit Updated'
                        : wasRevisit ? 'Revisit Details Saved!' : 'Patient Details Saved!',
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Patient "$savedName" (OP: $savedOp) has been saved and queued for the Doctor.',
                  style: const TextStyle(fontSize: 13.5, color: Color(0xFF334155), height: 1.4),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF3C7),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFFDE68A)),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.medical_services_outlined, size: 18, color: Color(0xFFB45309)),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Status: Pending Doctor Treatment & Invoice',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF92400E)),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF0FDFA),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFF99F6E4)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.event_available_rounded, size: 17, color: Color(0xFF0F766E)),
                          const SizedBox(width: 6),
                          const Expanded(
                            child: Text(
                              'Appointment Date (Important)',
                              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: Color(0xFF0F766E)),
                            ),
                          ),
                          if (updatingAppt)
                            const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.primaryTeal),
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Scheduled for Doctor Page: $activeApptDate',
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF0F172A)),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        activeApptDate.compareTo(todayStr) > 0
                            ? '✓ Connected to Schedule page (future date).'
                            : 'Today\'s visit is on Doctor queue only (Schedule connects future dates).',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: activeApptDate.compareTo(todayStr) > 0 ? const Color(0xFF047857) : const Color(0xFF475569),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          ChoiceChip(
                            label: Text(
                              'Today',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: activeApptDate == todayStr ? Colors.white : const Color(0xFF0F172A),
                              ),
                            ),
                            selected: activeApptDate == todayStr,
                            backgroundColor: Colors.white,
                            selectedColor: AppTheme.primaryTeal,
                            checkmarkColor: Colors.white,
                            side: BorderSide(color: activeApptDate == todayStr ? AppTheme.primaryDark : const Color(0xFF94A3B8)),
                            onSelected: updatingAppt ? null : (_) => applyPostSaveApptDate(DateTime.now()),
                          ),
                          ChoiceChip(
                            label: Text(
                              'Tomorrow',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: activeApptDate == tomorrowStr ? Colors.white : const Color(0xFF0F172A),
                              ),
                            ),
                            selected: activeApptDate == tomorrowStr,
                            backgroundColor: Colors.white,
                            selectedColor: AppTheme.primaryTeal,
                            checkmarkColor: Colors.white,
                            side: BorderSide(color: activeApptDate == tomorrowStr ? AppTheme.primaryDark : const Color(0xFF94A3B8)),
                            onSelected: updatingAppt
                                ? null
                                : (_) => applyPostSaveApptDate(DateTime.now().add(const Duration(days: 1))),
                          ),
                          OutlinedButton.icon(
                            onPressed: updatingAppt
                                ? null
                                : () async {
                                    DateTime init = DateTime.now();
                                    try {
                                      init = DateTime.parse(activeApptDate);
                                    } catch (_) {}
                                    final picked = await showDatePicker(
                                      context: ctx,
                                      initialDate: init,
                                      firstDate: DateTime(2000),
                                      lastDate: DateTime(2100),
                                      helpText: 'CHANGE APPOINTMENT DATE',
                                    );
                                    if (picked != null) {
                                      await applyPostSaveApptDate(picked);
                                    }
                                  },
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              minimumSize: const Size(0, 34),
                            ),
                            icon: const Icon(Icons.edit_calendar_outlined, size: 15),
                            label: const Text('Change Date', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                          ),
                        ],
                      ),
                      if (apptSavedNotice != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          apptSavedNotice!,
                          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFF047857)),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            actions: [
              if (widget.onNavigateToDoctor != null)
                TextButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    widget.onNavigateToDoctor!();
                  },
                  icon: const Icon(Icons.medical_information_outlined, size: 18),
                  label: const Text('Doctor Page'),
                ),
              ElevatedButton(
                onPressed: () => Navigator.pop(ctx),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.primaryTeal,
                  foregroundColor: Colors.white,
                ),
                child: const Text('Register Next Patient'),
              ),
            ],
          );
        },
      ),
    );
  }

  void _resetForm() {
    _formKey.currentState?.reset();
    _isRevisit = false;
    _isAlreadyRegistered = false;
    _opAutoFilled = false;
    _manualOpMode = false;
    _isCheckingPatient = false;
    _checkStatusMessage = null;
    _checkStatusSuccess = false;
    _suggestedOpNumber = null;
    _suggestedPatientName = null;
    _selectedDate = DateTime.now();
    _dateController.text = DateFormat('yyyy-MM-dd').format(_selectedDate);
    _nameController.clear();
    _phoneController.clear();
    _opController.clear();
    _ageController.clear();
    _emailController.clear();
    _addressController.clear();
    _chiefComplaintController.clear();
    _drugAllergiesController.clear();
    _autoFilled.clear();
    _gender = 'Male';
    _manualGenderController.clear();
    _doctor = kClinicDoctors[0];
    _manualDoctorController.clear();
    _medicalHistory = 'No Significant Medical History';
    _manualMedicalHistoryController.clear();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.storage,
      builder: (context, _) {
        final hasDoctorAccess = widget.storage.hasDoctorAccess;
        return Scaffold(
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header Card
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF0F766E), Color(0xFF0D9488)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: AppTheme.primaryTeal.withValues(alpha: 0.25),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.18),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.person_add_alt_1_rounded, color: Colors.white, size: 28),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _isRevisit ? 'Patient Revisit & Consultation' : 'New Patient Registration',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            hasDoctorAccess
                                ? 'Patient details & medical/clinical assessment'
                                : 'Staff intake: patient details only (Doctor handles clinical assessment)',
                            style: const TextStyle(color: Colors.white70, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),

              // Revisit Toggle
              Container(
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(12),
                ),
                padding: const EdgeInsets.all(4),
                child: Row(
                  children: [
                    Expanded(
                      child: GestureDetector(
                        onTap: () => setState(() {
                          if (_isRevisit) _dropAutofill();
                          _isRevisit = false;
                          _isAlreadyRegistered = false;
                          _suggestedOpNumber = null;
                          _suggestedPatientName = null;
                          if (_opAutoFilled) {
                            _opAutoFilled = false;
                            _opController.clear();
                          }
                        }),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          decoration: BoxDecoration(
                            color: !_isRevisit ? Colors.white : Colors.transparent,
                            borderRadius: BorderRadius.circular(10),
                            boxShadow: !_isRevisit
                                ? [BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 4)]
                                : [],
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            '✨ New Patient',
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                              color: !_isRevisit ? AppTheme.primaryTeal : const Color(0xFF64748B),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: GestureDetector(
                        onTap: () => setState(() => _isRevisit = true),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          decoration: BoxDecoration(
                            color: _isRevisit ? Colors.white : Colors.transparent,
                            borderRadius: BorderRadius.circular(10),
                            boxShadow: _isRevisit
                                ? [BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 4)]
                                : [],
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            '🔄 Revisit Consultation',
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                              color: _isRevisit ? AppTheme.primaryTeal : const Color(0xFF64748B),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),

              if (_isRevisit) ...[
                OutlinedButton.icon(
                  onPressed: _openPatientLookupModal,
                  icon: const Icon(Icons.person_search_rounded, color: AppTheme.primaryTeal),
                  label: const Text(
                    'Search & Select Returning Patient',
                    style: TextStyle(color: AppTheme.primaryTeal, fontWeight: FontWeight.w700),
                  ),
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: AppTheme.primaryTeal, width: 1.5),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
                const SizedBox(height: 18),
              ],

              // Section 1: Demographics
              _sectionTitle('1. Patient Demographics & Contact'),
              const SizedBox(height: 10),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      if (_isAlreadyRegistered && (_suggestedOpNumber?.isNotEmpty ?? false)) ...[
                        Container(
                          margin: const EdgeInsets.only(bottom: 16),
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF0FDF4),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: const Color(0xFF10B981), width: 1.5),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFF10B981).withValues(alpha: 0.1),
                                blurRadius: 6,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Padding(
                                padding: EdgeInsets.only(top: 2),
                                child: Icon(Icons.verified_user_rounded, color: Color(0xFF0F766E), size: 24),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'Already Registered Patient Detected',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFF065F46),
                                        fontSize: 13,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    RichText(
                                      text: TextSpan(
                                        style: const TextStyle(color: Color(0xFF047857), fontSize: 12),
                                        children: [
                                          TextSpan(
                                            text: _suggestedPatientName != null && _suggestedPatientName!.isNotEmpty
                                                ? 'Patient "$_suggestedPatientName" is already registered. Suggested OP: '
                                                : 'Patient is already registered. Suggested OP: ',
                                          ),
                                          TextSpan(
                                            text: _suggestedOpNumber!,
                                            style: const TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF0F766E)),
                                          ),
                                          const TextSpan(text: ' (Auto-filled)'),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF0F766E),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  _suggestedOpNumber!,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF0FDFA),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFF5EEAD4)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(Icons.event_available_rounded, size: 18, color: Color(0xFF0F766E)),
                                const SizedBox(width: 6),
                                const Expanded(
                                  child: Text(
                                    'Appointment Date *',
                                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: Color(0xFF0F766E)),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF0F766E),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: const Text(
                                    'IMPORTANT',
                                    style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w800),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              children: [
                                ChoiceChip(
                                  label: Text(
                                    'Today',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: _dateController.text == DateFormat('yyyy-MM-dd').format(DateTime.now())
                                          ? Colors.white
                                          : const Color(0xFF0F172A),
                                    ),
                                  ),
                                  selected: _dateController.text == DateFormat('yyyy-MM-dd').format(DateTime.now()),
                                  backgroundColor: Colors.white,
                                  selectedColor: AppTheme.primaryTeal,
                                  checkmarkColor: Colors.white,
                                  side: BorderSide(
                                    color: _dateController.text == DateFormat('yyyy-MM-dd').format(DateTime.now())
                                        ? AppTheme.primaryDark
                                        : const Color(0xFF94A3B8),
                                  ),
                                  onSelected: (_) => _setAppointmentDateOffset(0),
                                ),
                                ChoiceChip(
                                  label: Text(
                                    'Tomorrow',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: _dateController.text ==
                                              DateFormat('yyyy-MM-dd').format(DateTime.now().add(const Duration(days: 1)))
                                          ? Colors.white
                                          : const Color(0xFF0F172A),
                                    ),
                                  ),
                                  selected: _dateController.text ==
                                      DateFormat('yyyy-MM-dd').format(DateTime.now().add(const Duration(days: 1))),
                                  backgroundColor: Colors.white,
                                  selectedColor: AppTheme.primaryTeal,
                                  checkmarkColor: Colors.white,
                                  side: BorderSide(
                                    color: _dateController.text ==
                                            DateFormat('yyyy-MM-dd').format(DateTime.now().add(const Duration(days: 1)))
                                        ? AppTheme.primaryDark
                                        : const Color(0xFF94A3B8),
                                  ),
                                  onSelected: (_) => _setAppointmentDateOffset(1),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            TextFormField(
                              controller: _dateController,
                              readOnly: true,
                              decoration: InputDecoration(
                                labelText: 'Appointment Date *',
                                filled: true,
                                fillColor: Colors.white,
                                prefixIcon: const Icon(Icons.calendar_today_outlined, size: 20),
                                suffixIcon: IconButton(
                                  icon: const Icon(Icons.edit_calendar_rounded, color: AppTheme.primaryTeal),
                                  onPressed: _selectRegistrationDate,
                                ),
                              ),
                              validator: (v) => (v == null || v.trim().isEmpty) ? 'Please select Appointment Date' : null,
                              onTap: _selectRegistrationDate,
                            ),
                            const SizedBox(height: 6),
                            Text(
                              _dateController.text.compareTo(DateFormat('yyyy-MM-dd').format(DateTime.now())) > 0
                                  ? '✓ Future date (> today): Appears on Doctor page AND connects to Schedule page.'
                                  : 'Patient card appears on Doctor page for this date. Future dates (tomorrow onwards) also connect to Schedule page.',
                              style: const TextStyle(fontSize: 11.5, color: Color(0xFF0F766E), fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _phoneController,
                        keyboardType: TextInputType.phone,
                        decoration: const InputDecoration(
                          labelText: 'Mobile Phone Number *',
                          prefixIcon: Icon(Icons.phone_android, size: 20),
                          hintText: 'Enter 10-digit phone number',
                        ),
                        validator: (v) => ApiService.normalizePhone(v ?? '').isEmpty ? ApiService.phoneError : null,
                        autovalidateMode: AutovalidateMode.onUnfocus,
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp(r'[\d+\s().-]')),
                          LengthLimitingTextInputFormatter(18),
                        ],
                        onChanged: _onPhoneChanged,
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _nameController,
                        decoration: const InputDecoration(
                          labelText: 'Patient Full Name *',
                          prefixIcon: Icon(Icons.person_outline, size: 20),
                          hintText: 'Enter patient full name',
                        ),
                        validator: (v) => (v == null || v.trim().isEmpty) ? 'Enter patient name' : null,
                        onChanged: _onNameChanged,
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: _isCheckingPatient ? null : _handleCheckPatientPressed,
                          icon: _isCheckingPatient
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.person_search, size: 19),
                          label: Text(
                            _isCheckingPatient ? 'Checking Sheet...' : 'Check the Patient',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFF0F766E),
                            side: const BorderSide(color: Color(0xFF0F766E), width: 1.3),
                            backgroundColor: const Color(0xFFF0FDFA),
                            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                        ),
                      ),
                      if (_checkStatusMessage != null) ...[
                        const SizedBox(height: 8),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: _checkStatusSuccess ? const Color(0xFFECFDF5) : const Color(0xFFFFFBEB),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: _checkStatusSuccess ? const Color(0xFF10B981) : const Color(0xFFF59E0B),
                            ),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                _checkStatusSuccess ? Icons.check_circle_outline : Icons.info_outline,
                                size: 17,
                                color: _checkStatusSuccess ? const Color(0xFF047857) : const Color(0xFFB45309),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _checkStatusMessage!,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: _checkStatusSuccess ? const Color(0xFF065F46) : const Color(0xFF92400E),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 14),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final ageField = TextFormField(
                            controller: _ageController,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Age (Years)',
                              prefixIcon: Icon(Icons.cake_outlined, size: 20),
                              hintText: '35',
                            ),
                          );
                          final genderField = DropdownButtonFormField<String>(
                            initialValue: _gender,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Gender',
                              prefixIcon: Icon(Icons.wc_outlined, size: 20),
                            ),
                            items: const [
                              DropdownMenuItem(value: 'Male', child: Text('Male', overflow: TextOverflow.ellipsis)),
                              DropdownMenuItem(value: 'Female', child: Text('Female', overflow: TextOverflow.ellipsis)),
                              DropdownMenuItem(value: 'Other', child: Text('Other (Enter Manually)', overflow: TextOverflow.ellipsis)),
                            ],
                            onChanged: (v) => setState(() => _gender = v ?? 'Male'),
                          );
                          if (constraints.maxWidth < 320) {
                            return Column(
                              children: [
                                ageField,
                                const SizedBox(height: 12),
                                genderField,
                              ],
                            );
                          }
                          return Row(
                            children: [
                              Expanded(child: ageField),
                              const SizedBox(width: 12),
                              Expanded(child: genderField),
                            ],
                          );
                        },
                      ),
                      if (_gender == 'Other') ...[
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _manualGenderController,
                          decoration: const InputDecoration(
                            labelText: 'Specify Gender Manually (Optional)',
                            prefixIcon: Icon(Icons.wc_outlined, size: 20),
                          ),
                        ),
                      ],
                      const SizedBox(height: 14),
                      if (!_isRevisit)
                        Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: _manualOpMode ? const Color(0xFFF0FDFA) : const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: _manualOpMode ? AppTheme.primaryTeal : const Color(0xFFE2E8F0),
                            ),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.edit_note_rounded, size: 18, color: AppTheme.primaryTeal),
                              const SizedBox(width: 8),
                              const Expanded(
                                child: Text(
                                  'Enter OP Number Manually',
                                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Color(0xFF0F172A)),
                                ),
                              ),
                              Switch.adaptive(
                                value: _manualOpMode,
                                activeTrackColor: AppTheme.primaryTeal,
                                onChanged: (val) {
                                  setState(() {
                                    _manualOpMode = val;
                                    if (val) {
                                      _opAutoFilled = false;
                                    }
                                  });
                                },
                              ),
                            ],
                          ),
                        ),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final opField = TextFormField(
                            controller: _opController,
                            readOnly: _isRevisit,
                            onChanged: (val) {
                              if (_isRevisit) return;
                              if (_opAutoFilled) {
                                setState(() => _opAutoFilled = false);
                              }
                              if (!_manualOpMode && val.trim().isNotEmpty) {
                                setState(() => _manualOpMode = true);
                              }
                            },
                            decoration: InputDecoration(
                              labelText: _isRevisit
                                  ? 'Fixed OP Number (Locked)'
                                  : (_manualOpMode ? 'Manual OP Number' : 'OP / Record Number'),
                              prefixIcon: const Icon(Icons.tag, size: 20),
                              suffixIcon: _isRevisit
                                  ? const Icon(Icons.lock_outline, size: 16, color: Color(0xFF0F766E))
                                  : null,
                              filled: _isRevisit,
                              fillColor: _isRevisit ? const Color(0xFFF1F5F9) : null,
                              hintText: _isRevisit
                                  ? 'Select patient to fill OP'
                                  : (_manualOpMode ? 'Enter custom OP (e.g. OP-101)' : 'Enter OP or leave blank to auto-assign'),
                              helperText: _isRevisit
                                  ? (_opController.text.trim().isNotEmpty
                                      ? 'Fixed OP Number (locked on Revisit)'
                                      : 'Search & select patient to auto-fill fixed OP')
                                  : (_manualOpMode
                                      ? 'Manual OP will be saved & fixed for this patient'
                                      : 'Unlocked — enter OP or leave blank to auto-assign'),
                              helperMaxLines: 2,
                              helperStyle: const TextStyle(
                                color: Color(0xFF0F766E),
                                fontWeight: FontWeight.w600,
                                fontSize: 11,
                              ),
                            ),
                          );
                          final emailField = TextFormField(
                            controller: _emailController,
                            keyboardType: TextInputType.emailAddress,
                            decoration: const InputDecoration(
                              labelText: 'Email (Optional)',
                              prefixIcon: Icon(Icons.email_outlined, size: 20),
                              hintText: 'patient@email.com',
                            ),
                          );
                          if (constraints.maxWidth < 460) {
                            return Column(
                              children: [
                                opField,
                                const SizedBox(height: 12),
                                emailField,
                              ],
                            );
                          }
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: opField),
                              const SizedBox(width: 12),
                              Expanded(child: emailField),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _addressController,
                        maxLines: 2,
                        decoration: const InputDecoration(
                          labelText: 'Residential Address',
                          prefixIcon: Icon(Icons.location_on_outlined, size: 20),
                          hintText: 'City, Street / Landmark',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),

              if (!hasDoctorAccess) ...[
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF0FDFA),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFF99F6E4)),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.person_outline_rounded, color: AppTheme.primaryDark, size: 20),
                      SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Staff Intake: Save patient details here. Medical & Clinical Assessment, treatments & billing are handled by the Doctor.',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppTheme.primaryDark),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
              ],

              // Save Patient Button (Before Medical & Clinical Assessment)
              ElevatedButton.icon(
                onPressed: _isSubmitting ? null : () => _submitForm(patientDetailsOnly: true),
                icon: _isSubmitting
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                    : const Icon(Icons.save_rounded, size: 20),
                label: Text(
                  _isSubmitting
                      ? 'Saving...'
                      : (hasDoctorAccess
                          ? (_isRevisit ? 'Save Revisit Patient' : 'Save Patient')
                          : (_isRevisit ? 'Save Revisit Details' : 'Save Patient Details')),
                ),
                style: ElevatedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                ),
              ),

              if (hasDoctorAccess) ...[
                const SizedBox(height: 22),

                // Section 2: Clinical Information (Doctor Only)
                _sectionTitle('2. Medical & Clinical Assessment'),
                const SizedBox(height: 10),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      children: [
                        DropdownButtonFormField<String>(
                          initialValue: _doctor,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Attending Doctor *',
                            prefixIcon: Icon(Icons.medical_services_outlined, size: 20),
                          ),
                          items: kClinicDoctors.map((d) => DropdownMenuItem(value: d, child: Text(d, overflow: TextOverflow.ellipsis))).toList(),
                          onChanged: (v) => setState(() => _doctor = v ?? kClinicDoctors[0]),
                        ),
                        if (_doctor == 'Other (Type Manually)') ...[
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _manualDoctorController,
                            decoration: const InputDecoration(
                              labelText: 'Type Doctor Name Manually *',
                              prefixIcon: Icon(Icons.person_add_alt_outlined, size: 20),
                              hintText: 'e.g. Dr. Jeswin Jose BDS',
                            ),
                            validator: (v) => (_requireAssessmentValidation && (v == null || v.trim().isEmpty)) ? 'Enter doctor name' : null,
                          ),
                        ],
                        const SizedBox(height: 14),
                        DropdownButtonFormField<String>(
                          initialValue: _medicalHistory,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Systemic Medical Condition',
                            prefixIcon: Icon(Icons.favorite_border, size: 20),
                          ),
                          items: _medicalHistoryOptions.map((m) => DropdownMenuItem(value: m, child: Text(m, overflow: TextOverflow.ellipsis))).toList(),
                          onChanged: (v) => setState(() => _medicalHistory = v ?? 'No Significant Medical History'),
                        ),
                        if (_medicalHistory == 'Other Condition (Enter Manually)') ...[
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _manualMedicalHistoryController,
                            decoration: const InputDecoration(
                              labelText: 'Type Medical Condition Manually',
                              prefixIcon: Icon(Icons.edit_note_outlined, size: 20),
                            ),
                          ),
                        ],
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _drugAllergiesController,
                          decoration: const InputDecoration(
                            labelText: 'Drug Allergies (e.g. Penicillin, NSAIDs)',
                            prefixIcon: Icon(Icons.warning_amber_rounded, size: 20),
                            hintText: 'Enter allergies (if any)',
                          ),
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _chiefComplaintController,
                          maxLines: 2,
                          decoration: const InputDecoration(
                            labelText: 'Chief Complaint',
                            prefixIcon: Icon(Icons.edit_note_outlined, size: 20),
                            hintText: 'Enter chief complaint (e.g. Toothache, Cavity, Bleeding gums)',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF0FDFA),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFF99F6E4)),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.medical_services_outlined, color: AppTheme.primaryDark, size: 20),
                      SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Doctor Assessment: Save Medical & Clinical Assessment here, or enter treatments, billing & generate invoice on the Doctor page.',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppTheme.primaryDark),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // Action Button (Doctor Save with Assessment)
                ElevatedButton.icon(
                  onPressed: _isSubmitting ? null : () => _submitForm(patientDetailsOnly: false),
                  icon: _isSubmitting
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                      : const Icon(Icons.save_rounded, size: 20),
                  label: Text(
                    _isSubmitting
                        ? 'Saving...'
                        : (_isRevisit ? 'Save Revisit & Assessment' : 'Save Patient & Assessment'),
                  ),
                  style: ElevatedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                  ),
                ),
              ],
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
      },
    );
  }

  Widget _sectionTitle(String title) {
    return Text(
      title,
      style: const TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w700,
        color: Color(0xFF334155),
        letterSpacing: -0.2,
      ),
    );
  }
}
