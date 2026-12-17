/**
 * Manjaly Multi Speciality Dental Care
 * Search Patient Records, Invoices & Clinical History Controller (Mirrors Flutter App)
 */
document.addEventListener('DOMContentLoaded', () => {
    const C = window.ClinicCore;
    const SCRIPT_URL = C.SCRIPT_URL;

    // Search Controls
    const searchBtn = document.getElementById('searchBtn');
    const searchQuery = document.getElementById('searchQuery');
    const searchClearBtn = document.getElementById('searchClearBtn');
    const searchLoader = document.getElementById('searchLoader');
    const searchSkeleton = document.getElementById('searchSkeleton');
    const searchMessage = document.getElementById('searchMessage');
    const searchResults = document.getElementById('searchResults');
    const searchEmptyState = document.getElementById('searchEmptyState');
    const emptyStateText = document.getElementById('emptyStateText');
    const toastContainer = document.getElementById('toastContainer');

    // Browse Overview (Shown before searching - mirrors Flutter SearchRecordsScreen)
    const searchBrowseOverview = document.getElementById('searchBrowseOverview');
    const searchBrowseList = document.getElementById('searchBrowseList');
    const browseOverviewCount = document.getElementById('browseOverviewCount');
    const refreshSearchOverviewBtn = document.getElementById('refreshSearchOverviewBtn');

    // Recent Searches & Filter Chips
    const recentSearchesBox = document.getElementById('recentSearchesBox');
    const recentSearchesList = document.getElementById('recentSearchesList');
    const filterChips = document.querySelectorAll('.search-filter-chip');
    let currentFilter = 'all';

    // Patient Summary Hero Elements
    const heroAvatar = document.getElementById('heroAvatar');
    const heroPatientName = document.getElementById('heroPatientName');
    const heroPhone = document.getElementById('heroPhone');
    const heroEmail = document.getElementById('heroEmail');
    const heroGender = document.getElementById('heroGender');
    const heroDob = document.getElementById('heroDob');
    const heroOp = document.getElementById('heroOp');
    const heroVisitsCount = document.getElementById('heroVisitsCount');
    const heroTotalBilled = document.getElementById('heroTotalBilled');

    // Profile, Invoices & Timeline Elements
    const profileGrid = document.getElementById('profileGrid');
    const visitTimeline = document.getElementById('visitTimeline');
    const patientInvoicesList = document.getElementById('patientInvoicesList');
    const printBtn = document.getElementById('printBtn');
    const patientSelectorBar = document.getElementById('patientSelectorBar');
    const patientSelectorPills = document.getElementById('patientSelectorPills');
    const btnNewPatientInvoice = document.getElementById('btnNewPatientInvoice');

    // View Invoice Modal Elements
    const invoiceModalOverlay = document.getElementById('invoiceModalOverlay');
    const closeInvoiceModalBtn = document.getElementById('closeInvoiceModalBtn');
    const doneInvoiceBtn = document.getElementById('doneInvoiceBtn');
    const printInvoiceBtn = document.getElementById('printInvoiceBtn');
    const downloadInvoiceBtn = document.getElementById('downloadInvoiceBtn');
    const shareWhatsappBtn = document.getElementById('shareWhatsappBtn');
    const editInvoiceChargesBtn = document.getElementById('editInvoiceChargesBtn');
    const invoicePaper = document.getElementById('invoicePaper');
    const toggleBwModeBtn = document.getElementById('toggleBwModeBtn');

    // Create / Edit Invoice Modal Elements
    const createInvoiceModalOverlay = document.getElementById('createInvoiceModalOverlay');
    const closeCreateInvModalBtn = document.getElementById('closeCreateInvModalBtn');
    const cancelCreateInvBtn = document.getElementById('cancelCreateInvBtn');
    const createInvoiceForm = document.getElementById('createInvoiceForm');
    const createInvTreatment = document.getElementById('createInvTreatment');
    const createInvTreatmentCharge = document.getElementById('createInvTreatmentCharge');
    const createInvTreatmentNos = document.getElementById('createInvTreatmentNos');
    const createInvDate = document.getElementById('createInvDate');
    const createInvDoctor = document.getElementById('createInvDoctor');
    const createInvConsultation = document.getElementById('createInvConsultation');
    const createInvXray = document.getElementById('createInvXray');
    const createInvPharmacy = document.getElementById('createInvPharmacy');
    const addCreateInvCustomBtn = document.getElementById('addCreateInvCustomBtn');
    const createInvCustomChargesList = document.getElementById('createInvCustomChargesList');
    const createInvPaymentMode = document.getElementById('createInvPaymentMode');
    const createInvPaymentModeCustomGroup = document.getElementById('createInvPaymentModeCustomGroup');
    const createInvPaymentModeCustom = document.getElementById('createInvPaymentModeCustom');
    const createInvAdvancePayment = document.getElementById('createInvAdvancePayment');
    const createInvBalanceRemaining = document.getElementById('createInvBalanceRemaining');
    const createInvDisplayTotal = document.getElementById('createInvDisplayTotal');
    const submitCreateInvBtn = document.getElementById('submitCreateInvBtn');
    const createInvLoader = document.getElementById('createInvLoader');

    let currentSelectedInvoice = null;
    let pendingInvoiceVisit = null;
    let editingInvoiceNo = null;
    let currentPatientProfile = null;
    let currentPatientVisits = [];
    let cachedInvoicesList = [];
    let cachedVisitsList = [];
    let cloudSnapshot = C.getCachedSnapshot();

    // Populate datalist for treatment autocomplete in Create/Edit Invoice modal
    if (createInvTreatment) {
        let dl = document.getElementById('createInvTreatmentsList');
        if (!dl) {
            dl = document.createElement('datalist');
            dl.id = 'createInvTreatmentsList';
            dl.innerHTML = C.CLINIC_TREATMENTS.map(t => `<option value="${C.escapeHtml(t)}">`).join('');
            document.body.appendChild(dl);
        }
        createInvTreatment.addEventListener('change', () => {
            const fee = C.TREATMENT_SUGGESTED_FEES[createInvTreatment.value.trim()];
            if (fee !== undefined && createInvTreatmentCharge && (!createInvTreatmentCharge.value || parseFloat(createInvTreatmentCharge.value) === 0)) {
                createInvTreatmentCharge.value = fee;
                calculateCreateInvTotal();
            }
        });
    }

    // 1. Toast Notification Helper
    function showToast(title, message, type = 'success') {
        if (!toastContainer) return;
        const toast = document.createElement('div');
        toast.className = `toast-item ${type}`;
        const iconSymbol = type === 'success' ? '✓' : (type === 'info' ? 'ℹ️' : '⚠️');
        toast.innerHTML = `
            <div class="toast-icon">${iconSymbol}</div>
            <div class="toast-body">
                <div class="toast-title">${C.escapeHtml(title)}</div>
                <div class="toast-msg">${C.escapeHtml(message)}</div>
            </div>
            <button type="button" class="toast-close-btn" aria-label="Close notification">&times;</button>
            <div class="toast-progress"></div>
        `;
        toastContainer.appendChild(toast);
        const closeBtn = toast.querySelector('.toast-close-btn');
        const dismiss = () => {
            toast.classList.add('closing');
            setTimeout(() => toast.remove(), 250);
        };
        if (closeBtn) closeBtn.addEventListener('click', dismiss);
        setTimeout(dismiss, 4000);
    }

    // 2. Render Browse Overview (All Patients & Invoices before search)
    function renderBrowseOverview(snapshot) {
        if (!searchBrowseList || !searchBrowseOverview) return;
        const patients = (snapshot && snapshot.patients) || [];
        const invoices = (snapshot && snapshot.invoices) || [];

        if (browseOverviewCount) {
            browseOverviewCount.textContent = `${patients.length} Patients • ${invoices.length} Invoices`;
        }

        if (patients.length === 0 && invoices.length === 0) {
            searchBrowseList.innerHTML = `<div style="text-align:center; padding:1.5rem; color:#64748b;">No cached records yet. Type a name, phone, OP, or invoice number above, or click Sync.</div>`;
            return;
        }

        const recentInvs = invoices.slice(0, 12);
        const recentPats = patients.slice(0, 8);

        let html = '';
        if (recentInvs.length > 0) {
            html += `<div style="font-size:0.82rem; font-weight:800; color:#0f766e; text-transform:uppercase; letter-spacing:0.4px; margin-top:4px;">🧾 Latest Invoices (${invoices.length})</div>`;
            html += `<div class="invoices-grid">`;
            recentInvs.forEach((inv, idx) => {
                const billNo = C.cleanBillNo(inv.invoiceNo || inv.id);
                html += `
                    <div class="inv-card-box">
                        <div class="inv-card-top">
                            <div class="inv-card-title-row">
                                <span class="inv-badge-no">🧾 ${C.escapeHtml(billNo)}</span>
                                <span style="background:#f0fdf4; color:#15803d; font-weight:700; padding:2px 6px; border-radius:4px; font-size:0.72rem;">${C.escapeHtml(inv.paymentMode || 'Cash')}</span>
                            </div>
                            <div style="font-weight:700; color:#0f172a; margin-top:4px;">${C.escapeHtml(inv.fullName || inv.patientName || 'Patient')}</div>
                            <div class="inv-card-date">📅 ${C.escapeHtml(C.formatDisplayDate(inv.date || inv.timestamp))}${inv.opNumber ? ` • ${C.escapeHtml(inv.opNumber)}` : ''}</div>
                            <div class="inv-card-doctor">👨‍⚕️ ${C.escapeHtml(inv.doctorConsulted || 'Doctor')}</div>
                            <div class="inv-card-total-row">
                                <span class="lbl">Total:</span>
                                <span class="val">₹${C.parseNum(inv.totalAmount).toFixed(2)}</span>
                            </div>
                            ${(C.parseNum(inv.advancePayment) > 0 || C.parseNum(inv.balanceRemaining) > 0) ? `
                            <div style="font-size:0.75rem; color:#b45309; font-weight:700; margin-top:4px;">
                                Adv: ₹${C.parseNum(inv.advancePayment).toFixed(2)} • Bal: ₹${C.parseNum(inv.balanceRemaining).toFixed(2)}
                            </div>` : ''}
                        </div>
                        <div class="inv-card-actions">
                            <button type="button" class="mini-btn btn-browse-show-inv" data-inv-idx="${idx}">
                                <span>🧾</span> Show Invoice
                            </button>
                            <button type="button" class="mini-btn btn-browse-dl-inv" data-inv-idx="${idx}" style="background:#f1f5f9; color:#334155; border:1px solid #cbd5e1;">
                                <span>📥</span> Download
                            </button>
                        </div>
                    </div>
                `;
            });
            html += `</div>`;
        }

        if (recentPats.length > 0) {
            html += `<div style="font-size:0.82rem; font-weight:800; color:#1e3a8a; text-transform:uppercase; letter-spacing:0.4px; margin-top:10px;">👥 Patients (${patients.length})</div>`;
            html += `<div style="display:grid; grid-template-columns: repeat(auto-fill, minmax(250px, 1fr)); gap:0.65rem;">`;
            recentPats.forEach((p, pIdx) => {
                html += `
                    <div style="background:#f8fafc; border:1px solid #e2e8f0; border-radius:10px; padding:0.75rem 0.9rem; display:flex; justify-content:space-between; align-items:center; gap:0.5rem;">
                        <div>
                            <div style="font-weight:700; color:#0f172a;">${C.escapeHtml(p.fullName || 'Patient')}</div>
                            <div style="font-size:0.78rem; color:#64748b;">${C.escapeHtml(p.phone || 'N/A')}${p.opNumber ? ` • ${C.escapeHtml(p.opNumber)}` : ''}</div>
                        </div>
                        <button type="button" class="mini-btn btn-browse-open-pat" data-pat-idx="${pIdx}" style="background:#0d9488; color:#fff; border:none; padding:5px 10px; border-radius:6px; font-weight:700; cursor:pointer; font-size:0.76rem;">Open</button>
                    </div>
                `;
            });
            html += `</div>`;
        }

        searchBrowseList.innerHTML = html;

        searchBrowseList.querySelectorAll('.btn-browse-show-inv').forEach(btn => {
            btn.addEventListener('click', () => {
                const idx = parseInt(btn.getAttribute('data-inv-idx'), 10);
                if (recentInvs[idx]) showPastInvoiceModal(recentInvs[idx]);
            });
        });
        searchBrowseList.querySelectorAll('.btn-browse-dl-inv').forEach(btn => {
            btn.addEventListener('click', () => {
                const idx = parseInt(btn.getAttribute('data-inv-idx'), 10);
                if (recentInvs[idx]) {
                    C.downloadInvoice(recentInvs[idx]);
                    showToast('Invoice Downloaded', `Saved Invoice ${C.cleanBillNo(recentInvs[idx].invoiceNo)}`, 'success');
                }
            });
        });
        searchBrowseList.querySelectorAll('.btn-browse-open-pat').forEach(btn => {
            btn.addEventListener('click', () => {
                const idx = parseInt(btn.getAttribute('data-pat-idx'), 10);
                const p = recentPats[idx];
                if (p && searchQuery) {
                    const q = p.phone || p.opNumber || p.fullName;
                    searchQuery.value = q;
                    if (searchClearBtn) searchClearBtn.style.display = 'flex';
                    performSearch(q);
                }
            });
        });
    }

    renderBrowseOverview(cloudSnapshot);
    C.syncAllFromCloud().then(snap => {
        cloudSnapshot = snap;
        renderBrowseOverview(snap);
        loadQuickPatientSuggestions();
    }).catch(() => {});

    if (refreshSearchOverviewBtn) {
        refreshSearchOverviewBtn.addEventListener('click', async () => {
            refreshSearchOverviewBtn.disabled = true;
            refreshSearchOverviewBtn.textContent = '⏳ Syncing...';
            try {
                cloudSnapshot = await C.syncAllFromCloud({ force: true });
                renderBrowseOverview(cloudSnapshot);
                loadQuickPatientSuggestions();
                showToast('Synced', `Loaded ${cloudSnapshot.patients.length} patients and ${cloudSnapshot.invoices.length} invoices`, 'success');
            } catch (e) {
                showToast('Sync Notice', 'Showing cached offline records', 'info');
            } finally {
                refreshSearchOverviewBtn.disabled = false;
                refreshSearchOverviewBtn.textContent = '🔄 Sync';
            }
        });
    }

    // 3. Filter Chips & Clear Button
    filterChips.forEach(chip => {
        chip.addEventListener('click', () => {
            filterChips.forEach(c => c.classList.remove('active'));
            chip.classList.add('active');
            currentFilter = chip.getAttribute('data-filter') || 'all';
            if (searchQuery.value.trim()) performSearch(searchQuery.value.trim());
        });
    });

    if (searchClearBtn && searchQuery) {
        searchQuery.addEventListener('input', () => {
            searchClearBtn.style.display = searchQuery.value.trim() ? 'flex' : 'none';
        });
        searchClearBtn.addEventListener('click', () => {
            searchQuery.value = '';
            searchClearBtn.style.display = 'none';
            searchResults.style.display = 'none';
            searchEmptyState.style.display = 'none';
            if (searchMessage) searchMessage.style.display = 'none';
            if (searchBrowseOverview) searchBrowseOverview.style.display = 'block';
            searchQuery.focus();
        });
    }

    // 4. Recent Searches & Quick Suggestions
    function loadRecentSearches() {
        if (!recentSearchesBox || !recentSearchesList) return;
        const recents = C.readJsonStorage('dental_recent_searches', []);
        if (recents.length > 0) {
            recentSearchesList.innerHTML = '';
            recents.slice(0, 6).forEach(q => {
                const chip = document.createElement('button');
                chip.type = 'button';
                chip.className = 'recent-chip';
                chip.textContent = q;
                chip.addEventListener('click', () => {
                    searchQuery.value = q;
                    if (searchClearBtn) searchClearBtn.style.display = 'flex';
                    performSearch(q);
                });
                recentSearchesList.appendChild(chip);
            });
            recentSearchesBox.style.display = 'flex';
        } else {
            recentSearchesBox.style.display = 'none';
        }
    }

    function saveRecentSearch(q) {
        if (!q || q.length < 2) return;
        let recents = C.readJsonStorage('dental_recent_searches', []);
        recents = recents.filter(item => item.toLowerCase() !== q.toLowerCase());
        recents.unshift(q);
        C.writeJsonStorage('dental_recent_searches', recents.slice(0, 8));
        loadRecentSearches();
    }

    loadRecentSearches();

    function loadQuickPatientSuggestions() {
        const box = document.getElementById('quickSuggestionsBox');
        const list = document.getElementById('quickSuggestionsList');
        if (!box || !list) return;
        const patients = (cloudSnapshot && cloudSnapshot.patients) || C.readJsonStorage(C.STORAGE_KEYS.patients, []);
        if (!Array.isArray(patients) || patients.length === 0) {
            box.style.display = 'none';
            return;
        }
        list.innerHTML = '';
        patients.slice(0, 6).forEach(p => {
            const chip = document.createElement('button');
            chip.type = 'button';
            chip.className = 'quick-sugg-chip';
            const pPhone = p.phone ? `<span class="quick-chip-phone">${C.escapeHtml(p.phone)}</span>` : '';
            chip.innerHTML = `<span class="chip-icon">👤</span> <span class="quick-chip-name">${C.escapeHtml(p.fullName || 'Patient')}</span> ${pPhone}`;
            chip.addEventListener('click', () => {
                if (searchQuery) {
                    searchQuery.value = p.phone || p.fullName;
                    if (searchClearBtn) searchClearBtn.style.display = 'flex';
                    performSearch(searchQuery.value);
                }
            });
            list.appendChild(chip);
        });
        box.style.display = 'flex';
    }
    loadQuickPatientSuggestions();

    // 5. URL Parameters Auto-Search & Auto-Open Invoice
    let autoTargetInvoiceNo = null;
    let autoTargetName = null;
    let shouldAutoOpenInvoice = false;

    try {
        const urlParams = new URLSearchParams(window.location.search);
        const autoQ = urlParams.get('query') || urlParams.get('phone') || urlParams.get('name') || urlParams.get('op') || urlParams.get('invoice') || urlParams.get('q');
        autoTargetInvoiceNo = urlParams.get('invoice');
        autoTargetName = urlParams.get('name');
        shouldAutoOpenInvoice = urlParams.get('openInvoice') === 'true' || Boolean(autoTargetInvoiceNo);

        if (autoQ && searchQuery) {
            searchQuery.value = autoQ;
            if (searchClearBtn) searchClearBtn.style.display = 'flex';
            setTimeout(() => performSearch(autoQ), 120);
        }
    } catch (_) {}

    searchQuery.addEventListener('keypress', (e) => {
        if (e.key === 'Enter') {
            e.preventDefault();
            const q = searchQuery.value.trim();
            if (q) performSearch(q);
        }
    });

    if (searchBtn) {
        searchBtn.addEventListener('click', () => {
            const q = searchQuery.value.trim();
            if (!q) {
                showSearchMessage('Please enter a Patient Name, Phone Number, OP Number, or Invoice Number to search.', 'error');
                return;
            }
            performSearch(q);
        });
    }

    // 6. Search Matcher
    function matchesOpStr(opVal, rawQuery) {
        const op = String(opVal || '').toLowerCase().trim();
        const q = String(rawQuery || '').toLowerCase().trim();
        if (!op || !q) return false;
        if (op.includes(q) || q.includes(op)) return true;
        const opClean = op.replace(/[^a-z0-9]/g, '');
        const qClean = q.replace(/[^a-z0-9]/g, '');
        return qClean.length >= 2 && opClean.length >= 2 && (opClean.includes(qClean) || qClean.includes(opClean));
    }

    function matchSnapshotByQuery(snap, rawQuery) {
        const qLower = rawQuery.toLowerCase().trim();
        const qCleanInv = C.cleanInvKey(rawQuery);
        const qDigits = C.digitsOnly(rawQuery);
        const qDigits10 = C.last10Digits(rawQuery);

        const visits = [];
        const invoices = [];
        const seenVisitKeys = new Set();
        const seenInvKeys = new Set();

        // The same visit can arrive from the sheet, the search service and this device's cache.
        const addVisit = (v) => {
            const keys = [];
            if (v.visitId) keys.push(`vid_${v.visitId}`);
            const invKey = C.cleanInvKey(v.invoiceNo);
            if (isRealInvKey(invKey)) keys.push(`inv_${invKey}`);
            if (keys.length === 0) {
                keys.push(`${v.fullName}_${C.last10Digits(v.phone)}_${C.normalizeYmd(v.date || v.timestamp)}_${C.parseNum(v.totalAmount)}`);
            }
            if (!keys.some(k => seenVisitKeys.has(k))) visits.push(v);
            keys.forEach(k => seenVisitKeys.add(k));
        };
        // Short text would match almost every bill number.
        const matchesInvoiceNo = (key) => Boolean(isRealInvKey(key) && qCleanInv && qCleanInv.length >= 3 &&
            (key.includes(qCleanInv) || (key.length >= 4 && qCleanInv.includes(key))));

        const addInv = (inv) => {
            const k = C.cleanInvKey(inv.invoiceNo || inv.id) || `${inv.patientName}_${inv.date}_${inv.totalAmount}`;
            if (!seenInvKeys.has(k)) {
                seenInvKeys.add(k);
                invoices.push(inv);
            }
        };

        (snap.patients || []).forEach(p => {
            const pName = (p.fullName || '').toLowerCase();
            const pDigits = C.digitsOnly(p.phone);
            const pOp = (p.opNumber || '').toLowerCase().trim();
            const pAddr = (p.address || p.email || '').toLowerCase();

            let patMatched = false;
            if (currentFilter === 'name') {
                patMatched = pName.includes(qLower);
            } else if (currentFilter === 'phone') {
                patMatched = qDigits.length >= 3 && (pDigits.includes(qDigits) || (qDigits10.length >= 4 && pDigits.includes(qDigits10)));
            } else if (currentFilter === 'op') {
                patMatched = matchesOpStr(pOp, qLower);
            } else if (currentFilter === 'invoice') {
                patMatched = false;
            } else {
                patMatched = pName.includes(qLower) || pAddr.includes(qLower) || matchesOpStr(pOp, qLower);
                if (!patMatched && qDigits.length >= 3) {
                    patMatched = pDigits.includes(qDigits) || (qDigits10.length >= 4 && pDigits.includes(qDigits10));
                }
            }

            (p.visits || []).forEach(v => {
                const vInv = C.cleanInvKey(v.invoiceNo);
                const invMatch = matchesInvoiceNo(vInv);
                const docMatch = currentFilter === 'all' && (v.doctorConsulted || '').toLowerCase().includes(qLower);
                if (patMatched || invMatch || docMatch) {
                    addVisit({
                        ...v,
                        fullName: p.fullName,
                        phone: p.phone,
                        email: p.email,
                        address: v.address || p.address || p.email,
                        dob: p.dob,
                        age: p.age,
                        opNumber: p.opNumber || v.opNumber,
                        gender: p.gender
                    });
                }
            });

            (p.invoices || []).forEach(inv => {
                const ik = C.cleanInvKey(inv.invoiceNo || inv.id);
                const invMatch = matchesInvoiceNo(ik);
                if (patMatched || invMatch) {
                    addInv(inv);
                }
            });
        });

        (snap.invoices || []).forEach(inv => {
            const ik = C.cleanInvKey(inv.invoiceNo || inv.id);
            const iName = (inv.fullName || inv.patientName || '').toLowerCase();
            const iDigits = C.digitsOnly(inv.phone);
            const iOp = (inv.opNumber || '').toLowerCase().trim();

            let matched = false;
            if (currentFilter === 'invoice') {
                matched = matchesInvoiceNo(ik);
            } else if (currentFilter === 'name') {
                matched = iName.includes(qLower);
            } else if (currentFilter === 'phone') {
                matched = qDigits.length >= 3 && (iDigits.includes(qDigits) || (qDigits10.length >= 4 && iDigits.includes(qDigits10)));
            } else if (currentFilter === 'op') {
                matched = matchesOpStr(iOp, qLower);
            } else {
                matched = matchesInvoiceNo(ik) ||
                    iName.includes(qLower) ||
                    matchesOpStr(iOp, qLower) ||
                    (qDigits.length >= 3 && (iDigits.includes(qDigits) || (qDigits10.length >= 4 && iDigits.includes(qDigits10))));
            }
            if (matched) addInv(inv);
        });

        return { visits, invoices };
    }

    // 7. Main Search Algorithm (Merges Local Cache + Apps Script Search + Cloud CSV/Directory)
    async function performSearch(rawQuery) {
        if (!rawQuery) return;
        saveRecentSearch(rawQuery);

        searchBtn.disabled = true;
        searchBtn.querySelector('.btn-text').style.display = 'none';
        searchLoader.style.display = 'block';
        if (searchSkeleton) searchSkeleton.style.display = 'block';
        if (searchMessage) searchMessage.style.display = 'none';
        if (searchBrowseOverview) searchBrowseOverview.style.display = 'none';
        searchResults.style.display = 'none';
        searchEmptyState.style.display = 'none';

        try {
            // Query Apps Script search AND unified cloud sync (patients + Invoices CSV + Appointments) in parallel
            const [searchRes, syncRes] = await Promise.allSettled([
                C.fetchWithTimeout(`${SCRIPT_URL}?action=search&query=${encodeURIComponent(rawQuery)}`, {}, 10000).then(r => r.json()).then(C.decodePaymentTags),
                C.syncAllFromCloud()
            ]);

            if (syncRes.status === 'fulfilled' && syncRes.value) {
                cloudSnapshot = syncRes.value;
            } else {
                cloudSnapshot = C.getCachedSnapshot();
            }

            // Merge server search results into snapshot without overwriting local cache!
            const snapCopy = {
                patients: [...(cloudSnapshot.patients || [])],
                invoices: [...(cloudSnapshot.invoices || [])]
            };

            if (searchRes.status === 'fulfilled' && searchRes.value && searchRes.value.status === 'success') {
                const srvVisits = Array.isArray(searchRes.value.data) ? searchRes.value.data : [];
                const srvInvs = Array.isArray(searchRes.value.invoices) ? searchRes.value.invoices : [];
                const extraInvList = srvInvs.map(i => C.normalizeInvoiceRecord(i)).filter(Boolean);
                const extraPat = srvVisits.map(v => ({
                    fullName: v.fullName || v.patientName || '',
                    phone: v.phone || '',
                    email: v.email || v.address || '',
                    address: v.address || v.email || '',
                    dob: v.dob || '',
                    age: v.age || '',
                    opNumber: v.opNumber || '',
                    gender: v.gender || 'Not Specified',
                    doctorConsulted: v.doctorConsulted || '',
                    medicalHistory: v.medicalHistory || '',
                    diseaseHistory: v.diseaseHistory || '',
                    latestVisit: v.timestamp || '',
                    visits: [v],
                    invoices: []
                }));

                // Re-enrich combining cloudSnapshot + search endpoint data + local cache
                const localSnap = C.getCachedSnapshot();
                const mergedAll = [];
                const invBucket = [...snapCopy.invoices, ...extraInvList, ...(localSnap.invoices || [])];
                const patBucket = [...snapCopy.patients, ...extraPat, ...(localSnap.patients || [])];

                // Use ClinicCore enrichment via upsert-safe merge
                const invMap = new Map();
                invBucket.forEach(i => {
                    const norm = C.normalizeInvoiceRecord(i);
                    if (!norm || C.isDummyInvoice(norm.invoiceNo, norm.fullName, norm.phone)) return;
                    const k = C.cleanInvKey(norm.invoiceNo);
                    if (!invMap.has(k)) invMap.set(k, norm);
                    else {
                        const old = invMap.get(k);
                        // The synced snapshot comes first and is the most complete: keep its payment trio together.
                        const pay = C.hasPayInfo(old) ? old : norm;
                        invMap.set(k, C.normalizeInvoiceRecord({
                            ...old,
                            ...norm,
                            consultationCharge: norm.consultationCharge > 0 ? norm.consultationCharge : old.consultationCharge,
                            xrayCharge: norm.xrayCharge > 0 ? norm.xrayCharge : old.xrayCharge,
                            pharmacyCharge: norm.pharmacyCharge > 0 ? norm.pharmacyCharge : old.pharmacyCharge,
                            customCharges: (norm.customCharges && norm.customCharges.length) ? norm.customCharges : old.customCharges,
                            advancePayment: pay.advancePayment,
                            balanceRemaining: pay.balanceRemaining,
                            paymentMode: pay.paymentMode,
                            treatment: (norm.treatment && norm.treatment !== 'Dental Treatment & Procedure') ? norm.treatment : old.treatment,
                            opNumber: norm.opNumber || old.opNumber,
                            address: norm.address || old.address,
                            driveFileUrl: norm.driveFileUrl || old.driveFileUrl
                        }));
                    }
                });
                snapCopy.invoices = Array.from(invMap.values()).map(i => C.resolveInvoicePaymentDetails(i) || i);
                snapCopy.patients = patBucket;
            }

            const matched = matchSnapshotByQuery(snapCopy, rawQuery);
            const visits = matched.visits;
            const invoices = matched.invoices;

            cachedInvoicesList = invoices;
            cachedVisitsList = visits;

            if (visits.length > 0 || invoices.length > 0) {
                showSearchMessage(`Found ${visits.length} clinical record(s) and ${invoices.length} recorded invoice(s)`, 'success');
                renderResults(visits, invoices);
                searchResults.style.display = 'block';
                searchEmptyState.style.display = 'none';

                if (shouldAutoOpenInvoice) {
                    shouldAutoOpenInvoice = false;
                    setTimeout(() => {
                        let matchingInv = null;
                        if (autoTargetInvoiceNo) {
                            const cleanTarget = C.cleanInvKey(autoTargetInvoiceNo);
                            matchingInv = invoices.find(i => {
                                const ic = C.cleanInvKey(i.invoiceNo);
                                return ic === cleanTarget || (cleanTarget && ic && (ic.includes(cleanTarget) || cleanTarget.includes(ic)));
                            });
                            if (!matchingInv) {
                                const vMatch = visits.find(v => {
                                    const vc = C.cleanInvKey(v.invoiceNo);
                                    return vc === cleanTarget || (cleanTarget && vc && (vc.includes(cleanTarget) || cleanTarget.includes(vc)));
                                });
                                if (vMatch) {
                                    showVisitInvoice(vMatch, currentPatientProfile);
                                    return;
                                }
                            }
                        }

                        if (matchingInv) showPastInvoiceModal(matchingInv);
                        else if (invoices.length > 0) showPastInvoiceModal(invoices[0]);
                        else if (visits.length > 0) showVisitInvoice(visits[0], currentPatientProfile);
                    }, 180);
                }
            } else {
                searchResults.style.display = 'none';
                searchEmptyState.style.display = 'block';
                if (emptyStateText) {
                    emptyStateText.textContent = `No patient records or invoices found in the clinic database for "${rawQuery}". Check contact numbers or register this patient.`;
                }
                showSearchMessage(`No records found for "${rawQuery}".`, 'error');
            }
        } catch (error) {
            console.error('Search error:', error);
            const fallbackSnap = C.getCachedSnapshot();
            const matched = matchSnapshotByQuery(fallbackSnap, rawQuery);
            if (matched.visits.length > 0 || matched.invoices.length > 0) {
                cachedInvoicesList = matched.invoices;
                cachedVisitsList = matched.visits;
                renderResults(matched.visits, matched.invoices);
                searchResults.style.display = 'block';
                showSearchMessage('Showing offline cached records.', 'success');
            } else {
                showSearchMessage('Error searching: ' + (error.message || 'Please check network connection.'), 'error');
            }
        } finally {
            searchBtn.disabled = false;
            searchBtn.querySelector('.btn-text').style.display = 'block';
            searchLoader.style.display = 'none';
            if (searchSkeleton) searchSkeleton.style.display = 'none';
        }
    }

    function isRealInvKey(key) {
        return Boolean(key && key !== 'sheet' && key !== 'inv-sheet');
    }

    /** One list of a patient's bills: recorded invoices plus billed visits that have no invoice record. */
    function combinePatientBills(invoices, visits) {
        const bills = [];
        const seenKeys = new Set();
        const add = (raw) => {
            const norm = C.resolveInvoicePaymentDetails(raw, currentPatientProfile) || C.normalizeInvoiceRecord(raw, currentPatientProfile);
            if (!norm) return;
            const k = C.cleanInvKey(norm.invoiceNo);
            if (isRealInvKey(k)) {
                if (seenKeys.has(k)) return;
                seenKeys.add(k);
            } else if (bills.some(b => C.normalizeYmd(b.date || b.timestamp) === C.normalizeYmd(norm.date || norm.timestamp) &&
                Math.abs(C.parseNum(b.totalAmount) - C.parseNum(norm.totalAmount)) < 0.5)) {
                return;
            }
            bills.push(norm);
        };
        (invoices || []).forEach(add);
        (visits || []).filter(v => C.parseNum(v.totalAmount) > 0).forEach(add);
        return bills;
    }

    // 8. Group Visits by Patient Identity
    function groupVisitsByPatient(visits, invoices) {
        const groups = [];
        visits.forEach(v => {
            const cleanName = (v.fullName || v.patientName || '').toLowerCase().replace(/\s+/g, ' ').trim();
            const digits = C.last10Digits(v.phone);
            const vOp = (v.opNumber || '').toLowerCase().trim();

            let foundGroup = null;
            for (const grp of groups) {
                const gName = (grp.profile.fullName || grp.profile.patientName || '').toLowerCase().replace(/\s+/g, ' ').trim();
                const gDigits = C.last10Digits(grp.profile.phone);
                const gOp = (grp.profile.opNumber || '').toLowerCase().trim();
                if ((vOp && gOp && vOp === gOp) || (cleanName === gName && digits === gDigits)) {
                    foundGroup = grp;
                    break;
                }
            }
            if (foundGroup) {
                foundGroup.visits.push(v);
                if (!foundGroup.profile.opNumber && v.opNumber) foundGroup.profile.opNumber = v.opNumber;
                if (!foundGroup.profile.address && (v.address || v.email)) foundGroup.profile.address = v.address || v.email;
                if (!foundGroup.profile.email && (v.email || v.address)) foundGroup.profile.email = v.email || v.address;
                if (!foundGroup.profile.dob && v.dob) foundGroup.profile.dob = v.dob;
                if (!foundGroup.profile.age && v.age) foundGroup.profile.age = v.age;
                if ((!foundGroup.profile.gender || foundGroup.profile.gender === 'Not Specified') && v.gender) foundGroup.profile.gender = v.gender;
            }
            else groups.push({ profile: { ...v }, visits: [v] });
        });

        // Patients who only have an invoice still need their own entry
        invoices.forEach(inv => {
            const key = C.cleanInvKey(inv.invoiceNo);
            const known = groups.some(grp => C.samePatientIdentity(grp.profile, inv) ||
                (isRealInvKey(key) && grp.visits.some(v => C.cleanInvKey(v.invoiceNo) === key)));
            if (!known) groups.push({ profile: { ...inv }, visits: [] });
        });
        return groups;
    }

    function renderResults(visits, invoices) {
        const patientGroups = groupVisitsByPatient(visits, invoices);

        // Select the group matching autoTargetInvoiceNo or autoTargetName if provided
        let activeGroupIdx = 0;
        if (patientGroups.length > 1 && (autoTargetInvoiceNo || autoTargetName)) {
            const cleanTarget = C.cleanInvKey(autoTargetInvoiceNo);
            const nameTarget = (autoTargetName || '').toLowerCase().trim();
            const foundIdx = patientGroups.findIndex(grp => {
                if (cleanTarget && grp.visits.some(v => C.cleanInvKey(v.invoiceNo) === cleanTarget)) return true;
                if (nameTarget && (grp.profile.fullName || '').toLowerCase().trim() === nameTarget) return true;
                return false;
            });
            if (foundIdx >= 0) activeGroupIdx = foundIdx;
        }

        if (patientGroups.length > 1 && patientSelectorBar && patientSelectorPills) {
            patientSelectorBar.style.display = 'block';
            patientSelectorPills.innerHTML = '';
            patientGroups.forEach((grp, gIdx) => {
                const btn = document.createElement('button');
                btn.type = 'button';
                btn.className = 'search-filter-chip' + (gIdx === activeGroupIdx ? ' active' : '');
                const pDob = grp.profile.dob ? ` (DOB: ${formatDate(grp.profile.dob)})` : '';
                btn.textContent = (grp.profile.fullName || grp.profile.patientName || 'Patient') + pDob;
                btn.addEventListener('click', () => {
                    patientSelectorPills.querySelectorAll('button').forEach(b => b.classList.remove('active'));
                    btn.classList.add('active');
                    renderSinglePatientResult(grp.profile, grp.visits, invoices);
                });
                patientSelectorPills.appendChild(btn);
            });
            renderSinglePatientResult(patientGroups[activeGroupIdx].profile, patientGroups[activeGroupIdx].visits, invoices);
        } else {
            if (patientSelectorBar) patientSelectorBar.style.display = 'none';
            const grp = patientGroups[0] || { profile: {}, visits: [] };
            renderSinglePatientResult(grp.profile, grp.visits, invoices);
        }
    }

    function renderSinglePatientResult(latestInfo, visits, allMatchedInvoices) {
        currentPatientProfile = latestInfo;
        currentPatientVisits = visits;

        // Filter invoices belonging to this patient profile
        const pInvs = allMatchedInvoices.filter(inv => {
            if (C.samePatientIdentity(latestInfo, inv)) return true;
            const ik = C.cleanInvKey(inv.invoiceNo);
            return ik && visits.some(v => C.cleanInvKey(v.invoiceNo) === ik);
        });
        const effectiveInvoices = combinePatientBills(pInvs, visits);
        const totalBilledVal = C.roundMoney(effectiveInvoices.reduce((s, i) => s + C.parseNum(i.totalAmount), 0));

        const pName = latestInfo.fullName || latestInfo.patientName || 'Patient';
        const pGender = latestInfo.gender || 'Not Specified';
        const dobSource = latestInfo.dob || (visits.find(v => v.dob) && visits.find(v => v.dob).dob) || '';
        const ageSource = latestInfo.age || (visits.find(v => v.age) && visits.find(v => v.age).age) || '';
        const ageNum = C.extractAgeFromDob(dobSource, ageSource);
        const ageTag = ageNum ? ` (${ageNum} yrs)` : '';
        const phoneClean = (latestInfo.phone || '').toString().trim();
        const opVal = latestInfo.opNumber || (visits.find(v => v.opNumber) && visits.find(v => v.opNumber).opNumber) || 'N/A';
        const addrVal = latestInfo.address || latestInfo.email || (visits.find(v => v.address || v.email) && (visits.find(v => v.address || v.email).address || visits.find(v => v.address || v.email).email)) || '';

        if (heroPatientName) heroPatientName.textContent = pName;
        if (heroPhone) heroPhone.textContent = '📞 ' + (phoneClean || 'N/A');
        if (heroEmail) heroEmail.textContent = '✉️ ' + (addrVal || 'None');
        if (heroGender) heroGender.textContent = '⚧ ' + pGender;
        if (heroDob) heroDob.textContent = '🎂 ' + (formatDate(dobSource) + ageTag);
        if (heroOp) heroOp.textContent = '📋 OP: ' + opVal;
        if (heroVisitsCount) heroVisitsCount.textContent = visits.length || effectiveInvoices.length;
        if (heroTotalBilled) heroTotalBilled.textContent = '₹' + totalBilledVal.toFixed(2);
        if (heroAvatar) {
            heroAvatar.textContent = pGender.toLowerCase().startsWith('m') ? '👨' : (pGender.toLowerCase().startsWith('f') ? '👩' : '👤');
        }

        const heroBookAptBtn = document.getElementById('heroBookAptBtn');
        const heroAddRevisitBtn = document.getElementById('heroAddRevisitBtn');
        if (heroBookAptBtn) {
            heroBookAptBtn.href = `appointments.html?name=${encodeURIComponent(pName)}&phone=${encodeURIComponent(phoneClean)}`;
        }
        if (heroAddRevisitBtn) {
            heroAddRevisitBtn.href = `index.html?phone=${encodeURIComponent(phoneClean)}&op=${encodeURIComponent(opVal === 'N/A' ? '' : opVal)}&name=${encodeURIComponent(pName)}`;
        }

        const timelineVisitsBadge = document.getElementById('timelineVisitsBadge');
        if (timelineVisitsBadge) timelineVisitsBadge.textContent = `${visits.length} Visits Logged`;

        profileGrid.innerHTML = `
            <div class="profile-item">
                <span class="profile-label">Full Name</span>
                <span class="profile-value"><strong>${C.escapeHtml(pName)}</strong></span>
            </div>
            <div class="profile-item">
                <span class="profile-label">Contact Phone</span>
                <div class="profile-val-row">
                    <span class="profile-value">${C.escapeHtml(phoneClean) || 'N/A'}</span>
                    ${phoneClean ? `<a href="tel:${C.escapeHtml(phoneClean)}" class="profile-quick-action" title="Call patient">📞 Call</a>` : ''}
                </div>
            </div>
            <div class="profile-item">
                <span class="profile-label">OP Number</span>
                <span class="profile-value" style="color: #0f766e; font-weight: 700;">📋 ${C.escapeHtml(opVal)}</span>
            </div>
            <div class="profile-item">
                <span class="profile-label">Address of Patient</span>
                <div class="profile-val-row">
                    <span class="profile-value">${C.escapeHtml(addrVal || 'None provided')}</span>
                </div>
            </div>
            <div class="profile-item">
                <span class="profile-label">Date of Birth / Age</span>
                <span class="profile-value">${formatDate(dobSource)}${ageTag || ' (Age N/A)'}</span>
            </div>
            <div class="profile-item">
                <span class="profile-label">Gender</span>
                <span class="profile-value">${C.escapeHtml(pGender)}</span>
            </div>
            <div class="profile-item">
                <span class="profile-label">Attending Doctor</span>
                <span class="profile-value" style="color: #0f766e; font-weight: 700;">👨‍⚕️ ${C.escapeHtml(C.cleanDoctor(latestInfo.doctorConsulted)) || 'Dr. Jeswin Jose BDS'}</span>
            </div>
        `;

        renderInvoicesList(effectiveInvoices);
        renderVisitsTimeline(visits, latestInfo);
    }

    function renderVisitsTimeline(visits, latestInfo) {
        visitTimeline.innerHTML = '';
        if (!visits || visits.length === 0) {
            visitTimeline.innerHTML = `
                <div style="padding: 1.5rem; text-align: center; color: #64748b; background: #f8fafc; border-radius: 12px;">
                    <span>No separate clinical visits found for this profile.</span>
                </div>
            `;
            return;
        }

        visits.forEach((visit, index) => {
            const dateStr = formatDate(visit.timestamp || visit.date);
            const consultation = C.roundMoney(Math.max(0, C.parseNum(visit.consultationCharge)));
            const xray = C.roundMoney(Math.max(0, C.parseNum(visit.xrayCharge)));
            const pharmacy = C.roundMoney(Math.max(0, C.parseNum(visit.pharmacyCharge)));
            const customs = C.parseCustomCharges(visit.customCharges);
            const customSum = C.roundMoney(customs.reduce((s, c) => s + Math.max(0, c.amount), 0));
            const otherSum = C.roundMoney(consultation + xray + pharmacy + customSum);
            const rawTotal = C.roundMoney(Math.max(0, C.parseNum(visit.totalAmount)));
            let treatmentAmt = C.roundMoney(Math.max(0, C.parseNum(visit.treatmentCharge)));
            if (rawTotal > otherSum + 0.01) {
                treatmentAmt = C.roundMoney(rawTotal - otherSum);
            } else if (otherSum >= rawTotal && rawTotal > 0) {
                treatmentAmt = 0;
            }
            const total = rawTotal > 0 ? rawTotal : C.roundMoney(otherSum + treatmentAmt);
            const hasBilling = total > 0 || consultation > 0 || xray > 0 || pharmacy > 0 || treatmentAmt > 0 || customSum > 0;

            const timelineItem = document.createElement('div');
            timelineItem.className = 'timeline-item';
            const billingHtml = hasBilling ? `
                <div class="timeline-billing">
                    <div class="billing-breakdown">
                        ${treatmentAmt > 0 ? `<span class="billing-item-badge">Treatment: ₹${treatmentAmt.toFixed(2)}</span>` : ''}
                        <span class="billing-item-badge">Consultation: ₹${consultation.toFixed(2)}</span>
                        <span class="billing-item-badge">X-Ray: ₹${xray.toFixed(2)}</span>
                        <span class="billing-item-badge">Pharmacy: ₹${pharmacy.toFixed(2)}</span>
                        ${customSum > 0 ? `<span class="billing-item-badge">Extra: ₹${customSum.toFixed(2)}</span>` : ''}
                        <span class="billing-total-badge">Total: ₹${total.toFixed(2)}</span>
                        ${(C.parseNum(visit.advancePayment) > 0 || C.parseNum(visit.balanceRemaining) > 0) ? `
                            <span class="billing-item-badge" style="background:#fef3c7; color:#b45309; font-weight:700;">Advance: ₹${C.parseNum(visit.advancePayment).toFixed(2)}</span>
                            <span class="billing-item-badge" style="background:#fee2e2; color:#b91c1c; font-weight:700;">Balance: ₹${C.parseNum(visit.balanceRemaining).toFixed(2)}</span>
                        ` : ''}
                    </div>
                    <div class="invoice-btn-group">
                        <button type="button" class="mini-btn btn-invoice-view" data-visit-index="${index}" style="background: #0d9488; color: white;">
                            <span>🧾</span> Show Invoice
                        </button>
                        <button type="button" class="mini-btn btn-visit-generate" data-visit-index="${index}" style="background: #f1f5f9; color: #334155; border: 1px solid #cbd5e1;">
                            <span>✏️</span> Edit / Generate
                        </button>
                    </div>
                </div>
            ` : `
                <div class="timeline-billing" style="background: #f8fafc; border-color: #e2e8f0;">
                    <span style="font-size: 0.85rem; color: #64748b;">No billing recorded yet for this visit.</span>
                    <div class="invoice-btn-group">
                        <button type="button" class="mini-btn btn-visit-generate" data-visit-index="${index}" style="background: #0d9488; color: white;">
                            <span>➕</span> Generate Invoice
                        </button>
                    </div>
                </div>
            `;

            timelineItem.innerHTML = `
                <div class="timeline-date">📅 ${C.escapeHtml(dateStr)}</div>
                <div class="timeline-content">
                    <div class="visit-detail"><strong>Doctor Consulted:</strong> ${C.escapeHtml(C.cleanDoctor(visit.doctorConsulted)) || 'Not Specified'}</div>
                    <div class="visit-detail"><strong>Medical History / Allergies:</strong> ${C.escapeHtml([visit.medicalHistory, visit.drugAllergies && visit.drugAllergies !== 'None' ? `Allergy: ${visit.drugAllergies}` : ''].filter(Boolean).join(' • ')) || 'None reported'}</div>
                    <div class="visit-detail"><strong>Treatment / Diseases:</strong> ${C.escapeHtml(visit.treatment || visit.diseaseHistory) || 'None reported'}</div>
                    ${visit.lastVisitDate ? `<div class="visit-detail"><strong>Previous Reported Visit:</strong> ${formatDate(visit.lastVisitDate)}</div>` : ''}
                    ${billingHtml}
                </div>
            `;
            visitTimeline.appendChild(timelineItem);
        });

        visitTimeline.querySelectorAll('.btn-invoice-view').forEach(btn => {
            btn.addEventListener('click', (e) => {
                const idx = parseInt(e.currentTarget.getAttribute('data-visit-index'), 10);
                if (visits[idx]) handleShowInvoiceForVisit(visits[idx], latestInfo);
            });
        });

        visitTimeline.querySelectorAll('.btn-visit-generate').forEach(btn => {
            btn.addEventListener('click', (e) => {
                const idx = parseInt(e.currentTarget.getAttribute('data-visit-index'), 10);
                if (visits[idx]) openCreateInvoiceModal(visits[idx], latestInfo, visits[idx].invoiceNo || null);
            });
        });
    }

    function handleShowInvoiceForVisit(visit, latestProfile) {
        pendingInvoiceVisit = visit;
        const vKey = C.cleanInvKey(visit.invoiceNo);
        const validKey = Boolean(vKey && vKey !== 'sheet' && vKey !== 'inv-sheet');
        let matchingInv = validKey ? cachedInvoicesList.find(inv => C.cleanInvKey(inv.invoiceNo) === vKey) : null;
        if (!matchingInv && visit.timestamp) {
            const vDate = C.normalizeYmd(visit.timestamp);
            const vTot = C.parseNum(visit.totalAmount);
            matchingInv = cachedInvoicesList.find(inv =>
                C.samePatientIdentity(latestProfile, inv) &&
                C.normalizeYmd(inv.date || inv.timestamp) === vDate &&
                (vTot <= 0 || Math.abs(C.parseNum(inv.totalAmount) - vTot) < 1.0)
            );
        }
        if (matchingInv) showPastInvoiceModal(matchingInv);
        else showVisitInvoice(visit, latestProfile);
    }

    function renderInvoicesList(patientBills) {
        const allInvoices = [...patientBills];
        // A search by bill number shows only some of the bills, so take the first one from the full record.
        const fullRecord = ((cloudSnapshot && cloudSnapshot.patients) || []).find(p => C.samePatientIdentity(p, currentPatientProfile));
        const recordBills = (fullRecord && fullRecord.invoices && fullRecord.invoices.length) ? fullRecord.invoices : null;
        const firstBillKey = recordBills ? C.cleanInvKey(recordBills[recordBills.length - 1].invoiceNo) : '';

        allInvoices.sort((a, b) => {
            const kA = C.sortableDateTimeKey(a.timestamp || a.date || '');
            const kB = C.sortableDateTimeKey(b.timestamp || b.date || '');
            if (kB !== kA) return kB.localeCompare(kA);
            return (b.invoiceNo || '').localeCompare(a.invoiceNo || '');
        });

        const invoicesCountBadge = document.getElementById('invoicesCountBadge');
        if (invoicesCountBadge) invoicesCountBadge.textContent = `${allInvoices.length} Invoices Recorded`;

        if (allInvoices.length === 0) {
            patientInvoicesList.innerHTML = `
                <div style="padding: 1.2rem; background: #f8fafc; border-radius: 10px; text-align: center; color: #64748b; font-size: 0.9rem;">
                    <span>🧾 No invoices recorded for this patient yet. Click "➕ Generate Invoice" above to create one!</span>
                </div>
            `;
            return;
        }

        patientInvoicesList.innerHTML = `
            <div class="invoices-grid">
                ${allInvoices.map((inv, idx) => {
                    const isReg = firstBillKey ? C.cleanInvKey(inv.invoiceNo) === firstBillKey : (idx === allInvoices.length - 1);
                    const labelBadge = isReg
                        ? `<span style="background: #e0f2fe; color: #0369a1; font-weight: 700; padding: 2px 6px; border-radius: 4px; font-size: 0.72rem;">📋 Registration Invoice</span>`
                        : `<span style="background: #f0fdf4; color: #15803d; font-weight: 700; padding: 2px 6px; border-radius: 4px; font-size: 0.72rem;">🔄 Revisit Invoice</span>`;
                    return `
                    <div class="inv-card-box">
                        <div class="inv-card-top">
                            <div class="inv-card-title-row">
                                <span class="inv-badge-no">🧾 ${C.escapeHtml(C.cleanBillNo(inv.invoiceNo))}</span>
                                ${labelBadge}
                            </div>
                            <div class="inv-card-date">📅 ${C.escapeHtml(C.formatDisplayDate(inv.date || inv.timestamp))}</div>
                            <div class="inv-card-doctor">👨‍⚕️ ${C.escapeHtml(inv.doctorConsulted || 'Doctor')}</div>
                            ${inv.treatment ? `<div style="font-size:0.78rem; color:#0f766e; font-weight:600; margin-top:3px;">${C.escapeHtml(inv.treatment)}</div>` : ''}
                            <div class="inv-card-total-row">
                                <span class="lbl">Total Amount:</span>
                                <span class="val">₹${C.parseNum(inv.totalAmount).toFixed(2)}</span>
                            </div>
                            ${(C.parseNum(inv.advancePayment) > 0 || C.parseNum(inv.balanceRemaining) > 0) ? `
                            <div style="font-size:0.75rem; color:#b45309; font-weight:700; margin-top:4px;">
                                Adv: ₹${C.parseNum(inv.advancePayment).toFixed(2)} • Bal: ₹${C.parseNum(inv.balanceRemaining).toFixed(2)}
                            </div>` : ''}
                        </div>
                        <div class="inv-card-actions">
                            <button type="button" class="mini-btn btn-view-past-inv" data-inv-idx="${idx}">
                                <span>🧾</span> View Invoice
                            </button>
                            <button type="button" class="mini-btn btn-dl-past-inv" data-inv-idx="${idx}" style="background:#f1f5f9; color:#334155; border:1px solid #cbd5e1;">
                                <span>📥</span> Download
                            </button>
                            ${inv.driveFileUrl ? `
                                <a href="${C.escapeHtml(inv.driveFileUrl)}" target="_blank" class="mini-btn btn-drive-link">
                                    <span>📁</span> Drive
                                </a>
                            ` : ''}
                        </div>
                    </div>`;
                }).join('')}
            </div>
        `;

        patientInvoicesList.querySelectorAll('.btn-view-past-inv').forEach(b => {
            b.addEventListener('click', (e) => {
                const idx = parseInt(e.currentTarget.getAttribute('data-inv-idx'), 10);
                if (allInvoices[idx]) showPastInvoiceModal(allInvoices[idx]);
            });
        });

        patientInvoicesList.querySelectorAll('.btn-dl-past-inv').forEach(b => {
            b.addEventListener('click', (e) => {
                const idx = parseInt(e.currentTarget.getAttribute('data-inv-idx'), 10);
                if (allInvoices[idx]) {
                    C.downloadInvoice(allInvoices[idx]);
                    showToast('Invoice Downloaded', `Saved Invoice ${C.cleanBillNo(allInvoices[idx].invoiceNo)}`, 'success');
                }
            });
        });
    }

    function showVisitInvoice(visit, patientProfile) {
        pendingInvoiceVisit = visit;
        const localCached = C.readJsonStorage(C.STORAGE_KEYS.invoices, []);
        const vKey = C.cleanInvKey(visit.invoiceNo);
        const richInv = vKey
            ? (cachedInvoicesList.find(i => C.cleanInvKey(i.invoiceNo) === vKey) || localCached.find(i => C.cleanInvKey(i.invoiceNo) === vKey))
            : null;

        const paySrc = C.hasPayInfo(richInv) ? richInv : visit;
        const merged = C.resolveInvoicePaymentDetails({
            ...visit,
            ...(richInv || {}),
            totalAmount: C.parseNum(richInv && richInv.totalAmount) || C.parseNum(visit.totalAmount),
            advancePayment: C.parseNum(paySrc.advancePayment),
            balanceRemaining: C.parseNum(paySrc.balanceRemaining),
            invoiceNo: visit.invoiceNo || (richInv && richInv.invoiceNo) || C.newInvoiceNo()
        }, patientProfile);

        currentSelectedInvoice = merged;
        populateAndOpenViewModal(merged);
    }

    function showPastInvoiceModal(inv) {
        const localCached = C.readJsonStorage(C.STORAGE_KEYS.invoices, []);
        const invKey = C.cleanInvKey(inv.invoiceNo || inv.id);
        const validKey = Boolean(invKey && invKey !== 'sheet' && invKey !== 'inv-sheet');
        const richInv = validKey ? localCached.find(i => C.cleanInvKey(i.invoiceNo) === invKey) : null;
        const isCurrentProfile = Boolean(currentPatientProfile && C.samePatientIdentity(currentPatientProfile, inv));
        const matchedVisit = validKey
            ? (cachedVisitsList.find(v => C.cleanInvKey(v.invoiceNo) === invKey) ||
               (isCurrentProfile && currentPatientVisits.length === 1 ? currentPatientVisits[0] : null))
            : null;

        const baseInv = {
            ...(matchedVisit || {}),
            ...(richInv || {}),
            ...inv,
            totalAmount: C.parseNum(inv.totalAmount) || (richInv ? C.parseNum(richInv.totalAmount) : 0) || (matchedVisit ? C.parseNum(matchedVisit.totalAmount) : 0),
            consultationCharge: C.parseNum(inv.consultationCharge) || (richInv ? C.parseNum(richInv.consultationCharge) : 0) || (matchedVisit ? C.parseNum(matchedVisit.consultationCharge) : 0),
            xrayCharge: C.parseNum(inv.xrayCharge) || (richInv ? C.parseNum(richInv.xrayCharge) : 0) || (matchedVisit ? C.parseNum(matchedVisit.xrayCharge) : 0),
            pharmacyCharge: C.parseNum(inv.pharmacyCharge) || (richInv ? C.parseNum(richInv.pharmacyCharge) : 0) || (matchedVisit ? C.parseNum(matchedVisit.pharmacyCharge) : 0),
            customCharges: (Array.isArray(inv.customCharges) && inv.customCharges.length) ? inv.customCharges : ((richInv && richInv.customCharges) || (matchedVisit && matchedVisit.customCharges) || []),
            treatment: inv.treatment || (richInv && richInv.treatment) || (matchedVisit && (matchedVisit.treatment || matchedVisit.diseaseHistory)) || ''
        };
        const merged = C.resolveInvoicePaymentDetails(baseInv, isCurrentProfile ? currentPatientProfile : null);

        currentSelectedInvoice = merged;
        populateAndOpenViewModal(merged);
    }

    function populateAndOpenViewModal(inv) {
        currentSelectedInvoice = C.renderInvoiceModalContent(inv, document);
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
            toggleBwModeBtn.innerHTML = invoicePaper.classList.contains('bw-mode')
                ? '<span>🌈</span> Color Mode'
                : '<span>🌓</span> B&amp;W Mode';
        });
    }

    // 9. Create / Edit Invoice Modal
    function getCreateInvCustomChargesData() {
        const list = [];
        if (!createInvCustomChargesList) return list;
        createInvCustomChargesList.querySelectorAll('.custom-charge-row').forEach(row => {
            const title = (row.querySelector('.charge-title-input')?.value || '').trim();
            const amount = parseFloat(row.querySelector('.charge-amt-input')?.value || 0) || 0;
            if (title || amount > 0) list.push({ title: title || 'Custom Charge', amount });
        });
        return list;
    }

    function addCreateInvCustomChargeRow(initialTitle = '', initialAmount = '') {
        if (!createInvCustomChargesList) return;
        const row = document.createElement('div');
        row.className = 'custom-charge-row';
        row.style.cssText = 'display: flex; gap: 8px; align-items: center;';
        row.innerHTML = `
            <input type="text" class="charge-title-input" placeholder="Charge Name (e.g. Scaling, Lab Fee)" value="${C.escapeHtml(initialTitle)}" style="flex: 2; padding: 6px 10px; border: 1px solid #cbd5e1; border-radius: 6px; font-size: 0.85rem;">
            <input type="number" class="charge-amt-input" min="0" step="any" placeholder="Amount (₹)" value="${initialAmount}" style="flex: 1; padding: 6px 10px; border: 1px solid #cbd5e1; border-radius: 6px; font-size: 0.85rem;">
            <button type="button" class="btn-remove-charge" title="Remove" style="background: #fee2e2; color: #dc2626; border: none; border-radius: 6px; width: 28px; height: 28px; cursor: pointer; font-size: 16px; display: flex; align-items: center; justify-content: center;">&times;</button>
        `;
        row.querySelector('.charge-title-input').addEventListener('input', calculateCreateInvTotal);
        row.querySelector('.charge-amt-input').addEventListener('input', calculateCreateInvTotal);
        row.querySelector('.btn-remove-charge').addEventListener('click', () => {
            row.remove();
            calculateCreateInvTotal();
        });
        createInvCustomChargesList.appendChild(row);
        calculateCreateInvTotal();
    }

    if (addCreateInvCustomBtn) {
        addCreateInvCustomBtn.addEventListener('click', () => addCreateInvCustomChargeRow('', ''));
    }

    if (editInvoiceChargesBtn) {
        editInvoiceChargesBtn.addEventListener('click', () => {
            const targetInv = currentSelectedInvoice || pendingInvoiceVisit;
            closeInvoiceModal();
            openCreateInvoiceModal(targetInv, currentPatientProfile, targetInv ? (targetInv.invoiceNo || targetInv.id) : null);
        });
    }

    if (btnNewPatientInvoice) {
        btnNewPatientInvoice.addEventListener('click', () => {
            openCreateInvoiceModal(null, currentPatientProfile, null);
        });
    }

    function openCreateInvoiceModal(visitOrInv, profile, existingInvNo = null) {
        pendingInvoiceVisit = visitOrInv || null;
        editingInvoiceNo = existingInvNo || null;

        const effectiveProfile = profile || currentPatientProfile || {};
        const src = visitOrInv || {};

        if (createInvTreatment) {
            createInvTreatment.value = src.treatment || '';
        }
        if (createInvTreatmentCharge) {
            createInvTreatmentCharge.value = (C.parseNum(src.treatmentCharge) > 0) ? C.parseNum(src.treatmentCharge) : '';
        }
        if (createInvTreatmentNos) {
            createInvTreatmentNos.value = parseInt(src.treatmentNos || src.nos || 1, 10) || 1;
        }
        if (createInvDate) {
            createInvDate.value = C.normalizeYmd(src.date || src.timestamp) || C.localDateYmd();
        }
        if (createInvDoctor) {
            createInvDoctor.value = C.cleanDoctor(src.doctorConsulted || effectiveProfile.doctorConsulted) || 'Dr. Jeswin Jose BDS';
        }
        if (createInvConsultation) {
            createInvConsultation.value = (C.parseNum(src.consultationCharge) > 0) ? C.parseNum(src.consultationCharge) : '';
        }
        if (createInvXray) {
            createInvXray.value = (C.parseNum(src.xrayCharge) > 0) ? C.parseNum(src.xrayCharge) : '';
        }
        if (createInvPharmacy) {
            createInvPharmacy.value = (C.parseNum(src.pharmacyCharge) > 0) ? C.parseNum(src.pharmacyCharge) : '';
        }
        if (createInvPaymentMode) {
            const rawMode = (src.paymentMode || 'Cash').trim();
            const std = ['Cash', 'UPI / Online', 'Card', 'Pending'];
            if (std.includes(rawMode)) {
                createInvPaymentMode.value = rawMode;
                if (createInvPaymentModeCustomGroup) createInvPaymentModeCustomGroup.style.display = 'none';
                if (createInvPaymentModeCustom) createInvPaymentModeCustom.value = '';
            } else {
                createInvPaymentMode.value = 'Other';
                if (createInvPaymentModeCustomGroup) createInvPaymentModeCustomGroup.style.display = 'flex';
                if (createInvPaymentModeCustom) createInvPaymentModeCustom.value = rawMode;
            }
        }

        if (createInvCustomChargesList) {
            createInvCustomChargesList.innerHTML = '';
            const customs = C.parseCustomCharges(src.customCharges);
            customs.forEach(c => addCreateInvCustomChargeRow(c.title, c.amount));
        }

        if (createInvAdvancePayment) {
            createInvAdvancePayment.value = C.parseNum(src.advancePayment) > 0 ? C.parseNum(src.advancePayment) : '';
        }

        calculateCreateInvTotal();
        if (createInvoiceModalOverlay) createInvoiceModalOverlay.classList.add('active');
    }

    function closeCreateInvoiceModal() {
        if (createInvoiceModalOverlay) createInvoiceModalOverlay.classList.remove('active');
    }

    if (closeCreateInvModalBtn) closeCreateInvModalBtn.addEventListener('click', closeCreateInvoiceModal);
    if (cancelCreateInvBtn) cancelCreateInvBtn.addEventListener('click', closeCreateInvoiceModal);

    function calculateCreateInvTotal() {
        const t = Math.max(0, parseFloat(createInvTreatmentCharge?.value || 0) || 0);
        const c = Math.max(0, parseFloat(createInvConsultation?.value || 0) || 0);
        const x = Math.max(0, parseFloat(createInvXray?.value || 0) || 0);
        const p = Math.max(0, parseFloat(createInvPharmacy?.value || 0) || 0);
        let customs = 0;
        if (createInvCustomChargesList) {
            createInvCustomChargesList.querySelectorAll('.charge-amt-input').forEach(inp => {
                customs += Math.max(0, parseFloat(inp.value) || 0);
            });
        }
        const tot = C.roundMoney(t + c + x + p + customs);
        if (createInvDisplayTotal) createInvDisplayTotal.textContent = tot.toFixed(2);

        const advRaw = createInvAdvancePayment ? createInvAdvancePayment.value.trim() : '';
        // The mode may also be typed by hand, for example "Pending Payment".
        const modeText = `${createInvPaymentMode?.value || ''} ${createInvPaymentMode?.value === 'Other' ? (createInvPaymentModeCustom?.value || '') : ''}`;
        const isPendingMode = modeText.toLowerCase().includes('pending');
        const parsedAdv = C.roundMoney(Math.max(0, parseFloat(advRaw) || 0));
        let advAmt = 0;
        let balAmt = 0;
        if (parsedAdv > 0 || isPendingMode) {
            advAmt = parsedAdv;
            balAmt = C.roundMoney(Math.max(0, tot - advAmt));
        }
        if (createInvBalanceRemaining) createInvBalanceRemaining.value = balAmt.toFixed(2);
        return { tot, advAmt, balAmt };
    }

    [createInvTreatmentCharge, createInvConsultation, createInvXray, createInvPharmacy, createInvAdvancePayment, createInvPaymentModeCustom].forEach(el => {
        if (el) el.addEventListener('input', calculateCreateInvTotal);
    });
    if (createInvPaymentMode && createInvPaymentModeCustomGroup) {
        createInvPaymentMode.addEventListener('change', () => {
            const isManual = createInvPaymentMode.value === 'Other';
            createInvPaymentModeCustomGroup.style.display = isManual ? 'flex' : 'none';
            if (isManual && createInvPaymentModeCustom) createInvPaymentModeCustom.focus();
            calculateCreateInvTotal();
        });
    }

    createInvoiceForm.addEventListener('submit', async (e) => {
        e.preventDefault();

        const treatment = (createInvTreatment?.value || '').trim();
        const treatmentCharge = parseFloat(createInvTreatmentCharge?.value || 0) || 0;
        const treatmentNos = parseInt(createInvTreatmentNos?.value || 1, 10) || 1;
        const treatmentRate = treatmentNos > 0 && treatmentCharge > 0 ? (treatmentCharge / treatmentNos) : treatmentCharge;
        const invDate = (createInvDate?.value || '').trim() || C.localDateYmd();
        const doctorConsulted = C.cleanDoctor(createInvDoctor?.value || '') || 'Dr. Jeswin Jose BDS';
        const consultation = parseFloat(createInvConsultation?.value || 0) || 0;
        const xray = parseFloat(createInvXray?.value || 0) || 0;
        const pharmacy = parseFloat(createInvPharmacy?.value || 0) || 0;
        const customCharges = getCreateInvCustomChargesData();
        const customSum = customCharges.reduce((s, c) => s + (parseFloat(c.amount) || 0), 0);
        const { tot: calcTot, advAmt, balAmt } = calculateCreateInvTotal();
        const total = calcTot || (treatmentCharge + consultation + xray + pharmacy + customSum);
        const paymentMode = (createInvPaymentMode?.value === 'Other'
            ? (createInvPaymentModeCustom?.value || '').trim()
            : createInvPaymentMode?.value) || 'Cash';

        if (total <= 0) {
            showToast('Enter Charges', 'Please enter at least one charge before saving the invoice.', 'error');
            return;
        }
        if (advAmt > total) {
            showToast('Check Advance Payment', `Advance ₹${advAmt.toFixed(2)} is more than the total ₹${total.toFixed(2)}.`, 'error');
            if (createInvAdvancePayment) createInvAdvancePayment.focus();
            return;
        }

        submitCreateInvBtn.disabled = true;
        createInvLoader.style.display = 'block';

        try {
            await saveCreatedInvoice();
        } catch (err) {
            console.error('Invoice save error:', err);
            showToast('Could Not Save Invoice', err.message || 'Please try again.', 'error');
        } finally {
            submitCreateInvBtn.disabled = false;
            createInvLoader.style.display = 'none';
        }

        async function saveCreatedInvoice() {

        const effectiveProfile = currentPatientProfile || {};
        const effectiveVisit = pendingInvoiceVisit || {};
        const targetInvNo = editingInvoiceNo || C.newInvoiceNo(invDate);

        const payload = {
            action: 'generateInvoice',
            invoiceNo: targetInvNo,
            visitId: effectiveVisit.visitId || '',
            opNumber: effectiveVisit.opNumber || effectiveProfile.opNumber || '',
            fullName: effectiveVisit.fullName || effectiveVisit.patientName || effectiveProfile.fullName || 'Valued Patient',
            patientName: effectiveVisit.fullName || effectiveVisit.patientName || effectiveProfile.fullName || 'Valued Patient',
            phone: effectiveVisit.phone || effectiveProfile.phone || '',
            address: effectiveVisit.address || effectiveProfile.address || '',
            email: effectiveVisit.email || effectiveProfile.email || '',
            doctorConsulted,
            treatment,
            treatmentCharge,
            treatmentNos,
            treatmentRate,
            customCharges,
            consultationCharge: consultation,
            xrayCharge: xray,
            pharmacyCharge: pharmacy,
            totalAmount: total,
            advancePayment: advAmt,
            balanceRemaining: balAmt,
            paymentMode,
            date: invDate,
            timestamp: `${invDate} ${new Date().toTimeString().slice(0, 8)}`
        };

        const saveRes = await C.saveInvoiceOnlineAndLocal(payload);
        const savedInv = saveRes.invoice;

        // Update in-memory lists cleanly (no duplicates!)
        const invKey = C.cleanInvKey(savedInv.invoiceNo);
        const exIdx = cachedInvoicesList.findIndex(i => C.cleanInvKey(i.invoiceNo) === invKey);
        if (exIdx >= 0) cachedInvoicesList[exIdx] = savedInv;
        else cachedInvoicesList.unshift(savedInv);

        // A bill made for a day with a waiting visit belongs to that visit, not to a second one.
        const billedVisit = pendingInvoiceVisit || currentPatientVisits.find(v =>
            C.parseNum(v.totalAmount) <= 0 && C.normalizeYmd(v.appointmentDate || v.date || v.timestamp) === invDate);
        if (billedVisit) {
            Object.assign(billedVisit, {
                treatment,
                treatmentCharge,
                treatmentNos,
                treatmentRate,
                customCharges,
                consultationCharge: consultation,
                xrayCharge: xray,
                pharmacyCharge: pharmacy,
                totalAmount: total,
                advancePayment: advAmt,
                balanceRemaining: balAmt,
                paymentMode,
                doctorConsulted,
                invoiceNo: savedInv.invoiceNo,
                driveFileUrl: savedInv.driveFileUrl
            });
        } else {
            // Newly generated invoice for current patient: add to visits if not present
            const newVisit = { ...savedInv, timestamp: savedInv.timestamp || invDate };
            currentPatientVisits.unshift(newVisit);
            cachedVisitsList.unshift(newVisit);
        }

        // Refresh UI sections live
        if (currentPatientProfile) {
            renderSinglePatientResult(currentPatientProfile, currentPatientVisits, cachedInvoicesList);
        }
        cloudSnapshot = C.getCachedSnapshot();
        renderBrowseOverview(cloudSnapshot);

        closeCreateInvoiceModal();
        populateAndOpenViewModal(savedInv);

        if (saveRes.synced) {
            showToast('Invoice Saved & Synced', `Invoice ${C.cleanBillNo(savedInv.invoiceNo)} saved to Google Drive & Sheet!`, 'success');
        } else {
            showToast('Invoice Saved Locally ✓', `Invoice ${C.cleanBillNo(savedInv.invoiceNo)} generated & cached (${saveRes.warning || 'offline mode'}).`, 'info');
        }
        }
    });

    // 10. Print, Download, WhatsApp & Full Records Print
    if (printInvoiceBtn) {
        printInvoiceBtn.addEventListener('click', () => {
            if (!currentSelectedInvoice) return;
            const bwMode = invoicePaper && invoicePaper.classList.contains('bw-mode');
            C.printInvoice(currentSelectedInvoice, { bwMode });
        });
    }

    if (downloadInvoiceBtn) {
        downloadInvoiceBtn.addEventListener('click', () => {
            if (!currentSelectedInvoice) return;
            const bwMode = invoicePaper && invoicePaper.classList.contains('bw-mode');
            C.downloadInvoice(currentSelectedInvoice, { bwMode });
            showToast('Invoice Downloaded', `Saved Invoice ${C.cleanBillNo(currentSelectedInvoice.invoiceNo)}`, 'success');
        });
    }

    if (shareWhatsappBtn) {
        shareWhatsappBtn.addEventListener('click', () => {
            if (!currentSelectedInvoice) return;
            C.shareInvoiceWhatsApp(currentSelectedInvoice);
        });
    }

    if (printBtn) {
        printBtn.addEventListener('click', () => window.print());
    }

    function showSearchMessage(msg, type) {
        if (!searchMessage) return;
        searchMessage.textContent = msg;
        searchMessage.className = `search-message ${type}`;
        searchMessage.style.display = 'block';
    }

    function formatDate(dateString) {
        if (!dateString) return 'N/A';
        const formatted = C.formatDisplayDate(dateString);
        return formatted || dateString;
    }
});
