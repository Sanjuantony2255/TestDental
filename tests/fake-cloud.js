// In-memory Google Sheet + Apps Script used by the tests. No network, no real patient data.
const fs = require('fs');
const path = require('path');
const vm = require('vm');
const root = path.join(__dirname, '..');

class FakeSheet {
    constructor(name, rows = []) { this.name = name; this.rows = rows; this.maxColumns = 26; }
    getName() { return this.name; }
    getSheetId() { return this.name; }
    getLastRow() { return this.rows.length; }
    getLastColumn() { return Math.max(0, ...this.rows.map(r => r.length)); }
    getMaxRows() { return Math.max(1000, this.rows.length); }
    getMaxColumns() { return Math.max(this.maxColumns, this.getLastColumn()); }
    insertColumnsAfter(col, count) { this.maxColumns = this.getMaxColumns() + count; }
    deleteRows(from, count) { this.rows.splice(from - 1, count); }
    insertRowBefore(row) { this.rows.splice(row - 1, 0, []); }
    setFrozenRows() {}
    appendRow(r) { this.rows.push(r.map(coerce)); }
    getDataRange() { return this.getRange(1, 1, Math.max(1, this.getLastRow()), Math.max(1, this.getLastColumn())); }
    getRange(row, col, nr = 1, nc = 1) {
        const sheet = this;
        // Like Apps Script, which only lets appendRow widen a sheet by itself.
        if (col + nc - 1 > this.getMaxColumns()) throw new Error('The coordinates of the range are outside the dimensions of the sheet.');
        const cell = (r, c) => { const v = (sheet.rows[r] || [])[c]; return v === undefined ? '' : v; };
        const put = (r, c, v) => {
            while (sheet.rows.length <= r) sheet.rows.push([]);
            while (sheet.rows[r].length <= c) sheet.rows[r].push('');
            sheet.rows[r][c] = coerce(v);
        };
        const range = {
            getValues: () => Array.from({ length: nr }, (_, i) => Array.from({ length: nc }, (_, j) => cell(row - 1 + i, col - 1 + j))),
            getValue: () => cell(row - 1, col - 1),
            setValue: v => { put(row - 1, col - 1, v); return range; },
            setValues: vs => { vs.forEach((r, i) => r.forEach((v, j) => put(row - 1 + i, col - 1 + j, v))); return range; },
            clearContent: () => { sheet.rows.forEach((r, i) => { if (i >= row - 1 && i < row - 1 + nr) r.splice(col - 1, nc); }); return range; },
            setFontWeight: () => range, setBackground: () => range, setFontColor: () => range
        };
        return range;
    }
}
// Like Sheets: "500.00" becomes a number, a leading apostrophe forces text.
function coerce(v) {
    if (typeof v !== 'string') return v;
    if (v.startsWith("'")) return v.slice(1);
    return /^-?\d+(\.\d+)?$/.test(v) ? Number(v) : v;
}

const LEGACY_INVOICES = ['Invoice No', 'Date & Time', 'Patient Name', 'Phone', 'Doctor Consulted', 'Consultation Charge', 'X-Ray Charge',
    'Pharmacy Charge', 'Total Amount', 'Payment Mode', 'Google Drive URL', 'OP Number', 'Treatment', 'Treatment Charge', 'Treatment Nos',
    'Treatment Rate', 'Custom Charges', 'Address'];
const LEGACY_PATIENTS = ['OP Number', 'Timestamp', 'Full Name', 'Phone', 'Email', 'DOB', 'Gender', 'Medical History', 'Disease History',
    'Last Visit Date', 'Doctor Consulted', 'Consultation Charge', 'X-Ray Charge', 'Pharmacy Charge', 'Total Amount', 'Payment Mode',
    'Invoice No', 'Google Drive Invoice URL'];

const FIELD = {
    'Invoice No': 'invoiceNo', 'Date & Time': 'timestamp', 'Timestamp': 'timestamp', 'Patient Name': 'fullName', 'Full Name': 'fullName',
    'Phone': 'phone', 'Doctor Consulted': 'doctorConsulted', 'Consultation Charge': 'consultationCharge', 'X-Ray Charge': 'xrayCharge',
    'Pharmacy Charge': 'pharmacyCharge', 'Total Amount': 'totalAmount', 'Payment Mode': 'paymentMode', 'OP Number': 'opNumber',
    'Treatment': 'treatment', 'Treatment Charge': 'treatmentCharge', 'Treatment Nos': 'treatmentNos', 'Treatment Rate': 'treatmentRate',
    'Address': 'address', 'Email': 'email', 'DOB': 'dob', 'Gender': 'gender', 'Medical History': 'medicalHistory',
    'Disease History': 'diseaseHistory', 'Last Visit Date': 'lastVisitDate'
};

