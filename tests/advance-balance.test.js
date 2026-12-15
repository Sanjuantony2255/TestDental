const test = require('node:test');
const assert = require('node:assert/strict');
const { FakeCloud } = require('./fake-cloud');

const bill = (over = {}) => ({
    visitId: 'VIS-1', invoiceNo: 'INV-20261215-1111', opNumber: 'OP-2612-1001', fullName: 'Asha Menon', phone: '9447000001',
    date: '2026-12-15', timestamp: '2026-12-15 10:00:00', doctorConsulted: 'Dr. Jeswin Jose BDS', treatment: 'RCT',
    treatmentCharge: 2000, treatmentNos: 1, treatmentRate: 2000, consultationCharge: 0, xrayCharge: 0, pharmacyCharge: 0,
    customCharges: [], totalAmount: 2000, advancePayment: 500, balanceRemaining: 1500, paymentMode: 'Cash', ...over
});
const amounts = i => [i.totalAmount, i.advancePayment, i.balanceRemaining, i.paymentMode];
const view = async (device, no = 'INV-20261215-1111') => {
    const snap = await device.syncAllFromCloud({ force: true });
    const same = r => device.cleanInvKey(r.invoiceNo) === device.cleanInvKey(no);
    const inv = snap.invoices.filter(same);
    const visits = snap.patients.flatMap(p => p.visits).filter(same);
    assert.equal(inv.length, 1, 'one invoice');
    assert.equal(visits.length, 1, 'one visit');
    assert.deepEqual(amounts(visits[0]), amounts(inv[0]), 'visit and invoice agree');
    const shown = device.resolveInvoicePaymentDetails(inv[0]);
    assert.deepEqual(amounts(shown), amounts(inv[0]), 'invoice view agrees');
    return amounts(inv[0]);
};

for (const legacy of [true, false]) {
    const label = legacy ? 'old deployed backend' : 'new Code.gs';

    test(`${label}: doctor invoice shows advance and balance on another device`, async () => {
        const cloud = new FakeCloud({ legacy });
        const res = await cloud.device().completePatientTreatment(bill());
        assert.equal(res.synced, true);
        assert.deepEqual(amounts(res.invoice), [2000, 500, 1500, 'Cash']);
        assert.deepEqual(await view(cloud.device()), [2000, 500, 1500, 'Cash']);
    });

    test(`${label}: search page invoice, then a further payment, then settled`, async () => {
        const cloud = new FakeCloud({ legacy });
        const a = cloud.device();
        const b = cloud.device();
        await a.saveInvoiceOnlineAndLocal(bill());
        assert.deepEqual(await view(b), [2000, 500, 1500, 'Cash']);
        await a.saveInvoiceOnlineAndLocal(bill({ advancePayment: 1200, balanceRemaining: 800, paymentMode: 'Card' }));
        assert.deepEqual(await view(b), [2000, 1200, 800, 'Card']);
        assert.deepEqual(await view(a), [2000, 1200, 800, 'Card']);
        await a.saveInvoiceOnlineAndLocal(bill({ advancePayment: 0, balanceRemaining: 0 }));
        assert.deepEqual(await view(b), [2000, 0, 0, 'Cash']);
        assert.deepEqual(await view(a), [2000, 0, 0, 'Cash']);
    });

    test(`${label}: pending payment shows the full balance`, async () => {
        const cloud = new FakeCloud({ legacy });
        await cloud.device().completePatientTreatment(bill({ advancePayment: 0, balanceRemaining: 2000, paymentMode: 'Pending' }));
        assert.deepEqual(await view(cloud.device()), [2000, 0, 2000, 'Pending']);
    });

    test(`${label}: invoice saved offline survives a sync and uploads later`, async () => {
        const cloud = new FakeCloud({ legacy });
        const a = cloud.device();
        cloud.offline = true;
        const res = await a.saveInvoiceOnlineAndLocal(bill());
        assert.equal(res.synced, false);
        cloud.offline = false;
        assert.deepEqual(await view(a), [2000, 500, 1500, 'Cash']);
        assert.deepEqual(await view(cloud.device()), [2000, 500, 1500, 'Cash']);
        assert.equal(a.readJsonStorage('dental_pending_sync', []).length, 0);
    });
}

test('redeploying Code.gs moves tagged amounts into real columns', async () => {
    const cloud = new FakeCloud({ legacy: true });
    await cloud.device().completePatientTreatment(bill());
    cloud.legacy = false;
    cloud.gas.setupAdvanceBalanceColumns();
    for (const name of ['Invoices', 'Patients']) {
        const [head, row] = cloud.sheets[name].rows;
        const at = h => row[head.indexOf(h)];
        assert.deepEqual([at('Payment Mode'), at('Advance Payment'), at('Balance Remaining')], ['Cash', 500, 1500], name);
    }
    assert.deepEqual(await view(cloud.device()), [2000, 500, 1500, 'Cash']);
});

test('new Code.gs upgrades an old sheet by itself on the first save', async () => {
    const cloud = new FakeCloud({ legacy: true });
    await cloud.device().completePatientTreatment(bill());
    cloud.legacy = false;
    await cloud.device().completePatientTreatment(bill({
        visitId: 'VIS-2', invoiceNo: 'INV-20261215-2222', fullName: 'Binu Raj', phone: '9447000002', opNumber: 'OP-2612-1002',
        advancePayment: 700, balanceRemaining: 1300
    }));
    const d = cloud.device();
    assert.deepEqual(await view(d), [2000, 500, 1500, 'Cash']);
    assert.deepEqual(await view(d, 'INV-20261215-2222'), [2000, 700, 1300, 'Cash']);
    assert.ok(cloud.sheets.Invoices.rows.slice(1).every(r => !String(r).includes('Advance:')));
});

