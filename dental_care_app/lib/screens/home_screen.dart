import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/patient.dart';
import '../services/api_service.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';
import '../widgets/admin_password_dialog.dart';
import 'registration_screen.dart';
import 'doctor_screen.dart';
import 'appointments_screen.dart';
import 'patients_screen.dart';
import 'search_records_screen.dart';
import 'accounts_screen.dart';
import 'advance_balance_screen.dart';

class HomeScreen extends StatefulWidget {
  final StorageService storage;

  const HomeScreen({super.key, required this.storage});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _currentIndex = 0;
  Patient? _selectedPatientForRevisit;

  Patient? _bookFor;

  /// Opens a tab. A patient handed over from another page is used once, not again on the next visit to the tab.
  void _openTab(int index) {
    setState(() {
      if (index != 0 || _currentIndex != 0) _selectedPatientForRevisit = null;
      if (index != 2 || _currentIndex != 2) _bookFor = null;
      _currentIndex = index;
    });
  }

  void _onRevisitPatient(Patient patient) {
    setState(() {
      _selectedPatientForRevisit = patient;
      _currentIndex = 0;
    });
  }

  void _onBookAppointmentFromPatient(Patient patient) {
    setState(() {
      _bookFor = patient;
      _currentIndex = 2;
    });
  }

