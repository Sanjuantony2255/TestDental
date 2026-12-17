/**
 * Manjaly Multi Speciality Dental Care
 * Accounts & Revenue Dashboard Controller (Mirrors Flutter AccountsScreen)
 */
document.addEventListener('DOMContentLoaded', () => {
    const C = window.ClinicCore;

    const accountsLoader = document.getElementById('accountsLoader');
    const accountsMessage = document.getElementById('accountsMessage');
    const refreshAccountsBtn = document.getElementById('refreshAccountsBtn');
    const periodFilterGroup = document.getElementById('periodFilterGroup');
    const activeCategoryPeriodLabel = document.getElementById('activeCategoryPeriodLabel');
    const toastContainer = document.getElementById('toastContainer');

    // Core Stat Cards
    const dailyTotalDisplay = document.getElementById('dailyTotalDisplay');
    const dailyVisitsCount = document.getElementById('dailyVisitsCount');
    const weeklyTotalDisplay = document.getElementById('weeklyTotalDisplay');
    const weeklyVisitsCount = document.getElementById('weeklyVisitsCount');
    const monthlyTotalDisplay = document.getElementById('monthlyTotalDisplay');
    const monthlyVisitsCount = document.getElementById('monthlyVisitsCount');
    const alltimeTotalDisplay = document.getElementById('alltimeTotalDisplay');
    const alltimeVisitsCount = document.getElementById('alltimeVisitsCount');
    const monthNameLabel = document.getElementById('monthNameLabel');

    // Category Cards
    const catConsultationAmount = document.getElementById('catConsultationAmount');
    const catConsultationPercent = document.getElementById('catConsultationPercent');
    const catConsultationBar = document.getElementById('catConsultationBar');
    const catConsultationCount = document.getElementById('catConsultationCount');
    const catConsultationAvg = document.getElementById('catConsultationAvg');

    const catXrayAmount = document.getElementById('catXrayAmount');
    const catXrayPercent = document.getElementById('catXrayPercent');
    const catXrayBar = document.getElementById('catXrayBar');
    const catXrayCount = document.getElementById('catXrayCount');
    const catXrayAvg = document.getElementById('catXrayAvg');

    const catPharmacyAmount = document.getElementById('catPharmacyAmount');
    const catPharmacyPercent = document.getElementById('catPharmacyPercent');
    const catPharmacyBar = document.getElementById('catPharmacyBar');
    const catPharmacyCount = document.getElementById('catPharmacyCount');
    const catPharmacyAvg = document.getElementById('catPharmacyAvg');

    // Payment Modes
    const totalPaymentModeSum = document.getElementById('totalPaymentModeSum');
    const payCashAmount = document.getElementById('payCashAmount');
    const payCashCount = document.getElementById('payCashCount');
    const payUpiAmount = document.getElementById('payUpiAmount');
    const payUpiCount = document.getElementById('payUpiCount');
    const payCardAmount = document.getElementById('payCardAmount');
    const payCardCount = document.getElementById('payCardCount');
    const payPendingAmount = document.getElementById('payPendingAmount');
    const payPendingCount = document.getElementById('payPendingCount');

    // Ledger
    const ledgerTableBody = document.getElementById('ledgerTableBody');
    const ledgerSearchInput = document.getElementById('ledgerSearchInput');
    const paymentFilterSelect = document.getElementById('paymentFilterSelect');
    const paymentFilterCustomInput = document.getElementById('paymentFilterCustomInput');
    const printReportBtn = document.getElementById('printReportBtn');
    const exportCsvBtn = document.getElementById('exportCsvBtn');

    // Invoice Modal
    const invoiceModalOverlay = document.getElementById('invoiceModalOverlay');
    const closeInvoiceModalBtn = document.getElementById('closeInvoiceModalBtn');
    const doneInvoiceBtn = document.getElementById('doneInvoiceBtn');
    const printInvoiceBtn = document.getElementById('printInvoiceBtn');
    const downloadInvoiceBtn = document.getElementById('downloadInvoiceBtn');
    const shareWhatsappBtn = document.getElementById('shareWhatsappBtn');
    const invoicePaper = document.getElementById('invoicePaper');
    const toggleBwModeBtn = document.getElementById('toggleBwModeBtn');

    let currentAccountsData = null;
    let currentSelectedPeriod = 'all';
    let allLedgerTransactions = [];
    let currentOpenedInvoice = null;

    const now = new Date();
    const monthNames = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"];
    if (monthNameLabel) monthNameLabel.textContent = `${monthNames[now.getMonth()]} ${now.getFullYear()}`;

    function showToast(title, message, type = 'success') {
        if (!toastContainer) return;
        const toast = document.createElement('div');
        toast.className = `toast-item ${type}`;
        toast.innerHTML = `
            <div class="toast-icon">✓</div>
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
        const resolved = C.resolveInvoicePaymentDetails(inv) || inv;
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

    if (periodFilterGroup) {
        periodFilterGroup.querySelectorAll('.period-pill-btn').forEach(btn => {
            btn.addEventListener('click', () => {
                periodFilterGroup.querySelectorAll('.period-pill-btn').forEach(b => b.classList.remove('active'));
                btn.classList.add('active');
                currentSelectedPeriod = btn.getAttribute('data-period');
                updateCategoryBreakdown();
                filterAndRenderLedger();
            });
        });
    }

    if (refreshAccountsBtn) refreshAccountsBtn.addEventListener('click', () => loadAccountsData(true));
    if (ledgerSearchInput) ledgerSearchInput.addEventListener('input', filterAndRenderLedger);
    if (paymentFilterSelect) {
        paymentFilterSelect.addEventListener('change', () => {
            if (paymentFilterCustomInput) {
                const isCustom = paymentFilterSelect.value === 'custom';
                paymentFilterCustomInput.style.display = isCustom ? 'inline-block' : 'none';
                if (isCustom) paymentFilterCustomInput.focus();
            }
            filterAndRenderLedger();
        });
    }
    if (paymentFilterCustomInput) paymentFilterCustomInput.addEventListener('input', filterAndRenderLedger);
    if (printReportBtn) printReportBtn.addEventListener('click', () => window.print());
    if (exportCsvBtn) exportCsvBtn.addEventListener('click', exportTransactionsCsv);

    // Only bills that really include a category count as a consultation, X-ray or pharmacy sale.
    function countCategories(bucket, consult, xray, pharm) {
        bucket.consultationCount = (bucket.consultationCount || 0) + (consult > 0 ? 1 : 0);
        bucket.xrayCount = (bucket.xrayCount || 0) + (xray > 0 ? 1 : 0);
        bucket.pharmacyCount = (bucket.pharmacyCount || 0) + (pharm > 0 ? 1 : 0);
    }

    function computeAccountsFromInvoices(invoicesList) {
        const nowDate = new Date();
        const todayStr = C.localDateYmd(nowDate);
        const monthPrefix = todayStr.slice(0, 7);

        const dayOfWeek = nowDate.getDay();
        const diffToMonday = (dayOfWeek === 0 ? -6 : 1) - dayOfWeek;
        const monday = new Date(nowDate.getFullYear(), nowDate.getMonth(), nowDate.getDate() + diffToMonday);
        const mondayStr = C.localDateYmd(monday);

        const daily = { total: 0, consultation: 0, xray: 0, pharmacy: 0, count: 0 };
        const weekly = { total: 0, consultation: 0, xray: 0, pharmacy: 0, count: 0 };
        const monthly = { total: 0, consultation: 0, xray: 0, pharmacy: 0, count: 0 };
        const allTime = { total: 0, consultation: 0, xray: 0, pharmacy: 0, count: 0 };
        const paymentModes = { Cash: 0, UPI: 0, Card: 0, Pending: 0, Other: 0 };
        const transactions = [];

        (invoicesList || []).forEach(inv => {
            const dateStr = C.normalizeYmd(inv.date || inv.timestamp) || '';
            const consult = C.parseNum(inv.consultationCharge);
            const xray = C.parseNum(inv.xrayCharge);
            const pharm = C.parseNum(inv.pharmacyCharge);
            const tot = C.parseNum(inv.totalAmount);
            if (tot <= 0 && consult <= 0 && xray <= 0 && pharm <= 0) return;

            const pMode = (inv.paymentMode || 'Cash').trim();

            allTime.total += tot;
            allTime.consultation += consult;
            allTime.xray += xray;
            allTime.pharmacy += pharm;
            allTime.count++;
            countCategories(allTime, consult, xray, pharm);

            paymentModes[C.paymentGroup(pMode)] += tot;

            if (dateStr === todayStr) {
                daily.total += tot;
                daily.consultation += consult;
                daily.xray += xray;
                daily.pharmacy += pharm;
                daily.count++;
                countCategories(daily, consult, xray, pharm);
            }
            if (dateStr && dateStr >= mondayStr && dateStr <= todayStr) {
                weekly.total += tot;
                weekly.consultation += consult;
                weekly.xray += xray;
                weekly.pharmacy += pharm;
                weekly.count++;
                countCategories(weekly, consult, xray, pharm);
            }
            if (dateStr && dateStr.startsWith(monthPrefix)) {
                monthly.total += tot;
                monthly.consultation += consult;
                monthly.xray += xray;
                monthly.pharmacy += pharm;
                monthly.count++;
                countCategories(monthly, consult, xray, pharm);
            }

            transactions.push({
                ...inv,
                dateStr,
                date: inv.date || dateStr
            });
        });

        transactions.sort((a, b) => (b.dateStr || b.date || '').localeCompare(a.dateStr || a.date || ''));

        return {
            status: 'success',
            daily,
            weekly,
            monthly,
            allTime,
            paymentModes,
            transactions,
            todayDate: todayStr,
            mondayDate: mondayStr,
            currentMonth: monthPrefix
        };
    }

    async function loadAccountsData(force = false) {
        const role = (window.DentalPortal && window.DentalPortal.getRole)
            ? window.DentalPortal.getRole()
            : (sessionStorage.getItem('dental_user_role') || 'staff');
        if (role !== 'admin') {
            showLoader(false);
            return;
        }

        // Render cached snapshot immediately
        const cached = C.getCachedSnapshot();
        if (cached.invoices.length > 0 && !currentAccountsData) {
            currentAccountsData = computeAccountsFromInvoices(cached.invoices);
            allLedgerTransactions = currentAccountsData.transactions;
            renderDashboardOverview();
            updateCategoryBreakdown();
            filterAndRenderLedger();
        }

        showLoader(true);
        hideMessage();

        try {
            const snap = await C.syncAllFromCloud({ force });
            currentAccountsData = computeAccountsFromInvoices(snap.invoices || []);
            allLedgerTransactions = currentAccountsData.transactions;

            renderDashboardOverview();
            updateCategoryBreakdown();
            filterAndRenderLedger();
        } catch (err) {
            console.error('Accounts loading error:', err);
            showMessage('Showing cached financial records (check network connection).', 'error');
        } finally {
            showLoader(false);
        }
    }

    function renderDashboardOverview() {
        if (!currentAccountsData) return;
        const d = currentAccountsData.daily || { total: 0, count: 0 };
        const w = currentAccountsData.weekly || { total: 0, count: 0 };
        const m = currentAccountsData.monthly || { total: 0, count: 0 };
        const a = currentAccountsData.allTime || { total: 0, count: 0 };

        dailyTotalDisplay.textContent = `₹${(d.total || 0).toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}`;
        dailyVisitsCount.textContent = `${d.count || 0} invoice${d.count === 1 ? '' : 's'}`;

        weeklyTotalDisplay.textContent = `₹${(w.total || 0).toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}`;
        weeklyVisitsCount.textContent = `${w.count || 0} invoice${w.count === 1 ? '' : 's'}`;

        monthlyTotalDisplay.textContent = `₹${(m.total || 0).toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}`;
        monthlyVisitsCount.textContent = `${m.count || 0} invoice${m.count === 1 ? '' : 's'}`;

        alltimeTotalDisplay.textContent = `₹${(a.total || 0).toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}`;
        alltimeVisitsCount.textContent = `${a.count || 0} total visit${a.count === 1 ? '' : 's'}`;

        renderPaymentModes();
    }

    function updateCategoryBreakdown() {
        if (!currentAccountsData) return;

        let activeMetrics = currentAccountsData.allTime;
        let periodName = 'All-Time';
        if (currentSelectedPeriod === 'today') { activeMetrics = currentAccountsData.daily; periodName = 'Today'; }
        else if (currentSelectedPeriod === 'week') { activeMetrics = currentAccountsData.weekly; periodName = 'This Week'; }
        else if (currentSelectedPeriod === 'month') { activeMetrics = currentAccountsData.monthly; periodName = 'This Month'; }

        if (activeCategoryPeriodLabel) activeCategoryPeriodLabel.textContent = periodName;

        const tot = activeMetrics.total || 0;
        const consult = activeMetrics.consultation || 0;
        const xray = activeMetrics.xray || 0;
        const pharm = activeMetrics.pharmacy || 0;
        const consultCount = activeMetrics.consultationCount || 0;
        const xrayCount = activeMetrics.xrayCount || 0;
        const pharmCount = activeMetrics.pharmacyCount || 0;

        const consultPct = tot > 0 ? ((consult / tot) * 100).toFixed(1) : '0';
        const xrayPct = tot > 0 ? ((xray / tot) * 100).toFixed(1) : '0';
        const pharmPct = tot > 0 ? ((pharm / tot) * 100).toFixed(1) : '0';

        catConsultationAmount.textContent = `₹${consult.toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}`;
        catConsultationPercent.textContent = `${consultPct}%`;
        catConsultationBar.style.width = `${Math.min(100, consultPct)}%`;
        catConsultationCount.textContent = consultCount;
        catConsultationAvg.textContent = `₹${consultCount > 0 ? (consult / consultCount).toFixed(2) : '0.00'}`;

        catXrayAmount.textContent = `₹${xray.toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}`;
        catXrayPercent.textContent = `${xrayPct}%`;
        catXrayBar.style.width = `${Math.min(100, xrayPct)}%`;
        catXrayCount.textContent = xrayCount;
        catXrayAvg.textContent = `₹${xrayCount > 0 ? (xray / xrayCount).toFixed(2) : '0.00'}`;

        catPharmacyAmount.textContent = `₹${pharm.toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}`;
        catPharmacyPercent.textContent = `${pharmPct}%`;
        catPharmacyBar.style.width = `${Math.min(100, pharmPct)}%`;
        catPharmacyCount.textContent = pharmCount;
        catPharmacyAvg.textContent = `₹${pharmCount > 0 ? (pharm / pharmCount).toFixed(2) : '0.00'}`;
    }

    function renderPaymentModes() {
        const pm = currentAccountsData.paymentModes || { Cash: 0, UPI: 0, Card: 0, Pending: 0 };
        const cash = pm.Cash || 0;
        const upi = pm.UPI || 0;
        const card = pm.Card || 0;
        const pending = pm.Pending || 0;
        const total = cash + upi + card + pending + (pm.Other || 0);

        payCashAmount.textContent = `₹${cash.toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}`;
        payUpiAmount.textContent = `₹${upi.toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}`;
        payCardAmount.textContent = `₹${card.toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}`;
        payPendingAmount.textContent = `₹${pending.toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}`;

        if (totalPaymentModeSum) {
            totalPaymentModeSum.textContent = `Total Received & Pending: ₹${total.toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}`;
        }

        const countIn = (group) => allLedgerTransactions.filter(t => C.paymentGroup(t.paymentMode) === group).length;
        const cCash = countIn('Cash'), cUpi = countIn('UPI'), cCard = countIn('Card'), cPending = countIn('Pending');

        payCashCount.textContent = `${cCash} transaction${cCash === 1 ? '' : 's'}`;
        payUpiCount.textContent = `${cUpi} transaction${cUpi === 1 ? '' : 's'}`;
        payCardCount.textContent = `${cCard} transaction${cCard === 1 ? '' : 's'}`;
        payPendingCount.textContent = `${cPending} transaction${cPending === 1 ? '' : 's'}`;
    }

    let visibleLedgerTransactions = []; // what the ledger shows now, and what the CSV exports

    function filterAndRenderLedger() {
        if (!ledgerTableBody) return;

        const q = (ledgerSearchInput ? ledgerSearchInput.value : '').toLowerCase().trim();
        const mode = (paymentFilterSelect ? paymentFilterSelect.value : 'all').toLowerCase();

        const todayStr = currentAccountsData ? currentAccountsData.todayDate : '';
        const mondayStr = currentAccountsData ? currentAccountsData.mondayDate : '';
        const monthPrefix = currentAccountsData ? currentAccountsData.currentMonth : '';

        const filtered = allLedgerTransactions.filter(t => {
            if (currentSelectedPeriod === 'today' && t.dateStr !== todayStr) return false;
            if (currentSelectedPeriod === 'week' && !(t.dateStr && t.dateStr >= mondayStr && t.dateStr <= todayStr)) return false;
            if (currentSelectedPeriod === 'month' && !(t.dateStr && t.dateStr.startsWith(monthPrefix))) return false;

            if (mode !== 'all') {
                const tMode = (t.paymentMode || '').toLowerCase();
                if (['cash', 'upi', 'card', 'pending'].includes(mode) && C.paymentGroup(t.paymentMode).toLowerCase() !== mode) return false;
                if (mode === 'custom') {
                    const customQ = (paymentFilterCustomInput ? paymentFilterCustomInput.value : '').trim().toLowerCase();
                    if (customQ && !tMode.includes(customQ)) return false;
                }
            }

            if (q) {
                const pName = (t.fullName || t.patientName || '').toLowerCase();
                const pPhone = (t.phone || '').toLowerCase();
                const doc = (t.doctorConsulted || '').toLowerCase();
                const inv = (t.invoiceNo || '').toLowerCase();
                if (!pName.includes(q) && !pPhone.includes(q) && !doc.includes(q) && !inv.includes(q)) return false;
            }
            return true;
        });

        visibleLedgerTransactions = filtered;

        if (filtered.length === 0) {
            ledgerTableBody.innerHTML = `
                <tr>
                    <td colspan="10" style="text-align: center; padding: 2.5rem; color: #64748b;">
                        <span>🧾 No billing transactions found matching your criteria.</span>
                    </td>
                </tr>
            `;
            return;
        }

        ledgerTableBody.innerHTML = filtered.map((t, idx) => {
            const consult = C.parseNum(t.consultationCharge);
            const xray = C.parseNum(t.xrayCharge);
            const pharm = C.parseNum(t.pharmacyCharge);
            const tot = C.parseNum(t.totalAmount);

            let badgeStyle = 'background: #dcfce7; color: #15803d;';
            const group = C.paymentGroup(t.paymentMode);
            if (group === 'Pending') badgeStyle = 'background: #fee2e2; color: #b91c1c;';
            else if (group === 'UPI') badgeStyle = 'background: #e0f2fe; color: #0284c7;';
            else if (group === 'Card') badgeStyle = 'background: #f3e8ff; color: #7c3aed;';

            return `
                <tr>
                    <td style="font-weight: 500;">${C.escapeHtml(C.formatDisplayDate(t.dateStr || t.date))}</td>
                    <td style="font-weight: 700; color: #1e3a8a;">${C.escapeHtml(C.cleanBillNo(t.invoiceNo))}</td>
                    <td>
                        <strong>${C.escapeHtml(t.fullName || t.patientName || 'Patient')}</strong>
                        ${t.phone ? `<div style="font-size: 0.78rem; color: #64748b;">${C.escapeHtml(t.phone)}</div>` : ''}
                        ${(C.parseNum(t.advancePayment) > 0 || C.parseNum(t.balanceRemaining) > 0)
                            ? `<div style="font-size: 0.74rem; font-weight: 700; color: ${C.parseNum(t.balanceRemaining) > 0 ? '#b45309' : '#15803d'}; margin-top: 2px;">Adv: ₹${C.parseNum(t.advancePayment).toFixed(2)} • Bal: ₹${C.parseNum(t.balanceRemaining).toFixed(2)}${C.parseNum(t.balanceRemaining) <= 0 ? ' (Settled)' : ''}</div>`
                            : ''}
                    </td>
                    <td>${C.escapeHtml(t.doctorConsulted || 'Doctor')}</td>
                    <td class="amount-col">₹${consult.toFixed(2)}</td>
                    <td class="amount-col">₹${xray.toFixed(2)}</td>
                    <td class="amount-col">₹${pharm.toFixed(2)}</td>
                    <td class="amount-col total-col">₹${tot.toFixed(2)}</td>
                    <td>
                        <span style="display: inline-block; padding: 2px 8px; border-radius: 12px; font-size: 0.75rem; font-weight: 700; ${badgeStyle}">
                            ${C.escapeHtml(t.paymentMode || 'Cash')}
                        </span>
                    </td>
                    <td>
                        <div style="display:flex; gap:4px;">
                            <button type="button" class="mini-btn btn-acc-show-inv" data-idx="${idx}" style="background: #0d9488; color: white; padding: 4px 10px; border-radius: 6px; font-size: 0.78rem; border: none; cursor: pointer; font-weight: 700;" title="Show Invoice">
                                <span>🧾</span> Invoice
                            </button>
                            <button type="button" class="mini-btn btn-acc-dl-inv" data-idx="${idx}" style="background: #f1f5f9; color: #334155; padding: 4px 8px; border-radius: 6px; font-size: 0.78rem; border: 1px solid #cbd5e1; cursor: pointer; font-weight: 700;" title="Download Invoice">
                                📥
                            </button>
                        </div>
                    </td>
                </tr>
            `;
        }).join('');

        ledgerTableBody.querySelectorAll('.btn-acc-show-inv').forEach(btn => {
            btn.addEventListener('click', () => {
                const i = parseInt(btn.getAttribute('data-idx'), 10);
                if (filtered[i]) openInvoiceModal(filtered[i]);
            });
        });

        ledgerTableBody.querySelectorAll('.btn-acc-dl-inv').forEach(btn => {
            btn.addEventListener('click', () => {
                const i = parseInt(btn.getAttribute('data-idx'), 10);
                if (filtered[i]) {
                    C.downloadInvoice(filtered[i]);
                    showToast('Invoice Downloaded', `Saved Invoice ${C.cleanBillNo(filtered[i].invoiceNo)}`, 'success');
                }
            });
        });
    }

    function exportTransactionsCsv() {
        if (visibleLedgerTransactions.length === 0) {
            alert('No transaction records available to export for the chosen filters.');
            return;
        }
        const money = (v) => C.parseNum(v).toFixed(2);
        const rows = visibleLedgerTransactions.map(t => [
            t.dateStr || t.date || '',
            t.invoiceNo || '',
            t.fullName || t.patientName || '',
            t.phone || '',
            t.doctorConsulted || '',
            t.treatment || '',
            money(t.treatmentCharge),
            money(t.consultationCharge),
            money(t.xrayCharge),
            money(t.pharmacyCharge),
            money(t.totalAmount),
            money(t.advancePayment),
            money(t.balanceRemaining),
            t.paymentMode || 'Cash'
        ]);
        C.downloadCsv(`DentalCare_Financial_Report_${C.localDateYmd()}.csv`, [
            ['Date', 'Invoice No', 'Patient Name', 'Phone', 'Doctor Consulted', 'Treatment', 'Treatment Charge (INR)', 'Consultation Charge (INR)', 'X-Ray Charge (INR)', 'Pharmacy Charge (INR)', 'Total Amount (INR)', 'Advance Paid (INR)', 'Balance Remaining (INR)', 'Payment Mode'],
            ...rows
        ]);
    }

    function showLoader(show) {
        if (accountsLoader) accountsLoader.style.display = show ? 'block' : 'none';
        if (refreshAccountsBtn) refreshAccountsBtn.disabled = show;
    }

    let _accountsMsgTimer = null;
    function showMessage(msg, type) {
        if (!accountsMessage) return;
        accountsMessage.textContent = msg;
        accountsMessage.className = `message-banner ${type === 'error' ? 'error' : 'success'}`;
        accountsMessage.style.display = 'block';
        if (_accountsMsgTimer) clearTimeout(_accountsMsgTimer);
        _accountsMsgTimer = setTimeout(() => { if (accountsMessage) accountsMessage.style.display = 'none'; }, 4000);
    }

    function hideMessage() {
        if (accountsMessage) accountsMessage.style.display = 'none';
    }

    loadAccountsData(false);
    window.addEventListener('dental_role_changed', (e) => {
        if (e.detail && e.detail.role === 'admin') loadAccountsData(false);
    });

    // Admin Force Delete All Sheet Data
    const forceDeleteAllBtn = document.getElementById('forceDeleteAllBtn');
    const forceDeleteModalOverlay = document.getElementById('forceDeleteModalOverlay');
    const closeForceDeleteModalBtn = document.getElementById('closeForceDeleteModalBtn');
    const cancelForceDeleteBtn = document.getElementById('cancelForceDeleteBtn');
    const forceDeleteForm = document.getElementById('forceDeleteForm');
    const forceDeleteAdminPwd = document.getElementById('forceDeleteAdminPwd');
    const toggleForceDeletePwdBtn = document.getElementById('toggleForceDeletePwdBtn');
    const forceDeletePwdError = document.getElementById('forceDeletePwdError');
    const confirmForceDeleteBtn = document.getElementById('confirmForceDeleteBtn');

    function openForceDeleteModal() {
        const role = (window.DentalPortal && window.DentalPortal.getRole)
            ? window.DentalPortal.getRole()
            : (sessionStorage.getItem('dental_user_role') || 'staff');
        if (role !== 'admin') {
            showToast('Admin Only', 'Switch to Admin mode first.', 'error');
            return;
        }
        if (forceDeleteAdminPwd) forceDeleteAdminPwd.value = '';
        if (forceDeletePwdError) { forceDeletePwdError.style.display = 'none'; forceDeletePwdError.textContent = ''; }
        if (forceDeleteModalOverlay) forceDeleteModalOverlay.classList.add('active');
        if (forceDeleteAdminPwd) setTimeout(() => forceDeleteAdminPwd.focus(), 60);
    }

    function closeForceDeleteModal() {
        if (forceDeleteModalOverlay) forceDeleteModalOverlay.classList.remove('active');
    }

    if (forceDeleteAllBtn) forceDeleteAllBtn.addEventListener('click', openForceDeleteModal);
    if (closeForceDeleteModalBtn) closeForceDeleteModalBtn.addEventListener('click', closeForceDeleteModal);
    if (cancelForceDeleteBtn) cancelForceDeleteBtn.addEventListener('click', closeForceDeleteModal);
    if (forceDeleteModalOverlay) {
        forceDeleteModalOverlay.addEventListener('click', (e) => {
            if (e.target === forceDeleteModalOverlay) closeForceDeleteModal();
        });
    }
    if (toggleForceDeletePwdBtn && forceDeleteAdminPwd) {
        toggleForceDeletePwdBtn.addEventListener('click', () => {
            const isPwd = forceDeleteAdminPwd.type === 'password';
            forceDeleteAdminPwd.type = isPwd ? 'text' : 'password';
            toggleForceDeletePwdBtn.textContent = isPwd ? '🙈' : '👁️';
        });
    }
    if (forceDeleteForm) {
        forceDeleteForm.addEventListener('submit', async (e) => {
            e.preventDefault();
            const pwd = (forceDeleteAdminPwd ? forceDeleteAdminPwd.value : '').trim();
            // The password itself is checked by Apps Script, which may have its own private one.
            if (!pwd) {
                if (forceDeletePwdError) {
                    forceDeletePwdError.textContent = 'Enter the admin password.';
                    forceDeletePwdError.style.display = 'block';
                }
                return;
            }
            if (confirmForceDeleteBtn) {
                confirmForceDeleteBtn.disabled = true;
                confirmForceDeleteBtn.textContent = 'Deleting...';
            }
            if (forceDeletePwdError) forceDeletePwdError.style.display = 'none';
            try {
                const res = await C.forceDeleteAllData(pwd);
                closeForceDeleteModal();
                currentAccountsData = computeAccountsFromInvoices([]);
                allLedgerTransactions = [];
                renderDashboardOverview();
                updateCategoryBreakdown();
                filterAndRenderLedger();
                showToast('Sheet Cleared', res.message || 'All Google Sheet data deleted.', 'success');
                showMessage(res.message || 'All Google Sheet data deleted successfully.', 'success');
            } catch (err) {
                if (forceDeletePwdError) {
                    forceDeletePwdError.textContent = err.message || 'Could not delete Google Sheet data.';
                    forceDeletePwdError.style.display = 'block';
                }
            } finally {
                if (confirmForceDeleteBtn) {
                    confirmForceDeleteBtn.disabled = false;
                    confirmForceDeleteBtn.textContent = 'Delete All Data';
                }
            }
        });
    }
});
