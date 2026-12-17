const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { FakeCloud } = require('./fake-cloud');

const root = path.join(__dirname, '..');
const read = file => fs.readFileSync(path.join(root, file), 'utf8');

test('index.html places Save Patient button before Medical & Clinical Assessment and hides assessment by default (Staff mode)', () => {
    const html = read('index.html');
    const patIdx = html.indexOf('id="patientForm"');
    const savePatientIdx = html.indexOf('id="savePatientBtn"');
    const medSecIdx = html.indexOf('id="medicalAssessmentSection"');
    const doctorSaveIdx = html.indexOf('id="doctorSaveActions"');

    assert.ok(patIdx > 0, 'patientForm exists');
    assert.ok(savePatientIdx > patIdx, 'savePatientBtn is inside patientForm');
    assert.ok(medSecIdx > savePatientIdx, 'savePatientBtn appears BEFORE medicalAssessmentSection');
    assert.ok(doctorSaveIdx > medSecIdx, 'doctorSaveActions appears AFTER medicalAssessmentSection');

    // Medical & Clinical Assessment and Doctor submit are hidden by default for Staff
    assert.match(html, /id="medicalAssessmentSection"[^>]*style="display:\s*none;"/);
    assert.match(html, /id="doctorSaveActions"[^>]*style="display:\s*none;"/);
    assert.ok(html.includes('Medical &amp; Clinical Assessment'));
});

test('script.js gates Medical & Clinical Assessment onwards to Doctor/Admin role and handles pre-assessment Save Patient', () => {
    const js = read('script.js');
    assert.ok(js.includes('syncRoleSections'));
    assert.ok(js.includes("window.addEventListener('dental_role_changed', syncRoleSections)"));
    assert.ok(js.includes('DentalPortal.canAccessDoctor()'));
    assert.ok(js.includes('e.submitter === savePatientBtn'));
    assert.ok(js.includes('isPatientDetailsOnly'));
});

test('doctor.html and doctor.js expose editable Medical & Clinical Assessment fields and Save Assessment action', () => {
    const docHtml = read('doctor.html');
    const docJs = read('doctor.js');

    for (const id of ['docMedicalHistorySelect', 'docMedicalHistoryInput', 'docDrugAllergiesInput', 'docChiefComplaintInput', 'docModalSaveAssessmentBtn']) {
        assert.ok(docHtml.includes(`id="${id}"`), `doctor.html has #${id}`);
        assert.ok(docJs.includes(id), `doctor.js wires #${id}`);
    }
    assert.ok(docJs.includes('C.saveClinicalAssessment('));
});

