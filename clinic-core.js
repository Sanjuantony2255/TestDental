/**
 * Manjaly Multi Speciality Dental Care
 * Shared Cloud Sync, Offline Storage & Invoice Engine (Mirrors Flutter App)
 */
(function (global) {
    'use strict';

    const SCRIPT_URL = 'https://script.google.com/macros/s/AKfycbyC1zFwfNFa8w-wLJGdEE9ladkNL2rZk-gIfx68CX76upxyQrI1Lar8Tb6BGEvLX4q0/exec';
    const SPREADSHEET_ID = '1MuzymftW2wzDV5C-ljLKXHo_NyqK6Xxp-PlI7pqbhls';
    const PATIENTS_CSV_URL = `https://docs.google.com/spreadsheets/d/${SPREADSHEET_ID}/gviz/tq?tqx=out:csv&headers=1&sheet=Patients`;
    const APPOINTMENTS_CSV_URL = `https://docs.google.com/spreadsheets/d/${SPREADSHEET_ID}/gviz/tq?tqx=out:csv&headers=1&sheet=Appointments`;
    const INVOICES_CSV_URL = `https://docs.google.com/spreadsheets/d/${SPREADSHEET_ID}/gviz/tq?tqx=out:csv&headers=1&sheet=Invoices`;

    const STORAGE_KEYS = {
        patients: 'dental_cached_patients',
        invoices: 'dental_cached_invoices',
        appointments: 'dental_cached_appointments',
        pendingSync: 'dental_pending_sync',
        visitStatusOverrides: 'dental_visit_status_overrides',
        pendingIntakes: 'dental_pending_intake_visits',
        appointmentDateOverrides: 'dental_appointment_date_overrides',
        paymentDetailsOverrides: 'dental_payment_details_overrides'
    };

    const CLINIC_TREATMENTS = [
        'SELECT ANY OPTION / OTHER',
        'GENERAL CONSULTATION / CHECKUP',
        'POST & CORE', 'CROWN METAL', 'CROWN PFM', 'CROWN PFZ', 'EMAX CROWN, VENEER, INLAY',
        'CROWN REMOVAL', 'ACRYLIC PARTIAL DENTURE', 'FLEXIBLE PARTIAL DENTURE', 'COMPLETE DENTURE',
        'FLEXIBLE', 'BPS', 'SS CROWNS', 'SCALING', 'GINGIVECTOMY', 'SUBGINGIVAL SCALING/ CURETTAGE',
        'GRAFT', 'DEPIGMENTATION', 'PERIODONTAL FLAP', 'SPLINTING', 'LASER', 'PULPOTOMY/ PULPECTOMY',
        'PIT & FISSURE SEALANTS', 'FLUORIDE APPPLICATIONS', 'SPACE MAINTAINERS', 'PREFORMED ZIRCONIA',
        'BLEACHING', 'DENTAL IMPLANTS', 'REGISTRATION', 'CONSULTATION', 'SPECIALIST CONSULTATION',
        'DENTAL RADIOGRAPHS', 'GLASS IONOMER', 'AMALGAM', 'COMPOSITE', 'RCT', 'RE RCT',
        'MICROSCOPE RCT', 'APICECTOMY', 'MTA', 'DECIDUOUS TOOTH EXTRACTION', 'NORMAL EXTRACTION',
        'DIFFICULT EXTRACTION', '3RD MOLAR', 'CANINE IMPACTION', 'INCISION AND DRAINAGE',
        'VESTIBULOPLASTY', 'ALVEOLOPLASTY', 'OPERCULECTOMY', 'FIXED ORTHODONTICS PREADJUSTED',
        'FIXED ORTHODONTICS PREADJUSTED- TOOTH COLORED', 'FIXED- SELF LIGATING',
        'HAWLEYS APPLIANCE- ACTIVE', 'RETENTION APPLIANCE- PASSIVE', 'FIXED LINGUAL RETAINERS',
        'VACCUFORM RETAINERS-', 'ORAL SCREEN', 'MYO FUNCTIONAL FIXED', 'MYOFUNCTIONAL REMOVABLE',
        'CLEAR ALIGNERS'
    ];

    const TREATMENT_SUGGESTED_FEES = {
        'POST & CORE': 1500,
        'CROWN METAL': 1500,
        'CROWN PFM': 3000,
        'CROWN PFZ': 5500,
        'EMAX CROWN, VENEER, INLAY': 7500,
        'CROWN REMOVAL': 500,
        'ACRYLIC PARTIAL DENTURE': 2000,
        'FLEXIBLE PARTIAL DENTURE': 7000,
        'COMPLETE DENTURE': 15000,
        'FLEXIBLE': 7500,
        'BPS': 25000,
        'SS CROWNS': 1800,
        'SCALING': 1000,
        'GINGIVECTOMY': 1500,
        'SUBGINGIVAL SCALING/ CURETTAGE': 1500,
        'GRAFT': 5000,
        'DEPIGMENTATION': 3000,
        'PERIODONTAL FLAP': 4000,
        'SPLINTING': 1500,
        'LASER': 2000,
        'PULPOTOMY/ PULPECTOMY': 1500,
        'PIT & FISSURE SEALANTS': 600,
        'FLUORIDE APPPLICATIONS': 800,
        'SPACE MAINTAINERS': 2500,
        'PREFORMED ZIRCONIA': 3500,
        'BLEACHING': 5000,
        'DENTAL IMPLANTS': 25000,
        'REGISTRATION': 100,
        'CONSULTATION': 300,
        'SPECIALIST CONSULTATION': 500,
        'DENTAL RADIOGRAPHS': 250,
        'GLASS IONOMER': 600,
        'AMALGAM': 600,
        'COMPOSITE': 800,
        'RCT': 2500,
        'RE RCT': 3500,
        'MICROSCOPE RCT': 4500,
        'APICECTOMY': 3500,
        'MTA': 1200,
        'DECIDUOUS TOOTH EXTRACTION': 300,
        'NORMAL EXTRACTION': 500,
        'DIFFICULT EXTRACTION': 1500,
        '3RD MOLAR': 3500,
        'CANINE IMPACTION': 4000,
        'INCISION AND DRAINAGE': 800,
        'VESTIBULOPLASTY': 3000,
        'ALVEOLOPLASTY': 2000,
        'OPERCULECTOMY': 1000,
        'FIXED ORTHODONTICS PREADJUSTED': 25000,
        'FIXED ORTHODONTICS PREADJUSTED- TOOTH COLORED': 30000,
        'FIXED- SELF LIGATING': 40000,
        'HAWLEYS APPLIANCE- ACTIVE': 3500,
        'RETENTION APPLIANCE- PASSIVE': 2500,
        'FIXED LINGUAL RETAINERS': 3000,
        'VACCUFORM RETAINERS-': 2500,
        'ORAL SCREEN': 2000,
        'MYO FUNCTIONAL FIXED': 8000,
        'MYOFUNCTIONAL REMOVABLE': 6000,
        'CLEAR ALIGNERS': 35000
    };

    // --- Basic Helpers ---
    function escapeHtml(text) {
        if (text === null || text === undefined) return '';
        const map = { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#039;' };
        return String(text).replace(/[&<>"']/g, m => map[m]);
    }

    function digitsOnly(str) {
        return (str || '').toString().replace(/\D/g, '');
    }

    const PHONE_ERROR = 'Enter a valid 10-digit mobile number starting with 6, 7, 8 or 9.';

    /**
     * The number to store, or '' when it is not a valid phone number. Accepts +91, 91 or 0 in front of an Indian mobile
     * number, and other countries only with + or 00. Must match ApiService.normalizePhone in the app.
     */
    function normalizePhone(raw) {
        const s = String(raw || '').trim().replace(/^'/, '');
        if (!s || /[^\d+\s().-]/.test(s) || s.lastIndexOf('+') > 0) return '';
        let d = digitsOnly(s);
        const international = s.startsWith('+') || d.startsWith('00');
        if (d.startsWith('00')) d = d.slice(2);
        if (international && !d.startsWith('91')) return /^[1-9]\d{7,14}$/.test(d) ? `+${d}` : '';
        if (d.length === 12 && d.startsWith('91')) d = d.slice(2);
        else if (d.length === 11 && d.startsWith('0')) d = d.slice(1);
        return /^[6-9]\d{9}$/.test(d) && !/^(\d)\1{9}$/.test(d) ? d : '';
    }

    /** Shows the phone error under the box as soon as a wrong number is left there, and clears it once corrected. */
    function attachPhoneValidation(input) {
        if (!input) return;
        input.setAttribute('inputmode', 'tel');
        input.setAttribute('maxlength', '18');
        const hint = document.createElement('small');
        hint.className = 'phone-error';
        hint.setAttribute('role', 'alert');
        hint.style.cssText = 'display:none;color:#b91c1c;font-weight:600;margin-top:4px;';
        if (input.parentNode && input.parentNode.appendChild) input.parentNode.appendChild(hint);
        const show = on => {
            hint.textContent = on ? PHONE_ERROR : '';
            hint.style.display = on ? 'block' : 'none';
            input.setAttribute('aria-invalid', on ? 'true' : 'false');
        };
        input.addEventListener('blur', () => show(Boolean(input.value.trim()) && !normalizePhone(input.value)));
        input.addEventListener('input', () => {
            const cleaned = input.value.replace(/[^\d+\s().-]/g, '');
            if (cleaned !== input.value) input.value = cleaned;
            if (!input.value.trim() || normalizePhone(input.value)) show(false);
        });
    }

    function last10Digits(str) {
        const d = digitsOnly(str);
        return d.length >= 10 ? d.slice(-10) : d;
    }

    function parseNum(val) {
        if (val === null || val === undefined || val === '') return 0;
        if (typeof val === 'number') return isFinite(val) ? val : 0;
        const cleaned = String(val).replace(/[^0-9.\-]/g, '');
        const n = parseFloat(cleaned);
        return isFinite(n) ? n : 0;
    }

    function roundMoney(val) {
        const n = parseNum(val);
        return Math.round((n + Number.EPSILON) * 100) / 100;
    }

    // --- Payment tag ---
    // Older Apps Script deployments have no "Advance Payment" / "Balance Remaining" columns and silently drop
    // those fields, but they do store Payment Mode. Every invoice upload therefore also carries the two amounts
    // inside Payment Mode, e.g. "Cash (Advance: 500.00, Balance: 1500.00)", and every read strips it back out.
    const PAYMENT_TAG_RE = /\s*\(Advance:\s*([\d.]+),\s*Balance:\s*([\d.]+)\)\s*$/i;

    function splitPaymentTag(mode) {
        const raw = String(mode || '').trim();
        const m = raw.match(PAYMENT_TAG_RE);
        if (!m) return { mode: raw, tagged: false, advance: 0, balance: 0 };
        return {
            mode: raw.replace(PAYMENT_TAG_RE, '').trim() || 'Cash',
            tagged: true,
            advance: roundMoney(m[1]),
            balance: roundMoney(m[2])
        };
    }

    function addPaymentTag(mode, advance, balance) {
        const base = splitPaymentTag(mode).mode || 'Cash';
        const a = roundMoney(Math.max(0, parseNum(advance)));
        const b = roundMoney(Math.max(0, parseNum(balance)));
        return (a > 0 || b > 0) ? `${base} (Advance: ${a.toFixed(2)}, Balance: ${b.toFixed(2)})` : base;
    }

    function hasPayInfo(rec) {
        return Boolean(rec && (parseNum(rec.advancePayment) > 0 || parseNum(rec.balanceRemaining) > 0 ||
            String(rec.paymentMode || '').toLowerCase().includes('pending')));
    }

    // Recursively restores advance/balance from the payment tag on any record inside a server response.
    function decodePaymentTags(node) {
        if (Array.isArray(node)) {
            node.forEach(decodePaymentTags);
        } else if (node && typeof node === 'object') {
            if (typeof node.paymentMode === 'string') {
                const t = splitPaymentTag(node.paymentMode);
                if (t.tagged) {
                    node.paymentMode = t.mode;
                    if (parseNum(node.advancePayment) <= 0 && parseNum(node.balanceRemaining) <= 0) {
                        node.advancePayment = t.advance;
                        node.balanceRemaining = t.balance;
                    }
                }
            }
            Object.keys(node).forEach(k => {
                if (node[k] && typeof node[k] === 'object') decodePaymentTags(node[k]);
            });
        }
        return node;
    }

    function toUploadPayload(payload) {
        if (!payload || payload.paymentMode === undefined) return payload;
        return { ...payload, paymentMode: addPaymentTag(payload.paymentMode, payload.advancePayment, payload.balanceRemaining) };
    }

    function cleanDoctor(name) {
        if (!name) return '';
        const t = String(name).trim();
        if (t.toLowerCase().includes('consulting specialist')) return '';
        return t;
    }

    function cleanBillNo(id) {
        if (!id) return '1';
        const s = String(id).trim().replace(/^INV-/i, '');
        return s || String(id).trim();
    }

    function cleanInvKey(id) {
        return String(id || '').trim().toLowerCase().replace(/^inv-/i, '');
    }

    // Earlier versions of the Doctor page gave every invoice a number from a counter that restarted on each page
    // load (INV-20261215-0002), so different patients share numbers. Real numbers are 1000-9999 and never start
    // with 0. A suffix derived from the patient separates them, identically on the website and in the app.
    function distinctInvoiceNo(invoiceNo, name, phone) {
        const raw = String(invoiceNo || '').trim();
        const n = String(name || '').trim().toLowerCase().replace(/\s+/g, ' ');
        if (!n || !/^INV-\d{8}-0\d{3}$/i.test(raw)) return raw;
        const seed = `${n}|${last10Digits(phone)}`;
        let h = 0;
        for (let i = 0; i < seed.length; i++) h = (h * 31 + seed.charCodeAt(i)) % 1000003;
        return `${raw}-${1000 + (h % 9000)}`;
    }

    function newInvoiceNo(dateYmd) {
        const prefix = `INV-${(dateYmd || localDateYmd()).replace(/-/g, '')}-`;
        const used = new Set(readJsonStorage(STORAGE_KEYS.invoices, []).map(i => cleanInvKey(i.invoiceNo || i.id)));
        let no = '';
        for (let i = 0; i < 200; i++) {
            no = prefix + Math.floor(1000 + Math.random() * 9000);
            if (!used.has(cleanInvKey(no))) break;
        }
        return no;
    }

    function localDateYmd(dateObj) {
        const d = dateObj instanceof Date ? dateObj : new Date();
        const y = d.getFullYear();
        const m = String(d.getMonth() + 1).padStart(2, '0');
        const day = String(d.getDate()).padStart(2, '0');
        return `${y}-${m}-${day}`;
    }

    function localTimestampStr(dateObj) {
        const d = dateObj instanceof Date ? dateObj : new Date();
        const pad = n => String(n).padStart(2, '0');
        return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())} ${pad(d.getHours())}:${pad(d.getMinutes())}:${pad(d.getSeconds())}`;
    }

    function normalizeYmd(val) {
        if (!val) return '';
        if (val instanceof Date && !isNaN(val.getTime())) {
            return localDateYmd(val);
        }
        const s = String(val).trim();
        if (!s) return '';

        // ISO timestamp with explicit Z or timezone offset: convert to local calendar date
        if (/^\d{4}-\d{2}-\d{2}[T ]\d{2}:\d{2}.*(Z|[+-]\d{2}:?\d{2})$/i.test(s)) {
            const isoParsed = new Date(s);
            if (!isNaN(isoParsed.getTime())) {
                return localDateYmd(isoParsed);
            }
        }

        // YYYY-MM-DD or YYYY/MM/DD at start
        let m = s.match(/^(\d{4})[-/](\d{1,2})[-/](\d{1,2})/);
        if (m) {
            const mm = parseInt(m[2], 10);
            const dd = parseInt(m[3], 10);
            if (mm >= 1 && mm <= 12 && dd >= 1 && dd <= 31) {
                return `${m[1]}-${String(mm).padStart(2, '0')}-${String(dd).padStart(2, '0')}`;
            }
        }

        // DD/MM/YYYY or MM/DD/YYYY (supports both Indian DMY and US Sheet CSV MDY)
        m = s.match(/^(\d{1,2})[-/](\d{1,2})[-/](\d{4})/);
        if (m) {
            const p1 = parseInt(m[1], 10);
            const p2 = parseInt(m[2], 10);
            let day = p1;
            let month = p2;
            if (p2 > 12 && p1 >= 1 && p1 <= 12) {
                month = p1;
                day = p2;
            } else if (p1 > 12 && p2 >= 1 && p2 <= 12) {
                day = p1;
                month = p2;
            }
            if (month >= 1 && month <= 12 && day >= 1 && day <= 31) {
                return `${m[3]}-${String(month).padStart(2, '0')}-${String(day).padStart(2, '0')}`;
            }
        }

        const parsed = new Date(s);
        if (!isNaN(parsed.getTime())) {
            return localDateYmd(parsed);
        }
        return '';
    }

    function formatDisplayDate(d) {
        if (!d) {
            const now = new Date();
            return `${String(now.getDate()).padStart(2, '0')}/${String(now.getMonth() + 1).padStart(2, '0')}/${now.getFullYear()}`;
        }
        const ymd = normalizeYmd(d);
        if (ymd) {
            const p = ymd.split('-');
            if (p.length === 3) return `${p[2]}/${p[1]}/${p[0]}`;
        }
        return String(d).trim();
    }

    function sortableDateTimeKey(val) {
        const s = String(val || '').trim();
        if (!s) return '';
        const ymd = normalizeYmd(s);
        if (!ymd) return s;
        const tMatch = s.match(/(\d{1,2}):(\d{2})(?::(\d{2}))?/);
        if (tMatch) {
            let hh = parseInt(tMatch[1], 10) || 0;
            const mm = tMatch[2].padStart(2, '0');
            const ss = (tMatch[3] || '00').padStart(2, '0');
            if (/pm/i.test(s) && hh < 12) hh += 12;
            if (/am/i.test(s) && hh === 12) hh = 0;
            return `${ymd} ${String(hh).padStart(2, '0')}:${mm}:${ss}`;
        }
        return `${ymd} 00:00:00`;
    }

    function extractAgeFromDob(dobVal, ageVal) {
        const numAge = parseInt(ageVal, 10);
        if (!isNaN(numAge) && numAge >= 1 && numAge <= 125) return String(numAge);
        const s = String(dobVal || '').trim();
        if (!s) return '';
        const yrsMatch = s.match(/^(\d{1,3})\s*(?:yrs?|years?)?$/i);
        if (yrsMatch) {
            const n = parseInt(yrsMatch[1], 10);
            if (n >= 1 && n <= 125) return String(n);
        }
        const ymd = normalizeYmd(s);
        if (ymd) {
            const parts = ymd.split('-');
            const birth = new Date(parseInt(parts[0], 10), parseInt(parts[1], 10) - 1, parseInt(parts[2], 10));
            const today = new Date();
            let age = today.getFullYear() - birth.getFullYear();
            const m = today.getMonth() - birth.getMonth();
            if (m < 0 || (m === 0 && today.getDate() < birth.getDate())) age--;
            if (age >= 1 && age <= 125) return String(age);
        }
        return '';
    }

    // Only the exact demo records shipped with early builds are hidden. A common name or a phone number
    // on its own must never hide a real patient.
    const DEMO_NAMES = ['rajesh kumar', 'ramesh kumar'];
    const DEMO_PHONES = ['9845012345', '9876543210', '9998887776'];
    const DEMO_INVOICE_IDS = ['INV-2026-001', 'INV-20261013-3604', 'INV-20261013-3503', 'INV-20261013-2386', 'INV-20261014-9713'];
    const DEMO_APPOINTMENT_IDS = ['APT-20261014-4821', 'APT-20261013-2755'];

    function isDemoIdentity(name, phone) {
        const n = String(name || '').trim().toLowerCase();
        return n === 'test patient' || (DEMO_NAMES.includes(n) && DEMO_PHONES.includes(last10Digits(phone)));
    }

    function isDummyPatient(name, phone, id) {
        const p = String(phone || '').trim();
        if (!String(name || '').trim() && !p) return true;
        return isDemoIdentity(name, phone) || p === '133564456156' || String(id || '').trim() === 'PAT-133564456156';
    }

    function isDummyInvoice(id, name, phone) {
        if (!String(name || '').trim() && !String(phone || '').trim()) return true;
        const i = String(id || '').trim();
        return isDemoIdentity(name, phone) || DEMO_INVOICE_IDS.includes(i) || i.includes('DUMMY');
    }

    function isDummyAppointment(id, name, phone) {
        if (!String(name || '').trim() && !String(phone || '').trim()) return true;
        const i = String(id || '').trim();
        return isDemoIdentity(name, phone) || i.includes('20261024-00') || DEMO_APPOINTMENT_IDS.includes(i) || i.includes('DUMMY');
    }

    function parseCustomCharges(raw) {
        if (Array.isArray(raw)) {
            return raw.map(c => ({
                title: String(c.title || c.name || c.description || 'Extra Charge').trim(),
                amount: parseNum(c.amount)
            })).filter(c => c.title || c.amount > 0);
        }
        if (typeof raw === 'string' && raw.trim().startsWith('[')) {
            try {
                const dec = JSON.parse(raw.trim());
                if (Array.isArray(dec)) return parseCustomCharges(dec);
            } catch (_) {}
        }
        return [];
    }

    // --- CSV Helpers ---
    function parseCsv(csvText) {
        const rows = [];
        const text = String(csvText || '');
        let row = [];
        let cell = '';
        let inQuotes = false;

        for (let i = 0; i < text.length; i++) {
            const ch = text[i];
            if (inQuotes) {
                if (ch === '"') {
                    if (i + 1 < text.length && text[i + 1] === '"') {
                        cell += '"';
                        i++;
                    } else {
                        inQuotes = false;
                    }
                } else {
                    cell += ch;
                }
            } else if (ch === '"') {
                inQuotes = true;
            } else if (ch === ',') {
                row.push(cell.trim());
                cell = '';
            } else if (ch === '\r' || ch === '\n') {
                if (ch === '\r' && i + 1 < text.length && text[i + 1] === '\n') i++;
                row.push(cell.trim());
                if (row.some(c => c !== '')) rows.push(row);
                row = [];
                cell = '';
            } else {
                cell += ch;
            }
        }
        if (cell.length > 0 || row.length > 0) {
            row.push(cell.trim());
            if (row.some(c => c !== '')) rows.push(row);
        }
        return rows;
    }

    function findCol(headers, patterns, fallback = -1, excludes = []) {
        const normHeaders = headers.map(h => String(h || '').toLowerCase().trim());
        const normExcludes = excludes.map(ex => ex.toLowerCase());
        for (const p of patterns) {
            const pat = p.toLowerCase();
            for (let i = 0; i < normHeaders.length; i++) {
                const h = normHeaders[i];
                if (!h || normExcludes.some(ex => h.includes(ex))) continue;
                if (pat === 'id' || pat === 'op') {
                    if (h === pat || h.startsWith(pat + ' ') || h.endsWith(' ' + pat) || h.includes(' ' + pat + ' ')) return i;
                } else if (h.includes(pat)) {
                    return i;
                }
            }
        }
        return fallback;
    }

    function safeCell(row, idx) {
        return (idx >= 0 && idx < row.length) ? String(row[idx] || '').trim() : '';
    }

    // --- Local Storage Layer ---
    function readJsonStorage(key, fallback) {
        try {
            const raw = localStorage.getItem(key);
            if (!raw) return fallback;
            const parsed = JSON.parse(raw);
            return parsed !== null && parsed !== undefined ? parsed : fallback;
        } catch (_) {
            return fallback;
        }
    }

    function writeJsonStorage(key, value) {
        try {
            localStorage.setItem(key, JSON.stringify(value));
        } catch (_) {}
    }

    function normalizeOpKey(op) {
        return String(op || '').trim().toLowerCase().replace(/[^a-z0-9]/g, '');
    }

    function samePatientIdentity(a, b) {
        if (!a || !b) return false;
        const aOp = String(a.opNumber || '').trim().toLowerCase();
        const bOp = String(b.opNumber || '').trim().toLowerCase();
        if (aOp && bOp) {
            if (aOp === bOp) return true;
            const aKey = normalizeOpKey(aOp);
            const bKey = normalizeOpKey(bOp);
            if (aKey.length >= 2 && aKey === bKey) return true;
            // Distinct non-empty OP numbers identify distinct patients even if sharing a phone.
            return false;
        }

        const a10 = last10Digits(a.phone);
        const b10 = last10Digits(b.phone);
        const aName = String(a.fullName || a.patientName || a.name || '').trim().toLowerCase().replace(/\s+/g, ' ');
        const bName = String(b.fullName || b.patientName || b.name || '').trim().toLowerCase().replace(/\s+/g, ' ');

        if (a10 && b10 && a10 === b10) {
            if (!aName || !bName || aName === bName) {
                return true;
            }
        }
        if (!a10 && !b10 && aName && bName && aName === bName) {
            return true;
        }
        return false;
    }

    let _autoInvSeq = 1;
    function isPlaceholderInvKey(k) {
        return !k || k === 'sheet' || k === 'inv-sheet';
    }

    function visitStatusPriority(st) {
        const raw = String(st || '').trim().toLowerCase();
        if (raw === 'removed' || raw === 'dismissed' || raw === 'queue removed') return 3;
        if (raw === 'completed') return 2;
        if (raw === 'invoice generated' || raw === 'invoiced') return 1;
        return 0;
    }

    function normalizeInvoiceRecord(rawInv, fallbackPatient) {
        if (!rawInv) return null;
        let inv = rawInv;
        const payTag = splitPaymentTag(rawInv.paymentMode);
        if (payTag.tagged) {
            const hasAmounts = parseNum(rawInv.advancePayment) > 0 || parseNum(rawInv.balanceRemaining) > 0;
            inv = {
                ...rawInv,
                paymentMode: payTag.mode,
                advancePayment: hasAmounts ? rawInv.advancePayment : payTag.advance,
                balanceRemaining: hasAmounts ? rawInv.balanceRemaining : payTag.balance
            };
        }
        const p = fallbackPatient || {};
        const customCharges = parseCustomCharges(inv.customCharges);
        const customSum = roundMoney(customCharges.reduce((s, c) => s + Math.max(0, parseNum(c.amount)), 0));
        const consult = roundMoney(Math.max(0, parseNum(inv.consultationCharge)));
        const xray = roundMoney(Math.max(0, parseNum(inv.xrayCharge)));
        const pharm = roundMoney(Math.max(0, parseNum(inv.pharmacyCharge)));
        let tCharge = roundMoney(Math.max(0, parseNum(inv.treatmentCharge)));
        const otherSum = roundMoney(consult + xray + pharm + customSum);
        const rawTotal = roundMoney(Math.max(0, parseNum(inv.totalAmount)));
        const total = rawTotal > 0 ? rawTotal : roundMoney(otherSum + tCharge);

        if (otherSum >= total) {
            tCharge = 0;
        } else {
            tCharge = roundMoney(total - otherSum);
        }

        const advancePayment = roundMoney(Math.max(0, parseNum(inv.advancePayment ?? inv.advancePaid ?? inv.advance)));
        const rawBal = inv.balanceRemaining ?? inv.balanceDue ?? inv.balance;
        const parsedBal = (rawBal !== undefined && rawBal !== null && rawBal !== '')
            ? roundMoney(Math.max(0, parseNum(rawBal)))
            : NaN;
        const isPendingMode = String(inv.paymentMode || '').toLowerCase().includes('pending');
        let balanceRemaining = 0;
        if (total > 0 && advancePayment >= total) {
            balanceRemaining = 0;
        } else if (advancePayment > 0) {
            const expectedBal = roundMoney(Math.max(0, total - advancePayment));
            balanceRemaining = (!isNaN(parsedBal) && parsedBal > 0 && parsedBal <= total + 0.01)
                ? roundMoney(Math.min(parsedBal, expectedBal))
                : expectedBal;
        } else if (isPendingMode) {
            balanceRemaining = (!isNaN(parsedBal) && parsedBal > 0) ? parsedBal : total;
        } else {
            balanceRemaining = (!isNaN(parsedBal) && parsedBal > 0) ? parsedBal : 0;
        }

        const nos = Math.max(1, parseInt(inv.treatmentNos || inv.nos, 10) || 1);
        const rate = roundMoney(parseNum(inv.treatmentRate || inv.rate) || (nos > 0 && tCharge > 0 ? tCharge / nos : tCharge));
        const rawDate = inv.date || inv.timestamp || p.latestVisit || localDateYmd();
        const dateYmd = normalizeYmd(rawDate) || String(rawDate).split(' ')[0];
        const doc = cleanDoctor(inv.doctorConsulted || inv.doctor || p.doctorConsulted || p.doctor) || 'Dr. Jeswin Jose BDS';
        const rawInvId = distinctInvoiceNo(
            inv.invoiceNo || inv.id,
            inv.fullName || inv.patientName || inv.name || p.fullName || p.name,
            inv.phone || p.phone
        );
        const resolvedInvId = rawInvId || (`INV-${(dateYmd || localDateYmd()).replace(/-/g, '')}-${String(_autoInvSeq++).padStart(4, '0')}`);

        return {
            invoiceNo: resolvedInvId,
            id: resolvedInvId,
            opNumber: String(inv.opNumber || p.opNumber || '').trim(),
            timestamp: String(inv.timestamp || dateYmd || ''),
            date: dateYmd,
            fullName: String(inv.fullName || inv.patientName || inv.name || p.fullName || p.name || '').trim(),
            patientName: String(inv.patientName || inv.fullName || inv.name || p.fullName || p.name || '').trim(),
            phone: String(inv.phone || p.phone || '').trim(),
            address: String(inv.address || inv.email || p.address || p.email || '').trim(),
            email: String(inv.email || inv.address || p.email || p.address || '').trim(),
            dob: String(inv.dob || p.dob || ''),
            age: String(inv.age || p.age || ''),
            doctorConsulted: doc,
            doctor: doc,
            treatment: String(inv.treatment || inv.notes || inv.diseaseHistory || (tCharge > 0 ? p.diseaseHistory : '') || '').trim(),
            treatmentCharge: tCharge,
            treatmentNos: nos,
            treatmentRate: rate,
            consultationCharge: consult,
            xrayCharge: xray,
            pharmacyCharge: pharm,
            customCharges: customCharges,
            totalAmount: total,
            advancePayment: advancePayment,
            balanceRemaining: balanceRemaining,
            paymentMode: String(inv.paymentMode || 'Cash').trim() || 'Cash',
            notes: String(inv.notes || '').trim(),
            driveFileUrl: String(inv.driveFileUrl || '').trim(),
            driveDownloadUrl: String(inv.driveDownloadUrl || '').trim()
        };
    }

    function upsertLocalInvoice(invoiceRecord) {
        const norm = normalizeInvoiceRecord(invoiceRecord);
        if (!norm || isDummyInvoice(norm.invoiceNo, norm.fullName, norm.phone)) return norm;

        const invList = readJsonStorage(STORAGE_KEYS.invoices, []);
        const key = cleanInvKey(norm.invoiceNo);
        const idx = invList.findIndex(i => cleanInvKey(i.invoiceNo || i.id) === key);
        if (idx >= 0) {
            const old = invList[idx];
            invList[idx] = normalizeInvoiceRecord({
                ...old,
                ...norm,
                opNumber: norm.opNumber || old.opNumber || '',
                address: norm.address || old.address || '',
                treatment: norm.treatment || old.treatment || '',
                driveFileUrl: norm.driveFileUrl || old.driveFileUrl || ''
            });
        } else {
            invList.unshift(norm);
        }
        writeJsonStorage(STORAGE_KEYS.invoices, invList.slice(0, 300));
        savePaymentDetailsOverride(norm);

        // Also update matching patient's invoices & visits
        const patients = readJsonStorage(STORAGE_KEYS.patients, []);
        const pIdx = patients.findIndex(p => samePatientIdentity(p, norm));
        if (pIdx >= 0) {
            const pat = patients[pIdx];
            if (!Array.isArray(pat.invoices)) pat.invoices = [];
            if (!Array.isArray(pat.visits)) pat.visits = [];

            const piIdx = pat.invoices.findIndex(i => cleanInvKey(i.invoiceNo || i.id) === key);
            if (piIdx >= 0) {
                pat.invoices[piIdx] = { ...pat.invoices[piIdx], ...norm };
            } else {
                pat.invoices.unshift(norm);
            }

            const pvIdx = pat.visits.findIndex(v =>
                (norm.visitId && v.visitId && v.visitId === norm.visitId) ||
                (key && cleanInvKey(v.invoiceNo || v.invoiceId) === key)
            );
            const visitPatch = {
                visitId: norm.visitId || (pvIdx >= 0 ? pat.visits[pvIdx].visitId : '') || '',
                visitStatus: norm.visitStatus || (pvIdx >= 0 && pat.visits[pvIdx].visitStatus === 'Completed' ? 'Completed' : 'Invoice Generated'),
                timestamp: norm.timestamp || norm.date,
                date: norm.date,
                fullName: norm.fullName,
                phone: norm.phone,
                opNumber: norm.opNumber || pat.opNumber,
                address: norm.address || pat.address,
                doctorConsulted: norm.doctorConsulted,
                chiefComplaint: norm.chiefComplaint || (pvIdx >= 0 ? pat.visits[pvIdx].chiefComplaint : '') || '',
                diseaseHistory: norm.treatment || pat.diseaseHistory || '',
                treatment: norm.treatment,
                treatmentCharge: norm.treatmentCharge,
                treatmentNos: norm.treatmentNos,
                treatmentRate: norm.treatmentRate,
                consultationCharge: norm.consultationCharge,
                xrayCharge: norm.xrayCharge,
                pharmacyCharge: norm.pharmacyCharge,
                customCharges: norm.customCharges,
                totalAmount: norm.totalAmount,
                advancePayment: norm.advancePayment,
                balanceRemaining: norm.balanceRemaining,
                paymentMode: norm.paymentMode,
                invoiceNo: norm.invoiceNo,
                driveFileUrl: norm.driveFileUrl
            };
            if (pvIdx >= 0) {
                pat.visits[pvIdx] = { ...pat.visits[pvIdx], ...visitPatch };
            } else {
                pat.visits.unshift(visitPatch);
            }
            pat.visitsCount = pat.visits.length;
            pat.totalBilled = pat.visits.reduce((s, v) => s + parseNum(v.totalAmount), 0);
            if (!pat.opNumber && norm.opNumber) pat.opNumber = norm.opNumber;
            patients[pIdx] = pat;
            writeJsonStorage(STORAGE_KEYS.patients, patients.slice(0, 300));
            removePendingIntakeVisit({
                visitId: norm.visitId || (pvIdx >= 0 ? pat.visits[pvIdx].visitId : ''),
                invoiceNo: norm.invoiceNo,
                opNumber: pat.opNumber || norm.opNumber,
                phone: pat.phone || norm.phone,
                fullName: pat.fullName || norm.fullName,
                visitDate: norm.date
            });
        }

        return norm;
    }

    function upsertLocalPatient(patientRecord, invoiceRecord) {
        if (!patientRecord) return null;
        const patients = readJsonStorage(STORAGE_KEYS.patients, []);
        const normInv = invoiceRecord ? normalizeInvoiceRecord(invoiceRecord, patientRecord) : null;
        const invNoStr = normInv ? normInv.invoiceNo : (patientRecord.invoiceNo || '');
        const totAmtNum = parseNum(patientRecord.totalAmount);
        const resolvedStatus = String(
            patientRecord.visitStatus ||
            patientRecord.status ||
            ((!invNoStr && totAmtNum <= 0) ? 'Pending' : 'Completed')
        ).trim();
        const visitEntry = {
            visitId: String(patientRecord.visitId || ('VIS-' + localDateYmd().replace(/-/g, '') + '-' + Math.floor(1000 + Math.random() * 9000))).trim(),
            visitStatus: resolvedStatus,
            timestamp: patientRecord.timestamp || localTimestampStr(),
            date: patientRecord.appointmentDate || patientRecord.date || normalizeYmd(patientRecord.timestamp) || localDateYmd(),
            appointmentDate: normalizeYmd(patientRecord.appointmentDate || patientRecord.date || patientRecord.registrationDate || patientRecord.timestamp) || localDateYmd(),
            fullName: patientRecord.fullName || patientRecord.name || '',
            phone: patientRecord.phone || '',
            address: patientRecord.address || patientRecord.email || '',
            email: patientRecord.email || patientRecord.address || '',
            dob: patientRecord.dob || '',
            age: patientRecord.age || '',
            opNumber: patientRecord.opNumber || (normInv ? normInv.opNumber : '') || '',
            gender: patientRecord.gender || '',
            medicalHistory: patientRecord.medicalHistory || '',
            drugAllergies: patientRecord.drugAllergies || '',
            chiefComplaint: patientRecord.chiefComplaint || '',
            diseaseHistory: patientRecord.diseaseHistory || patientRecord.chiefComplaint || patientRecord.treatment || '',
            treatment: patientRecord.treatment || '',
            treatmentCharge: parseNum(patientRecord.treatmentCharge),
            treatmentNos: parseInt(patientRecord.treatmentNos || 1, 10) || 1,
            treatmentRate: parseNum(patientRecord.treatmentRate),
            customCharges: parseCustomCharges(patientRecord.customCharges),
            lastVisitDate: patientRecord.lastVisitDate || '',
            doctorConsulted: cleanDoctor(patientRecord.doctorConsulted) || 'Dr. Jeswin Jose BDS',
            consultationCharge: parseNum(patientRecord.consultationCharge),
            xrayCharge: parseNum(patientRecord.xrayCharge),
            pharmacyCharge: parseNum(patientRecord.pharmacyCharge),
            totalAmount: totAmtNum,
            advancePayment: parseNum(patientRecord.advancePayment),
            balanceRemaining: parseNum(patientRecord.balanceRemaining),
            paymentMode: patientRecord.paymentMode || 'Cash',
            invoiceNo: invNoStr,
            driveFileUrl: normInv ? normInv.driveFileUrl : (patientRecord.driveFileUrl || '')
        };

        const idx = patients.findIndex(p => samePatientIdentity(p, patientRecord));
        if (idx >= 0) {
            const existing = patients[idx];
            const visits = Array.isArray(existing.visits) ? [...existing.visits] : [];
            const invKey = cleanInvKey(visitEntry.invoiceNo);
            let vIdx = visits.findIndex(v =>
                (visitEntry.visitId && v.visitId && v.visitId === visitEntry.visitId) ||
                (!isPlaceholderInvKey(invKey) && cleanInvKey(v.invoiceNo) === invKey)
            );
            if (vIdx < 0 && resolvedStatus.toLowerCase() !== 'pending') {
                const targetApptYmd = normalizeYmd(visitEntry.appointmentDate || visitEntry.date || visitEntry.timestamp);
                vIdx = visits.findIndex(v => {
                    const st = String(v.visitStatus || v.status || '').toLowerCase().trim();
                    const vInv = cleanInvKey(v.invoiceNo);
                    const vd = normalizeYmd(v.appointmentDate || v.date || v.timestamp);
                    return (!targetApptYmd || !vd || vd === targetApptYmd) &&
                        parseNum(v.totalAmount) <= 0 &&
                        isPlaceholderInvKey(vInv) &&
                        st !== 'completed' &&
                        st !== 'removed';
                });
                if (vIdx < 0) {
                    vIdx = visits.findIndex(v => {
                        const vd = normalizeYmd(v.appointmentDate || v.date || v.timestamp);
                        // Not a different known visit, and not one booked for a later day than this bill.
                        if (patientRecord.visitId && v.visitId) return false;
                        if (targetApptYmd && vd && vd > targetApptYmd) return false;
                        return String(v.visitStatus || v.status || '').toLowerCase().trim() === 'pending' &&
                            parseNum(v.totalAmount) <= 0 &&
                            isPlaceholderInvKey(cleanInvKey(v.invoiceNo));
                    });
                }
            }
            if (vIdx >= 0) {
                const prevV = visits[vIdx];
                visits[vIdx] = {
                    ...prevV,
                    ...visitEntry,
                    visitId: prevV.visitId || visitEntry.visitId,
                    appointmentDate: visitEntry.appointmentDate || prevV.appointmentDate || visitEntry.date
                };
            } else {
                visits.unshift(visitEntry);
            }

            const invoices = Array.isArray(existing.invoices) ? [...existing.invoices] : [];
            if (normInv) {
                const nKey = cleanInvKey(normInv.invoiceNo);
                const iIdx = invoices.findIndex(i => cleanInvKey(i.invoiceNo || i.id) === nKey);
                if (iIdx >= 0) invoices[iIdx] = { ...invoices[iIdx], ...normInv };
                else invoices.unshift(normInv);
            }

            // A bill or quick save can leave profile boxes empty: that must not wipe what is already known.
            const knownProfile = {};
            ['fullName', 'phone', 'address', 'email', 'dob', 'age', 'gender', 'medicalHistory', 'drugAllergies'].forEach(f => {
                if (!String(patientRecord[f] || '').trim() && existing[f]) knownProfile[f] = existing[f];
            });
            patients[idx] = {
                ...existing,
                ...patientRecord,
                ...knownProfile,
                opNumber: existing.opNumber || patientRecord.opNumber || '',
                latestVisit: visitEntry.timestamp,
                visitsCount: visits.length,
                totalBilled: visits.reduce((s, v) => s + parseNum(v.totalAmount), 0),
                visits: visits,
                invoices: invoices
            };
        } else {
            patients.unshift({
                ...patientRecord,
                latestVisit: visitEntry.timestamp,
                firstVisit: visitEntry.timestamp,
                visitsCount: 1,
                totalBilled: parseNum(visitEntry.totalAmount),
                visits: [visitEntry],
                invoices: normInv ? [normInv] : []
            });
        }

        writeJsonStorage(STORAGE_KEYS.patients, patients.slice(0, 300));
        if (resolvedStatus.toLowerCase() === 'pending') {
            savePendingIntakeVisit(visitEntry);
        } else {
            removePendingIntakeVisit({
                visitId: visitEntry.visitId,
                invoiceNo: visitEntry.invoiceNo,
                opNumber: visitEntry.opNumber,
                phone: visitEntry.phone,
                fullName: visitEntry.fullName,
                visitDate: visitEntry.date
            });
        }
        markLocalChange();
        if (normInv) upsertLocalInvoice(normInv);
        return patients[idx >= 0 ? idx : 0];
    }

    // --- Timeout Fetch ---
    // Older deployments of Code.gs answer "success" to these requests but save them as a blank registration.
    const NEWER_BACKEND_ACTIONS = ['updatePatientVisitStatus', 'saveClinicalAssessment', 'updatePatientAppointmentDate', 'importPatients', 'forceDeleteAll'];
    const OUTDATED_BACKEND_MESSAGE = 'The Google Sheets backend is an old version. Redeploy Code.gs (see README), then try again.';
    let _backendCheck = { ok: false, until: 0 };

    async function backendIsCurrent() {
        if (Date.now() < _backendCheck.until) return _backendCheck.ok;
        const res = await fetchWithTimeout(`${SCRIPT_URL}?action=getVersion&_ts=${Date.now()}`, { cache: 'no-store' }, 12000);
        const json = JSON.parse(await res.text());
        const ok = json.status === 'success' && Number(json.version) >= 2;
        _backendCheck = { ok, until: Date.now() + (ok ? 3600000 : 30000) };
        if (!ok) console.warn(OUTDATED_BACKEND_MESSAGE);
        return ok;
    }

    async function fetchWithTimeout(url, options = {}, timeoutMs = 12000) {
        if (url === SCRIPT_URL && options.method === 'POST') {
            let action = '';
            try { action = JSON.parse(options.body).action; } catch (_) {}
            if (NEWER_BACKEND_ACTIONS.includes(action) && !(await backendIsCurrent())) {
                const json = { status: 'error', message: OUTDATED_BACKEND_MESSAGE };
                return { ok: true, status: 200, text: async () => JSON.stringify(json), json: async () => json };
            }
        }
        const controller = typeof AbortController !== 'undefined' ? new AbortController() : null;
        const timer = controller ? setTimeout(() => controller.abort(), timeoutMs) : null;
        try {
            const res = await fetch(url, {
                ...options,
                signal: controller ? controller.signal : undefined
            });
            return res;
        } finally {
            if (timer) clearTimeout(timer);
        }
    }

    // --- Cloud Sync Engine (Mirrors Flutter ApiService + StorageService) ---
    let _lastSyncPromise = null;
    let _lastSyncData = null;
    let _lastSyncAt = 0;
    let _syncSeq = 0;
    let _lastSavedSyncId = 0;
    let _localChangeSeq = 0;

    /** Call after changing cached records, so the next page load does not reuse an older download. */
    function markLocalChange() {
        _localChangeSeq++;
        _lastSyncData = null;
        _lastSyncAt = 0;
    }

    async function fetchInvoicesCsv() {
        const invoices = [];
        try {
            const url = `${INVOICES_CSV_URL}&_ts=${Date.now()}`;
            const res = await fetchWithTimeout(url, { cache: 'no-store' }, 10000);
            if (!res.ok) return { ok: false, items: invoices };
            const text = await res.text();
            const rows = parseCsv(text);
            if (!rows.length) return { ok: true, items: invoices };

            const headers = rows[0];
            const hasHeader = headers.some(h => {
                const l = h.toLowerCase();
                return l.includes('invoice') || l.includes('name') || l.includes('bill') || l.includes('date');
            });

            const colId = findCol(headers, ['invoice no', 'invoice number', 'invoice', 'inv', 'bill', 'id'], 0);
            const colOp = findCol(headers, ['op number', 'op no', 'opnum', 'op#', 'patient id', 'op'], -1, ['option', 'copy', 'hospital', 'operation', 'stop']);
            const colDate = findCol(headers, ['date', 'time', 'timestamp'], -1);
            const colName = findCol(headers, ['patient name', 'full name', 'patient', 'name'], -1, ['doctor']);
            const colPhone = findCol(headers, ['phone', 'mobile', 'contact', 'cell'], -1);
            const colDoctor = findCol(headers, ['doctor', 'dentist', 'attending', 'consulted'], -1, ['charge', 'fee', 'amount']);
            const colTreatment = findCol(headers, ['treatment name', 'treatment procedure', 'treatment'], -1, ['charge', 'rate', 'nos', 'cost', 'fee', 'amount']);
            const colTreatmentCharge = findCol(headers, ['treatment charge', 'procedure charge', 'treatment fee'], -1);
            const colTreatmentNos = findCol(headers, ['treatment nos', 'nos', 'qty', 'quantity'], -1);
            const colTreatmentRate = findCol(headers, ['treatment rate', 'rate', 'unit price'], -1);
            const colConsult = findCol(headers, ['consultation charge', 'consult charge', 'consultation fee', 'consultation', 'consult'], -1, ['doctor', 'dentist']);
            const colXray = findCol(headers, ['xray', 'x-ray'], -1);
            const colPharm = findCol(headers, ['pharm', 'medicin', 'medicine'], -1);
            const colCustom = findCol(headers, ['custom charges', 'custom', 'extra'], -1);
            const colTotal = findCol(headers, ['total amount', 'total', 'amount', 'fee'], -1);
            const colAdvance = findCol(headers, ['advance payment', 'advance paid', 'advance'], -1);
            const colBalance = findCol(headers, ['balance remaining', 'balance due', 'balance'], -1);
            const colPayMode = findCol(headers, ['payment mode', 'payment', 'mode', 'method'], -1);
            const colAddress = findCol(headers, ['address', 'place', 'location', 'city'], -1);
            const colDrive = findCol(headers, ['drive', 'url', 'link'], -1);

            const startIdx = hasHeader ? 1 : 0;
            for (let i = startIdx; i < rows.length; i++) {
                const r = rows[i];
                if (!r.length) continue;
                const invId = safeCell(r, colId);
                if (hasHeader && invId.toLowerCase().includes('invoice no')) continue;

                let rawOp = colOp >= 0 ? safeCell(r, colOp) : '';
                let rawDate = colDate >= 0 ? safeCell(r, colDate) : '';
                let pName = colName >= 0 ? safeCell(r, colName) : '';
                let phone = colPhone >= 0 ? safeCell(r, colPhone) : '';
                let rawDoc = colDoctor >= 0 ? safeCell(r, colDoctor) : '';
                let rawConsult = colConsult >= 0 ? safeCell(r, colConsult) : '';
                let rawXray = colXray >= 0 ? safeCell(r, colXray) : '';
                let rawPharm = colPharm >= 0 ? safeCell(r, colPharm) : '';
                let rawTotal = colTotal >= 0 ? safeCell(r, colTotal) : '';
                let rawPayMode = colPayMode >= 0 ? safeCell(r, colPayMode) : '';
                let rawDrive = colDrive >= 0 ? safeCell(r, colDrive) : '';

                if (!hasHeader) {
                    if (r.length >= 12) {
                        rawOp = safeCell(r, 1); rawDate = safeCell(r, 2); pName = safeCell(r, 3);
                        phone = safeCell(r, 4); rawDoc = safeCell(r, 5); rawConsult = safeCell(r, 6);
                        rawXray = safeCell(r, 7); rawPharm = safeCell(r, 8); rawTotal = safeCell(r, 9);
                        rawPayMode = safeCell(r, 10); rawDrive = safeCell(r, 11);
                    } else if (r.length >= 10) {
                        rawDate = safeCell(r, 1); pName = safeCell(r, 2); phone = safeCell(r, 3);
                        rawDoc = safeCell(r, 4); rawConsult = safeCell(r, 5); rawXray = safeCell(r, 6);
                        rawPharm = safeCell(r, 7); rawTotal = safeCell(r, 8); rawPayMode = safeCell(r, 9);
                        rawDrive = safeCell(r, 10);
                    }
                }

                if (isDummyInvoice(invId, pName, phone)) continue;

                const inv = normalizeInvoiceRecord({
                    invoiceNo: invId,
                    opNumber: rawOp,
                    timestamp: rawDate,
                    date: normalizeYmd(rawDate) || rawDate,
                    patientName: pName,
                    fullName: pName,
                    phone: phone,
                    doctorConsulted: rawDoc,
                    treatment: colTreatment >= 0 ? safeCell(r, colTreatment) : '',
                    treatmentCharge: colTreatmentCharge >= 0 ? safeCell(r, colTreatmentCharge) : 0,
                    treatmentNos: colTreatmentNos >= 0 ? safeCell(r, colTreatmentNos) : 1,
                    treatmentRate: colTreatmentRate >= 0 ? safeCell(r, colTreatmentRate) : 0,
                    consultationCharge: rawConsult,
                    xrayCharge: rawXray,
                    pharmacyCharge: rawPharm,
                    customCharges: colCustom >= 0 ? safeCell(r, colCustom) : [],
                    totalAmount: rawTotal,
                    advancePayment: colAdvance >= 0 ? safeCell(r, colAdvance) : 0,
                    balanceRemaining: colBalance >= 0 ? safeCell(r, colBalance) : '',
                    paymentMode: rawPayMode || 'Cash',
                    address: colAddress >= 0 ? safeCell(r, colAddress) : '',
                    driveFileUrl: rawDrive
                });
                if (inv && parseNum(inv.totalAmount) > 0) {
                    // Older backends append a second row when an invoice is edited: the last row is the current one.
                    const k = cleanInvKey(inv.invoiceNo);
                    const dup = isPlaceholderInvKey(k) ? -1 : invoices.findIndex(x => cleanInvKey(x.invoiceNo) === k);
                    if (dup >= 0) {
                        const prev = invoices[dup];
                        invoices[dup] = {
                            ...inv,
                            opNumber: inv.opNumber || prev.opNumber,
                            address: inv.address || prev.address,
                            treatment: inv.treatment || prev.treatment,
                            driveFileUrl: inv.driveFileUrl || prev.driveFileUrl
                        };
                    } else {
                        invoices.push(inv);
                    }
                }
            }
            return { ok: true, items: invoices };
        } catch (_) {}
        return { ok: false, items: invoices };
    }

    async function fetchPatientsCsv() {
        const patients = [];
        try {
            const url = `${PATIENTS_CSV_URL}&_ts=${Date.now()}`;
            const res = await fetchWithTimeout(url, { cache: 'no-store' }, 10000);
            if (!res.ok) return { ok: false, items: patients };
            const text = await res.text();
            const rows = parseCsv(text);
            if (!rows.length) return { ok: true, items: patients };

            const headers = rows[0];
            const hasHeader = headers.some(h => {
                const l = h.toLowerCase();
                return l.includes('time') || l.includes('name') || l.includes('phone') || l.includes('op');
            });

            const colTime = findCol(headers, ['timestamp', 'time', 'date'], 0, ['last visit', 'lastvisit']);
            let colOp = findCol(headers, ['op number', 'op no', 'opnum', 'op#', 'patient id', 'op'], -1, ['option', 'copy', 'hospital', 'operation', 'stop']);
            const colIdFallback = headers.findIndex(h => String(h || '').toLowerCase().trim() === 'id');
            if (colOp === -1) colOp = colIdFallback;
            const colName = findCol(headers, ['full name', 'patient name', 'name'], 1, ['doctor', 'dentist']);
            const colPhone = findCol(headers, ['phone', 'mobile', 'contact'], 2);
            const colAddress = findCol(headers, ['address', 'place', 'location', 'city'], -1);
            const colEmail = findCol(headers, ['email', 'mail'], 3);
            const colDob = findCol(headers, ['dob', 'birth', 'age'], 4);
            const colGender = findCol(headers, ['gender', 'sex'], 5);
            const colMed = findCol(headers, ['medical'], 6);
            const colAllergies = findCol(headers, ['allerg', 'drug'], -1);
            const colChief = findCol(headers, ['chief', 'complaint'], -1);
            const colDisease = findCol(headers, ['disease', 'complaint'], 7);
            const colLastVisit = findCol(headers, ['last visit', 'lastvisit'], 8);
            const colDoctor = findCol(headers, ['doctor', 'attending', 'consulted'], 9, ['charge', 'fee', 'amount']);
            const colTreatment = findCol(headers, ['treatment name', 'treatment procedure', 'treatment'], -1, ['charge', 'rate', 'nos', 'cost', 'fee', 'amount']);
            const colTreatmentCharge = findCol(headers, ['treatment charge', 'procedure charge', 'treatment fee'], -1);
            const colConsult = findCol(headers, ['consultation charge', 'consult charge', 'consultation fee', 'consultation', 'consult'], 10, ['doctor', 'dentist']);
            const colXray = findCol(headers, ['xray', 'x-ray'], 11);
            const colPharm = findCol(headers, ['pharm', 'medicin'], 12);
            const colCustom = findCol(headers, ['custom charges', 'custom', 'extra'], -1);
            const colTotal = findCol(headers, ['total amount', 'total', 'amount'], 13);
            const colAdvance = findCol(headers, ['advance payment', 'advance paid', 'advance'], -1);
            const colBalance = findCol(headers, ['balance remaining', 'balance due', 'balance'], -1);
            const colPay = findCol(headers, ['payment mode', 'payment', 'mode'], 14, ['advance', 'balance']);
            const colInv = findCol(headers, ['invoice'], 15, ['drive', 'url']);
            const colDrive = findCol(headers, ['drive', 'url', 'link'], 16);
            const colVisitId = findCol(headers, ['visit id', 'visitid'], -1);
            const colVisitStatus = findCol(headers, ['visit status', 'status'], -1);
            const colApptDate = findCol(headers, ['appointment date', 'appt date'], -1);

            const startIdx = hasHeader ? 1 : 0;
            for (let i = startIdx; i < rows.length; i++) {
                const r = rows[i];
                if (!r.length) continue;
                const ts = safeCell(r, colTime);
                if (ts.toLowerCase().includes('timestamp')) continue;

                const name = safeCell(r, colName);
                const phone = safeCell(r, colPhone);
                const rawOpPrimary = colOp >= 0 ? safeCell(r, colOp) : '';
                const rawOp = rawOpPrimary || (colIdFallback >= 0 && colIdFallback !== colOp ? safeCell(r, colIdFallback) : '');
                if (isDummyPatient(name, phone, rawOp)) continue;

                const email = safeCell(r, colEmail);
                const addrRaw = colAddress >= 0 ? safeCell(r, colAddress) : '';
                const resolvedAddr = addrRaw || email;
                const dob = safeCell(r, colDob);
                const extractedAge = extractAgeFromDob(dob, '');
                const gender = safeCell(r, colGender) || '';
                const doctor = cleanDoctor(safeCell(r, colDoctor)) || 'Dr. Jeswin Jose BDS';
                const medHistory = safeCell(r, colMed);
                const disease = safeCell(r, colDisease);
                const treatVal = colTreatment >= 0 ? safeCell(r, colTreatment) : disease;
                const cCharge = roundMoney(Math.max(0, parseNum(safeCell(r, colConsult))));
                const xCharge = roundMoney(Math.max(0, parseNum(safeCell(r, colXray))));
                const pCharge = roundMoney(Math.max(0, parseNum(safeCell(r, colPharm))));
                const customs = colCustom >= 0 ? parseCustomCharges(safeCell(r, colCustom)) : [];
                const custSum = roundMoney(customs.reduce((s, c) => s + Math.max(0, c.amount), 0));
                let tCharge = colTreatmentCharge >= 0 ? roundMoney(Math.max(0, parseNum(safeCell(r, colTreatmentCharge)))) : 0;
                const known = roundMoney(cCharge + xCharge + pCharge + custSum);
                const totalAmt = roundMoney(Math.max(0, parseNum(safeCell(r, colTotal)))) || roundMoney(known + tCharge);
                if (known >= totalAmt) tCharge = 0;
                else tCharge = roundMoney(totalAmt - known);

                const invNo = colInv >= 0 ? distinctInvoiceNo(safeCell(r, colInv), name, phone) : '';
                const driveUrl = safeCell(r, colDrive);
                const payTag = splitPaymentTag(safeCell(r, colPay));
                const payMode = payTag.mode || 'Cash';
                const visitIdVal = colVisitId >= 0 ? safeCell(r, colVisitId) : '';
                let visitStatusVal = colVisitStatus >= 0 ? safeCell(r, colVisitStatus) : '';
                if (!visitStatusVal) {
                    const hasValidInv = Boolean(invNo && !isPlaceholderInvKey(cleanInvKey(invNo)));
                    visitStatusVal = (totalAmt <= 0 && (!hasValidInv || !String(treatVal || '').trim())) ? 'Pending' : 'Completed';
                }
                const allergiesVal = colAllergies >= 0 ? safeCell(r, colAllergies) : '';
                const chiefVal = colChief >= 0 ? safeCell(r, colChief) : '';

                const apptDateVal = colApptDate >= 0 ? normalizeYmd(safeCell(r, colApptDate)) : '';
                const visitPay = (() => {
                    const a = colAdvance >= 0 ? roundMoney(Math.max(0, parseNum(safeCell(r, colAdvance)))) : 0;
                    const b = colBalance >= 0 ? roundMoney(Math.max(0, parseNum(safeCell(r, colBalance)))) : 0;
                    const advance = (a <= 0 && b <= 0 && payTag.tagged) ? payTag.advance : a;
                    const balance = (a <= 0 && b <= 0 && payTag.tagged) ? payTag.balance : b;
                    if (totalAmt > 0 && advance >= totalAmt) return { advance, balance: 0 };
                    const due = advance > 0 || payMode.toLowerCase().includes('pending');
                    return { advance, balance: (balance <= 0 && due) ? roundMoney(Math.max(0, totalAmt - advance)) : balance };
                })();
                const visitObj = {
                    visitId: visitIdVal,
                    visitStatus: visitStatusVal,
                    timestamp: ts || safeCell(r, colLastVisit) || '',
                    date: apptDateVal || normalizeYmd(safeCell(r, colLastVisit)) || normalizeYmd(ts) || '',
                    appointmentDate: apptDateVal || normalizeYmd(safeCell(r, colLastVisit)) || normalizeYmd(ts) || '',
                    fullName: name,
                    phone: phone,
                    email: email || resolvedAddr,
                    address: resolvedAddr,
                    dob: dob,
                    age: extractedAge,
                    opNumber: rawOp,
                    gender: gender || 'Not Specified',
                    doctorConsulted: doctor,
                    medicalHistory: medHistory,
                    drugAllergies: allergiesVal,
                    chiefComplaint: chiefVal,
                    diseaseHistory: disease,
                    treatment: treatVal || '',
                    treatmentCharge: tCharge,
                    treatmentNos: 1,
                    treatmentRate: tCharge,
                    consultationCharge: cCharge,
                    xrayCharge: xCharge,
                    pharmacyCharge: pCharge,
                    customCharges: customs,
                    totalAmount: totalAmt,
                    advancePayment: visitPay.advance,
                    balanceRemaining: visitPay.balance,
                    paymentMode: payMode,
                    invoiceNo: invNo || (visitStatusVal === 'Pending' ? '' : 'INV-SHEET'),
                    driveFileUrl: driveUrl
                };

                const existing = patients.find(p => samePatientIdentity(p, { fullName: name, phone, opNumber: rawOp }));
                if (existing) {
                    const isNewer = Boolean(ts && (!existing.latestVisit || ts >= existing.latestVisit));
                    if (rawOp && !existing.opNumber) existing.opNumber = rawOp;
                    if (resolvedAddr && (!existing.address || isNewer)) existing.address = resolvedAddr;
                    if (email && (!existing.email || isNewer)) existing.email = email;
                    if (dob && (!existing.dob || isNewer)) existing.dob = dob;
                    if (extractedAge && (!existing.age || isNewer)) existing.age = extractedAge;
                    if (gender && (!existing.gender || existing.gender === 'Not Specified' || isNewer)) existing.gender = gender;
                    if (medHistory && (!existing.medicalHistory || isNewer)) existing.medicalHistory = medHistory;
                    if (allergiesVal && (!existing.drugAllergies || isNewer)) existing.drugAllergies = allergiesVal;
                    if (chiefVal && (!existing.chiefComplaint || isNewer)) existing.chiefComplaint = chiefVal;
                    if (disease && (!existing.diseaseHistory || isNewer)) existing.diseaseHistory = disease;
                    if (doctor && (!existing.doctorConsulted || isNewer)) existing.doctorConsulted = doctor;
                    existing.visits.push(visitObj);
                    existing.visitsCount = existing.visits.length;
                    existing.totalBilled = roundMoney(existing.totalBilled + totalAmt);
                    if (isNewer) existing.latestVisit = ts;
                } else {
                    patients.push({
                        fullName: name,
                        phone: phone,
                        email: email || resolvedAddr,
                        address: resolvedAddr,
                        dob: dob,
                        age: extractedAge,
                        opNumber: rawOp,
                        gender: gender || 'Not Specified',
                        doctorConsulted: doctor,
                        medicalHistory: medHistory,
                        drugAllergies: allergiesVal,
                        chiefComplaint: chiefVal,
                        diseaseHistory: disease,
                        latestVisit: ts || '',
                        firstVisit: ts || '',
                        visitsCount: 1,
                        totalBilled: totalAmt,
                        visits: [visitObj],
                        invoices: []
                    });
                }
            }
            return { ok: true, items: patients };
        } catch (_) {}
        return { ok: false, items: patients };
    }

    async function fetchAppointmentsCsv() {
        const list = [];
        try {
            const url = `${APPOINTMENTS_CSV_URL}&_ts=${Date.now()}`;
            const res = await fetchWithTimeout(url, { cache: 'no-store' }, 10000);
            if (!res.ok) return { ok: false, items: list };
            const rows = parseCsv(await res.text());
            if (!rows.length) return { ok: true, items: list };

            // Sheets made by older versions have no header row: the first row is already a booking.
            const hasHeader = !/^APT-/i.test(String(rows[0][0] || '').trim());
            const headers = hasHeader ? rows[0] : [];

            const colId = findCol(headers, ['appointment', 'id', 'booking'], 0);
            const colName = findCol(headers, ['patient', 'name'], 1, ['doctor']);
            const colPhone = findCol(headers, ['phone', 'mobile'], 2);
            const colEmail = findCol(headers, ['email'], 3);
            const colDate = findCol(headers, ['date', 'day'], 4);
            const colTime = findCol(headers, ['time', 'slot'], 5);
            const colDoctor = findCol(headers, ['doctor'], 6);
            const colReason = findCol(headers, ['reason', 'procedure', 'purpose', 'treatment'], 7);
            const colStatus = findCol(headers, ['status'], 8);
            const colNotes = findCol(headers, ['note', 'remark'], 11);

            const startIdx = hasHeader ? 1 : 0;
            for (let i = startIdx; i < rows.length; i++) {
                const r = rows[i];
                if (!r.length) continue;
                const aptId = safeCell(r, colId);
                if (hasHeader && aptId.toLowerCase().includes('appointment')) continue;
                const pName = safeCell(r, colName);
                const phone = safeCell(r, colPhone);
                if (isDummyAppointment(aptId, pName, phone)) continue;
                list.push({
                    appointmentId: aptId,
                    patientName: pName,
                    phone: phone,
                    email: safeCell(r, colEmail),
                    date: normalizeYmd(safeCell(r, colDate)) || safeCell(r, colDate),
                    time: safeCell(r, colTime) || '10:00',
                    doctor: cleanDoctor(safeCell(r, colDoctor)) || 'Dr. Jeswin Jose BDS',
                    reason: safeCell(r, colReason) || 'General Consultation',
                    status: safeCell(r, colStatus) || 'Scheduled',
                    notes: safeCell(r, colNotes)
                });
            }
            return { ok: true, items: list };
        } catch (_) {}
        return { ok: false, items: list };
    }

    function enrichPatientsAndInvoices(rawPatients, rawInvoices) {
        const patients = [];
        const invoices = [];

        // 1. Merge patients by identity
        (rawPatients || []).forEach(src => {
            if (!src) return;
            const name = String(src.fullName || src.patientName || src.name || '').trim();
            const phone = String(src.phone || '').trim();
            const opNo = String(src.opNumber || '').trim();
            if (isDummyPatient(name, phone, opNo)) return;

            let target = patients.find(p => samePatientIdentity(p, { fullName: name, phone, opNumber: opNo }));
            if (!target) {
                target = {
                    fullName: name,
                    phone: phone,
                    email: src.email || src.address || '',
                    address: src.address || src.email || '',
                    dob: src.dob || '',
                    age: extractAgeFromDob(src.dob, src.age),
                    opNumber: opNo,
                    gender: src.gender || 'Not Specified',
                    doctorConsulted: cleanDoctor(src.doctorConsulted || src.doctor) || 'Dr. Jeswin Jose BDS',
                    medicalHistory: src.medicalHistory || '',
                    drugAllergies: src.drugAllergies || '',
                    chiefComplaint: src.chiefComplaint || '',
                    diseaseHistory: src.diseaseHistory || '',
                    latestVisit: src.latestVisit || '',
                    firstVisit: src.firstVisit || '',
                    visits: [],
                    invoices: [],
                    visitsCount: 0,
                    totalBilled: 0
                };
                patients.push(target);
            } else {
                const srcIsNewer = Boolean(src.latestVisit && (!target.latestVisit || src.latestVisit >= target.latestVisit));
                if (opNo && !target.opNumber) target.opNumber = opNo;
                if ((src.address || src.email) && (!target.address || srcIsNewer)) target.address = src.address || src.email;
                if ((src.email || src.address) && (!target.email || srcIsNewer)) target.email = src.email || src.address;
                if (src.dob && (!target.dob || srcIsNewer)) target.dob = src.dob;
                const srcAge = extractAgeFromDob(src.dob, src.age);
                if (srcAge && (!target.age || srcIsNewer)) target.age = srcAge;
                if (src.gender && (!target.gender || target.gender === 'Not Specified' || srcIsNewer)) target.gender = src.gender;
                if (src.medicalHistory && (!target.medicalHistory || srcIsNewer)) target.medicalHistory = src.medicalHistory;
                if (src.drugAllergies && (!target.drugAllergies || srcIsNewer)) target.drugAllergies = src.drugAllergies;
                if (src.chiefComplaint && (!target.chiefComplaint || srcIsNewer)) target.chiefComplaint = src.chiefComplaint;
                if (src.diseaseHistory && (!target.diseaseHistory || srcIsNewer)) target.diseaseHistory = src.diseaseHistory;
                const srcDoc = cleanDoctor(src.doctorConsulted || src.doctor);
                if (srcDoc && (!target.doctorConsulted || srcIsNewer)) target.doctorConsulted = srcDoc;
                if (src.latestVisit && (!target.latestVisit || src.latestVisit > target.latestVisit)) target.latestVisit = src.latestVisit;
            }

            const srcVisits = Array.isArray(src.visits) ? src.visits : [];
            srcVisits.forEach(v => {
                const rawVInv = distinctInvoiceNo(v.invoiceNo || v.invoiceId, target.fullName, target.phone);
                const vInvKey = cleanInvKey(rawVInv);
                const vTot = parseNum(v.totalAmount || v.amount);
                const vDate = normalizeYmd(v.date || v.timestamp) || String(v.date || v.timestamp || '').split(' ')[0];
                const vIdStr = String(v.visitId || '').trim();
                const existingV = target.visits.find(ev => {
                    if (vIdStr && ev.visitId && ev.visitId === vIdStr) return true;
                    const evKey = cleanInvKey(ev.invoiceNo || ev.invoiceId);
                    if (!isPlaceholderInvKey(vInvKey) && !isPlaceholderInvKey(evKey)) return vInvKey === evKey;
                    const evDate = normalizeYmd(ev.date || ev.timestamp) || '';
                    return (!vIdStr || !ev.visitId) && vDate && evDate && vDate === evDate && Math.abs(parseNum(ev.totalAmount) - vTot) < 0.5;
                });

                const vTreatText = String(v.treatment || '').trim();
                const vHasValidInv = Boolean(rawVInv && !isPlaceholderInvKey(cleanInvKey(rawVInv)));
                const vStatusResolved = String(
                    v.visitStatus || v.status || ((vTot <= 0 && (!vHasValidInv || !vTreatText)) ? 'Pending' : 'Completed')
                ).trim();

                // Older rows have no Appointment Date: the old backend kept it as the Last Visit Date.
                const apptDateResolved = normalizeYmd(v.appointmentDate) || normalizeYmd(v.lastVisitDate) || normalizeYmd(v.date || v.timestamp) || vDate;
                const vAdvNorm = roundMoney(Math.max(0, parseNum(v.advancePayment ?? v.advancePaid ?? v.advance)));
                const vBalRaw = v.balanceRemaining ?? v.balanceDue ?? v.balance;
                const vBalParsed = (vBalRaw !== undefined && vBalRaw !== null && vBalRaw !== '')
                    ? roundMoney(Math.max(0, parseNum(vBalRaw)))
                    : NaN;
                const vBalNorm = (!isNaN(vBalParsed) && (vBalParsed > 0 || vAdvNorm >= vTot || vAdvNorm === 0))
                    ? vBalParsed
                    : (vAdvNorm > 0 ? roundMoney(Math.max(0, vTot - vAdvNorm)) : 0);
                const cleanVisit = {
                    visitId: vIdStr,
                    visitStatus: vStatusResolved,
                    timestamp: v.timestamp || v.date || target.latestVisit || '',
                    date: apptDateResolved || vDate,
                    appointmentDate: apptDateResolved,
                    fullName: target.fullName,
                    phone: target.phone,
                    address: v.address || target.address || '',
                    email: v.email || target.email || '',
                    dob: v.dob || target.dob || '',
                    opNumber: v.opNumber || target.opNumber || '',
                    doctorConsulted: cleanDoctor(v.doctorConsulted || v.doctor || target.doctorConsulted) || 'Dr. Jeswin Jose BDS',
                    medicalHistory: v.medicalHistory || '',
                    drugAllergies: v.drugAllergies || target.drugAllergies || '',
                    chiefComplaint: v.chiefComplaint || '', // each visit has its own complaint
                    diseaseHistory: v.diseaseHistory || v.notes || '',
                    treatment: v.treatment || v.notes || '',
                    treatmentCharge: parseNum(v.treatmentCharge),
                    treatmentNos: parseInt(v.treatmentNos || v.nos || 1, 10) || 1,
                    treatmentRate: parseNum(v.treatmentRate || v.rate),
                    consultationCharge: parseNum(v.consultationCharge),
                    xrayCharge: parseNum(v.xrayCharge),
                    pharmacyCharge: parseNum(v.pharmacyCharge),
                    customCharges: parseCustomCharges(v.customCharges),
                    totalAmount: vTot,
                    advancePayment: vAdvNorm,
                    balanceRemaining: vBalNorm,
                    paymentMode: v.paymentMode || 'Cash',
                    invoiceNo: rawVInv,
                    driveFileUrl: v.driveFileUrl || '',
                    lastVisitDate: v.lastVisitDate || ''
                };

                if (Array.isArray(v.mergedVisitIds) && v.mergedVisitIds.length) cleanVisit.mergedVisitIds = v.mergedVisitIds;

                if (existingV) {
                    if (cleanVisit.mergedVisitIds) existingV.mergedVisitIds = cleanVisit.mergedVisitIds;
                    if (!existingV.visitId && cleanVisit.visitId) existingV.visitId = cleanVisit.visitId;
                    if (visitStatusPriority(cleanVisit.visitStatus) > visitStatusPriority(existingV.visitStatus)) {
                        existingV.visitStatus = cleanVisit.visitStatus;
                    }
                    if (!existingV.invoiceNo && cleanVisit.invoiceNo) existingV.invoiceNo = cleanVisit.invoiceNo;
                    if (!existingV.consultationCharge && cleanVisit.consultationCharge) existingV.consultationCharge = cleanVisit.consultationCharge;
                    if (!existingV.xrayCharge && cleanVisit.xrayCharge) existingV.xrayCharge = cleanVisit.xrayCharge;
                    if (!existingV.pharmacyCharge && cleanVisit.pharmacyCharge) existingV.pharmacyCharge = cleanVisit.pharmacyCharge;
                    if (!existingV.treatment && cleanVisit.treatment) existingV.treatment = cleanVisit.treatment;
                    if (!existingV.chiefComplaint && cleanVisit.chiefComplaint) existingV.chiefComplaint = cleanVisit.chiefComplaint;
                    if (!existingV.drugAllergies && cleanVisit.drugAllergies) existingV.drugAllergies = cleanVisit.drugAllergies;
                    if (!existingV.treatmentCharge && cleanVisit.treatmentCharge) existingV.treatmentCharge = cleanVisit.treatmentCharge;
                    if ((!existingV.customCharges || !existingV.customCharges.length) && cleanVisit.customCharges.length) existingV.customCharges = cleanVisit.customCharges;
                    if (!existingV.driveFileUrl && cleanVisit.driveFileUrl) existingV.driveFileUrl = cleanVisit.driveFileUrl;
                    if (!existingV.opNumber && cleanVisit.opNumber) existingV.opNumber = cleanVisit.opNumber;
                    if (!existingV.appointmentDate && cleanVisit.appointmentDate) existingV.appointmentDate = cleanVisit.appointmentDate;
                if (cleanVisit.totalAmount > 0 && !isPlaceholderInvKey(vInvKey) && cleanInvKey(existingV.invoiceNo) === vInvKey) {
                    // Same invoice listed again further down the sheet: it is the later edit, so its amounts win.
                    existingV.totalAmount = cleanVisit.totalAmount;
                    existingV.advancePayment = cleanVisit.advancePayment;
                    existingV.balanceRemaining = cleanVisit.balanceRemaining;
                    existingV.paymentMode = cleanVisit.paymentMode;
                }
                if (cleanVisit.totalAmount > 0 && !existingV.totalAmount) existingV.totalAmount = cleanVisit.totalAmount;
                if (cleanVisit.advancePayment > 0 && !existingV.advancePayment) existingV.advancePayment = cleanVisit.advancePayment;
                if (cleanVisit.balanceRemaining > 0 && !existingV.balanceRemaining && !(existingV.totalAmount > 0 && existingV.advancePayment >= existingV.totalAmount)) {
                    existingV.balanceRemaining = cleanVisit.balanceRemaining;
                }
                if (existingV.totalAmount > 0 && existingV.advancePayment >= existingV.totalAmount) {
                    existingV.balanceRemaining = 0;
                } else if (existingV.advancePayment > 0 && existingV.balanceRemaining <= 0) {
                    existingV.balanceRemaining = roundMoney(Math.max(0, existingV.totalAmount - existingV.advancePayment));
                } else if (String(existingV.paymentMode || '').toLowerCase().includes('pending') && existingV.totalAmount > 0 && existingV.balanceRemaining <= 0) {
                    existingV.balanceRemaining = roundMoney(Math.max(0, existingV.totalAmount - existingV.advancePayment));
                }
                } else {
                    target.visits.push(cleanVisit);
                }
            });

            const srcInvs = Array.isArray(src.invoices) ? src.invoices : [];
            srcInvs.forEach(inv => {
                const nInv = normalizeInvoiceRecord(inv, { ...target, diseaseHistory: '' });
                if (nInv && !isDummyInvoice(nInv.invoiceNo, nInv.fullName, nInv.phone)) {
                    rawInvoices.push(nInv);
                }
            });

            if (!target.opNumber) {
                const vWithOp = target.visits.find(v => v.opNumber && String(v.opNumber).trim());
                if (vWithOp) target.opNumber = String(vWithOp.opNumber).trim();
            }
            if (target.opNumber) {
                target.visits.forEach(v => { if (!v.opNumber) v.opNumber = target.opNumber; });
            }
            if (!target.address) {
                const vWithAddr = target.visits.find(v => (v.address || v.email) && String(v.address || v.email).trim());
                if (vWithAddr) target.address = String(vWithAddr.address || vWithAddr.email).trim();
            }
            if (!target.age) {
                const vWithAge = target.visits.find(v => extractAgeFromDob(v.dob, v.age));
                if (vWithAge) {
                    target.age = extractAgeFromDob(vWithAge.dob, vWithAge.age);
                    if (!target.dob && vWithAge.dob) target.dob = vWithAge.dob;
                }
            }
        });

        // 2. Merge & deduplicate all invoices (preferring richer charge breakdown, skipping ₹0.00 intake placeholders)
        (rawInvoices || []).forEach(srcInv => {
            const norm = normalizeInvoiceRecord(srcInv);
            if (!norm || parseNum(norm.totalAmount) <= 0 || isDummyInvoice(norm.invoiceNo, norm.fullName, norm.phone)) return;

            const key = cleanInvKey(norm.invoiceNo);
            const existing = invoices.find(i => {
                const ik = cleanInvKey(i.invoiceNo);
                if (!isPlaceholderInvKey(key) && !isPlaceholderInvKey(ik)) {
                    return ik === key;
                }
                return samePatientIdentity(i, norm) &&
                    i.date && norm.date && i.date === norm.date &&
                    Math.abs(parseNum(i.totalAmount) - parseNum(norm.totalAmount)) < 0.5;
            });

            if (existing) {
                if (norm.consultationCharge > 0 && existing.consultationCharge <= 0) existing.consultationCharge = norm.consultationCharge;
                if (norm.xrayCharge > 0 && existing.xrayCharge <= 0) existing.xrayCharge = norm.xrayCharge;
                if (norm.pharmacyCharge > 0 && existing.pharmacyCharge <= 0) existing.pharmacyCharge = norm.pharmacyCharge;
                if (norm.customCharges.length > 0 && existing.customCharges.length === 0) existing.customCharges = norm.customCharges;
                if (norm.treatment && (!existing.treatment || existing.treatment === 'Dental Treatment & Procedure')) existing.treatment = norm.treatment;
                if (norm.opNumber && !existing.opNumber) existing.opNumber = norm.opNumber;
                if (norm.address && !existing.address) existing.address = norm.address;
                if (norm.phone && !existing.phone) existing.phone = norm.phone;
                if (norm.fullName && !existing.fullName) { existing.fullName = norm.fullName; existing.patientName = norm.fullName; }
                if (norm.driveFileUrl && !existing.driveFileUrl) existing.driveFileUrl = norm.driveFileUrl;
                if (norm.totalAmount > 0 && existing.totalAmount <= 0) existing.totalAmount = norm.totalAmount;
                if (norm.advancePayment > 0 && existing.advancePayment <= 0) existing.advancePayment = norm.advancePayment;
                if (norm.balanceRemaining > 0 && existing.balanceRemaining <= 0 && !(existing.totalAmount > 0 && existing.advancePayment >= existing.totalAmount)) {
                    existing.balanceRemaining = norm.balanceRemaining;
                }
                if (norm.paymentMode && existing.paymentMode === 'Cash' && norm.paymentMode !== 'Cash') existing.paymentMode = norm.paymentMode;
                if (existing.totalAmount > 0 && existing.advancePayment >= existing.totalAmount) {
                    existing.balanceRemaining = 0;
                } else if (existing.advancePayment > 0 && existing.balanceRemaining <= 0) {
                    existing.balanceRemaining = roundMoney(Math.max(0, existing.totalAmount - existing.advancePayment));
                } else if (String(existing.paymentMode || '').toLowerCase().includes('pending') && existing.totalAmount > 0 && existing.balanceRemaining <= 0) {
                    existing.balanceRemaining = roundMoney(Math.max(0, existing.totalAmount - existing.advancePayment));
                }
                if (norm.doctorConsulted && existing.doctorConsulted.includes('Attending')) existing.doctorConsulted = norm.doctorConsulted;
                // Re-reconcile treatmentCharge
                const other = existing.consultationCharge + existing.xrayCharge + existing.pharmacyCharge +
                    existing.customCharges.reduce((s, c) => s + parseNum(c.amount), 0);
                existing.treatmentCharge = existing.totalAmount > other ? (existing.totalAmount - other) : 0;
                existing.treatmentRate = existing.treatmentNos > 0 && existing.treatmentCharge > 0 ? (existing.treatmentCharge / existing.treatmentNos) : existing.treatmentCharge;
            } else {
                invoices.push(norm);
            }
        });

        // 3a. Backfill missing patient OP / address from Invoices sheet before enriching invoices
        patients.forEach(p => {
            if (p.opNumber && p.address) return;
            const visitKeys = new Set(p.visits.map(v => cleanInvKey(v.invoiceNo)).filter(k => !isPlaceholderInvKey(k)));
            const matchingInv = invoices.find(inv => {
                const ik = cleanInvKey(inv.invoiceNo);
                if (!isPlaceholderInvKey(ik) && visitKeys.has(ik)) return true;
                return samePatientIdentity(p, { fullName: inv.fullName || inv.patientName, phone: inv.phone, opNumber: inv.opNumber });
            });
            if (matchingInv) {
                if (!p.opNumber && matchingInv.opNumber) p.opNumber = matchingInv.opNumber;
                if (!p.address && matchingInv.address) p.address = matchingInv.address;
            }
        });

        // 3b. Cross-enrich invoices from patients & visits, and harvest missing visit invoices
        patients.forEach(p => {
            p.visits.forEach(v => {
                const vKey = cleanInvKey(v.invoiceNo);
                const vTot = parseNum(v.totalAmount);
                let matchedInv = invoices.find(inv => {
                    const ik = cleanInvKey(inv.invoiceNo);
                    if (!isPlaceholderInvKey(vKey) && !isPlaceholderInvKey(ik)) {
                        return ik === vKey;
                    }
                    return v.date && inv.date && v.date === inv.date && Math.abs(inv.totalAmount - vTot) < 0.5 && samePatientIdentity(p, inv);
                });

                if (matchedInv) {
                    if (v.consultationCharge > 0 && matchedInv.consultationCharge <= 0) matchedInv.consultationCharge = v.consultationCharge;
                    if (v.xrayCharge > 0 && matchedInv.xrayCharge <= 0) matchedInv.xrayCharge = v.xrayCharge;
                    if (v.pharmacyCharge > 0 && matchedInv.pharmacyCharge <= 0) matchedInv.pharmacyCharge = v.pharmacyCharge;
                    if (v.customCharges && v.customCharges.length > 0 && matchedInv.customCharges.length === 0) matchedInv.customCharges = v.customCharges;
                    if (v.treatment && v.treatment !== 'Dental Treatment & Procedure') matchedInv.treatment = v.treatment;
                    // Copy advance, balance and mode together so a settled invoice never picks up an old balance.
                    const paySrc = hasPayInfo(matchedInv) ? matchedInv : (hasPayInfo(v) ? v : null);
                    if (paySrc) {
                        const adv = roundMoney(Math.max(0, parseNum(paySrc.advancePayment)));
                        const bal = (matchedInv.totalAmount > 0 && adv >= matchedInv.totalAmount)
                            ? 0
                            : (parseNum(paySrc.balanceRemaining) > 0
                                ? roundMoney(paySrc.balanceRemaining)
                                : roundMoney(Math.max(0, matchedInv.totalAmount - adv)));
                        const mode = paySrc.paymentMode || 'Cash';
                        [matchedInv, v].forEach(t => { t.advancePayment = adv; t.balanceRemaining = bal; t.paymentMode = mode; });
                    }
                    if (p.opNumber && !matchedInv.opNumber) matchedInv.opNumber = p.opNumber;
                    if (p.address && !matchedInv.address) matchedInv.address = p.address;
                    if (v.driveFileUrl && !matchedInv.driveFileUrl) matchedInv.driveFileUrl = v.driveFileUrl;

                    const other = matchedInv.consultationCharge + matchedInv.xrayCharge + matchedInv.pharmacyCharge +
                        matchedInv.customCharges.reduce((s, c) => s + parseNum(c.amount), 0);
                    matchedInv.treatmentCharge = matchedInv.totalAmount > other ? (matchedInv.totalAmount - other) : 0;
                    matchedInv.treatmentRate = matchedInv.treatmentNos > 0 && matchedInv.treatmentCharge > 0
                        ? (matchedInv.treatmentCharge / matchedInv.treatmentNos) : matchedInv.treatmentCharge;
                } else if (vTot > 0) {
                    const synthNo = !isPlaceholderInvKey(vKey)
                        ? v.invoiceNo
                        : ('INV-' + (v.timestamp ? digitsOnly(v.timestamp).slice(0, 8) : (v.date ? v.date.replace(/-/g, '') : 'RECORD')) + '-' + String(_autoInvSeq++).padStart(3, '0'));
                    const newInv = normalizeInvoiceRecord({
                        ...v,
                        invoiceNo: synthNo,
                        patientName: p.fullName,
                        fullName: p.fullName,
                        phone: p.phone,
                        address: v.address || p.address || p.email || '',
                        opNumber: v.opNumber || p.opNumber || ''
                    }, p);
                    if (newInv && parseNum(newInv.totalAmount) > 0 && !isDummyInvoice(newInv.invoiceNo, newInv.fullName, newInv.phone)) {
                        invoices.push(newInv);
                    }
                }
            });
        });

        // 4. Attach patient invoices back to each patient & sort everything newest first
        patients.forEach(p => {
            const pOpKey = normalizeOpKey(p.opNumber);
            const visitKeys = new Set(p.visits.map(v => cleanInvKey(v.invoiceNo)).filter(k => !isPlaceholderInvKey(k)));
            p.invoices = invoices.filter(inv => {
                if (parseNum(inv.totalAmount) <= 0) return false;
                const invOpKey = normalizeOpKey(inv.opNumber);
                if (pOpKey.length >= 2 && invOpKey.length >= 2 && pOpKey !== invOpKey) return false;
                const ik = cleanInvKey(inv.invoiceNo);
                if (!isPlaceholderInvKey(ik) && visitKeys.has(ik)) return true;
                return samePatientIdentity(p, inv);
            });
            p.invoices.sort((a, b) => {
                const kA = sortableDateTimeKey(a.timestamp || a.date || '');
                const kB = sortableDateTimeKey(b.timestamp || b.date || '');
                if (kB !== kA) return kB.localeCompare(kA);
                return (b.invoiceNo || '').localeCompare(a.invoiceNo || '');
            });
            p.visits.sort((a, b) => {
                const kA = sortableDateTimeKey(a.timestamp || a.appointmentDate || a.date || '');
                const kB = sortableDateTimeKey(b.timestamp || b.appointmentDate || b.date || '');
                if (kB !== kA) return kB.localeCompare(kA);
                return (b.invoiceNo || '').localeCompare(a.invoiceNo || '');
            });
            p.visitsCount = p.visits.length || 1;
            const visitTotal = roundMoney(p.visits.reduce((s, v) => s + parseNum(v.totalAmount), 0));
            const invTotal = roundMoney(p.invoices.reduce((s, i) => s + parseNum(i.totalAmount), 0));
            p.totalBilled = Math.max(visitTotal, invTotal);
            const newestVisitKey = p.visits.length > 0 ? sortableDateTimeKey(p.visits[0].timestamp || p.visits[0].date) : '';
            if (newestVisitKey && (!p.latestVisit || newestVisitKey > sortableDateTimeKey(p.latestVisit))) {
                p.latestVisit = p.visits[0].timestamp || p.visits[0].date || p.latestVisit;
            }
        });

        patients.sort((a, b) => {
            const kA = sortableDateTimeKey(a.latestVisit || (a.visits[0] && (a.visits[0].timestamp || a.visits[0].appointmentDate || a.visits[0].date)) || a.firstVisit);
            const kB = sortableDateTimeKey(b.latestVisit || (b.visits[0] && (b.visits[0].timestamp || b.visits[0].appointmentDate || b.visits[0].date)) || b.firstVisit);
            return kB.localeCompare(kA);
        });
        invoices.sort((a, b) => {
            const kA = sortableDateTimeKey(a.timestamp || a.date || '');
            const kB = sortableDateTimeKey(b.timestamp || b.date || '');
            if (kB !== kA) return kB.localeCompare(kA);
            return (b.invoiceNo || '').localeCompare(a.invoiceNo || '');
        });

        return { patients, invoices };
    }

    const visitYmd = v => normalizeYmd(v.appointmentDate || v.date || v.timestamp);
    const isUnbilledVisit = v => parseNum(v.totalAmount) <= 0 && isPlaceholderInvKey(cleanInvKey(v.invoiceNo));
    function sameDoctor(a, b) {
        const key = d => String(d || '').replace(/\s*\(.*?\)/g, '').trim().toLowerCase();
        return !key(a) || !key(b) || key(a) === key(b);
    }

    /**
     * True when two records describe one visit: the old backend saved every change as another row with the same
     * registration time, and one patient can be registered twice for the same doctor and day.
     * Must match _isSameVisit in the app's storage_service.dart.
     */
    function isSameVisit(a, b) {
        const aId = String(a.visitId || '').trim(), bId = String(b.visitId || '').trim();
        if (!isUnbilledVisit(a) && !isUnbilledVisit(b)) return false;
        if (aId && aId === bId) return true;
        const saved = v => { const k = sortableDateTimeKey(v.timestamp); return k.endsWith(' 00:00:00') ? '' : k; };
        if (!(aId && bId) && saved(a) && saved(a) === saved(b)) return true;
        return isUnbilledVisit(a) && isUnbilledVisit(b) && Boolean(visitYmd(a)) && visitYmd(a) === visitYmd(b) &&
            visitStatusPriority(a.visitStatus) === visitStatusPriority(b.visitStatus) && sameDoctor(a.doctorConsulted, b.doctorConsulted);
    }

    function mergeSameVisit(a, b) {
        const keepB = isUnbilledVisit(a) !== isUnbilledVisit(b) ? isUnbilledVisit(a) : (!a.visitId && Boolean(b.visitId));
        const main = keepB ? b : a, copy = keepB ? a : b;
        // The copy whose date was moved away from the registration day holds the newer appointment date.
        const registered = normalizeYmd(main.timestamp);
        const date = main.visitId && !copy.visitId ? visitYmd(main)
            : copy.visitId && !main.visitId ? visitYmd(copy)
            : visitYmd(b) && visitYmd(b) !== registered ? visitYmd(b) : visitYmd(a);
        const merged = { ...main, date: date || main.date, appointmentDate: date || main.appointmentDate, visitId: main.visitId || copy.visitId || '' };
        ['chiefComplaint', 'diseaseHistory', 'doctorConsulted', 'medicalHistory', 'drugAllergies', 'treatment', 'timestamp'].forEach(f => {
            if (!merged[f] && copy[f]) merged[f] = copy[f];
        });
        if (visitStatusPriority(copy.visitStatus) > visitStatusPriority(main.visitStatus)) merged.visitStatus = copy.visitStatus;
        // Remembered so that finishing this visit also finishes its copies in the sheet.
        const ids = [copy.visitId, ...(main.mergedVisitIds || []), ...(copy.mergedVisitIds || [])].filter(id => id && id !== merged.visitId);
        if (ids.length) merged.mergedVisitIds = [...new Set(ids)];
        return merged;
    }

    function mergeDuplicateVisits(visits) {
        let list = visits, before;
        do {
            before = list.length;
            list = list.reduce((out, v) => {
                const at = out.findIndex(o => isSameVisit(o, v));
                if (at < 0) out.push(v);
                else out[at] = mergeSameVisit(out[at], v);
                return out;
            }, []);
        } while (list.length < before);
        // Copies without an ID, or already removed, of a visit the doctor has finished.
        return list.filter(v => !(isUnbilledVisit(v) && list.some(w => w !== v && visitYmd(w) === visitYmd(v) && sameDoctor(w.doctorConsulted, v.doctorConsulted) &&
            ((!v.visitId && visitStatusPriority(v.visitStatus) === 0 && (!isUnbilledVisit(w) || visitStatusPriority(w.visitStatus) > 0)) ||
                (visitStatusPriority(v.visitStatus) === 3 && !isUnbilledVisit(w))))));
    }

    /** The waiting visit this patient already has with this doctor on this date, if any. */
    function findPendingVisit({ opNumber = '', phone = '', fullName = '', date = '', doctor = '' } = {}) {
        const ymd = normalizeYmd(date);
        const pat = getCachedSnapshot().patients.find(p => samePatientIdentity(p, { opNumber, phone, fullName }));
        return ((pat && pat.visits) || []).find(v => v.visitId && isUnbilledVisit(v) && visitStatusPriority(v.visitStatus) === 0 &&
            visitYmd(v) === ymd && sameDoctor(v.doctorConsulted, doctor)) || null;
    }

    /** Closes the hidden copies of a visit that is being completed, billed, removed or moved. */
    function closeDuplicateVisits({ visitId = '', opNumber = '', phone = '', fullName = '' } = {}) {
        if (!visitId) return;
        const pat = getCachedSnapshot().patients.find(p => samePatientIdentity(p, { opNumber, phone, fullName }));
        const visit = ((pat && pat.visits) || []).find(v => v.visitId === visitId);
        const ids = (visit && visit.mergedVisitIds) || [];
        if (!ids.length) return;
        const stored = readJsonStorage(STORAGE_KEYS.patients, []);
        stored.forEach(p => {
            if (!samePatientIdentity(p, { opNumber, phone, fullName }) || !Array.isArray(p.visits)) return;
            p.visits = p.visits.filter(v => !ids.includes(v.visitId));
            p.visits.forEach(v => { if (v.visitId === visitId) delete v.mergedVisitIds; });
        });
        writeJsonStorage(STORAGE_KEYS.patients, stored);
        writeJsonStorage(STORAGE_KEYS.pendingIntakes, readJsonStorage(STORAGE_KEYS.pendingIntakes, []).filter(i => !i || !ids.includes(i.visitId)));
        ids.forEach(id => {
            const change = { visitId: id, opNumber, phone, fullName, visitDate: '', visitStatus: 'Removed' };
            saveVisitStatusOverride(change);
            queuePendingRegistration({ action: 'updatePatientVisitStatus', duplicateOnly: true, ...change });
        });
        flushPendingRegistrations().catch(() => {});
    }

    /** The booking registration makes by itself, as long as nobody has given it a real time. */
    function isAutoBooking(a) {
        return String(a.notes || '').includes('Scheduled via Registration') && /^10:00(:00)?( am)?$/i.test(String(a.time || '10:00').trim());
    }

    /**
     * One card per patient, doctor and day. The booking made by hand is kept rather than the automatic 10:00 one, and the
     * other bookings' IDs stay in duplicateIds. Cancelled and completed bookings are left alone.
     */
    function mergeDuplicateAppointments(list) {
        const open = a => !/^(cancelled|canceled|completed)$/i.test(String(a.status || '').trim());
        const auto = isAutoBooking;
        const local = a => String(a.appointmentId || '').startsWith('APT-LOCAL-');
        return (Array.isArray(list) ? list : []).reduce((out, a) => {
            const at = !a || !open(a) ? -1 : out.findIndex(o => o && open(o) && normalizeYmd(o.date) === normalizeYmd(a.date) &&
                sameDoctor(o.doctor, a.doctor) && samePatientIdentity(
                    { fullName: o.patientName, phone: o.phone }, { fullName: a.patientName, phone: a.phone }));
            if (at < 0) { out.push(a); return out; }
            const o = out[at];
            const keepNew = auto(o) !== auto(a) ? auto(o) : (local(o) && !local(a));
            const main = keepNew ? a : o, copy = keepNew ? o : a;
            const ids = [...(main.duplicateIds || []), ...(copy.duplicateIds || []), copy.appointmentId].filter(id => id && id !== main.appointmentId);
            out[at] = { ...main, duplicateIds: [...new Set(ids)] };
            return out;
        }, []);
    }

    function deduplicatePatientVisits(patients) {
        if (!Array.isArray(patients)) return;
        patients.forEach(p => {
            if (!p || !Array.isArray(p.visits) || p.visits.length <= 1) return;
            p.visits = mergeDuplicateVisits(p.visits);
            p.visitsCount = p.visits.length;
            p.totalBilled = roundMoney(p.visits.reduce((s, v) => s + parseNum(v.totalAmount), 0));
            const billedVisits = p.visits.filter(v => parseNum(v.totalAmount) > 0 || !isPlaceholderInvKey(cleanInvKey(v.invoiceNo)));
            if (!billedVisits.length) return;
            const billedVisitIds = new Set(billedVisits.map(v => String(v.visitId || '').trim()).filter(Boolean));
            const billedDates = new Set(billedVisits.map(v => normalizeYmd(v.appointmentDate || v.date || v.timestamp)).filter(Boolean));

            const filtered = p.visits.filter(v => {
                const isUnbilled = parseNum(v.totalAmount) <= 0 && isPlaceholderInvKey(cleanInvKey(v.invoiceNo));
                if (!isUnbilled) return true;
                const vid = String(v.visitId || '').trim();
                const vd = normalizeYmd(v.appointmentDate || v.date || v.timestamp);
                if (vid && billedVisitIds.has(vid)) return false;
                if (!vid && vd && billedDates.has(vd)) return false;
                return true;
            });
            if (filtered.length !== p.visits.length) {
                p.visits = filtered;
                p.visitsCount = filtered.length || 1;
                p.totalBilled = roundMoney(filtered.reduce((s, v) => s + parseNum(v.totalAmount), 0));
            }
        });
    }

    function saveVisitStatusOverride(override) {
        if (!override) return;
        const list = readJsonStorage(STORAGE_KEYS.visitStatusOverrides, []);
        const normInv = cleanInvKey(override.invoiceNo || '');
        const normDate = normalizeYmd(override.visitDate || '');
        const entry = {
            visitId: String(override.visitId || '').trim(),
            invoiceNo: !isPlaceholderInvKey(normInv) ? String(override.invoiceNo || '').trim() : '',
            opNumber: String(override.opNumber || '').trim(),
            phone: String(override.phone || '').trim(),
            fullName: String(override.fullName || '').trim(),
            visitDate: normDate,
            visitStatus: String(override.visitStatus || 'Completed').trim(),
            updatedAt: Date.now()
        };
        const idx = list.findIndex(item => {
            if (entry.visitId && item.visitId && item.visitId === entry.visitId) return true;
            // Two known visits, or a change without a date, must not replace what was saved for another visit.
            if (entry.visitId && (item.visitId || !entry.visitDate)) return false;
            const itemInv = cleanInvKey(item.invoiceNo || '');
            if (entry.invoiceNo && !isPlaceholderInvKey(itemInv) && itemInv === cleanInvKey(entry.invoiceNo)) return true;
            return samePatientIdentity(item, entry) && (!entry.visitDate || !item.visitDate || item.visitDate === entry.visitDate);
        });
        if (idx >= 0) list[idx] = entry;
        else list.push(entry);
        writeJsonStorage(STORAGE_KEYS.visitStatusOverrides, list.slice(-300));
    }

    function savePendingIntakeVisit(visitEntry) {
        if (!visitEntry) return;
        const list = readJsonStorage(STORAGE_KEYS.pendingIntakes, []);
        const vid = String(visitEntry.visitId || '').trim();
        const normDate = normalizeYmd(visitEntry.appointmentDate || visitEntry.date || visitEntry.timestamp) || localDateYmd();
        const entry = {
            visitId: vid,
            date: normDate,
            appointmentDate: normDate,
            timestamp: visitEntry.timestamp || localTimestampStr(),
            opNumber: String(visitEntry.opNumber || '').trim(),
            fullName: String(visitEntry.fullName || '').trim(),
            phone: String(visitEntry.phone || '').trim(),
            address: String(visitEntry.address || '').trim(),
            email: String(visitEntry.email || '').trim(),
            dob: String(visitEntry.dob || '').trim(),
            age: visitEntry.age || '',
            gender: String(visitEntry.gender || '').trim(),
            doctorConsulted: String(visitEntry.doctorConsulted || 'Dr. Jeswin Jose BDS').trim(),
            medicalHistory: String(visitEntry.medicalHistory || '').trim(),
            drugAllergies: String(visitEntry.drugAllergies || '').trim(),
            chiefComplaint: String(visitEntry.chiefComplaint || '').trim(),
            diseaseHistory: String(visitEntry.diseaseHistory || visitEntry.chiefComplaint || '').trim(),
            visitStatus: 'Pending',
            createdAt: Date.now()
        };
        const idx = list.findIndex(it => vid && it.visitId && it.visitId === vid);
        if (idx >= 0) list[idx] = entry;
        else list.push(entry);
        writeJsonStorage(STORAGE_KEYS.pendingIntakes, list.slice(-200));
    }

    function removePendingIntakeVisit({ visitId = '', invoiceNo = '', opNumber = '', phone = '', fullName = '', visitDate = '' } = {}) {
        const list = readJsonStorage(STORAGE_KEYS.pendingIntakes, []);
        if (!Array.isArray(list) || list.length === 0) return;
        const targetVid = String(visitId || '').trim();
        const normDate = normalizeYmd(visitDate);
        let removed = false;
        const next = list.filter(it => {
            if (targetVid && it.visitId && it.visitId === targetVid) {
                removed = true;
                return false;
            }
            return true;
        });
        if (!removed && (opNumber || phone || fullName)) {
            const matchIdx = next.findIndex(it =>
                !(targetVid && it.visitId) &&
                samePatientIdentity(it, { opNumber, phone, fullName }) &&
                (!normDate || !it.date || it.date === normDate)
            );
            if (matchIdx >= 0) next.splice(matchIdx, 1);
        }
        writeJsonStorage(STORAGE_KEYS.pendingIntakes, next);
    }

    function applyPendingIntakeVisits(patients) {
        if (!Array.isArray(patients)) return;
        const list = readJsonStorage(STORAGE_KEYS.pendingIntakes, []);
        if (!Array.isArray(list) || list.length === 0) return;
        const savedOverrides = readJsonStorage(STORAGE_KEYS.visitStatusOverrides, []);
        const claimedVisitKeys = new Set();
        const remainingIntakes = [];

        list.forEach(pi => {
            if (!pi) return;
            const piVid = String(pi.visitId || '').trim();
            const piDate = normalizeYmd(pi.date || pi.timestamp);

            const hasExplicitOverride = Array.isArray(savedOverrides) && savedOverrides.some(ov =>
                piVid && ov && ov.visitId && ov.visitId === piVid
            );
            if (hasExplicitOverride) return;

            let pat = patients.find(p => samePatientIdentity(p, pi));
            if (!pat) {
                const newVisit = {
                    visitId: piVid,
                    visitStatus: 'Pending',
                    timestamp: pi.timestamp || piDate,
                    date: pi.appointmentDate || piDate,
                    appointmentDate: pi.appointmentDate || piDate,
                    fullName: pi.fullName,
                    phone: pi.phone,
                    address: pi.address || pi.email || '',
                    email: pi.email || pi.address || '',
                    dob: pi.dob || '',
                    opNumber: pi.opNumber || '',
                    doctorConsulted: cleanDoctor(pi.doctorConsulted) || 'Dr. Jeswin Jose BDS',
                    medicalHistory: pi.medicalHistory || '',
                    drugAllergies: pi.drugAllergies || '',
                    chiefComplaint: pi.chiefComplaint || '',
                    diseaseHistory: pi.diseaseHistory || pi.chiefComplaint || '',
                    treatment: '',
                    treatmentCharge: 0,
                    treatmentNos: 1,
                    treatmentRate: 0,
                    consultationCharge: 0,
                    xrayCharge: 0,
                    pharmacyCharge: 0,
                    customCharges: [],
                    totalAmount: 0,
                    advancePayment: 0,
                    balanceRemaining: 0,
                    paymentMode: 'Cash',
                    invoiceNo: '',
                    driveFileUrl: ''
                };
                patients.unshift({
                    fullName: pi.fullName || 'Patient',
                    phone: pi.phone || '',
                    email: pi.email || pi.address || '',
                    address: pi.address || pi.email || '',
                    dob: pi.dob || '',
                    age: extractAgeFromDob(pi.dob, pi.age),
                    opNumber: pi.opNumber || '',
                    gender: pi.gender || 'Not Specified',
                    doctorConsulted: cleanDoctor(pi.doctorConsulted) || 'Dr. Jeswin Jose BDS',
                    medicalHistory: pi.medicalHistory || '',
                    drugAllergies: pi.drugAllergies || '',
                    chiefComplaint: pi.chiefComplaint || '',
                    diseaseHistory: pi.diseaseHistory || '',
                    latestVisit: pi.timestamp || piDate,
                    firstVisit: pi.timestamp || piDate,
                    visitsCount: 1,
                    totalBilled: 0,
                    visits: [newVisit],
                    invoices: []
                });
                remainingIntakes.push(pi);
                return;
            }

            const visits = Array.isArray(pat.visits) ? pat.visits : (pat.visits = []);
            if (piVid) {
                const exactV = visits.find(v => v.visitId === piVid);
                if (exactV) {
                    if (visitStatusPriority(exactV.visitStatus) >= 1) {
                        return;
                    }
                    exactV.visitStatus = 'Pending';
                    remainingIntakes.push(pi);
                    return;
                }
            }

            const unbilledCloudV = visits.find((v, vIdx) => {
                const key = `${pat.opNumber || pat.phone || pat.fullName}_${vIdx}`;
                if (claimedVisitKeys.has(key)) return false;
                if (v.visitId && piVid && v.visitId !== piVid) return false;
                const vInvKey = cleanInvKey(v.invoiceNo);
                const ovForCloudInv = Array.isArray(savedOverrides) && !isPlaceholderInvKey(vInvKey) &&
                    savedOverrides.some(ov => ov && cleanInvKey(ov.invoiceNo) === vInvKey);
                if (ovForCloudInv) return false;
                const vd = normalizeYmd(v.date || v.timestamp);
                const tot = parseNum(v.totalAmount);
                return (!piDate || !vd || vd === piDate) && tot <= 0 && visitStatusPriority(v.visitStatus) < 2;
            });

            if (unbilledCloudV) {
                const idxUsed = visits.indexOf(unbilledCloudV);
                claimedVisitKeys.add(`${pat.opNumber || pat.phone || pat.fullName}_${idxUsed}`);
                if (!unbilledCloudV.visitId && piVid) unbilledCloudV.visitId = piVid;
                unbilledCloudV.visitStatus = 'Pending';
                if (!unbilledCloudV.chiefComplaint && pi.chiefComplaint) unbilledCloudV.chiefComplaint = pi.chiefComplaint;
                remainingIntakes.push(pi);
            } else {
                visits.unshift({
                    visitId: piVid,
                    visitStatus: 'Pending',
                    timestamp: pi.timestamp || piDate,
                    date: pi.appointmentDate || piDate,
                    appointmentDate: pi.appointmentDate || piDate,
                    fullName: pat.fullName || pi.fullName,
                    phone: pat.phone || pi.phone,
                    address: pat.address || pi.address || '',
                    email: pat.email || pi.email || '',
                    dob: pat.dob || pi.dob || '',
                    opNumber: pat.opNumber || pi.opNumber || '',
                    doctorConsulted: cleanDoctor(pi.doctorConsulted) || pat.doctorConsulted || 'Dr. Jeswin Jose BDS',
                    medicalHistory: pat.medicalHistory || pi.medicalHistory || '',
                    drugAllergies: pat.drugAllergies || pi.drugAllergies || '',
                    chiefComplaint: pi.chiefComplaint || '',
                    diseaseHistory: pi.diseaseHistory || pi.chiefComplaint || '',
                    treatment: '',
                    treatmentCharge: 0,
                    treatmentNos: 1,
                    treatmentRate: 0,
                    consultationCharge: 0,
                    xrayCharge: 0,
                    pharmacyCharge: 0,
                    customCharges: [],
                    totalAmount: 0,
                    advancePayment: 0,
                    balanceRemaining: 0,
                    paymentMode: 'Cash',
                    invoiceNo: '',
                    driveFileUrl: ''
                });
                pat.visitsCount = visits.length;
                if (pi.timestamp && (!pat.latestVisit || pi.timestamp > pat.latestVisit)) {
                    pat.latestVisit = pi.timestamp;
                }
                remainingIntakes.push(pi);
            }
        });

        writeJsonStorage(STORAGE_KEYS.pendingIntakes, remainingIntakes.slice(-200));
    }

    function applyVisitStatusOverrides(patients, extraUpdates = []) {
        if (!Array.isArray(patients) || patients.length === 0) return;
        const savedOverrides = readJsonStorage(STORAGE_KEYS.visitStatusOverrides, []);
        const allOverrides = [
            ...(Array.isArray(savedOverrides) ? savedOverrides : []),
            ...(Array.isArray(extraUpdates) ? extraUpdates : [])
        ];
        allOverrides.forEach(su => {
            if (!su) return;
            const targetStatus = String(su.visitStatus || 'Completed').trim();
            const pIdx = patients.findIndex(p => samePatientIdentity(p, su));
            if (pIdx < 0) return;
            const pat = patients[pIdx];
            const visits = Array.isArray(pat.visits) ? [...pat.visits] : [];
            const targetInvKey = cleanInvKey(su.invoiceNo || '');
            const targetDate = normalizeYmd(su.visitDate || '');
            let vIdx = -1;
            if (su.visitId) vIdx = visits.findIndex(v => v.visitId === su.visitId);
            if (vIdx < 0 && !isPlaceholderInvKey(targetInvKey)) {
                vIdx = visits.findIndex(v => cleanInvKey(v.invoiceNo) === targetInvKey);
            }
            if (vIdx < 0 && targetDate) {
                vIdx = visits.findIndex(v => {
                    if (su.visitId && v.visitId && v.visitId !== su.visitId) return false;
                    if (!su.visitId && isPlaceholderInvKey(targetInvKey) && v.visitId) return false;
                    const vd = normalizeYmd(v.date || v.timestamp);
                    return vd === targetDate && visitStatusPriority(v.visitStatus) < visitStatusPriority(targetStatus);
                });
                if (vIdx < 0) {
                    vIdx = visits.findIndex(v => {
                        if (su.visitId && v.visitId && v.visitId !== su.visitId) return false;
                        if (!su.visitId && isPlaceholderInvKey(targetInvKey) && v.visitId) return false;
                        return normalizeYmd(v.date || v.timestamp) === targetDate;
                    });
                }
            }
            if (vIdx < 0 && visits.length > 0 && !su.visitId && isPlaceholderInvKey(targetInvKey) && !targetDate) {
                vIdx = visits.findIndex(v => !v.visitId);
            }
            if (vIdx >= 0) {
                if (visitStatusPriority(targetStatus) >= visitStatusPriority(visits[vIdx].visitStatus)) {
                    visits[vIdx] = { ...visits[vIdx], visitStatus: targetStatus };
                }
                pat.visits = visits;
            } else if (visits.length === 0) {
                pat.visits = [{
                    visitId: su.visitId || '',
                    timestamp: pat.latestVisit || '',
                    date: targetDate || normalizeYmd(pat.latestVisit) || localDateYmd(),
                    doctorConsulted: pat.doctorConsulted || '',
                    chiefComplaint: pat.chiefComplaint || pat.diseaseHistory || '',
                    diseaseHistory: pat.diseaseHistory || '',
                    treatment: '',
                    invoiceNo: su.invoiceNo || '',
                    totalAmount: parseNum(pat.totalBilled),
                    visitStatus: targetStatus
                }];
            }
        });
    }

    function saveAppointmentDateOverride(override) {
        if (!override || !override.appointmentDate) return;
        const list = readJsonStorage(STORAGE_KEYS.appointmentDateOverrides, []);
        const normAppt = normalizeYmd(override.appointmentDate);
        if (!normAppt) return;
        const entry = {
            visitId: String(override.visitId || '').trim(),
            invoiceNo: !isPlaceholderInvKey(cleanInvKey(override.invoiceNo || '')) ? String(override.invoiceNo || '').trim() : '',
            opNumber: String(override.opNumber || '').trim(),
            phone: String(override.phone || '').trim(),
            fullName: String(override.fullName || '').trim(),
            previousDate: normalizeYmd(override.previousDate || ''),
            appointmentDate: normAppt,
            updatedAt: Date.now()
        };
        const idx = list.findIndex(item => {
            if (entry.visitId && item.visitId && item.visitId === entry.visitId) return true;
            const itemInv = cleanInvKey(item.invoiceNo || '');
            if (entry.invoiceNo && !isPlaceholderInvKey(itemInv) && itemInv === cleanInvKey(entry.invoiceNo)) return true;
            return samePatientIdentity(item, entry) && (!entry.previousDate || !item.previousDate || item.previousDate === entry.previousDate);
        });
        if (idx >= 0) list[idx] = entry;
        else list.push(entry);
        writeJsonStorage(STORAGE_KEYS.appointmentDateOverrides, list.slice(-300));
    }

    function applyAppointmentDateOverrides(patients, extraUpdates = []) {
        if (!Array.isArray(patients) || patients.length === 0) return;
        const saved = readJsonStorage(STORAGE_KEYS.appointmentDateOverrides, []);
        const all = [
            ...(Array.isArray(saved) ? saved : []),
            ...(Array.isArray(extraUpdates) ? extraUpdates : [])
        ];
        all.forEach(ov => {
            if (!ov) return;
            const targetAppt = normalizeYmd(ov.appointmentDate || '');
            if (!targetAppt) return;
            const pIdx = patients.findIndex(p => samePatientIdentity(p, ov));
            if (pIdx < 0) return;
            const pat = patients[pIdx];
            const visits = Array.isArray(pat.visits) ? [...pat.visits] : [];
            const targetInvKey = cleanInvKey(ov.invoiceNo || '');
            const prevDate = normalizeYmd(ov.previousDate || '');
            let vIdx = -1;
            if (ov.visitId) vIdx = visits.findIndex(v => v.visitId === ov.visitId);
            if (vIdx < 0 && !isPlaceholderInvKey(targetInvKey)) {
                vIdx = visits.findIndex(v => cleanInvKey(v.invoiceNo) === targetInvKey);
            }
            if (vIdx < 0 && prevDate) {
                vIdx = visits.findIndex(v => !v.visitId && normalizeYmd(v.appointmentDate || v.date || v.timestamp) === prevDate);
            }
            if (vIdx >= 0) {
                visits[vIdx] = {
                    ...visits[vIdx],
                    appointmentDate: targetAppt,
                    date: targetAppt,
                    lastVisitDate: targetAppt
                };
                pat.visits = visits;
            }
        });
    }

    function savePaymentDetailsOverride(record) {
        if (!record) return;
        const adv = roundMoney(Math.max(0, parseNum(record.advancePayment)));
        const bal = roundMoney(Math.max(0, parseNum(record.balanceRemaining)));
        const tot = roundMoney(Math.max(0, parseNum(record.totalAmount)));
        const invKey = cleanInvKey(record.invoiceNo || record.id || '');
        const vid = String(record.visitId || '').trim();
        if (!vid && isPlaceholderInvKey(invKey) && adv <= 0 && bal <= 0) return;

        const list = readJsonStorage(STORAGE_KEYS.paymentDetailsOverrides, []);
        const entry = {
            visitId: vid,
            invoiceNo: !isPlaceholderInvKey(invKey) ? String(record.invoiceNo || record.id || '').trim() : '',
            opNumber: String(record.opNumber || '').trim(),
            phone: String(record.phone || '').trim(),
            fullName: String(record.fullName || record.patientName || '').trim(),
            visitDate: normalizeYmd(record.date || record.timestamp || ''),
            totalAmount: tot,
            advancePayment: adv,
            balanceRemaining: bal,
            paymentMode: String(record.paymentMode || '').trim(),
            updatedAt: Date.now()
        };
        const idx = list.findIndex(item => {
            if (!item) return false;
            if (entry.visitId && item.visitId && item.visitId === entry.visitId) return true;
            const itemInv = cleanInvKey(item.invoiceNo || '');
            if (entry.invoiceNo && !isPlaceholderInvKey(itemInv) && itemInv === cleanInvKey(entry.invoiceNo)) return true;
            return samePatientIdentity(item, entry) &&
                (!entry.visitDate || !item.visitDate || item.visitDate === entry.visitDate) &&
                Math.abs(parseNum(item.totalAmount) - entry.totalAmount) < 1.0;
        });
        if (idx >= 0) list[idx] = entry;
        else list.push(entry);
        writeJsonStorage(STORAGE_KEYS.paymentDetailsOverrides, list.slice(-300));
    }

    function applyPaymentDetailsOverrides(patients, invoices) {
        const list = readJsonStorage(STORAGE_KEYS.paymentDetailsOverrides, []);
        if (!Array.isArray(list) || list.length === 0) return;
        const now = Date.now();
        const recentWindowMs = 10 * 60 * 1000;
        const remaining = [];

        const matchesOv = (ov, target) => {
            if (!ov || !target) return false;
            const ovInv = cleanInvKey(ov.invoiceNo || '');
            const tInv = cleanInvKey(target.invoiceNo || target.id || '');
            if (!isPlaceholderInvKey(ovInv) && !isPlaceholderInvKey(tInv)) {
                return ovInv === tInv;
            }
            if (ov.visitId && target.visitId && ov.visitId === target.visitId) return true;
            if (!samePatientIdentity(ov, target)) return false;
            const tDate = normalizeYmd(target.date || target.timestamp || '');
            const tTot = parseNum(target.totalAmount);
            return (!ov.visitDate || !tDate || ov.visitDate === tDate) &&
                (ov.totalAmount <= 0 || tTot <= 0 || Math.abs(ov.totalAmount - tTot) < 1.0);
        };

        list.forEach(ov => {
            if (!ov) return;
            const ovAdv = roundMoney(Math.max(0, parseNum(ov.advancePayment)));
            const ovBal = roundMoney(Math.max(0, parseNum(ov.balanceRemaining)));
            const isRecent = (now - (parseNum(ov.updatedAt) || 0)) < recentWindowMs;
            let matchedCloudExact = false;

            if (Array.isArray(invoices)) {
                invoices.forEach(inv => {
                    if (!matchesOv(ov, inv)) return;
                    const cAdv = roundMoney(Math.max(0, parseNum(inv.advancePayment)));
                    const cBal = roundMoney(Math.max(0, parseNum(inv.balanceRemaining)));
                    if (Math.abs(cAdv - ovAdv) < 0.01 && Math.abs(cBal - ovBal) < 0.01) {
                        matchedCloudExact = true;
                        return;
                    }
                    if ((cAdv === 0 && cBal === 0 && (ovAdv > 0 || ovBal > 0)) || isRecent) {
                        inv.advancePayment = ovAdv;
                        inv.balanceRemaining = ovBal;
                        if (ov.paymentMode && inv.paymentMode === 'Cash' && ov.paymentMode !== 'Cash') {
                            inv.paymentMode = ov.paymentMode;
                        }
                    }
                });
            }

            if (Array.isArray(patients)) {
                patients.forEach(pat => {
                    if (!samePatientIdentity(pat, ov)) return;
                    const visits = Array.isArray(pat.visits) ? pat.visits : [];
                    visits.forEach(v => {
                        const vCandidate = { ...v, fullName: pat.fullName, phone: pat.phone, opNumber: v.opNumber || pat.opNumber };
                        if (!matchesOv(ov, vCandidate)) return;
                        const cAdv = roundMoney(Math.max(0, parseNum(v.advancePayment)));
                        const cBal = roundMoney(Math.max(0, parseNum(v.balanceRemaining)));
                        if (Math.abs(cAdv - ovAdv) < 0.01 && Math.abs(cBal - ovBal) < 0.01) {
                            matchedCloudExact = true;
                            return;
                        }
                        if ((cAdv === 0 && cBal === 0 && (ovAdv > 0 || ovBal > 0)) || isRecent) {
                            v.advancePayment = ovAdv;
                            v.balanceRemaining = ovBal;
                            if (ov.paymentMode && (!v.paymentMode || v.paymentMode === 'Cash') && ov.paymentMode !== 'Cash') {
                                v.paymentMode = ov.paymentMode;
                            }
                        }
                    });
                    const patInvs = Array.isArray(pat.invoices) ? pat.invoices : [];
                    patInvs.forEach(inv => {
                        if (!matchesOv(ov, inv)) return;
                        const cAdv = roundMoney(Math.max(0, parseNum(inv.advancePayment)));
                        const cBal = roundMoney(Math.max(0, parseNum(inv.balanceRemaining)));
                        if ((cAdv === 0 && cBal === 0 && (ovAdv > 0 || ovBal > 0)) || isRecent) {
                            inv.advancePayment = ovAdv;
                            inv.balanceRemaining = ovBal;
                            if (ov.paymentMode && inv.paymentMode === 'Cash' && ov.paymentMode !== 'Cash') {
                                inv.paymentMode = ov.paymentMode;
                            }
                        }
                    });
                });
            }

            if (!matchedCloudExact && (ovAdv > 0 || ovBal > 0 || isRecent)) {
                remaining.push(ov);
            }
        });

        writeJsonStorage(STORAGE_KEYS.paymentDetailsOverrides, remaining.slice(-300));
    }

    function resolveInvoicePaymentDetails(rawInv, fallbackPatient) {
        if (!rawInv) return null;
        const localPatients = readJsonStorage(STORAGE_KEYS.patients, []);
        const p = fallbackPatient ||
            localPatients.find(pat => samePatientIdentity(pat, {
                fullName: rawInv.fullName || rawInv.patientName || '',
                phone: rawInv.phone || '',
                opNumber: rawInv.opNumber || ''
            })) ||
            {};
        const invKey = cleanInvKey(rawInv.invoiceNo || rawInv.id);
        const validKey = !isPlaceholderInvKey(invKey);
        const localInvs = readJsonStorage(STORAGE_KEYS.invoices, []);
        const rawDate = normalizeYmd(rawInv.date || rawInv.timestamp || '');
        const rawTot = parseNum(rawInv.totalAmount);

        const richInv = (validKey && localInvs.find(i => cleanInvKey(i.invoiceNo || i.id) === invKey)) ||
            localInvs.find(i => {
                const ik = cleanInvKey(i.invoiceNo || i.id);
                if (validKey && !isPlaceholderInvKey(ik) && ik !== invKey) return false;
                return samePatientIdentity(i, {
                    fullName: rawInv.fullName || rawInv.patientName || p.fullName || '',
                    phone: rawInv.phone || p.phone || '',
                    opNumber: rawInv.opNumber || p.opNumber || ''
                }) && (!rawDate || !normalizeYmd(i.date || i.timestamp || '') || normalizeYmd(i.date || i.timestamp || '') === rawDate) &&
                    (rawTot <= 0 || Math.abs(parseNum(i.totalAmount) - rawTot) < 1.0);
            });

        const pVisits = Array.isArray(p.visits) ? p.visits : [];
        const matchedVisit = pVisits.find(v => {
            const vk = cleanInvKey(v.invoiceNo);
            if (validKey && !isPlaceholderInvKey(vk)) return vk === invKey;
            const vd = normalizeYmd(v.date || v.appointmentDate || v.timestamp || '');
            return rawDate && vd && rawDate === vd && (rawTot <= 0 || Math.abs(parseNum(v.totalAmount) - rawTot) < 1.0);
        }) || pVisits.find(v => {
            const vk = cleanInvKey(v.invoiceNo);
            if (validKey && !isPlaceholderInvKey(vk) && vk !== invKey) return false;
            return rawTot > 0 && Math.abs(parseNum(v.totalAmount) - rawTot) < 1.0 && parseNum(v.advancePayment) > 0;
        }) || (pVisits.length === 1 && !(validKey && !isPlaceholderInvKey(cleanInvKey(pVisits[0].invoiceNo)) && cleanInvKey(pVisits[0].invoiceNo) !== invKey) && (rawTot <= 0 || Math.abs(parseNum(pVisits[0].totalAmount) - rawTot) < 1.0) ? pVisits[0] : null);

        const pInvs = Array.isArray(p.invoices) ? p.invoices : [];
        const patInv = (validKey && pInvs.find(i => cleanInvKey(i.invoiceNo || i.id) === invKey)) ||
            pInvs.find(i => {
                const ik = cleanInvKey(i.invoiceNo || i.id);
                if (validKey && !isPlaceholderInvKey(ik) && ik !== invKey) return false;
                return (rawTot <= 0 || Math.abs(parseNum(i.totalAmount) - rawTot) < 1.0) && parseNum(i.advancePayment) > 0;
            });

        const overridesList = readJsonStorage(STORAGE_KEYS.paymentDetailsOverrides, []);
        const matchedOv = overridesList.find(ov => {
            if (!ov) return false;
            const ovKey = cleanInvKey(ov.invoiceNo || '');
            if (validKey && !isPlaceholderInvKey(ovKey)) return ovKey === invKey;
            const tDate = normalizeYmd(ov.visitDate || '');
            return samePatientIdentity(ov, {
                fullName: rawInv.fullName || rawInv.patientName || p.fullName || '',
                phone: rawInv.phone || p.phone || '',
                opNumber: rawInv.opNumber || p.opNumber || ''
            }) && (!rawDate || !tDate || tDate === rawDate) &&
                (rawTot <= 0 || Math.abs(parseNum(ov.totalAmount) - rawTot) < 1.0);
        });
        const isOvRecent = matchedOv && (Date.now() - (parseNum(matchedOv.updatedAt) || 0)) < (30 * 60 * 1000);

        const resolvedTotal = parseNum(rawInv.totalAmount) ||
            (richInv ? parseNum(richInv.totalAmount) : 0) ||
            (patInv ? parseNum(patInv.totalAmount) : 0) ||
            (matchedVisit ? parseNum(matchedVisit.totalAmount) : 0);

        // Pick (advancePayment, balanceRemaining) atomically from the highest-priority authoritative source
        // so an updated invoice (including settling balance to 0) is never polluted by stale values from another copy.
        let paySource = rawInv;
        if (isOvRecent && Math.abs(parseNum(matchedOv.totalAmount) - resolvedTotal) < 1.0) {
            paySource = matchedOv;
        } else if (hasPayInfo(rawInv)) {
            paySource = rawInv;
        } else if (hasPayInfo(richInv)) {
            paySource = richInv;
        } else if (hasPayInfo(patInv)) {
            paySource = patInv;
        } else if (hasPayInfo(matchedVisit)) {
            paySource = matchedVisit;
        } else if (matchedOv) {
            paySource = matchedOv;
        }

        const resolvedAdv = roundMoney(Math.max(0, parseNum(paySource.advancePayment)));
        const resolvedBal = roundMoney(Math.max(0, parseNum(paySource.balanceRemaining)));

        const norm = normalizeInvoiceRecord({
            ...(matchedVisit || {}),
            ...(patInv || {}),
            ...(richInv || {}),
            ...rawInv,
            totalAmount: resolvedTotal,
            consultationCharge: parseNum(rawInv.consultationCharge) || (richInv ? parseNum(richInv.consultationCharge) : 0) || (patInv ? parseNum(patInv.consultationCharge) : 0) || (matchedVisit ? parseNum(matchedVisit.consultationCharge) : 0),
            xrayCharge: parseNum(rawInv.xrayCharge) || (richInv ? parseNum(richInv.xrayCharge) : 0) || (patInv ? parseNum(patInv.xrayCharge) : 0) || (matchedVisit ? parseNum(matchedVisit.xrayCharge) : 0),
            pharmacyCharge: parseNum(rawInv.pharmacyCharge) || (richInv ? parseNum(richInv.pharmacyCharge) : 0) || (patInv ? parseNum(patInv.pharmacyCharge) : 0) || (matchedVisit ? parseNum(matchedVisit.pharmacyCharge) : 0),
            advancePayment: resolvedAdv,
            balanceRemaining: resolvedBal,
            paymentMode: paySource.paymentMode || rawInv.paymentMode || (richInv && richInv.paymentMode) || (patInv && patInv.paymentMode) || (matchedVisit && matchedVisit.paymentMode) || 'Cash',
            customCharges: (Array.isArray(rawInv.customCharges) && rawInv.customCharges.length) ? rawInv.customCharges : ((richInv && richInv.customCharges) || (matchedVisit && matchedVisit.customCharges) || []),
            treatment: rawInv.treatment || (richInv && richInv.treatment) || (patInv && patInv.treatment) || (matchedVisit && (matchedVisit.treatment || matchedVisit.diseaseHistory)) || ''
        }, p);

        if (norm) {
            if (norm.totalAmount > 0 && norm.advancePayment >= norm.totalAmount) {
                norm.balanceRemaining = 0;
            } else if ((norm.advancePayment > 0 || String(norm.paymentMode || '').toLowerCase().includes('pending')) && norm.balanceRemaining <= 0) {
                norm.balanceRemaining = roundMoney(Math.max(0, norm.totalAmount - norm.advancePayment));
            }
        }
        return norm;
    }

    function queuePendingRegistration(payload) {
        if (!payload) return;
        const list = readJsonStorage(STORAGE_KEYS.pendingSync, []);
        const key = pendingItemKey(payload);
        const idx = list.findIndex(item => pendingItemKey(item) === key);
        if (idx >= 0) list[idx] = payload;
        else list.push(payload);
        // Never trim this list: every entry is a record that exists nowhere else yet.
        writeJsonStorage(STORAGE_KEYS.pendingSync, list);
    }

    function pendingItemKey(item) {
        const target = item.visitId || item.invoiceNo || item.opNumber || item.phone;
        if (item.action === 'updatePatientVisitStatus') return `status_${target}`;
        if (item.action === 'saveClinicalAssessment') return `assess_${target}`;
        if (item.action === 'generateInvoice') return `inv_${cleanInvKey(item.invoiceNo || '')}`;
        if (item.action === 'updatePatientAppointmentDate') return `appt_${target}`;
        if (item.action === 'addAppointment') return `apt_${item.appointmentId || ''}`;
        return item.visitId ||
            cleanInvKey(item.invoiceNo || '') ||
            `${item.fullName || ''}_${item.phone || ''}_${item.timestamp || ''}`;
    }

    /** True for queued registrations and bills, false for queued updates to an existing record. */
    function isPendingPatientRecord(item) {
        return Boolean(item) && !['updatePatientVisitStatus', 'updatePatientAppointmentDate', 'saveClinicalAssessment', 'addAppointment'].includes(item.action);
    }

    function removePendingItem(sentItem) {
        const sent = JSON.stringify(sentItem);
        const list = readJsonStorage(STORAGE_KEYS.pendingSync, []);
        // Compare the whole record: a newer edit queued under the same key while this one uploaded must stay.
        const idx = list.findIndex(item => JSON.stringify(item) === sent);
        if (idx < 0) return;
        list.splice(idx, 1);
        writeJsonStorage(STORAGE_KEYS.pendingSync, list);
    }

    let _flushPromise = null;
    function flushPendingRegistrations() {
        if (!_flushPromise) {
            _flushPromise = uploadPendingItems().finally(() => { _flushPromise = null; });
        }
        return _flushPromise;
    }

    async function uploadPendingItems() {
        const list = readJsonStorage(STORAGE_KEYS.pendingSync, []);
        if (!Array.isArray(list) || list.length === 0) return;
        for (const item of list) {
            try {
                const res = await fetchWithTimeout(SCRIPT_URL, {
                    method: 'POST',
                    headers: { 'Content-Type': 'text/plain;charset=utf-8' },
                    body: JSON.stringify(toUploadPayload(item))
                }, 12000);
                const txt = await res.text();
                let json = null;
                try { json = JSON.parse(txt); } catch (_) {}
                if (json && json.status === 'success') {
                    const retInv = json.invoice || {};
                    if (isPendingPatientRecord(item)) {
                        const retOp = retInv.opNumber || json.opNumber || item.opNumber;
                        const hasInv = Boolean(retInv.invoiceNo) && !item.staffIntakeOnly;
                        if (retOp) {
                            upsertLocalPatient(
                                {
                                    ...item,
                                    opNumber: retOp,
                                    visitStatus: item.visitStatus || (item.action === 'generateInvoice' ? 'Invoice Generated' : '')
                                },
                                hasInv ? {
                                    ...item,
                                    ...retInv,
                                    invoiceNo: item.invoiceNo || retInv.invoiceNo,
                                    opNumber: retOp,
                                    advancePayment: parseNum(item.advancePayment),
                                    balanceRemaining: parseNum(item.balanceRemaining),
                                    paymentMode: item.paymentMode || 'Cash'
                                } : null
                            );
                        }
                    }
                    if (item.action === 'addAppointment' && json.appointment) {
                        replaceLocalAppointment(item.appointmentId, json.appointment);
                    }
                    removePendingItem(item);
                }
            } catch (_) {
                return; // No connection: keep the rest for the next sync instead of waiting on each one.
            }
        }
    }

    async function syncAllFromCloud(options = {}) {
        const force = Boolean(options.force);
        const now = Date.now();
        if (!force && _lastSyncData && (now - _lastSyncAt) < 15000) {
            return _lastSyncData;
        }
        if (!force && _lastSyncPromise) {
            return _lastSyncPromise;
        }

        const syncId = ++_syncSeq;
        const changesAtStart = _localChangeSeq;
        const syncPromise = (async () => {
            try { await flushPendingRegistrations(); } catch (_) {}
            const localPatients = readJsonStorage(STORAGE_KEYS.patients, []);
            const localInvoices = readJsonStorage(STORAGE_KEYS.invoices, []);
            const localAppointments = readJsonStorage(STORAGE_KEYS.appointments, []);

            let cloudPatients = [];
            let cloudInvoices = [];
            let cloudAppointments = [];
            let fromCloud = false;
            let patientsCloudOk = false;
            let invoicesCloudOk = false;
            let appointmentsCloudOk = false;

            const ts = Date.now();
            const [patRes, aptRes, invCsv, patCsv, aptCsv] = await Promise.allSettled([
                fetchWithTimeout(`${SCRIPT_URL}?action=getPatients&_ts=${ts}`, { cache: 'no-store' }, 12000).then(r => r.json()).then(decodePaymentTags),
                fetchWithTimeout(`${SCRIPT_URL}?action=getAppointments&type=all&_ts=${ts}`, { cache: 'no-store' }, 10000).then(r => r.json()),
                fetchInvoicesCsv(),
                fetchPatientsCsv(),
                fetchAppointmentsCsv()
            ]);

            let liveSheetEmpty = false;
            if (patRes.status === 'fulfilled' && patRes.value && patRes.value.status === 'success' && Array.isArray(patRes.value.data)) {
                cloudPatients = patRes.value.data;
                patientsCloudOk = true;
                fromCloud = true;
                const repTotalInv = typeof patRes.value.totalInvoices === 'number' ? patRes.value.totalInvoices : null;
                if (patRes.value.data.length === 0 && (repTotalInv === 0 || repTotalInv === null)) {
                    liveSheetEmpty = true;
                }
            }
            if (!liveSheetEmpty && patCsv.status === 'fulfilled' && patCsv.value && patCsv.value.ok) {
                if (Array.isArray(patCsv.value.items) && patCsv.value.items.length > 0) {
                    cloudPatients = [...cloudPatients, ...patCsv.value.items];
                }
                patientsCloudOk = true;
                fromCloud = true;
            }
            if (liveSheetEmpty) {
                cloudInvoices = [];
                invoicesCloudOk = true;
            } else if (invCsv.status === 'fulfilled' && invCsv.value && invCsv.value.ok) {
                cloudInvoices = Array.isArray(invCsv.value.items) ? invCsv.value.items : [];
                invoicesCloudOk = true;
                fromCloud = true;
                // The Invoices tab is the source of truth: ignore older copies of the same invoice in the directory response.
                const sheetKeys = new Set(cloudInvoices.map(i => cleanInvKey(i.invoiceNo)).filter(k => !isPlaceholderInvKey(k)));
                cloudPatients = cloudPatients.map(p => (p && Array.isArray(p.invoices))
                    ? { ...p, invoices: p.invoices.filter(i =>
                        !sheetKeys.has(cleanInvKey(distinctInvoiceNo(i.invoiceNo || i.id, i.fullName || p.fullName, i.phone || p.phone)))) }
                    : p);
            }
            if (aptRes.status === 'fulfilled' && aptRes.value && aptRes.value.status === 'success' && Array.isArray(aptRes.value.data)) {
                cloudAppointments = aptRes.value.data;
                appointmentsCloudOk = true;
                fromCloud = true;
            }
            if (aptCsv.status === 'fulfilled' && aptCsv.value && aptCsv.value.ok) {
                const csvApts = Array.isArray(aptCsv.value.items) ? aptCsv.value.items : [];
                const map = new Map();
                [...csvApts, ...cloudAppointments].forEach(a => {
                    if (!a || isDummyAppointment(a.appointmentId, a.patientName, a.phone)) return;
                    const k = a.appointmentId || `${a.patientName}_${a.date}_${a.time}`;
                    map.set(k, { ...(map.get(k) || {}), ...a });
                });
                cloudAppointments = Array.from(map.values());
                appointmentsCloudOk = true;
                fromCloud = true;
            }

            // Read after the download so records queued while it was running are included.
            const pendingList = readJsonStorage(STORAGE_KEYS.pendingSync, []);
            // Include only unsynced pending offline registrations when cloud is reachable;
            // otherwise fall back to full local cache so sheet edits/deletions reflect cleanly.
            const pendingPatients = Array.isArray(pendingList)
                ? pendingList.filter(isPendingPatientRecord)
                : [];
            const pendingInvoices = pendingPatients
                .filter(p => !p.staffIntakeOnly && (parseNum(p.totalAmount) > 0 || p.invoiceNo))
                .map(p => normalizeInvoiceRecord(p))
                .filter(Boolean);

            const basePatients = patientsCloudOk ? [...cloudPatients, ...pendingPatients] : [...localPatients];
            const baseInvoices = invoicesCloudOk ? [...pendingInvoices, ...cloudInvoices] : [...localInvoices];
            const merged = enrichPatientsAndInvoices(basePatients, baseInvoices);

            // Preserve newly registered / revisited Pending intake visits, then apply appointment dates and doctor status overrides
            applyPendingIntakeVisits(merged.patients);
            const pendingDateUpdates = Array.isArray(pendingList)
                ? pendingList.filter(p => p && p.action === 'updatePatientAppointmentDate')
                : [];
            applyAppointmentDateOverrides(merged.patients, pendingDateUpdates);
            const pendingStatusUpdates = Array.isArray(pendingList)
                ? pendingList.filter(p => p && p.action === 'updatePatientVisitStatus')
                : [];
            applyVisitStatusOverrides(merged.patients, pendingStatusUpdates);
            deduplicatePatientVisits(merged.patients);
            applyPaymentDetailsOverrides(merged.patients, merged.invoices);

            let mergedAppointments;
            if (appointmentsCloudOk) {
                const aptMap = new Map();
                const localFutureApts = Array.isArray(localAppointments)
                    ? localAppointments.filter(a => a && String(a.appointmentId || a.id || '').startsWith('APT-LOCAL-') &&
                        !cloudAppointments.some(c => c && normalizeYmd(c.date) === normalizeYmd(a.date) &&
                            samePatientIdentity({ fullName: c.patientName, phone: c.phone }, { fullName: a.patientName, phone: a.phone })))
                    : [];
                [...cloudAppointments, ...localFutureApts].forEach(a => {
                    if (!a || isDummyAppointment(a.appointmentId, a.patientName, a.phone)) return;
                    const k = a.appointmentId || `${a.patientName}_${a.date}_${a.time}`;
                    if (!aptMap.has(k)) aptMap.set(k, a);
                });
                mergedAppointments = Array.from(aptMap.values()).sort((a, b) =>
                    (`${b.date || ''} ${b.time || ''}`).localeCompare(`${a.date || ''} ${a.time || ''}`)
                );
            } else {
                mergedAppointments = [...localAppointments].sort((a, b) =>
                    (`${b.date || ''} ${b.time || ''}`).localeCompare(`${a.date || ''} ${a.time || ''}`)
                );
            }

            // A sync that started later has already finished: its data is newer than this one.
            if (syncId < _lastSavedSyncId && _lastSyncData) return _lastSyncData;
            _lastSavedSyncId = syncId;

            writeJsonStorage(STORAGE_KEYS.patients, merged.patients.slice(0, 300));
            writeJsonStorage(STORAGE_KEYS.invoices, merged.invoices.slice(0, 300));
            mergedAppointments = mergeDuplicateAppointments(mergedAppointments);
            writeJsonStorage(STORAGE_KEYS.appointments, mergedAppointments.slice(0, 300));

            _lastSyncData = {
                patients: merged.patients,
                invoices: merged.invoices,
                appointments: mergedAppointments,
                fromCloud
            };
            // Something was saved here while downloading, so this copy may miss it: let the next call fetch again.
            _lastSyncAt = changesAtStart === _localChangeSeq ? Date.now() : 0;
            return _lastSyncData;
        })().finally(() => {
            if (_lastSyncPromise === syncPromise) _lastSyncPromise = null;
        });
        _lastSyncPromise = syncPromise;

        return syncPromise;
    }

    function getCachedSnapshot() {
        const localPatients = readJsonStorage(STORAGE_KEYS.patients, []);
        const localInvoices = readJsonStorage(STORAGE_KEYS.invoices, []);
        const localAppointments = readJsonStorage(STORAGE_KEYS.appointments, []);
        const pendingList = readJsonStorage(STORAGE_KEYS.pendingSync, []);
        const pendingStatusUpdates = Array.isArray(pendingList)
            ? pendingList.filter(p => p && p.action === 'updatePatientVisitStatus')
            : [];
        const pendingDateUpdates = Array.isArray(pendingList)
            ? pendingList.filter(p => p && p.action === 'updatePatientAppointmentDate')
            : [];
        const merged = enrichPatientsAndInvoices([...localPatients], [...localInvoices]);
        applyPendingIntakeVisits(merged.patients);
        applyAppointmentDateOverrides(merged.patients, pendingDateUpdates);
        applyVisitStatusOverrides(merged.patients, pendingStatusUpdates);
        deduplicatePatientVisits(merged.patients);
        applyPaymentDetailsOverrides(merged.patients, merged.invoices);
        return {
            patients: merged.patients,
            invoices: merged.invoices,
            appointments: mergeDuplicateAppointments(localAppointments)
        };
    }

    // --- Invoice Line Item Builder (Exact match to Flutter InvoiceReceiptDialog.getInvoiceItemRows) ---
    function getInvoiceItemRows(inv) {
        const cAmt = roundMoney(Math.max(0, parseNum(inv.consultationCharge)));
        const tAmtInput = roundMoney(Math.max(0, parseNum(inv.treatmentCharge)));
        const xAmt = roundMoney(Math.max(0, parseNum(inv.xrayCharge)));
        const pAmt = roundMoney(Math.max(0, parseNum(inv.pharmacyCharge)));
        const customs = parseCustomCharges(inv.customCharges);
        const customsSum = roundMoney(customs.reduce((s, c) => s + Math.max(0, c.amount), 0));
        const otherChargesSum = roundMoney(cAmt + xAmt + pAmt + customsSum);
        const rawTotal = roundMoney(Math.max(0, parseNum(inv.totalAmount)));
        const total = rawTotal > 0 ? rawTotal : roundMoney(otherChargesSum + tAmtInput);

        const treatDesc = (inv.treatment && String(inv.treatment).trim())
            ? String(inv.treatment).trim()
            : ((inv.notes && String(inv.notes).trim()) ? String(inv.notes).trim() : 'Dental Treatment & Procedure');
        const nos = Math.max(1, parseInt(inv.treatmentNos || inv.nos, 10) || 1);

        let tAmt = 0;
        if (total > otherChargesSum + 0.01) {
            tAmt = roundMoney(total - otherChargesSum);
        } else if (tAmtInput > 0 && otherChargesSum === 0) {
            tAmt = total;
        } else if (tAmtInput > 0 && Math.abs(otherChargesSum + tAmtInput - total) < 0.01) {
            tAmt = tAmtInput;
        }

        const rows = [];
        if (tAmt > 0) {
            const rate = nos > 0 ? roundMoney(tAmt / nos) : tAmt;
            rows.push({ treatment: treatDesc, nos, rate, amount: tAmt });
        }
        if (cAmt > 0) {
            rows.push({ treatment: 'Doctor Consultation Charge', nos: 1, rate: cAmt, amount: cAmt });
        }
        if (xAmt > 0) {
            rows.push({ treatment: 'X-Ray Examination Charge', nos: 1, rate: xAmt, amount: xAmt });
        }
        if (pAmt > 0) {
            rows.push({ treatment: 'Pharmacy / Medicines Charge', nos: 1, rate: pAmt, amount: pAmt });
        }
        customs.forEach(c => {
            if (c.amount > 0 || c.title) {
                const amt = roundMoney(Math.max(0, c.amount));
                rows.push({ treatment: c.title || 'Extra Charge', nos: 1, rate: amt, amount: amt });
            }
        });

        if (rows.length === 0 && total > 0) {
            rows.push({ treatment: treatDesc, nos: 1, rate: total, amount: total });
        }

        // Exact sum guarantee
        const currentSum = roundMoney(rows.reduce((s, r) => s + r.amount, 0));
        const diff = roundMoney(total - currentSum);
        if (Math.abs(diff) > 0.01) {
            const treatRow = rows.find(r =>
                !r.treatment.includes('Examination') &&
                !r.treatment.includes('Pharmacy') &&
                !r.treatment.includes('Consultation') &&
                !customs.some(c => c.title === r.treatment)
            );
            if (treatRow) {
                treatRow.amount = roundMoney(treatRow.amount + diff);
                if (treatRow.amount > 0) {
                    treatRow.rate = treatRow.nos > 0 ? roundMoney(treatRow.amount / treatRow.nos) : treatRow.amount;
                } else {
                    rows.splice(rows.indexOf(treatRow), 1);
                }
            } else if (diff > 0) {
                rows.unshift({ treatment: treatDesc, nos: 1, rate: diff, amount: diff });
            } else if (diff < 0) {
                rows.push({ treatment: 'Discount / Adjustment', nos: 1, rate: diff, amount: diff });
            }
        }

        if (rows.length === 0) {
            rows.push({ treatment: 'Dental Consultation & Treatment', nos: 1, rate: total, amount: total });
        }

        return rows.map((r, i) => ({ index: i + 1, ...r }));
    }

    function formatMoney(n) {
        return (parseNum(n)).toLocaleString('en-US', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
    }

    function generatePrintableHtml(rawInv, options = {}) {
        const inv = normalizeInvoiceRecord(rawInv) || rawInv;
        const items = getInvoiceItemRows(inv);
        const billNo = cleanBillNo(inv.invoiceNo || inv.id);
        const dateStr = formatDisplayDate(inv.date || inv.timestamp);
        const displayAddress = inv.address || (inv.email && !inv.email.includes('@') ? inv.email : '') || '-';
        const total = parseNum(inv.totalAmount) || items.reduce((s, r) => s + r.amount, 0);

        const logoSrc = (global.INVOICE_LOGO_BASE64) ? global.INVOICE_LOGO_BASE64 : 'assets/img/logo.png';
        const signSrc = (global.INVOICE_SIGN_BASE64) ? global.INVOICE_SIGN_BASE64 : 'assets/img/sign.jpg';
        const drSealSrc = (global.INVOICE_DR_SEAL_BASE64) ? global.INVOICE_DR_SEAL_BASE64 : 'assets/img/drseal.jpg';
        const hospSealSrc = (global.INVOICE_HOSPITAL_SEAL_BASE64) ? global.INVOICE_HOSPITAL_SEAL_BASE64 : 'assets/img/Hospital Seal.jpg';

        const rowsHtml = items.map(it => `<tr>
            <td style="text-align: center; border-left: 1px solid #000; border-right: 1px solid #000; padding: 6px 8px;">${it.index}</td>
            <td style="text-align: left; border-right: 1px solid #000; padding: 6px 8px;">${escapeHtml(it.treatment)}</td>
            <td style="text-align: center; border-right: 1px solid #000; padding: 6px 8px;">${it.nos}</td>
            <td style="text-align: right; border-right: 1px solid #000; padding: 6px 8px;">${formatMoney(it.rate)}</td>
            <td style="text-align: right; border-right: 1px solid #000; padding: 6px 8px;">${formatMoney(it.amount)}</td>
        </tr>`).join('') + `<tr class="spacer-row"><td style="height: 150px; border-left: 1px solid #000; border-right: 1px solid #000;"></td><td style="border-right: 1px solid #000;"></td><td style="border-right: 1px solid #000;"></td><td style="border-right: 1px solid #000;"></td><td style="border-right: 1px solid #000;"></td></tr>`;

        const bwCss = options.bwMode ? 'filter: grayscale(100%); -webkit-filter: grayscale(100%);' : '';
        const autoPrintAttr = options.autoPrint ? ' onload="window.print()"' : '';

        return `<!DOCTYPE html>
<html>
<head>
    <meta charset="UTF-8">
    <title>Bill No : ${escapeHtml(billNo)}</title>
    <style>
        @page { size: A4; margin: 18mm 14mm; }
        body { font-family: Arial, Helvetica, sans-serif; color: #000; background: #fff; margin: 0; padding: 24px; -webkit-print-color-adjust: exact; print-color-adjust: exact; ${bwCss} }
        .invoice-box { max-width: 720px; margin: 0 auto; background: #fff; }
        .inv-header { display: flex; justify-content: space-between; align-items: flex-start; margin-bottom: 22px; }
        .clinic-name { font-size: 19px; font-weight: 800; letter-spacing: 0.4px; text-transform: uppercase; margin: 0 0 6px 0; color: #000; }
        .clinic-address { font-size: 12.5px; color: #111; margin-bottom: 4px; }
        .clinic-mobile { font-size: 12.5px; font-weight: 600; color: #111; }
        .clinic-logo { width: 88px; height: 88px; object-fit: contain; }
        .inv-meta-row { display: flex; justify-content: space-between; align-items: flex-start; margin-bottom: 18px; font-size: 13px; gap: 16px; }
        .meta-left { display: flex; flex-direction: column; gap: 4px; }
        .meta-field { display: flex; align-items: baseline; }
        .meta-label { width: 68px; font-weight: 700; }
        .meta-sep { margin-right: 10px; font-weight: 700; }
        .meta-val { font-weight: 500; }
        .meta-right { text-align: right; display: flex; flex-direction: column; gap: 4px; font-weight: 700; }
        .inv-table-wrap { margin-bottom: 14px; }
        table.inv-table { width: 100%; border-collapse: collapse; border: 1px solid #000; margin-bottom: 10px; font-size: 12.5px; }
        table.inv-table th { border: 1px solid #000; padding: 7px 8px; font-weight: 700; background: #fff; color: #000; }
        table.inv-table tr.total-row td { border: 1px solid #000; padding: 7px 10px; font-weight: 700; font-size: 13.5px; }
        .adv-bal-section { border: 1px solid #000; margin-bottom: 22px; }
        .adv-bal-title { font-size: 11px; font-weight: 700; text-transform: uppercase; letter-spacing: 0.4px; padding: 5px 10px; border-bottom: 1px solid #000; background: #f8fafc; }
        .adv-bal-grid { display: flex; justify-content: space-between; }
        .adv-bal-item { flex: 1; display: flex; justify-content: space-between; align-items: center; padding: 7px 10px; border-right: 1px solid #000; font-size: 12.5px; }
        .adv-bal-item:last-child { border-right: none; }
        .adv-bal-lbl { font-weight: 700; }
        .adv-bal-val { font-weight: 800; }
        .inv-footer { display: flex; justify-content: space-between; align-items: center; margin-top: 24px; padding: 0 8px; }
        .hosp-seal-img { width: 105px; height: 105px; object-fit: contain; }
        .center-text-col { flex: 1; text-align: center; font-size: 12px; font-weight: 700; color: #000; padding: 0 12px; text-transform: uppercase; }
        .doctor-col { width: 170px; text-align: center; display: flex; flex-direction: column; align-items: center; }
        .sign-img { max-height: 52px; max-width: 115px; object-fit: contain; }
        .drseal-img { max-height: 55px; max-width: 140px; object-fit: contain; margin-top: 4px; }
        .action-bar { text-align: right; margin-bottom: 14px; }
        .action-bar button { background: #0f766e; color: #fff; border: none; padding: 8px 16px; border-radius: 6px; font-weight: 700; cursor: pointer; font-size: 13px; }
        @media print { body { padding: 0; } .action-bar { display: none; } }
    </style>
</head>
<body${autoPrintAttr}>
    <div class="invoice-box">
        <div class="action-bar"><button onclick="window.print()">🖨️ Print / Save as PDF</button></div>
        <div class="inv-header">
            <div>
                <div class="clinic-name">MANJALY MULTI SPECIALITY DENTAL CARE</div>
                <div class="clinic-address">Near MJ Supermarket ,Valakkavu Mulayam p.o,Thrissur,Kerala-680751</div>
                <div class="clinic-mobile">Mobile: 6238497517,9072467117</div>
            </div>
            <img src="${logoSrc}" alt="Manjaly Dental Care Logo" class="clinic-logo">
        </div>
        <div class="inv-meta-row">
            <div class="meta-left">
                <div class="meta-field"><span class="meta-label">Bill No</span><span class="meta-sep">:</span><span class="meta-val" style="font-weight:700;">${escapeHtml(billNo)}</span></div>
                <div class="meta-field"><span class="meta-label">Name</span><span class="meta-sep">:</span><span class="meta-val">${escapeHtml(inv.fullName || inv.patientName || 'Valued Patient')}</span></div>
                ${inv.phone ? `<div class="meta-field"><span class="meta-label">Phone</span><span class="meta-sep">:</span><span class="meta-val">${escapeHtml(inv.phone)}</span></div>` : ''}
                <div class="meta-field"><span class="meta-label">Address</span><span class="meta-sep">:</span><span class="meta-val">${escapeHtml(displayAddress)}</span></div>
            </div>
            <div class="meta-right">
                <div>Date : ${escapeHtml(dateStr)}</div>
                <div>OP No : ${escapeHtml(inv.opNumber || '-')}</div>
                ${inv.doctorConsulted ? `<div>Doctor : ${escapeHtml(inv.doctorConsulted)}</div>` : ''}
            </div>
        </div>
        <table class="inv-table">
            <thead>
                <tr>
                    <th style="width: 6%; text-align: center;">#</th>
                    <th style="width: 52%; text-align: left;">Treatment</th>
                    <th style="width: 10%; text-align: center;">Nos</th>
                    <th style="width: 16%; text-align: right;">Rate</th>
                    <th style="width: 16%; text-align: right;">Amount</th>
                </tr>
            </thead>
            <tbody>
                ${rowsHtml}
            </tbody>
            <tfoot>
                <tr class="total-row">
                    <td colspan="4" style="text-align: right;">Net Amount Rs:</td>
                    <td style="text-align: right;">${formatMoney(total)}</td>
                </tr>
            </tfoot>
        </table>
        <div class="adv-bal-section">
            <div class="adv-bal-title">Advance &amp; Balance Details</div>
            <div class="adv-bal-grid">
                <div class="adv-bal-item">
                    <span class="adv-bal-lbl">Advance Paid Rs:</span>
                    <span class="adv-bal-val">${formatMoney(inv.advancePayment)}</span>
                </div>
                <div class="adv-bal-item">
                    <span class="adv-bal-lbl">Balance Remaining Rs:</span>
                    <span class="adv-bal-val">${formatMoney(inv.balanceRemaining)}</span>
                </div>
                <div class="adv-bal-item">
                    <span class="adv-bal-lbl">Payment Mode:</span>
                    <span class="adv-bal-val">${escapeHtml(inv.paymentMode || 'Cash')}</span>
                </div>
            </div>
        </div>
        <div class="inv-footer">
            <div><img src="${hospSealSrc}" alt="Hospital Seal" class="hosp-seal-img"></div>
            <div class="center-text-col">FOR MANJALY MULTI SPECIALITY DENTAL CARE</div>
            <div class="doctor-col">
                <img src="${signSrc}" alt="Doctor Signature" class="sign-img">
                <img src="${drSealSrc}" alt="Doctor Seal" class="drseal-img">
            </div>
        </div>
    </div>
</body>
</html>`;
    }

    function printInvoice(rawInv, options = {}) {
        if (!rawInv) return;
        const html = generatePrintableHtml(rawInv, { ...options, autoPrint: false });
        try {
            const oldFrame = document.getElementById('clinicInvoicePrintFrame');
            if (oldFrame) oldFrame.remove();

            const iframe = document.createElement('iframe');
            iframe.id = 'clinicInvoicePrintFrame';
            iframe.style.cssText = 'position:fixed;right:0;bottom:0;width:0;height:0;border:0;visibility:hidden;';
            document.body.appendChild(iframe);

            const doc = iframe.contentWindow.document;
            doc.open();
            doc.write(html);
            doc.close();

            setTimeout(() => {
                try {
                    iframe.contentWindow.focus();
                    iframe.contentWindow.print();
                } catch (_) {
                    document.body.classList.add('printing-invoice');
                    window.print();
                    setTimeout(() => document.body.classList.remove('printing-invoice'), 1000);
                }
            }, 250);
        } catch (_) {
            document.body.classList.add('printing-invoice');
            window.print();
            setTimeout(() => document.body.classList.remove('printing-invoice'), 1000);
        }
    }

    function downloadInvoice(rawInv, options = {}) {
        if (!rawInv) return;
        const inv = normalizeInvoiceRecord(rawInv) || rawInv;
        const html = generatePrintableHtml(inv, { ...options, autoPrint: false });
        const cleanName = (inv.fullName || inv.patientName || 'Patient').replace(/\s+/g, '_').replace(/[^a-zA-Z0-9_]/g, '');
        const billNo = cleanBillNo(inv.invoiceNo || inv.id);
        const filename = `Invoice_INV-${billNo}_${cleanName || 'Patient'}.html`;

        const blob = new Blob([html], { type: 'text/html;charset=utf-8' });
        const url = URL.createObjectURL(blob);
        const a = document.createElement('a');
        a.href = url;
        a.download = filename;
        document.body.appendChild(a);
        a.click();
        document.body.removeChild(a);
        setTimeout(() => URL.revokeObjectURL(url), 1500);
    }

    /** Groups a payment mode for reports: Cash, UPI, Card, Pending or Other. */
    function paymentGroup(rawMode) {
        const mode = String(rawMode || 'Cash').toLowerCase();
        if (mode.includes('pending')) return 'Pending';
        if (/upi|online|g\s*pay|google\s*pay|phone\s*pe|paytm/.test(mode)) return 'UPI';
        if (mode.includes('card')) return 'Card';
        if (mode.includes('cash')) return 'Cash';
        return 'Other';
    }

    /** Downloads rows as a CSV file that Excel opens with the right characters. */
    function downloadCsv(filename, rows) {
        const cell = (val) => {
            let text = String(val === null || val === undefined ? '' : val);
            if (/^[=@]/.test(text)) text = `'${text}`; // stop Excel from running patient text as a formula
            return `"${text.replace(/"/g, '""')}"`;
        };
        const csv = rows.map(row => row.map(cell).join(',')).join('\r\n');
        const url = URL.createObjectURL(new Blob(['\ufeff' + csv], { type: 'text/csv;charset=utf-8;' }));
        const a = document.createElement('a');
        a.href = url;
        a.download = filename;
        document.body.appendChild(a);
        a.click();
        a.remove();
        setTimeout(() => URL.revokeObjectURL(url), 1000);
    }

    function paymentStatusText(inv) {
        const mode = inv.paymentMode || 'Cash';
        if (parseNum(inv.balanceRemaining) > 0) return `BALANCE DUE (${mode})`;
        return mode.toLowerCase().includes('pending') ? 'PAYMENT PENDING' : `PAID (${mode})`;
    }

    function shareInvoiceWhatsApp(rawInv) {
        if (!rawInv) return;
        const inv = normalizeInvoiceRecord(rawInv) || rawInv;
        const items = getInvoiceItemRows(inv);
        const billNo = cleanBillNo(inv.invoiceNo || inv.id);
        const dateStr = formatDisplayDate(inv.date || inv.timestamp);
        const breakdown = items.map(it => `• ${it.treatment} (x${it.nos}): ₹${it.amount.toFixed(2)}`).join('\n');

        const text = `📍 Near MJ Supermarket, Valakkavu Mulayam p.o, Thrissur, Kerala-680751
📞 Mobile: +91 9072467117, +91 6238497517 | ✉️ manjalymdc@gmail.com
━━━━━━━━━━━━━━━━━━━━━━━━
🧾 *OFFICIAL PATIENT INVOICE & RECEIPT*
━━━━━━━━━━━━━━━━━━━━━━━━
*Bill No:* ${billNo}
${inv.opNumber ? `*OP No:* ${inv.opNumber}\n` : ''}*Date:* ${dateStr}
*Patient Name:* ${inv.fullName || inv.patientName || 'Patient'}
${inv.phone ? `*Phone:* ${inv.phone}\n` : ''}${inv.doctorConsulted ? `*Doctor Consulted:* ${inv.doctorConsulted}\n` : ''}${inv.address ? `*Address:* ${inv.address}\n` : ''}
*CHARGES BREAKDOWN:*
${breakdown}
────────────────────────
*NET AMOUNT:* ₹${parseNum(inv.totalAmount).toFixed(2)}
*Advance Paid:* ₹${parseNum(inv.advancePayment).toFixed(2)}
*Balance Remaining:* ₹${parseNum(inv.balanceRemaining).toFixed(2)}
*Payment:* ${paymentStatusText(inv)}
────────────────────────
Thank you!
━━━━━━━━━━━━━━━━━━━━━━━━`;

        const phoneDigits = digitsOnly(inv.phone);
        const targetPhone = phoneDigits.length === 10 ? ('91' + phoneDigits) : phoneDigits;
        const waUrl = targetPhone.length >= 10
            ? `https://api.whatsapp.com/send?phone=${targetPhone}&text=${encodeURIComponent(text)}`
            : `https://api.whatsapp.com/send?text=${encodeURIComponent(text)}`;
        window.open(waUrl, '_blank');
    }

    // --- Modal Renderer for Invoice Paper (works across index.html, search.html, patients.html, accounts.html) ---
    function renderInvoiceModalContent(rawInv, docRoot = document) {
        const inv = normalizeInvoiceRecord(rawInv) || rawInv;
        const items = getInvoiceItemRows(inv);
        const billNo = cleanBillNo(inv.invoiceNo || inv.id);
        const dateStr = formatDisplayDate(inv.date || inv.timestamp);
        const displayAddress = inv.address || (inv.email && !inv.email.includes('@') ? inv.email : '') || '-';
        const total = parseNum(inv.totalAmount) || items.reduce((s, r) => s + r.amount, 0);

        const setEl = (id, text) => {
            const el = docRoot.getElementById(id);
            if (el) el.textContent = text;
        };

        setEl('invModalNumber', billNo);
        setEl('invModalDate', dateStr);
        setEl('invModalPatientName', inv.fullName || inv.patientName || 'Valued Patient');
        setEl('invModalPhone', inv.phone || 'N/A');
        setEl('invModalAddress', displayAddress);
        setEl('invModalOpNumber', inv.opNumber || '-');
        setEl('invModalDoctor', inv.doctorConsulted || 'Dr. Jeswin Jose BDS');
        setEl('invModalTotal', formatMoney(total));

        const advAmt = parseNum(inv.advancePayment);
        const balAmt = parseNum(inv.balanceRemaining);
        const advBalSection = docRoot.getElementById('invModalAdvanceBalanceSection');
        const advRow = docRoot.getElementById('invModalAdvanceRow');
        const balRow = docRoot.getElementById('invModalBalanceRow');
        if (advBalSection) advBalSection.style.display = 'block';
        if (advRow) advRow.style.display = 'flex';
        if (balRow) balRow.style.display = 'flex';
        setEl('invModalAdvance', formatMoney(advAmt));
        setEl('invModalBalance', formatMoney(balAmt));
        setEl('invModalPaymentMode', inv.paymentMode || 'Cash');

        const phoneRow = docRoot.getElementById('invModalPhoneRow');
        if (phoneRow) phoneRow.style.display = inv.phone ? 'flex' : 'none';
        const docRow = docRoot.getElementById('invModalDoctorRow');
        if (docRow) docRow.style.display = inv.doctorConsulted ? 'flex' : 'none';

        const tbody = docRoot.getElementById('invModalTableBody');
        if (tbody) {
            let rowHtml = items.map(it => `<tr>
                <td style="text-align: center;">${it.index}</td>
                <td>${escapeHtml(it.treatment)}</td>
                <td style="text-align: center;">${it.nos}</td>
                <td style="text-align: right;">${formatMoney(it.rate)}</td>
                <td style="text-align: right;">${formatMoney(it.amount)}</td>
            </tr>`).join('');
            rowHtml += `<tr class="spacer-row"><td></td><td></td><td></td><td></td><td></td></tr>`;
            tbody.innerHTML = rowHtml;
        }

        const signEl = docRoot.getElementById('invModalSign');
        if (signEl) signEl.src = global.INVOICE_SIGN_BASE64 || 'assets/img/sign.jpg';
        const drSealEl = docRoot.getElementById('invModalDrSeal');
        if (drSealEl) drSealEl.src = global.INVOICE_DR_SEAL_BASE64 || 'assets/img/drseal.jpg';
        const sealEl = docRoot.getElementById('invModalSeal');
        if (sealEl) sealEl.src = global.INVOICE_HOSPITAL_SEAL_BASE64 || 'assets/img/Hospital Seal.jpg';
        const logoEl = docRoot.getElementById('invModalLogo');
        if (logoEl && global.INVOICE_LOGO_BASE64) logoEl.src = global.INVOICE_LOGO_BASE64;

        const driveNotice = docRoot.getElementById('invDriveNotice');
        const driveLink = docRoot.getElementById('invDriveLink');
        if (driveNotice && driveLink) {
            if (inv.driveFileUrl) {
                driveNotice.style.display = 'flex';
                driveLink.href = inv.driveFileUrl;
            } else {
                driveNotice.style.display = 'none';
            }
        }

        return inv;
    }

    // --- Save / Generate Invoice to Local + Google Apps Script ---
    async function saveInvoiceOnlineAndLocal(payload) {
        const invNo = payload.invoiceNo || newInvoiceNo();
        const invoicePayload = { ...payload, action: 'generateInvoice', invoiceNo: invNo };
        const localInv = upsertLocalInvoice({
            ...payload,
            invoiceNo: invNo,
            date: payload.date || normalizeYmd(payload.timestamp) || localDateYmd(),
            timestamp: payload.timestamp || localTimestampStr()
        });
        if (localInv) {
            upsertLocalPatient({
                ...payload,
                ...localInv,
                visitStatus: payload.visitStatus || 'Invoice Generated'
            }, localInv);
            savePaymentDetailsOverride({ ...localInv, visitId: payload.visitId || '' });
        }

        try {
            const res = await fetchWithTimeout(SCRIPT_URL, {
                method: 'POST',
                headers: { 'Content-Type': 'text/plain;charset=utf-8' },
                body: JSON.stringify(toUploadPayload(invoicePayload))
            }, 15000);

            const text = await res.text();
            let result = null;
            try { result = JSON.parse(text); } catch (_) {}

            if (result && result.status === 'success' && result.invoice) {
                const isLegacyRegistrationFallback = result.message === 'Record saved successfully!';
                const merged = upsertLocalInvoice({
                    ...localInv,
                    ...result.invoice,
                    invoiceNo: isLegacyRegistrationFallback ? invNo : (result.invoice.invoiceNo || invNo),
                    treatment: payload.treatment || result.invoice.treatment || localInv.treatment,
                    treatmentCharge: payload.treatmentCharge !== undefined ? payload.treatmentCharge : localInv.treatmentCharge,
                    treatmentNos: payload.treatmentNos || localInv.treatmentNos,
                    treatmentRate: payload.treatmentRate || localInv.treatmentRate,
                    customCharges: Array.isArray(payload.customCharges) ? payload.customCharges : localInv.customCharges,
                    totalAmount: parseNum(payload.totalAmount) || parseNum(result.invoice.totalAmount),
                    advancePayment: payload.advancePayment !== undefined ? parseNum(payload.advancePayment) : localInv.advancePayment,
                    balanceRemaining: payload.balanceRemaining !== undefined ? parseNum(payload.balanceRemaining) : localInv.balanceRemaining,
                    paymentMode: payload.paymentMode || localInv.paymentMode
                });
                if (merged) {
                    upsertLocalPatient({
                        ...payload,
                        ...merged,
                        visitStatus: payload.visitStatus || 'Invoice Generated'
                    }, merged);
                    savePaymentDetailsOverride({ ...merged, visitId: payload.visitId || '' });
                }
                return { ok: true, synced: true, invoice: merged };
            }
            queuePendingRegistration(invoicePayload);
            return { ok: true, synced: false, invoice: localInv, warning: (result && result.message) || 'Saved locally' };
        } catch (err) {
            queuePendingRegistration(invoicePayload);
            return { ok: true, synced: false, invoice: localInv, warning: err.message || 'Saved offline locally' };
        }
    }

    async function completePatientTreatment(payload) {
        const invNo = payload.invoiceNo || newInvoiceNo();
        const visitStatus = payload.visitStatus || 'Invoice Generated';
        closeDuplicateVisits(payload);
        const fullPayload = {
            ...payload,
            action: 'completePatientTreatment',
            invoiceNo: invNo,
            visitStatus: visitStatus,
            date: payload.date || normalizeYmd(payload.timestamp) || localDateYmd(),
            appointmentDate: payload.appointmentDate || payload.date || normalizeYmd(payload.timestamp) || localDateYmd(),
            timestamp: payload.timestamp || localTimestampStr()
        };

        const localInv = normalizeInvoiceRecord({
            ...fullPayload,
            invoiceNo: invNo
        });

        saveVisitStatusOverride({
            visitId: fullPayload.visitId || '',
            invoiceNo: invNo,
            opNumber: fullPayload.opNumber || '',
            phone: fullPayload.phone || '',
            fullName: fullPayload.fullName || '',
            visitDate: fullPayload.appointmentDate || fullPayload.date,
            visitStatus: visitStatus
        });
        upsertLocalPatient(fullPayload, localInv);
        savePaymentDetailsOverride({ ...localInv, visitId: fullPayload.visitId || '' });
        markLocalChange();

        try {
            const res = await fetchWithTimeout(SCRIPT_URL, {
                method: 'POST',
                headers: { 'Content-Type': 'text/plain;charset=utf-8' },
                body: JSON.stringify(toUploadPayload(fullPayload))
            }, 15000);

            const text = await res.text();
            let result = null;
            try { result = JSON.parse(text); } catch (_) {}

            if (result && result.status === 'success') {
                const retInv = result.invoice || {};
                const mergedInv = normalizeInvoiceRecord({
                    ...localInv,
                    ...retInv,
                    invoiceNo: retInv.invoiceNo || invNo,
                    treatment: fullPayload.treatment || retInv.treatment || localInv.treatment,
                    treatmentCharge: fullPayload.treatmentCharge,
                    treatmentNos: fullPayload.treatmentNos,
                    treatmentRate: fullPayload.treatmentRate,
                    customCharges: Array.isArray(fullPayload.customCharges) ? fullPayload.customCharges : localInv.customCharges,
                    totalAmount: parseNum(fullPayload.totalAmount),
                    advancePayment: parseNum(fullPayload.advancePayment),
                    balanceRemaining: parseNum(fullPayload.balanceRemaining),
                    paymentMode: fullPayload.paymentMode || localInv.paymentMode
                });
                upsertLocalPatient({ ...fullPayload, invoiceNo: mergedInv.invoiceNo }, mergedInv);
                return { ok: true, synced: true, invoice: mergedInv, visitId: fullPayload.visitId, visitStatus };
            }
        } catch (_) {}

        queuePendingRegistration(fullPayload);
        return { ok: true, synced: false, invoice: localInv, visitId: fullPayload.visitId, visitStatus };
    }

    async function saveClinicalAssessment(payload = {}) {
        const visitId = String(payload.visitId || '').trim();
        const invoiceNo = String(payload.invoiceNo || '').trim();
        const targetInvKey = cleanInvKey(invoiceNo);
        const normVisitDate = normalizeYmd(payload.visitDate || payload.appointmentDate || payload.date || '');
        const docName = cleanDoctor(payload.doctorConsulted || payload.doctor || '') || 'Dr. Jeswin Jose BDS';
        const medHist = String(payload.medicalHistory || '').trim();
        const allergies = String(payload.drugAllergies || '').trim();
        const complaint = String(payload.chiefComplaint || '').trim();

        const patients = readJsonStorage(STORAGE_KEYS.patients, []);
        const idx = patients.findIndex(p => samePatientIdentity(p, {
            opNumber: payload.opNumber || '',
            phone: payload.phone || '',
            fullName: payload.fullName || ''
        }));
        if (idx >= 0) {
            const pat = patients[idx];
            const visits = Array.isArray(pat.visits) ? [...pat.visits] : [];
            let vIdx = -1;
            if (visitId) vIdx = visits.findIndex(v => v.visitId === visitId);
            if (vIdx < 0 && !isPlaceholderInvKey(targetInvKey)) {
                vIdx = visits.findIndex(v => cleanInvKey(v.invoiceNo) === targetInvKey);
            }
            if (vIdx < 0 && normVisitDate) {
                vIdx = visits.findIndex(v => normalizeYmd(v.appointmentDate || v.date || v.timestamp) === normVisitDate);
            }
            if (vIdx < 0 && typeof payload.visitIndex === 'number' && payload.visitIndex >= 0 && payload.visitIndex < visits.length) {
                vIdx = payload.visitIndex;
            }
            if (vIdx < 0 && visits.length > 0) vIdx = 0;
            if (vIdx >= 0) {
                visits[vIdx] = {
                    ...visits[vIdx],
                    doctorConsulted: docName,
                    medicalHistory: medHist,
                    drugAllergies: allergies,
                    chiefComplaint: complaint,
                    diseaseHistory: complaint || visits[vIdx].diseaseHistory || ''
                };
            }
            patients[idx] = {
                ...pat,
                doctorConsulted: docName,
                medicalHistory: medHist,
                drugAllergies: allergies,
                chiefComplaint: complaint,
                diseaseHistory: complaint || pat.diseaseHistory || '',
                visits
            };
            writeJsonStorage(STORAGE_KEYS.patients, patients.slice(0, 300));
        }

        const intakes = readJsonStorage(STORAGE_KEYS.pendingIntakes, []);
        if (Array.isArray(intakes) && intakes.length > 0) {
            let changed = false;
            const updatedIntakes = intakes.map(it => {
                if (!it) return it;
                const matchVid = visitId && it.visitId && it.visitId === visitId;
                const matchPat = samePatientIdentity(it, {
                    opNumber: payload.opNumber || '',
                    phone: payload.phone || '',
                    fullName: payload.fullName || ''
                });
                if (matchVid || matchPat) {
                    changed = true;
                    return {
                        ...it,
                        doctorConsulted: docName,
                        medicalHistory: medHist,
                        drugAllergies: allergies,
                        chiefComplaint: complaint,
                        diseaseHistory: complaint || it.diseaseHistory || ''
                    };
                }
                return it;
            });
            if (changed) writeJsonStorage(STORAGE_KEYS.pendingIntakes, updatedIntakes);
        }

        markLocalChange();

        const uploadBody = {
            action: 'saveClinicalAssessment',
            visitId,
            invoiceNo: !isPlaceholderInvKey(targetInvKey) ? invoiceNo : '',
            opNumber: payload.opNumber || '',
            phone: payload.phone || '',
            fullName: payload.fullName || '',
            visitDate: normVisitDate,
            doctorConsulted: docName,
            medicalHistory: medHist,
            drugAllergies: allergies,
            chiefComplaint: complaint
        };

        try {
            const res = await fetchWithTimeout(SCRIPT_URL, {
                method: 'POST',
                headers: { 'Content-Type': 'text/plain;charset=utf-8' },
                body: JSON.stringify(uploadBody)
            }, 12000);
            const txt = await res.text();
            let json = null;
            try { json = JSON.parse(txt); } catch (_) {}
            if (json && json.status === 'success' && json.updated !== false) {
                return { ok: true, synced: true };
            }
        } catch (_) {}

        queuePendingRegistration(uploadBody);
        return { ok: true, synced: false };
    }

    async function updatePatientVisitStatus({
        visitId = '',
        invoiceNo = '',
        opNumber = '',
        phone = '',
        fullName = '',
        visitDate = '',
        visitIndex = -1,
        visitStatus = 'Completed'
    } = {}) {
        closeDuplicateVisits({ visitId, opNumber, phone, fullName });
        const patients = readJsonStorage(STORAGE_KEYS.patients, []);
        const targetInvKey = cleanInvKey(invoiceNo);
        const normVisitDate = normalizeYmd(visitDate);
        const idx = patients.findIndex(p => samePatientIdentity(p, { opNumber, phone, fullName }));
        if (idx >= 0) {
            const pat = patients[idx];
            const visits = Array.isArray(pat.visits) ? [...pat.visits] : [];
            let vIdx = -1;
            if (visitId) vIdx = visits.findIndex(v => v.visitId === visitId);
            if (vIdx < 0 && !isPlaceholderInvKey(targetInvKey)) {
                vIdx = visits.findIndex(v => cleanInvKey(v.invoiceNo) === targetInvKey);
            }
            if (vIdx < 0 && normVisitDate) {
                vIdx = visits.findIndex(v => {
                    const vd = normalizeYmd(v.appointmentDate || v.date || v.timestamp);
                    return vd === normVisitDate && visitStatusPriority(v.visitStatus) < visitStatusPriority(visitStatus);
                });
                if (vIdx < 0) {
                    vIdx = visits.findIndex(v => normalizeYmd(v.appointmentDate || v.date || v.timestamp) === normVisitDate);
                }
            }
            if (vIdx < 0 && typeof visitIndex === 'number' && visitIndex >= 0 && visitIndex < visits.length) {
                vIdx = visitIndex;
            }
            if (vIdx < 0 && visits.length > 0) vIdx = 0;
            if (vIdx >= 0) {
                visits[vIdx] = { ...visits[vIdx], visitStatus };
            } else {
                visits.unshift({
                    visitId,
                    timestamp: pat.latestVisit || '',
                    date: normVisitDate || normalizeYmd(pat.latestVisit) || localDateYmd(),
                    doctorConsulted: pat.doctorConsulted || '',
                    chiefComplaint: pat.chiefComplaint || pat.diseaseHistory || '',
                    diseaseHistory: pat.diseaseHistory || '',
                    treatment: '',
                    invoiceNo,
                    totalAmount: parseNum(pat.totalBilled),
                    visitStatus
                });
            }
            pat.visits = visits;
            patients[idx] = pat;
            writeJsonStorage(STORAGE_KEYS.patients, patients.slice(0, 300));
        }

        saveVisitStatusOverride({
            visitId,
            invoiceNo,
            opNumber,
            phone,
            fullName,
            visitDate: normVisitDate,
            visitStatus
        });
        removePendingIntakeVisit({
            visitId,
            invoiceNo,
            opNumber,
            phone,
            fullName,
            visitDate: normVisitDate
        });
        markLocalChange();

        const payload = {
            action: 'updatePatientVisitStatus',
            visitId,
            invoiceNo: !isPlaceholderInvKey(targetInvKey) ? invoiceNo : '',
            opNumber,
            phone,
            fullName,
            visitDate: normVisitDate,
            visitStatus
        };

        try {
            const res = await fetchWithTimeout(SCRIPT_URL, {
                method: 'POST',
                headers: { 'Content-Type': 'text/plain;charset=utf-8' },
                body: JSON.stringify(payload)
            }, 12000);
            const txt = await res.text();
            let json = null;
            try { json = JSON.parse(txt); } catch (_) {}
            if (json && json.status === 'success' && json.updated !== false) {
                return { ok: true, synced: true, visitStatus };
            }
        } catch (_) {}

        queuePendingRegistration(payload);
        return { ok: true, synced: false, visitStatus };
    }

    async function syncIntakeAppointmentToSchedule(patientRecord = {}) {
        const today = localDateYmd();
        const apptYmd = normalizeYmd(patientRecord.appointmentDate || patientRecord.date || '');
        const vid = String(patientRecord.visitId || '').trim();
        const refTag = vid ? `VisitRef:${vid}` : '';
        const appointments = readJsonStorage(STORAGE_KEYS.appointments, []);
        const refIdx = refTag ? appointments.findIndex(a => String(a.notes || '').includes(refTag)) : -1;

        if (!apptYmd || apptYmd <= today) {
            // Today's walk-in stays on Doctor queue only; clean up if an earlier future draft was moved back to Today
            if (refIdx >= 0 && String(appointments[refIdx].status || '').toLowerCase() !== 'completed') {
                const [dropped] = appointments.splice(refIdx, 1);
                writeJsonStorage(STORAGE_KEYS.appointments, appointments.slice(0, 300));
                const droppedId = String(dropped.appointmentId || '');
                if (droppedId.startsWith('APT-LOCAL-')) {
                    // Never reached the sheet, so it must not be uploaded later either.
                    const queue = readJsonStorage(STORAGE_KEYS.pendingSync, []);
                    writeJsonStorage(STORAGE_KEYS.pendingSync, queue.filter(q => !(q && q.action === 'addAppointment' && q.appointmentId === droppedId)));
                } else if (droppedId) {
                    try {
                        await fetchWithTimeout(SCRIPT_URL, {
                            method: 'POST',
                            headers: { 'Content-Type': 'text/plain;charset=utf-8' },
                            body: JSON.stringify({ action: 'updateAppointmentStatus', appointmentId: droppedId, status: 'Cancelled' })
                        }, 10000);
                    } catch (_) {}
                }
            }
            return { connected: false };
        }

        const docName = cleanDoctor(patientRecord.doctorConsulted || patientRecord.doctor || '') || 'Dr. Jeswin Jose BDS';
        const reasonText = String(patientRecord.chiefComplaint || patientRecord.diseaseHistory || 'Follow-up / Consultation').trim();
        const notesText = refTag ? `Scheduled via Registration (${refTag})` : 'Scheduled via Registration';

        if (refIdx >= 0) {
            const cur = appointments[refIdx];
            if (normalizeYmd(cur.date) === apptYmd) {
                return { connected: true, appointment: cur };
            }
            cur.date = apptYmd;
            cur.doctor = docName || cur.doctor;
            cur.notes = notesText;
            writeJsonStorage(STORAGE_KEYS.appointments, appointments.slice(0, 300));
            if (cur.appointmentId && !String(cur.appointmentId).startsWith('APT-LOCAL-')) {
                try {
                    await fetchWithTimeout(SCRIPT_URL, {
                        method: 'POST',
                        headers: { 'Content-Type': 'text/plain;charset=utf-8' },
                        body: JSON.stringify({
                            action: 'rescheduleAppointment',
                            appointmentId: cur.appointmentId,
                            phone: cur.phone || patientRecord.phone || '',
                            newDate: apptYmd,
                            newTime: cur.time || '10:00',
                            doctor: cur.doctor,
                            notes: notesText
                        })
                    }, 10000);
                } catch (_) {}
            }
            return { connected: true, appointment: cur };
        }

        const dupIdx = appointments.findIndex(a =>
            String(a.status || '').toLowerCase() !== 'cancelled' &&
            normalizeYmd(a.date) === apptYmd &&
            samePatientIdentity({ fullName: a.patientName, phone: a.phone, opNumber: a.opNumber || '' }, patientRecord)
        );
        if (dupIdx >= 0) {
            return { connected: true, appointment: appointments[dupIdx] };
        }

        const localAptId = `APT-LOCAL-${vid || Date.now()}`;
        const aptObj = {
            appointmentId: localAptId,
            opNumber: String(patientRecord.opNumber || '').trim(),
            patientName: String(patientRecord.fullName || patientRecord.name || 'Patient').trim(),
            phone: String(patientRecord.phone || '').trim(),
            email: String(patientRecord.email || patientRecord.address || '').trim(),
            doctor: docName,
            date: apptYmd,
            time: '10:00',
            reason: reasonText,
            status: 'Scheduled',
            notes: notesText
        };
        appointments.unshift(aptObj);
        writeJsonStorage(STORAGE_KEYS.appointments, appointments.slice(0, 300));

        let booked = false;
        try {
            const res = await fetchWithTimeout(SCRIPT_URL, {
                method: 'POST',
                headers: { 'Content-Type': 'text/plain;charset=utf-8' },
                body: JSON.stringify({ ...aptObj, action: 'addAppointment' })
            }, 12000);
            const txt = await res.text();
            let parsed = null;
            try { parsed = JSON.parse(txt); } catch (_) {}
            if (parsed && parsed.status === 'success' && parsed.appointment && parsed.appointment.appointmentId) {
                booked = true;
                replaceLocalAppointment(localAptId, parsed.appointment);
            }
        } catch (_) {}
        if (!booked) queuePendingRegistration({ ...aptObj, action: 'addAppointment' });

        return { connected: true, appointment: aptObj };
    }

    /** Swaps a booking saved on this device for the one the sheet has just confirmed. */
    function replaceLocalAppointment(localId, confirmed) {
        const list = readJsonStorage(STORAGE_KEYS.appointments, []);
        const idx = list.findIndex(a => a.appointmentId === localId);
        if (idx < 0) return;
        list[idx] = { ...list[idx], ...confirmed };
        writeJsonStorage(STORAGE_KEYS.appointments, list.slice(0, 300));
    }

    /** Keeps a booking made without internet and sends it with the next sync. */
    function saveAppointmentOffline(data) {
        const apt = { ...data, appointmentId: `APT-LOCAL-${Date.now()}`, status: 'Scheduled' };
        delete apt.action;
        const list = readJsonStorage(STORAGE_KEYS.appointments, []);
        list.unshift(apt);
        writeJsonStorage(STORAGE_KEYS.appointments, list.slice(0, 300));
        queuePendingRegistration({ ...apt, action: 'addAppointment' });
        return apt;
    }

    async function updatePatientAppointmentDate({
        visitId = '',
        invoiceNo = '',
        opNumber = '',
        phone = '',
        fullName = '',
        previousDate = '',
        appointmentDate = ''
    } = {}) {
        const normAppt = normalizeYmd(appointmentDate);
        const normPrev = normalizeYmd(previousDate);
        if (!normAppt) return { ok: false, synced: false, appointmentDate: '' };
        closeDuplicateVisits({ visitId, opNumber, phone, fullName });

        const patients = readJsonStorage(STORAGE_KEYS.patients, []);
        const targetInvKey = cleanInvKey(invoiceNo);
        const idx = patients.findIndex(p => samePatientIdentity(p, { opNumber, phone, fullName }));
        if (idx >= 0) {
            const pat = patients[idx];
            const visits = Array.isArray(pat.visits) ? [...pat.visits] : [];
            let vIdx = -1;
            if (visitId) vIdx = visits.findIndex(v => v.visitId === visitId);
            if (vIdx < 0 && !isPlaceholderInvKey(targetInvKey)) {
                vIdx = visits.findIndex(v => cleanInvKey(v.invoiceNo) === targetInvKey);
            }
            if (vIdx < 0 && normPrev) {
                vIdx = visits.findIndex(v => normalizeYmd(v.appointmentDate || v.date || v.timestamp) === normPrev);
            }
            if (vIdx < 0 && visits.length > 0) vIdx = 0;
            if (vIdx >= 0) {
                visits[vIdx] = {
                    ...visits[vIdx],
                    appointmentDate: normAppt,
                    date: normAppt,
                    lastVisitDate: normAppt
                };
                pat.visits = visits;
                patients[idx] = pat;
                writeJsonStorage(STORAGE_KEYS.patients, patients.slice(0, 300));
            }
        }

        // Update matching pending intake visit if present
        const intakes = readJsonStorage(STORAGE_KEYS.pendingIntakes, []);
        if (Array.isArray(intakes) && intakes.length > 0) {
            let changedIntake = false;
            const updatedIntakes = intakes.map(it => {
                if (!it) return it;
                const matchVid = visitId && it.visitId && it.visitId === visitId;
                const matchIdentity = samePatientIdentity(it, { opNumber, phone, fullName }) &&
                    (!normPrev || normalizeYmd(it.appointmentDate || it.date) === normPrev);
                if (matchVid || matchIdentity) {
                    changedIntake = true;
                    return { ...it, date: normAppt, appointmentDate: normAppt };
                }
                return it;
            });
            if (changedIntake) writeJsonStorage(STORAGE_KEYS.pendingIntakes, updatedIntakes);
        }

        saveAppointmentDateOverride({
            visitId,
            invoiceNo,
            opNumber,
            phone,
            fullName,
            previousDate: normPrev,
            appointmentDate: normAppt
        });
        await syncIntakeAppointmentToSchedule({
            visitId,
            opNumber,
            phone,
            fullName,
            doctorConsulted: (idx >= 0 && patients[idx].doctorConsulted) ? patients[idx].doctorConsulted : '',
            chiefComplaint: (idx >= 0 && patients[idx].diseaseHistory) ? patients[idx].diseaseHistory : '',
            appointmentDate: normAppt
        });
        markLocalChange();

        const payload = {
            action: 'updatePatientAppointmentDate',
            visitId,
            invoiceNo: !isPlaceholderInvKey(targetInvKey) ? invoiceNo : '',
            opNumber,
            phone,
            fullName,
            previousDate: normPrev,
            appointmentDate: normAppt
        };

        try {
            const res = await fetchWithTimeout(SCRIPT_URL, {
                method: 'POST',
                headers: { 'Content-Type': 'text/plain;charset=utf-8' },
                body: JSON.stringify(payload)
            }, 12000);
            const txt = await res.text();
            let json = null;
            try { json = JSON.parse(txt); } catch (_) {}
            if (json && json.status === 'success' && json.updated !== false) {
                return { ok: true, synced: true, appointmentDate: normAppt };
            }
        } catch (_) {}

        queuePendingRegistration(payload);
        return { ok: true, synced: false, appointmentDate: normAppt };
    }

    function clearAllLocalData() {
        writeJsonStorage(STORAGE_KEYS.patients, []);
        writeJsonStorage(STORAGE_KEYS.invoices, []);
        writeJsonStorage(STORAGE_KEYS.appointments, []);
        writeJsonStorage(STORAGE_KEYS.pendingSync, []);
        writeJsonStorage(STORAGE_KEYS.visitStatusOverrides, []);
        writeJsonStorage(STORAGE_KEYS.pendingIntakes, []);
        writeJsonStorage(STORAGE_KEYS.appointmentDateOverrides, []);
        writeJsonStorage(STORAGE_KEYS.paymentDetailsOverrides, []);
        try {
            localStorage.removeItem('dental_recent_searches');
            localStorage.removeItem('dental_cached_patients_directory');
            localStorage.removeItem(STORAGE_KEYS.patients);
            localStorage.removeItem(STORAGE_KEYS.invoices);
            localStorage.removeItem(STORAGE_KEYS.appointments);
            localStorage.removeItem(STORAGE_KEYS.pendingSync);
            localStorage.removeItem(STORAGE_KEYS.visitStatusOverrides);
            localStorage.removeItem(STORAGE_KEYS.pendingIntakes);
            localStorage.removeItem(STORAGE_KEYS.appointmentDateOverrides);
            localStorage.removeItem(STORAGE_KEYS.paymentDetailsOverrides);
        } catch (_) {}
        _lastSyncData = { patients: [], invoices: [], appointments: [], fromCloud: true };
        _lastSyncAt = Date.now();
        _lastSyncPromise = null;
    }

    async function forceDeleteAllData(adminPassword) {
        const res = await fetchWithTimeout(SCRIPT_URL, {
            method: 'POST',
            headers: { 'Content-Type': 'text/plain;charset=utf-8' },
            body: JSON.stringify({
                action: 'forceDeleteAll',
                password: String(adminPassword || '').trim()
            })
        }, 20000);
        const txt = await res.text();
        let json = null;
        try { json = JSON.parse(txt); } catch (_) {}
        if (!json || json.status !== 'success') {
            throw new Error((json && json.message) || 'Failed to delete sheet data. Ensure Code.gs is deployed.');
        }
        clearAllLocalData();
        return json;
    }

    function parsePatientsImportText(rawText) {
        const text = String(rawText || '').trim();
        if (!text) return [];

        if (text.startsWith('[') || text.startsWith('{')) {
            try {
                const parsed = JSON.parse(text);
                const arr = Array.isArray(parsed) ? parsed : (Array.isArray(parsed.patients) ? parsed.patients : [parsed]);
                return arr.map(it => ({
                    opNumber: String(it.opNumber || it.op || it.opNo || '').trim(),
                    fullName: String(it.fullName || it.name || it.patientName || '').trim(),
                    phone: String(it.phone || it.mobile || '').trim(),
                    address: String(it.address || it.email || '').trim(),
                    age: String(it.age || extractAgeFromDob(it.dob, '') || '').trim(),
                    dob: String(it.dob || '').trim(),
                    gender: String(it.gender || 'Not Specified').trim() || 'Not Specified',
                    doctorConsulted: cleanDoctor(it.doctorConsulted || it.doctor) || 'Dr. Jeswin Jose BDS',
                    medicalHistory: String(it.medicalHistory || '').trim(),
                    drugAllergies: String(it.drugAllergies || it.allergies || it.allergy || '').trim(),
                    chiefComplaint: String(it.chiefComplaint || it.complaint || '').trim(),
                    diseaseHistory: String(it.diseaseHistory || it.treatment || '').trim()
                })).filter(p => p.fullName || p.phone);
            } catch (_) {}
        }

        const rows = parseCsv(text);
        if (!rows.length) return [];

        const firstRow = rows[0];
        const hasHeader = firstRow.some(h => {
            const l = String(h || '').toLowerCase();
            return l.includes('name') || l.includes('phone') || l.includes('mobile') || l.includes('op') || l.includes('address');
        });

        let colOp = -1, colName = 0, colPhone = 1, colAddr = 2, colAge = 3, colGender = 4, colDoc = 5, colMed = 6, colDis = 7;
        let colAllergy = -1, colComplaint = -1;
        if (hasHeader) {
            colOp = findCol(firstRow, ['op number', 'op no', 'opnum', 'op#', 'patient id', 'op', 'id'], -1, ['option', 'copy', 'hospital', 'operation', 'stop']);
            colName = findCol(firstRow, ['full name', 'patient name', 'name'], 0, ['doctor', 'dentist']);
            colPhone = findCol(firstRow, ['phone', 'mobile', 'contact', 'cell'], 1);
            colAddr = findCol(firstRow, ['address', 'place', 'location', 'city', 'email'], -1);
            colAge = findCol(firstRow, ['age', 'dob', 'birth'], -1);
            colGender = findCol(firstRow, ['gender', 'sex'], -1);
            colDoc = findCol(firstRow, ['doctor', 'consulted', 'dentist'], -1, ['charge', 'fee']);
            colMed = findCol(firstRow, ['medical'], -1);
            colAllergy = findCol(firstRow, ['allerg'], -1);
            colComplaint = findCol(firstRow, ['complaint', 'reason'], -1);
            colDis = findCol(firstRow, ['disease', 'treatment'], -1, ['charge', 'rate', 'nos']);
        } else if (firstRow.length >= 2 && /^(op|OP|[A-Z]{1,4}-?\d+)/i.test(firstRow[0]) && !/^\d{10}$/.test(firstRow[0])) {
            // Heuristic: OP, Name, Phone, Address, Age, Gender, Doctor
            colOp = 0; colName = 1; colPhone = 2; colAddr = 3; colAge = 4; colGender = 5; colDoc = 6; colMed = 7; colDis = 8;
        }

        const startIdx = hasHeader ? 1 : 0;
        const parsed = [];
        for (let i = startIdx; i < rows.length; i++) {
            const r = rows[i];
            const fullName = safeCell(r, colName);
            const phone = safeCell(r, colPhone);
            if (!fullName && !phone) continue;
            const rawAge = colAge >= 0 ? safeCell(r, colAge) : '';
            const ageNum = extractAgeFromDob(rawAge, rawAge);
            parsed.push({
                opNumber: colOp >= 0 ? safeCell(r, colOp) : '',
                fullName,
                phone,
                address: colAddr >= 0 ? safeCell(r, colAddr) : '',
                age: ageNum,
                dob: ageNum ? `${ageNum} yrs` : rawAge,
                gender: (colGender >= 0 ? safeCell(r, colGender) : '') || 'Not Specified',
                doctorConsulted: cleanDoctor(colDoc >= 0 ? safeCell(r, colDoc) : '') || 'Dr. Jeswin Jose BDS',
                medicalHistory: colMed >= 0 ? safeCell(r, colMed) : '',
                drugAllergies: colAllergy >= 0 ? safeCell(r, colAllergy) : '',
                chiefComplaint: colComplaint >= 0 ? safeCell(r, colComplaint) : '',
                diseaseHistory: colDis >= 0 ? safeCell(r, colDis) : ''
            });
        }
        return parsed;
    }

    async function importPatientsToCloud(patientsList) {
        if (!Array.isArray(patientsList) || patientsList.length === 0) {
            throw new Error('No valid patient records to import.');
        }
        const res = await fetchWithTimeout(SCRIPT_URL, {
            method: 'POST',
            headers: { 'Content-Type': 'text/plain;charset=utf-8' },
            body: JSON.stringify({
                action: 'importPatients',
                patients: patientsList
            })
        }, 25000);
        const txt = await res.text();
        let json = null;
        try { json = JSON.parse(txt); } catch (_) {}
        if (!json || json.status !== 'success') {
            throw new Error((json && json.message) || 'Failed to import patients to Google Sheet.');
        }
        await syncAllFromCloud({ force: true });
        return json;
    }

    global.ClinicCore = {
        SCRIPT_URL,
        SPREADSHEET_ID,
        PATIENTS_CSV_URL,
        APPOINTMENTS_CSV_URL,
        INVOICES_CSV_URL,
        CLINIC_TREATMENTS,
        TREATMENT_SUGGESTED_FEES,
        escapeHtml,
        digitsOnly,
        last10Digits,
        parseNum,
        roundMoney,
        cleanDoctor,
        cleanBillNo,
        cleanInvKey,
        localDateYmd,
        localTimestampStr,
        normalizeYmd,
        sortableDateTimeKey,
        formatDisplayDate,
        extractAgeFromDob,
        newInvoiceNo,
        distinctInvoiceNo,
        hasPayInfo,
        splitPaymentTag,
        addPaymentTag,
        decodePaymentTags,
        isDummyPatient,
        isDummyInvoice,
        isDummyAppointment,
        parseCustomCharges,
        samePatientIdentity,
        normalizeOpKey,
        normalizeInvoiceRecord,
        resolveInvoicePaymentDetails,
        savePaymentDetailsOverride,
        upsertLocalInvoice,
        upsertLocalPatient,
        queuePendingRegistration,
        flushPendingRegistrations,
        readJsonStorage,
        writeJsonStorage,
        STORAGE_KEYS,
        fetchWithTimeout,
        syncAllFromCloud,
        getCachedSnapshot,
        normalizePhone,
        attachPhoneValidation,
        PHONE_ERROR,
        findPendingVisit,
        mergeDuplicateAppointments,
        isAutoBooking,
        sameDoctor,
        getInvoiceItemRows,
        formatMoney,
        generatePrintableHtml,
        printInvoice,
        downloadInvoice,
        shareInvoiceWhatsApp,
        paymentGroup,
        downloadCsv,
        renderInvoiceModalContent,
        saveInvoiceOnlineAndLocal,
        completePatientTreatment,
        saveClinicalAssessment,
        updatePatientVisitStatus,
        updatePatientAppointmentDate,
        syncIntakeAppointmentToSchedule,
        saveAppointmentOffline,
        clearAllLocalData,
        forceDeleteAllData,
        parsePatientsImportText,
        importPatientsToCloud
    };
})(window);

