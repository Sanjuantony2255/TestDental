/**
 * Manjaly Multi Speciality Dental Care
 * Registered Patients Directory Controller (Mirrors Flutter PatientsScreen)
 */
document.addEventListener('DOMContentLoaded', () => {
    const C = window.ClinicCore;

    const patientsCardsContainer = document.getElementById('patientsCardsContainer');
    const totalPatientsBadge = document.getElementById('totalPatientsBadge');
    const totalVisitsBadge = document.getElementById('totalVisitsBadge');
    const totalInvoicesBadge = document.getElementById('totalInvoicesBadge');
    if (totalInvoicesBadge && totalInvoicesBadge.parentElement) {
        totalInvoicesBadge.parentElement.style.display = 'none';
    }
    const patientFilterInput = document.getElementById('patientFilterInput');
    const refreshPatientsBtn = document.getElementById('refreshPatientsBtn');
    const patientsLoader = document.getElementById('patientsLoader');
    const patientsMessage = document.getElementById('patientsMessage');
    const patientFilterClearBtn = document.getElementById('patientFilterClearBtn');
    const toastContainer = document.getElementById('toastContainer');

    // View Patient Modal Elements
    const viewPatientModalOverlay = document.getElementById('viewPatientModalOverlay');
    const closePatientModalBtn = document.getElementById('closePatientModalBtn');
    const donePatientModalBtn = document.getElementById('donePatientModalBtn');
    const modalPatientAvatar = document.getElementById('modalPatientAvatar');
    const modalPatientName = document.getElementById('modalPatientName');
    const modalPatientPhone = document.getElementById('modalPatientPhone');
    const modalOpVal = document.getElementById('modalOpVal');
    const modalPhoneVal = document.getElementById('modalPhoneVal');
    const modalEmailVal = document.getElementById('modalEmailVal');
    const modalDobVal = document.getElementById('modalDobVal');
    const modalGenderVal = document.getElementById('modalGenderVal');
    const modalDoctorVal = document.getElementById('modalDoctorVal');
    const modalVisitsCountVal = document.getElementById('modalVisitsCountVal');
    const modalMedicalVal = document.getElementById('modalMedicalVal');
    const modalAllergyVal = document.getElementById('modalAllergyVal');
    const modalDiseaseVal = document.getElementById('modalDiseaseVal');
    const modalBillingSummary = document.getElementById('modalBillingSummary');
    const modalVisitsTimeline = document.getElementById('modalVisitsTimeline');
    const modalRevisitBtn = document.getElementById('modalRevisitBtn');
    const modalBookAptBtn = document.getElementById('modalBookAptBtn');
    const modalSearchBtn = document.getElementById('modalSearchBtn');
    const modalPrintBtn = document.getElementById('modalPrintBtn');

    // Multi-Invoice Selector Modal
    const invoiceSelectorModalOverlay = document.getElementById('invoiceSelectorModalOverlay');
    const closeInvSelectorBtn = document.getElementById('closeInvSelectorBtn');
    const invSelectorPatientTitle = document.getElementById('invSelectorPatientTitle');
    const invSelectorSubtitle = document.getElementById('invSelectorSubtitle');
    const invSelectorList = document.getElementById('invSelectorList');

    // Direct Invoice Receipt Modal
    const invoiceModalOverlay = document.getElementById('invoiceModalOverlay');
    const closeInvoiceModalBtn = document.getElementById('closeInvoiceModalBtn');
    const doneInvoiceBtn = document.getElementById('doneInvoiceBtn');
    const printInvoiceBtn = document.getElementById('printInvoiceBtn');
    const downloadInvoiceBtn = document.getElementById('downloadInvoiceBtn');
    const shareWhatsappBtn = document.getElementById('shareWhatsappBtn');
    const invoicePaper = document.getElementById('invoicePaper');
    const toggleBwModeBtn = document.getElementById('toggleBwModeBtn');

    let allPatientsList = [];
    let activeFilter = 'all';
    let currentOpenedInvoice = null;

    function showToast(title, message, type = 'success') {
        if (!toastContainer) return;
        const toast = document.createElement('div');
        toast.className = `toast-item ${type}`;
        const iconSymbol = type === 'success' ? '✓' : (type === 'error' ? '⚠️' : 'ℹ️');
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
        setTimeout(dismiss, 3500);
    }

    // Filter Input & Clear Button
    if (patientFilterInput) {
        patientFilterInput.addEventListener('input', () => {
            if (patientFilterClearBtn) patientFilterClearBtn.style.display = patientFilterInput.value.trim() ? 'flex' : 'none';
            renderFilteredPatients();
        });
    }
    if (patientFilterClearBtn && patientFilterInput) {
        patientFilterClearBtn.addEventListener('click', () => {
            patientFilterInput.value = '';
            patientFilterClearBtn.style.display = 'none';
            patientFilterInput.focus();
            renderFilteredPatients();
        });
    }

    // Filter Pills
    const allPillBtns = document.querySelectorAll('.filter-pill-btn, .dir-filter-pill, .patient-dir-pill');
    allPillBtns.forEach(btn => {
        btn.addEventListener('click', () => {
            allPillBtns.forEach(b => b.classList.remove('active'));
            btn.classList.add('active');
            activeFilter = btn.getAttribute('data-filter') || 'all';
            renderFilteredPatients();
        });
    });

    function closePatientModal() {
        if (viewPatientModalOverlay) viewPatientModalOverlay.classList.remove('active');
    }
    if (closePatientModalBtn) closePatientModalBtn.addEventListener('click', closePatientModal);
    if (donePatientModalBtn) donePatientModalBtn.addEventListener('click', closePatientModal);
    if (viewPatientModalOverlay) {
        viewPatientModalOverlay.addEventListener('click', (e) => {
            if (e.target === viewPatientModalOverlay) closePatientModal();
        });
    }

    function closeInvoiceSelector() {
        if (invoiceSelectorModalOverlay) invoiceSelectorModalOverlay.classList.remove('active');
    }
    if (closeInvSelectorBtn) closeInvSelectorBtn.addEventListener('click', closeInvoiceSelector);
    if (invoiceSelectorModalOverlay) {
        invoiceSelectorModalOverlay.addEventListener('click', (e) => {
            if (e.target === invoiceSelectorModalOverlay) closeInvoiceSelector();
        });
    }

    function openDirectInvoiceModal(inv, patient) {
        const enriched = C.resolveInvoicePaymentDetails(inv, patient) || C.normalizeInvoiceRecord(inv, patient);
        currentOpenedInvoice = C.renderInvoiceModalContent(enriched, document);
        if (invoiceModalOverlay) invoiceModalOverlay.classList.add('active');
    }
    function closeDirectInvoiceModal() {
        if (invoiceModalOverlay) invoiceModalOverlay.classList.remove('active');
    }
    if (closeInvoiceModalBtn) closeInvoiceModalBtn.addEventListener('click', closeDirectInvoiceModal);
    if (doneInvoiceBtn) doneInvoiceBtn.addEventListener('click', closeDirectInvoiceModal);
    if (invoiceModalOverlay) {
        invoiceModalOverlay.addEventListener('click', (e) => {
            if (e.target === invoiceModalOverlay) closeDirectInvoiceModal();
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
            if (!currentOpenedInvoice) return;
            C.printInvoice(currentOpenedInvoice, { bwMode: invoicePaper && invoicePaper.classList.contains('bw-mode') });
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

    function openInvoiceSelectorModal(patient, rawInvoices) {
        if (!invoiceSelectorModalOverlay || !invSelectorList) return;
        const invoices = (rawInvoices || []).map(inv => C.resolveInvoicePaymentDetails(inv, patient) || C.normalizeInvoiceRecord(inv, patient)).filter(Boolean);
        if (invSelectorPatientTitle) invSelectorPatientTitle.textContent = `🧾 ${patient.fullName || 'Patient'} - Invoices`;
        if (invSelectorSubtitle) invSelectorSubtitle.textContent = `${invoices.length} invoices recorded`;

        invSelectorList.innerHTML = invoices.map((inv, idx) => {
            const isReg = (idx === invoices.length - 1);
            const badge = isReg
                ? `<span style="background:#e0f2fe;color:#0369a1;font-weight:700;padding:2px 6px;border-radius:4px;font-size:0.72rem;">📋 Registration Invoice</span>`
                : `<span style="background:#f0fdf4;color:#15803d;font-weight:700;padding:2px 6px;border-radius:4px;font-size:0.72rem;">🔄 Revisit Invoice</span>`;
            return `
                <div style="background:#f8fafc; border:1px solid #cbd5e1; border-radius:10px; padding:0.9rem;">
                    <div style="display:flex; justify-content:space-between; align-items:center; gap:0.5rem; margin-bottom:0.35rem;">
                        <div style="display:flex; align-items:center; gap:0.4rem;">
                            ${badge}
                            <strong style="font-family:monospace; color:#1e3a8a;">${C.escapeHtml(C.cleanBillNo(inv.invoiceNo))}</strong>
                        </div>
                        <strong style="color:#0f766e; font-size:1rem;">₹${C.parseNum(inv.totalAmount).toFixed(2)}</strong>
                    </div>
                    <div style="font-size:0.8rem; color:#64748b; margin-bottom:0.5rem;">
                        Date: ${C.escapeHtml(C.formatDisplayDate(inv.date || inv.timestamp))} • ${C.escapeHtml(inv.doctorConsulted || 'Doctor')}
                    </div>
                    ${inv.treatment ? `<div style="font-size:0.8rem; color:#0f766e; font-weight:600; margin-bottom:0.4rem;">Treatment: ${C.escapeHtml(inv.treatment)}</div>` : ''}
                    ${(C.parseNum(inv.advancePayment) > 0 || C.parseNum(inv.balanceRemaining) > 0) ? `<div style="font-size:0.76rem; color:#b45309; font-weight:700; margin-bottom:0.5rem;">Advance: ₹${C.parseNum(inv.advancePayment).toFixed(2)} • Balance: ₹${C.parseNum(inv.balanceRemaining).toFixed(2)}</div>` : ''}
                    <div style="display:flex; gap:0.5rem;">
                        <button type="button" class="mini-btn btn-sel-show" data-idx="${idx}" style="flex:1; background:#0d9488; color:white; border:none; padding:6px 10px; border-radius:7px; font-weight:700; cursor:pointer;">🧾 Show Invoice</button>
                        <button type="button" class="mini-btn btn-sel-dl" data-idx="${idx}" style="background:#ffffff; color:#334155; border:1px solid #cbd5e1; padding:6px 12px; border-radius:7px; font-weight:700; cursor:pointer;">📥 Download</button>
                    </div>
                </div>
            `;
        }).join('');

        invSelectorList.querySelectorAll('.btn-sel-show').forEach(b => {
            b.addEventListener('click', () => {
                const i = parseInt(b.getAttribute('data-idx'), 10);
                closeInvoiceSelector();
                if (invoices[i]) openDirectInvoiceModal(invoices[i], patient);
            });
        });
        invSelectorList.querySelectorAll('.btn-sel-dl').forEach(b => {
            b.addEventListener('click', () => {
                const i = parseInt(b.getAttribute('data-idx'), 10);
                if (invoices[i]) {
                    C.downloadInvoice(C.resolveInvoicePaymentDetails(invoices[i], patient));
                    showToast('Invoice Downloaded', `Saved Invoice ${C.cleanBillNo(invoices[i].invoiceNo)}`, 'success');
                }
            });
        });

        invoiceSelectorModalOverlay.classList.add('active');
    }

    // Load Cached Immediately + Sync Cloud
    async function fetchRegisteredPatients(force = false) {
        const cached = C.getCachedSnapshot();
        if (cached.patients.length > 0 && allPatientsList.length === 0) {
            allPatientsList = cached.patients;
            updateStatsBadges(allPatientsList);
            renderFilteredPatients();
        }

        if (patientsLoader) patientsLoader.style.display = 'block';
        if (refreshPatientsBtn) refreshPatientsBtn.disabled = true;
        if (patientsMessage) patientsMessage.style.display = 'none';

        try {
            const snap = await C.syncAllFromCloud({ force });
            allPatientsList = snap.patients || [];
            updateStatsBadges(allPatientsList);
            renderFilteredPatients();
        } catch (err) {
            console.error('Fetch patients error:', err);
            if (allPatientsList.length === 0) {
                patientsCardsContainer.innerHTML = `
                    <div style="text-align: center; padding: 2.5rem; background: #fee2e2; border-radius: 12px; color: #b91c1c;">
                        <p style="font-weight: 600;">Failed to load patients. Please check your network or Google Apps Script deployment.</p>
                    </div>
                `;
            }
        } finally {
            if (patientsLoader) patientsLoader.style.display = 'none';
            if (refreshPatientsBtn) refreshPatientsBtn.disabled = false;
        }
    }

    fetchRegisteredPatients(false);
    if (refreshPatientsBtn) {
        refreshPatientsBtn.addEventListener('click', () => fetchRegisteredPatients(true));
    }

    // Import Patients Modal Logic
    const importPatientsBtn = document.getElementById('importPatientsBtn');
    const importPatientsModalOverlay = document.getElementById('importPatientsModalOverlay');
    const closeImportModalBtn = document.getElementById('closeImportModalBtn');
    const cancelImportBtn = document.getElementById('cancelImportBtn');
    const importFileInput = document.getElementById('importFileInput');
    const importPatientsText = document.getElementById('importPatientsText');
    const importPreviewBox = document.getElementById('importPreviewBox');
    const downloadSampleCsvBtn = document.getElementById('downloadSampleCsvBtn');
    const confirmImportBtn = document.getElementById('confirmImportBtn');
    let parsedImportList = [];

    function updateImportPreview() {
        const raw = importPatientsText ? importPatientsText.value : '';
        parsedImportList = C.parsePatientsImportText(raw);
        if (!importPreviewBox) return;
        if (!raw.trim()) {
            importPreviewBox.style.background = '#f8fafc';
            importPreviewBox.style.color = '#334155';
            importPreviewBox.textContent = 'Paste CSV/JSON or choose a file to preview patient records.';
            return;
        }
        if (parsedImportList.length === 0) {
            importPreviewBox.style.background = '#fef2f2';
            importPreviewBox.style.color = '#b91c1c';
            importPreviewBox.textContent = 'No valid patient rows found. Ensure each row has a Name or Phone Number.';
            return;
        }
        const badPhones = parsedImportList.filter(p => p.phone && !C.normalizePhone(p.phone));
        parsedImportList = parsedImportList.filter(p => !badPhones.includes(p)).map(p => ({ ...p, phone: C.normalizePhone(p.phone) }));
        const skipped = badPhones.length
            ? ` ${badPhones.length} row(s) will be skipped because the phone number is not valid: ${badPhones.slice(0, 4).map(p => p.fullName || p.phone).join(', ')}${badPhones.length > 4 ? ' ...' : ''}.`
            : '';
        if (parsedImportList.length === 0) {
            importPreviewBox.style.background = '#fef2f2';
            importPreviewBox.style.color = '#b91c1c';
            importPreviewBox.textContent = `Nothing to import.${skipped}`;
            return;
        }
        const previewNames = parsedImportList.slice(0, 4).map(p => `${p.fullName || 'Patient'} (${p.opNumber || 'Auto OP'})`).join(', ');
        importPreviewBox.style.background = '#f0fdf4';
        importPreviewBox.style.color = '#166534';
        importPreviewBox.textContent = `✓ Ready to import ${parsedImportList.length} patient(s): ${previewNames}${parsedImportList.length > 4 ? ' ...' : ''}.${skipped}`;
    }

    function openImportModal() {
        if (importPatientsText) importPatientsText.value = '';
        if (importFileInput) importFileInput.value = '';
        parsedImportList = [];
        updateImportPreview();
        if (importPatientsModalOverlay) importPatientsModalOverlay.classList.add('active');
    }
    function closeImportModal() {
        if (importPatientsModalOverlay) importPatientsModalOverlay.classList.remove('active');
    }

    if (importPatientsBtn) importPatientsBtn.addEventListener('click', openImportModal);
    if (closeImportModalBtn) closeImportModalBtn.addEventListener('click', closeImportModal);
    if (cancelImportBtn) cancelImportBtn.addEventListener('click', closeImportModal);
    if (importPatientsModalOverlay) {
        importPatientsModalOverlay.addEventListener('click', (e) => {
            if (e.target === importPatientsModalOverlay) closeImportModal();
        });
    }
    if (importPatientsText) importPatientsText.addEventListener('input', updateImportPreview);
    if (importFileInput) {
        importFileInput.addEventListener('change', (e) => {
            const file = e.target.files && e.target.files[0];
            if (!file) return;
            const reader = new FileReader();
            reader.onload = (ev) => {
                if (importPatientsText) importPatientsText.value = String(ev.target.result || '');
                updateImportPreview();
            };
            reader.readAsText(file);
        });
    }
    if (downloadSampleCsvBtn) {
        downloadSampleCsvBtn.addEventListener('click', () => {
            const sample = 'OP Number,Full Name,Phone,Address,Age,Gender,Doctor Consulted,Medical History,Drug Allergies,Chief Complaint\nOP-2612-101,Asha Nair,9876501234,"Thrissur, Kerala",32,Female,Dr. Jeswin Jose BDS,None,None,Cleaning\n,Rahul Menon,9847001122,"Valakkavu, Thrissur",40,Male,Dr. Jeswin Jose BDS,Diabetes,Penicillin,Tooth pain\n';
            const blob = new Blob([sample], { type: 'text/csv;charset=utf-8;' });
            const url = URL.createObjectURL(blob);
            const a = document.createElement('a');
            a.href = url;
            a.download = 'sample_patients_import.csv';
            document.body.appendChild(a);
            a.click();
            a.remove();
            setTimeout(() => URL.revokeObjectURL(url), 1000);
        });
    }
    if (confirmImportBtn) {
        confirmImportBtn.addEventListener('click', async () => {
            updateImportPreview();
            if (parsedImportList.length === 0) {
                showToast('No Patients', 'Please provide valid CSV or JSON patient rows first.', 'error');
                return;
            }
            confirmImportBtn.disabled = true;
            confirmImportBtn.textContent = 'Importing...';
            try {
                const res = await C.importPatientsToCloud(parsedImportList);
                closeImportModal();
                await fetchRegisteredPatients(true);
                showToast('Patients Imported ✓', res.message || `Imported ${res.importedCount} patient(s) to Google Sheet.`, 'success');
            } catch (err) {
                showToast('Import Failed', err.message || 'Could not import patients to Google Sheet.', 'error');
            } finally {
                confirmImportBtn.disabled = false;
                confirmImportBtn.textContent = '📥 Import & Sync to Sheet';
            }
        });
    }

    function updateStatsBadges(patients) {
        if (totalPatientsBadge) totalPatientsBadge.textContent = patients.length;
        const visitsTotal = patients.reduce((acc, p) => acc + (p.visitsCount || (p.visits ? p.visits.length : 1)), 0);
        if (totalVisitsBadge) totalVisitsBadge.textContent = visitsTotal;

        const countAllPill = document.getElementById('countAllPill');
        const countMalePill = document.getElementById('countMalePill');
        const countFemalePill = document.getElementById('countFemalePill');
        const countBilledPill = document.getElementById('countBilledPill');

        if (countAllPill) countAllPill.textContent = patients.length;
        if (countMalePill) countMalePill.textContent = patients.filter(p => (p.gender || '').toLowerCase() === 'male').length;
        if (countFemalePill) countFemalePill.textContent = patients.filter(p => (p.gender || '').toLowerCase() === 'female').length;
        if (countBilledPill) countBilledPill.textContent = patients.filter(p => (C.parseNum(p.totalBilled) > 0) || (p.invoices && p.invoices.length > 0)).length;
    }

    function renderFilteredPatients() {
        const query = (patientFilterInput ? patientFilterInput.value : '').toLowerCase().trim();
        const queryDigits = C.digitsOnly(query);

        const filtered = allPatientsList.filter(p => {
            let matchQuery = !query;
            if (!matchQuery) {
                const pName = (p.fullName || '').toLowerCase();
                const pPhone = (p.phone || '').toString();
                const pDigits = C.digitsOnly(pPhone);
                const pEmail = (p.email || p.address || '').toLowerCase();
                const pOp = (p.opNumber || '').toLowerCase();
                const pOpClean = pOp.replace(/[^a-z0-9]/g, '');
                const qClean = query.replace(/[^a-z0-9]/g, '');
                const pDoctor = (p.doctorConsulted || '').toLowerCase();
                const pMed = (p.medicalHistory || '').toLowerCase();

                matchQuery = pName.includes(query) || pPhone.includes(query) || pOp.includes(query) ||
                    (qClean.length >= 2 && pOpClean.includes(qClean)) ||
                    pEmail.includes(query) || pDoctor.includes(query) || pMed.includes(query);
                if (!matchQuery && queryDigits.length >= 3) {
                    matchQuery = pDigits.includes(queryDigits) || (pDigits.length >= 10 && queryDigits.includes(pDigits));
                }
            }
            if (!matchQuery) return false;
            if (activeFilter === 'male') return (p.gender || '').toLowerCase() === 'male';
            if (activeFilter === 'female') return (p.gender || '').toLowerCase() === 'female';
            if (activeFilter === 'billed') return (C.parseNum(p.totalBilled) > 0) || (p.invoices && p.invoices.length > 0);
            return true;
        }).sort((a, b) => {
            const getKey = (pt) => C.sortableDateTimeKey(
                pt.latestVisit ||
                (pt.visits && pt.visits[0] && (pt.visits[0].timestamp || pt.visits[0].appointmentDate || pt.visits[0].date)) ||
                pt.firstVisit || ''
            );
            return getKey(b).localeCompare(getKey(a));
        });

        const directoryResultsCounter = document.getElementById('directoryResultsCounter');
        if (directoryResultsCounter) {
            if (query) directoryResultsCounter.textContent = `Showing ${filtered.length} of ${allPatientsList.length} patients`;
            else if (activeFilter !== 'all') directoryResultsCounter.textContent = `Showing ${filtered.length} ${activeFilter} patients`;
            else directoryResultsCounter.textContent = `Total ${allPatientsList.length} patients in directory`;
        }

        if (filtered.length === 0) {
            patientsCardsContainer.innerHTML = `
                <div style="text-align: center; padding: 3.5rem 1.5rem; background: #ffffff; border-radius: 18px; color: #64748b; border: 2px dashed #cbd5e1; margin-top: 1rem;">
                    <div style="width: 60px; height: 60px; border-radius: 50%; background: #f0fdfa; color: #0d9488; font-size: 1.8rem; display: flex; align-items: center; justify-content: center; margin: 0 auto 0.8rem auto;">🔍</div>
                    <h3 style="font-size: 1.2rem; font-weight: 800; color: #0f172a; margin-bottom: 0.35rem;">No Patients Found</h3>
                    <p style="font-size: 0.92rem; max-width: 440px; margin: 0 auto 1.2rem auto;">No registered patients match your search criteria.</p>
                    <button type="button" class="patient-sync-btn" id="resetDirSearchBtn" style="display: inline-flex; margin: 0 auto;">
                        <span>Reset Search</span>
                    </button>
                </div>
            `;
            const resetBtn = document.getElementById('resetDirSearchBtn');
            if (resetBtn) {
                resetBtn.addEventListener('click', () => {
                    if (patientFilterInput) patientFilterInput.value = '';
                    if (patientFilterClearBtn) patientFilterClearBtn.style.display = 'none';
                    activeFilter = 'all';
                    allPillBtns.forEach(b => b.classList.toggle('active', b.getAttribute('data-filter') === 'all'));
                    renderFilteredPatients();
                });
            }
            return;
        }

        patientsCardsContainer.innerHTML = `
            <div class="patients-grid">
                ${filtered.map((patient, idx) => {
                    const initials = getInitials(patient.fullName);
                    const visitsCount = patient.visitsCount || (patient.visits ? patient.visits.length : 1);
                    const doctor = C.cleanDoctor(patient.doctorConsulted);
                    const invCount = (patient.invoices && patient.invoices.length) || 0;
                    const revisitUrl = `index.html?phone=${encodeURIComponent(patient.phone || '')}&op=${encodeURIComponent(patient.opNumber || '')}&name=${encodeURIComponent(patient.fullName || '')}`;

                    return `
                        <div class="patient-card">
                            <div class="patient-card-header">
                                <div class="patient-avatar">${C.escapeHtml(initials)}</div>
                                <div class="patient-card-title-box">
                                    <h3 class="patient-name">${C.escapeHtml(patient.fullName || 'Valued Patient')}</h3>
                                    <div class="patient-sub-info">
                                        <span>📞 <a href="tel:${C.escapeHtml(patient.phone)}" style="color: #0d9488; font-weight: 600;">${C.escapeHtml(patient.phone || 'N/A')}</a></span>
                                        ${patient.opNumber ? `<span class="badge-op" style="background:#ccfbf1;color:#0f766e;font-weight:700;padding:2px 8px;border-radius:6px;font-size:0.75rem;font-family:monospace;">${C.escapeHtml(patient.opNumber)}</span>` : ''}
                                        ${patient.gender ? `<span>• ${C.escapeHtml(patient.gender)}</span>` : ''}
                                    </div>
                                </div>
                            </div>

                            <div class="patient-meta-grid">
                                <div><strong>Doctor:</strong> ${C.escapeHtml(doctor || 'Attending Doctor')}</div>
                                <div><strong>Visits:</strong> <span class="badge-visits">${visitsCount} visit${visitsCount > 1 ? 's' : ''}</span></div>
                                ${patient.dob ? `<div><strong>DOB:</strong> ${C.escapeHtml(C.formatDisplayDate(patient.dob))}</div>` : ''}
                            </div>

                            ${patient.medicalHistory ? `
                                <div class="patient-note-preview">
                                    <strong>Medical:</strong> ${C.escapeHtml(patient.medicalHistory)}
                                </div>
                            ` : ''}

                            <div class="patient-card-actions">
                                <button type="button" class="action-btn btn-view-patient" data-patient-idx="${idx}">
                                    <span>👁️</span> View Patient
                                </button>
                                <div class="patient-card-sub-actions">
                                    <a href="${revisitUrl}" class="mini-btn" style="background: #f0fdfa; color: #0f766e; border: 1px solid #99f6e4; font-weight: 700;" title="Add Revisit Consultation">
                                        <span>🔄</span> Revisit
                                    </a>
                                    <button type="button" class="mini-btn btn-card-invoice" data-patient-idx="${idx}" style="background: #0d9488; color: white; font-weight: 700; border: none; cursor: pointer; padding: 4px 8px; border-radius: 6px;" title="Show Hospital Invoice">
                                        <span>🧾</span> ${invCount > 1 ? `Invoices (${invCount})` : 'Invoice'}
                                    </button>
                                </div>
                            </div>
                        </div>
                    `;
                }).join('')}
            </div>
        `;

        patientsCardsContainer.querySelectorAll('.btn-view-patient').forEach(btn => {
            btn.addEventListener('click', (e) => {
                const idx = parseInt(e.currentTarget.getAttribute('data-patient-idx'), 10);
                if (filtered[idx]) openPatientModal(filtered[idx]);
            });
        });

        patientsCardsContainer.querySelectorAll('.btn-card-invoice').forEach(btn => {
            btn.addEventListener('click', (e) => {
                const idx = parseInt(e.currentTarget.getAttribute('data-patient-idx'), 10);
                const p = filtered[idx];
                if (!p) return;
                const invs = Array.isArray(p.invoices) ? p.invoices : [];
                const billedVisits = Array.isArray(p.visits)
                    ? p.visits.filter(v => C.parseNum(v.totalAmount) > 0)
                    : [];
                if (invs.length === 1) {
                    openDirectInvoiceModal(invs[0], p);
                } else if (invs.length > 1) {
                    openInvoiceSelectorModal(p, invs);
                } else if (billedVisits.length === 1) {
                    openDirectInvoiceModal(billedVisits[0], p);
                } else if (billedVisits.length > 1) {
                    const visitInvs = billedVisits.map(v => C.normalizeInvoiceRecord(v, p)).filter(Boolean);
                    openInvoiceSelectorModal(p, visitInvs);
                } else {
                    showToast('Pending Billing', 'No invoice generated yet — complete treatment on the Doctor page.', 'info');
                    openPatientModal(p);
                }
            });
        });
    }

    function openPatientModal(patient) {
        modalPatientAvatar.textContent = getInitials(patient.fullName);
        modalPatientName.textContent = patient.fullName || 'Patient Details';
        modalPatientPhone.textContent = `📞 ${patient.phone || 'N/A'}`;

        if (modalOpVal) modalOpVal.textContent = patient.opNumber || 'N/A';
        modalPhoneVal.innerHTML = patient.phone ? `<a href="tel:${C.escapeHtml(patient.phone)}" style="color: #0d9488; font-weight: 600;">${C.escapeHtml(patient.phone)}</a>` : 'N/A';
        modalEmailVal.textContent = patient.address || patient.email || 'None';
        modalDobVal.textContent = patient.dob ? C.formatDisplayDate(patient.dob) : 'N/A';
        modalGenderVal.textContent = patient.gender || 'Not Specified';
        modalDoctorVal.textContent = C.cleanDoctor(patient.doctorConsulted) || 'Attending Doctor';
        modalVisitsCountVal.textContent = patient.visitsCount || (patient.visits ? patient.visits.length : 1);
        modalMedicalVal.textContent = patient.medicalHistory || 'None reported';
        const allergies = String(patient.drugAllergies || '').trim();
        const hasAllergy = Boolean(allergies) && !/^(none|nil|no|n\/a|-)$/i.test(allergies);
        if (modalAllergyVal) {
            modalAllergyVal.textContent = hasAllergy ? `⚠️ ${allergies}` : 'None reported';
            modalAllergyVal.style.color = hasAllergy ? '#b91c1c' : '';
        }
        modalDiseaseVal.textContent = patient.chiefComplaint || patient.diseaseHistory || 'None reported';

        const totalBilled = C.parseNum(patient.totalBilled);
        const rawInvoices = Array.isArray(patient.invoices) ? patient.invoices : [];
        const invoices = rawInvoices.map(inv => C.resolveInvoicePaymentDetails(inv, patient) || C.normalizeInvoiceRecord(inv, patient)).filter(Boolean);
        const latestInvNo = invoices.length > 0 ? invoices[0].invoiceNo : (patient.visits && patient.visits.length > 0 ? (patient.visits[0].invoiceNo || '') : '');
        const modalInvRedirectUrl = `search.html?phone=${encodeURIComponent(patient.phone || '')}&name=${encodeURIComponent(patient.fullName || '')}&op=${encodeURIComponent(patient.opNumber || '')}&invoice=${encodeURIComponent(latestInvNo)}&openInvoice=true`;

        let invCardsHtml = '';
        if (invoices.length > 0) {
            invCardsHtml = `
                <div style="margin-top: 0.8rem; display: flex; flex-direction: column; gap: 0.5rem; width: 100%;">
                    ${invoices.map((inv, iIdx) => {
                        const invTot = C.parseNum(inv.totalAmount);
                        const isReg = (iIdx === invoices.length - 1);
                        const labelBadge = isReg
                            ? `<span style="background: #e0f2fe; color: #0369a1; font-weight: 700; padding: 2px 6px; border-radius: 4px; font-size: 0.72rem;">📋 Registration</span>`
                            : `<span style="background: #f0fdf4; color: #15803d; font-weight: 700; padding: 2px 6px; border-radius: 4px; font-size: 0.72rem;">🔄 Revisit</span>`;
                        return `
                            <div style="display: flex; justify-content: space-between; align-items: center; flex-wrap: wrap; gap: 0.5rem; background: #ffffff; border: 1px solid #cbd5e1; border-radius: 8px; padding: 0.6rem 0.8rem;">
                                <div>
                                    <div style="display: flex; align-items: center; gap: 0.4rem;">
                                        ${labelBadge}
                                        <span style="font-family: monospace; font-weight: 700; font-size: 0.85rem; color: #1e3a8a;">${C.escapeHtml(C.cleanBillNo(inv.invoiceNo))}</span>
                                        <span style="font-size: 0.78rem; color: #64748b;">• ${C.escapeHtml(C.formatDisplayDate(inv.date || inv.timestamp))}</span>
                                    </div>
                                    ${inv.treatment ? `<div style="font-size: 0.8rem; color: #0f766e; font-weight: 600; margin-top: 2px;">${C.escapeHtml(inv.treatment)}</div>` : ''}
                                    ${(C.parseNum(inv.advancePayment) > 0 || C.parseNum(inv.balanceRemaining) > 0) ? `<div style="font-size: 0.76rem; color: #b45309; font-weight: 700; margin-top: 2px;">Adv: ₹${C.parseNum(inv.advancePayment).toFixed(2)} • Bal: ₹${C.parseNum(inv.balanceRemaining).toFixed(2)}</div>` : ''}
                                </div>
                                <div style="display: flex; align-items: center; gap: 0.45rem;">
                                    <strong style="color: #0f766e; font-size: 0.95rem;">₹${invTot.toFixed(2)}</strong>
                                    <button type="button" class="mini-btn btn-pat-modal-show-inv" data-inv-idx="${iIdx}" style="background: #0d9488; color: white; padding: 4px 10px; font-size: 0.78rem; border-radius: 6px; border: none; font-weight: 700; cursor: pointer;">
                                        Show Invoice
                                    </button>
                                    <button type="button" class="mini-btn btn-pat-modal-dl-inv" data-inv-idx="${iIdx}" style="background: #f1f5f9; color: #334155; padding: 4px 8px; font-size: 0.78rem; border-radius: 6px; border: 1px solid #cbd5e1; font-weight: 700; cursor: pointer;" title="Download Invoice">
                                        📥
                                    </button>
                                </div>
                            </div>
                        `;
                    }).join('')}
                </div>
            `;
        }

        modalBillingSummary.innerHTML = `
            <div style="background: #f8fafc; border: 1px solid #e2e8f0; border-radius: 8px; padding: 0.9rem;">
                <div style="display: flex; justify-content: space-between; align-items: center; flex-wrap: wrap; gap: 0.6rem;">
                    <div>
                        <span style="font-size: 0.85rem; color: #64748b; display: block;">Total Amount Billed</span>
                        <strong style="font-size: 1.15rem; color: #0f766e;">₹${totalBilled.toFixed(2)}</strong>
                    </div>
                    <div>
                        <span style="font-size: 0.85rem; color: #64748b; display: block;">Recorded Invoices</span>
                        <strong style="font-size: 1.15rem; color: #1e3a8a;">${invoices.length}</strong>
                    </div>
                    ${invoices.length > 0 ? `
                    <button type="button" id="btnModalLatestInvoice" class="mini-btn" style="background: #0d9488; color: white; font-weight: 700; padding: 0.5rem 1rem; border: none; border-radius: 7px; cursor: pointer;">
                        <span>🧾</span> Latest Invoice
                    </button>` : ''}
                </div>
                ${invCardsHtml}
            </div>
        `;

        const latestBtn = document.getElementById('btnModalLatestInvoice');
        if (latestBtn && invoices.length > 0) {
            latestBtn.addEventListener('click', () => openDirectInvoiceModal(invoices[0], patient));
        }
        modalBillingSummary.querySelectorAll('.btn-pat-modal-show-inv').forEach(b => {
            b.addEventListener('click', () => {
                const i = parseInt(b.getAttribute('data-inv-idx'), 10);
                if (invoices[i]) openDirectInvoiceModal(invoices[i], patient);
            });
        });
        modalBillingSummary.querySelectorAll('.btn-pat-modal-dl-inv').forEach(b => {
            b.addEventListener('click', () => {
                const i = parseInt(b.getAttribute('data-inv-idx'), 10);
                if (invoices[i]) {
                    C.downloadInvoice(C.resolveInvoicePaymentDetails(invoices[i], patient));
                    showToast('Invoice Downloaded', `Saved Invoice ${C.cleanBillNo(invoices[i].invoiceNo)}`, 'success');
                }
            });
        });

        const visits = Array.isArray(patient.visits) ? patient.visits : [];
        if (visits.length === 0) {
            modalVisitsTimeline.innerHTML = `<p style="font-size: 0.88rem; color: #64748b; font-style: italic;">No detailed visits recorded.</p>`;
        } else {
            modalVisitsTimeline.innerHTML = `
                <div style="display: flex; flex-direction: column; gap: 0.7rem; margin-top: 0.4rem;">
                    ${visits.map((v, vIdx) => {
                        const tot = C.parseNum(v.totalAmount) || (C.parseNum(v.consultationCharge) + C.parseNum(v.xrayCharge) + C.parseNum(v.pharmacyCharge));
                        const isRegVisit = (vIdx === visits.length - 1);
                        const vLabel = isRegVisit
                            ? `<span style="background: #e0f2fe; color: #0369a1; font-weight: 700; padding: 1px 6px; border-radius: 4px; font-size: 0.72rem;">📋 Registration Visit</span>`
                            : `<span style="background: #f0fdf4; color: #15803d; font-weight: 700; padding: 1px 6px; border-radius: 4px; font-size: 0.72rem;">🔄 Revisit</span>`;
                        return `
                            <div style="background: #f8fafc; border: 1px solid #e2e8f0; border-radius: 8px; padding: 0.8rem;">
                                <div style="display: flex; justify-content: space-between; font-size: 0.85rem; color: #1e3a8a; font-weight: 600; margin-bottom: 0.2rem;">
                                    <div style="display: flex; align-items: center; gap: 0.4rem;">
                                        ${vLabel}
                                        <span>📅 ${C.escapeHtml(C.formatDisplayDate(v.timestamp || v.date))}</span>
                                    </div>
                                    ${tot > 0 ? `<span style="color: #0f766e;">₹${tot.toFixed(2)}</span>` : ''}
                                </div>
                                <div style="font-size: 0.85rem; color: #334155;">
                                    <strong>Doctor:</strong> ${C.escapeHtml(C.cleanDoctor(v.doctorConsulted) || 'Attending Doctor')}
                                </div>
                                ${(v.treatment || v.diseaseHistory) ? `<div style="font-size: 0.8rem; color: #0f766e; font-weight: 600; margin-top: 0.2rem;">${C.escapeHtml(v.treatment || v.diseaseHistory)}</div>` : ''}
                                ${(C.parseNum(v.advancePayment) > 0 || C.parseNum(v.balanceRemaining) > 0) ? `<div style="font-size: 0.76rem; color: #b45309; font-weight: 700; margin-top: 0.2rem;">Adv: ₹${C.parseNum(v.advancePayment).toFixed(2)} • Bal: ₹${C.parseNum(v.balanceRemaining).toFixed(2)}</div>` : ''}
                                <div style="display: flex; justify-content: space-between; align-items: center; margin-top: 0.5rem; padding-top: 0.4rem; border-top: 1px dashed #e2e8f0;">
                                    <span style="font-size: 0.78rem; color: #64748b;">${v.invoiceNo ? `Inv: <strong>${C.escapeHtml(C.cleanBillNo(v.invoiceNo))}</strong>` : `Status: <strong>${C.escapeHtml(v.visitStatus || 'Pending')}</strong>`}</span>
                                    ${(v.invoiceNo && v.invoiceNo.trim()) || C.parseNum(v.totalAmount) > 0 ? `
                                    <button type="button" class="mini-btn btn-pat-visit-inv" data-visit-idx="${vIdx}" style="background: #0d9488; color: white; padding: 3px 9px; font-size: 0.78rem; border: none; border-radius: 6px; cursor: pointer; font-weight: 700;">
                                        <span>🧾</span> Open Invoice
                                    </button>` : (() => {
                                        const st = String(v.visitStatus || 'Pending').trim();
                                        const stLower = st.toLowerCase();
                                        if (stLower === 'removed' || stLower === 'dismissed' || stLower === 'queue removed') {
                                            return `<span style="font-size: 0.75rem; font-weight: 700; color: #475569; background: #e2e8f0; padding: 2px 8px; border-radius: 999px;">Removed from Queue</span>`;
                                        }
                                        if (stLower === 'completed') {
                                            return `<span style="font-size: 0.75rem; font-weight: 700; color: #15803d; background: #dcfce7; padding: 2px 8px; border-radius: 999px;">✅ Completed</span>`;
                                        }
                                        return `<span style="font-size: 0.75rem; font-weight: 700; color: #b45309; background: #fef3c7; padding: 2px 8px; border-radius: 999px;">⏳ ${C.escapeHtml(st)}</span>`;
                                    })()}
                                </div>
                            </div>
                        `;
                    }).join('')}
                </div>
            `;

            modalVisitsTimeline.querySelectorAll('.btn-pat-visit-inv').forEach(b => {
                b.addEventListener('click', () => {
                    const vIdx = parseInt(b.getAttribute('data-visit-idx'), 10);
                    const v = visits[vIdx];
                    if (!v) return;
                    const vKey = C.cleanInvKey(v.invoiceNo);
                    const validKey = vKey && vKey !== 'sheet' && vKey !== 'inv-sheet';
                    let matchInv = validKey ? invoices.find(inv => C.cleanInvKey(inv.invoiceNo) === vKey) : null;
                    if (!matchInv) {
                        const vDate = C.normalizeYmd(v.date || v.timestamp);
                        const vTot = C.parseNum(v.totalAmount);
                        matchInv = invoices.find(inv =>
                            (!vDate || C.normalizeYmd(inv.date || inv.timestamp) === vDate) &&
                            Math.abs(C.parseNum(inv.totalAmount) - vTot) < 1.0
                        );
                    }
                    const paySrc = C.hasPayInfo(matchInv) ? matchInv : v;
                    openDirectInvoiceModal({
                        ...v,
                        ...(matchInv || {}),
                        totalAmount: C.parseNum(matchInv && matchInv.totalAmount) || C.parseNum(v.totalAmount),
                        advancePayment: C.parseNum(paySrc.advancePayment),
                        balanceRemaining: C.parseNum(paySrc.balanceRemaining)
                    }, patient);
                });
            });
        }

        if (modalRevisitBtn) {
            modalRevisitBtn.onclick = () => {
                window.location.href = `index.html?phone=${encodeURIComponent(patient.phone || '')}&op=${encodeURIComponent(patient.opNumber || '')}&name=${encodeURIComponent(patient.fullName || '')}`;
            };
        }
        if (modalBookAptBtn) {
            modalBookAptBtn.onclick = () => {
                window.location.href = `appointments.html?name=${encodeURIComponent(patient.fullName || '')}&phone=${encodeURIComponent(patient.phone || '')}`;
            };
        }
        if (modalSearchBtn) {
            modalSearchBtn.onclick = () => { window.location.href = modalInvRedirectUrl; };
        }
        if (modalPrintBtn) {
            modalPrintBtn.onclick = () => window.print();
        }

        viewPatientModalOverlay.classList.add('active');
    }

    function getInitials(name) {
        if (!name) return 'PT';
        const parts = name.trim().split(/\s+/);
        if (parts.length === 1) return parts[0].slice(0, 2).toUpperCase();
        return (parts[0][0] + parts[parts.length - 1][0]).toUpperCase();
    }
});