test('real patients are not hidden by the demo-record filter', () => {
    const C = new FakeCloud({ legacy: true }).device();
    assert.equal(C.isDummyPatient('Rajesh Kumar', '9447000003', ''), false);
    assert.equal(C.isDummyPatient('Anil', '9876543210', ''), false);
    assert.equal(C.isDummyPatient('Rajesh Kumar', '9876543210', ''), true);
    assert.equal(C.isDummyPatient('Test Patient', '1', ''), true);
});

test('payment tag round-trips and leaves ordinary modes alone', () => {
    const C = new FakeCloud({ legacy: true }).device();
    assert.equal(C.addPaymentTag('Cash', 0, 0), 'Cash');
    const tag = C.addPaymentTag('UPI / Online', 10.5, 89.5);
    assert.equal(C.addPaymentTag(tag, 10.5, 89.5), tag);
    assert.deepEqual({ ...C.splitPaymentTag(tag) }, { mode: 'UPI / Online', tagged: true, advance: 10.5, balance: 89.5 });
    assert.equal(C.splitPaymentTag('Cheque (SBI)').mode, 'Cheque (SBI)');
});

test('new Code.gs: a second invoice for the same patient keeps the first visit intact', async () => {
    const cloud = new FakeCloud({ legacy: false });
    const a = cloud.device();
    await a.completePatientTreatment(bill({ visitStatus: 'Completed' }));
    await a.saveInvoiceOnlineAndLocal(bill({
        visitId: '', invoiceNo: 'INV-20261220-3333', date: '2026-12-20', timestamp: '2026-12-20 11:00:00', treatment: 'SCALING',
        treatmentCharge: 1000, treatmentRate: 1000, totalAmount: 1000, advancePayment: 400, balanceRemaining: 600
    }));
    const b = cloud.device();
    assert.deepEqual(await view(b), [2000, 500, 1500, 'Cash']);
    assert.deepEqual(await view(b, 'INV-20261220-3333'), [1000, 400, 600, 'Cash']);
});

test('new Code.gs: staff intake row is filled in by the doctor, not duplicated', async () => {
    const cloud = new FakeCloud({ legacy: false });
    cloud.post(bill({ action: 'patientRegistration', staffIntakeOnly: true, visitStatus: 'Pending', invoiceNo: '', totalAmount: 0, treatmentCharge: 0, advancePayment: 0, balanceRemaining: 0 }));
    await cloud.device().completePatientTreatment(bill());
    assert.equal(cloud.sheets.Patients.rows.length, 2);
    assert.deepEqual(await view(cloud.device()), [2000, 500, 1500, 'Cash']);
});

for (const legacy of [true, false]) {
    test(`${legacy ? 'old deployed backend' : 'new Code.gs'}: patients sharing an old repeated invoice number stay separate`, async () => {
        const cloud = new FakeCloud({ legacy });
        const no = 'INV-20261215-0002';
        const people = [['Asha Menon', '9447000001', 500], ['Binu Raj', '9447000002', 700], ['Celin Paul', '9447000002', 900]];
        people.forEach(([fullName, phone, adv], i) => cloud.post(bill({
            action: 'completePatientTreatment', visitId: `VIS-${i}`, opNumber: `OP-2612-100${i}`, invoiceNo: no, fullName, phone,
            advancePayment: adv, balanceRemaining: 2000 - adv, paymentMode: `Cash (Advance: ${adv}.00, Balance: ${2000 - adv}.00)`
        })));
        assert.equal(cloud.sheets.Invoices.rows.length, 4);
        const d = cloud.device();
        const check = snap => {
            assert.equal(snap.invoices.length, 3);
            people.forEach(([name, , adv]) => {
                const inv = snap.invoices.find(i => i.fullName === name);
                assert.deepEqual([inv.advancePayment, inv.balanceRemaining], [adv, 2000 - adv]);
                const pat = snap.patients.find(p => p.fullName === name);
                assert.equal(pat.invoices.length, 1);
                assert.equal(pat.visits[0].advancePayment, adv);
            });
        };
        check(await d.syncAllFromCloud({ force: true }));
        check(d.getCachedSnapshot());
    });
}

test('invoice number suffix matches the app (same values in advance_balance_sync_test.dart)', () => {
    const C = new FakeCloud({ legacy: true }).device();
    assert.equal(C.distinctInvoiceNo('INV-20261215-0002', 'Asha  Menon', '+91 9447000001'), 'INV-20261215-0002-5676');
    assert.equal(C.distinctInvoiceNo('INV-20261215-1234', 'Asha Menon', '9447000001'), 'INV-20261215-1234');
    assert.match(C.newInvoiceNo('2026-12-15'), /^INV-20261215-[1-9]\d{3}$/);
});

test('Delete All accepts only the private password once one is set', () => {
    const cloud = new FakeCloud({ legacy: false });
    const wipe = password => cloud.post({ action: 'forceDeleteAll', password }).status;
    cloud.scriptProperties.DELETE_PASSWORD = 'private-one';
    cloud.sheets.Invoices.appendRow(['INV-1']);
    const codePassword = /ADMIN_PASSWORD = "([^"]+)"/.exec(require('fs').readFileSync(require('path').join(__dirname, '..', 'Code.gs'), 'utf8'))[1];
    assert.equal(wipe(codePassword), 'error');
    assert.equal(wipe(''), 'error');
    assert.equal(cloud.sheets.Invoices.rows.length, 2);
    assert.equal(wipe('private-one'), 'success');
    assert.equal(cloud.sheets.Invoices.rows.length, 1);
});
