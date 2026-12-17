/**
 * Manjaly Multi Speciality Dental Care
 * Doctor Consultation, Treatment Entry, Invoice Generation & Completion Controller
 */
document.addEventListener('DOMContentLoaded', () => {
    const C = window.ClinicCore;

    const container = document.getElementById('doctorPatientsContainer');
    const searchInput = document.getElementById('docSearchInput');
    const searchClearBtn = document.getElementById('docSearchClearBtn');
    const refreshBtn = document.getElementById('refreshDoctorQueueBtn');
    const syncLoader = document.getElementById('docSyncLoader');
    const resultsCounter = document.getElementById('docResultsCounter');
    const toastContainer = document.getElementById('toastContainer');

    const pendingCountBadge = document.getElementById('pendingCountBadge');
    const invoicedCountBadge = document.getElementById('invoicedCountBadge');
    const completedCountBadge = document.getElementById('completedCountBadge');
    const pillAllCount = document.getElementById('pillAllCount');
    const pillPendingCount = document.getElementById('pillPendingCount');
    const pillInvoicedCount = document.getElementById('pillInvoicedCount');
    const pillCompletedCount = document.getElementById('pillCompletedCount');
    const pillAllVisitsCount = document.getElementById('pillAllVisitsCount');
    const docDatePickerInput = document.getElementById('docDatePickerInput');
    const docClearDateBtn = document.getElementById('docClearDateBtn');
    const docFilterDoctorSelect = document.getElementById('docFilterDoctorSelect');
    const docFilterDoctorCustomInput = document.getElementById('docFilterDoctorCustomInput');
    const docActiveRoleText = document.getElementById('docActiveRoleText');
    const docQuickAllDoctorsBtn = document.getElementById('docQuickAllDoctorsBtn');
    const docQuickJeswinBtn = document.getElementById('docQuickJeswinBtn');

    // View & Treatment Modal
    const docViewModalOverlay = document.getElementById('docViewModalOverlay');
    const closeDocViewModalBtn = document.getElementById('closeDocViewModalBtn');
    const cancelDocViewModalBtn = document.getElementById('cancelDocViewModalBtn');
    const docModalAvatar = document.getElementById('docModalAvatar');
    const docModalPatientName = document.getElementById('docModalPatientName');
    const docModalPatientMeta = document.getElementById('docModalPatientMeta');
    const docModalStatusBadge = document.getElementById('docModalStatusBadge');
    const docSumOp = document.getElementById('docSumOp');
    const docSumPhone = document.getElementById('docSumPhone');
    const docSumAgeGender = document.getElementById('docSumAgeGender');
    const docSumDate = document.getElementById('docSumDate');
    const docSumAddress = document.getElementById('docSumAddress');
    const docSumMed = document.getElementById('docSumMed');
    const docSumComplaint = document.getElementById('docSumComplaint');
    const docSumAllergyBox = document.getElementById('docSumAllergyBox');
    const docSumAllergyText = document.getElementById('docSumAllergyText');

    // Doctor Form Controls
    const docDoctorSelect = document.getElementById('docDoctorSelect');
    const docCustomDoctorGroup = document.getElementById('docCustomDoctorGroup');
    const docDoctorCustomInput = document.getElementById('docDoctorCustomInput');
    const docMedicalHistorySelect = document.getElementById('docMedicalHistorySelect');
    const docMedicalHistoryInput = document.getElementById('docMedicalHistoryInput');
    const docDrugAllergiesInput = document.getElementById('docDrugAllergiesInput');
    const docChiefComplaintInput = document.getElementById('docChiefComplaintInput');
    const docQuickTreatments = document.getElementById('docQuickTreatments');
    const docTreatmentInput = document.getElementById('docTreatmentInput');
    const docTreatmentDropdown = document.getElementById('docTreatmentDropdown');
    const docChargeOptionSelect = document.getElementById('docChargeOptionSelect');
    const docCustomTreatmentGroup = document.getElementById('docCustomTreatmentGroup');
    const docCustomTreatmentInput = document.getElementById('docCustomTreatmentInput');
    const docConsultationCharge = document.getElementById('docConsultationCharge');
    const docTreatmentCharge = document.getElementById('docTreatmentCharge');
    const docTreatmentNos = document.getElementById('docTreatmentNos');
    const docXrayCharge = document.getElementById('docXrayCharge');
    const docPharmacyCharge = document.getElementById('docPharmacyCharge');
    const docPaymentMode = document.getElementById('docPaymentMode');
    const docPaymentModeCustomGroup = document.getElementById('docPaymentModeCustomGroup');
    const docPaymentModeCustom = document.getElementById('docPaymentModeCustom');
    const docAddCustomChargeBtn = document.getElementById('docAddCustomChargeBtn');
    const docCustomChargesList = document.getElementById('docCustomChargesList');
    const docAdvancePayment = document.getElementById('docAdvancePayment');
    const docBalanceRemaining = document.getElementById('docBalanceRemaining');
    const docBillingNotes = document.getElementById('docBillingNotes');
    const docDisplayTotal = document.getElementById('docDisplayTotal');
    const docModalSaveAssessmentBtn = document.getElementById('docModalSaveAssessmentBtn');
    const docModalGenerateInvoiceBtn = document.getElementById('docModalGenerateInvoiceBtn');
    const docModalMarkCompletedBtn = document.getElementById('docModalMarkCompletedBtn');
    const docModalRemoveQueueBtn = document.getElementById('docModalRemoveQueueBtn');

    // Invoice Modal
    const invoiceModalOverlay = document.getElementById('invoiceModalOverlay');
    const closeInvoiceModalBtn = document.getElementById('closeInvoiceModalBtn');
    const doneInvoiceBtn = document.getElementById('doneInvoiceBtn');
    const printInvoiceBtn = document.getElementById('printInvoiceBtn');
    const downloadInvoiceBtn = document.getElementById('downloadInvoiceBtn');
    const shareWhatsappBtn = document.getElementById('shareWhatsappBtn');
    const invoicePaper = document.getElementById('invoicePaper');
    const toggleBwModeBtn = document.getElementById('toggleBwModeBtn');
    const invModalMarkCompletedBtn = document.getElementById('invModalMarkCompletedBtn');

    let allPatientsList = [];
    let allVisitsCount = { total: 0, completed: 0 };
    let queueItems = [];
    let activeStatusFilter = 'all';
    let activeDateMode = 'all'; // 'all', 'today', 'yesterday', 'custom'
    let activeCustomDate = '';
    let activeDoctorFilter = 'all';
    let activeEntry = null;
    let currentOpenedInvoice = null;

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
            <button type="button" class="toast-close-btn" aria-label="Close">&times;</button>
            <div class="toast-progress"></div>
        `;
        toastContainer.appendChild(toast);
        const closeBtn = toast.querySelector('.toast-close-btn');
        const dismiss = () => { toast.classList.add('closing'); setTimeout(() => toast.remove(), 250); };
        if (closeBtn) closeBtn.addEventListener('click', dismiss);
        setTimeout(dismiss, 4000);
    }

    // Populate Charge Treatment Dropdown from ClinicCore
    if (docChargeOptionSelect && Array.isArray(C.CLINIC_TREATMENTS)) {
        const uniqueTreats = Array.from(new Set(C.CLINIC_TREATMENTS));
        docChargeOptionSelect.innerHTML = '<option value="">-- Select Treatment Name --</option>' +
            '<option value="__MANUAL__">✏️ Other / Enter Treatment Manually...</option>' +
            uniqueTreats.map(t => `<option value="${C.escapeHtml(t)}">${C.escapeHtml(t)}</option>`).join('');
    }

    function normalizeVisitStatus(visit) {
        const raw = String(visit.visitStatus || visit.status || '').trim().toLowerCase();
        if (raw === 'removed' || raw === 'dismissed' || raw === 'queue removed') return 'Removed';
        if (raw === 'completed') return 'Completed';
        if (raw === 'invoice generated' || raw === 'invoiced') return 'Invoice Generated';
        if (raw === 'pending') return 'Pending';
        const hasInv = Boolean(visit.invoiceNo && !String(visit.invoiceNo).toLowerCase().includes('sheet'));
        const tot = C.parseNum(visit.totalAmount);
        const treat = String(visit.treatment || '').trim();
        if (tot <= 0 && (!hasInv || !treat)) return 'Pending';
        return 'Completed';
    }

    function buildQueueItems(patients) {
        const items = [];
        let completedTotal = 0;
        (patients || []).forEach(p => {
            const visits = Array.isArray(p.visits) && p.visits.length > 0
                ? p.visits
                : [{
                    visitId: '',
                    visitStatus: p.totalBilled > 0 ? 'Completed' : 'Pending',
                    timestamp: p.latestVisit || '',
                    date: C.normalizeYmd(p.latestVisit) || '',
                    doctorConsulted: p.doctorConsulted || 'Dr. Jeswin Jose BDS',
                    chiefComplaint: p.chiefComplaint || p.diseaseHistory || '',
                    diseaseHistory: p.diseaseHistory || '',
                    treatment: '',
                    totalAmount: p.totalBilled || 0,
                    invoiceNo: ''
                }];

            visits.forEach((v, vIdx) => {
                const st = normalizeVisitStatus(v);
                if (st === 'Removed') return;
                if (st === 'Completed') completedTotal++;
                const rawSort = v.appointmentDate || v.date || v.timestamp || v.lastVisitDate || p.latestVisit || '';
                const ymd = C.normalizeYmd(v.appointmentDate || v.date || v.timestamp || v.lastVisitDate || p.latestVisit) || '';
                const sortTs = C.sortableDateTimeKey(v.timestamp || v.date || v.appointmentDate || v.lastVisitDate || p.latestVisit || '');
                items.push({
                    patient: p,
                    visit: v,
                    visitIndex: vIdx,
                    status: st,
                    visitDateYmd: ymd,
                    sortDate: ymd || rawSort,
                    sortTs: sortTs
                });
            });
        });

        allVisitsCount = { total: items.length, completed: completedTotal };

        const rank = { 'Pending': 0, 'Invoice Generated': 1, 'Completed': 2 };
        items.sort((a, b) => {
            const dateCmp = String(b.visitDateYmd || b.sortDate).localeCompare(String(a.visitDateYmd || a.sortDate));
            if (dateCmp !== 0) return dateCmp;
            const rA = rank[a.status] ?? 2;
            const rB = rank[b.status] ?? 2;
            if (rA !== rB) return rA - rB;
            return String(b.sortTs || '').localeCompare(String(a.sortTs || ''));
        });
        return items;
    }

    function populateDoctorFilterDropdown(items) {
        if (!docFilterDoctorSelect) return;
        const previousVal = activeDoctorFilter || 'all';
        const seen = new Set();
        const docs = [];
        const addDoc = (d) => {
            const cleaned = C.cleanDoctor(d);
            if (!cleaned) return;
            const key = cleaned.toLowerCase();
            if (!seen.has(key)) {
                seen.add(key);
                docs.push(cleaned);
            }
        };
        if (docDoctorSelect) {
            Array.from(docDoctorSelect.options).forEach(opt => {
                if (opt.value && opt.value !== 'Other') addDoc(opt.value);
            });
        }
        items.forEach(it => addDoc(it.visit.doctorConsulted || it.patient.doctorConsulted));

        docFilterDoctorSelect.innerHTML = '<option value="all">All Doctors (Show Everyone)</option>' +
            docs.map(d => `<option value="${C.escapeHtml(d)}">${C.escapeHtml(d)}</option>`).join('') +
            '<option value="__MANUAL__">✏️ Type Doctor Name Manually...</option>';
        if (previousVal === '__MANUAL__') {
            docFilterDoctorSelect.value = '__MANUAL__';
            if (docFilterDoctorCustomInput) docFilterDoctorCustomInput.style.display = 'inline-block';
        } else if (previousVal !== 'all' && docs.some(d => d === previousVal)) {
            docFilterDoctorSelect.value = previousVal;
            if (docFilterDoctorCustomInput) docFilterDoctorCustomInput.style.display = 'none';
        } else {
            activeDoctorFilter = 'all';
            docFilterDoctorSelect.value = 'all';
            if (docFilterDoctorCustomInput) docFilterDoctorCustomInput.style.display = 'none';
        }
    }

    function updateRoleAccessBanner() {
        const portal = window.DentalPortal;
        const isAdmin = portal && portal.isAdmin ? portal.isAdmin() : false;
        if (docActiveRoleText) {
            docActiveRoleText.innerHTML = isAdmin
                ? '👑 Viewing as: <strong>Dr. Jeswin (Admin)</strong> — Full clinical &amp; Accounts access unlocked'
                : '🩺 Viewing as: <strong>All Doctors (No Password)</strong> — Same access as Dr. Jeswin except Accounts';
        }
        if (docQuickAllDoctorsBtn) docQuickAllDoctorsBtn.classList.toggle('active', !isAdmin);
        if (docQuickJeswinBtn) docQuickJeswinBtn.classList.toggle('active', isAdmin);
    }

    function updateCounters(items) {
        const pending = items.filter(i => i.status === 'Pending').length;
        const invoiced = items.filter(i => i.status === 'Invoice Generated').length;
        const completed = items.filter(i => i.status === 'Completed').length;
        const activeTotal = pending + invoiced;
        if (pendingCountBadge) pendingCountBadge.textContent = pending;
        if (invoicedCountBadge) invoicedCountBadge.textContent = invoiced;
        if (completedCountBadge) completedCountBadge.textContent = completed;
        if (pillAllCount) pillAllCount.textContent = activeTotal;
        if (pillPendingCount) pillPendingCount.textContent = pending;
        if (pillInvoicedCount) pillInvoicedCount.textContent = invoiced;
        if (pillCompletedCount) pillCompletedCount.textContent = completed;
        if (pillAllVisitsCount) pillAllVisitsCount.textContent = items.length;
    }

    function updateScopedPillCounts(scopedItems) {
        const pending = scopedItems.filter(i => i.status === 'Pending').length;
        const invoiced = scopedItems.filter(i => i.status === 'Invoice Generated').length;
        const completed = scopedItems.filter(i => i.status === 'Completed').length;
        if (pillAllCount) pillAllCount.textContent = pending + invoiced;
        if (pillPendingCount) pillPendingCount.textContent = pending;
        if (pillInvoicedCount) pillInvoicedCount.textContent = invoiced;
        if (pillCompletedCount) pillCompletedCount.textContent = completed;
        if (pillAllVisitsCount) pillAllVisitsCount.textContent = scopedItems.length;
    }

    function getStatusBadgeHtml(status) {
        if (status === 'Pending') {
            return `<span class="doc-status-badge doc-status-pending">⏳ Pending Treatment</span>`;
        }
        if (status === 'Invoice Generated') {
            return `<span class="doc-status-badge doc-status-invoiced">🧾 Invoice Generated</span>`;
        }
        return `<span class="doc-status-badge doc-status-completed">✅ Completed</span>`;
    }

    function getInitials(name) {
        if (!name) return 'PT';
        const parts = name.trim().split(/\s+/);
        if (parts.length === 1) return parts[0].slice(0, 2).toUpperCase();
        return (parts[0][0] + parts[parts.length - 1][0]).toUpperCase();
    }

    function getLocalYmd(dateObj) {
        const y = dateObj.getFullYear();
        const m = String(dateObj.getMonth() + 1).padStart(2, '0');
        const d = String(dateObj.getDate()).padStart(2, '0');
        return `${y}-${m}-${d}`;
    }

    function formatDateGroupLabel(ymd) {
        if (!ymd) return 'Other Dates';
        const today = getLocalYmd(new Date());
        const tomDate = new Date();
        tomDate.setDate(tomDate.getDate() + 1);
        const tomorrow = getLocalYmd(tomDate);
        const yestDate = new Date();
        yestDate.setDate(yestDate.getDate() - 1);
        const yesterday = getLocalYmd(yestDate);
        const display = C.formatDisplayDate(ymd);
        if (ymd === today) return `Today — ${display}`;
        if (ymd === tomorrow) return `Tomorrow — ${display}`;
        if (ymd === yesterday) return `Yesterday — ${display}`;
        return display;
    }

    function renderQueueList() {
        if (!container) return;
        const q = (searchInput ? searchInput.value : '').trim().toLowerCase();
        const qDigits = C.digitsOnly(q);

        const todayYmd = getLocalYmd(new Date());
        const tomDate = new Date();
        tomDate.setDate(tomDate.getDate() + 1);
        const tomorrowYmd = getLocalYmd(tomDate);
        const yestDate = new Date();
        yestDate.setDate(yestDate.getDate() - 1);
        const yesterdayYmd = getLocalYmd(yestDate);

        const normalizedCustomDate = C.normalizeYmd(activeCustomDate);
        const dateAndDoctorScoped = queueItems.filter(item => {
            const entryYmd = item.visitDateYmd || C.normalizeYmd(item.visit.appointmentDate || item.visit.date || item.visit.timestamp || item.patient.latestVisit) || '';
            if (activeDateMode === 'today' && entryYmd !== todayYmd) return false;
            if (activeDateMode === 'tomorrow' && entryYmd !== tomorrowYmd) return false;
            if (activeDateMode === 'yesterday' && entryYmd !== yesterdayYmd) return false;
            if (activeDateMode === 'custom' && normalizedCustomDate && entryYmd !== normalizedCustomDate) return false;

            if (activeDoctorFilter !== 'all') {
                const entryDoc = C.cleanDoctor(item.visit.doctorConsulted || item.patient.doctorConsulted).toLowerCase();
                if (activeDoctorFilter === '__MANUAL__') {
                    const manualDocQ = (docFilterDoctorCustomInput?.value || '').trim().toLowerCase();
                    if (manualDocQ && !entryDoc.includes(manualDocQ)) return false;
                } else if (entryDoc !== activeDoctorFilter.toLowerCase()) {
                    return false;
                }
            }

            if (!q) return true;

            const p = item.patient;
            const v = item.visit;
            const name = (p.fullName || '').toLowerCase();
            const phone = String(p.phone || '');
            const phoneDigits = C.digitsOnly(phone);
            const op = (p.opNumber || '').toLowerCase();
            const opClean = op.replace(/[^a-z0-9]/g, '');
            const qClean = q.replace(/[^a-z0-9]/g, '');
            const doc = (v.doctorConsulted || p.doctorConsulted || '').toLowerCase();
            const comp = (v.chiefComplaint || v.diseaseHistory || p.diseaseHistory || '').toLowerCase();
            const treat = (v.treatment || '').toLowerCase();
            const inv = (v.invoiceNo || '').toLowerCase();

            return name.includes(q) || phone.includes(q) || op.includes(q) ||
                (qClean.length >= 2 && opClean.includes(qClean)) ||
                doc.includes(q) || comp.includes(q) || treat.includes(q) || inv.includes(q) ||
                (qDigits.length >= 3 && (phoneDigits.includes(qDigits) || qDigits.includes(phoneDigits)));
        });

        updateScopedPillCounts(dateAndDoctorScoped);

        const isPastDateFilter = activeDateMode === 'yesterday' || (activeDateMode === 'custom' && normalizedCustomDate && normalizedCustomDate < todayYmd);
        const autoIncludeCompletedForDate = activeStatusFilter === 'all' && isPastDateFilter;

        const filtered = dateAndDoctorScoped.filter(item => {
            if (activeStatusFilter === 'all-visits') return true;
            if (activeStatusFilter === 'all') {
                if (autoIncludeCompletedForDate) return true;
                return item.status !== 'Completed';
            }
            if (activeStatusFilter === 'pending') return item.status === 'Pending';
            if (activeStatusFilter === 'invoiced') return item.status === 'Invoice Generated';
            if (activeStatusFilter === 'completed') return item.status === 'Completed';
            return true;
        });

        if (resultsCounter) {
            const labelWord = activeStatusFilter === 'completed'
                ? 'completed'
                : (activeStatusFilter === 'all-visits' || autoIncludeCompletedForDate ? 'total' : 'active');
            resultsCounter.textContent = `Showing ${filtered.length} ${labelWord} patient${filtered.length === 1 ? '' : 's'}`;
        }

        if (filtered.length === 0) {
            container.innerHTML = `
                <div style="text-align: center; padding: 3rem 1.5rem; background: #ffffff; border-radius: 18px; color: #64748b; border: 2px dashed #cbd5e1;">
                    <div style="font-size: 2rem; margin-bottom: 0.6rem;">🩺</div>
                    <h3 style="font-size: 1.15rem; font-weight: 800; color: #0f172a; margin-bottom: 0.35rem;">${activeStatusFilter === 'completed' ? 'No Completed Visits Match This Filter' : 'No Active Patients Match This Filter'}</h3>
                    <p style="font-size: 0.9rem; max-width: 440px; margin: 0 auto;">${activeStatusFilter === 'completed' ? 'Visits move here automatically once you click their Completed button.' : 'Completed visits move to the Completed tab (and Patient Directory). Try selecting "All Dates" or register a new patient.'}</p>
                </div>
            `;
            return;
        }

        // Group filtered queue items datewise
        const groups = [];
        const groupMap = new Map();
        filtered.forEach((item, idx) => {
            const key = item.visitDateYmd || 'unknown';
            if (!groupMap.has(key)) {
                const g = { key, label: formatDateGroupLabel(item.visitDateYmd), entries: [] };
                groupMap.set(key, g);
                groups.push(g);
            }
            groupMap.get(key).entries.push({ item, idx });
        });

        container.innerHTML = groups.map(group => `
            <section class="doc-date-group">
                <div class="doc-date-group-header">
                    <span>📅 ${C.escapeHtml(group.label)}</span>
                    <span class="doc-date-group-count">${group.entries.length} ${group.entries.length === 1 ? 'patient' : 'patients'}</span>
                </div>
                <div class="patients-grid">
                    ${group.entries.map(({ item, idx }) => {
                        const p = item.patient;
                        const v = item.visit;
                        const initials = getInitials(p.fullName);
                        const doctor = C.cleanDoctor(v.doctorConsulted || p.doctorConsulted) || 'Attending Doctor';
                        const ageVal = C.extractAgeFromDob(p.dob, p.age);
                        const complaint = v.chiefComplaint || v.diseaseHistory || p.chiefComplaint || '';
                        const allergies = v.drugAllergies || p.drugAllergies || '';
                        const treatment = v.treatment || '';
                        const totalAmt = C.parseNum(v.totalAmount);
                        const invNo = v.invoiceNo && !String(v.invoiceNo).toLowerCase().includes('sheet') ? C.cleanBillNo(v.invoiceNo) : '';

                        return `
                            <div class="patient-card">
                                <div class="patient-card-header">
                                    <div class="patient-avatar">${C.escapeHtml(initials)}</div>
                                    <div class="patient-card-title-box">
                                        <div style="display:flex; justify-content:space-between; align-items:flex-start; gap:6px; flex-wrap:wrap;">
                                            <h3 class="patient-name" style="margin:0;">${C.escapeHtml(p.fullName || 'Patient')}</h3>
                                            ${getStatusBadgeHtml(item.status)}
                                        </div>
                                        <div class="patient-sub-info" style="margin-top:4px;">
                                            <span>📞 <a href="tel:${C.escapeHtml(p.phone)}" style="color: #0d9488; font-weight: 600;">${C.escapeHtml(p.phone || 'N/A')}</a></span>
                                            ${p.opNumber ? `<span class="badge-op" style="background:#ccfbf1;color:#0f766e;font-weight:700;padding:2px 8px;border-radius:6px;font-size:0.75rem;font-family:monospace;">${C.escapeHtml(p.opNumber)}</span>` : ''}
                                            ${ageVal ? `<span>• ${C.escapeHtml(ageVal)} yrs</span>` : ''}
                                            ${p.gender ? `<span>• ${C.escapeHtml(p.gender)}</span>` : ''}
                                        </div>
                                    </div>
                                </div>

                                <div class="patient-meta-grid">
                                    <div><span class="doc-doctor-pill">🩺 ${C.escapeHtml(doctor)}</span></div>
                                    <div><strong>Appt Date:</strong> <span style="color:#0f766e;font-weight:700;">${C.escapeHtml(C.formatDisplayDate(v.appointmentDate || v.date || v.timestamp || p.latestVisit))}</span></div>
                                    ${totalAmt > 0 ? `<div><strong>Total:</strong> <span style="color:#0f766e;font-weight:800;">₹${totalAmt.toFixed(2)}</span></div>` : ''}
                                    ${invNo ? `<div><strong>Invoice:</strong> <span style="font-family:monospace;">#${C.escapeHtml(invNo)}</span></div>` : ''}
                                </div>

                                ${complaint ? `
                                    <div class="patient-note-preview">
                                        <strong>Complaint:</strong> ${C.escapeHtml(complaint)}
                                    </div>
                                ` : ''}

                                ${treatment ? `
                                    <div class="patient-note-preview" style="background:#f0fdfa; border-color:#99f6e4; color:#0f766e;">
                                        <strong>Treatment:</strong> ${C.escapeHtml(treatment)}
                                    </div>
                                ` : ''}

                                ${allergies && allergies.toLowerCase() !== 'none' ? `
                                    <div class="doc-allergy-alert">⚠️ Allergy: ${C.escapeHtml(allergies)}</div>
                                ` : ''}

                                <div class="patient-card-actions" style="margin-top:0.85rem;">
                                    <button type="button" class="action-btn btn-doc-view" data-idx="${idx}">
                                        <span>👁️</span> View &amp; Enter Treatment
                                    </button>
                                    <div class="patient-card-sub-actions">
                                        ${(v.invoiceNo || totalAmt > 0) ? `
                                            <button type="button" class="mini-btn btn-doc-card-inv" data-idx="${idx}" style="background:#0d9488; color:white; font-weight:700; border:none; cursor:pointer; padding:5px 10px; border-radius:6px;">
                                                <span>🧾</span> Invoice
                                            </button>
                                        ` : ''}
                                        ${item.status !== 'Completed' ? `
                                        <button type="button" class="mini-btn btn-doc-card-complete" data-idx="${idx}" style="background:#16a34a; color:white; font-weight:700; border:none; cursor:pointer; padding:5px 10px; border-radius:6px;">
                                            <span>✅</span> Completed
                                        </button>
                                        ` : ''}
                                        <button type="button" class="mini-btn btn-doc-card-remove" data-idx="${idx}" style="background:#fee2e2; color:#b91c1c; font-weight:700; border:1px solid #fca5a5; cursor:pointer; padding:5px 10px; border-radius:6px;">
                                            <span>🗑️</span> Remove
                                        </button>
                                    </div>
                                </div>
                            </div>
                        `;
                    }).join('')}
                </div>
            </section>
        `).join('');

        container.querySelectorAll('.btn-doc-view').forEach(btn => {
            btn.addEventListener('click', () => {
                const idx = parseInt(btn.getAttribute('data-idx'), 10);
                if (filtered[idx]) openDoctorViewModal(filtered[idx]);
            });
        });

        container.querySelectorAll('.btn-doc-card-inv').forEach(btn => {
            btn.addEventListener('click', () => {
                const idx = parseInt(btn.getAttribute('data-idx'), 10);
                const item = filtered[idx];
                if (!item) return;
                activeEntry = item;
                const inv = C.resolveInvoicePaymentDetails(item.visit, item.patient) || C.normalizeInvoiceRecord(item.visit, item.patient);
                openInvoiceModal(inv);
            });
        });

        container.querySelectorAll('.btn-doc-card-complete').forEach(btn => {
            btn.addEventListener('click', async () => {
                const idx = parseInt(btn.getAttribute('data-idx'), 10);
                const item = filtered[idx];
                if (!item) return;
                await markEntryCompleted(item);
            });
        });

        container.querySelectorAll('.btn-doc-card-remove').forEach(btn => {
            btn.addEventListener('click', async () => {
                const idx = parseInt(btn.getAttribute('data-idx'), 10);
                const item = filtered[idx];
                if (!item) return;
                await removeEntryFromDoctorPage(item);
            });
        });
    }

    async function loadDoctorQueue(force = false) {
        const cached = C.getCachedSnapshot();
        if (cached.patients.length > 0) {
            allPatientsList = cached.patients;
            queueItems = buildQueueItems(allPatientsList);
            populateDoctorFilterDropdown(queueItems);
            updateCounters(queueItems);
            renderQueueList();
        }

        if (syncLoader) syncLoader.style.display = 'inline-block';
        if (refreshBtn) refreshBtn.disabled = true;
        try {
            const snap = await C.syncAllFromCloud({ force });
            allPatientsList = snap.patients || [];
            queueItems = buildQueueItems(allPatientsList);
            populateDoctorFilterDropdown(queueItems);
            updateCounters(queueItems);
            renderQueueList();
        } catch (err) {
            if (queueItems.length === 0 && container) {
                container.innerHTML = `<div style="text-align:center; padding:2rem; color:#b91c1c;">Could not load patients. Check network connection.</div>`;
            }
        } finally {
            if (syncLoader) syncLoader.style.display = 'none';
            if (refreshBtn) refreshBtn.disabled = false;
        }
    }

    // Custom Charge Row Helpers
    function addCustomChargeRow(initialTitle = '', initialAmount = '') {
        if (!docCustomChargesList) return;
        const row = document.createElement('div');
        row.className = 'custom-charge-row';
        row.innerHTML = `
            <input type="text" class="charge-title-input" placeholder="Charge Name (e.g. Scaling, Lab Fee)" value="${C.escapeHtml(initialTitle)}">
            <input type="number" class="charge-amt-input" min="0" step="any" placeholder="Amount (₹)" value="${initialAmount !== '' ? initialAmount : ''}">
            <button type="button" class="btn-remove-charge" title="Remove Charge">&times;</button>
        `;
        row.querySelector('.charge-title-input').addEventListener('input', calculateDocTotal);
        row.querySelector('.charge-amt-input').addEventListener('input', calculateDocTotal);
        row.querySelector('.btn-remove-charge').addEventListener('click', () => {
            row.remove();
            calculateDocTotal();
        });
        docCustomChargesList.appendChild(row);
        calculateDocTotal();
    }

    function getCustomChargesData() {
        const list = [];
        if (!docCustomChargesList) return list;
        docCustomChargesList.querySelectorAll('.custom-charge-row').forEach(row => {
            const title = (row.querySelector('.charge-title-input')?.value || '').trim();
            const amount = parseFloat(row.querySelector('.charge-amt-input')?.value || 0) || 0;
            if (title || amount > 0) {
                list.push({ title: title || 'Custom Charge', amount });
            }
        });
        return list;
    }

    function calculateDocTotal() {
        const c = Math.max(0, parseFloat(docConsultationCharge?.value || 0) || 0);
        const t = Math.max(0, parseFloat(docTreatmentCharge?.value || 0) || 0);
        const x = Math.max(0, parseFloat(docXrayCharge?.value || 0) || 0);
        const p = Math.max(0, parseFloat(docPharmacyCharge?.value || 0) || 0);
        let cust = 0;
        if (docCustomChargesList) {
            docCustomChargesList.querySelectorAll('.charge-amt-input').forEach(inp => {
                cust += Math.max(0, parseFloat(inp.value) || 0);
            });
        }
        const total = C.roundMoney(c + t + x + p + cust);
        if (docDisplayTotal) docDisplayTotal.textContent = total.toFixed(2);

        const advRaw = docAdvancePayment ? docAdvancePayment.value.trim() : '';
        const isPendingMode = Boolean(docPaymentMode && String(docPaymentMode.value).toLowerCase().includes('pending'));
        const parsedAdv = C.roundMoney(Math.max(0, parseFloat(advRaw) || 0));
        let advAmt = 0;
        let balAmt = 0;
        if (parsedAdv > 0 || isPendingMode) {
            advAmt = parsedAdv;
            balAmt = C.roundMoney(Math.max(0, total - advAmt));
        }
        if (docBalanceRemaining) docBalanceRemaining.value = balAmt.toFixed(2);
        return { total, advAmt, balAmt };
    }

    [docConsultationCharge, docTreatmentCharge, docXrayCharge, docPharmacyCharge, docAdvancePayment].forEach(el => {
        if (el) el.addEventListener('input', calculateDocTotal);
    });
    if (docPaymentMode) {
        docPaymentMode.addEventListener('change', () => {
            const isManualMode = docPaymentMode.value === 'Other';
            if (docPaymentModeCustomGroup) docPaymentModeCustomGroup.style.display = isManualMode ? 'flex' : 'none';
            if (isManualMode && docPaymentModeCustom) docPaymentModeCustom.focus();
            calculateDocTotal();
        });
    }
    if (docTreatmentNos) {
        docTreatmentNos.addEventListener('input', () => {
            if (docTreatmentNos.value !== '' && parseInt(docTreatmentNos.value, 10) < 1) {
                docTreatmentNos.value = '1';
            }
            calculateDocTotal();
        });
    }
    if (docAddCustomChargeBtn) docAddCustomChargeBtn.addEventListener('click', () => addCustomChargeRow('', ''));

    // Treatment Picker & Chips in Modal
    function isManualTreatmentOption(val) {
        return val === '__MANUAL__' || val === 'OTHER / ANY OPTION' || val === 'SELECT ANY OPTION / OTHER';
    }

    function setDocTreatmentValue(val) {
        if (!val) return;
        if (isManualTreatmentOption(val)) {
            if (docCustomTreatmentGroup) docCustomTreatmentGroup.style.display = 'flex';
            if (docChargeOptionSelect) docChargeOptionSelect.value = val === '__MANUAL__' ? '__MANUAL__' : val;
            if (docCustomTreatmentInput) {
                if (val === '__MANUAL__') docCustomTreatmentInput.value = '';
                docCustomTreatmentInput.focus();
            }
            if (docTreatmentInput && val === '__MANUAL__') docTreatmentInput.value = '';
            if (docTreatmentDropdown) docTreatmentDropdown.style.display = 'none';
            return;
        }
        if (docCustomTreatmentGroup) docCustomTreatmentGroup.style.display = 'none';
        if (docTreatmentInput) docTreatmentInput.value = val;
        if (docChargeOptionSelect) docChargeOptionSelect.value = C.CLINIC_TREATMENTS.includes(val) ? val : '__MANUAL__';
        const suggested = C.TREATMENT_SUGGESTED_FEES[val];
        if (suggested !== undefined && docTreatmentCharge) {
            docTreatmentCharge.value = suggested;
            calculateDocTotal();
        }
        if (docQuickTreatments) {
            docQuickTreatments.querySelectorAll('.treatment-chip').forEach(c => {
                c.classList.toggle('active', c.getAttribute('data-treatment') === val);
            });
        }
        if (docTreatmentDropdown) docTreatmentDropdown.style.display = 'none';
    }

    if (docCustomTreatmentInput) {
        docCustomTreatmentInput.addEventListener('input', () => {
            if (docTreatmentInput) docTreatmentInput.value = docCustomTreatmentInput.value;
        });
    }

    if (docQuickTreatments) {
        docQuickTreatments.querySelectorAll('.treatment-chip').forEach(chip => {
            chip.addEventListener('click', (e) => {
                e.preventDefault();
                setDocTreatmentValue(chip.getAttribute('data-treatment'));
            });
        });
    }

    if (docChargeOptionSelect) {
        docChargeOptionSelect.addEventListener('change', () => {
            if (docChargeOptionSelect.value) setDocTreatmentValue(docChargeOptionSelect.value);
        });
    }

    if (docTreatmentInput) {
        function filterDocTreatments(query) {
            if (!docTreatmentDropdown) return;
            const q = (query || '').trim().toLowerCase();
            const matches = C.CLINIC_TREATMENTS.filter(t => !q || t.toLowerCase().includes(q));
            let html = '';
            if (q.length > 0) {
                html += `<div class="treatment-suggest-item custom-option" data-value="${C.escapeHtml(query.trim())}">
                    <span>✨ Use "<strong>${C.escapeHtml(query.trim())}</strong>"</span>
                    <span style="font-size:0.75rem;color:#0d9488;font-weight:700;">Select</span>
                </div>`;
            }
            html += matches.map(t => `<div class="treatment-suggest-item" data-value="${C.escapeHtml(t)}"><span>${C.escapeHtml(t)}</span><span style="font-size:0.7rem;color:#0d9488;opacity:0.8;">Select</span></div>`).join('');
            docTreatmentDropdown.innerHTML = html;
            docTreatmentDropdown.style.display = 'block';
            docTreatmentDropdown.querySelectorAll('.treatment-suggest-item').forEach(item => {
                item.addEventListener('click', (e) => {
                    e.stopPropagation();
                    setDocTreatmentValue(item.getAttribute('data-value'));
                });
            });
        }
        docTreatmentInput.addEventListener('focus', () => filterDocTreatments(docTreatmentInput.value));
        docTreatmentInput.addEventListener('input', () => filterDocTreatments(docTreatmentInput.value));
        document.addEventListener('click', (e) => {
            if (docTreatmentDropdown && !docTreatmentInput.contains(e.target) && !docTreatmentDropdown.contains(e.target)) {
                docTreatmentDropdown.style.display = 'none';
            }
        });
    }

    document.querySelectorAll('.doc-preset-chip').forEach(btn => {
        btn.addEventListener('click', () => {
            const type = btn.getAttribute('data-type');
            const amt = parseFloat(btn.getAttribute('data-amt')) || 0;
            const action = btn.getAttribute('data-action');
            if (action === 'clear') {
                if (docConsultationCharge) docConsultationCharge.value = '';
                if (docTreatmentCharge) docTreatmentCharge.value = '';
                if (docTreatmentNos) docTreatmentNos.value = '1';
                if (docXrayCharge) docXrayCharge.value = '';
                if (docPharmacyCharge) docPharmacyCharge.value = '';
                if (docAdvancePayment) docAdvancePayment.value = '';
                if (docCustomChargesList) docCustomChargesList.innerHTML = '';
            } else if (type === 'consultation' && docConsultationCharge) {
                docConsultationCharge.value = amt;
            } else if (type === 'xray' && docXrayCharge) {
                docXrayCharge.value = amt;
            } else if (type === 'pharmacy' && docPharmacyCharge) {
                docPharmacyCharge.value = amt;
            }
            calculateDocTotal();
        });
    });

    if (docDoctorSelect) {
        docDoctorSelect.addEventListener('change', () => {
            if (docDoctorSelect.value === 'Other') {
                if (docCustomDoctorGroup) docCustomDoctorGroup.style.display = 'flex';
                if (docDoctorCustomInput) docDoctorCustomInput.focus();
            } else if (docCustomDoctorGroup) {
                docCustomDoctorGroup.style.display = 'none';
            }
        });
    }

    if (docMedicalHistorySelect && docMedicalHistoryInput) {
        docMedicalHistorySelect.addEventListener('change', () => {
            const sel = docMedicalHistorySelect.value;
            if (sel === 'Other') {
                docMedicalHistoryInput.value = '';
                docMedicalHistoryInput.placeholder = 'Specify medical condition...';
                docMedicalHistoryInput.focus();
            } else {
                docMedicalHistoryInput.value = sel;
            }
        });
    }

    function getEffectiveDocMedicalHistory() {
        const inp = (docMedicalHistoryInput?.value || '').trim();
        if (inp && inp !== 'None' && inp !== 'No Significant Medical History') return inp;
        const sel = (docMedicalHistorySelect?.value || '').trim();
        if (sel && sel !== 'Other' && sel !== 'None') return sel;
        return '';
    }

    // Open View Modal for a Patient Visit
    function openDoctorViewModal(item) {
        activeEntry = item;
        const p = item.patient;
        const v = item.visit;
        const status = item.status;

        if (docModalAvatar) docModalAvatar.textContent = getInitials(p.fullName);
        if (docModalPatientName) docModalPatientName.textContent = p.fullName || 'Patient Consultation';
        if (docModalPatientMeta) docModalPatientMeta.textContent = `${p.opNumber || 'No OP'} • 📞 ${p.phone || 'N/A'}`;
        if (docModalStatusBadge) {
            docModalStatusBadge.className = 'doc-status-badge ' +
                (status === 'Pending' ? 'doc-status-pending' : (status === 'Invoice Generated' ? 'doc-status-invoiced' : 'doc-status-completed'));
            docModalStatusBadge.textContent = status === 'Pending' ? '⏳ Pending Treatment' : (status === 'Invoice Generated' ? '🧾 Invoice Generated' : '✅ Completed');
        }

        const ageVal = C.extractAgeFromDob(p.dob, p.age);
        if (docSumOp) docSumOp.textContent = p.opNumber || 'N/A';
        if (docSumPhone) docSumPhone.textContent = p.phone || 'N/A';
        if (docSumAgeGender) docSumAgeGender.textContent = `${ageVal ? ageVal + ' yrs' : 'Age N/A'} / ${p.gender || 'N/A'}`;
        if (docSumDate) docSumDate.textContent = C.formatDisplayDate(v.appointmentDate || v.date || v.timestamp || p.latestVisit);
        if (docSumAddress) docSumAddress.textContent = p.address || p.email || 'None';
        if (docSumMed) docSumMed.textContent = p.medicalHistory || 'None reported';
        if (docSumComplaint) docSumComplaint.textContent = v.chiefComplaint || v.diseaseHistory || p.chiefComplaint || 'None recorded';

        const allergies = v.drugAllergies || p.drugAllergies || '';
        if (docSumAllergyBox && docSumAllergyText) {
            if (allergies && allergies.toLowerCase() !== 'none') {
                docSumAllergyText.textContent = allergies;
                docSumAllergyBox.style.display = 'block';
            } else {
                docSumAllergyBox.style.display = 'none';
            }
        }

        // Pre-fill Doctor & Treatment & Charges
        const docName = C.cleanDoctor(v.doctorConsulted || p.doctorConsulted) || 'Dr. Jeswin Jose BDS';
        if (docDoctorSelect) {
            let matched = false;
            for (const opt of docDoctorSelect.options) {
                if (opt.value && opt.value !== 'Other' && (opt.value.toLowerCase() === docName.toLowerCase() || opt.value.toLowerCase().includes(docName.toLowerCase()))) {
                    docDoctorSelect.value = opt.value;
                    if (docCustomDoctorGroup) docCustomDoctorGroup.style.display = 'none';
                    matched = true;
                    break;
                }
            }
            if (!matched) {
                docDoctorSelect.value = 'Other';
                if (docCustomDoctorGroup) docCustomDoctorGroup.style.display = 'flex';
                if (docDoctorCustomInput) docDoctorCustomInput.value = docName;
            }
        }

        const medHistRaw = String(v.medicalHistory || p.medicalHistory || '').trim();
        const medClean = (medHistRaw && medHistRaw !== 'None' && medHistRaw !== 'No Significant Medical History') ? medHistRaw : '';
        if (docMedicalHistoryInput) docMedicalHistoryInput.value = medClean;
        if (docMedicalHistorySelect) {
            if (!medClean) {
                docMedicalHistorySelect.value = '';
            } else {
                const hasOpt = Array.from(docMedicalHistorySelect.options).some(o => o.value === medClean);
                docMedicalHistorySelect.value = hasOpt ? medClean : 'Other';
            }
        }
        const allergiesClean = (allergies && allergies.toLowerCase() !== 'none') ? allergies : '';
        if (docDrugAllergiesInput) docDrugAllergiesInput.value = allergiesClean;

        if (docChiefComplaintInput) docChiefComplaintInput.value = v.chiefComplaint || v.diseaseHistory || '';
        const existingTreat = (status === 'Pending' && !v.treatment) ? '' : (v.treatment || '');
        if (docTreatmentInput) docTreatmentInput.value = existingTreat;
        const isKnownTreat = C.CLINIC_TREATMENTS.includes(existingTreat);
        if (docChargeOptionSelect) {
            docChargeOptionSelect.value = existingTreat ? (isKnownTreat ? existingTreat : '__MANUAL__') : '';
        }
        if (docCustomTreatmentGroup && docCustomTreatmentInput) {
            const showManualTreat = Boolean(existingTreat && !isKnownTreat);
            docCustomTreatmentGroup.style.display = showManualTreat ? 'flex' : 'none';
            docCustomTreatmentInput.value = showManualTreat ? existingTreat : '';
        }
        if (docQuickTreatments) {
            docQuickTreatments.querySelectorAll('.treatment-chip').forEach(c => {
                c.classList.toggle('active', c.getAttribute('data-treatment') === existingTreat);
            });
        }
        if (docTreatmentDropdown) docTreatmentDropdown.style.display = 'none';

        const resolvedModalInv = C.resolveInvoicePaymentDetails(v, p) || v;
        const cChargePrefill = C.parseNum(v.consultationCharge) || C.parseNum(resolvedModalInv.consultationCharge);
        const tChargePrefill = C.parseNum(v.treatmentCharge) || C.parseNum(resolvedModalInv.treatmentCharge);
        const xChargePrefill = C.parseNum(v.xrayCharge) || C.parseNum(resolvedModalInv.xrayCharge);
        const pChargePrefill = C.parseNum(v.pharmacyCharge) || C.parseNum(resolvedModalInv.pharmacyCharge);
        const advPrefill = C.parseNum(v.advancePayment) || C.parseNum(resolvedModalInv.advancePayment);

        if (docConsultationCharge) docConsultationCharge.value = cChargePrefill > 0 ? cChargePrefill : '';
        if (docTreatmentCharge) docTreatmentCharge.value = tChargePrefill > 0 ? tChargePrefill : '';
        if (docTreatmentNos) docTreatmentNos.value = v.treatmentNos || resolvedModalInv.treatmentNos || 1;
        if (docXrayCharge) docXrayCharge.value = xChargePrefill > 0 ? xChargePrefill : '';
        if (docPharmacyCharge) docPharmacyCharge.value = pChargePrefill > 0 ? pChargePrefill : '';
        const rawMode = (resolvedModalInv.paymentMode || v.paymentMode || 'UPI / Online').trim();
        const standardModes = ['Cash', 'UPI / Online', 'Card', 'Pending'];
        if (docPaymentMode) {
            if (standardModes.includes(rawMode)) {
                docPaymentMode.value = rawMode;
                if (docPaymentModeCustomGroup) docPaymentModeCustomGroup.style.display = 'none';
                if (docPaymentModeCustom) docPaymentModeCustom.value = '';
            } else {
                docPaymentMode.value = 'Other';
                if (docPaymentModeCustomGroup) docPaymentModeCustomGroup.style.display = 'flex';
                if (docPaymentModeCustom) docPaymentModeCustom.value = rawMode;
            }
        }
        if (docAdvancePayment) docAdvancePayment.value = advPrefill > 0 ? advPrefill : '';
        if (docBillingNotes) docBillingNotes.value = v.notes || resolvedModalInv.notes || '';

        if (docCustomChargesList) {
            docCustomChargesList.innerHTML = '';
            C.parseCustomCharges(v.customCharges).forEach(cc => addCustomChargeRow(cc.title, cc.amount));
        }

        if (docModalSaveAssessmentBtn) {
        docModalSaveAssessmentBtn.addEventListener('click', async () => {
            if (!activeEntry) return;
            const p = activeEntry.patient;
            const v = activeEntry.visit;
            const medHistoryVal = getEffectiveDocMedicalHistory();
            const allergiesVal = (docDrugAllergiesInput?.value || '').trim();
            const complaint = (docChiefComplaintInput?.value || '').trim();
            const docName = (docDoctorSelect?.value === 'Other'
                ? (docDoctorCustomInput?.value || '').trim()
                : docDoctorSelect?.value) || 'Dr. Jeswin Jose BDS';

            docModalSaveAssessmentBtn.disabled = true;
            docModalSaveAssessmentBtn.textContent = 'Saving...';
            try {
                const res = await C.saveClinicalAssessment({
                    visitId: v.visitId || '',
                    invoiceNo: v.invoiceNo || '',
                    opNumber: p.opNumber || '',
                    phone: p.phone || '',
                    fullName: p.fullName || '',
                    visitDate: activeEntry.visitDateYmd || C.normalizeYmd(v.appointmentDate || v.date || v.timestamp || p.latestVisit),
                    visitIndex: typeof activeEntry.visitIndex === 'number' ? activeEntry.visitIndex : -1,
                    doctorConsulted: docName,
                    medicalHistory: medHistoryVal,
                    drugAllergies: allergiesVal,
                    chiefComplaint: complaint
                });

                const snap = C.getCachedSnapshot();
                allPatientsList = snap.patients || allPatientsList;
                queueItems = buildQueueItems(allPatientsList);
                populateDoctorFilterDropdown(queueItems);
                updateCounters(queueItems);
                renderQueueList();

                if (docSumMed) docSumMed.textContent = medHistoryVal || 'None reported';
                if (docSumComplaint) docSumComplaint.textContent = complaint || 'None recorded';
                if (docSumAllergyBox && docSumAllergyText) {
                    if (allergiesVal && allergiesVal.toLowerCase() !== 'none') {
                        docSumAllergyText.textContent = allergiesVal;
                        docSumAllergyBox.style.display = 'block';
                    } else {
                        docSumAllergyBox.style.display = 'none';
                    }
                }

                showToast(
                    res.synced ? 'Assessment Saved & Synced 🩺' : 'Assessment Saved Locally 🩺',
                    `Clinical assessment updated for ${p.fullName || 'Patient'}.`,
                    res.synced ? 'success' : 'info'
                );
            } finally {
                docModalSaveAssessmentBtn.disabled = false;
                docModalSaveAssessmentBtn.innerHTML = '<span>💾</span> Save Assessment';
            }
        });
    }

    if (docModalMarkCompletedBtn) {
            docModalMarkCompletedBtn.disabled = (status === 'Completed');
            docModalMarkCompletedBtn.innerHTML = status === 'Completed'
                ? '<span>✅</span> Completed'
                : '<span>✅</span> Mark as Completed';
        }

        calculateDocTotal();
        if (docViewModalOverlay) docViewModalOverlay.classList.add('active');
    }

    function closeDoctorViewModal() {
        if (docViewModalOverlay) docViewModalOverlay.classList.remove('active');
    }
    if (closeDocViewModalBtn) closeDocViewModalBtn.addEventListener('click', closeDoctorViewModal);
    if (cancelDocViewModalBtn) cancelDocViewModalBtn.addEventListener('click', closeDoctorViewModal);
    if (docViewModalOverlay) {
        docViewModalOverlay.addEventListener('click', (e) => {
            if (e.target === docViewModalOverlay) closeDoctorViewModal();
        });
    }

    // Generate Invoice Action from Doctor View Modal
    if (docModalGenerateInvoiceBtn) {
        docModalGenerateInvoiceBtn.addEventListener('click', async () => {
            if (!activeEntry) return;
            const p = activeEntry.patient;
            const v = activeEntry.visit;

            const { total, advAmt, balAmt } = calculateDocTotal();
            const customTreatTyped = (docCustomTreatmentInput?.value || '').trim();
            const rawTreat = (docTreatmentInput?.value || '').trim();
            const treatName = (rawTreat && !isManualTreatmentOption(rawTreat)) ? rawTreat : customTreatTyped;
            const complaint = (docChiefComplaintInput?.value || '').trim();
            const medHistoryVal = getEffectiveDocMedicalHistory();
            const allergiesVal = (docDrugAllergiesInput?.value || '').trim();
            const docName = (docDoctorSelect?.value === 'Other'
                ? (docDoctorCustomInput?.value || '').trim()
                : docDoctorSelect?.value) || 'Dr. Jeswin Jose BDS';
            const paymentModeVal = (docPaymentMode?.value === 'Other'
                ? (docPaymentModeCustom?.value || '').trim()
                : docPaymentMode?.value) || 'Cash';

            if (!treatName && total <= 0) {
                showToast('Enter Treatment or Charges', 'Please select a treatment or enter charges before generating the invoice.', 'error');
                return;
            }

            docModalGenerateInvoiceBtn.disabled = true;
            docModalGenerateInvoiceBtn.textContent = 'Generating...';

            try {
                const cAmt = C.roundMoney(Math.max(0, parseFloat(docConsultationCharge?.value || 0) || 0));
                const tAmt = C.roundMoney(Math.max(0, parseFloat(docTreatmentCharge?.value || 0) || 0));
                const tNos = Math.max(1, parseInt(docTreatmentNos?.value || 1, 10) || 1);
                const tRate = tNos > 0 && tAmt > 0 ? C.roundMoney(tAmt / tNos) : tAmt;
                const xAmt = C.roundMoney(Math.max(0, parseFloat(docXrayCharge?.value || 0) || 0));
                const pAmt = C.roundMoney(Math.max(0, parseFloat(docPharmacyCharge?.value || 0) || 0));
                const customs = getCustomChargesData();
                const dateStr = C.normalizeYmd(v.date || v.timestamp) || C.localDateYmd();
                const apptDateStr = C.normalizeYmd(v.appointmentDate || v.date || v.timestamp) || dateStr;
                const datePrefix = dateStr.replace(/-/g, '');
                const invNo = (v.invoiceNo && !String(v.invoiceNo).toLowerCase().includes('sheet'))
                    ? v.invoiceNo
                    : C.newInvoiceNo(dateStr);

                const nextStatus = activeEntry.status === 'Completed' ? 'Completed' : 'Invoice Generated';

                const res = await C.completePatientTreatment({
                    visitId: v.visitId || `VIS-${datePrefix}-${Math.floor(1000 + Math.random() * 9000)}`,
                    visitStatus: nextStatus,
                    invoiceNo: invNo,
                    date: dateStr,
                    appointmentDate: apptDateStr,
                    timestamp: v.timestamp || C.localTimestampStr(),
                    opNumber: p.opNumber || '',
                    fullName: p.fullName || 'Patient',
                    patientName: p.fullName || 'Patient',
                    phone: p.phone || '',
                    address: p.address || p.email || '',
                    email: p.email || p.address || '',
                    age: p.age || '',
                    dob: p.dob || '',
                    gender: p.gender || '',
                    medicalHistory: medHistoryVal,
                    drugAllergies: allergiesVal,
                    chiefComplaint: complaint,
                    diseaseHistory: complaint && treatName ? `${complaint} - ${treatName}` : (treatName || complaint),
                    doctorConsulted: docName,
                    treatment: treatName || complaint || 'Dental Consultation & Treatment',
                    treatmentCharge: tAmt,
                    treatmentNos: tNos,
                    treatmentRate: tRate,
                    consultationCharge: cAmt,
                    xrayCharge: xAmt,
                    pharmacyCharge: pAmt,
                    customCharges: customs,
                    totalAmount: total,
                    advancePayment: advAmt,
                    balanceRemaining: balAmt,
                    paymentMode: paymentModeVal,
                    notes: (docBillingNotes?.value || '').trim()
                });

                const snap = C.getCachedSnapshot();
                allPatientsList = snap.patients || allPatientsList;
                queueItems = buildQueueItems(allPatientsList);
                populateDoctorFilterDropdown(queueItems);
                updateCounters(queueItems);
                renderQueueList();

                // Update activeEntry reference so Mark as Completed inside Invoice Modal targets this exact visit
                const updatedItem = queueItems.find(it =>
                    (res.visitId && it.visit.visitId === res.visitId) ||
                    (res.invoice && C.cleanInvKey(it.visit.invoiceNo) === C.cleanInvKey(res.invoice.invoiceNo))
                );
                if (updatedItem) {
                    activeEntry = updatedItem;
                } else if (activeEntry) {
                    activeEntry = {
                        ...activeEntry,
                        status: nextStatus,
                        visit: {
                            ...activeEntry.visit,
                            visitId: res.visitId || activeEntry.visit.visitId || '',
                            invoiceNo: (res.invoice && res.invoice.invoiceNo) || invNo,
                            visitStatus: nextStatus
                        }
                    };
                }

                closeDoctorViewModal();
                openInvoiceModal(res.invoice);
                showToast(
                    res.synced ? 'Invoice Generated & Synced! 🧾' : 'Invoice Generated Locally 🧾',
                    `Bill #${C.cleanBillNo(res.invoice.invoiceNo)} • ₹${total.toFixed(2)}`,
                    res.synced ? 'success' : 'info'
                );
            } finally {
                docModalGenerateInvoiceBtn.disabled = false;
                docModalGenerateInvoiceBtn.innerHTML = '<span>🧾</span> Generate Invoice';
            }
        });
    }

    async function markEntryCompleted(item) {
        if (!item) return;
        const p = item.patient;
        const v = item.visit;
        const res = await C.updatePatientVisitStatus({
            visitId: v.visitId || '',
            invoiceNo: v.invoiceNo || '',
            opNumber: p.opNumber || '',
            phone: p.phone || '',
            fullName: p.fullName || '',
            visitDate: item.visitDateYmd || C.normalizeYmd(v.date || v.timestamp || p.latestVisit),
            visitIndex: typeof item.visitIndex === 'number' ? item.visitIndex : -1,
            visitStatus: 'Completed'
        });

        const snap = C.getCachedSnapshot();
        allPatientsList = snap.patients || allPatientsList;
        queueItems = buildQueueItems(allPatientsList);
        populateDoctorFilterDropdown(queueItems);
        updateCounters(queueItems);
        renderQueueList();

        showToast(
            'Moved to Completed ✅',
            `${p.fullName || 'Patient'} moved to the Completed tab & Patient Directory${res.synced ? ' & synced' : ''}.`,
            'success'
        );
    }

    async function removeEntryFromDoctorPage(item) {
        if (!item) return false;
        const p = item.patient;
        const v = item.visit;
        const patientLabel = p.fullName || 'this patient';
        const confirmed = window.confirm(
            `Remove ${patientLabel} from the Doctor page?\n\nNote: This only removes the visit from the Doctor page queue. Patient details & invoices remain saved in the Patients Directory.`
        );
        if (!confirmed) return false;

        const res = await C.updatePatientVisitStatus({
            visitId: v.visitId || '',
            invoiceNo: v.invoiceNo || '',
            opNumber: p.opNumber || '',
            phone: p.phone || '',
            fullName: p.fullName || '',
            visitDate: item.visitDateYmd || C.normalizeYmd(v.date || v.timestamp || p.latestVisit),
            visitIndex: typeof item.visitIndex === 'number' ? item.visitIndex : -1,
            visitStatus: 'Removed'
        });

        const snap = C.getCachedSnapshot();
        allPatientsList = snap.patients || allPatientsList;
        queueItems = buildQueueItems(allPatientsList);
        populateDoctorFilterDropdown(queueItems);
        updateCounters(queueItems);
        renderQueueList();

        showToast(
            'Removed from Doctor Page 🗑️',
            `${patientLabel} removed from the Doctor queue (saved in Patients Directory)${res.synced ? ' & synced' : ''}.`,
            'success'
        );
        return true;
    }

    if (docModalSaveAssessmentBtn) {
        docModalSaveAssessmentBtn.addEventListener('click', async () => {
            if (!activeEntry) return;
            const p = activeEntry.patient;
            const v = activeEntry.visit;
            const medHistoryVal = getEffectiveDocMedicalHistory();
            const allergiesVal = (docDrugAllergiesInput?.value || '').trim();
            const complaint = (docChiefComplaintInput?.value || '').trim();
            const docName = (docDoctorSelect?.value === 'Other'
                ? (docDoctorCustomInput?.value || '').trim()
                : docDoctorSelect?.value) || 'Dr. Jeswin Jose BDS';

            docModalSaveAssessmentBtn.disabled = true;
            docModalSaveAssessmentBtn.textContent = 'Saving...';
            try {
                const res = await C.saveClinicalAssessment({
                    visitId: v.visitId || '',
                    invoiceNo: v.invoiceNo || '',
                    opNumber: p.opNumber || '',
                    phone: p.phone || '',
                    fullName: p.fullName || '',
                    visitDate: activeEntry.visitDateYmd || C.normalizeYmd(v.appointmentDate || v.date || v.timestamp || p.latestVisit),
                    visitIndex: typeof activeEntry.visitIndex === 'number' ? activeEntry.visitIndex : -1,
                    doctorConsulted: docName,
                    medicalHistory: medHistoryVal,
                    drugAllergies: allergiesVal,
                    chiefComplaint: complaint
                });

                const snap = C.getCachedSnapshot();
                allPatientsList = snap.patients || allPatientsList;
                queueItems = buildQueueItems(allPatientsList);
                populateDoctorFilterDropdown(queueItems);
                updateCounters(queueItems);
                renderQueueList();

                if (docSumMed) docSumMed.textContent = medHistoryVal || 'None reported';
                if (docSumComplaint) docSumComplaint.textContent = complaint || 'None recorded';
                if (docSumAllergyBox && docSumAllergyText) {
                    if (allergiesVal && allergiesVal.toLowerCase() !== 'none') {
                        docSumAllergyText.textContent = allergiesVal;
                        docSumAllergyBox.style.display = 'block';
                    } else {
                        docSumAllergyBox.style.display = 'none';
                    }
                }

                showToast(
                    res.synced ? 'Assessment Saved & Synced 🩺' : 'Assessment Saved Locally 🩺',
                    `Clinical assessment updated for ${p.fullName || 'Patient'}.`,
                    res.synced ? 'success' : 'info'
                );
            } finally {
                docModalSaveAssessmentBtn.disabled = false;
                docModalSaveAssessmentBtn.innerHTML = '<span>💾</span> Save Assessment';
            }
        });
    }

    if (docModalMarkCompletedBtn) {
        docModalMarkCompletedBtn.addEventListener('click', async () => {
            if (!activeEntry) return;
            docModalMarkCompletedBtn.disabled = true;
            await markEntryCompleted(activeEntry);
            closeDoctorViewModal();
        });
    }

    if (docModalRemoveQueueBtn) {
        docModalRemoveQueueBtn.addEventListener('click', async () => {
            if (!activeEntry) return;
            docModalRemoveQueueBtn.disabled = true;
            const removed = await removeEntryFromDoctorPage(activeEntry);
            docModalRemoveQueueBtn.disabled = false;
            if (removed) closeDoctorViewModal();
        });
    }

    // Invoice Modal Presentation
    function openInvoiceModal(inv) {
        currentOpenedInvoice = C.renderInvoiceModalContent(inv, document);
        if (invModalMarkCompletedBtn) {
            const isAlreadyDone = activeEntry && activeEntry.status === 'Completed';
            invModalMarkCompletedBtn.disabled = Boolean(isAlreadyDone);
            invModalMarkCompletedBtn.innerHTML = isAlreadyDone
                ? '<span>✅</span> Completed'
                : '<span>✅</span> Mark as Completed';
        }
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
    if (invModalMarkCompletedBtn) {
        invModalMarkCompletedBtn.addEventListener('click', async () => {
            const target = activeEntry || (currentOpenedInvoice ? {
                patient: {
                    opNumber: currentOpenedInvoice.opNumber || '',
                    phone: currentOpenedInvoice.phone || '',
                    fullName: currentOpenedInvoice.fullName || ''
                },
                visit: {
                    visitId: currentOpenedInvoice.visitId || '',
                    invoiceNo: currentOpenedInvoice.invoiceNo || ''
                }
            } : null);
            if (!target) return;
            invModalMarkCompletedBtn.disabled = true;
            await markEntryCompleted(target);
            closeInvoiceModal();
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

    // Search & Filter Events
    if (searchInput) {
        searchInput.addEventListener('input', () => {
            if (searchClearBtn) searchClearBtn.style.display = searchInput.value.trim() ? 'flex' : 'none';
            renderQueueList();
        });
    }
    if (searchClearBtn && searchInput) {
        searchClearBtn.addEventListener('click', () => {
            searchInput.value = '';
            searchClearBtn.style.display = 'none';
            renderQueueList();
        });
    }
    document.querySelectorAll('.patient-dir-pill[data-status]').forEach(btn => {
        btn.addEventListener('click', () => {
            document.querySelectorAll('.patient-dir-pill[data-status]').forEach(b => b.classList.remove('active'));
            btn.classList.add('active');
            activeStatusFilter = btn.getAttribute('data-status') || 'all';
            renderQueueList();
        });
    });

    document.querySelectorAll('.doc-date-pill[data-date-mode]').forEach(btn => {
        btn.addEventListener('click', () => {
            document.querySelectorAll('.doc-date-pill[data-date-mode]').forEach(b => b.classList.remove('active'));
            btn.classList.add('active');
            activeDateMode = btn.getAttribute('data-date-mode') || 'all';
            if (activeDateMode !== 'custom' && docDatePickerInput) {
                docDatePickerInput.value = '';
                activeCustomDate = '';
                if (docClearDateBtn) docClearDateBtn.style.display = 'none';
            }
            renderQueueList();
        });
    });

    if (docDatePickerInput) {
        const handleDatePickerUpdate = () => {
            activeCustomDate = C.normalizeYmd(docDatePickerInput.value || '') || (docDatePickerInput.value || '').trim();
            if (activeCustomDate) {
                activeDateMode = 'custom';
                document.querySelectorAll('.doc-date-pill[data-date-mode]').forEach(b => b.classList.remove('active'));
                if (docClearDateBtn) docClearDateBtn.style.display = 'inline-flex';
            } else {
                activeDateMode = 'all';
                document.querySelectorAll('.doc-date-pill[data-date-mode]').forEach(b => b.classList.remove('active'));
                const allBtn = document.querySelector('.doc-date-pill[data-date-mode="all"]');
                if (allBtn) allBtn.classList.add('active');
                if (docClearDateBtn) docClearDateBtn.style.display = 'none';
            }
            renderQueueList();
        };
        docDatePickerInput.addEventListener('change', handleDatePickerUpdate);
        docDatePickerInput.addEventListener('input', handleDatePickerUpdate);
    }

    if (docClearDateBtn && docDatePickerInput) {
        docClearDateBtn.addEventListener('click', () => {
            docDatePickerInput.value = '';
            activeCustomDate = '';
            activeDateMode = 'all';
            docClearDateBtn.style.display = 'none';
            document.querySelectorAll('.doc-date-pill[data-date-mode]').forEach(b => b.classList.remove('active'));
            const allBtn = document.querySelector('.doc-date-pill[data-date-mode="all"]');
            if (allBtn) allBtn.classList.add('active');
            renderQueueList();
        });
    }

    if (docFilterDoctorSelect) {
        docFilterDoctorSelect.addEventListener('change', () => {
            activeDoctorFilter = docFilterDoctorSelect.value || 'all';
            if (docFilterDoctorCustomInput) {
                const isManual = activeDoctorFilter === '__MANUAL__';
                docFilterDoctorCustomInput.style.display = isManual ? 'inline-block' : 'none';
                if (isManual) docFilterDoctorCustomInput.focus();
            }
            renderQueueList();
        });
    }

    if (docFilterDoctorCustomInput) {
        docFilterDoctorCustomInput.addEventListener('input', () => renderQueueList());
    }

    if (docQuickAllDoctorsBtn) {
        docQuickAllDoctorsBtn.addEventListener('click', () => {
            if (window.DentalPortal && window.DentalPortal.setRole) {
                window.DentalPortal.setRole('doctor');
            }
            activeDoctorFilter = 'all';
            if (docFilterDoctorSelect) docFilterDoctorSelect.value = 'all';
            renderQueueList();
        });
    }

    if (docQuickJeswinBtn) {
        docQuickJeswinBtn.addEventListener('click', () => {
            if (window.DentalPortal && window.DentalPortal.setRole) {
                window.DentalPortal.setRole('admin');
            }
        });
    }

    if (refreshBtn) refreshBtn.addEventListener('click', () => loadDoctorQueue(true));
    window.addEventListener('dental_role_changed', () => {
        updateRoleAccessBanner();
        loadDoctorQueue(false);
    });

    updateRoleAccessBanner();
    loadDoctorQueue(false);
});