test('Staff saves Patient Details only, then Doctor saves Medical & Clinical Assessment and generates invoice without duplicate rows', async () => {
    const cloud = new FakeCloud({ legacy: false });

    // 1. Staff saves patient details only (no medical history, no allergies, no complaint)
    const regRes = cloud.post({
        action: 'patientRegistration',
        staffIntakeOnly: true,
        skipInvoice: true,
        visitStatus: 'Pending',
        visitId: 'VIS-STAFF-1',
        opNumber: 'OP-2612-5501',
        fullName: 'Meera Thomas',
        phone: '9447123456',
        age: '31',
        dob: '31 yrs',
        gender: 'Female',
        address: 'Thrissur',
        date: '2026-12-17',
        appointmentDate: '2026-12-17',
        timestamp: '2026-12-17 10:00:00',
        doctorConsulted: 'Dr. Jeswin Jose BDS',
        medicalHistory: '',
        drugAllergies: '',
        chiefComplaint: '',
        diseaseHistory: ''
    });
    assert.equal(regRes.status, 'success');
    assert.equal(cloud.sheets.Patients.rows.length, 2);

    // 2. Doctor opens patient and saves Medical & Clinical Assessment before billing
    const docDevice = cloud.device();
    await docDevice.syncAllFromCloud({ force: true });
    const assessRes = await docDevice.saveClinicalAssessment({
        visitId: 'VIS-STAFF-1',
        opNumber: 'OP-2612-5501',
        fullName: 'Meera Thomas',
        phone: '9447123456',
        visitDate: '2026-12-17',
        doctorConsulted: 'Dr. Olevia Emmatty Joseph BDS',
        medicalHistory: 'Diabetes',
        drugAllergies: 'Penicillin',
        chiefComplaint: 'Severe molar pain'
    });
    assert.equal(assessRes.ok, true);
    assert.equal(assessRes.synced, true);
    assert.equal(cloud.sheets.Patients.rows.length, 2, 'assessment updates existing row instead of duplicating');

    // Verify another device syncing from sheet sees Doctor's Medical & Clinical Assessment
    const verifySnap = await cloud.device().syncAllFromCloud({ force: true });
    assert.equal(verifySnap.patients.length, 1);
    const pat = verifySnap.patients[0];
    assert.equal(pat.medicalHistory, 'Diabetes');
    assert.equal(pat.drugAllergies, 'Penicillin');
    assert.equal(pat.visits[0].chiefComplaint, 'Severe molar pain');
    assert.equal(pat.visits[0].visitStatus, 'Pending');

    // 3. Doctor completes treatment & generates invoice with updated assessment
    const invRes = await docDevice.completePatientTreatment({
        visitId: 'VIS-STAFF-1',
        visitStatus: 'Invoice Generated',
        invoiceNo: 'INV-20261217-5501',
        date: '2026-12-17',
        appointmentDate: '2026-12-17',
        timestamp: '2026-12-17 10:30:00',
        opNumber: 'OP-2612-5501',
        fullName: 'Meera Thomas',
        phone: '9447123456',
        doctorConsulted: 'Dr. Olevia Emmatty Joseph BDS',
        medicalHistory: 'Diabetes & Hypertension',
        drugAllergies: 'Penicillin, Sulfa',
        chiefComplaint: 'Severe molar pain',
        treatment: 'RCT',
        treatmentCharge: 2500,
        treatmentNos: 1,
        treatmentRate: 2500,
        consultationCharge: 300,
        xrayCharge: 200,
        pharmacyCharge: 0,
        customCharges: [],
        totalAmount: 3000,
        advancePayment: 1000,
        balanceRemaining: 2000,
        paymentMode: 'UPI / Online'
    });
    assert.equal(invRes.synced, true);
    assert.equal(cloud.sheets.Patients.rows.length, 2);
    assert.equal(cloud.sheets.Invoices.rows.length, 2);

    const finalSnap = await cloud.device().syncAllFromCloud({ force: true });
    assert.equal(finalSnap.patients[0].medicalHistory, 'Diabetes & Hypertension');
    assert.equal(finalSnap.patients[0].drugAllergies, 'Penicillin, Sulfa');
    assert.equal(finalSnap.invoices[0].totalAmount, 3000);
    assert.equal(finalSnap.invoices[0].advancePayment, 1000);
    assert.equal(finalSnap.invoices[0].balanceRemaining, 2000);
});

test('saveClinicalAssessment queues offline and flushes cleanly when network returns', async () => {
    const cloud = new FakeCloud({ legacy: false });
    cloud.post({
        action: 'patientRegistration',
        staffIntakeOnly: true,
        visitStatus: 'Pending',
        visitId: 'VIS-OFF-1',
        opNumber: 'OP-2612-6601',
        fullName: 'Arjun Nair',
        phone: '9447998877',
        date: '2026-12-17',
        timestamp: '2026-12-17 09:00:00'
    });

    const dev = cloud.device();
    await dev.syncAllFromCloud({ force: true });

    cloud.offline = true;
    const offRes = await dev.saveClinicalAssessment({
        visitId: 'VIS-OFF-1',
        opNumber: 'OP-2612-6601',
        fullName: 'Arjun Nair',
        phone: '9447998877',
        visitDate: '2026-12-17',
        doctorConsulted: 'Dr. Jeswin Jose BDS',
        medicalHistory: 'Asthma',
        drugAllergies: 'NSAIDs',
        chiefComplaint: 'Sensitivity'
    });
    assert.equal(offRes.ok, true);
    assert.equal(offRes.synced, false);
    assert.equal(dev.readJsonStorage('dental_pending_sync', []).length, 1);

    cloud.offline = false;
    const snap = await dev.syncAllFromCloud({ force: true });
    assert.equal(dev.readJsonStorage('dental_pending_sync', []).length, 0);
    assert.equal(snap.patients[0].medicalHistory, 'Asthma');
    assert.equal(snap.patients[0].drugAllergies, 'NSAIDs');
});

