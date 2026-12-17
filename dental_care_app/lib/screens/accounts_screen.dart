import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../services/storage_service.dart';
import '../services/api_service.dart';
import '../models/invoice.dart';
import '../theme/app_theme.dart';
import '../widgets/stat_card.dart';
import '../widgets/invoice_receipt_dialog.dart';
import '../widgets/admin_password_dialog.dart';
import 'advance_balance_screen.dart';

class AccountsScreen extends StatefulWidget {
  final StorageService storage;
  final int initialPage;

  const AccountsScreen({
    super.key,
    required this.storage,
    this.initialPage = 0,
  });

  @override
  State<AccountsScreen> createState() => _AccountsScreenState();
}

class _AccountsScreenState extends State<AccountsScreen> {
  String _selectedPeriod = 'all'; // 'today', 'week', 'month', 'all'
  bool _isDeletingAll = false;
  late int _subPage = widget.initialPage; // 0 = Accounts & Revenue, 1 = Advance & Balance

  Future<void> _handleForceDeleteAll() async {
    final confirmedPwd = await promptAdminPasswordValue(
      context,
      title: 'Confirm Force Delete All',
      subtitle: 'This will permanently delete ALL Patients, Visits, Invoices (and all details in them), and Appointments data from Google Sheets, Google Drive, and this device. Enter Admin Password to confirm:',
      confirmLabel: 'Delete All Data',
      confirmColor: const Color(0xFFDC2626),
    );
    if (confirmedPwd == null || !mounted) return;

    setState(() => _isDeletingAll = true);
    try {
      final res = await ApiService.forceDeleteAllOnline(confirmedPwd);
      if (!mounted) return;
      if (res['status'] == 'success') {
        await widget.storage.clearAllDataLocally();
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(res['message']?.toString() ?? 'All Google Sheet data deleted successfully.'),
            backgroundColor: const Color(0xFF0F766E),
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
    } finally {
      if (mounted) setState(() => _isDeletingAll = false);
    }
  }

  void _openInvoice(Invoice inv) {
    final resolved = widget.storage.resolveInvoiceWithStoredData(inv);
    showDialog(
      context: context,
      builder: (_) => InvoiceReceiptDialog(invoice: resolved),
    );
  }

  Widget _buildSectionToggle() {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      padding: const EdgeInsets.all(4),
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              onTap: () => setState(() => _subPage = 0),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  color: _subPage == 0 ? Colors.white : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                  boxShadow: _subPage == 0
                      ? [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 4)]
                      : [],
                ),
                alignment: Alignment.center,
                child: Text(
                  '📊 Accounts & Revenue',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 12.5,
                    color: _subPage == 0 ? AppTheme.primaryTeal : const Color(0xFF64748B),
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: GestureDetector(
              onTap: () => setState(() => _subPage = 1),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  color: _subPage == 1 ? Colors.white : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                  boxShadow: _subPage == 1
                      ? [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 4)]
                      : [],
                ),
                alignment: Alignment.center,
                child: Text(
                  '💰 Advance & Balance',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 12.5,
                    color: _subPage == 1 ? AppTheme.primaryTeal : const Color(0xFF64748B),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final currency = NumberFormat.currency(locale: 'en_IN', symbol: '₹');

    return AnimatedBuilder(
      animation: widget.storage,
      builder: (context, _) {
        if (_subPage == 1) {
          return Scaffold(
            appBar: AppBar(
              title: const Text('Accounts & Advance Balance'),
            ),
            body: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: _buildSectionToggle(),
                ),
                Expanded(
                  child: AdvanceBalanceScreen(storage: widget.storage, embedded: true),
                ),
              ],
            ),
          );
        }