class FakeCloud {
    constructor({ legacy }) {
        this.legacy = legacy;
        this.offline = false;
        this.posts = [];
        this.scriptProperties = {};
        this.sheets = { Patients: new FakeSheet('Patients', [[...LEGACY_PATIENTS]]), Invoices: new FakeSheet('Invoices', [[...LEGACY_INVOICES]]) };
        this.deploy();
    }
    // Loads the repository's Code.gs, as if it had just been redeployed.
    deploy() {
        const ss = {
            getSheetByName: n => this.sheets[n] || null,
            getSheets: () => Object.values(this.sheets),
            insertSheet: n => (this.sheets[n] = new FakeSheet(n))
        };
        const file = { getUrl: () => 'https://drive.test/f', getId: () => 'f', setSharing() {}, getDownloadUrl: () => '' };
        const folder = { createFile: () => file, getFoldersByName: () => ({ hasNext: () => false }), createFolder: () => folder, getFilesByName: () => ({ hasNext: () => false }) };
        this.gas = vm.createContext({
            console, Logger: { log() {} },
            SpreadsheetApp: { openById: () => ss, getActiveSpreadsheet: () => ss, flush() {} },
            LockService: { getScriptLock: () => ({ waitLock() {}, releaseLock() {} }) },
            Session: { getScriptTimeZone: () => 'Asia/Kolkata', getEffectiveUser: () => ({ getEmail: () => '' }) },
            PropertiesService: { getScriptProperties: () => ({ getProperty: k => this.scriptProperties[k] ?? null }) },
            Utilities: {
                formatDate: (d, tz, f) => f.replace('yyyy', d.getFullYear()).replace('yy', String(d.getFullYear()).slice(2))
                    .replace('MM', String(d.getMonth() + 1).padStart(2, '0')).replace('dd', String(d.getDate()).padStart(2, '0'))
                    .replace('HH', '10').replace('mm', '00').replace('ss', '00'),
                newBlob: () => ({ getAs: () => ({ setName() { return this; } }), setName() { return this; } })
            },
            ContentService: { MimeType: { JSON: 'json' }, createTextOutput: t => ({ text: t, setMimeType() { return this; } }) },
            DriveApp: { getFoldersByName: () => ({ hasNext: () => false }), createFolder: () => folder, Access: {}, Permission: {} },
            HtmlService: { createHtmlOutput: () => ({ getAs: () => ({ setName() { return this; } }) }) },
            CalendarApp: { getCalendarById: () => null, getDefaultCalendar: () => null }, MailApp: { sendEmail() {} }
        });
        vm.runInContext(fs.readFileSync(path.join(root, 'Code.gs'), 'utf8'), this.gas);
    }
    post(body) {
        this.posts.push(body);
        if (!this.legacy) return JSON.parse(this.gas.doPost({ postData: { contents: JSON.stringify(body) }, parameter: {} }).text);
        // The live deployment: every billing action appends rows and drops unknown fields.
        if (/Appointment$|^updateAppointmentStatus$/.test(body.action || '')) return { status: 'error', message: 'unsupported' };
        for (const n of ['Patients', 'Invoices']) {
            if (n === 'Invoices' && !(Number(body.totalAmount) > 0)) continue;
            this.sheets[n].appendRow(this.sheets[n].rows[0].map(h =>
                h === 'Custom Charges' ? JSON.stringify(body.customCharges || []) : String(body[FIELD[h]] ?? '')));
        }
        const { advancePayment, balanceRemaining, ...invoice } = body;
        return { status: 'success', message: 'Record saved successfully!', invoice };
    }
    get(url) {
        const u = new URL(url);
        if (u.hostname === 'docs.google.com') {
            const sh = this.sheets[u.searchParams.get('sheet')];
            const csv = (sh ? sh.rows : []).map(r => r.map(c => `"${String(c).replace(/"/g, '""')}"`).join(',')).join('\n');
            return { text: csv };
        }
        if (this.legacy && u.searchParams.get('action') === 'getVersion') return { text: '{"status":"error","message":"Invalid action parameter"}' };
        return { text: this.gas.doGet({ parameter: Object.fromEntries(u.searchParams) }).text };
    }
    fetch() {
        return async (url, opts = {}) => {
            if (this.offline) throw new Error('offline');
            const text = opts.method === 'POST' ? JSON.stringify(this.post(JSON.parse(opts.body))) : this.get(url).text;
            return { ok: true, status: 200, text: async () => text, json: async () => JSON.parse(text) };
        };
    }
    // A separate browser with its own empty localStorage.
    device() {
        const store = new Map();
        const ctx = vm.createContext({
            console, setTimeout, clearTimeout, AbortController, URL, fetch: this.fetch(),
            localStorage: { getItem: k => store.get(k) ?? null, setItem: (k, v) => store.set(k, v), removeItem: k => store.delete(k) }
        });
        ctx.window = ctx;
        vm.runInContext(fs.readFileSync(path.join(root, 'clinic-core.js'), 'utf8'), ctx);
        return ctx.ClinicCore;
    }
}
module.exports = { FakeCloud, FakeSheet };