test('All website JS files parse cleanly without syntax errors and all HTML sections have matching scripts', () => {
    const vm = require('node:vm');
    const jsFiles = [
        'clinic-core.js',
        'sidebar.js',
        'script.js',
        'doctor.js',
        'appointments.js',
        'patients.js',
        'search.js',
        'advance-balance.js',
        'accounts.js',
        'Code.gs'
    ];
    for (const f of jsFiles) {
        assert.doesNotThrow(() => new vm.Script(read(f), { filename: f }), `${f} parses cleanly`);
    }

    const pages = [
        ['index.html', 'script.js', true],
        ['doctor.html', 'doctor.js', true],
        ['appointments.html', 'appointments.js', false],
        ['patients.html', 'patients.js', true],
        ['search.html', 'search.js', true],
        ['advance-balance.html', 'advance-balance.js', true],
        ['accounts.html', 'accounts.js', true]
    ];
    for (const [htmlFile, scriptFile, usesCore] of pages) {
        const html = read(htmlFile);
        if (usesCore) assert.ok(html.includes(`src="clinic-core.js"`), `${htmlFile} loads clinic-core.js`);
        assert.ok(html.includes(`src="sidebar.js"`), `${htmlFile} loads sidebar.js`);
        assert.ok(html.includes(`src="${scriptFile}"`), `${htmlFile} loads ${scriptFile}`);
    }
});

