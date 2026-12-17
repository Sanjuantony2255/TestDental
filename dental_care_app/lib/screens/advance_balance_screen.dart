import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/invoice.dart';
import '../models/patient.dart';
import '../services/api_service.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';
import '../widgets/invoice_receipt_dialog.dart';

class AdvanceBalanceScreen extends StatefulWidget {
  final StorageService storage;
  final bool embedded;

  const AdvanceBalanceScreen({
    super.key,
    required this.storage,
    this.embedded = false,
  });

  @override
  State<AdvanceBalanceScreen> createState() => _AdvanceBalanceScreenState();
}

class _AdvanceBalanceScreenState extends State<AdvanceBalanceScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _filter = 'adv_or_bal'; // 'adv_or_bal', 'balance_due', 'advance_paid', 'all'
  bool _syncing = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (_syncing) return;
    setState(() => _syncing = true);
    await widget.storage.syncWithCloud();
    if (mounted) setState(() => _syncing = false);
  }

  List<Invoice> _collectAllResolvedInvoices() {
    String cleanKey(String id) => InvoiceReceiptDialog.cleanBillNo(id).toLowerCase();
    bool isPlaceholder(String id) {
      final k = cleanKey(id);
      return k.isEmpty || k == 'sheet' || k == 'inv-sheet';
    }

    final seenKeys = <String>{};
    final result = <Invoice>[];

    void addCandidate(Invoice rawInv, {Patient? pat}) {
      final resolved = widget.storage.resolveInvoiceWithStoredData(rawInv, patient: pat);
      if (resolved.totalAmount <= 0 && resolved.advancePayment <= 0 && resolved.balanceRemaining <= 0) {
        return;
      }
      final k = cleanKey(resolved.id);
      final dedupeKey = !isPlaceholder(resolved.id)
          ? k
          : '${resolved.patientName.trim().toLowerCase()}_${ApiService.normalizeYmd(resolved.date)}_${resolved.totalAmount.toStringAsFixed(0)}';
      if (seenKeys.contains(dedupeKey)) return;
      seenKeys.add(dedupeKey);
      result.add(resolved);
    }

    for (final inv in widget.storage.invoices) {
      addCandidate(inv);
    }
    for (final p in widget.storage.patients) {
      for (final v in p.visits) {
        if (v.amount <= 0 && v.advancePayment <= 0 && v.balanceRemaining <= 0 && isPlaceholder(v.invoiceId)) {
          continue;
        }
        final vInv = Invoice(
          id: !isPlaceholder(v.invoiceId)
              ? v.invoiceId
              : StorageService.unnumberedInvoiceId(p, v),
          patientName: p.name,
          phone: p.phone,
          doctor: v.doctor.isNotEmpty ? v.doctor : p.doctor,
          date: v.date.isNotEmpty ? v.date : p.registrationDate,
          address: p.address,
          opNumber: p.opNumber,
          consultationCharge: v.consultationCharge,
          xrayCharge: v.xrayCharge,
          pharmacyCharge: v.pharmacyCharge,
          treatmentCharge: v.treatmentCharge,
          treatment: v.treatmentText,
          treatmentNos: v.treatmentNos,
          treatmentRate: v.treatmentRate,
          customCharges: v.customCharges,
          totalAmount: v.amount,
          advancePayment: v.advancePayment,
          balanceRemaining: v.balanceRemaining,
          paymentMode: v.paymentMode,
          notes: v.notes,
        );
        addCandidate(vInv, pat: p);
      }
    }

    result.sort((a, b) {
      final dCmp = ApiService.sortableTimestamp(b.date).compareTo(ApiService.sortableTimestamp(a.date));
      if (dCmp != 0) return dCmp;
      return b.id.compareTo(a.id);
    });
    return result;
  }

  void _openInvoice(Invoice inv) {
    final resolved = widget.storage.resolveInvoiceWithStoredData(inv);
    showDialog(
      context: context,
      builder: (_) => InvoiceReceiptDialog(invoice: resolved),
    );
  }

  Future<void> _openSettleBalanceDialog(Invoice rawInv) async {
    final inv = widget.storage.resolveInvoiceWithStoredData(rawInv);
    if (inv.balanceRemaining <= 0) return;

    final currency = NumberFormat.currency(locale: 'en_IN', symbol: '₹');
    final amountCtrl = TextEditingController(text: inv.balanceRemaining.toStringAsFixed(2));
    const modes = ['Cash', 'UPI / Online', 'Card', 'Bank Transfer'];
    String selectedMode = modes.firstWhere(
      (m) => m.toLowerCase() == inv.paymentMode.trim().toLowerCase() ||
          (Invoice.paymentGroup(inv.paymentMode) == 'UPI' && m.startsWith('UPI')),
      orElse: () => 'Cash',
    );
    bool openRegenerated = true;
    bool saving = false;
    String? errorText;

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              title: const Row(
                children: [
                  Icon(Icons.payments_outlined, color: Color(0xFF15803D)),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Settle Balance Payment',
                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            inv.patientName,
                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: Color(0xFF0F172A)),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Invoice: ${InvoiceReceiptDialog.cleanBillNo(inv.id)} • ${inv.date}',
                            style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                          ),
                          const Divider(height: 14),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text('Total Billed:', style: TextStyle(fontSize: 12, color: Color(0xFF475569))),
                              Text(currency.format(inv.totalAmount), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text('Advance Paid:', style: TextStyle(fontSize: 12, color: Color(0xFF92400E))),
                              Text(currency.format(inv.advancePayment), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFFB45309))),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text('Balance Due:', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFF991B1B))),
                              Text(currency.format(inv.balanceRemaining), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: Color(0xFFDC2626))),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        ActionChip(
                          avatar: const Icon(Icons.done_all, size: 15, color: Color(0xFF15803D)),
                          label: Text('Full Balance (${currency.format(inv.balanceRemaining)})'),
                          onPressed: () {
                            setDialogState(() {
                              amountCtrl.text = inv.balanceRemaining.toStringAsFixed(2);
                              errorText = null;
                            });
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: amountCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText: 'Balance Paid Amount (₹)',
                        prefixText: '₹ ',
                        errorText: errorText,
                        border: const OutlineInputBorder(),
                      ),
                      onChanged: (_) {
                        if (errorText != null) setDialogState(() => errorText = null);
                      },
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Payment Mode',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF334155)),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: modes.map((m) {
                        final isSel = selectedMode == m;
                        return ChoiceChip(
                          label: Text(m, style: const TextStyle(fontSize: 12)),
                          selected: isSel,
                          selectedColor: AppTheme.primarySubtle,
                          onSelected: (_) => setDialogState(() => selectedMode = m),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 8),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      value: openRegenerated,
                      activeColor: AppTheme.primaryTeal,
                      title: const Text(
                        'Regenerate & view invoice after saving',
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                      ),
                      onChanged: (v) => setDialogState(() => openRegenerated = v ?? true),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: saving ? null : () => Navigator.of(ctx).pop(),
                  child: const Text('Cancel'),
                ),
                ElevatedButton.icon(
                  onPressed: saving
                      ? null
                      : () async {
                          final rawVal = double.tryParse(amountCtrl.text.replaceAll(RegExp(r'[,₹\s]'), ''));
                          if (rawVal == null || rawVal <= 0) {
                            setDialogState(() => errorText = 'Enter a valid paid amount (> 0)');
                            return;
                          }
                          if (rawVal > inv.balanceRemaining + 0.01) {
                            setDialogState(() => errorText = 'Cannot exceed remaining balance (${currency.format(inv.balanceRemaining)})');
                            return;
                          }
                          setDialogState(() => saving = true);

                          final paidAmt = rawVal > inv.balanceRemaining ? inv.balanceRemaining : rawVal;
                          double newBalance = double.parse((inv.balanceRemaining - paidAmt).toStringAsFixed(2));
                          if (newBalance < 0.01) newBalance = 0.0;
                          double newAdvance = double.parse((inv.advancePayment + paidAmt).clamp(0.0, inv.totalAmount).toStringAsFixed(2));

                          final updatedInv = Invoice(
                            id: inv.id,
                            patientName: inv.patientName,
                            phone: inv.phone,
                            doctor: inv.doctor,
                            date: inv.date,
                            address: inv.address,
                            opNumber: inv.opNumber,
                            consultationCharge: inv.consultationCharge,
                            xrayCharge: inv.xrayCharge,
                            pharmacyCharge: inv.pharmacyCharge,
                            treatmentCharge: inv.treatmentCharge,
                            treatment: inv.treatment,
                            treatmentNos: inv.treatmentNos,
                            treatmentRate: inv.treatmentRate,
                            customCharges: inv.customCharges,
                            totalAmount: inv.totalAmount,
                            advancePayment: newAdvance,
                            balanceRemaining: newBalance,
                            paymentMode: selectedMode,
                            notes: inv.notes,
                          );

                          final synced = await widget.storage.saveInvoiceAndSync(updatedInv, visitStatus: 'Completed');
                          final syncNote = synced ? '' : ' Saved on this phone; it will sync when online.';
                          if (!ctx.mounted) return;
                          Navigator.of(ctx).pop();
                          if (!mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                newBalance <= 0
                                    ? 'Balance settled (${currency.format(paidAmt)} via $selectedMode). Accounts updated.$syncNote'
                                    : 'Paid ${currency.format(paidAmt)} via $selectedMode. Remaining: ${currency.format(newBalance)}.$syncNote',
                              ),
                              backgroundColor: const Color(0xFF15803D),
                              action: SnackBarAction(
                                label: 'Invoice',
                                textColor: Colors.white,
                                onPressed: () => _openInvoice(updatedInv),
                              ),
                            ),
                          );
                          if (openRegenerated) {
                            _openInvoice(updatedInv);
                          }
                        },
                  icon: saving
                      ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.check_circle_outline, size: 16),
                  label: Text(saving ? 'Saving...' : 'Confirm Balance Paid'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF15803D),
                    foregroundColor: Colors.white,
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final currency = NumberFormat.currency(locale: 'en_IN', symbol: '₹');

    return AnimatedBuilder(
      animation: widget.storage,
      builder: (context, _) {
        final allInvs = _collectAllResolvedInvoices();
        final advOrBalList = allInvs.where((i) => i.advancePayment > 0 || i.balanceRemaining > 0).toList();
        final balDueList = allInvs.where((i) => i.balanceRemaining > 0).toList();
        final advPaidList = allInvs.where((i) => i.advancePayment > 0).toList();

        final totalAdvance = allInvs.fold<double>(0.0, (s, i) => s + i.advancePayment);
        final totalBalance = allInvs.fold<double>(0.0, (s, i) => s + i.balanceRemaining);

        final query = _searchCtrl.text.trim().toLowerCase();
        final qDigits = query.replaceAll(RegExp(r'\D'), '');

        final filtered = allInvs.where((inv) {
          if (_filter == 'adv_or_bal' && inv.advancePayment <= 0 && inv.balanceRemaining <= 0) return false;
          if (_filter == 'balance_due' && inv.balanceRemaining <= 0) return false;
          if (_filter == 'advance_paid' && inv.advancePayment <= 0) return false;

          if (query.isEmpty) return true;
          final invDigits = inv.phone.replaceAll(RegExp(r'\D'), '');
          return inv.patientName.toLowerCase().contains(query) ||
              inv.phone.contains(query) ||
              (qDigits.length >= 3 && invDigits.contains(qDigits)) ||
              ApiService.matchesOpQuery(inv.opNumber, query) ||
              inv.id.toLowerCase().contains(query) ||
              inv.doctor.toLowerCase().contains(query) ||
              inv.treatment.toLowerCase().contains(query);
        }).toList();

        final contentBody = Column(
          children: [
            // Summary Header Card
              Container(
                color: Colors.white,
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFEF3C7),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: const Color(0xFFFDE68A)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Total Advance Paid',
                                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF92400E)),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  currency.format(totalAdvance),
                                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: Color(0xFFB45309)),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFEE2E2),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: const Color(0xFFFECACA)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Total Balance Due',
                                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF991B1B)),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  currency.format(totalBalance),
                                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: Color(0xFFDC2626)),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _searchCtrl,
                      decoration: InputDecoration(
                        hintText: 'Search Name, Phone, OP #, Invoice #...',
                        prefixIcon: const Icon(Icons.search, size: 20),
                        suffixIcon: _searchCtrl.text.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear, size: 18),
                                onPressed: () {
                                  _searchCtrl.clear();
                                  setState(() {});
                                },
                              )
                            : null,
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: 10),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          _chip('All Adv/Bal (${advOrBalList.length})', 'adv_or_bal'),
                          const SizedBox(width: 8),
                          _chip('Balance Due (${balDueList.length})', 'balance_due'),
                          const SizedBox(width: 8),
                          _chip('Advance Paid (${advPaidList.length})', 'advance_paid'),
                          const SizedBox(width: 8),
                          _chip('All Invoices (${allInvs.length})', 'all'),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: Color(0xFFE2E8F0)),
              Expanded(
                child: filtered.isEmpty
                    ? const Center(
                        child: Padding(
                          padding: EdgeInsets.all(24),
                          child: Text(
                            'No matching advance or balance records found.',
                            style: TextStyle(fontSize: 14, color: Color(0xFF64748B), fontWeight: FontWeight.w600),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.all(16),
                        itemCount: filtered.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 10),
                        itemBuilder: (_, idx) {
                          final inv = filtered[idx];
                          final hasBal = inv.balanceRemaining > 0;
                          return Card(
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Expanded(
                                        child: Text(
                                          inv.patientName,
                                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
                                        ),
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: hasBal ? const Color(0xFFFEE2E2) : const Color(0xFFDCFCE7),
                                          borderRadius: BorderRadius.circular(12),
                                        ),
                                        child: Text(
                                          hasBal ? 'Balance Due' : 'Settled',
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w800,
                                            color: hasBal ? const Color(0xFFB91C1C) : const Color(0xFF15803D),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '${InvoiceReceiptDialog.cleanBillNo(inv.id)} • ${inv.date}${inv.opNumber.isNotEmpty ? ' • ${inv.opNumber}' : ''}${inv.phone.isNotEmpty ? ' • ${inv.phone}' : ''}',
                                    style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                                  ),
                                  if (inv.treatment.isNotEmpty) ...[
                                    const SizedBox(height: 4),
                                    Text(
                                      inv.treatment,
                                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppTheme.primaryTeal),
                                    ),
                                  ],
                                  const SizedBox(height: 8),
                                  Container(
                                    padding: const EdgeInsets.all(10),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFF8FAFC),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(color: const Color(0xFFE2E8F0)),
                                    ),
                                    child: Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Expanded(child: _metricCol('Total', currency.format(inv.totalAmount), const Color(0xFF0F172A))),
                                        Expanded(child: _metricCol('Advance Paid', currency.format(inv.advancePayment), const Color(0xFFB45309))),
                                        Expanded(
                                          child: _metricCol(
                                            'Balance Due',
                                            currency.format(inv.balanceRemaining),
                                            hasBal ? const Color(0xFFDC2626) : const Color(0xFF15803D),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: [
                                      if (hasBal)
                                        ElevatedButton.icon(
                                          onPressed: () => _openSettleBalanceDialog(inv),
                                          icon: const Icon(Icons.payments_outlined, size: 14),
                                          label: const Text('Balance Paid'),
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: const Color(0xFF15803D),
                                            foregroundColor: Colors.white,
                                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                            textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                                          ),
                                        ),
                                      ElevatedButton.icon(
                                        onPressed: () => _openInvoice(inv),
                                        icon: const Icon(Icons.receipt_long, size: 14),
                                        label: Text(hasBal ? 'Show Invoice' : 'Regenerate Invoice'),
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: AppTheme.primaryTeal,
                                          foregroundColor: Colors.white,
                                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                          textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                                        ),
                                      ),
                                      OutlinedButton.icon(
                                        onPressed: () => InvoiceReceiptDialog.downloadInvoiceFile(
                                          context,
                                          widget.storage.resolveInvoiceWithStoredData(inv),
                                        ),
                                        icon: const Icon(Icons.download, size: 14),
                                        label: const Text('Download'),
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor: AppTheme.primaryDark,
                                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                          textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          );

        if (widget.embedded) {
          return contentBody;
        }
        return Scaffold(
          appBar: AppBar(
            title: const Text('Advance & Balance Details'),
            actions: [
              IconButton(
                icon: _syncing
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.sync_rounded, color: AppTheme.primaryTeal),
                tooltip: 'Sync with Cloud',
                onPressed: _syncing ? null : _refresh,
              ),
            ],
          ),
          body: contentBody,
        );
      },
    );
  }

  Widget _chip(String label, String val) {
    final selected = _filter == val;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => setState(() => _filter = val),
      selectedColor: AppTheme.primarySubtle,
      labelStyle: TextStyle(
        fontSize: 11.5,
        fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
        color: selected ? AppTheme.primaryDark : const Color(0xFF475569),
      ),
    );
  }

  Widget _metricCol(String label, String value, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: Color(0xFF64748B))),
        const SizedBox(height: 2),
        Text(value, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: color)),
      ],
    );
  }
}