        if (!widget.storage.isAdmin) {
          return Scaffold(
            appBar: AppBar(title: const Text('Accounts & Revenue')),
            body: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: _buildSectionToggle(),
                ),
                Expanded(
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Card(
                        elevation: 2,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                padding: const EdgeInsets.all(16),
                                decoration: const BoxDecoration(
                                  color: Color(0xFFFEF2F2),
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(Icons.lock_rounded, size: 48, color: Color(0xFFDC2626)),
                              ),
                              const SizedBox(height: 16),
                              const Text(
                                'Admin Access Restricted',
                                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
                              ),
                              const SizedBox(height: 8),
                              const Text(
                                'Only clinic administrators have the right to view Accounts & Revenue analytics. Staff accounts can switch above to Advance & Balance.',
                                textAlign: TextAlign.center,
                                style: TextStyle(fontSize: 13, color: Color(0xFF64748B), height: 1.4),
                              ),
                              const SizedBox(height: 20),
                              ElevatedButton.icon(
                                icon: const Icon(Icons.admin_panel_settings_rounded, size: 18),
                                label: const Text('Switch to Admin Mode'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppTheme.primaryTeal,
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                ),
                                onPressed: () async {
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
                                  }
                                },
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        }

        final summary = widget.storage.getAccountsSummary(_selectedPeriod);

        final dailyTotal = summary['dailyTotal'] as double;
        final dailyVisits = summary['dailyVisits'] as int;
        final weeklyTotal = summary['weeklyTotal'] as double;
        final weeklyVisits = summary['weeklyVisits'] as int;
        final monthlyTotal = summary['monthlyTotal'] as double;
        final monthlyVisits = summary['monthlyVisits'] as int;
        final lifetimeTotal = summary['lifetimeTotal'] as double;
        final lifetimeVisits = summary['lifetimeVisits'] as int;

        final filteredRevenue = summary['filteredRevenue'] as double;
        final consultationTotal = summary['consultationTotal'] as double;
        final xrayTotal = summary['xrayTotal'] as double;
        final pharmacyTotal = summary['pharmacyTotal'] as double;
        final treatmentTotal = summary['treatmentTotal'] as double;
        final otherTotal = summary['otherTotal'] as double;
        final otherPaymentTotal = summary['otherPaymentTotal'] as double;

        final cashTotal = summary['cashTotal'] as double;
        final upiTotal = summary['upiTotal'] as double;
        final cardTotal = summary['cardTotal'] as double;
        final pendingTotal = summary['pendingTotal'] as double;

        final invoices = summary['invoices'] as List<Invoice>;

        // Percentages
        final consultPct = filteredRevenue > 0 ? (consultationTotal / filteredRevenue) : 0.0;
        final xrayPct = filteredRevenue > 0 ? (xrayTotal / filteredRevenue) : 0.0;
        final pharmacyPct = filteredRevenue > 0 ? (pharmacyTotal / filteredRevenue) : 0.0;

        return Scaffold(
          appBar: AppBar(
            title: const Text('Accounts & Revenue Dashboard'),
          ),
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildSectionToggle(),
                const SizedBox(height: 14),
                // 4 Core Financial Metrics Grid
                GridView.count(
                  crossAxisCount: 2,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                  childAspectRatio: MediaQuery.sizeOf(context).width < 375 ? 1.0 : 1.25,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  children: [
                    StatCard(
                      title: "Today's Collections",
                      value: currency.format(dailyTotal),
                      subtitle: '$dailyVisits patient visits',
                      icon: Icons.today,
                      accentColor: AppTheme.primaryTeal,
                      onTap: () => setState(() => _selectedPeriod = 'today'),
                    ),
                    StatCard(
                      title: 'This Week',
                      value: currency.format(weeklyTotal),
                      subtitle: '$weeklyVisits patient visits',
                      icon: Icons.date_range,
                      accentColor: const Color(0xFF0284C7),
                      onTap: () => setState(() => _selectedPeriod = 'week'),
                    ),
                    StatCard(
                      title: 'This Month',
                      value: currency.format(monthlyTotal),
                      subtitle: '$monthlyVisits patient visits',
                      icon: Icons.calendar_month,
                      accentColor: const Color(0xFF7C3AED),
                      onTap: () => setState(() => _selectedPeriod = 'month'),
                    ),
                    StatCard(
                      title: 'Lifetime Total',
                      value: currency.format(lifetimeTotal),
                      subtitle: '$lifetimeVisits total records',
                      icon: Icons.account_balance_wallet,
                      accentColor: const Color(0xFF059669),
                      onTap: () => setState(() => _selectedPeriod = 'all'),
                    ),
                  ],
                ),
                const SizedBox(height: 20),

                // Period Filter Selector
                SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      const Text(
                        'Analysis Breakdown',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Color(0xFF0F172A)),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFFCBD5E1)),
                        ),
                        child: DropdownButton<String>(
                          value: _selectedPeriod,
                          underline: const SizedBox(),
                          icon: const Icon(Icons.keyboard_arrow_down, size: 20),
                          items: const [
                            DropdownMenuItem(value: 'today', child: Text("Today's View")),
                            DropdownMenuItem(value: 'week', child: Text('This Week')),
                            DropdownMenuItem(value: 'month', child: Text('This Month')),
                            DropdownMenuItem(value: 'all', child: Text('Lifetime View')),
                          ],
                          onChanged: (v) => setState(() => _selectedPeriod = v ?? 'all'),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // Category Revenue Card
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: double.infinity,
                          child: Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 8,
                            runSpacing: 4,
                            children: [
                              const Text(
                                'Revenue by Clinical Category',
                                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Color(0xFF1E293B)),
                              ),
                              Text(
                                currency.format(filteredRevenue),
                                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppTheme.primaryTeal),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        _categoryBar(
                          '🦷 Dental Treatments',
                          currency.format(treatmentTotal),
                          filteredRevenue > 0 ? (treatmentTotal / filteredRevenue) : 0.0,
                          const Color(0xFF7C3AED),
                        ),
                        const SizedBox(height: 14),
                        _categoryBar(
                          '🩺 Doctor Consultation',
                          currency.format(consultationTotal),
                          consultPct,
                          AppTheme.primaryTeal,
                        ),
                        const SizedBox(height: 14),
                        _categoryBar(
                          '🩻 X-Ray & Radiology',
                          currency.format(xrayTotal),
                          xrayPct,
                          const Color(0xFF0284C7),
                        ),
                        const SizedBox(height: 14),
                        _categoryBar(
                          '💊 Pharmacy / Medicines',
                          currency.format(pharmacyTotal),
                          pharmacyPct,
                          const Color(0xFFF59E0B),
                        ),
                        const SizedBox(height: 14),
                        _categoryBar(
                          '➕ Additional Charges',
                          currency.format(otherTotal),
                          filteredRevenue > 0 ? (otherTotal / filteredRevenue) : 0.0,
                          const Color(0xFF64748B),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                // Payment Mode Breakdown
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Payment Mode Distribution',
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Color(0xFF1E293B)),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(child: _paymentChip('Cash', currency.format(cashTotal), const Color(0xFF10B981))),
                            const SizedBox(width: 8),
                            Expanded(child: _paymentChip('UPI', currency.format(upiTotal), const Color(0xFF6366F1))),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(child: _paymentChip('Card', currency.format(cardTotal), const Color(0xFF0284C7))),
                            const SizedBox(width: 8),
                            Expanded(child: _paymentChip('Pending', currency.format(pendingTotal), const Color(0xFFEF4444))),
                          ],
                        ),
                        if (otherPaymentTotal > 0) ...[
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: _paymentChip('Other', currency.format(otherPaymentTotal), const Color(0xFF64748B)),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),

                // Transactions Audit Ledger
                SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      const Text(
                        'Transactions Audit Ledger',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Color(0xFF0F172A)),
                      ),
                      Text(
                        '${invoices.length} entries',
                        style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),

                if (invoices.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Center(child: Text('No transactions recorded for selected period.')),
                  )
                else
                  ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: invoices.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (_, idx) {
                      final inv = invoices[idx];
                      return Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: AppTheme.primarySubtle,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: const Icon(Icons.receipt, size: 20, color: AppTheme.primaryTeal),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        inv.patientName,
                                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '${inv.id}${inv.opNumber.isNotEmpty ? " • OP: ${inv.opNumber}" : ""} • ${inv.date} • ${inv.paymentMode}',
                                        style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                                      ),
                                      if (inv.treatment.isNotEmpty) ...[
                                        const SizedBox(height: 2),
                                        Text(
                                          'Treatment: ${inv.treatment}',
                                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppTheme.primaryTeal),
                                        ),
                                      ],
                                      if (inv.customCharges.isNotEmpty) ...[
                                        const SizedBox(height: 2),
                                        Text(
                                          'Extra: ${inv.customCharges.map((c) => "${c.title}: ₹${c.amount.toStringAsFixed(0)}").join(", ")}',
                                          style: const TextStyle(fontSize: 10, color: Color(0xFF64748B)),
                                        ),
                                      ],
                                      if (inv.advancePayment > 0 || inv.balanceRemaining > 0) ...[
                                        const SizedBox(height: 2),
                                        Text(
                                          'Advance: ${currency.format(inv.advancePayment)} • Balance: ${currency.format(inv.balanceRemaining)}',
                                          style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Color(0xFFB45309)),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                Text(
                                  currency.format(inv.totalAmount),
                                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: Color(0xFF0F172A)),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  child: ElevatedButton.icon(
                                    onPressed: () => _openInvoice(inv),
                                    icon: const Icon(Icons.receipt_long, size: 14),
                                    label: const Text('Show Invoice'),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: AppTheme.primaryTeal,
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(vertical: 8),
                                      textStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: OutlinedButton.icon(
                                    onPressed: () => InvoiceReceiptDialog.downloadInvoiceFile(context, inv),
                                    icon: const Icon(Icons.download, size: 14),
                                    label: const Text('Download Invoice'),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: AppTheme.primaryDark,
                                      side: const BorderSide(color: Color(0xFFCBD5E1)),
                                      padding: const EdgeInsets.symmetric(vertical: 8),
                                      textStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                const SizedBox(height: 20),

                // Admin Sheet Management (Force Delete All)
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF2F2),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFFECACA), width: 1.5),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Row(
                        children: [
                          Icon(Icons.warning_amber_rounded, color: Color(0xFF991B1B), size: 22),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Admin Sheet Management (Danger Zone)',
                              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: Color(0xFF991B1B)),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Permanently delete all Patients, Visits, Invoices (and all details in them), and Appointments from Google Sheets, Google Drive & local cache. Requires Admin Password confirmation.',
                        style: TextStyle(fontSize: 12, color: Color(0xFF7F1D1D), height: 1.35),
                      ),
                      const SizedBox(height: 12),
                      ElevatedButton.icon(
                        onPressed: _isDeletingAll ? null : _handleForceDeleteAll,
                        icon: _isDeletingAll
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(Icons.delete_forever_rounded, size: 18),
                        label: Text(_isDeletingAll ? 'Deleting Sheet Data...' : 'Force Delete All Sheet Data'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFDC2626),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _categoryBar(String title, String amount, double ratio, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              Text(title, style: const TextStyle(fontSize: 13, color: Color(0xFF334155))),
              Text(
                '$amount (${(ratio * 100).toStringAsFixed(1)}%)',
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF0F172A)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: ratio.clamp(0.0, 1.0),
            minHeight: 8,
            backgroundColor: const Color(0xFFF1F5F9),
            valueColor: AlwaysStoppedAnimation<Color>(color),
          ),
        ),
      ],
    );
  }

  Widget _paymentChip(String mode, String amount, Color color) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
              const SizedBox(width: 6),
              Text(mode, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF475569))),
            ],
          ),
          const SizedBox(height: 4),
          Text(amount, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Color(0xFF0F172A))),
        ],
      ),
    );
  }
}
