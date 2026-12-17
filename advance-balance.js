/**
 * Dedicated Advance Paid & Balance Remaining Overview Controller
 */
document.addEventListener('DOMContentLoaded', () => {
    const C = window.ClinicCore;

    const searchInput = document.getElementById('advBalSearchInput');
    const clearBtn = document.getElementById('advBalClearBtn');
    const refreshBtn = document.getElementById('refreshAdvBalBtn');
    const exportCsvBtn = document.getElementById('exportAdvBalCsvBtn');
    const loaderEl = document.getElementById('advBalLoader');
    const listContainer = document.getElementById('advBalListContainer');

    const advTotalAmountEl = document.getElementById('advTotalAmount');
    const balTotalAmountEl = document.getElementById('balTotalAmount');
    const advBalCountBadge = document.getElementById('advBalCountBadge');
    const summaryCounterEl = document.getElementById('advBalSummaryCounter');

    const countAdvBalPill = document.getElementById('countAdvBalPill');
    const countBalDuePill = document.getElementById('countBalDuePill');
    const countAdvPaidPill = document.getElementById('countAdvPaidPill');
    const countAllInvPill = document.getElementById('countAllInvPill');
    const filterPills = document.querySelectorAll('.patient-dir-pill[data-filter]');

    // Invoice Modal
    const invoiceModalOverlay = document.getElementById('invoiceModalOverlay');
    const closeInvoiceModalBtn = document.getElementById('closeInvoiceModalBtn');
    const doneInvoiceBtn = document.getElementById('doneInvoiceBtn');
    const printInvoiceBtn = document.getElementById('printInvoiceBtn');
    const downloadInvoiceBtn = document.getElementById('downloadInvoiceBtn');
    const shareWhatsappBtn = document.getElementById('shareWhatsappBtn');
    const invoicePaper = document.getElementById('invoicePaper');
    const toggleBwModeBtn = document.getElementById('toggleBwModeBtn');
    const toastContainer = document.getElementById('toastContainer');

    let allEnrichedInvoices = [];
    let activeFilter = 'adv_or_bal';
    let currentOpenedInvoice = null;
    let currentSettleInvoice = null;

    // Settle Balance Modal
    const settleModalOverlay = document.getElementById('settleBalanceModalOverlay');
    const closeSettleModalBtn = document.getElementById('closeSettleModalBtn');
    const cancelSettleModalBtn = document.getElementById('cancelSettleModalBtn');
    const confirmSettleBalanceBtn = document.getElementById('confirmSettleBalanceBtn');
    const settlePatientNameEl = document.getElementById('settlePatientName');
    const settleInvoiceMetaEl = document.getElementById('settleInvoiceMeta');
    const settleTotalAmountEl = document.getElementById('settleTotalAmount');
    const settleAdvanceAmountEl = document.getElementById('settleAdvanceAmount');
    const settleBalanceDueEl = document.getElementById('settleBalanceDue');
    const settleFullBalanceBtn = document.getElementById('settleFullBalanceBtn');
    const settlePaidAmountInput = document.getElementById('settlePaidAmountInput');
    const settlePaymentModeSelect = document.getElementById('settlePaymentModeSelect');
    const settleOpenInvoiceCheck = document.getElementById('settleOpenInvoiceCheck');
    const settleErrorMsg = document.getElementById('settleErrorMsg');

    function showToast(title, message, type = 'success') {
        if (!toastContainer) return;
        const toast = document.createElement('div');
        toast.className = `toast-item ${type}`;
        toast.innerHTML = `
            <div class="toast-icon">${type === 'success' ? '✓' : 'ℹ️'}</div>
            <div class="toast-body">
                <div class="toast-title">${C.escapeHtml(title)}</div>
                <div class="toast-msg">${C.escapeHtml(message)}</div>
            </div>
            <button type="button" class="toast-close-btn">&times;</button>
            <div class="toast-progress"></div>
        `;
        toastContainer.appendChild(toast);
        const closeBtn = toast.querySelector('.toast-close-btn');
        const dismiss = () => { toast.classList.add('closing'); setTimeout(() => toast.remove(), 250); };
        if (closeBtn) closeBtn.addEventListener('click', dismiss);
        setTimeout(dismiss, 3500);
    }

    function openInvoiceModal(inv) {
        const resolved = C.resolveInvoicePaymentDetails(inv) || C.normalizeInvoiceRecord(inv);
        if (!resolved) return;
        currentOpenedInvoice = C.renderInvoiceModalContent(resolved, document);
        if (invoiceModalOverlay) invoiceModalOverlay.classList.add('active');
    }

    function closeInvoiceModal() {
        if (invoiceModalOverlay) invoiceModalOverlay.classList.remove('active');
    }
    if (closeInvoiceModalBtn) closeInvoiceModalBtn.addEventListener('click', closeInvoiceModal);
    if (doneInvoiceBtn) doneInvoiceBtn.addEventListener('click', closeInvoiceModal);
    if (invoiceModalOverlay) {
        invoiceModalOverlay.addEventListener('click', (e) => {
            if (e.target === invoiceModalOverlay) closeInvoiceModal();
        });
    }
    if (toggleBwModeBtn && invoicePaper) {
        toggleBwModeBtn.addEventListener('click', () => {
            invoicePaper.classList.toggle('bw-mode');
            toggleBwModeBtn.classList.toggle('active');
            toggleBwModeBtn.innerHTML = invoicePaper.classList.contains('bw-mode') ? '<span>🌈</span> Color Mode' : '<span>🌓</span> B&amp;W Mode';
        });
    }
    if (printInvoiceBtn) {
        printInvoiceBtn.addEventListener('click', () => {
            if (currentOpenedInvoice) C.printInvoice(currentOpenedInvoice, { bwMode: invoicePaper && invoicePaper.classList.contains('bw-mode') });
        });
    }
    if (downloadInvoiceBtn) {
        downloadInvoiceBtn.addEventListener('click', () => {
            if (!currentOpenedInvoice) return;
            C.downloadInvoice(currentOpenedInvoice, { bwMode: invoicePaper && invoicePaper.classList.contains('bw-mode') });
            showToast('Invoice Downloaded', `Saved Invoice ${C.cleanBillNo(currentOpenedInvoice.invoiceNo)}`, 'success');
        });
    }
    if (shareWhatsappBtn) {
        shareWhatsappBtn.addEventListener('click', () => {
            if (currentOpenedInvoice) C.shareInvoiceWhatsApp(currentOpenedInvoice);
        });
    }

    function openSettleBalanceModal(inv) {
        const resolved = C.resolveInvoicePaymentDetails(inv) || C.normalizeInvoiceRecord(inv);
        if (!resolved) return;
        const tot = C.parseNum(resolved.totalAmount);
        const adv = C.parseNum(resolved.advancePayment);
        const bal = C.parseNum(resolved.balanceRemaining);
        if (bal <= 0) return;

        currentSettleInvoice = resolved;
        if (settlePatientNameEl) settlePatientNameEl.textContent = resolved.fullName || resolved.patientName || 'Patient';
        if (settleInvoiceMetaEl) settleInvoiceMetaEl.textContent = `Invoice: ${C.cleanBillNo(resolved.invoiceNo)} • ${C.formatDisplayDate(resolved.date || resolved.timestamp)}`;
        if (settleTotalAmountEl) settleTotalAmountEl.textContent = `₹${tot.toFixed(2)}`;
        if (settleAdvanceAmountEl) settleAdvanceAmountEl.textContent = `₹${adv.toFixed(2)}`;
        if (settleBalanceDueEl) settleBalanceDueEl.textContent = `₹${bal.toFixed(2)}`;
        if (settlePaidAmountInput) settlePaidAmountInput.value = bal.toFixed(2);
        if (settleFullBalanceBtn) settleFullBalanceBtn.innerHTML = `<span>✓</span> Pay Full Balance (₹${bal.toFixed(2)})`;
        if (settlePaymentModeSelect) {
            const pm = (resolved.paymentMode || '').toLowerCase();
            if (pm.includes('upi') || pm.includes('online') || pm.includes('gpay')) settlePaymentModeSelect.value = 'UPI / Online';
            else if (pm.includes('card')) settlePaymentModeSelect.value = 'Card';
            else if (pm.includes('bank')) settlePaymentModeSelect.value = 'Bank Transfer';
            else settlePaymentModeSelect.value = 'Cash';
        }
        if (settleErrorMsg) {
            settleErrorMsg.style.display = 'none';
            settleErrorMsg.textContent = '';
        }
        if (settleModalOverlay) settleModalOverlay.classList.add('active');
    }

    function closeSettleBalanceModal() {
        if (settleModalOverlay) settleModalOverlay.classList.remove('active');
        currentSettleInvoice = null;
    }
    if (closeSettleModalBtn) closeSettleModalBtn.addEventListener('click', closeSettleBalanceModal);
    if (cancelSettleModalBtn) cancelSettleModalBtn.addEventListener('click', closeSettleBalanceModal);
    if (settleModalOverlay) {
        settleModalOverlay.addEventListener('click', (e) => {
            if (e.target === settleModalOverlay) closeSettleBalanceModal();
        });
    }
    if (settleFullBalanceBtn && settlePaidAmountInput) {
        settleFullBalanceBtn.addEventListener('click', () => {
            if (!currentSettleInvoice) return;
            settlePaidAmountInput.value = C.parseNum(currentSettleInvoice.balanceRemaining).toFixed(2);
            if (settleErrorMsg) settleErrorMsg.style.display = 'none';
        });
    }
    if (confirmSettleBalanceBtn) {
        confirmSettleBalanceBtn.addEventListener('click', async () => {
            if (!currentSettleInvoice) return;
            const tot = C.parseNum(currentSettleInvoice.totalAmount);
            const adv = C.parseNum(currentSettleInvoice.advancePayment);
            const bal = C.parseNum(currentSettleInvoice.balanceRemaining);
            const rawVal = parseFloat(settlePaidAmountInput ? settlePaidAmountInput.value : '0');

            if (isNaN(rawVal) || rawVal <= 0) {
                if (settleErrorMsg) {
                    settleErrorMsg.textContent = 'Enter a valid paid amount (> 0).';
                    settleErrorMsg.style.display = 'block';
                }
                return;
            }
            if (rawVal > bal + 0.01) {
                if (settleErrorMsg) {
                    settleErrorMsg.textContent = `Cannot exceed remaining balance (₹${bal.toFixed(2)}).`;
                    settleErrorMsg.style.display = 'block';
                }
                return;
            }

            const paidAmt = Math.min(rawVal, bal);
            let newBal = Math.max(0, Math.round((bal - paidAmt) * 100) / 100);
            if (newBal < 0.01) newBal = 0;
            const newAdv = Math.min(tot, Math.round((adv + paidAmt) * 100) / 100);
            const mode = (settlePaymentModeSelect && settlePaymentModeSelect.value) || 'Cash';
            const shouldOpenInv = settleOpenInvoiceCheck ? settleOpenInvoiceCheck.checked : true;

            confirmSettleBalanceBtn.disabled = true;
            confirmSettleBalanceBtn.textContent = 'Saving...';
            try {
                const payload = {
                    ...currentSettleInvoice,
                    advancePayment: newAdv,
                    balanceRemaining: newBal,
                    paymentMode: mode,
                    visitStatus: 'Completed'
                };
                const res = await C.saveInvoiceOnlineAndLocal(payload);
                const savedInv = C.resolveInvoicePaymentDetails((res && res.invoice) || payload) || payload;

                const invKey = C.cleanInvKey(savedInv.invoiceNo || savedInv.id);
                const idx = allEnrichedInvoices.findIndex(x => C.cleanInvKey(x.invoiceNo || x.id) === invKey);
                if (idx >= 0) {
                    allEnrichedInvoices[idx] = savedInv;
                }
                updateSummaryAndCounts();
                renderList();
                closeSettleBalanceModal();

                showToast(
                    newBal <= 0 ? 'Balance Settled' : 'Partial Balance Paid',
                    newBal <= 0
                        ? `Settled ₹${paidAmt.toFixed(2)} via ${mode}. Accounts updated.`
                        : `Paid ₹${paidAmt.toFixed(2)} via ${mode}. Remaining: ₹${newBal.toFixed(2)}`,
                    'success'
                );

                if (shouldOpenInv) {
                    openInvoiceModal(savedInv);
                }
            } catch (err) {
                if (settleErrorMsg) {
                    settleErrorMsg.textContent = err.message || 'Failed to save balance payment.';
                    settleErrorMsg.style.display = 'block';
                }
            } finally {
                confirmSettleBalanceBtn.disabled = false;
                confirmSettleBalanceBtn.innerHTML = '<span>✓</span> Confirm Balance Paid';
            }
        });
    }

    function buildEnrichedList(snapshot) {
        const patients = (snapshot && snapshot.patients) || [];
        const rawInvs = (snapshot && snapshot.invoices) || [];
        const seen = new Set();
        const result = [];

        const pushInv = (inv, pat) => {
            const norm = C.resolveInvoicePaymentDetails(inv, pat) || C.normalizeInvoiceRecord(inv, pat);
            if (!norm || C.parseNum(norm.totalAmount) <= 0) return;
            const k = C.cleanInvKey(norm.invoiceNo || norm.id);
            const dedupeKey = k && k !== 'sheet' && k !== 'inv-sheet'
                ? k
                : `${(norm.fullName || '').toLowerCase()}_${norm.date}_${norm.totalAmount}`;
            if (seen.has(dedupeKey)) return;
            seen.add(dedupeKey);
            result.push(norm);
        };

        rawInvs.forEach(inv => pushInv(inv, null));
        patients.forEach(p => {
            (p.invoices || []).forEach(inv => pushInv(inv, p));
            (p.visits || []).forEach(v => {
                if (C.parseNum(v.totalAmount) > 0 || C.parseNum(v.advancePayment) > 0 || C.parseNum(v.balanceRemaining) > 0) {
                    pushInv(v, p);
                }
            });
        });

        result.sort((a, b) => {
            const kA = C.sortableDateTimeKey(a.timestamp || a.date || '');
            const kB = C.sortableDateTimeKey(b.timestamp || b.date || '');
            if (kB !== kA) return kB.localeCompare(kA);
            return (b.invoiceNo || '').localeCompare(a.invoiceNo || '');
        });
        return result;
    }

    function getFilteredList() {
        const q = (searchInput ? searchInput.value : '').trim().toLowerCase();
        const qDigits = C.digitsOnly(q);

        return allEnrichedInvoices.filter(inv => {
            const adv = C.parseNum(inv.advancePayment);
            const bal = C.parseNum(inv.balanceRemaining);
            if (activeFilter === 'adv_or_bal' && adv <= 0 && bal <= 0) return false;
            if (activeFilter === 'balance_due' && bal <= 0) return false;
            if (activeFilter === 'advance_paid' && adv <= 0) return false;

            if (!q) return true;
            const name = (inv.fullName || inv.patientName || '').toLowerCase();
            const phone = (inv.phone || '').toString();
            const digits = C.digitsOnly(phone);
            const op = (inv.opNumber || '').toLowerCase();
            const bill = (inv.invoiceNo || inv.id || '').toLowerCase();
            const doc = (inv.doctorConsulted || '').toLowerCase();
            const treat = (inv.treatment || '').toLowerCase();
            return name.includes(q) || phone.includes(q) || op.includes(q) || bill.includes(q) ||
                doc.includes(q) || treat.includes(q) || (qDigits.length >= 3 && digits.includes(qDigits));
        });
    }

    function updateSummaryAndCounts() {
        const advOrBal = allEnrichedInvoices.filter(i => C.parseNum(i.advancePayment) > 0 || C.parseNum(i.balanceRemaining) > 0);
        const balDue = allEnrichedInvoices.filter(i => C.parseNum(i.balanceRemaining) > 0);
        const advPaid = allEnrichedInvoices.filter(i => C.parseNum(i.advancePayment) > 0);

        const totalAdv = allEnrichedInvoices.reduce((s, i) => s + C.parseNum(i.advancePayment), 0);
        const totalBal = allEnrichedInvoices.reduce((s, i) => s + C.parseNum(i.balanceRemaining), 0);

        if (advTotalAmountEl) advTotalAmountEl.textContent = `₹${totalAdv.toFixed(2)}`;
        if (balTotalAmountEl) balTotalAmountEl.textContent = `₹${totalBal.toFixed(2)}`;
        if (countAdvBalPill) countAdvBalPill.textContent = advOrBal.length;
        if (countBalDuePill) countBalDuePill.textContent = balDue.length;
        if (countAdvPaidPill) countAdvPaidPill.textContent = advPaid.length;
        if (countAllInvPill) countAllInvPill.textContent = allEnrichedInvoices.length;
    }

    function renderList() {
        if (!listContainer) return;
        const filtered = getFilteredList();
        if (advBalCountBadge) advBalCountBadge.textContent = filtered.length;
        if (summaryCounterEl) summaryCounterEl.textContent = `Showing ${filtered.length} record(s)`;

        if (filtered.length === 0) {
            listContainer.innerHTML = `
                <div style="text-align: center; padding: 3rem 1.2rem; background: #ffffff; border-radius: 16px; border: 2px dashed #cbd5e1; color: #64748b;">
                    <div style="font-size: 2rem; margin-bottom: 0.6rem;">💰</div>
                    <h3 style="color: #0f172a; margin-bottom: 0.35rem;">No Advance or Balance Records Found</h3>
                    <p style="font-size: 0.9rem;">Try changing the filter or search query, or generate an invoice with an advance amount.</p>
                </div>
            `;
            return;
        }

        listContainer.innerHTML = `
            <div class="invoices-grid">
                ${filtered.map((inv, idx) => {
                    const tot = C.parseNum(inv.totalAmount);
                    const adv = C.parseNum(inv.advancePayment);
                    const bal = C.parseNum(inv.balanceRemaining);
                    return `
                        <div class="inv-card-box">
                            <div class="inv-card-top">
                                <div class="inv-card-title-row">
                                    <span class="inv-badge-no">🧾 ${C.escapeHtml(C.cleanBillNo(inv.invoiceNo))}</span>
                                    <span style="background:${bal > 0 ? '#fee2e2' : '#dcfce7'}; color:${bal > 0 ? '#b91c1c' : '#15803d'}; font-weight:700; padding:2px 8px; border-radius:999px; font-size:0.72rem;">
                                        ${bal > 0 ? 'Balance Due' : 'Settled'}
                                    </span>
                                </div>
                                <div style="font-weight: 800; color: #0f172a; margin-top: 6px; font-size: 1rem;">
                                    ${C.escapeHtml(inv.fullName || inv.patientName || 'Patient')}
                                </div>
                                <div class="inv-card-date">
                                    📅 ${C.escapeHtml(C.formatDisplayDate(inv.date || inv.timestamp))}${inv.opNumber ? ` • ${C.escapeHtml(inv.opNumber)}` : ''}${inv.phone ? ` • 📞 ${C.escapeHtml(inv.phone)}` : ''}
                                </div>
                                <div class="inv-card-doctor">👨‍⚕️ ${C.escapeHtml(inv.doctorConsulted || 'Doctor')}</div>
                                ${inv.treatment ? `<div style="font-size: 0.78rem; color: #0f766e; font-weight: 600; margin-top: 3px;">${C.escapeHtml(inv.treatment)}</div>` : ''}
                                <div style="margin-top: 8px; padding: 8px 10px; background: #f8fafc; border: 1px solid #cbd5e1; border-radius: 8px; display: flex; flex-direction: column; gap: 4px; font-size: 0.84rem;">
                                    <div style="display: flex; justify-content: space-between;">
                                        <span style="color: #475569; font-weight: 600;">Total Billed:</span>
                                        <strong style="color: #0f172a;">₹${tot.toFixed(2)}</strong>
                                    </div>
                                    <div style="display: flex; justify-content: space-between;">
                                        <span style="color: #92400e; font-weight: 700;">Advance Paid:</span>
                                        <strong style="color: #b45309;">₹${adv.toFixed(2)}</strong>
                                    </div>
                                    <div style="display: flex; justify-content: space-between;">
                                        <span style="color: ${bal > 0 ? '#991b1b' : '#166534'}; font-weight: 700;">Balance Remaining:</span>
                                        <strong style="color: ${bal > 0 ? '#dc2626' : '#15803d'};">₹${bal.toFixed(2)}</strong>
                                    </div>
                                    <div style="display: flex; justify-content: space-between; font-size: 0.78rem; color: #64748b; padding-top: 2px; border-top: 1px dashed #e2e8f0;">
                                        <span>Payment Mode:</span>
                                        <strong>${C.escapeHtml(inv.paymentMode || 'Cash')}</strong>
                                    </div>
                                </div>
                            </div>
                            <div class="inv-card-actions" style="margin-top: 8px; flex-wrap: wrap;">
                                ${bal > 0 ? `
                                    <button type="button" class="mini-btn btn-advbal-settle" data-idx="${idx}" style="background:#15803d; color:#ffffff; border:none; font-weight:700;">
                                        <span>💳</span> Balance Paid
                                    </button>
                                ` : ''}
                                <button type="button" class="mini-btn btn-advbal-show-inv" data-idx="${idx}">
                                    <span>🧾</span> ${bal > 0 ? 'Show Invoice' : 'Regenerate Invoice'}
                                </button>
                                <button type="button" class="mini-btn btn-advbal-dl-inv" data-idx="${idx}" style="background:#f1f5f9; color:#334155; border:1px solid #cbd5e1;">
                                    <span>📥</span> Download
                                </button>
                            </div>
                        </div>
                    `;
                }).join('')}
            </div>
        `;

        listContainer.querySelectorAll('.btn-advbal-settle').forEach(btn => {
            btn.addEventListener('click', () => {
                const idx = parseInt(btn.getAttribute('data-idx'), 10);
                if (filtered[idx]) openSettleBalanceModal(filtered[idx]);
            });
        });
        listContainer.querySelectorAll('.btn-advbal-show-inv').forEach(btn => {
            btn.addEventListener('click', () => {
                const idx = parseInt(btn.getAttribute('data-idx'), 10);
                if (filtered[idx]) openInvoiceModal(filtered[idx]);
            });
        });
        listContainer.querySelectorAll('.btn-advbal-dl-inv').forEach(btn => {
            btn.addEventListener('click', () => {
                const idx = parseInt(btn.getAttribute('data-idx'), 10);
                if (filtered[idx]) {
                    C.downloadInvoice(C.resolveInvoicePaymentDetails(filtered[idx]) || filtered[idx]);
                    showToast('Invoice Downloaded', `Saved Invoice ${C.cleanBillNo(filtered[idx].invoiceNo)}`, 'success');
                }
            });
        });
    }

    if (searchInput) {
        searchInput.addEventListener('input', () => {
            if (clearBtn) clearBtn.style.display = searchInput.value.trim() ? 'flex' : 'none';
            renderList();
        });
    }
    if (clearBtn && searchInput) {
        clearBtn.addEventListener('click', () => {
            searchInput.value = '';
            clearBtn.style.display = 'none';
            renderList();
        });
    }
    filterPills.forEach(btn => {
        btn.addEventListener('click', () => {
            filterPills.forEach(b => b.classList.remove('active'));
            btn.classList.add('active');
            activeFilter = btn.getAttribute('data-filter') || 'adv_or_bal';
            renderList();
        });
    });

    if (exportCsvBtn) {
        exportCsvBtn.addEventListener('click', () => {
            const rows = getFilteredList();
            const header = ['Invoice No', 'Date', 'OP No', 'Patient Name', 'Phone', 'Doctor', 'Total Amount', 'Advance Paid', 'Balance Remaining', 'Payment Mode'];
            const csvLines = [header.join(',')];
            rows.forEach(inv => {
                const cells = [
                    C.cleanBillNo(inv.invoiceNo),
                    C.formatDisplayDate(inv.date || inv.timestamp),
                    inv.opNumber || '',
                    inv.fullName || inv.patientName || '',
                    inv.phone || '',
                    inv.doctorConsulted || '',
                    C.parseNum(inv.totalAmount).toFixed(2),
                    C.parseNum(inv.advancePayment).toFixed(2),
                    C.parseNum(inv.balanceRemaining).toFixed(2),
                    inv.paymentMode || 'Cash'
                ].map(v => `"${String(v).replace(/"/g, '""')}"`);
                csvLines.push(cells.join(','));
            });
            const blob = new Blob([csvLines.join('\n')], { type: 'text/csv;charset=utf-8;' });
            const url = URL.createObjectURL(blob);
            const a = document.createElement('a');
            a.href = url;
            a.download = `Advance_Balance_${C.localDateYmd()}.csv`;
            document.body.appendChild(a);
            a.click();
            a.remove();
            setTimeout(() => URL.revokeObjectURL(url), 1000);
        });
    }

    async function loadRecords(force = false) {
        const cached = C.getCachedSnapshot();
        allEnrichedInvoices = buildEnrichedList(cached);
        updateSummaryAndCounts();
        renderList();

        if (loaderEl) loaderEl.style.display = 'block';
        if (refreshBtn) refreshBtn.disabled = true;
        try {
            const snap = await C.syncAllFromCloud({ force });
            allEnrichedInvoices = buildEnrichedList(snap);
            updateSummaryAndCounts();
            renderList();
        } catch (err) {
            console.error('Advance & Balance sync notice:', err);
        } finally {
            if (loaderEl) loaderEl.style.display = 'none';
            if (refreshBtn) refreshBtn.disabled = false;
        }
    }

    if (refreshBtn) refreshBtn.addEventListener('click', () => loadRecords(true));
    loadRecords(false);
});