  void _handleSyncGoogleSheet(BuildContext context) async {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Row(
          children: [
            SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
            ),
            SizedBox(width: 12),
            Text('Syncing with GitHub Cloud & Google Sheet...'),
          ],
        ),
        duration: Duration(seconds: 2),
      ),
    );

    final success = await widget.storage.syncWithCloud();
    if (!context.mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          success
              ? '✓ Synced with GitHub Cloud & Google Sheet! (${widget.storage.patients.length} patients, ${widget.storage.appointments.length} appointments, ${widget.storage.invoices.length} invoices)'
              : 'Could not reach the Google Sheet. Showing the records saved on this phone.',
        ),
        backgroundColor: success ? AppTheme.primaryTeal : const Color(0xFF64748B),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  Future<void> _requestAdminSwitch(BuildContext context, {VoidCallback? onSuccess}) async {
    if (widget.storage.isAdmin) {
      onSuccess?.call();
      return;
    }
    final granted = await promptAdminPassword(context);
    if (granted) {
      await widget.storage.setUserRole('admin');
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('👑 Admin mode unlocked successfully'),
            backgroundColor: Color(0xFF0F766E),
            duration: Duration(seconds: 2),
          ),
        );
      }
      setState(() {});
      onSuccess?.call();
    }
  }

  void _showRoleSwitchDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.admin_panel_settings_rounded, color: AppTheme.primaryTeal),
            SizedBox(width: 10),
            Text('Select User Role', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Choose your clinic portal access level:',
              style: TextStyle(fontSize: 13, color: Color(0xFF64748B)),
            ),
            const SizedBox(height: 16),
            ListTile(
              tileColor: widget.storage.isDoctor ? AppTheme.primarySubtle : Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
                side: BorderSide(color: widget.storage.isDoctor ? AppTheme.primaryTeal : const Color(0xFFE2E8F0)),
              ),
              leading: const CircleAvatar(backgroundColor: Color(0xFFCCFBF1), child: Text('🩺')),
              title: const Text('All Doctors (No Password)', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
              subtitle: const Text('Full doctor & clinical access like Dr. Jeswin (except Accounts)', style: TextStyle(fontSize: 11)),
              trailing: widget.storage.isDoctor ? const Icon(Icons.check_circle, color: AppTheme.primaryTeal) : null,
              onTap: () {
                widget.storage.setUserRole('doctor');
                Navigator.pop(ctx);
                setState(() {});
              },
            ),
            const SizedBox(height: 10),
            ListTile(
              tileColor: widget.storage.isAdmin ? const Color(0xFFEFF6FF) : Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
                side: BorderSide(color: widget.storage.isAdmin ? const Color(0xFF1D4ED8) : const Color(0xFFE2E8F0)),
              ),
              leading: const CircleAvatar(backgroundColor: Color(0xFFEFF6FF), child: Text('👑')),
              title: const Text('Dr. Jeswin (Admin Password)', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
              subtitle: const Text('Full rights including Accounts & Revenue (Password Protected)', style: TextStyle(fontSize: 11)),
              trailing: widget.storage.isAdmin ? const Icon(Icons.check_circle, color: Color(0xFF1D4ED8)) : null,
              onTap: () async {
                Navigator.pop(ctx);
                if (!widget.storage.isAdmin) {
                  await _requestAdminSwitch(context);
                }
              },
            ),
            const SizedBox(height: 10),
            ListTile(
              tileColor: !widget.storage.hasDoctorAccess ? const Color(0xFFFEF3C7) : Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
                side: BorderSide(color: !widget.storage.hasDoctorAccess ? const Color(0xFFF59E0B) : const Color(0xFFE2E8F0)),
              ),
              leading: const CircleAvatar(backgroundColor: Color(0xFFFEF3C7), child: Text('👤')),
              title: const Text('Staff', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
              subtitle: const Text('Registration, Revisit & Appointments (Doctor & Accounts restricted)', style: TextStyle(fontSize: 11)),
              trailing: !widget.storage.hasDoctorAccess ? const Icon(Icons.check_circle, color: Color(0xFFB45309)) : null,
              onTap: () {
                widget.storage.setUserRole('staff');
                Navigator.pop(ctx);
                setState(() {});
              },
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
        ],
      ),
    );
  }

  Widget _buildStaffRestrictedView({
    required String title,
    required String description,
    String actionLabel = 'Unlock Dr. Jeswin (Password)',
    bool allowDoctorsWithoutPassword = false,
  }) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Card(
          elevation: 2,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: allowDoctorsWithoutPassword ? AppTheme.primarySubtle : const Color(0xFFFEF2F2),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    allowDoctorsWithoutPassword ? Icons.medical_services_rounded : Icons.lock_rounded,
                    size: 44,
                    color: allowDoctorsWithoutPassword ? AppTheme.primaryDark : const Color(0xFFDC2626),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  title,
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
                ),
                const SizedBox(height: 8),
                Text(
                  description,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 13, color: Color(0xFF64748B), height: 1.4),
                ),
                const SizedBox(height: 20),
                if (allowDoctorsWithoutPassword) ...[
                  ElevatedButton.icon(
                    icon: const Icon(Icons.medical_services_outlined, size: 18),
                    label: const Text('All Doctors (No Password)'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.primaryTeal,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    onPressed: () {
                      widget.storage.setUserRole('doctor');
                      setState(() {});
                    },
                  ),
                  const SizedBox(height: 10),
                ],
                ElevatedButton.icon(
                  icon: const Icon(Icons.admin_panel_settings_rounded, size: 18),
                  label: Text(actionLabel),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: allowDoctorsWithoutPassword ? const Color(0xFF1E3A8A) : AppTheme.primaryTeal,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: () => _requestAdminSwitch(context),
                ),
                const SizedBox(height: 10),
                TextButton(
                  onPressed: () => _openTab(0),
                  child: const Text('Return to Patient Registration'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.storage,
      builder: (context, _) {
        final isAdmin = widget.storage.isAdmin;
        final isDoctor = widget.storage.isDoctor;
        final canAccessDoctor = widget.storage.hasDoctorAccess;

        final screens = [
          RegistrationScreen(
            key: _selectedPatientForRevisit != null
                ? ValueKey('revisit_${_selectedPatientForRevisit!.id}_${_selectedPatientForRevisit!.opNumber}')
                : null,
            storage: widget.storage,
            initialPatient: _selectedPatientForRevisit,
            onNavigateToAppointments: () => _openTab(2),
            onNavigateToDoctor: () => _openTab(1),
          ),
          canAccessDoctor
              ? DoctorScreen(storage: widget.storage)
              : _buildStaffRestrictedView(
                  title: 'Doctor Mode Selection',
                  description:
                      'Enter as All Doctors (no password required) to treat patients and generate invoices, or unlock Dr. Jeswin with admin password.',
                  allowDoctorsWithoutPassword: true,
                ),
          AppointmentsScreen(storage: widget.storage, bookFor: _bookFor),
          PatientsScreen(
            storage: widget.storage,
            onBookAppointment: _onBookAppointmentFromPatient,
            onSelectPatientForRevisit: _onRevisitPatient,
          ),
          SearchRecordsScreen(
            storage: widget.storage,
            onBookAppointment: _onBookAppointmentFromPatient,
            onSelectPatientForRevisit: _onRevisitPatient,
          ),
          AccountsScreen(storage: widget.storage),
        ];

        // Phones have no room for the logo and the long status badge beside the clinic name.
        final isCompact = MediaQuery.sizeOf(context).width < 480;
        final syncOk = widget.storage.lastSyncOk;
        final (syncLabel, syncColor) = switch (syncOk) {
          true => ('Live', const Color(0xFF16A34A)),
          false => ('Offline', const Color(0xFFDC2626)),
          null => ('Syncing', const Color(0xFFD97706)),
        };

        return Scaffold(
          appBar: AppBar(
            titleSpacing: isCompact ? 0 : null,
            title: Row(
              children: [
                if (!isCompact) Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: AppTheme.primarySubtle,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.local_hospital_rounded, color: AppTheme.primaryTeal, size: 20),
                ),
                if (!isCompact) const SizedBox(width: 10),
                const Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Manjaly Dental',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF0F172A),
                          letterSpacing: -0.3,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        'Multi Speciality Dental Clinic',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w500, color: Color(0xFF64748B)),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            actions: [
              // Role Switcher Chip (Admin / Staff)
              GestureDetector(
                onTap: () => _showRoleSwitchDialog(context),
                child: Container(
                  padding: EdgeInsets.symmetric(horizontal: isCompact ? 6 : 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: isAdmin
                        ? const Color(0xFFEFF6FF)
                        : (isDoctor ? AppTheme.primarySubtle : const Color(0xFFFEF3C7)),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: isAdmin
                          ? const Color(0xFFBFDBFE)
                          : (isDoctor ? AppTheme.primaryLight : const Color(0xFFFDE68A)),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(isAdmin ? '👑' : (isDoctor ? '🩺' : '👤'), style: const TextStyle(fontSize: 12)),
                      const SizedBox(width: 4),
                      Text(
                        isAdmin ? 'Dr. Jeswin' : (isDoctor ? (isCompact ? 'Doctors' : 'All Doctors') : 'Staff'),
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: isAdmin
                              ? const Color(0xFF1D4ED8)
                              : (isDoctor ? AppTheme.primaryDark : const Color(0xFFB45309)),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (!isCompact) const SizedBox(width: 6),
              IconButton(
                visualDensity: isCompact ? VisualDensity.compact : null,
                icon: const Icon(Icons.account_balance_wallet_outlined, color: AppTheme.primaryTeal),
                tooltip: 'Advance & Balance Details',
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => AdvanceBalanceScreen(storage: widget.storage)),
                  );
                },
              ),
              IconButton(
                visualDensity: isCompact ? VisualDensity.compact : null,
                icon: const Icon(Icons.sync_rounded, color: AppTheme.primaryTeal),
                tooltip: 'Sync with GitHub Cloud & Google Sheet',
                onPressed: () => _handleSyncGoogleSheet(context),
              ),
              Container(
                margin: EdgeInsets.only(right: isCompact ? 10 : 14),
                padding: EdgeInsets.symmetric(horizontal: isCompact ? 5 : 8, vertical: isCompact ? 5 : 4),
                decoration: BoxDecoration(
                  color: syncColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: syncColor.withValues(alpha: 0.35)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: syncColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                    if (!isCompact || syncOk == false) ...[
                      const SizedBox(width: 5),
                      Text(
                        syncLabel,
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: syncColor),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          drawer: Drawer(
            backgroundColor: Colors.white,
            child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.fromLTRB(20, 50, 20, 20),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      colors: [Color(0xFF0F766E), Color(0xFF0D9488)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Icon(Icons.local_hospital_rounded, color: Colors.white, size: 28),
                          ),
                          const SizedBox(width: 12),
                          const Flexible(
                            child: Text(
                              'Manjaly Dental',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 19,
                                fontWeight: FontWeight.w800,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Multi Speciality Dental Care & Surgery',
                        style: TextStyle(color: Colors.white70, fontSize: 13),
                      ),
                      const SizedBox(height: 14),
                      // Drawer Role Switcher
                      Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: InkWell(
                                onTap: () {
                                  widget.storage.setUserRole('staff');
                                  Navigator.pop(context);
                                  setState(() {});
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(vertical: 6),
                                  decoration: BoxDecoration(
                                    color: !canAccessDoctor ? Colors.white : Colors.transparent,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  alignment: Alignment.center,
                                  child: Text(
                                    '👤 Staff',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      color: !canAccessDoctor ? const Color(0xFF0F766E) : Colors.white70,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: InkWell(
                                onTap: () {
                                  widget.storage.setUserRole('doctor');
                                  Navigator.pop(context);
                                  setState(() {});
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(vertical: 6),
                                  decoration: BoxDecoration(
                                    color: isDoctor ? Colors.white : Colors.transparent,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  alignment: Alignment.center,
                                  child: Text(
                                    '🩺 Doctors',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      color: isDoctor ? const Color(0xFF0F766E) : Colors.white70,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: InkWell(
                                onTap: () async {
                                  Navigator.pop(context);
                                  if (!isAdmin) {
                                    await _requestAdminSwitch(context);
                                  }
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(vertical: 6),
                                  decoration: BoxDecoration(
                                    color: isAdmin ? Colors.white : Colors.transparent,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  alignment: Alignment.center,
                                  child: Text(
                                    '👑 Jeswin',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      color: isAdmin ? const Color(0xFF0F766E) : Colors.white70,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    children: [
                      _drawerItem(0, Icons.assignment_outlined, 'Registration & Revisit (Staff)'),
                      _drawerItem(
                        1,
                        canAccessDoctor ? Icons.medical_services_outlined : Icons.lock_outline,
                        canAccessDoctor ? 'Doctor Queue & Treatments' : 'Doctor Queue (Doctors/Admin)',
                      ),
                      _drawerItem(2, Icons.calendar_month_outlined, 'Appointments & Calendar'),
                      _drawerItem(3, Icons.people_alt_outlined, 'Patients Directory'),
                      _drawerItem(4, Icons.search_outlined, 'Search Records & Invoices'),
                      ListTile(
                        leading: const Icon(Icons.account_balance_wallet_outlined, color: AppTheme.primaryTeal),
                        title: const Text(
                          'Advance & Balance',
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF334155)),
                        ),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                        onTap: () {
                          Navigator.pop(context);
                          Navigator.push(
                            context,
                            MaterialPageRoute(builder: (_) => AdvanceBalanceScreen(storage: widget.storage)),
                          );
                        },
                      ),
                      _drawerItem(
                        5,
                        isAdmin ? Icons.bar_chart_outlined : Icons.lock_outline,
                        isAdmin ? 'Accounts & Revenue' : 'Accounts & Revenue (Admin 🔒)',
                      ),
                      const Divider(height: 16, color: Color(0xFFE2E8F0)),
                      ListTile(
                        leading: const Icon(Icons.cloud_sync_rounded, color: AppTheme.primaryTeal),
                        title: const Text(
                          'Sync with Cloud',
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppTheme.primaryTeal),
                        ),
                        subtitle: const Text(
                          'GitHub Cloud & Google Sheet Live Sync',
                          style: TextStyle(fontSize: 10, color: Color(0xFF64748B)),
                          overflow: TextOverflow.ellipsis,
                        ),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                        onTap: () {
                          Navigator.pop(context);
                          _handleSyncGoogleSheet(context);
                        },
                      ),
                      if (isAdmin)
                        ListTile(
                          leading: const Icon(Icons.delete_forever_rounded, color: Color(0xFFDC2626)),
                          title: const Text(
                            'Force Delete All Sheet Data',
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFFDC2626)),
                          ),
                          subtitle: const Text(
                            'Admin only • Requires password',
                            style: TextStyle(fontSize: 10, color: Color(0xFF991B1B)),
                          ),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                          onTap: () async {
                            Navigator.pop(context);
                            final confirmedPwd = await promptAdminPasswordValue(
                              context,
                              title: 'Confirm Force Delete All',
                              subtitle: 'This will permanently delete ALL Patients, Visits, Invoices (and all details in them), and Appointments data from Google Sheets, Google Drive, and this device. Enter Admin Password to confirm:',
                              confirmLabel: 'Delete All Data',
                              confirmColor: const Color(0xFFDC2626),
                            );
                            if (confirmedPwd == null || !context.mounted) return;
                            final res = await ApiService.forceDeleteAllOnline(confirmedPwd);
                            if (!context.mounted) return;
                            if (res['status'] == 'success') {
                              await widget.storage.clearAllDataLocally();
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(res['message']?.toString() ?? 'All sheet data deleted.'),
                                  backgroundColor: AppTheme.primaryTeal,
                                ),
                              );
                            } else {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(res['message']?.toString() ?? 'Force Delete All failed.'),
                                  backgroundColor: const Color(0xFFDC2626),
                                ),
                              );
                            }
                          },
                        ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  decoration: const BoxDecoration(
                    color: Color(0xFFF8FAFC),
                    border: Border(top: BorderSide(color: Color(0xFFE2E8F0))),
                  ),
                  child: Column(
                    children: [
                      const Row(
                        children: [
                          CircleAvatar(
                            backgroundColor: AppTheme.primarySubtle,
                            child: Text('👨‍⚕️', style: TextStyle(fontSize: 18)),
                          ),
                          SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Dr. Jeswin (Owner & Admin)', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                                Text('📞 +91 9072467117 / 6238497517', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppTheme.primaryTeal)),
                                Text('manjalymdc@gmail.com', style: TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                              ],
                            ),
                          ),
                        ],
                      ),
                      Column(
                        children: [
                          const SizedBox(height: 10),
                          const Divider(height: 1, color: Color(0xFFE2E8F0)),
                          const SizedBox(height: 8),
                          InkWell(
                            onTap: () async {
                              final uri = Uri.parse('https://sanju-antony.vercel.app/');
                              try {
                                final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
                                if (!launched) await launchUrl(uri);
                              } catch (_) {
                                try {
                                  await launchUrl(uri);
                                } catch (_) {}
                              }
                            },
                            borderRadius: BorderRadius.circular(8),
                            child: const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.favorite, size: 14, color: Color(0xFFEF4444)),
                                  SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      'Developed by Sanju Antony',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFF0F766E),
                                        letterSpacing: 0.2,
                                        decoration: TextDecoration.underline,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  SizedBox(width: 4),
                                  Icon(Icons.open_in_new, size: 12, color: Color(0xFF0F766E)),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          body: screens[_currentIndex],
          bottomNavigationBar: NavigationBar(
            selectedIndex: _currentIndex,
            onDestinationSelected: _openTab,
            backgroundColor: Colors.white,
            elevation: 4,
            indicatorColor: AppTheme.primarySubtle,
            destinations: [
              const NavigationDestination(
                icon: Icon(Icons.assignment_outlined),
                selectedIcon: Icon(Icons.assignment, color: AppTheme.primaryDark),
                label: 'Register',
              ),
              NavigationDestination(
                icon: Icon(canAccessDoctor ? Icons.medical_services_outlined : Icons.lock_outline),
                selectedIcon: Icon(canAccessDoctor ? Icons.medical_services : Icons.lock, color: AppTheme.primaryDark),
                label: 'Doctor',
              ),
              const NavigationDestination(
                icon: Icon(Icons.calendar_month_outlined),
                selectedIcon: Icon(Icons.calendar_month, color: AppTheme.primaryDark),
                label: 'Schedule',
              ),
              const NavigationDestination(
                icon: Icon(Icons.people_alt_outlined),
                selectedIcon: Icon(Icons.people, color: AppTheme.primaryDark),
                label: 'Patients',
              ),
              const NavigationDestination(
                icon: Icon(Icons.search_outlined),
                selectedIcon: Icon(Icons.search, color: AppTheme.primaryDark),
                label: 'Search',
              ),
              NavigationDestination(
                icon: Icon(isAdmin ? Icons.bar_chart_outlined : Icons.lock_outline),
                selectedIcon: Icon(isAdmin ? Icons.bar_chart : Icons.lock, color: AppTheme.primaryDark),
                label: 'Accounts',
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _drawerItem(int index, IconData icon, String title) {
    final isSelected = _currentIndex == index;
    return ListTile(
      leading: Icon(icon, color: isSelected ? AppTheme.primaryTeal : const Color(0xFF64748B)),
      title: Text(
        title,
        style: TextStyle(
          fontSize: 14,
          fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
          color: isSelected ? AppTheme.primaryTeal : const Color(0xFF1E293B),
        ),
      ),
      selected: isSelected,
      selectedTileColor: AppTheme.primarySubtle.withValues(alpha: 0.5),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 20),
      onTap: () {
        _openTab(index);
        Navigator.pop(context);
      },
    );
  }
}