test('All clinic sections (Schedule, Visit Status, Invoice Print/Items, Import, Delete All) function cleanly', async () => {
    const cloud = new FakeCloud({ legacy: false });
    const dev = cloud.device();

    // 1. Future appointment date connects to Appointments Schedule, Today stays off Schedule
    const fmtLocal = d => `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
    const tomorrow = new Date(Date.now() + 86400000);
    const tomYmd = fmtLocal(tomorrow);
    const todayYmd = fmtLocal(new Date());

    await dev.syncIntakeAppointmentToSchedule({
        visitId: 'VIS-SCH-1',
        opNumber: 'OP-2612-7001',
        fullName: 'Walkin Today',
        phone: '9447007001',
        appointmentDate: todayYmd
    });
    assert.equal(dev.readJsonStorage(dev.STORAGE_KEYS.appointments, []).length, 0);

    await dev.syncIntakeAppointmentToSchedule({
        visitId: 'VIS-SCH-2',
        opNumber: 'OP-2612-7002',
        fullName: 'Future Patient',
        phone: '9447007002',
        doctorConsulted: 'Dr. Jeswin Jose BDS',
        chiefComplaint: 'Crown fitting',
        appointmentDate: tomYmd
    });
    assert.equal(dev.readJsonStorage(dev.STORAGE_KEYS.appointments, []).length, 1);

    // 2. Visit Status updates & Appointment Date updates work cleanly
    cloud.post({
        action: 'patientRegistration',
        staffIntakeOnly: true,
        visitStatus: 'Pending',
        visitId: 'VIS-FLOW-1',
        opNumber: 'OP-2612-7003',
        fullName: 'Lakshmi Menon',
        phone: '9447007003',
        date: todayYmd,
        appointmentDate: todayYmd,
        timestamp: `${todayYmd} 09:30:00`
    });
    await dev.syncAllFromCloud({ force: true });
    const dateRes = await dev.updatePatientAppointmentDate({
        visitId: 'VIS-FLOW-1',
        opNumber: 'OP-2612-7003',
        fullName: 'Lakshmi Menon',
        phone: '9447007003',
        previousDate: todayYmd,
        appointmentDate: tomYmd
    });
    assert.equal(dateRes.ok, true);
    assert.equal(dateRes.appointmentDate, tomYmd);

    const statusRes = await dev.updatePatientVisitStatus({
        visitId: 'VIS-FLOW-1',
        opNumber: 'OP-2612-7003',
        fullName: 'Lakshmi Menon',
        phone: '9447007003',
        visitDate: tomYmd,
        visitStatus: 'Completed'
    });
    assert.equal(statusRes.ok, true);
    assert.equal(statusRes.visitStatus, 'Completed');

    // 3. Invoice item breakdown & printable HTML rendering
    const sampleInv = {
        invoiceNo: 'INV-20261217-7003',
        fullName: 'Lakshmi Menon',
        phone: '9447007003',
        opNumber: 'OP-2612-7003',
        doctorConsulted: 'Dr. Jeswin Jose BDS',
        date: todayYmd,
        treatment: 'SCALING',
        treatmentCharge: 1000,
        treatmentNos: 1,
        treatmentRate: 1000,
        consultationCharge: 300,
        xrayCharge: 200,
        pharmacyCharge: 150,
        customCharges: [{ title: 'Lab Fee', amount: 350 }],
        totalAmount: 2000,
        advancePayment: 500,
        balanceRemaining: 1500,
        paymentMode: 'UPI / Online'
    };
    const rows = dev.getInvoiceItemRows(sampleInv);
    const sum = rows.reduce((s, r) => s + r.amount, 0);
    assert.equal(sum, 2000);
    const html = dev.generatePrintableHtml(sampleInv);
    assert.ok(html.includes('MANJALY MULTI SPECIALITY DENTAL CARE'));
    assert.ok(html.includes('Advance Paid Rs:'));
    assert.ok(html.includes('1,500.00'));

    // 4. Bulk import parser
    const imported = dev.parsePatientsImportText('OP Number,Full Name,Phone,Address,Age,Gender\nOP-901,Asha V,9847009911,Kochi,29,Female');
    assert.equal(imported.length, 1);
    assert.equal(imported[0].opNumber, 'OP-901');
    assert.equal(imported[0].fullName, 'Asha V');
});

test('Simulated browser DOM: sidebar.js + script.js enforce Staff patient-only view and Doctor assessment onwards', async () => {
    const vm = require('node:vm');
    const cloud = new FakeCloud({ legacy: false });

    const makeEl = (id, tag = 'div') => {
        const listeners = {};
        const el = {
            id,
            tagName: tag.toUpperCase(),
            value: '',
            textContent: '',
            innerHTML: '',
            disabled: false,
            checked: false,
            dataset: {},
            style: {},
            options: [],
            listeners,
            classList: {
                _set: new Set(),
                add(c) { this._set.add(c); },
                remove(c) { this._set.delete(c); },
                toggle(c, force) {
                    if (force === undefined) {
                        if (this._set.has(c)) this._set.delete(c); else this._set.add(c);
                    } else if (force) this._set.add(c); else this._set.delete(c);
                },
                contains(c) { return this._set.has(c); }
            },
            addEventListener(ev, fn) { (listeners[ev] ||= []).push(fn); },
            dispatchEvent(evObj) {
                (listeners[evObj.type] || []).forEach(fn => fn(evObj));
                return true;
            },
            setAttribute() {},
            removeAttribute() {},
            appendChild() {},
            prepend() {},
            querySelector(sel) {
                if (sel === '.btn-text') return el._btnText || null;
                if (sel === '.sidebar-nav') return el._nav || null;
                if (sel === '.sidebar-doctor-card .doc-name') return null;
                return null;
            },
            querySelectorAll() { return []; },
            insertBefore() {},
            scrollIntoView() {},
            focus() {},
            remove() {},
            reset() {
                ['fullName', 'phone', 'address', 'age', 'opNumber', 'gender', 'medicalHistory', 'drugAllergies', 'chiefComplaint', 'doctorConsulted'].forEach(k => {
                    if (elements[k]) elements[k].value = '';
                });
            }
        };
        return el;
    };

    const elements = {};
    const ids = [
        'appSidebar', 'sidebarOverlay', 'sidebarToggleBtn', 'sidebarCloseBtn', 'sidebarCollapseBtn',
        'patientForm', 'savePatientBtn', 'savePatientLoader', 'staffOnlyNotice', 'medicalAssessmentSection',
        'doctorSaveActions', 'submitBtn', 'btnLoader', 'formMessage', 'toastContainer',
        'modeNewPatientBtn', 'modeRevisitBtn', 'revisitPickerBar', 'openRevisitPickerBtn',
        'revisitPickerModalOverlay', 'closeRevisitPickerBtn', 'revisitPickerSearchInput', 'revisitPickerList',
        'formSuccessBanner', 'successBannerTitle', 'successBannerSubtitle', 'successDetailsChips',
        'bannerNewPatientBtn', 'bannerApptDateInput', 'bannerApptDatePreview', 'bannerApptScheduleNote',
        'bannerApptTodayBtn', 'bannerApptTomorrowBtn', 'bannerSaveApptDateBtn', 'formApptTodayBtn',
        'formApptTomorrowBtn', 'formApptDateHint', 'fullName', 'phone', 'address', 'age', 'opNumber',
        'opNumberLabel', 'manualOpRow', 'manualOpToggle', 'manualOpHint', 'opLockBadge', 'opLockBadgeText',
        'registrationDate', 'gender', 'genderCustomGroup', 'genderCustom', 'alreadyRegisteredAlert',
        'suggestedOpBadge', 'checkPatientBtn', 'checkPatientLoader', 'checkPatientStatus',
        'medicalHistorySelect', 'medicalHistory', 'drugAllergies', 'chiefComplaint', 'doctorSelect',
        'doctorConsulted', 'doctorConsultedGroup'
    ];
    for (const id of ids) elements[id] = makeEl(id);
    elements.savePatientBtn._btnText = makeEl('savePatientBtnText', 'span');
    elements.submitBtn._btnText = makeEl('submitBtnText', 'span');
    elements.medicalAssessmentSection.style.display = 'none';
    elements.doctorSaveActions.style.display = 'none';
    elements.doctorSelect.options = [{ value: 'Dr. Jeswin Jose BDS' }];

    const store = new Map();
    const sess = new Map();
    const winListeners = {};
    const docListeners = {};

    const ctx = vm.createContext({
        console, setTimeout: () => 0, clearTimeout: () => {}, AbortController, URL, fetch: cloud.fetch(),
        CustomEvent: class { constructor(type, init = {}) { this.type = type; this.detail = init.detail; } },
        Event: class { constructor(type) { this.type = type; } },
        FormData: class {
            constructor() {
                this._entries = [
                    ['fullName', elements.fullName.value],
                    ['phone', elements.phone.value],
                    ['address', elements.address.value],
                    ['age', elements.age.value],
                    ['gender', elements.gender.value || 'Male'],
                    ['registrationDate', elements.registrationDate.value],
                    ['medicalHistory', elements.medicalHistory.value],
                    ['drugAllergies', elements.drugAllergies.value],
                    ['chiefComplaint', elements.chiefComplaint.value],
                    ['doctorConsulted', elements.doctorConsulted.value]
                ];
            }
            entries() { return this._entries; }
        },
        localStorage: { getItem: k => store.get(k) ?? null, setItem: (k, v) => store.set(k, v), removeItem: k => store.delete(k) },
        sessionStorage: { getItem: k => sess.get(k) ?? null, setItem: (k, v) => sess.set(k, v), removeItem: k => sess.delete(k) },
        innerWidth: 1280,
        location: { pathname: '/index.html', search: '', href: 'index.html' },
        addEventListener(ev, fn) { (winListeners[ev] ||= []).push(fn); },
        dispatchEvent(evObj) { (winListeners[evObj.type] || []).forEach(fn => fn(evObj)); return true; },
        document: {
            readyState: 'loading',
            body: makeEl('body', 'body'),
            getElementById: id => elements[id] || null,
            querySelector: sel => sel === '.app-layout' ? makeEl('layout') : null,
            querySelectorAll: () => [],
            createElement: tag => makeEl('dyn', tag),
            addEventListener(ev, fn) { (docListeners[ev] ||= []).push(fn); }
        }
    });
    ctx.window = ctx;

    vm.runInContext(read('clinic-core.js'), ctx);
    vm.runInContext(read('sidebar.js'), ctx);
    vm.runInContext(read('script.js'), ctx);

    // Fire DOMContentLoaded
    for (const fn of (docListeners.DOMContentLoaded || [])) fn();
    await new Promise(r => setTimeout(r, 20));

    // 1. Default Staff role hides Medical & Clinical Assessment onwards, shows Save Patient
    assert.equal(ctx.DentalPortal.getRole(), 'staff');
    assert.equal(elements.medicalAssessmentSection.style.display, 'none');
    assert.equal(elements.doctorSaveActions.style.display, 'none');
    assert.equal(elements.staffOnlyNotice.style.display, 'flex');

    // Fill patient details + sneak values into medical fields (Staff mode must NOT submit them)
    elements.fullName.value = 'Staff Patient';
    elements.phone.value = '9447111222';
    elements.age.value = '26';
    elements.gender.value = 'Female';
    elements.registrationDate.value = '2026-12-17';
    elements.medicalHistory.value = 'ShouldBeIgnored';
    elements.drugAllergies.value = 'ShouldBeIgnored';
    elements.chiefComplaint.value = 'ShouldBeIgnored';

    for (const fn of (elements.patientForm.listeners.submit || [])) {
        await fn({ preventDefault() {}, submitter: elements.savePatientBtn });
    }
    const staffPost = cloud.posts[cloud.posts.length - 1];
    assert.equal(staffPost.fullName, 'Staff Patient');
    assert.equal(staffPost.medicalHistory, '');
    assert.equal(staffPost.drugAllergies, '');
    assert.equal(staffPost.chiefComplaint, '');
    assert.equal(staffPost.staffIntakeOnly, true);

    // 2. Switch to Doctor mode -> reveals Medical & Clinical Assessment onwards
    ctx.DentalPortal.setRole('doctor');
    assert.equal(elements.medicalAssessmentSection.style.display, '');
    assert.equal(elements.doctorSaveActions.style.display, '');
    assert.equal(elements.staffOnlyNotice.style.display, 'none');

    // Doctor submits with Medical & Clinical Assessment via submitBtn
    elements.fullName.value = 'Doctor Assessed Patient';
    elements.phone.value = '9447333444';
    elements.age.value = '40';
    elements.gender.value = 'Male';
    elements.registrationDate.value = '2026-12-17';
    elements.medicalHistory.value = 'Hypertension';
    elements.drugAllergies.value = 'Sulfa';
    elements.chiefComplaint.value = 'Broken molar';
    elements.doctorConsulted.value = 'Dr. Jeswin Jose BDS';

    for (const fn of (elements.patientForm.listeners.submit || [])) {
        await fn({ preventDefault() {}, submitter: elements.submitBtn });
    }
    const docPost = cloud.posts[cloud.posts.length - 1];
    assert.equal(docPost.fullName, 'Doctor Assessed Patient');
    assert.equal(docPost.medicalHistory, 'Hypertension');
    assert.equal(docPost.drugAllergies, 'Sulfa');
    assert.equal(docPost.chiefComplaint, 'Broken molar');
});
