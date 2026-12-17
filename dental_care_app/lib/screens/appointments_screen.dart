import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:share_plus/share_plus.dart';
import '../models/appointment.dart';
import '../models/patient.dart';
import '../services/storage_service.dart';
import '../services/api_service.dart';
import '../theme/app_theme.dart';
import '../widgets/empty_state_view.dart';
import '../constants/treatments.dart';

class AppointmentsScreen extends StatefulWidget {
  final StorageService storage;

  /// When set, the booking form opens right away for this patient.
  final Patient? bookFor;

  const AppointmentsScreen({super.key, required this.storage, this.bookFor});

  @override
  State<AppointmentsScreen> createState() => _AppointmentsScreenState();
}

class _AppointmentsScreenState extends State<AppointmentsScreen> with SingleTickerProviderStateMixin {
  late TabController _tabController;
  DateTime _selectedDate = DateTime.now();
  final _searchController = TextEditingController();
  bool _showSearch = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 5, vsync: this);
    if (widget.storage.patients.isEmpty) {
      widget.storage.syncWithCloud();
    }
    final bookFor = widget.bookFor;
    if (bookFor != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openBookAppointmentModal(bookFor);
      });
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _tabController.dispose();
    super.dispose();
  }

  String _getPatientOp(Appointment apt) {
    if (apt.opNumber.isNotEmpty) return apt.opNumber;
    // Phone and name must both match: family members share a phone, and two patients can share a name.
    for (final p in widget.storage.patients) {
      if (p.opNumber.isNotEmpty && ApiService.samePatientIdentity(p, name: apt.patientName, phone: apt.phone)) {
        return p.opNumber;
      }
    }
    return '';
  }

  Future<void> _sendWhatsAppReminder(Appointment apt) async {
    String cleanPhone = apt.phone.replaceAll(RegExp(r'\D'), '');
    if (cleanPhone.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No phone number for ${apt.patientName}')),
      );
      return;
    }

    if (cleanPhone.length == 10) {
      cleanPhone = '91$cleanPhone';
    } else if (cleanPhone.length == 11 && cleanPhone.startsWith('0')) {
      cleanPhone = '91${cleanPhone.substring(1)}';
    }

    String dateFormatted = apt.date;
    try {
      final parsed = DateTime.parse(apt.date);
      dateFormatted = DateFormat('EEE, dd MMM yyyy').format(parsed);
    } catch (_) {}

    final op = _getPatientOp(apt);
    final opLine = op.isNotEmpty ? '📋 *OP No:* $op\n' : '';

    final message = 'Hello ${apt.patientName},\n\n'
        'This is a friendly reminder from *Manjaly Multi Speciality Dental Care* regarding your upcoming dental appointment:\n\n'
        '📅 *Date:* $dateFormatted\n'
        '⏰ *Time:* ${apt.timeSlot}\n'
        '👨‍⚕️ *Doctor:* ${apt.doctor.isNotEmpty ? apt.doctor : "Attending Doctor"}\n'
        '🩺 *Treatment:* ${apt.reason.isNotEmpty ? apt.reason : "Consultation"}\n'
        '$opLine'
        '📍 *Location:* Near MJ Supermarket, Valakkavu, Mulayam P.O, Thrissur, Kerala-680751\n\n'
        'Please let us know at least 2 hours in advance if you need to reschedule. Thank you!';

    final uri = Uri.parse('https://wa.me/$cleanPhone?text=${Uri.encodeComponent(message)}');
    try {
      final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!launched) {
        await launchUrl(uri, mode: LaunchMode.platformDefault);
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not open WhatsApp for ${apt.patientName}: $e')),
      );
    }
  }

  Future<void> _shareAllTomorrowAppointmentsOnWhatsApp(List<Appointment> tomorrowList, DateTime tomorrowDate) async {
    if (tomorrowList.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No appointments scheduled for tomorrow to share.')),
      );
      return;
    }

    final dateFormatted = DateFormat('EEEE, dd MMM yyyy').format(tomorrowDate);
    final buffer = StringBuffer();
    buffer.writeln('🏥 *MANJALY MULTI SPECIALITY DENTAL CARE*');
    buffer.writeln('📍 Near MJ Supermarket, Valakkavu Mulayam p.o, Thrissur, Kerala-680751');
    buffer.writeln('📞 Mobile: 6238497517, 9072467117');
    buffer.writeln('━━━━━━━━━━━━━━━━━━━━━━━━');
    buffer.writeln('📅 *TOMORROW\'S APPOINTMENTS SCHEDULE*');
    buffer.writeln('📆 *Date:* $dateFormatted');
    buffer.writeln('👥 *Total Appointments:* ${tomorrowList.length}');
    buffer.writeln('━━━━━━━━━━━━━━━━━━━━━━━━\n');

    for (int i = 0; i < tomorrowList.length; i++) {
      final apt = tomorrowList[i];
      final op = _getPatientOp(apt);
      final opLine = op.isNotEmpty ? ' (OP: $op)' : '';
      buffer.writeln('${i + 1}. 👤 *${apt.patientName}*$opLine');
      buffer.writeln('   ⏰ Time: ${apt.timeSlot}');
      buffer.writeln('   👨‍⚕️ Doctor: ${apt.doctor.isNotEmpty ? apt.doctor : "Attending Doctor"}');
      if (apt.reason.isNotEmpty) buffer.writeln('   🩺 Treatment: ${apt.reason}');
      if (apt.phone.isNotEmpty) buffer.writeln('   📞 Phone: ${apt.phone}');
      buffer.writeln('');
    }
    buffer.writeln('━━━━━━━━━━━━━━━━━━━━━━━━');
    buffer.writeln('✨ *Manjaly Multi Speciality Dental Care*');

    final text = buffer.toString();
    final uri = Uri.parse('https://api.whatsapp.com/send?text=${Uri.encodeComponent(text)}');
    try {
      final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!launched) {
        await launchUrl(uri, mode: LaunchMode.platformDefault);
      }
    } catch (_) {
      try {
        await Share.share(text, subject: 'Tomorrow\'s Appointments Schedule - $dateFormatted');
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not open WhatsApp: $e')),
        );
      }
    }
  }

  void _openSendAllTomorrowModal(List<Appointment> tomorrowList, DateTime tomorrowDate) {
    if (tomorrowList.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No appointments scheduled for tomorrow.')),
      );
      return;
    }

    final dateFormatted = DateFormat('EEEE, dd MMM yyyy').format(tomorrowDate);
    final sentSet = <String>{};

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final nextIndex = tomorrowList.indexWhere((a) => !sentSet.contains(a.id));
          final allDone = nextIndex == -1;
          final nextApt = allDone ? null : tomorrowList[nextIndex];

          return Padding(
            padding: EdgeInsets.only(
              top: 20,
              left: 20,
              right: 20,
              bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
            ),
            child: SizedBox(
              height: MediaQuery.of(ctx).size.height * 0.75,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: const Color(0xFFDCFCE7),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(Icons.send_rounded, color: Color(0xFF16A34A), size: 20),
                          ),
                          const SizedBox(width: 10),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                "Tomorrow's Appointment Reminders",
                                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Color(0xFF0F172A)),
                              ),
                              Text(
                                '$dateFormatted • ${tomorrowList.length} patients',
                                style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                              ),
                            ],
                          ),
                        ],
                      ),
                      IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // Progress & Quick Send button
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF0FDF4),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFF86EFAC)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Progress: ${sentSet.length} of ${tomorrowList.length} Sent',
                              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: Color(0xFF166534)),
                            ),
                            Text(
                              '${((sentSet.length / tomorrowList.length) * 100).toInt()}%',
                              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: Color(0xFF166534)),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: tomorrowList.isNotEmpty ? sentSet.length / tomorrowList.length : 0,
                            backgroundColor: const Color(0xFFDCFCE7),
                            color: const Color(0xFF16A34A),
                            minHeight: 6,
                          ),
                        ),
                        const SizedBox(height: 10),
                        ElevatedButton.icon(
                          onPressed: allDone
                              ? null
                              : () async {
                                  final target = nextApt!;
                                  setSheetState(() => sentSet.add(target.id));
                                  await _sendWhatsAppReminder(target);
                                },
                          icon: Icon(allDone ? Icons.check_circle : Icons.chat, size: 18),
                          label: Text(
                            allDone
                                ? 'All Tomorrow\'s Reminders Sent ✓'
                                : 'Send Next (${sentSet.length + 1}/${tomorrowList.length}): ${nextApt?.patientName ?? ""}',
                            overflow: TextOverflow.ellipsis,
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: allDone ? const Color(0xFF94A3B8) : const Color(0xFF16A34A),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 14),
                  const Text(
                    'Patient Reminders List',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF475569)),
                  ),
                  const SizedBox(height: 8),

                  Expanded(
                    child: ListView.separated(
                      itemCount: tomorrowList.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (context, idx) {
                        final apt = tomorrowList[idx];
                        final isSent = sentSet.contains(apt.id);
                        final op = _getPatientOp(apt);

                        return Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          decoration: BoxDecoration(
                            color: isSent ? const Color(0xFFF8FAFC) : Colors.white,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: isSent ? const Color(0xFFE2E8F0) : const Color(0xFFCBD5E1),
                            ),
                          ),
                          child: Row(
                            children: [
                              CircleAvatar(
                                radius: 16,
                                backgroundColor: isSent ? const Color(0xFFDCFCE7) : AppTheme.primarySubtle,
                                child: Icon(
                                  isSent ? Icons.check : Icons.person_outline,
                                  size: 16,
                                  color: isSent ? const Color(0xFF16A34A) : AppTheme.primaryDark,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            apt.patientName,
                                            style: TextStyle(
                                              fontWeight: FontWeight.w700,
                                              fontSize: 13,
                                              color: isSent ? const Color(0xFF64748B) : const Color(0xFF0F172A),
                                              decoration: isSent ? TextDecoration.lineThrough : null,
                                            ),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        if (op.isNotEmpty) ...[
                                          const SizedBox(width: 6),
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                            decoration: BoxDecoration(
                                              color: AppTheme.primarySubtle,
                                              borderRadius: BorderRadius.circular(4),
                                            ),
                                            child: Text(
                                              op,
                                              style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w700, color: AppTheme.primaryDark),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${apt.timeSlot} • ${apt.phone} • ${apt.reason}',
                                      style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              ElevatedButton.icon(
                                onPressed: () async {
                                  setSheetState(() => sentSet.add(apt.id));
                                  await _sendWhatsAppReminder(apt);
                                },
                                icon: Icon(
                                  isSent ? Icons.done_all : Icons.chat,
                                  size: 14,
                                  color: Colors.white,
                                ),
                                label: Text(
                                  isSent ? 'Sent' : 'Send',
                                  style: const TextStyle(fontSize: 11, color: Colors.white),
                                ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: isSent ? const Color(0xFF64748B) : const Color(0xFF25D366),
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                  minimumSize: Size.zero,
                                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                ),
                              ),
                            ],
                          ),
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

  void _callPatient(String phone) async {
    final cleanPhone = phone.replaceAll(RegExp(r'[^0-9+]'), '');
    if (cleanPhone.isEmpty) return;
    final uri = Uri(scheme: 'tel', path: cleanPhone);
    try {
      final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!launched) {
        await launchUrl(uri);
      }
    } catch (_) {
      try {
        await launchUrl(uri);
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Cannot launch call for $phone')),
        );
      }
    }
  }

  Future<void> _syncAppointmentToDeviceCalendar(Appointment apt) async {
    try {
      DateTime startDate = DateTime.tryParse(apt.date) ?? DateTime.now();
      int startHour = 10;
      int startMinute = 0;

      final timeStr = apt.timeSlot.trim().toUpperCase();
      final isPM = timeStr.contains('PM');
      final isAM = timeStr.contains('AM');
      final digitsOnly = timeStr.replaceAll(RegExp(r'[^0-9:]'), '');
      final timeParts = digitsOnly.split(':');
      if (timeParts.isNotEmpty) {
        startHour = int.tryParse(timeParts[0]) ?? 10;
        if (timeParts.length > 1) {
          startMinute = int.tryParse(timeParts[1]) ?? 0;
        }
        if (isPM && startHour < 12) startHour += 12;
        if (isAM && startHour == 12) startHour = 0;
      }

      final startDateTime = DateTime(
        startDate.year,
        startDate.month,
        startDate.day,
        startHour,
        startMinute,
      );
      final endDateTime = startDateTime.add(const Duration(minutes: 30));

      final dateDigits = DateFormat('yyyyMMdd').format(startDateTime);
      final startTimeDigits = DateFormat('HHmmss').format(startDateTime);
      final endTimeDigits = DateFormat('HHmmss').format(endDateTime);
      final datesParam = '${dateDigits}T$startTimeDigits/${dateDigits}T$endTimeDigits';

      final title = 'Dental Appointment: ${apt.patientName}${apt.doctor.isNotEmpty ? ' (${apt.doctor})' : ''}';
      final details = 'Patient: ${apt.patientName}\n'
          'Phone: ${apt.phone}\n'
          'Doctor: ${apt.doctor}\n'
          'Treatment: ${apt.reason}\n'
          'Notes: ${apt.notes.isNotEmpty ? apt.notes : "None"}\n'
          'Clinic: Manjaly Multi Speciality Dental Care';
      const location = 'Manjaly Multi Speciality Dental Care';

      final calUri = Uri.parse(
        'https://calendar.google.com/calendar/render?action=TEMPLATE'
        '&text=${Uri.encodeComponent(title)}'
        '&dates=$datesParam'
        '&details=${Uri.encodeComponent(details)}'
        '&location=${Uri.encodeComponent(location)}',
      );

      final launched = await launchUrl(calUri, mode: LaunchMode.externalApplication);
      if (!launched) {
        await launchUrl(calUri, mode: LaunchMode.platformDefault);
      }
    } catch (e) {
      debugPrint('Device calendar sync launch error: $e');
    }
  }

  void _openTreatmentSelectSheet(BuildContext parentCtx, void Function(String) onSelect) {
    final searchCtrl = TextEditingController();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final query = searchCtrl.text.trim().toLowerCase();
          final filtered = kDentalTreatments.where((t) {
            if (query.isEmpty) return true;
            return t.toLowerCase().contains(query);
          }).toList();

          return Padding(
            padding: EdgeInsets.only(
              top: 20,
              left: 20,
              right: 20,
              bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
            ),
            child: SizedBox(
              height: MediaQuery.of(ctx).size.height * 0.7,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Select Treatment for Appointment',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Color(0xFF0F172A)),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: searchCtrl,
                    autofocus: true,
                    decoration: InputDecoration(
                      hintText: 'Search from ${kDentalTreatments.length} treatments...',
                      prefixIcon: const Icon(Icons.search, size: 20),
                      suffixIcon: searchCtrl.text.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear, size: 18),
                              onPressed: () {
                                searchCtrl.clear();
                                setSheetState(() {});
                              },
                            )
                          : null,
                    ),
                    onChanged: (_) => setSheetState(() {}),
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: filtered.isEmpty
                        ? const Center(child: Text('No treatments matched your search.'))
                        : ListView.separated(
                            itemCount: filtered.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 6),
                            itemBuilder: (context, idx) {
                              final treatment = filtered[idx];

                              return ListTile(
                                leading: Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: const BoxDecoration(
                                    color: AppTheme.primarySubtle,
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(
                                    Icons.healing_outlined,
                                    size: 16,
                                    color: AppTheme.primaryDark,
                                  ),
                                ),
                                title: Text(
                                  treatment,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF0F172A),
                                    fontSize: 13,
                                  ),
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                  side: const BorderSide(color: Color(0xFFE2E8F0)),
                                ),
                                onTap: () {
                                  Navigator.pop(ctx);
                                  onSelect(treatment);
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

  void _openBookAppointmentModal([Patient? patient]) {
    final nameCtrl = TextEditingController(text: patient?.name ?? '');
    final phoneCtrl = TextEditingController(text: patient?.phone ?? '');
    final opCtrl = TextEditingController(text: patient?.opNumber.trim() ?? '');
    final reasonCtrl = TextEditingController(text: 'CONSULTATION');
    final notesCtrl = TextEditingController();
    DateTime date = DateTime.now();
    String timeSlot = '10:00';
    String doctor = kClinicDoctors.contains(patient?.doctor) ? patient!.doctor : kClinicDoctors[0];
    String? formError;
    bool saving = false;
    final manualDoctorCtrl = TextEditingController();
    bool syncPhoneCalendar = true;

    Patient? selectedPatient = patient;
    List<Patient> nameSuggestions = [];
    List<Patient> phoneSuggestions = [];

    // The OP number belongs to the chosen patient, so it goes when another name or phone is typed.
    void dropSelection() {
      if (opCtrl.text.trim() == selectedPatient?.opNumber.trim()) opCtrl.clear();
      selectedPatient = null;
    }

    const timeSlots = _timeSlots;
    final manualTimeSlotCtrl = TextEditingController();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          void selectPatient(Patient p) {
            nameCtrl.text = p.name;
            phoneCtrl.text = p.phone;
            opCtrl.text = p.opNumber.trim();
            if (p.doctor.isNotEmpty) {
              final docMatch = kClinicDoctors.firstWhere(
                (d) => d.toLowerCase().contains(p.doctor.toLowerCase()) || p.doctor.toLowerCase().contains(d.toLowerCase()),
                orElse: () => '',
              );
              if (docMatch.isNotEmpty) {
                doctor = docMatch;
              }
            }
            selectedPatient = p;
            nameSuggestions = [];
            phoneSuggestions = [];
            setModalState(() {});
          }

          void onNameChanged(String val) {
            final q = val.trim().toLowerCase();
            if (q.isEmpty) {
              setModalState(() {
                nameSuggestions = [];
                if (selectedPatient != null) dropSelection();
              });
              return;
            }
            final matches = widget.storage.patients.where((p) {
              final pName = p.name.trim().toLowerCase();
              final pPhone = p.phone.replaceAll(RegExp(r'\D'), '');
              return pName.contains(q) ||
                  ApiService.matchesOpQuery(p.opNumber, q) ||
                  (q.length >= 3 && pPhone.contains(q));
            }).take(5).toList();

            setModalState(() {
              nameSuggestions = matches;
              phoneSuggestions = [];
              if (selectedPatient != null && selectedPatient!.name.trim().toLowerCase() != q) dropSelection();
            });
          }

          void onPhoneChanged(String val) {
            final qDigits = val.replaceAll(RegExp(r'\D'), '');
            if (qDigits.length < 2) {
              setModalState(() {
                phoneSuggestions = [];
                if (selectedPatient != null && selectedPatient!.phone.replaceAll(RegExp(r'\D'), '') != qDigits) {
                  dropSelection();
                }
              });
              return;
            }
            final matches = widget.storage.patients.where((p) {
              final pDigits = p.phone.replaceAll(RegExp(r'\D'), '');
              return pDigits.contains(qDigits);
            }).take(5).toList();

            setModalState(() {
              phoneSuggestions = matches;
              nameSuggestions = [];
              if (selectedPatient != null && selectedPatient!.phone.replaceAll(RegExp(r'\D'), '') != qDigits) {
                dropSelection();
              }
            });
          }

          Widget buildSuggestionCard(List<Patient> list) {
            if (list.isEmpty) return const SizedBox.shrink();
            return Container(
              margin: const EdgeInsets.only(top: 4, bottom: 8),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppTheme.primaryTeal.withValues(alpha: 0.35)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.06),
                    blurRadius: 8,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: const BoxDecoration(
                      color: AppTheme.primarySubtle,
                      borderRadius: BorderRadius.vertical(top: Radius.circular(9)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.people_outline, size: 14, color: AppTheme.primaryDark),
                        const SizedBox(width: 6),
                        Text(
                          'Registered Patients (${list.length})',
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppTheme.primaryDark),
                        ),
                        const Spacer(),
                        const Text(
                          'Tap to select',
                          style: TextStyle(fontSize: 10, color: Color(0xFF64748B), fontStyle: FontStyle.italic),
                        ),
                      ],
                    ),
                  ),
                  ...list.map((p) {
                    final op = p.opNumber;
                    return InkWell(
                      onTap: () => selectPatient(p),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: const BoxDecoration(
                          border: Border(bottom: BorderSide(color: Color(0xFFF1F5F9))),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    p.name,
                                    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: Color(0xFF0F172A)),
                                  ),
                                  const SizedBox(height: 2),
                                  Row(
                                    children: [
                                      const Icon(Icons.phone, size: 11, color: Color(0xFF475569)),
                                      const SizedBox(width: 4),
                                      Text(
                                        p.phone,
                                        style: const TextStyle(fontSize: 11, color: Color(0xFF475569), fontWeight: FontWeight.w600),
                                      ),
                                    ],
                                  ),
                                  if (p.doctor.isNotEmpty) ...[
                                    const SizedBox(height: 4),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFE0F2FE),
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(color: const Color(0xFF7DD3FC)),
                                      ),
                                      child: Text(
                                        '🩺 ${p.doctor}',
                                        style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Color(0xFF0369A1)),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            if (op.isNotEmpty)
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: AppTheme.primarySubtle,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  op,
                                  style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AppTheme.primaryDark),
                                ),
                              ),
                          ],
                        ),
                      ),
                    );
                  }),
                ],
              ),
            );
          }

          return Padding(
            padding: EdgeInsets.only(
              top: 20,
              left: 20,
              right: 20,
              bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Book New Appointment',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Color(0xFF0F172A)),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: nameCtrl,
                    decoration: InputDecoration(
                      labelText: 'Patient Name *',
                      hintText: 'Type to search registered patients...',
                      prefixIcon: const Icon(Icons.person_outline),
                      suffixIcon: nameCtrl.text.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear, size: 18),
                              onPressed: () {
                                nameCtrl.clear();
                                onNameChanged('');
                              },
                            )
                          : null,
                    ),
                    onChanged: onNameChanged,
                  ),
                  if (nameSuggestions.isNotEmpty) buildSuggestionCard(nameSuggestions),
                  const SizedBox(height: 12),
                  TextField(
                    controller: phoneCtrl,
                    keyboardType: TextInputType.phone,
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[\d+\s().-]')),
                      LengthLimitingTextInputFormatter(18),
                    ],
                    decoration: InputDecoration(
                      labelText: 'Phone Number *',
                      hintText: 'Type to suggest by phone...',
                      prefixIcon: const Icon(Icons.phone_outlined),
                      suffixIcon: phoneCtrl.text.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear, size: 18),
                              onPressed: () {
                                phoneCtrl.clear();
                                onPhoneChanged('');
                              },
                            )
                          : null,
                    ),
                    onChanged: onPhoneChanged,
                  ),
                  if (phoneSuggestions.isNotEmpty) buildSuggestionCard(phoneSuggestions),
                  const SizedBox(height: 12),
                  TextField(
                    controller: opCtrl,
                    decoration: const InputDecoration(
                      labelText: 'OP Number (Optional)',
                      hintText: 'e.g. OP-2603-0001 or 105',
                      prefixIcon: Icon(Icons.badge_outlined),
                    ),
                  ),
                  if (selectedPatient != null) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: const Color(0xFFECFDF5),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFF34D399)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.check_circle_outline, size: 16, color: Color(0xFF059669)),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Registered Patient: ${selectedPatient!.name} (${selectedPatient!.opNumber.isNotEmpty ? selectedPatient!.opNumber : "Registered"})',
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF065F46)),
                            ),
                          ),
                          InkWell(
                            onTap: () {
                              setModalState(dropSelection);
                            },
                            child: const Icon(Icons.close, size: 16, color: Color(0xFF065F46)),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: doctor,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Attending Doctor', prefixIcon: Icon(Icons.medical_services_outlined)),
                    items: kClinicDoctors.map((d) => DropdownMenuItem(value: d, child: Text(d, overflow: TextOverflow.ellipsis))).toList(),
                    onChanged: (v) => setModalState(() => doctor = v ?? kClinicDoctors[0]),
                  ),
                  if (doctor == 'Other (Type Manually)') ...[
                    const SizedBox(height: 12),
                    TextField(
                      controller: manualDoctorCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Type Doctor Name Manually *',
                        prefixIcon: Icon(Icons.person_add_alt_outlined),
                        hintText: 'e.g. Dr. Jeswin Jose BDS',
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          onTap: () async {
                            final picked = await showDatePicker(
                              context: context,
                              initialDate: date,
                              firstDate: DateTime.now(),
                              lastDate: DateTime.now().add(const Duration(days: 365)),
                            );
                            if (picked != null) setModalState(() => date = picked);
                          },
                          child: InputDecorator(
                            decoration: const InputDecoration(labelText: 'Date', prefixIcon: Icon(Icons.calendar_today_outlined)),
                            child: Text(DateFormat('yyyy-MM-dd').format(date)),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: timeSlot,
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'Time Slot', prefixIcon: Icon(Icons.access_time)),
                          items: timeSlots.map((t) => DropdownMenuItem(value: t, child: Text(t, overflow: TextOverflow.ellipsis))).toList(),
                          onChanged: (v) => setModalState(() => timeSlot = v ?? timeSlots[0]),
                        ),
                      ),
                    ],
                  ),
                  if (timeSlot == 'Other (Enter Manually)') ...[
                    const SizedBox(height: 12),
                    TextField(
                      controller: manualTimeSlotCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Enter Time Slot Manually (24-hour, e.g. 15:15)',
                        prefixIcon: Icon(Icons.edit_outlined),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Treatment / Procedure',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF475569)),
                      ),
                      InkWell(
                        onTap: () => _openTreatmentSelectSheet(ctx, (t) {
                          setModalState(() => reasonCtrl.text = t);
                        }),
                        child: const Text(
                          'Browse All 58 Treatments →',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppTheme.primaryTeal),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        'CONSULTATION',
                        'SCALING',
                        'RCT',
                        'COMPOSITE',
                        'CROWN PFM',
                        'POST & CORE',
                        'NORMAL EXTRACTION',
                        'CLEAR ALIGNERS',
                        'OTHER / ANY OPTION',
                      ].map((t) {
                        final isSel = reasonCtrl.text == t;
                        return Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ActionChip(
                            label: Text(
                              t,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: isSel ? Colors.white : const Color(0xFF0F172A),
                              ),
                            ),
                            backgroundColor: isSel ? AppTheme.primaryTeal : Colors.white,
                            side: BorderSide(color: isSel ? AppTheme.primaryDark : const Color(0xFF94A3B8)),
                            onPressed: () => setModalState(() => reasonCtrl.text = t),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: reasonCtrl,
                    decoration: InputDecoration(
                      labelText: 'Treatment / Reason *',
                      prefixIcon: const Icon(Icons.healing_outlined),
                      suffixIcon: IconButton(
                        icon: const Icon(Icons.list_alt_rounded, color: AppTheme.primaryTeal),
                        tooltip: 'Select treatment',
                        onPressed: () => _openTreatmentSelectSheet(ctx, (t) {
                          setModalState(() => reasonCtrl.text = t);
                        }),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: notesCtrl,
                    decoration: const InputDecoration(labelText: 'Notes (Optional)', prefixIcon: Icon(Icons.notes_outlined)),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: syncPhoneCalendar ? const Color(0xFFF0FDF4) : const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: syncPhoneCalendar ? const Color(0xFF86EFAC) : const Color(0xFFE2E8F0),
                      ),
                    ),
                    child: InkWell(
                      onTap: () => setModalState(() => syncPhoneCalendar = !syncPhoneCalendar),
                      child: Row(
                        children: [
                          Icon(
                            Icons.calendar_month_rounded,
                            size: 22,
                            color: syncPhoneCalendar ? const Color(0xFF16A34A) : const Color(0xFF94A3B8),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Sync with Phone\'s Google Calendar',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: syncPhoneCalendar ? const Color(0xFF166534) : const Color(0xFF475569),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                const Text(
                                  'Syncs to this device\'s connected Google account with reminder push notifications.',
                                  style: TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                                ),
                              ],
                            ),
                          ),
                          Checkbox(
                            value: syncPhoneCalendar,
                            activeColor: const Color(0xFF16A34A),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                            onChanged: (v) => setModalState(() => syncPhoneCalendar = v ?? true),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (formError != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      formError!,
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFFB91C1C)),
                    ),
                  ],
                  const SizedBox(height: 18),
                  ElevatedButton(
                    onPressed: saving ? null : () async {
                      final manualTime = timeSlot == 'Other (Enter Manually)';
                      String? problem;
                      if (nameCtrl.text.trim().isEmpty) {
                        problem = 'Please enter the patient name.';
                      } else if (ApiService.normalizePhone(phoneCtrl.text).isEmpty) {
                        problem = ApiService.phoneError;
                      } else if (reasonCtrl.text.trim().isEmpty) {
                        problem = 'Please enter the treatment or reason.';
                      } else if (manualTime && !ApiService.isTimeSlot(manualTimeSlotCtrl.text)) {
                        problem = 'Please enter a valid time, for example 15:15.';
                      }
                      setModalState(() {
                        formError = problem;
                        saving = problem == null;
                      });
                      if (problem != null) return;

                      final effectiveDoctor = doctor == 'Other (Type Manually)'
                          ? (manualDoctorCtrl.text.trim().isNotEmpty
                              ? manualDoctorCtrl.text.trim()
                              : 'Attending Doctor')
                          : doctor;

                      final effectiveTimeSlot =
                          ApiService.normalizeTimeSlot(manualTime ? manualTimeSlotCtrl.text : timeSlot);

                      final apt = Appointment(
                        id: 'APT-LOCAL-${DateTime.now().microsecondsSinceEpoch}',
                        patientName: nameCtrl.text.trim(),
                        phone: ApiService.normalizePhone(phoneCtrl.text),
                        doctor: effectiveDoctor,
                        date: DateFormat('yyyy-MM-dd').format(date),
                        timeSlot: effectiveTimeSlot,
                        reason: reasonCtrl.text.trim(),
                        notes: notesCtrl.text.trim(),
                        status: 'Upcoming',
                        opNumber: opCtrl.text.trim(),
                      );

                      final booked = widget.storage.findExistingBooking(apt);
                      if (booked != null) {
                        setModalState(() {
                          saving = false;
                          formError = '${apt.patientName} already has an appointment with this doctor on ${apt.date} at '
                              '${booked.timeSlot}. Use Reschedule to change it.';
                        });
                        return;
                      }

                      await widget.storage.saveAppointment(apt);

                      if (syncPhoneCalendar) {
                        _syncAppointmentToDeviceCalendar(apt);
                      }

                      if (!ctx.mounted) return;
                      Navigator.pop(ctx);
                      if (!mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            syncPhoneCalendar
                                ? '✓ Appointment booked for ${apt.patientName}. Save it in the calendar that opens.'
                                : '✓ Appointment booked for ${apt.patientName}!',
                          ),
                          backgroundColor: AppTheme.primaryTeal,
                          action: SnackBarAction(
                            label: 'Open Calendar',
                            textColor: Colors.white,
                            onPressed: () => _syncAppointmentToDeviceCalendar(apt),
                          ),
                        ),
                      );
                    },
                    child: const Text('Confirm Appointment & Sync'),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }


  void _openRescheduleDialog(Appointment apt) {
    final today = DateUtils.dateOnly(DateTime.now());
    final booked = DateTime.tryParse(apt.date) ?? today;
    // The picker cannot open on a past day, which an overdue appointment has.
    DateTime date = booked.isBefore(today) ? today : booked;
    String timeSlot = apt.timeSlot;
    String? timeError;
    final notesCtrl = TextEditingController(text: apt.notes);
    bool syncPhoneCalendar = true;

    const timeSlots = _timeSlots;
    final manualTimeSlotCtrl = TextEditingController(
      text: timeSlots.contains(timeSlot) ? '' : timeSlot,
    );
    if (!timeSlots.contains(timeSlot)) {
      timeSlot = 'Other (Enter Manually)';
    }

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('Reschedule: ${apt.patientName}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                InkWell(
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: date,
                      firstDate: today,
                      lastDate: DateTime(today.year + 1, today.month, today.day).isBefore(date)
                          ? date
                          : DateTime(today.year + 1, today.month, today.day),
                    );
                    if (picked != null) setDialogState(() => date = picked);
                  },
                  child: InputDecorator(
                    decoration: const InputDecoration(labelText: 'New Date', prefixIcon: Icon(Icons.calendar_today)),
                    child: Text(DateFormat('yyyy-MM-dd').format(date)),
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: timeSlots.contains(timeSlot) ? timeSlot : timeSlots[0],
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'New Time Slot', prefixIcon: Icon(Icons.access_time)),
                  items: timeSlots.map((t) => DropdownMenuItem(value: t, child: Text(t, overflow: TextOverflow.ellipsis))).toList(),
                  onChanged: (v) => setDialogState(() => timeSlot = v ?? timeSlots[0]),
                ),
                if (timeSlot == 'Other (Enter Manually)') ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: manualTimeSlotCtrl,
                    decoration: InputDecoration(
                      errorText: timeError,
                      labelText: 'Enter New Time Slot Manually (24-hour, e.g. 15:15)',
                      prefixIcon: const Icon(Icons.edit_outlined),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                TextField(
                  controller: notesCtrl,
                  decoration: const InputDecoration(labelText: 'Reschedule Reason', prefixIcon: Icon(Icons.notes)),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: syncPhoneCalendar ? const Color(0xFFF0FDF4) : const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: syncPhoneCalendar ? const Color(0xFF86EFAC) : const Color(0xFFCBD5E1)),
                  ),
                  child: InkWell(
                    onTap: () => setDialogState(() => syncPhoneCalendar = !syncPhoneCalendar),
                    child: Row(
                      children: [
                        Icon(
                          Icons.calendar_month_rounded,
                          size: 18,
                          color: syncPhoneCalendar ? const Color(0xFF16A34A) : const Color(0xFF64748B),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Sync updated time to Phone\'s Calendar',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: syncPhoneCalendar ? const Color(0xFF166534) : const Color(0xFF475569),
                            ),
                          ),
                        ),
                        Checkbox(
                          value: syncPhoneCalendar,
                          activeColor: const Color(0xFF16A34A),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                          onChanged: (v) => setDialogState(() => syncPhoneCalendar = v ?? true),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () async {
                final dateStr = DateFormat('yyyy-MM-dd').format(date);
                final typed = timeSlot == 'Other (Enter Manually)' ? manualTimeSlotCtrl.text : timeSlot;
                if (!ApiService.isTimeSlot(typed)) {
                  setDialogState(() => timeError = 'Enter a valid time, for example 15:15');
                  return;
                }
                final effectiveTimeSlot = ApiService.normalizeTimeSlot(typed);
                await widget.storage.rescheduleAppointment(
                  apt.id,
                  dateStr,
                  effectiveTimeSlot,
                  apt.doctor,
                  notesCtrl.text.trim(),
                );

                final updatedApt =
                    apt.copyWith(date: dateStr, timeSlot: effectiveTimeSlot, notes: notesCtrl.text.trim());

                if (syncPhoneCalendar) {
                  _syncAppointmentToDeviceCalendar(updatedApt);
                }

                if (!ctx.mounted) return;
                Navigator.pop(ctx);
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      syncPhoneCalendar
                          ? '✓ Rescheduled. Save the new time in the calendar that opens.'
                          : '✓ Appointment rescheduled successfully!',
                    ),
                    backgroundColor: AppTheme.primaryTeal,
                    action: SnackBarAction(
                      label: 'Open',
                      textColor: Colors.white,
                      onPressed: () => _syncAppointmentToDeviceCalendar(updatedApt),
                    ),
                  ),
                );
              },
              child: const Text('Save Changes'),
            ),
          ],
        ),
      ),
    );
  }

  static const _timeSlots = [
    '09:30', '10:00', '10:30', '11:00', '11:30', '14:00', '14:30', '16:00', '17:30',
    'Other (Enter Manually)',
  ];

  Future<void> _cancelAppointment(Appointment apt) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cancel Appointment?'),
        content: Text('${apt.patientName}, ${apt.date} at ${apt.timeSlot}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFB91C1C), foregroundColor: Colors.white),
            child: const Text('Cancel Appointment'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await widget.storage.updateAppointmentStatus(apt.id, 'Cancelled');
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Appointment cancelled for ${apt.patientName}')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final todayStr = DateFormat('yyyy-MM-dd').format(DateTime.now());
    final tomorrow = DateTime.now().add(const Duration(days: 1));
    final tomorrowStr = DateFormat('yyyy-MM-dd').format(tomorrow);

    return AnimatedBuilder(
      animation: widget.storage,
      builder: (context, _) {
        final allApts = widget.storage.appointments;
        // Cancelled and completed appointments need no reminder; they stay visible under Date Filter and All.
        bool isOpen(Appointment a) => a.status != 'Cancelled' && a.status != 'Completed';
        final todayApts = allApts.where((a) => a.date == todayStr && a.status != 'Cancelled').toList();
        final tomorrowApts = allApts.where((a) => a.date == tomorrowStr && isOpen(a)).toList();
        final upcomingApts = allApts.where((a) {
          try {
            final dt = DateTime.parse(a.date);
            final today = DateTime.parse(todayStr);
            return dt.isAfter(today) && isOpen(a);
          } catch (_) {
            return false;
          }
        }).toList();

        final selectedDateStr = DateFormat('yyyy-MM-dd').format(_selectedDate);
        final datewiseApts = allApts.where((a) => a.date == selectedDateStr).toList();

        final query = _searchController.text.trim().toLowerCase();
        final qDigits = query.replaceAll(RegExp(r'\D'), '');

        bool matchesQuery(Appointment a) {
          if (query.isEmpty) return true;
          final aDigits = a.phone.replaceAll(RegExp(r'\D'), '');
          return a.patientName.toLowerCase().contains(query) ||
              a.phone.contains(query) ||
              ApiService.matchesOpQuery(_getPatientOp(a), query) ||
              (qDigits.length >= 3 && aDigits.contains(qDigits)) ||
              a.doctor.toLowerCase().contains(query) ||
              a.reason.toLowerCase().contains(query) ||
              a.status.toLowerCase().contains(query) ||
              a.notes.toLowerCase().contains(query);
        }

        final filteredToday = todayApts.where(matchesQuery).toList();
        final filteredTomorrow = tomorrowApts.where(matchesQuery).toList();
        final filteredUpcoming = upcomingApts.where(matchesQuery).toList();
        final filteredDatewise = datewiseApts.where(matchesQuery).toList();
        final filteredAll = allApts.where(matchesQuery).toList();

        return Scaffold(
          appBar: AppBar(
            title: _showSearch
                ? TextField(
                    controller: _searchController,
                    autofocus: true,
                    style: const TextStyle(color: Color(0xFF0F172A), fontSize: 16),
                    decoration: InputDecoration(
                      hintText: 'Search patient, doctor, reason...',
                      hintStyle: const TextStyle(color: Color(0xFF94A3B8)),
                      border: InputBorder.none,
                      suffixIcon: _searchController.text.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear, size: 18),
                              onPressed: () {
                                _searchController.clear();
                                setState(() {});
                              },
                            )
                          : null,
                    ),
                    onChanged: (_) => setState(() {}),
                  )
                : const Text('Appointments & Calendar'),
            actions: [
              IconButton(
                icon: Icon(_showSearch ? Icons.close : Icons.search),
                tooltip: _showSearch ? 'Close Search' : 'Search Appointments',
                onPressed: () {
                  setState(() {
                    _showSearch = !_showSearch;
                    if (!_showSearch) _searchController.clear();
                  });
                },
              ),
            ],
            bottom: TabBar(
              controller: _tabController,
              isScrollable: true,
              labelColor: AppTheme.primaryTeal,
              unselectedLabelColor: const Color(0xFF64748B),
              indicatorColor: AppTheme.primaryTeal,
              tabs: [
                Tab(text: 'Today (${filteredToday.length})'),
                Tab(text: 'Tomorrow (${filteredTomorrow.length})'),
                Tab(text: 'Upcoming (${filteredUpcoming.length})'),
                const Tab(text: 'Date Filter'),
                Tab(text: 'All (${filteredAll.length})'),
              ],
            ),
          ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () => _openBookAppointmentModal(),
            backgroundColor: AppTheme.primaryTeal,
            icon: const Icon(Icons.add, color: Colors.white),
            label: const Text('Book Appointment', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
          ),
          body: TabBarView(
            controller: _tabController,
            children: [
              // Tab 1: Today
              _buildAppointmentsList(
                filteredToday,
                query.isNotEmpty
                    ? 'No appointments today matched "$query".'
                    : 'No appointments scheduled for today.',
              ),

              // Tab 2: Tomorrow
              Column(
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    color: const Color(0xFFF0FDF4),
                    child: Wrap(
                      spacing: 12,
                      runSpacing: 10,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.wb_sunny_outlined, size: 16, color: Color(0xFF16A34A)),
                                const SizedBox(width: 6),
                                Text(
                                  DateFormat('EEEE, dd MMM yyyy').format(tomorrow),
                                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: Color(0xFF166534)),
                                ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${filteredTomorrow.length} appointment${filteredTomorrow.length == 1 ? "" : "s"} scheduled',
                              style: const TextStyle(fontSize: 11, color: Color(0xFF475569)),
                            ),
                          ],
                        ),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            ElevatedButton.icon(
                              onPressed: filteredTomorrow.isEmpty
                                  ? null
                                  : () => _shareAllTomorrowAppointmentsOnWhatsApp(filteredTomorrow, tomorrow),
                              icon: const Icon(Icons.share, size: 16),
                              label: const Text('Share All on WhatsApp', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF25D366),
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              ),
                            ),
                            ElevatedButton.icon(
                              onPressed: filteredTomorrow.isEmpty
                                  ? null
                                  : () => _openSendAllTomorrowModal(filteredTomorrow, tomorrow),
                              icon: const Icon(Icons.send_rounded, size: 16),
                              label: const Text('Send All to Patients', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF16A34A),
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1, color: Color(0xFFBBF7D0)),
                  Expanded(
                    child: _buildAppointmentsList(
                      filteredTomorrow,
                      query.isNotEmpty
                          ? 'No appointments tomorrow matched "$query".'
                          : 'No appointments scheduled for tomorrow.',
                    ),
                  ),
                ],
              ),

              // Tab 3: Upcoming
              _buildAppointmentsList(
                filteredUpcoming,
                query.isNotEmpty
                    ? 'No upcoming appointments matched "$query".'
                    : 'No upcoming appointments.',
              ),

              // Tab 4: Date Filter
              Column(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    color: Colors.white,
                    child: Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            onTap: () async {
                              final picked = await showDatePicker(
                                context: context,
                                initialDate: _selectedDate,
                                firstDate: DateTime(2020),
                                lastDate: DateTime(2100),
                              );
                              if (picked != null) setState(() => _selectedDate = picked);
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                              decoration: BoxDecoration(
                                border: Border.all(color: const Color(0xFFCBD5E1)),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.calendar_month, size: 20, color: AppTheme.primaryTeal),
                                  const SizedBox(width: 10),
                                  Text(
                                    DateFormat('EEE, dd MMM yyyy').format(_selectedDate),
                                    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          icon: const Icon(Icons.today, color: AppTheme.primaryTeal),
                          tooltip: 'Today',
                          onPressed: () => setState(() => _selectedDate = DateTime.now()),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1, color: Color(0xFFE2E8F0)),
                  Expanded(
                    child: _buildAppointmentsList(
                      filteredDatewise,
                      query.isNotEmpty
                          ? 'No appointments on ${DateFormat('dd MMM yyyy').format(_selectedDate)} matched "$query".'
                          : 'No appointments for ${DateFormat('dd MMM yyyy').format(_selectedDate)}.',
                    ),
                  ),
                ],
              ),

              // Tab 4: All
              _buildAppointmentsList(
                filteredAll,
                query.isNotEmpty
                    ? 'No appointments matched "$query".'
                    : 'No appointment history available.',
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildAppointmentsList(List<Appointment> list, String emptyMessage) {
    if (list.isEmpty) {
      return RefreshIndicator(
        onRefresh: () => widget.storage.syncWithCloud(),
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: SizedBox(
            height: 400,
            child: EmptyStateView(
              icon: Icons.event_available_outlined,
              title: 'No Appointments Found',
              message: emptyMessage,
              buttonText: 'Book New Appointment',
              onButtonPressed: () => _openBookAppointmentModal(),
            ),
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () => widget.storage.syncWithCloud(),
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        itemCount: list.length,
        separatorBuilder: (_, __) => const SizedBox(height: 12),
        itemBuilder: (context, index) {
        final apt = list[index];
        final isCompleted = apt.status == 'Completed';
        final isCancelled = apt.status == 'Cancelled';
        final opNum = _getPatientOp(apt);

        return Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Top row: Patient Name + OP Badge + Status Badge
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(
                              apt.patientName,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF0F172A),
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (opNum.isNotEmpty) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(
                                color: AppTheme.primarySubtle,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                opNum,
                                style: const TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: AppTheme.primaryDark,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: isCompleted
                            ? const Color(0xFFDCFCE7)
                            : isCancelled
                                ? const Color(0xFFFEE2E2)
                                : const Color(0xFFE0F2FE),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        apt.status.toUpperCase(),
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: isCompleted
                              ? const Color(0xFF166534)
                              : isCancelled
                                  ? const Color(0xFF991B1B)
                                  : const Color(0xFF0369A1),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),

                // Date & Time row
                Wrap(
                  spacing: 12,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.access_time_rounded, size: 16, color: AppTheme.primaryTeal),
                        const SizedBox(width: 6),
                        Text(
                          '${apt.date} at ${apt.timeSlot}',
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF334155)),
                        ),
                      ],
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.medical_services_outlined, size: 16, color: Color(0xFF64748B)),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            apt.doctor,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 8),

                // Reason Box
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.notes_rounded, size: 14, color: Color(0xFF94A3B8)),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          apt.reason.isNotEmpty ? apt.reason : 'Dental Consultation',
                          style: const TextStyle(fontSize: 12, color: Color(0xFF475569)),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // Action Bar
                Align(
                  alignment: Alignment.centerRight,
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 4,
                    runSpacing: 6,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.phone, size: 20, color: AppTheme.primaryTeal),
                        tooltip: 'Call Patient',
                        onPressed: () => _callPatient(apt.phone),
                      ),
                      IconButton(
                        icon: const Icon(Icons.chat, size: 20, color: Color(0xFF25D366)),
                        tooltip: 'Send WhatsApp Reminder',
                        onPressed: () => _sendWhatsAppReminder(apt),
                      ),
                      IconButton(
                        icon: const Icon(Icons.event_available_rounded, size: 20, color: Color(0xFF047857)),
                        tooltip: 'Sync with Phone\'s Google Calendar',
                        onPressed: () async {
                          await _syncAppointmentToDeviceCalendar(apt);
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('Syncing ${apt.patientName}\'s appointment to Phone Google Calendar...'),
                              action: SnackBarAction(
                                label: 'Open',
                                textColor: Colors.white,
                                onPressed: () => _syncAppointmentToDeviceCalendar(apt),
                              ),
                            ),
                          );
                        },
                      ),
                      if (!isCompleted && !isCancelled) ...[
                        OutlinedButton(
                          onPressed: () => _openRescheduleDialog(apt),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            textStyle: const TextStyle(fontSize: 12),
                          ),
                          child: const Text('Reschedule'),
                        ),
                        TextButton(
                          onPressed: () => _cancelAppointment(apt),
                          style: TextButton.styleFrom(
                            foregroundColor: const Color(0xFFB91C1C),
                            textStyle: const TextStyle(fontSize: 12),
                          ),
                          child: const Text('Cancel'),
                        ),
                        const SizedBox(width: 4),
                        ElevatedButton(
                          onPressed: () async {
                            await widget.storage.updateAppointmentStatus(apt.id, 'Completed');
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Marked as Completed')),
                            );
                          },
                          style: ElevatedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            textStyle: const TextStyle(fontSize: 12),
                          ),
                          child: const Text('Complete'),
                        ),
                      ],
                    ],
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
}
