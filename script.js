/**
 * Manjaly Multi Speciality Dental Care
 * Patient Registration & Revisit Controller (Mirrors Flutter App)
 */
document.addEventListener('DOMContentLoaded', () => {
    const C = window.ClinicCore;
    const SCRIPT_URL = C.SCRIPT_URL;

    const form = document.getElementById('patientForm');
    const savePatientBtn = document.getElementById('savePatientBtn');
    const savePatientBtnText = savePatientBtn ? savePatientBtn.querySelector('.btn-text') : null;
    const savePatientLoader = document.getElementById('savePatientLoader');
    const staffOnlyNotice = document.getElementById('staffOnlyNotice');
    const medicalAssessmentSection = document.getElementById('medicalAssessmentSection');
    const doctorSaveActions = document.getElementById('doctorSaveActions');
    const submitBtn = document.getElementById('submitBtn');
    const btnText = submitBtn ? submitBtn.querySelector('.btn-text') : null;
    const btnLoader = document.getElementById('btnLoader');
    const formMessage = document.getElementById('formMessage');
    const toastContainer = document.getElementById('toastContainer');

    function syncRoleSections() {
        const isDoctorMode = Boolean(window.DentalPortal && window.DentalPortal.canAccessDoctor && window.DentalPortal.canAccessDoctor());
        if (medicalAssessmentSection) {
            medicalAssessmentSection.style.display = isDoctorMode ? '' : 'none';
        }
        if (doctorSaveActions) {
            doctorSaveActions.style.display = isDoctorMode ? '' : 'none';
        }
        if (staffOnlyNotice) {
            staffOnlyNotice.style.display = isDoctorMode ? 'none' : 'flex';
        }
    }
    window.addEventListener('dental_role_changed', syncRoleSections);
    syncRoleSections();

    // Mode Toggle & Revisit Picker
    const modeNewPatientBtn = document.getElementById('modeNewPatientBtn');
    const modeRevisitBtn = document.getElementById('modeRevisitBtn');
    const revisitPickerBar = document.getElementById('revisitPickerBar');
    const openRevisitPickerBtn = document.getElementById('openRevisitPickerBtn');
    const revisitPickerModalOverlay = document.getElementById('revisitPickerModalOverlay');
    const closeRevisitPickerBtn = document.getElementById('closeRevisitPickerBtn');
    const revisitPickerSearchInput = document.getElementById('revisitPickerSearchInput');
    const revisitPickerList = document.getElementById('revisitPickerList');

    // Celebratory Success Banner
    const formSuccessBanner = document.getElementById('formSuccessBanner');
    const successBannerTitle = document.getElementById('successBannerTitle');
    const successBannerSubtitle = document.getElementById('successBannerSubtitle');
    const successDetailsChips = document.getElementById('successDetailsChips');
    const bannerNewPatientBtn = document.getElementById('bannerNewPatientBtn');
    const bannerApptDateInput = document.getElementById('bannerApptDateInput');
    const bannerApptDatePreview = document.getElementById('bannerApptDatePreview');
    const bannerApptScheduleNote = document.getElementById('bannerApptScheduleNote');
    const bannerApptTodayBtn = document.getElementById('bannerApptTodayBtn');
    const bannerApptTomorrowBtn = document.getElementById('bannerApptTomorrowBtn');
    const bannerSaveApptDateBtn = document.getElementById('bannerSaveApptDateBtn');
    const formApptTodayBtn = document.getElementById('formApptTodayBtn');
    const formApptTomorrowBtn = document.getElementById('formApptTomorrowBtn');
    const formApptDateHint = document.getElementById('formApptDateHint');

    // Personal & Intake Elements
    const fullNameInput = document.getElementById('fullName');
    const phoneInput = document.getElementById('phone');
    const addressInput = document.getElementById('address');
    const ageInput = document.getElementById('age');
    const opNumberInput = document.getElementById('opNumber');
    const opNumberLabel = document.getElementById('opNumberLabel');
    const manualOpRow = document.getElementById('manualOpRow');
    const manualOpToggle = document.getElementById('manualOpToggle');
    const manualOpHint = document.getElementById('manualOpHint');
    const opLockBadge = document.getElementById('opLockBadge');
    const opLockBadgeText = document.getElementById('opLockBadgeText');
    const registrationDateInput = document.getElementById('registrationDate');
    const genderSelect = document.getElementById('gender');
    const genderCustomGroup = document.getElementById('genderCustomGroup');
    const genderCustomInput = document.getElementById('genderCustom');
    const alreadyRegisteredAlert = document.getElementById('alreadyRegisteredAlert');
    const suggestedOpBadge = document.getElementById('suggestedOpBadge');
    const checkPatientBtn = document.getElementById('checkPatientBtn');
    const checkPatientLoader = document.getElementById('checkPatientLoader');
    const checkPatientStatus = document.getElementById('checkPatientStatus');

    const medicalHistorySelect = document.getElementById('medicalHistorySelect');
    const medicalHistoryInput = document.getElementById('medicalHistory');
    const drugAllergiesInput = document.getElementById('drugAllergies');
    const chiefComplaintInput = document.getElementById('chiefComplaint');
    const doctorSelect = document.getElementById('doctorSelect');
    const doctorConsultedInput = document.getElementById('doctorConsulted');
    const doctorConsultedGroup = document.getElementById('doctorConsultedGroup');

    // Default appointment date to local today & wire Today / Tomorrow quick chips
    function getOffsetDateYmd(daysOffset) {
        const d = new Date();
        d.setDate(d.getDate() + daysOffset);
        return C.localDateYmd(d);
    }

    function syncFormApptChips() {
        if (!registrationDateInput) return;
        const val = registrationDateInput.value;
        const today = getOffsetDateYmd(0);
        const tomorrow = getOffsetDateYmd(1);
        if (formApptTodayBtn) formApptTodayBtn.classList.toggle('active', val === today);
        if (formApptTomorrowBtn) formApptTomorrowBtn.classList.toggle('active', val === tomorrow);
        if (formApptDateHint) {
            formApptDateHint.textContent = (val && val > today)
                ? '✓ Future date (> today): Appears on Doctor page AND connects to Schedule.'
                : 'Today\'s visit appears on Doctor page only (future dates from tomorrow onwards connect to Schedule).';
        }
    }

    if (registrationDateInput && !registrationDateInput.value) {
        registrationDateInput.value = getOffsetDateYmd(0);
    }
    syncFormApptChips();
    if (registrationDateInput) {
        registrationDateInput.addEventListener('change', syncFormApptChips);
    }
    if (formApptTodayBtn && registrationDateInput) {
        formApptTodayBtn.addEventListener('click', () => {
            registrationDateInput.value = getOffsetDateYmd(0);
            syncFormApptChips();
        });
    }
    if (formApptTomorrowBtn && registrationDateInput) {
        formApptTomorrowBtn.addEventListener('click', () => {
            registrationDateInput.value = getOffsetDateYmd(1);
            syncFormApptChips();
        });
    }

    let isRevisitMode = false;
    let lastSavedPatientPayload = null;
    let cachedDirectoryPatients = C.getCachedSnapshot().patients || [];

    // Preload cloud directory in background so revisit picker & OP lookup are instant
    C.syncAllFromCloud().then(snap => {
        if (snap && Array.isArray(snap.patients)) {
            cachedDirectoryPatients = snap.patients;
            if ((phoneInput && phoneInput.value.trim()) || (fullNameInput && fullNameInput.value.trim())) {
                checkAndFillExistingOpNumber();
            }
        }
    }).catch(() => {});

    // 1. Toast Notification System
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

    // 2. Mode Switcher (New Patient vs Revisit Consultation - like the app)
    function syncOpLockState() {
        if (!opNumberInput) return;
        if (isRevisitMode) {
            opNumberInput.readOnly = true;
            opNumberInput.style.background = '#f1f5f9';
            opNumberInput.style.cursor = 'not-allowed';
            if (manualOpRow) manualOpRow.style.display = 'none';
            if (opLockBadge) opLockBadge.style.display = 'flex';
            if (opLockBadgeText) {
                opLockBadgeText.textContent = opNumberInput.value.trim()
                    ? 'Fixed OP Number (locked on Revisit page)'
                    : 'Search & select returning patient to auto-fill fixed OP';
            }
            if (opNumberLabel) opNumberLabel.textContent = 'Fixed OP Number (Locked)';
        } else {
            opNumberInput.readOnly = false;
            opNumberInput.style.background = '';
            opNumberInput.style.cursor = '';
            if (manualOpRow) manualOpRow.style.display = 'flex';
            if (opLockBadge) opLockBadge.style.display = 'none';
            if (opNumberLabel) opNumberLabel.textContent = 'OP Number (Optional / Auto)';
            if (manualOpHint && (!manualOpToggle || !manualOpToggle.checked)) {
                manualOpHint.textContent = 'Unlocked — enter OP Number or leave blank to auto-assign';
            }
        }
    }

    function setRegistrationMode(mode) {
        isRevisitMode = (mode === 'revisit');
        if (modeNewPatientBtn) modeNewPatientBtn.classList.toggle('active', !isRevisitMode);
        if (modeRevisitBtn) modeRevisitBtn.classList.toggle('active', isRevisitMode);
        if (revisitPickerBar) revisitPickerBar.style.display = isRevisitMode ? 'flex' : 'none';
        if (btnText) {
            btnText.textContent = isRevisitMode ? 'Save Revisit & Assessment' : 'Save Patient & Assessment';
        }
        if (savePatientBtnText) {
            savePatientBtnText.textContent = isRevisitMode ? 'Save Revisit Patient' : 'Save Patient';
        }
        if (!isRevisitMode) {
            if (alreadyRegisteredAlert) alreadyRegisteredAlert.style.display = 'none';
            if (opNumberInput && opNumberInput.dataset.autoFilled === 'true') {
                opNumberInput.value = '';
                delete opNumberInput.dataset.autoFilled;
            }
        }
        syncOpLockState();
    }

    if (modeNewPatientBtn) modeNewPatientBtn.addEventListener('click', () => setRegistrationMode('new'));
    if (modeRevisitBtn) modeRevisitBtn.addEventListener('click', () => setRegistrationMode('revisit'));
    syncOpLockState();

    function setGenderField(rawGender) {
        if (!genderSelect) return;
        const gender = String(rawGender || '').trim();
        const gLow = gender.toLowerCase();
        let custom = '';
        if (!gender || gLow === 'not specified') genderSelect.value = '';
        else if (gLow === 'm' || gLow === 'male') genderSelect.value = 'Male';
        else if (gLow === 'f' || gLow === 'female') genderSelect.value = 'Female';
        else {
            genderSelect.value = 'Other';
            if (gLow !== 'other') custom = gender;
        }
        if (genderCustomInput) genderCustomInput.value = custom;
        if (genderCustomGroup) genderCustomGroup.style.display = genderSelect.value === 'Other' ? 'flex' : 'none';
    }

    function populatePatientFields(p) {
        if (!p) return;
        // Clear what the previously loaded patient left behind: their age, doctor or allergies must never carry over.
        if (ageInput) ageInput.value = '';
        if (medicalHistorySelect) medicalHistorySelect.value = '';
        if (medicalHistoryInput) medicalHistoryInput.value = '';
        if (drugAllergiesInput) drugAllergiesInput.value = '';
        if (chiefComplaintInput) chiefComplaintInput.value = '';
        if (doctorSelect) doctorSelect.selectedIndex = 0;
        if (doctorConsultedInput) doctorConsultedInput.value = '';
        if (doctorConsultedGroup) doctorConsultedGroup.style.display = 'none';
        if (fullNameInput) fullNameInput.value = p.fullName || p.patientName || p.name || '';
        if (phoneInput) phoneInput.value = p.phone || '';
        if (addressInput) addressInput.value = p.address || (p.email && !p.email.includes('@') ? p.email : '') || '';
        const ageVal = C.extractAgeFromDob(p.dob, p.age);
        if (ageInput && ageVal) ageInput.value = ageVal;
        setGenderField(p.gender);
        if (p.opNumber) setAlreadyRegisteredValidation(p.opNumber);
        else clearAlreadyRegisteredValidation();

        const doc = C.cleanDoctor(p.doctorConsulted || p.doctor);
        if (doc && doctorSelect) {
            let matched = false;
            for (const opt of doctorSelect.options) {
                if (opt.value && opt.value !== 'Other' && (opt.value.toLowerCase() === doc.toLowerCase() || opt.value.toLowerCase().includes(doc.toLowerCase()))) {
                    doctorSelect.value = opt.value;
                    if (doctorConsultedInput) doctorConsultedInput.value = opt.value;
                    if (doctorConsultedGroup) doctorConsultedGroup.style.display = 'none';
                    matched = true;
                    break;
                }
            }
            if (!matched && doctorConsultedInput) {
                doctorSelect.value = 'Other';
                if (doctorConsultedGroup) doctorConsultedGroup.style.display = 'flex';
                doctorConsultedInput.value = doc;
            }
        }
        if (p.medicalHistory && medicalHistoryInput) medicalHistoryInput.value = p.medicalHistory;
        if (p.drugAllergies && drugAllergiesInput) drugAllergiesInput.value = p.drugAllergies;
    }

    function renderRevisitPickerList(queryText = '') {
        if (!revisitPickerList) return;
        const q = (queryText || '').trim().toLowerCase();
        const qDigits = C.digitsOnly(queryText);

        const matches = (cachedDirectoryPatients || []).filter(p => {
            if (!q) return true;
            const name = (p.fullName || p.name || '').toLowerCase();
            const phone = C.digitsOnly(p.phone);
            const op = (p.opNumber || '').toLowerCase();
            return name.includes(q) || op.includes(q) || (qDigits.length >= 2 && phone.includes(qDigits));
        }).slice(0, 40);

        if (matches.length === 0) {
            revisitPickerList.innerHTML = `<div style="text-align:center; padding:1.5rem; color:#64748b;">No matching registered patients found.</div>`;
            return;
        }

        revisitPickerList.innerHTML = matches.map((p, idx) => `
            <div class="revisit-patient-item" data-idx="${idx}">
                <div>
                    <div style="font-weight: 700; color: #0f172a;">${C.escapeHtml(p.fullName || 'Patient')}</div>
                    <div style="font-size: 0.8rem; color: #475569; margin-top: 3px; display: flex; align-items: center; flex-wrap: wrap; gap: 6px;">
                        <span>📞 ${C.escapeHtml(p.phone || 'N/A')}</span>
                        <span class="doc-doctor-pill" style="font-size:0.73rem; padding:2px 7px;">🩺 ${C.escapeHtml(C.cleanDoctor(p.doctorConsulted) || 'Attending Doctor')}</span>
                    </div>
                </div>
                <div style="display:flex; align-items:center; gap:0.5rem;">
                    ${p.opNumber ? `<span style="background:#ccfbf1; color:#0f766e; font-family:monospace; font-weight:700; font-size:0.75rem; padding:2px 8px; border-radius:6px;">${C.escapeHtml(p.opNumber)}</span>` : ''}
                    <span style="color:#0d9488; font-weight:700; font-size:0.8rem;">Select →</span>
                </div>
            </div>
        `).join('');

        revisitPickerList.querySelectorAll('.revisit-patient-item').forEach(row => {
            row.addEventListener('click', () => {
                const idx = parseInt(row.getAttribute('data-idx'), 10);
                const selected = matches[idx];
                if (selected) {
                    setRegistrationMode('revisit');
                    populatePatientFields(selected);
                    closeRevisitPicker();
                    showToast('Patient Selected', `Loaded ${selected.fullName} (${selected.opNumber || 'Revisit'})`, 'info');
                }
            });
        });
    }

    function openRevisitPicker() {
        if (!revisitPickerModalOverlay) return;
        if (revisitPickerSearchInput) revisitPickerSearchInput.value = '';
        renderRevisitPickerList('');
        revisitPickerModalOverlay.classList.add('active');
        setTimeout(() => revisitPickerSearchInput && revisitPickerSearchInput.focus(), 60);
        C.syncAllFromCloud().then(snap => {
            if (snap && Array.isArray(snap.patients)) {
                cachedDirectoryPatients = snap.patients;
                renderRevisitPickerList(revisitPickerSearchInput ? revisitPickerSearchInput.value : '');
            }
        }).catch(() => {});
    }

    function closeRevisitPicker() {
        if (revisitPickerModalOverlay) revisitPickerModalOverlay.classList.remove('active');
    }

    if (openRevisitPickerBtn) openRevisitPickerBtn.addEventListener('click', openRevisitPicker);
    if (closeRevisitPickerBtn) closeRevisitPickerBtn.addEventListener('click', closeRevisitPicker);
    if (revisitPickerModalOverlay) {
        revisitPickerModalOverlay.addEventListener('click', (e) => {
            if (e.target === revisitPickerModalOverlay) closeRevisitPicker();
        });
    }
    if (revisitPickerSearchInput) {
        revisitPickerSearchInput.addEventListener('input', () => renderRevisitPickerList(revisitPickerSearchInput.value));
    }

    // 3. Medical History & Doctor Select Handlers
    if (genderSelect && genderCustomGroup) {
        genderSelect.addEventListener('change', () => {
            const isOther = genderSelect.value === 'Other';
            genderCustomGroup.style.display = isOther ? 'flex' : 'none';
            if (isOther && genderCustomInput) genderCustomInput.focus();
        });
    }

    if (medicalHistorySelect && medicalHistoryInput) {
        medicalHistorySelect.addEventListener('change', () => {
            const sel = medicalHistorySelect.value;
            if (sel === 'Other') {
                medicalHistoryInput.value = '';
                medicalHistoryInput.placeholder = 'Please specify medical condition...';
                medicalHistoryInput.focus();
            } else {
                medicalHistoryInput.value = sel;
            }
        });
    }

    if (doctorSelect && doctorConsultedInput) {
        doctorSelect.addEventListener('change', () => {
            const val = doctorSelect.value;
            if (val === 'Other') {
                if (doctorConsultedGroup) doctorConsultedGroup.style.display = 'flex';
                doctorConsultedInput.value = '';
                doctorConsultedInput.placeholder = 'Type doctor name manually...';
                doctorConsultedInput.focus();
            } else {
                if (doctorConsultedGroup) doctorConsultedGroup.style.display = 'none';
                doctorConsultedInput.value = val;
            }
        });
    }

    // 5. Auto-Lookup & Explicit Check for Existing Patient (from Google Sheet)
    let isOpLookupInProgress = false;
    let isOpLookupQueued = false;
    let lastCheckReachedCloud = true;

    function setCheckPatientStatus(msg, type = 'info') {
        if (!checkPatientStatus) return;
        if (!msg) {
            checkPatientStatus.style.display = 'none';
            checkPatientStatus.textContent = '';
            checkPatientStatus.className = 'check-patient-status';
            return;
        }
        checkPatientStatus.textContent = msg;
        checkPatientStatus.className = `check-patient-status ${type}`;
        checkPatientStatus.style.display = 'flex';
    }

    function setAlreadyRegisteredValidation(opNo) {
        if (opNumberInput && opNo) {
            const userTypedOwnOp = !isRevisitMode && opNumberInput.value.trim() && opNumberInput.dataset.autoFilled !== 'true';
            if (!userTypedOwnOp) {
                opNumberInput.value = opNo;
                opNumberInput.dataset.autoFilled = 'true';
            }
        }
        if (suggestedOpBadge && opNo) suggestedOpBadge.textContent = opNo;
        if (alreadyRegisteredAlert && opNo) alreadyRegisteredAlert.style.display = 'flex';
        syncOpLockState();
    }

    function clearAlreadyRegisteredValidation() {
        if (alreadyRegisteredAlert) alreadyRegisteredAlert.style.display = 'none';
        if (opNumberInput && opNumberInput.dataset.autoFilled === 'true') {
            opNumberInput.value = '';
            delete opNumberInput.dataset.autoFilled;
        }
        syncOpLockState();
    }

    function normalizePersonName(val) {
        return String(val || '').trim().toLowerCase().replace(/\s+/g, ' ');
    }

    function findBestMatchingPatient(list, rawName, rawPhone, rawOp, { requireNameAndPhone = false } = {}) {
        if (!Array.isArray(list) || list.length === 0) return null;
        const nameVal = normalizePersonName(rawName);
        const phoneDigits = C.digitsOnly(rawPhone);
        const phone10 = C.last10Digits(rawPhone);
        const opVal = String(rawOp || '').trim().toLowerCase();

        const candidates = [];
        for (const p of list) {
            if (!p) continue;
            const cOp = String(p.opNumber || '').trim();
            const cName = normalizePersonName(p.fullName || p.patientName || p.name);
            const cDigits = C.digitsOnly(p.phone);
            const c10 = C.last10Digits(p.phone);

            const phoneMatches = Boolean(
                (phone10.length >= 10 && c10.length >= 10 && phone10 === c10) ||
                (phoneDigits.length >= 6 && cDigits.length >= 6 && (cDigits === phoneDigits || cDigits.endsWith(phoneDigits) || phoneDigits.endsWith(cDigits)))
            );
            const exactName = Boolean(nameVal && cName && cName === nameVal);
            const opKey = C.normalizeOpKey(opVal);
            const cOpKey = C.normalizeOpKey(cOp);
            const opMatches = Boolean(opVal && cOp && (cOp.toLowerCase() === opVal || (opKey.length >= 2 && cOpKey === opKey)));

            let score = 0;
            if (requireNameAndPhone) {
                if (!(phoneMatches && exactName)) continue;
                score = 100;
            } else {
                if (opMatches && (!nameVal || !cName || exactName)) score = 120;
                else if (phoneMatches && exactName) score = 100;
                else if (phoneMatches && !nameVal) score = 40;
                else continue;
            }

            if (cOp) score += 20;
            if (p.address || p.email) score += 10;
            if (C.extractAgeFromDob(p.dob, p.age)) score += 10;
            candidates.push({ patient: p, score });
        }

        if (candidates.length === 0) return null;
        candidates.sort((a, b) => b.score - a.score);

        // Merge non-empty OP, age, address, gender across matching candidates/visits so older partial rows still fill everything
        const best = { ...candidates[0].patient };
        const pool = [];
        for (const c of candidates) {
            pool.push(c.patient);
            if (Array.isArray(c.patient.visits)) pool.push(...c.patient.visits);
        }

        for (const item of pool) {
            if (!item) continue;
            if (!best.opNumber && item.opNumber) best.opNumber = String(item.opNumber).trim();
            if (!best.address && (item.address || item.email)) best.address = String(item.address || item.email).trim();
            if (!best.email && (item.email || item.address)) best.email = String(item.email || item.address).trim();
            if (!C.extractAgeFromDob(best.dob, best.age)) {
                const altAge = C.extractAgeFromDob(item.dob, item.age);
                if (altAge) {
                    best.age = altAge;
                    best.dob = item.dob || `${altAge} yrs`;
                }
            }
            if ((!best.gender || best.gender === 'Not Specified') && item.gender) best.gender = item.gender;
        }
        return best;
    }

    function applyMatchedPatientFields(match, { overwrite = false } = {}) {
        if (!match) return { hasOp: false, hasAge: false, hasAddr: false };
        if (match.opNumber) {
            setAlreadyRegisteredValidation(match.opNumber);
        } else if (overwrite) {
            clearAlreadyRegisteredValidation();
        }
        if (fullNameInput && (overwrite || !fullNameInput.value.trim()) && (match.fullName || match.patientName || match.name)) {
            fullNameInput.value = match.fullName || match.patientName || match.name;
        }
        const addrVal = String(match.address || match.email || '').trim();
        if (addressInput && addrVal && (overwrite || !addressInput.value.trim())) {
            addressInput.value = addrVal;
        }
        const extractedAge = C.extractAgeFromDob(match.dob, match.age);
        if (ageInput && extractedAge && (overwrite || !ageInput.value.trim())) {
            ageInput.value = extractedAge;
        }
        if (genderSelect && match.gender && (overwrite || !genderSelect.value)) {
            setGenderField(match.gender);
        }
        return {
            hasOp: Boolean(match.opNumber),
            hasAge: Boolean(extractedAge),
            hasAddr: Boolean(addrVal)
        };
    }

    async function lookupPatientFromSheet(rawName, rawPhone, rawOp, { requireNameAndPhone = false, forceCloud = false } = {}) {
        const phoneDigits = C.digitsOnly(rawPhone);
        const queryStr = phoneDigits || rawName.trim() || rawOp.trim();

        let cloudPool = [];
        if (forceCloud) {
            lastCheckReachedCloud = false;
            const [syncRes, searchRes] = await Promise.allSettled([
                C.syncAllFromCloud({ force: true }),
                queryStr
                    ? C.fetchWithTimeout(`${SCRIPT_URL}?action=search&query=${encodeURIComponent(queryStr)}`, {}, 10000).then(r => r.json())
                    : Promise.resolve(null)
            ]);
            if (syncRes.status === 'fulfilled' && syncRes.value && Array.isArray(syncRes.value.patients)) {
                cachedDirectoryPatients = syncRes.value.patients;
                cloudPool.push(...syncRes.value.patients);
                if (syncRes.value.fromCloud) lastCheckReachedCloud = true;
            }
            if (searchRes.status === 'fulfilled' && searchRes.value && searchRes.value.status === 'success' && Array.isArray(searchRes.value.data)) {
                lastCheckReachedCloud = true;
                cloudPool.push(...searchRes.value.data);
            }
        } else {
            const cachedList = C.readJsonStorage(C.STORAGE_KEYS.patients, []);
            const localMatch = findBestMatchingPatient([...cachedList, ...(cachedDirectoryPatients || [])], rawName, rawPhone, rawOp, { requireNameAndPhone });
            if (localMatch && localMatch.opNumber && localMatch.address && C.extractAgeFromDob(localMatch.dob, localMatch.age)) {
                return localMatch;
            }
            if (localMatch) cloudPool.push(localMatch);

            if (C.last10Digits(rawPhone).length >= 10) {
                const res = await C.fetchWithTimeout(`${SCRIPT_URL}?action=search&query=${encodeURIComponent(phoneDigits)}`, {}, 8000);
                const json = await res.json();
                if (json && json.status === 'success' && Array.isArray(json.data)) {
                    cloudPool.push(...json.data);
                }
            }
        }

        const cachedFallback = C.readJsonStorage(C.STORAGE_KEYS.patients, []);
        const combined = [...cloudPool, ...(cachedDirectoryPatients || []), ...cachedFallback];
        return findBestMatchingPatient(combined, rawName, rawPhone, rawOp, { requireNameAndPhone });
    }

    async function handleCheckPatientClick() {
        const rawName = fullNameInput ? fullNameInput.value.trim() : '';
        const rawPhone = phoneInput ? phoneInput.value.trim() : '';
        const rawOp = opNumberInput ? opNumberInput.value.trim() : '';
        const phoneDigits = C.digitsOnly(rawPhone);
        const opOnlyLookup = Boolean(rawOp.length >= 3 && rawName.length === 0 && phoneDigits.length === 0);

        if (!opOnlyLookup && (rawName.length < 2 || phoneDigits.length < 6)) {
            setCheckPatientStatus('Please enter both Full Name and Phone Number (or OP Number) first to check the patient.', 'warning');
            showToast('Enter Name & Phone', 'Please type Full Name and Phone Number (or OP Number) before checking.', 'error');
            if (rawName.length < 2 && fullNameInput) fullNameInput.focus();
            else if (phoneInput) phoneInput.focus();
            return;
        }

        if (checkPatientBtn) checkPatientBtn.disabled = true;
        if (checkPatientLoader) checkPatientLoader.style.display = 'inline-block';
        setCheckPatientStatus('Checking Google Sheet for matching patient record...', 'loading');

        try {
            const match = await lookupPatientFromSheet(rawName, rawPhone, rawOp, {
                requireNameAndPhone: !opOnlyLookup,
                forceCloud: true
            });

            if (match && !opOnlyLookup && rawName) {
                const normQueryName = normalizePersonName(rawName);
                const normMatchedName = normalizePersonName(match.fullName || match.patientName || match.name);
                if (normMatchedName && normMatchedName !== normQueryName) {
                    clearAlreadyRegisteredValidation();
                    setCheckPatientStatus('ℹ️ New patient — no exact matching record found for this full Name & Phone Number.', 'not-found');
                    showToast('New Patient', 'Different patient name detected — treated as a new patient.', 'info');
                    return;
                }
            }

            if (match) {
                setRegistrationMode('revisit');
                if (phoneInput && !phoneInput.value.trim() && match.phone) {
                    phoneInput.value = match.phone;
                }
                const filled = applyMatchedPatientFields(match, { overwrite: true });
                const filledParts = [];
                if (filled.hasOp) filledParts.push(`OP No: ${match.opNumber}`);
                if (filled.hasAge) filledParts.push(`Age: ${ageInput.value}`);
                if (filled.hasAddr) filledParts.push('Address');
                const detailMsg = filledParts.length > 0
                    ? `Auto-filled ${filledParts.join(' • ')}.`
                    : 'No OP Number, Age, or Address recorded in sheet yet.';
                const opNote = filled.hasOp ? '' : ' (No OP Number in sheet yet)';
                setCheckPatientStatus(`✓ Existing Patient Found: ${match.fullName || rawName}${opNote}. ${detailMsg}`, 'found');
                showToast('Existing Patient Found ✓', `${match.fullName || rawName} • ${detailMsg}`, 'success');
            } else if (!lastCheckReachedCloud) {
                clearAlreadyRegisteredValidation();
                setCheckPatientStatus('⚠️ Could not reach Google Sheet. No match in the records saved on this device — this patient may still exist.', 'warning');
                showToast('Sheet Not Reachable', 'Only records saved on this device were checked. Please check internet connection.', 'error');
            } else {
                clearAlreadyRegisteredValidation();
                setCheckPatientStatus('ℹ️ Not an existing patient — no matching record found in Google Sheet for this Name & Phone Number.', 'not-found');
                showToast('New Patient', 'No existing patient found in sheet matching this Name & Phone Number.', 'info');
            }
        } catch (err) {
            setCheckPatientStatus('⚠️ Could not reach Google Sheet right now. Checked cached records instead.', 'warning');
            showToast('Sheet Check Notice', 'Could not connect to Google Sheet. Please check internet connection.', 'error');
        } finally {
            if (checkPatientBtn) checkPatientBtn.disabled = false;
            if (checkPatientLoader) checkPatientLoader.style.display = 'none';
        }
    }

    if (checkPatientBtn) {
        checkPatientBtn.addEventListener('click', handleCheckPatientClick);
    }

    async function checkAndFillExistingOpNumber() {
        if (!phoneInput || !opNumberInput) return;
        const nameVal = normalizePersonName(fullNameInput ? fullNameInput.value : '');
        const phoneVal = phoneInput.value.trim();
        const phone10 = C.last10Digits(phoneVal);

        if (!isRevisitMode && (nameVal.length < 2 || phone10.length < 10)) {
            clearAlreadyRegisteredValidation();
            return;
        }
        if (isRevisitMode && phone10.length < 10 && nameVal.length < 2 && !opNumberInput.value) {
            clearAlreadyRegisteredValidation();
            return;
        }
        if (isOpLookupInProgress) {
            isOpLookupQueued = true;
            return;
        }
        isOpLookupInProgress = true;
        const lookupKey = () => `${isRevisitMode}|${fullNameInput ? fullNameInput.value : ''}|${phoneInput.value}`;
        const startedFor = lookupKey();
        try {
            const match = await lookupPatientFromSheet(fullNameInput ? fullNameInput.value : '', phoneVal, opNumberInput.value, {
                requireNameAndPhone: !isRevisitMode,
                forceCloud: false
            });
            // The form changed while the sheet was answering: this result belongs to what was typed before.
            if (lookupKey() !== startedFor) {
                isOpLookupQueued = true;
                return;
            }
            if (match) {
                // On Registration page, only match exact full name + phone so family members sharing a phone are not confused.
                if (!isRevisitMode) {
                    const mName = normalizePersonName(match.fullName || match.patientName || match.name);
                    if (mName !== nameVal) {
                        clearAlreadyRegisteredValidation();
                        return;
                    }
                }
                const hadOp = Boolean(opNumberInput.value);
                applyMatchedPatientFields(match, { overwrite: isRevisitMode });
                if (match.opNumber && !hadOp) {
                    showToast('Already Registered Patient', `Recognized patient! Preserving OP: ${match.opNumber}`, 'info');
                }
                return;
            }
        } catch (_) {} finally {
            isOpLookupInProgress = false;
            if (isOpLookupQueued) {
                isOpLookupQueued = false;
                setTimeout(checkAndFillExistingOpNumber, 0);
            }
        }

        // In New Patient mode an auto-filled OP belongs to the previous name, so drop it when nobody matches now.
        if (!isRevisitMode || !opNumberInput.value) clearAlreadyRegisteredValidation();
    }

    if (fullNameInput) {
        fullNameInput.addEventListener('input', () => {
            if (phoneInput && C.digitsOnly(phoneInput.value).length >= 10) checkAndFillExistingOpNumber();
        });
        fullNameInput.addEventListener('blur', checkAndFillExistingOpNumber);
    }
    if (phoneInput) {
        phoneInput.addEventListener('input', () => {
            if (C.digitsOnly(phoneInput.value).length >= 10) checkAndFillExistingOpNumber();
        });
        phoneInput.addEventListener('blur', checkAndFillExistingOpNumber);
    }
    if (opNumberInput) {
        opNumberInput.addEventListener('input', () => {
            if (isRevisitMode) return;
            delete opNumberInput.dataset.autoFilled;
            if (manualOpToggle && opNumberInput.value.trim()) {
                manualOpToggle.checked = true;
                if (manualOpHint) manualOpHint.textContent = 'Manual OP will be saved & fixed for this patient';
            }
        });
        opNumberInput.addEventListener('blur', () => {
            if (isRevisitMode) return;
            if (manualOpToggle && manualOpToggle.checked && !isRevisitMode) return;
            if (opNumberInput.value.trim().length >= 3 && (!phoneInput || C.digitsOnly(phoneInput.value).length < 10)) {
                checkAndFillExistingOpNumber();
            }
        });
    }
    if (manualOpToggle && opNumberInput) {
        manualOpToggle.addEventListener('change', () => {
            if (isRevisitMode) {
                manualOpToggle.checked = false;
                syncOpLockState();
                return;
            }
            if (manualOpToggle.checked) {
                delete opNumberInput.dataset.autoFilled;
                opNumberInput.readOnly = false;
                if (manualOpHint) manualOpHint.textContent = 'Type custom OP (e.g. OP-101)';
                opNumberInput.focus();
            } else {
                if (manualOpHint) manualOpHint.textContent = 'Unlocked — enter OP Number or leave blank to auto-assign';
            }
        });
    }

    // Auto-fill from URL query parameters (from Search/Patients Revisit button)
    try {
        const urlParams = new URLSearchParams(window.location.search);
        const urlPhone = urlParams.get('phone') || '';
        const urlOp = urlParams.get('op') || urlParams.get('opNumber') || '';
        const urlName = urlParams.get('name') || '';
        if (urlPhone || urlOp || urlName) {
            setRegistrationMode('revisit');
            if (urlPhone && phoneInput) phoneInput.value = urlPhone;
            if (urlName && fullNameInput) fullNameInput.value = urlName;
            if (urlOp) setAlreadyRegisteredValidation(urlOp);
            setTimeout(checkAndFillExistingOpNumber, 120);
        }
    } catch (_) {}

    // 6. Success Banner
    function syncBannerApptPreview(dateYmd) {
        const norm = C.normalizeYmd(dateYmd) || C.localDateYmd();
        if (bannerApptDateInput) bannerApptDateInput.value = norm;
        if (bannerApptDatePreview) bannerApptDatePreview.textContent = C.formatDisplayDate(norm);
        const today = getOffsetDateYmd(0);
        const tomorrow = getOffsetDateYmd(1);
        if (bannerApptTodayBtn) bannerApptTodayBtn.classList.toggle('active', norm === today);
        if (bannerApptTomorrowBtn) bannerApptTomorrowBtn.classList.toggle('active', norm === tomorrow);
        if (bannerApptScheduleNote) {
            bannerApptScheduleNote.textContent = norm > today
                ? '✓ Connected to Appointments Schedule page (future date).'
                : 'Today\'s walk-in stays on Doctor queue (Schedule connects future dates from tomorrow onwards).';
        }
    }

    function showSuccessBanner(patientData, synced) {
        if (!formSuccessBanner) return;
        lastSavedPatientPayload = { ...patientData };
        const apptDateVal = patientData.appointmentDate || patientData.date || C.localDateYmd();
        if (successBannerTitle) {
            successBannerTitle.textContent = `Patient ${patientData.fullName} Details Saved!`;
        }
        if (successBannerSubtitle) {
            successBannerSubtitle.textContent = synced
                ? `Saved locally & synced to Google Sheets. Patient is queued on the Doctor page for ${C.formatDisplayDate(apptDateVal)}.`
                : `Saved locally & queued for the Doctor for ${C.formatDisplayDate(apptDateVal)}! Cloud sync will complete automatically when connected.`;
        }
        if (successDetailsChips) {
            successDetailsChips.innerHTML = `
                <div class="success-chip"><strong>Patient:</strong> ${C.escapeHtml(patientData.fullName)}</div>
                <div class="success-chip"><strong>OP No:</strong> ${C.escapeHtml(patientData.opNumber || 'N/A')}</div>
                <div class="success-chip"><strong>Phone:</strong> ${C.escapeHtml(patientData.phone)}</div>
                <div class="success-chip"><strong>Doctor:</strong> ${C.escapeHtml(patientData.doctorConsulted || 'Attending Doctor')}</div>
                <div class="success-chip" id="bannerApptChip" style="background:#ccfbf1;color:#0f766e;border-color:#5eead4;"><strong>📅 Appointment:</strong> ${C.escapeHtml(C.formatDisplayDate(apptDateVal))}</div>
                ${patientData.chiefComplaint ? `<div class="success-chip"><strong>Complaint:</strong> ${C.escapeHtml(patientData.chiefComplaint)}</div>` : ''}
                <div class="success-chip" style="background:#fef3c7;color:#92400e;border-color:#fde68a;"><strong>Status:</strong> ⏳ Pending Doctor Treatment</div>
            `;
        }
        syncBannerApptPreview(apptDateVal);
        formSuccessBanner.classList.add('active');
        formSuccessBanner.scrollIntoView({ behavior: 'smooth', block: 'nearest' });
    }

    async function applyBannerAppointmentDate(newYmd) {
        const norm = C.normalizeYmd(newYmd);
        if (!norm || !lastSavedPatientPayload) return;
        const prevDate = lastSavedPatientPayload.appointmentDate || lastSavedPatientPayload.date || '';
        lastSavedPatientPayload.appointmentDate = norm;
        lastSavedPatientPayload.date = norm;
        syncBannerApptPreview(norm);
        const chipEl = document.getElementById('bannerApptChip');
        if (chipEl) {
            chipEl.innerHTML = `<strong>📅 Appointment:</strong> ${C.escapeHtml(C.formatDisplayDate(norm))}`;
        }
        if (bannerSaveApptDateBtn) {
            bannerSaveApptDateBtn.disabled = true;
            bannerSaveApptDateBtn.textContent = 'Updating...';
        }
        try {
            const res = await C.updatePatientAppointmentDate({
                visitId: lastSavedPatientPayload.visitId || '',
                invoiceNo: lastSavedPatientPayload.invoiceNo || '',
                opNumber: lastSavedPatientPayload.opNumber || '',
                phone: lastSavedPatientPayload.phone || '',
                fullName: lastSavedPatientPayload.fullName || '',
                previousDate: prevDate,
                appointmentDate: norm
            });
            cachedDirectoryPatients = C.getCachedSnapshot().patients || cachedDirectoryPatients;
            showToast(
                'Appointment Date Set 📅',
                `${lastSavedPatientPayload.fullName} scheduled for ${C.formatDisplayDate(norm)} on Doctor page${res.synced ? ' & synced' : ''}.`,
                'success'
            );
        } finally {
            if (bannerSaveApptDateBtn) {
                bannerSaveApptDateBtn.disabled = false;
                bannerSaveApptDateBtn.innerHTML = '<span>✓</span> Update Appointment Date';
            }
        }
    }

    if (bannerApptTodayBtn) {
        bannerApptTodayBtn.addEventListener('click', () => applyBannerAppointmentDate(getOffsetDateYmd(0)));
    }
    if (bannerApptTomorrowBtn) {
        bannerApptTomorrowBtn.addEventListener('click', () => applyBannerAppointmentDate(getOffsetDateYmd(1)));
    }
    if (bannerApptDateInput) {
        bannerApptDateInput.addEventListener('change', () => {
            if (bannerApptDateInput.value) syncBannerApptPreview(bannerApptDateInput.value);
        });
    }
    if (bannerSaveApptDateBtn && bannerApptDateInput) {
        bannerSaveApptDateBtn.addEventListener('click', () => {
            if (bannerApptDateInput.value) applyBannerAppointmentDate(bannerApptDateInput.value);
        });
    }

    function resetRegistrationForm() {
        form.reset();
        if (medicalHistorySelect) medicalHistorySelect.value = '';
        if (medicalHistoryInput) medicalHistoryInput.value = '';
        if (drugAllergiesInput) drugAllergiesInput.value = '';
        if (chiefComplaintInput) chiefComplaintInput.value = '';
        if (genderCustomGroup) genderCustomGroup.style.display = 'none';
        if (doctorConsultedGroup) doctorConsultedGroup.style.display = 'none';
        if (registrationDateInput) registrationDateInput.value = C.localDateYmd();
        syncFormApptChips();
        clearAlreadyRegisteredValidation();
        if (manualOpToggle) manualOpToggle.checked = false;
        if (manualOpHint) manualOpHint.textContent = 'Unlocked — enter OP Number or leave blank to auto-assign';
        setCheckPatientStatus('');
        setRegistrationMode('new');
    }

    if (bannerNewPatientBtn) {
        bannerNewPatientBtn.addEventListener('click', () => {
            resetRegistrationForm();
            formSuccessBanner.classList.remove('active');
            if (fullNameInput) fullNameInput.focus();
        });
    }

    // 7. Form Submission (Staff Intake or Doctor Assessment: Saves Locally First + Syncs Online as Pending for Doctor)
    function setFormSubmitting(submitting, activeSubmitter) {
        if (submitBtn) submitBtn.disabled = submitting;
        if (savePatientBtn) savePatientBtn.disabled = submitting;
        const useQuickBtn = (activeSubmitter === savePatientBtn) || !submitBtn ||
            !(window.DentalPortal && window.DentalPortal.canAccessDoctor && window.DentalPortal.canAccessDoctor());
        if (submitting) {
            if (useQuickBtn && savePatientBtn) {
                if (savePatientBtnText) savePatientBtnText.style.display = 'none';
                if (savePatientLoader) savePatientLoader.style.display = 'block';
            } else if (submitBtn) {
                if (btnText) btnText.style.display = 'none';
                if (btnLoader) btnLoader.style.display = 'block';
            }
        } else {
            if (savePatientBtnText) savePatientBtnText.style.display = 'block';
            if (savePatientLoader) savePatientLoader.style.display = 'none';
            if (btnText) btnText.style.display = 'block';
            if (btnLoader) btnLoader.style.display = 'none';
        }
    }

    C.attachPhoneValidation(phoneInput);
    form.addEventListener('submit', async (e) => {
        e.preventDefault();

        const hasDoctorAccess = Boolean(window.DentalPortal && window.DentalPortal.canAccessDoctor && window.DentalPortal.canAccessDoctor());
        const isPatientDetailsOnly = !hasDoctorAccess || (e.submitter === savePatientBtn);

        if (phoneInput && !C.normalizePhone(phoneInput.value)) {
            showToast('Check Phone Number', C.PHONE_ERROR, 'error');
            showMessage(C.PHONE_ERROR, 'error');
            phoneInput.focus();
            return;
        }

        setFormSubmitting(true, e.submitter);
        if (formMessage) formMessage.style.display = 'none';

        const formData = new FormData(form);
        const data = Object.fromEntries(formData.entries());
        data.phone = C.normalizePhone(data.phone);
        data.action = 'patientRegistration';
        data.staffIntakeOnly = true;
        data.skipInvoice = true;
        data.visitStatus = 'Pending';

        const now = new Date();
        const pad = (n) => String(n).padStart(2, '0');
        const timePart = `${pad(now.getHours())}:${pad(now.getMinutes())}:${pad(now.getSeconds())}`;
        const selectedDate = (data.registrationDate || (registrationDateInput ? registrationDateInput.value : '')).trim() || C.localDateYmd(now);
        data.timestamp = `${selectedDate} ${timePart}`;
        data.date = selectedDate;
        data.appointmentDate = selectedDate;
        data.lastVisitDate = selectedDate;
        data.registrationDate = selectedDate;

        const datePrefix = selectedDate.replace(/-/g, '');
        const randomSuffix = Math.floor(1000 + Math.random() * 9000);
        data.visitId = `VIS-${datePrefix}-${randomSuffix}`;

        data.address = (data.address || '').trim();
        data.email = data.address || data.email || '';
        data.age = (data.age || '').toString().trim();
        if (data.age) data.dob = `${data.age} yrs`;
        if (data.gender === 'Other' && genderCustomInput && genderCustomInput.value.trim()) {
            data.gender = genderCustomInput.value.trim();
        }

        // Resolve OP Number enforcing uniqueness per customer and preserving fixed OP for existing customers
        const rawName = (data.fullName || '').trim().toLowerCase().replace(/\s+/g, ' ');
        const rawPhone10 = C.last10Digits(data.phone);
        const enteredOp = opNumberInput ? opNumberInput.value.trim() : '';
        const wasAutoFilledOp = Boolean(opNumberInput && opNumberInput.dataset.autoFilled === 'true');
        const allKnown = [...C.readJsonStorage(C.STORAGE_KEYS.patients, []), ...(cachedDirectoryPatients || [])];

        let matchedPatient = null;
        if (rawPhone10.length >= 10 || rawName.length >= 2) {
            matchedPatient = allKnown.find(p => {
                if (!isRevisitMode && enteredOp && !wasAutoFilledOp && p.opNumber) {
                    const pOpKey = C.normalizeOpKey(p.opNumber);
                    const eOpKey = C.normalizeOpKey(enteredOp);
                    if (pOpKey && eOpKey && pOpKey !== eOpKey && normalizePersonName(p.fullName || p.name) !== rawName) {
                        return false;
                    }
                }
                return C.samePatientIdentity(p, { fullName: data.fullName, phone: data.phone });
            });
        }

        if (enteredOp) {
            const normEnteredOp = enteredOp.toLowerCase().replace(/[^a-z0-9]/g, '');
            const opOwner = allKnown.find(p => {
                const pOp = String(p.opNumber || '').trim();
                if (!pOp) return false;
                return pOp.toLowerCase() === enteredOp.toLowerCase() ||
                    (normEnteredOp.length >= 2 && pOp.toLowerCase().replace(/[^a-z0-9]/g, '') === normEnteredOp);
            });
            // On a revisit, the same OP and name is the same person even when their phone number has changed.
            const isOwnerRevisit = Boolean(opOwner && isRevisitMode && normalizePersonName(opOwner.fullName || opOwner.name) === rawName);
            if (opOwner && !isOwnerRevisit && !C.samePatientIdentity(opOwner, { fullName: data.fullName, phone: data.phone })) {
                const ownerName = opOwner.fullName || opOwner.name || 'another patient';
                showToast('Duplicate OP Number', `OP "${enteredOp}" is already assigned to ${ownerName}. OP Number must be unique per customer.`, 'error');
                showMessage(`OP Number "${enteredOp}" already belongs to ${ownerName}. Please enter a unique OP Number.`, 'error');
                setFormSubmitting(false, e.submitter);
                return;
            }
            if (!matchedPatient && opOwner) matchedPatient = opOwner;
        }

        if (matchedPatient && matchedPatient.opNumber) {
            data.opNumber = String(matchedPatient.opNumber).trim();
        } else if (enteredOp) {
            data.opNumber = enteredOp;
        } else {
            const usedOps = new Set(allKnown.map(p => String(p.opNumber || '').trim().toLowerCase()).filter(Boolean));
            const prefix = `${now.getFullYear().toString().slice(-2)}${pad(now.getMonth() + 1)}`;
            const baseCode = Math.floor(1000 + Math.random() * 9000);
            let chosenOp = '';
            for (let attempt = 0; attempt < 50; attempt++) {
                const cand = `OP-${prefix}-${baseCode + attempt}`;
                if (!usedOps.has(cand.toLowerCase())) {
                    chosenOp = cand;
                    break;
                }
            }
            data.opNumber = chosenOp || `OP-${prefix}-${Date.now().toString().slice(-5)}`;
        }
        if (opNumberInput) opNumberInput.value = data.opNumber;

        // Medical History & Drug Allergies & Chief Complaint (Doctor only; Staff/quick Save Patient keeps existing or blank for Doctor)
        if (isPatientDetailsOnly) {
            data.medicalHistory = (matchedPatient && matchedPatient.medicalHistory) ? matchedPatient.medicalHistory : '';
            data.drugAllergies = (matchedPatient && matchedPatient.drugAllergies && matchedPatient.drugAllergies !== 'None') ? matchedPatient.drugAllergies : '';
            data.chiefComplaint = '';
            data.diseaseHistory = '';
            data.doctorConsulted = (matchedPatient && C.cleanDoctor(matchedPatient.doctorConsulted)) || 'Dr. Jeswin Jose BDS';
        } else {
            const medSelected = medicalHistorySelect ? medicalHistorySelect.value : '';
            const medInputVal = (data.medicalHistory || '').trim();
            data.medicalHistory = medInputVal && medInputVal !== 'None' ? medInputVal : (medSelected && medSelected !== 'None' ? medSelected : '');
            data.drugAllergies = (data.drugAllergies || '').trim();
            if (data.drugAllergies === 'None') data.drugAllergies = '';

            const complaintVal = (data.chiefComplaint || (chiefComplaintInput ? chiefComplaintInput.value : '') || '').trim();
            data.chiefComplaint = complaintVal;
            data.diseaseHistory = complaintVal;

            let doc = C.cleanDoctor(data.doctorConsulted || '');
            if (!doc && doctorSelect && doctorSelect.value && doctorSelect.value !== 'Other') {
                doc = doctorSelect.value;
            }
            data.doctorConsulted = doc || 'Dr. Jeswin Jose BDS';
        }
        data.treatment = '';
        data.consultationCharge = 0;
        data.treatmentCharge = 0;
        data.treatmentNos = 1;
        data.treatmentRate = 0;
        data.xrayCharge = 0;
        data.pharmacyCharge = 0;
        data.customCharges = [];
        data.totalAmount = 0;
        data.advancePayment = 0;
        data.balanceRemaining = 0;
        data.paymentMode = 'Cash';
        data.invoiceNo = '';

        // Already waiting for this doctor on this date: update that visit instead of adding a second card.
        const waitingVisit = C.findPendingVisit({ ...data, doctor: data.doctorConsulted });
        if (waitingVisit) {
            data.visitId = waitingVisit.visitId;
            data.timestamp = waitingVisit.timestamp || data.timestamp;
            if (!data.chiefComplaint) data.chiefComplaint = data.diseaseHistory = waitingVisit.chiefComplaint || '';
            showToast('Already Registered', `${data.fullName} is already waiting for this doctor on this date. The existing visit was updated.`, 'info');
        }

        // Save locally immediately as Pending for Doctor
        C.upsertLocalPatient(data, null);
        // Connect future Appointment Dates (> today) automatically to Schedule page
        C.syncIntakeAppointmentToSchedule(data).catch(() => {});
        cachedDirectoryPatients = C.getCachedSnapshot().patients || cachedDirectoryPatients;

        let syncedOnline = false;
        try {
            const response = await C.fetchWithTimeout(SCRIPT_URL, {
                method: 'POST',
                headers: { 'Content-Type': 'text/plain;charset=utf-8' },
                body: JSON.stringify(data)
            }, 15000);

            const textResponse = await response.text();
            let result = null;
            try { result = JSON.parse(textResponse); } catch (_) {}

            if (result && result.status === 'success') {
                syncedOnline = true;
                const returnedInv = result.invoice || {};
                const finalOp = (matchedPatient && matchedPatient.opNumber)
                    ? String(matchedPatient.opNumber).trim()
                    : ((!wasAutoFilledOp && enteredOp)
                        ? enteredOp
                        : ((result.opNumber && String(result.opNumber).trim()) ||
                           (returnedInv.opNumber && String(returnedInv.opNumber).trim()) ||
                           data.opNumber));
                data.opNumber = finalOp;
                C.upsertLocalPatient(data, null);
                cachedDirectoryPatients = C.getCachedSnapshot().patients || cachedDirectoryPatients;
            }
        } catch (err) {
            console.warn('Cloud sync fallback to local:', err);
        }

        if (!syncedOnline) {
            C.queuePendingRegistration(data);
            cachedDirectoryPatients = C.getCachedSnapshot().patients || cachedDirectoryPatients;
        }

        showSuccessBanner(data, syncedOnline);

        if (syncedOnline) {
            showToast('Saved for Doctor! 🩺', `${data.fullName} (${data.opNumber}) queued for treatment`, 'success');
            showMessage('Patient details saved and queued for Doctor on the Doctor Treatments page!', 'success');
        } else {
            showToast('Saved Locally ✓', `${data.fullName} (${data.opNumber}) queued for Doctor. Cloud sync pending.`, 'info');
            showMessage('Patient details saved locally & queued for Doctor! (Cloud sync will complete automatically.)', 'success');
        }

        resetRegistrationForm();

        setFormSubmitting(false, e.submitter);
    });

    let _formMsgTimer = null;
    function showMessage(msg, type) {
        if (!formMessage) return;
        formMessage.textContent = msg;
        formMessage.className = `form-message ${type}`;
        formMessage.style.display = 'block';
        if (_formMsgTimer) clearTimeout(_formMsgTimer);
        _formMsgTimer = setTimeout(() => {
            if (formMessage) formMessage.style.display = 'none';
        }, 5000);
    }
});
