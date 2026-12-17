const test = require('node:test');
const assert = require('node:assert/strict');
const { FakeCloud } = require('./fake-cloud');

const setup = () => {
    const cloud = new FakeCloud({ legacy: false });
    const rows = name => {
        const [head, ...body] = cloud.sheets[name] ? cloud.sheets[name].rows : [[]];
        return body.map(r => Object.fromEntries(head.map((h, i) => [h, String(r[i] ?? '').replace(/^'/, '')])));
    };
    return { cloud, rows };
};
const intake = (over = {}) => ({
    action: 'patientRegistration', staffIntakeOnly: true, skipInvoice: true, visitStatus: 'Pending', visitId: 'V1', opNumber: 'OP-1',
    fullName: 'Asha Nair', phone: '9000000001', date: '2026-12-17', appointmentDate: '2026-12-17', timestamp: '2026-12-17 09:00:00',
    doctorConsulted: 'Dr. Jeswin Jose BDS', medicalHistory: 'Diabetes', drugAllergies: 'Penicillin', chiefComplaint: 'Tooth pain', ...over
});
const bill = (over = {}) => ({
    action: 'completePatientTreatment', visitStatus: 'Invoice Generated', visitId: 'V1', opNumber: 'OP-1', fullName: 'Asha Nair', phone: '9000000001',
    date: '2026-12-17', timestamp: '2026-12-17 10:00:00', invoiceNo: 'INV-20261217-1111', treatment: 'RCT', treatmentCharge: 2000.5, treatmentNos: 1,
    treatmentRate: 2000.5, totalAmount: 2000.5, advancePayment: 500, balanceRemaining: 1500.5, paymentMode: 'Cash', ...over
});
const book = (over = {}) => ({
    action: 'addAppointment', patientName: 'Asha Nair', phone: '9000000001', date: '2099-01-05', time: '10:00', doctor: 'Dr. A', reason: 'RCT', ...over
});

test('sending the same registration or bill twice adds no rows', () => {
    const { cloud, rows } = setup();
    for (let i = 0; i < 2; i++) cloud.post(intake());
    for (let i = 0; i < 2; i++) cloud.post(bill());
    assert.equal(rows('Patients').length, 1);
    assert.equal(rows('Invoices').length, 1);
});

test('billing and settling keep allergies, history and complaint, and the paise', () => {
    const { cloud, rows } = setup();
    cloud.post(intake());
    cloud.post(bill());
    const medical = r => [r['Medical History'], r['Drug Allergies'], r['Chief Complaint']];
    assert.deepEqual(medical(rows('Patients')[0]), ['Diabetes', 'Penicillin', 'Tooth pain']);
    assert.equal(Number(rows('Patients')[0]['Balance Remaining']), 1500.5);
    cloud.post(bill({ advancePayment: 2000.5, balanceRemaining: 0, visitStatus: 'Completed' }));
    assert.deepEqual(medical(rows('Patients')[0]), ['Diabetes', 'Penicillin', 'Tooth pain']);
    assert.equal(Number(rows('Patients')[0]['Balance Remaining']), 0);
    assert.equal(rows('Patients').length, 1);
});

test('family members sharing a phone never overwrite each other', () => {
    const { cloud, rows } = setup();
    cloud.post(intake());
    cloud.post(intake({ visitId: 'V2', opNumber: 'OP-2', fullName: 'Baby Nair', medicalHistory: '', drugAllergies: '', chiefComplaint: '' }));
    cloud.post(bill({ visitId: 'V2', opNumber: 'OP-2', fullName: 'Baby Nair' }));
    const [asha, baby] = rows('Patients');
    assert.deepEqual([asha['Full Name'], Number(asha['Total Amount'] || 0), asha['Drug Allergies']], ['Asha Nair', 0, 'Penicillin']);
    assert.deepEqual([baby['Full Name'], Number(baby['Total Amount'])], ['Baby Nair', 2000.5]);
});

test('appointment times from any app version are stored as 24-hour time', () => {
    const { cloud, rows } = setup();
    const { appointment } = cloud.post(book({ time: '02:30 PM' }));
    assert.equal(rows('Appointments')[0].Time, '14:30');
    const move = newTime => cloud.post({ action: 'rescheduleAppointment', appointmentId: appointment.appointmentId, newDate: '2099-01-06', newTime });
    for (const [sent, stored] of [['04:15 PM', '16:15'], ['12:05 AM', '00:05'], ['12:30 PM', '12:30'], ['9:00', '09:00']]) {
        assert.equal(move(sent).status, 'success');
        assert.equal(rows('Appointments')[0].Time, stored, sent);
    }
    assert.equal(rows('Appointments').length, 1);
});

test('only the exact appointment ID is changed', () => {
    const { cloud, rows } = setup();
    const { appointment } = cloud.post(book());
    const part = appointment.appointmentId.slice(0, -1);
    assert.equal(cloud.post({ action: 'updateAppointmentStatus', appointmentId: part, status: 'Cancelled' }).status, 'error');
    assert.equal(rows('Appointments')[0].Status, 'Scheduled');
});

test('cancelling removes the calendar event, and cancelling again is harmless', () => {
    const { cloud, rows } = setup();
    const events = new Map();
    const calendar = {
        createEvent: () => { const id = 'EV' + (events.size + 1); const ev = { getId: () => id, deleteEvent: () => events.delete(id), addEmailReminder() {}, addPopupReminder() {}, setTime() {}, setColor() {} }; events.set(id, ev); return ev; },
        getEventById: id => events.get(id) || null
    };
    cloud.gas.CalendarApp = { getCalendarById: () => calendar, getDefaultCalendar: () => calendar, EventColor: {} };
    const { appointment } = cloud.post(book());
    assert.equal(events.size, 1);
    for (let i = 0; i < 2; i++) {
        assert.equal(cloud.post({ action: 'updateAppointmentStatus', appointmentId: appointment.appointmentId, status: 'Cancelled' }).status, 'success');
        assert.equal(events.size, 0);
        assert.equal(rows('Appointments')[0].Status, 'Cancelled');
    }
});

// The clinic's sheet as older versions left it: missing columns, no Appointments header, one row per save.
const oldSheet = legacy => {
    const cloud = new FakeCloud({ legacy });
    const patient = (time, name, phone, total, mode, inv) => ['OP-1', time, name, phone, '', '30 yrs', 'Female', 'Diabetes', 'RCT', '2026-12-01', 'Dr. A', 0, 0, 0, total, mode, inv, ''];
    const part = 'Cash (Advance: 500.00, Balance: 1500.00)';
    cloud.sheets.Patients.rows.push(
        patient('2026-12-01 10:00:00', 'Asha Nair', '9000000001', 2000, part, 'INV-20261201-0001'),
        patient('2026-12-01 10:05:00', 'Asha Nair', '9000000001', 2000, part, 'INV-20261201-0001'),
        ['', '2026-12-02 10:00:00', '', '', '', '', '', '', '', '2026-12-02', '', 0, 0, 0, 0, 'Cash', 'INV-X', '']
    );
    cloud.sheets.Invoices.rows.push(['INV-20261201-0001', '2026-12-01 10:05:00', 'Asha Nair', '9000000001', 'Dr. A', 0, 0, 0, 2000, part, '', 'OP-1', 'RCT', 2000, 1, 2000, '[]', '']);
    const apt = (id, name) => [id, name, '9000000002', '', '2099-01-05', '10:00', 'Dr. A', 'RCT', 'Scheduled', '', '2026-12-04 18:07:56', ''];
    cloud.sheets.Appointments = new (cloud.sheets.Patients.constructor)('Appointments', [apt('APT-1', 'Vidya Phone'), apt('APT-2', 'Second')]);
    return cloud;
};

test('an old backend never receives requests it would save as blank registrations', async () => {
    const cloud = oldSheet(true);
    const device = cloud.device();
    const rows = cloud.sheets.Patients.rows.length;
    const who = { opNumber: 'OP-1', phone: '9000000001', fullName: 'Asha Nair', visitDate: '2026-12-01' };
    assert.equal((await device.saveClinicalAssessment({ ...who, visitId: 'V1', drugAllergies: 'Penicillin' })).synced, false);
    assert.equal((await device.updatePatientVisitStatus({ ...who, visitId: 'V1', visitStatus: 'Completed' })).synced, false);
    await assert.rejects(device.importPatientsToCloud([{ fullName: 'New', phone: '9000000003' }]), /old version/);
    await device.syncAllFromCloud({ force: true });
    assert.equal(cloud.sheets.Patients.rows.length, rows);
    assert.equal(device.readJsonStorage('dental_pending_sync', []).length, 2, 'kept for after the redeploy');
});

test('the first booking is shown when the Appointments sheet has no header row', async () => {
    const snap = await oldSheet(true).device().syncAllFromCloud({ force: true });
    assert.ok(snap.appointments.some(a => a.patientName === 'Vidya Phone' && a.phone === '9000000002'));
});

test('redeploying on the old sheet adds columns and header once and loses nothing', async () => {
    const cloud = oldSheet(false);
    const before = JSON.stringify(cloud.sheets.Patients.rows.slice(1).map(r => r.slice(0, 15)));
    assert.equal(JSON.parse(cloud.get('https://x.test/?action=getVersion').text).version, 2);
    for (let i = 0; i < 2; i++) await cloud.device().syncAllFromCloud({ force: true });
    const [head] = cloud.sheets.Patients.rows;
    for (const h of ['Visit ID', 'Visit Status', 'Drug Allergies', 'Chief Complaint', 'Treatment', 'Advance Payment', 'Balance Remaining', 'Appointment Date']) {
        assert.equal(head.filter(x => x === h).length, 1, h);
    }
    assert.equal(JSON.stringify(cloud.sheets.Patients.rows.slice(1).map(r => r.slice(0, 15))), before);
    const apts = cloud.sheets.Appointments.rows;
    assert.deepEqual([apts.length, apts[0][0], apts[1][1]], [3, 'Appointment ID', 'Vidya Phone']);
    assert.equal(cloud.post({ action: 'updateAppointmentStatus', appointmentId: 'APT-1', status: 'Cancelled' }).status, 'success');
    assert.equal(apts[1][8], 'Cancelled');

    // Settling an old bill that has two rows shows as settled everywhere, without adding rows.
    const device = cloud.device();
    const inv = (await device.syncAllFromCloud({ force: true })).invoices.find(i => i.fullName === 'Asha Nair');
    assert.deepEqual([inv.advancePayment, inv.balanceRemaining], [500, 1500]);
    await device.saveInvoiceOnlineAndLocal({ ...inv, advancePayment: 2000, balanceRemaining: 0 });
    const snap = await cloud.device().syncAllFromCloud({ force: true });
    const asha = snap.invoices.filter(i => i.fullName === 'Asha Nair');
    assert.equal(JSON.stringify(asha.map(i => [i.totalAmount, i.balanceRemaining])), '[[2000,0]]');
    assert.equal(snap.patients.find(p => p.fullName === 'Asha Nair').visits.reduce((s, v) => s + v.balanceRemaining, 0), 0);
    assert.equal(cloud.sheets.Patients.rows.length, 4);
});

// --- Duplicate cards ---
const DOC = 'Dr. Jeswin Jose BDS';
const reg = (over = {}) => ({
    action: 'patientRegistration', staffIntakeOnly: true, skipInvoice: true, visitStatus: 'Pending', fullName: 'Asha Nair', phone: '9876501234',
    opNumber: 'OP-7', doctorConsulted: DOC, totalAmount: 0, invoiceNo: '', visitId: 'V1', timestamp: '2099-01-17 17:20:26', date: '2099-01-17',
    appointmentDate: '2099-01-17', lastVisitDate: '2099-01-17', ...over
});
const waiting = snap => snap.patients.flatMap(p => p.visits).filter(v => v.visitStatus === 'Pending');
const sync = device => device.syncAllFromCloud({ force: true });

test('a date change the old backend stored as a second row shows as one card on the new date', async () => {
    const cloud = new FakeCloud({ legacy: true });
    cloud.post(reg());
    cloud.post(reg({ lastVisitDate: '2099-01-25', doctorConsulted: DOC + ' (Doctor)' }));
    const own = cloud.device(); // the device that registered the visit still has its own copy
    own.savePendingIntakeVisit ? own.savePendingIntakeVisit(reg()) : own.upsertLocalPatient(reg(), null);
    await own.updatePatientAppointmentDate({ visitId: 'V1', fullName: 'Asha Nair', phone: '9876501234', opNumber: 'OP-7', previousDate: '2099-01-17', appointmentDate: '2099-01-25' });
    for (const device of [own, cloud.device()]) {
        const cards = waiting(await sync(device));
        assert.deepEqual(Array.from(cards, v => v.appointmentDate), ['2099-01-25']);
        assert.equal(waiting(device.getCachedSnapshot()).length, 1);
        await device.updatePatientVisitStatus({ visitId: cards[0].visitId, fullName: 'Asha Nair', phone: '9876501234', opNumber: 'OP-7', visitDate: '2099-01-25', visitStatus: 'Completed' });
        assert.equal(waiting(await sync(device)).length, 0, 'the copy does not come back');
    }
});

test('two registrations for the same doctor and day show once, and closing the card closes both rows', async () => {
    for (const finish of ['Completed', 'bill', 'move']) {
        const cloud = new FakeCloud({ legacy: false });
        cloud.post(reg());
        cloud.post(reg({ visitId: 'V2', timestamp: '2099-01-17 18:00:00' }));
        const device = cloud.device();
        const cards = waiting(await sync(device));
        assert.equal(cards.length, 1);
        const who = { visitId: cards[0].visitId, fullName: 'Asha Nair', phone: '9876501234', opNumber: 'OP-7' };
        if (finish === 'bill') await device.completePatientTreatment({ ...reg(), ...who, staffIntakeOnly: false, skipInvoice: false, visitStatus: 'Invoice Generated', treatment: 'RCT', treatmentCharge: 900, totalAmount: 900, paymentMode: 'Cash' });
        else if (finish === 'move') await device.updatePatientAppointmentDate({ ...who, previousDate: '2099-01-17', appointmentDate: '2099-01-20' });
        else await device.updatePatientVisitStatus({ ...who, visitDate: '2099-01-17', visitStatus: 'Completed' });
        await sync(device);
        for (const d of [device, cloud.device()]) {
            const snap = await sync(d);
            assert.equal(waiting(snap).length, finish === 'move' ? 1 : 0, finish);
            if (finish === 'bill') assert.deepEqual(Array.from(snap.patients[0].visits, v => [v.totalAmount, v.visitStatus].join()), ['900,Invoice Generated']);
        }
        assert.equal(cloud.sheets.Patients.rows.length, 3, 'no rows added');
    }
});

test('different doctors, dates and patients keep their own cards', async () => {
    const cloud = new FakeCloud({ legacy: false });
    cloud.post(reg());
    cloud.post(reg({ visitId: 'V2', timestamp: '2099-01-17 18:00:00', doctorConsulted: 'Dr. Other' }));
    cloud.post(reg({ visitId: 'V3', timestamp: '2099-01-18 18:00:00', appointmentDate: '2099-01-18', lastVisitDate: '2099-01-18', date: '2099-01-18' }));
    cloud.post(reg({ visitId: 'V4', timestamp: '2099-01-17 18:00:00', fullName: 'Ravi Nair', opNumber: 'OP-8' }));
    assert.equal(waiting(await sync(cloud.device())).length, 4);
});

test('a visit registered again while waiting is found, and the sheet row takes the new details', async () => {
    const cloud = new FakeCloud({ legacy: false });
    cloud.post(reg());
    const device = cloud.device();
    await sync(device);
    const find = over => device.findPendingVisit({ fullName: 'Asha Nair', phone: '9876501234', date: '2099-01-17', doctor: DOC, ...over });
    assert.equal(find().visitId, 'V1');
    assert.equal(find({ date: '2099-01-18' }), null);
    assert.equal(find({ doctor: 'Dr. Other' }), null);
    cloud.post(reg({ chiefComplaint: 'Tooth pain' }));
    assert.equal(cloud.sheets.Patients.rows.length, 2);
    assert.equal(waiting(await sync(cloud.device()))[0].chiefComplaint, 'Tooth pain');
});

test('appointments: one card per patient, doctor and day', () => {
    const device = new FakeCloud({ legacy: false }).device();
    const apt = (appointmentId, over = {}) => ({ appointmentId, patientName: 'Asha Nair', phone: '9876501234', date: '2099-01-17', time: '10:00', doctor: DOC, status: 'Scheduled', notes: '', ...over });
    const list = device.mergeDuplicateAppointments([
        apt('A1', { notes: 'Scheduled via Registration (VisitRef:V1)' }), apt('A2', { time: '15:30', doctor: DOC + ' (Doctor)' }),
        apt('A3', { doctor: 'Dr. Other' }), apt('A4', { date: '2099-01-18' }), apt('A5', { patientName: 'Ravi Nair' }), apt('A6', { status: 'Cancelled' })
    ]);
    assert.deepEqual(Array.from(list, a => a.appointmentId), ['A2', 'A3', 'A4', 'A5', 'A6']);
    assert.equal(list[0].time, '15:30');
    assert.deepEqual(Array.from(list[0].duplicateIds), ['A1']);
});

test('booking: same doctor updates the booking, another doctor gets a separate one', () => {
    const cloud = new FakeCloud({ legacy: false });
    const book = (doctor, time) => cloud.post({ action: 'addAppointment', patientName: 'Asha Nair', phone: '9876501234', date: '2099-01-17', time, doctor, reason: 'RCT' }).appointment;
    const first = book(DOC, '10:00');
    assert.equal(book(DOC + ' (Doctor)', '11:00').appointmentId, first.appointmentId);
    assert.notEqual(book('Dr. Other', '12:00').appointmentId, first.appointmentId);
    assert.equal(cloud.sheets.Appointments.rows.length, 3);
});

test('phone numbers (same cases in app_regression_test.dart)', () => {
    const device = new FakeCloud({ legacy: false }).device();
    for (const [raw, want] of [['9876501234', '9876501234'], ['+91 98765 01234', '9876501234'], ['919876501234', '9876501234'], ['09876501234', '9876501234'],
        ['98765-01234', '9876501234'], ['+971 50 123 4567', '+971501234567'], ['0097150 1234567', '+971501234567'], ['', ''], ['987650123', ''], ['98765012345', ''],
        ['5876501234', ''], ['9999999999', ''], ['98765abc34', ''], ['98+76501234', ''], ['+91 12345 67890', '']]) {
        assert.equal(device.normalizePhone(raw), want, raw);
    }
});
