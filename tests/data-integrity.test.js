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
