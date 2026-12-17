/**
 * Patient Registration & Revisit + Billing & Invoices + Appointments & Google Calendar
 * Google Apps Script Backend
 *
 * SPREADSHEET CONFIGURATION:
 * 1. Container-bound script: If this script was created from Google Sheets
 *    via (Extensions > Apps Script), it automatically connects to your sheet. Leave SPREADSHEET_ID empty.
 * 2. Standalone script: If created at script.google.com, copy your Google Sheet ID
 *    from its URL (https://docs.google.com/spreadsheets/d/YOUR_SHEET_ID/edit) and paste below.
 */
var SPREADSHEET_ID = "1MuzymftW2wzDV5C-ljLKXHo_NyqK6Xxp-PlI7pqbhls";

// CLINIC NOTIFICATION & GOOGLE CALENDAR EMAIL (Sanitized to prevent duplicate domain string)
var CLINIC_NOTIFICATION_EMAIL = "manjalymdc@gmail.com";
try {
  CLINIC_NOTIFICATION_EMAIL = (CLINIC_NOTIFICATION_EMAIL || "manjalymdc@gmail.com")
    .toString()
    .trim()
    .replace(/(@gmail\.com)+$/i, "") + "@gmail.com";
} catch(e) {}

var BACKEND_VERSION = 2; // Raise this when the website or app needs a newer Code.gs.

/**
 * Adds missing columns and the Appointments header row to sheets made by older versions.
 * Several devices can ask at the same moment after a new deployment, so only one may do it.
 */
function upgradeSheetsIfNeeded(ss) {
  var patients = ss.getSheetByName("Patients");
  var appointments = ss.getSheetByName("Appointments");
  var hasColumn = patients && patients.getLastRow() > 0 &&
    patients.getRange(1, 1, 1, Math.max(patients.getLastColumn(), 1)).getValues()[0].join('|').toLowerCase().indexOf('appointment date') !== -1;
  if (hasColumn && appointments && !appointmentsHeaderMissing(appointments)) return;

  var lock = LockService.getScriptLock();
  lock.waitLock(30000);
  try {
    getVisitsSheet(ss);
    getInvoicesSheet(ss);
    getAppointmentsSheet(ss);
    SpreadsheetApp.flush();
  } finally {
    lock.releaseLock();
  }
}

/** True when the first row is already a booking, so it would otherwise be read as column names and hidden. */
function appointmentsHeaderMissing(sheet) {
  return sheet.getLastRow() === 0 || /^APT-/i.test(String(sheet.getRange(1, 1).getValue()).trim());
}

function getSpreadsheet() {
  var ss = null;
  if (typeof SPREADSHEET_ID === 'string' && SPREADSHEET_ID.trim() !== "") {
    try {
      ss = SpreadsheetApp.openById(SPREADSHEET_ID.trim());
    } catch (e) {
      throw new Error("Could not open spreadsheet with ID: " + SPREADSHEET_ID + ". Details: " + e.message);
    }
  }

  if (!ss) {
    try {
      ss = SpreadsheetApp.getActiveSpreadsheet();
    } catch (e) {
      ss = null;
    }
  }

  if (!ss) {
    throw new Error("No connected Google Sheet found. If this is a standalone Apps Script project, please paste your Google Sheet ID into the SPREADSHEET_ID variable at the top of Code.gs.");
  }
  return ss;
}

/**
 * Retrieves the Google Calendar connected to the clinic doctor/admin (manjalymdc@gmail.com).
 * Client devices sync directly with their own connected Google Calendar.
 */
function getClinicCalendar() {
  var cal = null;
  if (CLINIC_NOTIFICATION_EMAIL && CLINIC_NOTIFICATION_EMAIL.indexOf("manjalymdc") !== -1) {
    try {
      cal = CalendarApp.getCalendarById(CLINIC_NOTIFICATION_EMAIL);
    } catch (e1) {
      Logger.log("getCalendarById notice: " + e1.toString());
    }
  }
  return cal;
}

/**
 * Safely creates or invites a Google Calendar event without throwing "Cannot invite organizer"
 * when the calendar or Session effective user matches CLINIC_NOTIFICATION_EMAIL (manjalymdc@gmail.com).
 */
function createCalendarEventSafe(cal, title, startTime, endTime, desc, patientEmail) {
  var clinicEmail = (CLINIC_NOTIFICATION_EMAIL || '').toLowerCase().trim();
  var effectiveUserEmail = '';
  try {
    effectiveUserEmail = Session.getEffectiveUser().getEmail().toLowerCase().trim();
  } catch (euErr) {}

  var calId = '';
  try {
    calId = cal.getId().toLowerCase().trim();
  } catch (cidErr) {}

  var guests = [];
  // Add patient email if valid and not organizer/clinic
  if (patientEmail) {
    var pEmailClean = patientEmail.toLowerCase().trim();
    if (pEmailClean !== clinicEmail && pEmailClean !== effectiveUserEmail && pEmailClean !== calId) {
      guests.push(patientEmail.trim());
    }
  }

  // Only invite clinic email as a guest IF the calendar being used is NOT owned by clinic email
  // (otherwise Google Calendar throws "Cannot invite organizer" and aborts event creation!)
  if (clinicEmail && calId !== clinicEmail && effectiveUserEmail !== clinicEmail) {
    guests.push(CLINIC_NOTIFICATION_EMAIL);
  }

  var options = {
    description: desc,
    location: "Dental Care Clinic & Hospital"
  };

  if (guests.length > 0) {
    options.guests = guests.join(',');
    options.sendInvites = true;
  }

  var event = cal.createEvent(title, startTime, endTime, options);
  try {
    event.removeAllReminders();
    event.addPopupReminder(15);   // 15 mins before popup
    event.addPopupReminder(60);   // 1 hour before popup
    event.addEmailReminder(1440); // 1 day before email notification
    event.addEmailReminder(120);  // 2 hours before email notification
  } catch (remErr) {
    Logger.log("addReminder warning: " + remErr.toString());
  }
  return event;
}

/**
 * Sends a rich email alert to manjalymdc@gmail.com whenever an appointment is booked or rescheduled.
 */
function sendAppointmentNotificationEmail(apt, isReschedule) {
  try {
    if (!CLINIC_NOTIFICATION_EMAIL) return;

    var pName = apt.patientName || 'Patient';
    var pPhone = apt.phone || 'N/A';
    var pDate = apt.date || '';
    var pTime = apt.time || '';
    var doc = apt.doctor || 'Attending Doctor';
    var reason = apt.reason || 'General Consultation';
    var notes = apt.notes || 'None';
    var aptId = apt.appointmentId || '';

    var subject = isReschedule
      ? ("🔄 Rescheduled Appointment: " + pName + " (" + pDate + " at " + pTime + ")")
      : ("📅 New Appointment: " + pName + " (" + pDate + " at " + pTime + ")");

    var calDate = pDate.replace(/[^0-9]/g, '');
    var calTime = (pTime || '10:00').replace(/[^0-9]/g, '');
    if (calTime.length === 3) calTime = '0' + calTime;
    if (calTime.length < 4) calTime = '1000';
    var startDT = calDate + 'T' + calTime.slice(0, 4) + '00';
    var endH = (parseInt(calTime.slice(0, 2), 10) || 10);
    var endM = (parseInt(calTime.slice(2, 4), 10) || 0) + 30;
    if (endM >= 60) { endH = (endH + 1) % 24; endM -= 60; }
    var pad = function(n) { return ('0' + n).slice(-2); };
    var endDT = calDate + 'T' + pad(endH) + pad(endM) + '00';
    var esc = escapeHtmlText;

    var calLink = "https://calendar.google.com/calendar/render?action=TEMPLATE&text=" +
      encodeURIComponent("Dental Appointment: " + pName + (doc ? " (" + doc + ")" : "")) +
      "&dates=" + startDT + "/" + endDT +
      "&details=" + encodeURIComponent("Patient: " + pName + "\nPhone: " + pPhone + "\nDoctor: " + doc + "\nReason: " + reason + "\nNotes: " + notes + "\nAppointment ID: " + aptId) +
      "&location=" + encodeURIComponent("Dental Care Clinic") +
      "&add=" + encodeURIComponent(CLINIC_NOTIFICATION_EMAIL);

    var htmlBody = '<div style="font-family: Arial, sans-serif; max-width: 600px; margin: 0 auto; border: 1px solid #e2e8f0; border-radius: 12px; overflow: hidden;">' +
      '<div style="background: #0d9488; color: white; padding: 18px 24px; text-align: center;">' +
        '<h2 style="margin: 0; font-size: 20px;">' + (isReschedule ? '🔄 Appointment Rescheduled' : '📅 New Appointment Scheduled') + '</h2>' +
        '<p style="margin: 4px 0 0 0; opacity: 0.9; font-size: 13px;">Dental Care Clinic System Notification</p>' +
      '</div>' +
      '<div style="padding: 20px; background: #ffffff;">' +
        '<table style="width: 100%; border-collapse: collapse; font-size: 14px;">' +
          '<tr><td style="padding: 6px 0; color: #64748b; width: 130px;"><strong>Patient:</strong></td><td style="padding: 6px 0; color: #1e293b; font-weight: bold;">' + esc(pName) + '</td></tr>' +
          '<tr><td style="padding: 6px 0; color: #64748b;"><strong>Phone:</strong></td><td style="padding: 6px 0; color: #0d9488; font-weight: bold;"><a href="tel:' + esc(pPhone) + '">' + esc(pPhone) + '</a></td></tr>' +
          '<tr><td style="padding: 6px 0; color: #64748b;"><strong>Date:</strong></td><td style="padding: 6px 0; color: #1e293b; font-weight: bold;">' + pDate + '</td></tr>' +
          '<tr><td style="padding: 6px 0; color: #64748b;"><strong>Time:</strong></td><td style="padding: 6px 0; color: #1e293b; font-weight: bold;">' + pTime + '</td></tr>' +
          '<tr><td style="padding: 6px 0; color: #64748b;"><strong>Doctor:</strong></td><td style="padding: 6px 0; color: #1e293b;">' + esc(doc) + '</td></tr>' +
          '<tr><td style="padding: 6px 0; color: #64748b;"><strong>Treatment:</strong></td><td style="padding: 6px 0; color: #1e293b;">' + esc(reason) + '</td></tr>' +
          (notes ? ('<tr><td style="padding: 6px 0; color: #64748b;"><strong>Notes:</strong></td><td style="padding: 6px 0; color: #1e293b;">' + esc(notes) + '</td></tr>') : '') +
          '<tr><td style="padding: 6px 0; color: #64748b;"><strong>Appointment ID:</strong></td><td style="padding: 6px 0; color: #64748b;">' + aptId + '</td></tr>' +
        '</table>' +
        '<div style="text-align: center; margin-top: 20px; padding-top: 16px; border-top: 1px solid #f1f5f9;">' +
          '<a href="' + calLink + '" style="background: #0d9488; color: white; padding: 10px 20px; text-decoration: none; border-radius: 6px; font-weight: bold; display: inline-block;">📅 Open / Add to Google Calendar</a>' +
        '</div>' +
      '</div>' +
      '<div style="background: #f8fafc; padding: 10px; text-align: center; font-size: 11px; color: #94a3b8;">' +
        'Connected Google Calendar: ' + CLINIC_NOTIFICATION_EMAIL + ' • Automatic Reminders Active' +
      '</div>' +
    '</div>';

    MailApp.sendEmail({
      to: CLINIC_NOTIFICATION_EMAIL,
      subject: subject,
      htmlBody: htmlBody
    });
  } catch (mErr) {
    Logger.log("sendAppointmentNotificationEmail notice: " + mErr.toString());
  }
}

/**
 * The website and app also carry advance/balance inside Payment Mode, e.g. "Cash (Advance: 500.00, Balance: 1500.00)",
 * so the amounts survive on deployments that predate the Advance/Balance columns. Here they are moved to real columns.
 */
var PAYMENT_TAG_RE = /\s*\(Advance:\s*([\d.]+),\s*Balance:\s*([\d.]+)\)\s*$/i;

function applyPaymentTag(data) {
  if (!data || !data.paymentMode) return data;
  var raw = data.paymentMode.toString();
  var m = raw.match(PAYMENT_TAG_RE);
  if (!m) return data;
  data.paymentMode = raw.replace(PAYMENT_TAG_RE, '').trim() || 'Cash';
  if (parseMoneyVal(data.advancePayment) <= 0 && parseMoneyVal(data.balanceRemaining) <= 0) {
    data.advancePayment = m[1];
    data.balanceRemaining = m[2];
  }
  return data;
}

/** Moves tagged Payment Mode values already in a sheet into its Advance Payment / Balance Remaining columns. */
function migratePaymentTags(sheet) {
  var rows = sheet.getDataRange().getValues();
  if (!rows || rows.length <= 1) return 0;
  var headersLower = rows[0].map(function(h) { return (h || '').toString().toLowerCase().trim(); });
  var colMode = getHeaderColumnIndex(headersLower, ['payment mode'], [], -1);
  var colAdv = getHeaderColumnIndex(headersLower, ['advance payment', 'advance paid', 'advance'], [], -1);
  var colBal = getHeaderColumnIndex(headersLower, ['balance remaining', 'balance due', 'balance'], [], -1);
  if (colMode === -1 || colAdv === -1 || colBal === -1) return 0;
  var moved = 0;
  for (var r = 1; r < rows.length; r++) {
    if (!PAYMENT_TAG_RE.test((rows[r][colMode] || '').toString())) continue;
    var rec = applyPaymentTag({
      paymentMode: rows[r][colMode],
      advancePayment: rows[r][colAdv],
      balanceRemaining: rows[r][colBal]
    });
    sheet.getRange(r + 1, colMode + 1).setValue(rec.paymentMode);
    sheet.getRange(r + 1, colAdv + 1).setValue(parseMoneyVal(rec.advancePayment).toFixed(2));
    sheet.getRange(r + 1, colBal + 1).setValue(parseMoneyVal(rec.balanceRemaining).toFixed(2));
    moved++;
  }
  return moved;
}

/** Run once from the Apps Script editor after pasting this file: adds the new columns and moves tagged amounts. */
function setupAdvanceBalanceColumns() {
  var ss = getSpreadsheet();
  var visitsMoved = migratePaymentTags(getVisitsSheet(ss));
  var invoicesMoved = migratePaymentTags(getInvoicesSheet(ss));
  Logger.log('Advance/Balance columns ready. Rows updated: ' + (visitsMoved + invoicesMoved));
}

function parseMoneyVal(val) {
  if (val === null || val === undefined || val === '') return 0;
  if (typeof val === 'number') return isFinite(val) ? val : 0;
  var cleaned = val.toString().replace(/[^0-9.\-]/g, '');
  var n = parseFloat(cleaned);
  return isFinite(n) ? n : 0;
}

/**
 * Intelligent non-colliding column matcher (prioritizes primaryKeywords order)
 */
function getHeaderColumnIndex(headersLower, primaryKeywords, excludeKeywords, defaultIndex) {
  for (var k = 0; k < primaryKeywords.length; k++) {
    var pk = primaryKeywords[k];
    for (var c = 0; c < headersLower.length; c++) {
      var h = headersLower[c];
      var excluded = false;
      if (excludeKeywords && excludeKeywords.length > 0) {
        for (var e = 0; e < excludeKeywords.length; e++) {
          if (h.indexOf(excludeKeywords[e]) !== -1) {
            excluded = true;
            break;
          }
        }
      }
      if (excluded) continue;
      if (pk === 'id' || pk === 'op') {
        if (h === pk || h.indexOf(pk + ' ') === 0 || h.indexOf(' ' + pk) !== -1) return c;
      } else if (h.indexOf(pk) !== -1) {
        return c;
      }
    }
  }
  return defaultIndex;
}

/**
 * Robust non-overlapping sheet getters
 * NEVER use getActiveSheet() because insertSheet() changes the active sheet!
 */
function getVisitsSheet(ss) {
  var sheet = ss.getSheetByName("Patients") || ss.getSheetByName("Visits") || ss.getSheetByName("Patient_Visits");
  if (!sheet) {
    // If neither exists, pick the first sheet that is NOT "Invoices" and NOT "Appointments"
    var allSheets = ss.getSheets();
    for (var i = 0; i < allSheets.length; i++) {
      var sName = allSheets[i].getName();
      if (sName !== "Invoices" && sName !== "Appointments") {
        sheet = allSheets[i];
        break;
      }
    }
    if (!sheet) {
      sheet = ss.insertSheet("Patients");
    }
  }

  var headers = [
    'OP Number',
    'Timestamp', 
    'Full Name', 
    'Phone', 
    'Email', 
    'DOB', 
    'Gender', 
    'Medical History', 
    'Drug Allergies',
    'Chief Complaint',
    'Disease History', 
    'Treatment',
    'Treatment Charge',
    'Treatment Nos',
    'Treatment Rate',
    'Custom Charges',
    'Last Visit Date', 
    'Doctor Consulted',
    'Consultation Charge',
    'X-Ray Charge',
    'Pharmacy Charge',
    'Total Amount',
    'Advance Payment',
    'Balance Remaining',
    'Payment Mode',
    'Invoice No',
    'Google Drive Invoice URL',
    'Visit ID',
    'Visit Status',
    'Appointment Date'
  ];

  if (sheet.getLastRow() === 0) {
    sheet.appendRow(headers);
    sheet.getRange(1, 1, 1, headers.length).setFontWeight('bold').setBackground('#0d9488').setFontColor('#ffffff');
    sheet.setFrozenRows(1);
  } else {
    // Check existing headers: rename legacy 'ID' column to 'OP Number' and ensure required headers exist
    var lastCol = Math.max(sheet.getLastColumn(), 1);
    var existingHeaders = sheet.getRange(1, 1, 1, lastCol).getValues()[0];
    var existingHeadersLower = existingHeaders.map(function(h) { return (h || '').toString().toLowerCase().trim(); });

    var idColIdx = existingHeadersLower.indexOf('id');
    var opColIdx = -1;
    for (var oIdx = 0; oIdx < existingHeadersLower.length; oIdx++) {
      var eh = existingHeadersLower[oIdx];
      if (eh === 'op' || eh.indexOf('op number') !== -1 || eh.indexOf('op no') !== -1 || eh.indexOf('opnum') !== -1 || eh.indexOf('op#') !== -1) {
        opColIdx = oIdx;
        break;
      }
    }
    if (idColIdx !== -1 && opColIdx === -1) {
      sheet.getRange(1, idColIdx + 1).setValue('OP Number');
      existingHeadersLower[idColIdx] = 'op number';
    }
    
    var missingHeaders = [];
    for (var hIdx = 0; hIdx < headers.length; hIdx++) {
      var hName = headers[hIdx];
      var hLower = hName.toLowerCase().trim();
      var found = false;
      for (var eIdx = 0; eIdx < existingHeadersLower.length; eIdx++) {
        if (existingHeadersLower[eIdx] === hLower || existingHeadersLower[eIdx].indexOf(hLower) !== -1) {
          found = true;
          break;
        }
      }
      if (!found) {
        missingHeaders.push(hName);
      }
    }
    
    if (missingHeaders.length > 0) {
      for (var m = 0; m < missingHeaders.length; m++) {
        var newCol = lastCol + 1 + m;
        headerCell(sheet, newCol).setValue(missingHeaders[m]).setFontWeight('bold').setBackground('#0d9488').setFontColor('#ffffff');
      }
      if (missingHeaders.indexOf('Advance Payment') !== -1 || missingHeaders.indexOf('Balance Remaining') !== -1) {
        migratePaymentTags(sheet);
      }
    }
  }
  return sheet;
}

/**
 * Ensures the Patients sheet uses "OP Number" (instead of "ID") and backfills
 * permanent unique OP Numbers onto any existing patient rows that have a blank OP.
 */
function ensurePatientsOpNumbers(ss) {
  var visitsSheet = getVisitsSheet(ss);
  var data = visitsSheet.getDataRange().getValues();
  if (!data || data.length <= 1) return;

  var headersLower = data[0].map(function(h) { return (h || '').toString().toLowerCase().trim(); });
  var colOp = getHeaderColumnIndex(headersLower, ['op number', 'op no', 'opnum', 'op#', 'patient id', 'op'], ['option', 'copy', 'hospital', 'operation', 'stop'], -1);
  if (colOp === -1) colOp = headersLower.indexOf('id');
  if (colOp === -1) return;

  var colName = getHeaderColumnIndex(headersLower, ['full name', 'patient name', 'name', 'patient'], ['doctor', 'dentist'], 2);
  var colPhone = getHeaderColumnIndex(headersLower, ['phone', 'mobile', 'contact', 'cell'], [], 3);
  var colTime = getHeaderColumnIndex(headersLower, ['time', 'date', 'visit date', 'registered'], [], 1);

  var needsBackfill = false;
  for (var chk = 1; chk < data.length; chk++) {
    var cNameVal = (colName >= 0 && colName < data[chk].length) ? formatCellValue(data[chk][colName]) : '';
    var cPhoneVal = (colPhone >= 0 && colPhone < data[chk].length) ? formatCellValue(data[chk][colPhone]) : '';
    var cOpVal = (colOp >= 0 && colOp < data[chk].length) ? formatCellValue(data[chk][colOp]) : '';
    if ((cNameVal || cPhoneVal) && !cOpVal) {
      needsBackfill = true;
      break;
    }
  }
  if (!needsBackfill) return;

  var usedOps = {};
  var usedOpKeys = {};
  var knownCustomers = []; // { name, phoneDigits, op }

  var invSheet = ss.getSheetByName("Invoices");
  var invData = invSheet ? invSheet.getDataRange().getValues() : null;
  var invHeadersLower = [];
  var invColOp = -1, invColName = -1, invColPhone = -1;
  if (invData && invData.length > 1) {
    invHeadersLower = invData[0].map(function(h) { return (h || '').toString().toLowerCase().trim(); });
    invColOp = getHeaderColumnIndex(invHeadersLower, ['op number', 'op no', 'opnum', 'op#', 'patient id', 'op'], ['option', 'copy', 'hospital', 'operation', 'stop'], -1);
    invColName = getHeaderColumnIndex(invHeadersLower, ['patient name', 'full name', 'name', 'patient'], ['doctor', 'dentist'], 2);
    invColPhone = getHeaderColumnIndex(invHeadersLower, ['phone', 'mobile', 'contact', 'cell'], [], 3);
  }

  var registerCustomerOp = function(nameClean, phoneDigits, opVal) {
    if (!opVal) return;
    usedOps[opVal.toLowerCase()] = true;
    var key = opVal.toLowerCase().replace(/[^a-z0-9]/g, '');
    if (key) usedOpKeys[key] = true;
    knownCustomers.push({ name: nameClean, phoneDigits: phoneDigits, op: opVal });
  };

  var findCustomerOp = function(nameClean, phoneDigits) {
    for (var idx = 0; idx < knownCustomers.length; idx++) {
      var kc = knownCustomers[idx];
      var phoneMatch = phoneDigits && kc.phoneDigits && (
        phoneDigits === kc.phoneDigits ||
        (phoneDigits.length >= 10 && kc.phoneDigits.length >= 10 && phoneDigits.slice(-10) === kc.phoneDigits.slice(-10))
      );
      var nameMatch = nameClean && kc.name && nameClean === kc.name;
      if (phoneMatch && (nameMatch || !nameClean || !kc.name)) return kc.op;
      if (!phoneDigits && !kc.phoneDigits && nameClean && kc.name && nameClean === kc.name) return kc.op;
    }
    return '';
  };

  // Pass 1: gather all already-assigned OP numbers from Patients and Invoices
  for (var i = 1; i < data.length; i++) {
    var rowOp = formatCellValue(data[i][colOp]);
    if (!rowOp) continue;
    var rName = (colName >= 0 ? formatCellValue(data[i][colName]) : '').toLowerCase().replace(/\s+/g, ' ').trim();
    var rPhone = extractDigits(colPhone >= 0 ? formatCellValue(data[i][colPhone]) : '');
    registerCustomerOp(rName, rPhone, rowOp);
  }
  if (invData && invData.length > 1 && invColOp >= 0) {
    for (var j = 1; j < invData.length; j++) {
      var iOp = formatCellValue(invData[j][invColOp]);
      if (!iOp) continue;
      var iName = (invColName >= 0 ? formatCellValue(invData[j][invColName]) : '').toLowerCase().replace(/\s+/g, ' ').trim();
      var iPhone = extractDigits(invColPhone >= 0 ? formatCellValue(invData[j][invColPhone]) : '');
      registerCustomerOp(iName, iPhone, iOp);
    }
  }

  // Pass 2: assign fixed unique OP numbers for blank rows in Patients
  var seq = 1001;
  var defaultPfx = Utilities.formatDate(new Date(), Session.getScriptTimeZone(), "yyMM");
  var opColValues = [];
  var changed = false;

  for (var r = 1; r < data.length; r++) {
    var curOp = formatCellValue(data[r][colOp]);
    var curNameRaw = colName >= 0 ? formatCellValue(data[r][colName]) : '';
    var curName = curNameRaw.toLowerCase().replace(/\s+/g, ' ').trim();
    var curPhone = extractDigits(colPhone >= 0 ? formatCellValue(data[r][colPhone]) : '');

    if (!curOp && (curName || curPhone)) {
      var matchedOp = findCustomerOp(curName, curPhone);
      if (!matchedOp) {
        var rowDateStr = colTime >= 0 ? normalizeDate(data[r][colTime]) : '';
        var pfx = defaultPfx;
        if (/^\d{4}-\d{2}-\d{2}$/.test(rowDateStr)) {
          pfx = rowDateStr.slice(2, 4) + rowDateStr.slice(5, 7);
        }
        while (seq < 99999) {
          var cand = 'OP-' + pfx + '-' + seq;
          seq++;
          var candKey = cand.toLowerCase().replace(/[^a-z0-9]/g, '');
          if (!usedOps[cand.toLowerCase()] && !usedOpKeys[candKey]) {
            matchedOp = cand;
            break;
          }
        }
        if (matchedOp) registerCustomerOp(curName, curPhone, matchedOp);
      }
      if (matchedOp) {
        curOp = matchedOp;
        changed = true;
      }
    }
    opColValues.push([curOp]);
  }

  if (changed && opColValues.length > 0) {
    visitsSheet.getRange(2, colOp + 1, opColValues.length, 1).setValues(opColValues);
  }

  // Also backfill matching empty OP cells in Invoices sheet if OP Number column exists
  if (invData && invData.length > 1 && invColOp >= 0) {
    var invOpValues = [];
    var invChanged = false;
    for (var ir = 1; ir < invData.length; ir++) {
      var exInvOp = formatCellValue(invData[ir][invColOp]);
      if (!exInvOp) {
        var inName = (invColName >= 0 ? formatCellValue(invData[ir][invColName]) : '').toLowerCase().replace(/\s+/g, ' ').trim();
        var inPhone = extractDigits(invColPhone >= 0 ? formatCellValue(invData[ir][invColPhone]) : '');
        var foundOp = findCustomerOp(inName, inPhone);
        if (foundOp) {
          exInvOp = foundOp;
          invChanged = true;
        }
      }
      invOpValues.push([exInvOp]);
    }
    if (invChanged && invOpValues.length > 0) {
      invSheet.getRange(2, invColOp + 1, invOpValues.length, 1).setValues(invOpValues);
    }
  }
}

/**
 * Manual trigger helper: rename ID -> OP Number and backfill OP Numbers in Google Sheets.
 */
function setupOpNumbers() {
  var ss = getSpreadsheet();
  getInvoicesSheet(ss);
  ensurePatientsOpNumbers(ss);
}

/**
 * Appends a patient visit row aligning with the header columns dynamically
 */
function appendVisitRowMapped(sheet, data, headers) {
  var headerValues = sheet.getRange(1, 1, 1, Math.max(sheet.getLastColumn(), headers.length)).getValues()[0];
  var row = [];
  var customStr = Array.isArray(data.customCharges) ? JSON.stringify(data.customCharges) : (data.customCharges ? data.customCharges.toString() : '');
  
  for (var c = 0; c < headerValues.length; c++) {
    var h = (headerValues[c] || '').toString().toLowerCase().trim();
    var val = '';
    
    if (h.indexOf('time') !== -1) val = data.timestamp || '';
    else if (h === 'id' || h === 'op' || h.indexOf('op number') !== -1 || h.indexOf('op no') !== -1 || h.indexOf('opnum') !== -1 || h.indexOf('op#') !== -1 || h.indexOf('patient id') !== -1) val = data.opNumber || '';
    else if (h.indexOf('full') !== -1 || (h.indexOf('name') !== -1 && h.indexOf('doctor') === -1)) val = data.fullName || '';
    else if (h.indexOf('phone') !== -1 || h.indexOf('mobile') !== -1) val = data.phone ? "'" + data.phone.toString().trim() : '';
    else if (h.indexOf('address') !== -1) val = data.address || data.email || '';
    else if (h.indexOf('email') !== -1) val = data.email || data.address || '';
    else if (h.indexOf('age') !== -1) val = data.age || data.dob || '';
    else if (h.indexOf('dob') !== -1 || h.indexOf('birth') !== -1) val = data.dob || data.age || '';
    else if (h.indexOf('gender') !== -1 || h.indexOf('sex') !== -1) val = data.gender || '';
    else if (h.indexOf('medical') !== -1) val = data.medicalHistory || '';
    else if (h.indexOf('allerg') !== -1 || h.indexOf('drug') !== -1) val = data.drugAllergies || '';
    else if (h.indexOf('chief') !== -1 || h.indexOf('complaint') !== -1) val = data.chiefComplaint || '';
    else if (h.indexOf('disease') !== -1) val = data.diseaseHistory || data.chiefComplaint || '';
    else if (h.indexOf('appointment date') !== -1 || h.indexOf('appt date') !== -1) val = data.appointmentDate || data.date || data.lastVisitDate || '';
    else if (h.indexOf('last') !== -1 && h.indexOf('visit') !== -1) val = data.lastVisitDate || data.appointmentDate || '';
    else if (h.indexOf('doctor') !== -1) val = data.doctorConsulted || '';
    else if (h.indexOf('treatment charge') !== -1 || h.indexOf('procedure charge') !== -1) val = (parseFloat(data.treatmentCharge) || 0).toFixed(2);
    else if (h.indexOf('treatment nos') !== -1 || h.indexOf('nos') !== -1) val = (data.treatmentNos || data.nos || 1).toString();
    else if (h.indexOf('treatment rate') !== -1 || h.indexOf('rate') !== -1) val = (parseFloat(data.treatmentRate || data.rate) || parseFloat(data.treatmentCharge) || 0).toFixed(2);
    else if (h.indexOf('treatment') !== -1 || h.indexOf('procedure') !== -1) val = data.treatment || (parseFloat(data.totalAmount) > 0 ? data.diseaseHistory : '') || ''; // an unbilled complaint is not a treatment
    else if (h.indexOf('consult') !== -1) val = (parseFloat(data.consultationCharge) || 0).toFixed(2);
    else if (h.indexOf('xray') !== -1 || h.indexOf('x-ray') !== -1) val = (parseFloat(data.xrayCharge) || 0).toFixed(2);
    else if (h.indexOf('pharm') !== -1 || h.indexOf('medicin') !== -1) val = (parseFloat(data.pharmacyCharge) || 0).toFixed(2);
    else if (h.indexOf('custom') !== -1 || h.indexOf('extra') !== -1) val = customStr;
    else if (h.indexOf('advance') !== -1) val = (parseFloat(data.advancePayment) || 0).toFixed(2);
    else if (h.indexOf('balance') !== -1) val = (parseFloat(data.balanceRemaining) || 0).toFixed(2);
    else if (h.indexOf('total') !== -1 || h.indexOf('amount') !== -1) val = (parseFloat(data.totalAmount) || 0).toFixed(2);
    else if (h.indexOf('payment') !== -1 || h.indexOf('mode') !== -1) val = data.paymentMode || 'Cash';
    else if (h.indexOf('visit id') !== -1 || h === 'visitid') val = data.visitId || '';
    else if (h.indexOf('visit status') !== -1 || h === 'status') val = data.visitStatus || 'Pending';
    else if (h.indexOf('invoice') !== -1 && h.indexOf('drive') === -1 && h.indexOf('url') === -1) val = data.invoiceNo || '';
    else if (h.indexOf('drive') !== -1 || h.indexOf('url') !== -1 || h.indexOf('file') !== -1) val = data.driveFileUrl || '';
    
    row.push(val);
  }
  
  sheet.appendRow(row);
}

/** Old website versions reused invoice numbers across patients, so a number match alone is not enough. */
/** Header cell of a column, widening the sheet first: new sheets only have 26 columns and Apps Script rejects anything outside them. */
function headerCell(sheet, col) {
  var max = sheet.getMaxColumns();
  if (col > max) sheet.insertColumnsAfter(max, col - max);
  return sheet.getRange(1, col);
}

/**
 * Invoice number to compare by. Old bills of different patients can share a number such as INV-20261215-0002, so the
 * website and app add a suffix made from name and phone. Must match distinctInvoiceNo in clinic-core.js and api_service.dart.
 */
function invoiceKey(invoiceNo, name, phone) {
  var raw = formatCellValue(invoiceNo).trim().toLowerCase().replace(/^inv-/, '');
  var n = formatCellValue(name).trim().toLowerCase().replace(/\s+/g, ' ');
  if (!n || !/^\d{8}-0\d{3}$/.test(raw)) return raw;
  var seed = n + '|' + extractDigits(formatCellValue(phone)).slice(-10);
  var h = 0;
  for (var i = 0; i < seed.length; i++) h = (h * 31 + seed.charCodeAt(i)) % 1000003;
  return raw + '-' + (1000 + (h % 9000));
}

function isDifferentPatientName(a, b) {
  var norm = function(v) { return formatCellValue(v).toLowerCase().replace(/\s+/g, ' ').trim(); };
  var x = norm(a), y = norm(b);
  return Boolean(x && y && x !== y);
}

function upsertInvoiceRowMapped(sheet, data, driveUrl) {
  var invNo = invoiceKey(data.invoiceNo, data.fullName || data.name || data.patientName, data.phone);
  if (invNo && invNo !== 'sheet' && invNo !== 'inv-sheet' && sheet.getLastRow() > 1) {
    var rows = sheet.getDataRange().getValues();
    var headersLower = [];
    for (var hc = 0; hc < rows[0].length; hc++) {
      headersLower.push((rows[0][hc] || '').toString().toLowerCase().trim());
    }
    var colInvNo = getHeaderColumnIndex(headersLower, ['invoice no', 'invoice number', 'invoice', 'bill'], [], 0);
    var colRowName = getHeaderColumnIndex(headersLower, ['patient name', 'full name', 'patient', 'name'], ['doctor'], -1);
    var colRowPhone = getHeaderColumnIndex(headersLower, ['phone', 'mobile', 'contact', 'cell'], [], -1);
    for (var r = rows.length - 1; r >= 1; r--) {
      if (colRowName >= 0 && isDifferentPatientName(rows[r][colRowName], data.fullName || data.name || data.patientName)) continue;
      var rInv = invoiceKey(rows[r][colInvNo], colRowName >= 0 ? rows[r][colRowName] : '', colRowPhone >= 0 ? rows[r][colRowPhone] : '');
      if (rInv && rInv === invNo) {
        var customStr = Array.isArray(data.customCharges) ? JSON.stringify(data.customCharges) : (data.customCharges ? data.customCharges.toString() : '');
        var phoneStr = data.phone ? "'" + data.phone.toString().trim() : '';
        for (var ic = 0; ic < headersLower.length; ic++) {
          var ih = headersLower[ic];
          var ival = null;
          if (ih.indexOf('invoice') !== -1 || ih.indexOf('bill') !== -1) ival = data.invoiceNo || '';
          else if (ih === 'op' || ih.indexOf('op number') !== -1 || ih.indexOf('op no') !== -1 || ih.indexOf('opnum') !== -1 || ih.indexOf('op#') !== -1 || ih.indexOf('patient id') !== -1) ival = data.opNumber || '';
          else if (ih.indexOf('time') !== -1 || ih.indexOf('date') !== -1) ival = data.timestamp || '';
          else if (ih.indexOf('patient') !== -1 || (ih.indexOf('name') !== -1 && ih.indexOf('doctor') === -1)) ival = data.fullName || data.name || data.patientName || '';
          else if (ih.indexOf('phone') !== -1 || ih.indexOf('mobile') !== -1) ival = phoneStr;
          else if (ih.indexOf('doctor') !== -1) ival = data.doctorConsulted || '';
          else if (ih.indexOf('treatment charge') !== -1 || ih.indexOf('procedure charge') !== -1) ival = (parseFloat(data.treatmentCharge) || 0).toFixed(2);
          else if (ih.indexOf('treatment nos') !== -1 || ih.indexOf('nos') !== -1) ival = (data.treatmentNos || data.nos || 1).toString();
          else if (ih.indexOf('treatment rate') !== -1 || ih.indexOf('rate') !== -1) ival = (parseFloat(data.treatmentRate || data.rate) || parseFloat(data.treatmentCharge) || 0).toFixed(2);
          else if (ih.indexOf('treatment') !== -1) ival = data.treatment || data.diseaseHistory || '';
          else if (ih.indexOf('consult') !== -1) ival = (parseFloat(data.consultationCharge) || 0).toFixed(2);
          else if (ih.indexOf('xray') !== -1 || ih.indexOf('x-ray') !== -1) ival = (parseFloat(data.xrayCharge) || 0).toFixed(2);
          else if (ih.indexOf('pharm') !== -1 || ih.indexOf('med') !== -1) ival = (parseFloat(data.pharmacyCharge) || 0).toFixed(2);
          else if (ih.indexOf('custom') !== -1 || ih.indexOf('extra') !== -1) ival = customStr;
          else if (ih.indexOf('advance') !== -1) ival = (parseFloat(data.advancePayment) || 0).toFixed(2);
          else if (ih.indexOf('balance') !== -1) ival = (parseFloat(data.balanceRemaining) || 0).toFixed(2);
          else if (ih.indexOf('total') !== -1 || ih.indexOf('amount') !== -1) ival = (parseFloat(data.totalAmount) || 0).toFixed(2);
          else if (ih.indexOf('payment') !== -1 || ih.indexOf('mode') !== -1) ival = data.paymentMode || 'Cash';
          else if (ih.indexOf('address') !== -1 || ih.indexOf('place') !== -1) ival = data.address || data.email || '';
          else if ((ih.indexOf('drive') !== -1 || ih.indexOf('url') !== -1) && driveUrl) ival = driveUrl;
          if (ival !== null) {
            sheet.getRange(r + 1, ic + 1).setValue(ival);
          }
        }
        try { SpreadsheetApp.flush(); } catch (e) {}
        return;
      }
    }
  }
  appendInvoiceRowMapped(sheet, data, driveUrl);
}

function appendInvoiceRowMapped(sheet, data, driveUrl) {
  var headerValues = sheet.getRange(1, 1, 1, Math.max(sheet.getLastColumn(), 1)).getValues()[0];
  var row = [];
  var customStr = Array.isArray(data.customCharges) ? JSON.stringify(data.customCharges) : (data.customCharges ? data.customCharges.toString() : '');
  var phoneStr = data.phone ? "'" + data.phone.toString().trim() : '';

  for (var ic = 0; ic < headerValues.length; ic++) {
    var ih = (headerValues[ic] || '').toString().toLowerCase().trim();
    var ival = '';
    if (ih.indexOf('invoice') !== -1 || ih.indexOf('bill') !== -1) ival = data.invoiceNo || '';
    else if (ih === 'op' || ih.indexOf('op number') !== -1 || ih.indexOf('op no') !== -1 || ih.indexOf('opnum') !== -1 || ih.indexOf('op#') !== -1 || ih.indexOf('patient id') !== -1) ival = data.opNumber || '';
    else if (ih.indexOf('time') !== -1 || ih.indexOf('date') !== -1) ival = data.timestamp || '';
    else if (ih.indexOf('patient') !== -1 || (ih.indexOf('name') !== -1 && ih.indexOf('doctor') === -1)) ival = data.fullName || data.name || data.patientName || '';
    else if (ih.indexOf('phone') !== -1 || ih.indexOf('mobile') !== -1) ival = phoneStr;
    else if (ih.indexOf('doctor') !== -1) ival = data.doctorConsulted || '';
    else if (ih.indexOf('treatment charge') !== -1 || ih.indexOf('procedure charge') !== -1) ival = (parseFloat(data.treatmentCharge) || 0).toFixed(2);
    else if (ih.indexOf('treatment nos') !== -1 || ih.indexOf('nos') !== -1) ival = (data.treatmentNos || data.nos || 1).toString();
    else if (ih.indexOf('treatment rate') !== -1 || ih.indexOf('rate') !== -1) ival = (parseFloat(data.treatmentRate || data.rate) || parseFloat(data.treatmentCharge) || 0).toFixed(2);
    else if (ih.indexOf('treatment') !== -1) ival = data.treatment || data.diseaseHistory || '';
    else if (ih.indexOf('consult') !== -1) ival = (parseFloat(data.consultationCharge) || 0).toFixed(2);
    else if (ih.indexOf('xray') !== -1 || ih.indexOf('x-ray') !== -1) ival = (parseFloat(data.xrayCharge) || 0).toFixed(2);
    else if (ih.indexOf('pharm') !== -1 || ih.indexOf('med') !== -1) ival = (parseFloat(data.pharmacyCharge) || 0).toFixed(2);
    else if (ih.indexOf('custom') !== -1 || ih.indexOf('extra') !== -1) ival = customStr;
    else if (ih.indexOf('advance') !== -1) ival = (parseFloat(data.advancePayment) || 0).toFixed(2);
    else if (ih.indexOf('balance') !== -1) ival = (parseFloat(data.balanceRemaining) || 0).toFixed(2);
    else if (ih.indexOf('total') !== -1 || ih.indexOf('amount') !== -1) ival = (parseFloat(data.totalAmount) || 0).toFixed(2);
    else if (ih.indexOf('payment') !== -1 || ih.indexOf('mode') !== -1) ival = data.paymentMode || 'Cash';
    else if (ih.indexOf('address') !== -1 || ih.indexOf('place') !== -1) ival = data.address || data.email || '';
    else if (ih.indexOf('drive') !== -1 || ih.indexOf('url') !== -1) ival = driveUrl || '';
    row.push(ival);
  }
  sheet.appendRow(row);
}

function getInvoicesSheet(ss) {
  var sheet = ss.getSheetByName("Invoices");
  if (!sheet) {
    sheet = ss.insertSheet("Invoices");
    var headers = [
      'Invoice No',
      'OP Number',
      'Date & Time',
      'Patient Name',
      'Phone',
      'Doctor Consulted',
      'Treatment',
      'Treatment Charge',
      'Treatment Nos',
      'Treatment Rate',
      'Consultation Charge',
      'X-Ray Charge',
      'Pharmacy Charge',
      'Custom Charges',
      'Total Amount',
      'Advance Payment',
      'Balance Remaining',
      'Payment Mode',
      'Address',
      'Google Drive URL'
    ];
    sheet.appendRow(headers);
    sheet.getRange(1, 1, 1, headers.length).setFontWeight('bold').setBackground('#1e3a8a').setFontColor('#ffffff');
    sheet.setFrozenRows(1);
  } else {
    var lastCol = Math.max(sheet.getLastColumn(), 1);
    var existingHeaders = sheet.getRange(1, 1, 1, lastCol).getValues()[0].map(function(h) { return (h || '').toString().toLowerCase().trim(); });
    
    var requiredCols = [
      { name: 'OP Number', kw: ['op number', 'op no', 'op'] },
      { name: 'Treatment', kw: ['treatment name', 'treatment procedure', 'treatment'] },
      { name: 'Treatment Charge', kw: ['treatment charge', 'procedure charge'] },
      { name: 'Treatment Nos', kw: ['treatment nos', 'nos', 'qty'] },
      { name: 'Treatment Rate', kw: ['treatment rate', 'rate'] },
      { name: 'Custom Charges', kw: ['custom charges', 'custom', 'extra'] },
      { name: 'Advance Payment', kw: ['advance payment', 'advance paid', 'advance'] },
      { name: 'Balance Remaining', kw: ['balance remaining', 'balance due', 'balance'] },
      { name: 'Address', kw: ['address', 'place', 'location'] }
    ];

    for (var r = 0; r < requiredCols.length; r++) {
      var req = requiredCols[r];
      var found = false;
      for (var eh = 0; eh < existingHeaders.length; eh++) {
        for (var k = 0; k < req.kw.length; k++) {
          if (existingHeaders[eh].indexOf(req.kw[k]) !== -1) {
            found = true;
            break;
          }
        }
        if (found) break;
      }
      if (!found) {
        lastCol++;
        headerCell(sheet, lastCol).setValue(req.name).setFontWeight('bold').setBackground('#1e3a8a').setFontColor('#ffffff');
        existingHeaders.push(req.name.toLowerCase());
        if (req.name === 'Balance Remaining') migratePaymentTags(sheet);
      }
    }
  }
  return sheet;
}

function getAppointmentsSheet(ss) {
  var sheet = ss.getSheetByName("Appointments") || ss.insertSheet("Appointments");
  if (appointmentsHeaderMissing(sheet)) {
    var headers = [
      'Appointment ID',
      'Patient Name',
      'Phone',
      'Email',
      'Date',
      'Time',
      'Doctor',
      'Reason / Treatment',
      'Status',
      'Google Calendar Event ID',
      'Created At',
      'Notes'
    ];
    if (sheet.getLastRow() > 0) sheet.insertRowBefore(1);
    sheet.getRange(1, 1, 1, headers.length).setValues([headers]).setFontWeight('bold').setBackground('#0d9488').setFontColor('#ffffff');
    sheet.setFrozenRows(1);
  }
  return sheet;
}

/**
 * Handle POST requests
 */
function doPost(e) {
  var lock = LockService.getScriptLock();
  try {
    lock.waitLock(30000);
  } catch (err) {
    return createJsonResponse({ 'status': 'error', 'message': 'Server busy, please retry.' });
  }

  try {
    var ss = getSpreadsheet();
    var contents = e && e.postData && e.postData.contents ? e.postData.contents : "{}";
    var data = {};
    try {
      data = JSON.parse(contents);
    } catch (parseErr) {
      data = {};
    }

    if (e && e.parameter) {
      for (var paramKey in e.parameter) {
        if (!data.hasOwnProperty(paramKey)) {
          data[paramKey] = e.parameter[paramKey];
        }
      }
    }

    applyPaymentTag(data);

    var action = (e && e.parameter && e.parameter.action) || data.action || '';

    // 1. Add Appointment with Google Calendar sync
    if (action === 'addAppointment' || action === 'bookAppointment') {
      return handleAddAppointment(ss, data);
    }

    // 2. Reschedule Appointment with Google Calendar sync
    if (action === 'rescheduleAppointment') {
      return handleRescheduleAppointment(ss, data);
    }

    // 3. Update Appointment Status (Completed, Cancelled)
    if (action === 'updateAppointmentStatus') {
      return handleUpdateAppointmentStatus(ss, data);
    }

    // 4. Generate / Save Invoice on demand
    if (action === 'generateInvoice') {
      return handleGenerateInvoice(ss, data);
    }

    // 5. Sync All Appointments with Google Calendar
    if (action === 'syncCalendar') {
      return handleSyncCalendar(ss);
    }

    // 6. Get All Registered Patients Directory
    if (action === 'getPatients' || action === 'getAllPatients') {
      return handleGetPatients(ss);
    }

    // 7. Pharmacy Inventory & Stock Actions
    if (action === 'getPharmacyStock') {
      return handleGetPharmacyStock(ss);
    }
    if (action === 'addPharmacyItem') {
      return handleAddPharmacyItem(ss, data);
    }
    if (action === 'updatePharmacyStock') {
      return handleUpdatePharmacyStock(ss, data);
    }

    // 8. Accounts & Revenue Analytics
    if (action === 'getAccounts') {
      return handleGetAccounts(ss, data);
    }

    // 8b. Admin Force Delete All Sheet Data (requires Admin Password)
    if (action === 'forceDeleteAll') {
      return handleForceDeleteAll(ss, data);
    }

    // 8c. Bulk Import Patients into Google Sheet
    if (action === 'importPatients') {
      return handleImportPatients(ss, data);
    }

    // 8d. Doctor completes treatment details & generates invoice for a pending patient visit
    if (action === 'completePatientTreatment') {
      return handleCompletePatientTreatment(ss, data);
    }

    // 8d2. Doctor saves Medical & Clinical Assessment fields onto a visit
    if (action === 'saveClinicalAssessment') {
      return handleSaveClinicalAssessment(ss, data);
    }

    // 8e. Doctor marks a patient visit as Completed (or updates visit status)
    if (action === 'updatePatientVisitStatus') {
      return handleUpdatePatientVisitStatus(ss, data);
    }

    // 8f. Staff/Doctor sets or updates Appointment Date for a registered/revisited visit
    if (action === 'updatePatientAppointmentDate') {
      return handleUpdatePatientAppointmentDate(ss, data);
    }

    // 9. Default: Patient Registration / Revisit & Billing
    return handlePatientRegistration(ss, data);

  } catch (error) {
    return createJsonResponse({ status: 'error', message: error.toString() });
  } finally {
    lock.releaseLock();
  }
}

/**
 * Handle Patient Registration and Revisit
 */
function handlePatientRegistration(ss, data) {
  if (!(data.fullName || data.name || data.patientName || data.phone || data.opNumber || '').toString().trim()) {
    return createJsonResponse({ status: 'error', message: 'Patient name or phone is required.' });
  }
  try {
    ensurePatientsOpNumbers(ss);
  } catch (opInitErr) {
    Logger.log("ensurePatientsOpNumbers notice: " + opInitErr.toString());
  }
  var visitsSheet = getVisitsSheet(ss);
  var timestamp = data.timestamp || Utilities.formatDate(new Date(), Session.getScriptTimeZone(), "yyyy-MM-dd HH:mm:ss");
  var phoneStr = data.phone ? "'" + data.phone.toString().trim() : '';

  // Intelligent OP Number lookup & preservation for returning patient + unique OP generation
  var inputPhone = (data.phone || '').toString().trim();
  var inputPhoneDigits = extractDigits(inputPhone);
  var inputName = (data.fullName || data.name || '').toString().trim().toLowerCase().replace(/\s+/g, ' ');
  var inputOp = (data.opNumber || data.op || data.opNo || data.op_number || '').toString().trim();
  var inputOpKey = inputOp.toLowerCase().replace(/[^a-z0-9]/g, '');
  var existingOpNumber = '';
  var usedOpsMap = {};
  var usedOpKeysMap = {};
  var emptyOpTargets = [];

  var sheetsToCheck = [visitsSheet];
  var pSheet = ss.getSheetByName("Patients");
  if (pSheet && pSheet !== visitsSheet) sheetsToCheck.unshift(pSheet);
  var pvSheet = ss.getSheetByName("Patient_Visits");
  if (pvSheet && pvSheet !== visitsSheet && pvSheet !== pSheet) sheetsToCheck.push(pvSheet);
  var invCheckSheet = ss.getSheetByName("Invoices");
  if (invCheckSheet) sheetsToCheck.push(invCheckSheet);

  for (var sIdx = 0; sIdx < sheetsToCheck.length; sIdx++) {
    var checkSheet = sheetsToCheck[sIdx];
    var isInvCheck = (checkSheet === invCheckSheet);
    var existingRows = checkSheet.getDataRange().getValues();
    if (existingRows && existingRows.length > 1) {
      var sheetHeaders = existingRows[0].map(function(h) { return (h || '').toString().toLowerCase().trim(); });
      var cName = getHeaderColumnIndex(sheetHeaders, ['full name', 'patient name', 'name', 'patient'], ['doctor', 'dentist'], isInvCheck ? 2 : 1);
      var cPhone = getHeaderColumnIndex(sheetHeaders, ['phone', 'mobile', 'contact', 'cell'], [], isInvCheck ? 3 : 2);
      var cOp = getHeaderColumnIndex(sheetHeaders, ['op number', 'op no', 'opnum', 'op#', 'patient id', 'op'], ['option', 'copy', 'hospital', 'operation', 'stop'], -1);
      var cIdCol = isInvCheck ? -1 : sheetHeaders.indexOf('id');
      if (cOp === -1 && cIdCol !== -1) cOp = cIdCol;

      for (var r = 1; r < existingRows.length; r++) {
        var rowR = existingRows[r];
        var rowName = (cName >= 0 && cName < rowR.length ? formatCellValue(rowR[cName]) : '').toLowerCase().replace(/\s+/g, ' ').trim();
        var rowPhone = cPhone >= 0 && cPhone < rowR.length ? formatCellValue(rowR[cPhone]) : '';
        var rowPhoneDigits = extractDigits(rowPhone);
        var rowOp = cOp >= 0 && cOp < rowR.length ? formatCellValue(rowR[cOp]) : '';
        var rowIdOp = (cIdCol >= 0 && cIdCol < rowR.length) ? formatCellValue(rowR[cIdCol]) : '';
        if (!rowOp && rowIdOp) rowOp = rowIdOp;
        if (rowOp) {
          var ownerInfo = { name: rowName, phoneDigits: rowPhoneDigits };
          usedOpsMap[rowOp.toLowerCase()] = ownerInfo;
          var rKey = rowOp.toLowerCase().replace(/[^a-z0-9]/g, '');
          if (rKey) usedOpKeysMap[rKey] = ownerInfo;
        }

        var phoneMatches = inputPhoneDigits && rowPhoneDigits && (inputPhoneDigits === rowPhoneDigits || (inputPhoneDigits.length >= 10 && rowPhoneDigits.length >= 10 && inputPhoneDigits.slice(-10) === rowPhoneDigits.slice(-10)));
        var nameMatches = inputName && rowName && inputName === rowName;
        var rowOpKey = rowOp ? rowOp.toLowerCase().replace(/[^a-z0-9]/g, '') : '';
        var opConflict = Boolean(inputOpKey && rowOpKey && inputOpKey !== rowOpKey && inputName !== rowName);
        var opMatchesInput = Boolean(inputOp && rowOp && (inputOp.toLowerCase() === rowOp.toLowerCase() || (inputOpKey.length >= 2 && rowOpKey === inputOpKey)));
        var sameCustomer = !opConflict && Boolean((phoneMatches && (nameMatches || !inputName || !rowName)) || (opMatchesInput && (!inputName || !rowName || nameMatches)));

        if (sameCustomer) {
          if (rowOp && !existingOpNumber) {
            existingOpNumber = rowOp;
          }
          if (cOp >= 0 && !(cOp < rowR.length ? formatCellValue(rowR[cOp]) : '')) {
            emptyOpTargets.push({ sheet: checkSheet, row: r + 1, col: cOp + 1 });
          }
          if (cIdCol >= 0 && cIdCol !== cOp && !rowIdOp) {
            emptyOpTargets.push({ sheet: checkSheet, row: r + 1, col: cIdCol + 1 });
          }
        }
      }
    }
  }

  // OP Number Resolution: preserve established fixed OP for returning customer, or ensure unique OP for new customer
  if (existingOpNumber) {
    data.opNumber = existingOpNumber;
  } else if (inputOp && inputOp.length > 0) {
    var opOwner = usedOpsMap[inputOp.toLowerCase()] || (inputOpKey ? usedOpKeysMap[inputOpKey] : null);
    var opBelongsToOther = opOwner &&
      !(inputPhoneDigits && opOwner.phoneDigits && inputPhoneDigits.slice(-10) === opOwner.phoneDigits.slice(-10)) &&
      !(inputName && opOwner.name && inputName === opOwner.name);
    if (!opBelongsToOther) {
      data.opNumber = inputOp;
    } else {
      data.opNumber = '';
    }
  }
  if (!data.opNumber || data.opNumber.toString().trim() === '') {
    var pfx = Utilities.formatDate(new Date(), Session.getScriptTimeZone(), "yyMM");
    var baseSeq = Math.floor(1000 + Math.random() * 9000);
    for (var attempt = 0; attempt < 50; attempt++) {
      var cand = 'OP-' + pfx + '-' + (baseSeq + attempt);
      if (!usedOpsMap[cand.toLowerCase()]) {
        data.opNumber = cand;
        break;
      }
    }
    if (!data.opNumber) {
      data.opNumber = 'OP-' + pfx + '-' + new Date().getTime().toString().slice(-5);
    }
  } else {
    data.opNumber = data.opNumber.toString().trim();
  }

  // Backfill fixed OP onto older empty-OP rows belonging to this same customer
  for (var bt = 0; bt < emptyOpTargets.length; bt++) {
    try {
      emptyOpTargets[bt].sheet.getRange(emptyOpTargets[bt].row, emptyOpTargets[bt].col).setValue(data.opNumber);
    } catch (bfErr) {}
  }

  var consultation = parseFloat(data.consultationCharge) || 0;
  var treatmentCharge = parseFloat(data.treatmentCharge) || 0;
  var xray = parseFloat(data.xrayCharge) || 0;
  var pharmacy = parseFloat(data.pharmacyCharge) || 0;

  var customCharges = [];
  if (Array.isArray(data.customCharges)) {
    customCharges = data.customCharges;
  } else if (typeof data.customCharges === 'string' && data.customCharges.trim().length > 0) {
    try {
      var parsedCustom = JSON.parse(data.customCharges.trim());
      if (Array.isArray(parsedCustom)) customCharges = parsedCustom;
    } catch(e) {}
  }
  var customSum = 0;
  for (var ci = 0; ci < customCharges.length; ci++) {
    customSum += (parseFloat(customCharges[ci].amount) || 0);
  }
  data.customCharges = customCharges;

  var total = parseFloat(data.totalAmount) || (consultation + treatmentCharge + xray + pharmacy + customSum);
  var advancePayment = Math.max(0, parseFloat(data.advancePayment) || 0);
  var rawBal = data.balanceRemaining !== undefined && data.balanceRemaining !== '' ? parseFloat(data.balanceRemaining) : NaN;
  var paymentMode = data.paymentMode || 'Cash';
  var isPendingMode = paymentMode.toString().toLowerCase().indexOf('pending') !== -1;
  var balanceRemaining = 0;
  if (total > 0 && advancePayment >= total) {
    balanceRemaining = 0;
  } else if (advancePayment > 0 || isPendingMode) {
    var expBal = Math.max(0, total - advancePayment);
    balanceRemaining = (!isNaN(rawBal) && rawBal > 0) ? Math.min(rawBal, expBal) : expBal;
  } else {
    balanceRemaining = (!isNaN(rawBal) && rawBal > 0) ? rawBal : 0;
  }

  var staffIntakeOnly = data.staffIntakeOnly === true || data.staffIntakeOnly === 'true' || data.skipInvoice === true || data.skipInvoice === 'true';
  var visitStatus = (data.visitStatus || (staffIntakeOnly ? 'Pending' : 'Completed')).toString().trim();
  var datePrefix = Utilities.formatDate(new Date(), Session.getScriptTimeZone(), "yyyyMMdd");
  var visitId = (data.visitId || ('VIS-' + datePrefix + '-' + Math.floor(1000 + Math.random() * 9000))).toString().trim();

  // The website and app resend a visit when the first reply was lost: the row is already here, so do not add it twice.
  if (data.visitId && visitRowExists(visitsSheet, visitId, data.fullName || data.name)) {
    if (!staffIntakeOnly) {
      data.visitStatus = visitStatus;
      return handleCompletePatientTreatment(ss, data);
    }
    // Registered again while still waiting: take over the details that were filled in this time.
    var intakePatch = {};
    ['chiefComplaint', 'medicalHistory', 'drugAllergies', 'doctorConsulted'].forEach(function(f) {
      var v = (data[f] || '').toString().trim();
      if (v) intakePatch[f] = v;
    });
    if (intakePatch.chiefComplaint) intakePatch.diseaseHistory = intakePatch.chiefComplaint;
    updateVisitRowInSheets(ss, { visitId: visitId, fullName: data.fullName || data.name || '', exactOnly: true, pendingOnly: true }, intakePatch);
    return createJsonResponse({
      status: 'success',
      message: 'Patient intake saved for doctor!',
      duplicate: true,
      visitId: visitId,
      visitStatus: visitStatus,
      opNumber: data.opNumber || ''
    });
  }

  var randomSuffix = Math.floor(1000 + Math.random() * 9000);
  var invoiceNo = staffIntakeOnly ? '' : (data.invoiceNo || ('INV-' + datePrefix + '-' + randomSuffix));

  var docName = (data.doctorConsulted || '').toString().trim();
  if (docName.toLowerCase().indexOf('consulting specialist') !== -1) docName = '';

  var treatmentNos = parseInt(data.treatmentNos || data.nos, 10) || 1;
  var treatmentRate = parseFloat(data.treatmentRate || data.rate) || (treatmentNos > 0 && treatmentCharge > 0 ? (treatmentCharge / treatmentNos) : treatmentCharge);

  // Store Invoice in Google Drive only when not staff-only intake
  var driveResult = { fileUrl: '', downloadUrl: '', fileId: '' };
  var invoiceData = {
    invoiceNo: invoiceNo,
    timestamp: timestamp,
    date: data.date || (timestamp.indexOf(' ') !== -1 ? timestamp.split(' ')[0] : timestamp),
    fullName: data.fullName || data.name || 'Valued Patient',
    phone: data.phone || '',
    address: data.address || data.email || '',
    email: data.address || data.email || '',
    age: data.age || data.dob || '',
    dob: data.dob || data.age || '',
    opNumber: data.opNumber || '',
    gender: data.gender || '',
    doctorConsulted: docName || 'Attending Doctor',
    medicalHistory: data.medicalHistory || '',
    diseaseHistory: data.diseaseHistory || data.chiefComplaint || '',
    chiefComplaint: data.chiefComplaint || '',
    drugAllergies: data.drugAllergies || '',
    treatment: data.treatment || '',
    treatmentCharge: treatmentCharge,
    treatmentNos: treatmentNos,
    treatmentRate: treatmentRate,
    customCharges: customCharges,
    consultationCharge: consultation,
    xrayCharge: xray,
    pharmacyCharge: pharmacy,
    totalAmount: total,
    advancePayment: advancePayment,
    balanceRemaining: balanceRemaining,
    paymentMode: paymentMode
  };
  if (!staffIntakeOnly) {
    try {
      driveResult = saveInvoiceToGoogleDrive(invoiceData);
    } catch (driveErr) {
      Logger.log("Google Drive storage notice: " + driveErr.toString());
    }
  }

  // 1. Append to Visits Sheet dynamically aligned with headers
  var visitRecord = {
    visitId: visitId,
    visitStatus: visitStatus,
    timestamp: timestamp,
    fullName: data.fullName || data.name || '',
    phone: data.phone || '',
    address: data.address || data.email || '',
    email: data.address || data.email || '',
    age: data.age || data.dob || '',
    dob: data.dob || data.age || '',
    opNumber: data.opNumber || '',
    gender: data.gender || '',
    medicalHistory: data.medicalHistory || '',
    diseaseHistory: data.diseaseHistory || data.chiefComplaint || '',
    chiefComplaint: data.chiefComplaint || '',
    drugAllergies: data.drugAllergies || '',
    treatment: data.treatment || '',
    treatmentCharge: treatmentCharge,
    treatmentNos: treatmentNos,
    treatmentRate: treatmentRate,
    customCharges: customCharges,
    lastVisitDate: data.lastVisitDate || data.appointmentDate || data.date || timestamp,
    appointmentDate: data.appointmentDate || data.date || data.registrationDate || (timestamp.indexOf(' ') !== -1 ? timestamp.split(' ')[0] : timestamp),
    doctorConsulted: docName,
    consultationCharge: consultation,
    xrayCharge: xray,
    pharmacyCharge: pharmacy,
    totalAmount: total,
    advancePayment: advancePayment,
    balanceRemaining: balanceRemaining,
    paymentMode: paymentMode,
    invoiceNo: invoiceNo,
    driveFileUrl: driveResult.fileUrl || ''
  };
  appendVisitRowMapped(visitsSheet, visitRecord, [
    'Timestamp', 'OP Number', 'Full Name', 'Phone', 'Email', 'DOB', 'Gender', 
    'Medical History', 'Drug Allergies', 'Chief Complaint', 'Disease History', 'Treatment', 'Treatment Charge', 'Treatment Nos', 'Treatment Rate', 'Custom Charges', 'Last Visit Date', 'Doctor Consulted',
    'Consultation Charge', 'X-Ray Charge', 'Pharmacy Charge', 'Total Amount',
    'Advance Payment', 'Balance Remaining', 'Payment Mode', 'Invoice No', 'Google Drive Invoice URL', 'Visit ID', 'Visit Status', 'Appointment Date'
  ]);

  // If there is also a distinct Patients sheet separate from visitsSheet, keep it in sync
  if (pSheet && pSheet !== visitsSheet) {
    try {
      appendVisitRowMapped(pSheet, visitRecord, [
        'Timestamp', 'OP Number', 'Full Name', 'Phone', 'Email', 'DOB', 'Gender',
        'Medical History', 'Drug Allergies', 'Chief Complaint', 'Disease History', 'Last Visit Date', 'Doctor Consulted',
        'Consultation Charge', 'X-Ray Charge', 'Pharmacy Charge', 'Total Amount',
        'Advance Payment', 'Balance Remaining', 'Payment Mode', 'Invoice No', 'Google Drive Invoice URL', 'Visit ID', 'Visit Status', 'Appointment Date'
      ]);
    } catch (pErr) {
      Logger.log("Patients sheet sync notice: " + pErr.toString());
    }
  }

  // 2. Record in dedicated "Invoices" tab only when an invoice was generated with a positive charge
  if (!staffIntakeOnly && total > 0) {
    try {
      var invoicesSheet = getInvoicesSheet(ss);
      upsertInvoiceRowMapped(invoicesSheet, invoiceData, driveResult.fileUrl || '');
    } catch (invErr) {
      Logger.log("Invoices sheet logging notice: " + invErr.toString());
    }
  }

  return createJsonResponse({
    status: 'success',
    message: staffIntakeOnly ? 'Patient intake saved for doctor!' : 'Record saved successfully!',
    visitId: visitId,
    visitStatus: visitStatus,
    opNumber: invoiceData.opNumber,
    invoice: {
      invoiceNo: invoiceNo,
      visitId: visitId,
      visitStatus: visitStatus,
      timestamp: timestamp,
      date: invoiceData.date,
      fullName: invoiceData.fullName,
      phone: invoiceData.phone,
      address: invoiceData.address,
      email: invoiceData.email,
      age: invoiceData.age,
      dob: invoiceData.dob || (data.age ? (data.age + ' yrs') : ''),
      opNumber: invoiceData.opNumber,
      gender: invoiceData.gender,
      doctorConsulted: invoiceData.doctorConsulted,
      treatment: invoiceData.treatment,
      treatmentCharge: invoiceData.treatmentCharge,
      treatmentNos: invoiceData.treatmentNos,
      treatmentRate: invoiceData.treatmentRate,
      customCharges: invoiceData.customCharges,
      consultationCharge: consultation,
      xrayCharge: xray,
      pharmacyCharge: pharmacy,
      totalAmount: total,
      advancePayment: advancePayment,
      balanceRemaining: balanceRemaining,
      paymentMode: paymentMode,
      driveFileUrl: driveResult.fileUrl || '',
      driveDownloadUrl: driveResult.downloadUrl || ''
    }
  });
}

/** True when the sheet already has this visit id for the same patient name. */
function visitRowExists(sheet, visitId, fullName) {
  var rows = sheet.getDataRange().getValues();
  if (!rows || rows.length <= 1) return false;
  var headersLower = rows[0].map(function(h) { return (h || '').toString().toLowerCase().trim(); });
  var colVisitId = getHeaderColumnIndex(headersLower, ['visit id', 'visitid'], [], -1);
  if (colVisitId === -1) return false;
  var colName = getHeaderColumnIndex(headersLower, ['full name', 'patient name', 'name', 'patient'], ['doctor', 'dentist'], -1);
  var wanted = visitId.toLowerCase();
  for (var r = rows.length - 1; r >= 1; r--) {
    if (formatCellValue(rows[r][colVisitId]).toLowerCase() !== wanted) continue;
    if (colName === -1 || !isDifferentPatientName(rows[r][colName], fullName)) return true;
  }
  return false;
}

/**
 * Updates an existing visit row in Patients/Visits sheet by visitId, invoiceNo, or pending patient identity.
 * Returns true if an existing row was updated.
 */
function updateVisitRowInSheets(ss, matchInfo, patchFields) {
  var visitsSheet = getVisitsSheet(ss);
  var targetSheets = [visitsSheet];
  var pSheet = ss.getSheetByName("Patients");
  if (pSheet && pSheet !== visitsSheet) targetSheets.push(pSheet);
  var pvSheet = ss.getSheetByName("Patient_Visits");
  if (pvSheet && pvSheet !== visitsSheet && pvSheet !== pSheet) targetSheets.push(pvSheet);

  var targetVisitId = (matchInfo.visitId || '').toString().trim().toLowerCase();
  var targetInvNo = invoiceKey(matchInfo.invoiceNo, matchInfo.fullName || matchInfo.name, matchInfo.phone);
  var isValidTargetInv = Boolean(targetInvNo && targetInvNo !== 'sheet' && targetInvNo !== 'inv-sheet');
  var targetOp = (matchInfo.opNumber || '').toString().trim().toLowerCase().replace(/[^a-z0-9]/g, '');
  var targetPhone = extractDigits(matchInfo.phone || '');
  var targetPhone10 = targetPhone.length >= 10 ? targetPhone.slice(-10) : targetPhone;
  var targetName = (matchInfo.fullName || matchInfo.name || '').toString().toLowerCase().replace(/\s+/g, ' ').trim();
  var targetDate = (matchInfo.visitDate || matchInfo.date || '').toString().trim().split(' ')[0];

  var updatedAny = false;

  for (var sIdx = 0; sIdx < targetSheets.length; sIdx++) {
    var sh = targetSheets[sIdx];
    var rows = sh.getDataRange().getValues();
    if (!rows || rows.length <= 1) continue;

    var headersLower = [];
    for (var hc = 0; hc < rows[0].length; hc++) {
      headersLower.push((rows[0][hc] || '').toString().toLowerCase().trim());
    }

    var colVisitId = getHeaderColumnIndex(headersLower, ['visit id', 'visitid'], [], -1);
    var colStatus = getHeaderColumnIndex(headersLower, ['visit status', 'status'], [], -1);
    if (colStatus === -1 && patchFields.visitStatus !== undefined) {
      var nextCol = Math.max(sh.getLastColumn(), headersLower.length) + 1;
      headerCell(sh, nextCol).setValue('Visit Status').setFontWeight('bold').setBackground('#0d9488').setFontColor('#ffffff');
      headersLower.push('visit status');
      colStatus = headersLower.length - 1;
    }
    var colApptDate = getHeaderColumnIndex(headersLower, ['appointment date', 'appt date'], [], -1);
    if (colApptDate === -1 && patchFields.appointmentDate !== undefined) {
      var nextApptCol = Math.max(sh.getLastColumn(), headersLower.length) + 1;
      headerCell(sh, nextApptCol).setValue('Appointment Date').setFontWeight('bold').setBackground('#0d9488').setFontColor('#ffffff');
      headersLower.push('appointment date');
      colApptDate = headersLower.length - 1;
    }
    var colAdvance = getHeaderColumnIndex(headersLower, ['advance payment', 'advance paid', 'advance'], [], -1);
    if (colAdvance === -1 && patchFields.advancePayment !== undefined) {
      var nextAdvCol = Math.max(sh.getLastColumn(), headersLower.length) + 1;
      headerCell(sh, nextAdvCol).setValue('Advance Payment').setFontWeight('bold').setBackground('#0d9488').setFontColor('#ffffff');
      headersLower.push('advance payment');
    }
    var colBalance = getHeaderColumnIndex(headersLower, ['balance remaining', 'balance due', 'balance'], [], -1);
    if (colBalance === -1 && patchFields.balanceRemaining !== undefined) {
      var nextBalCol = Math.max(sh.getLastColumn(), headersLower.length) + 1;
      headerCell(sh, nextBalCol).setValue('Balance Remaining').setFontWeight('bold').setBackground('#0d9488').setFontColor('#ffffff');
      headersLower.push('balance remaining');
    }
    var colMedHist = getHeaderColumnIndex(headersLower, ['medical history', 'systemic medical'], [], -1);
    if (colMedHist === -1 && patchFields.medicalHistory !== undefined) {
      var nextMedCol = Math.max(sh.getLastColumn(), headersLower.length) + 1;
      headerCell(sh, nextMedCol).setValue('Medical History').setFontWeight('bold').setBackground('#0d9488').setFontColor('#ffffff');
      headersLower.push('medical history');
    }
    var colAllergies = getHeaderColumnIndex(headersLower, ['drug allergies', 'allerg'], [], -1);
    if (colAllergies === -1 && patchFields.drugAllergies !== undefined) {
      var nextAlgCol = Math.max(sh.getLastColumn(), headersLower.length) + 1;
      headerCell(sh, nextAlgCol).setValue('Drug Allergies').setFontWeight('bold').setBackground('#0d9488').setFontColor('#ffffff');
      headersLower.push('drug allergies');
    }
    var colInv = getHeaderColumnIndex(headersLower, ['invoice no', 'invoice number', 'invoice'], ['drive', 'url', 'file'], -1);
    var colOp = getHeaderColumnIndex(headersLower, ['op number', 'op no', 'opnum', 'op#', 'patient id', 'op'], ['option', 'copy', 'hospital', 'operation', 'stop'], -1);
    var colPhone = getHeaderColumnIndex(headersLower, ['phone', 'mobile', 'contact', 'cell'], [], -1);
    var colName = getHeaderColumnIndex(headersLower, ['full name', 'patient name', 'name', 'patient'], ['doctor', 'dentist'], -1);
    var colTime = getHeaderColumnIndex(headersLower, ['time', 'date', 'last visit', 'registered'], [], 0);
    var colTotalRow = getHeaderColumnIndex(headersLower, ['total amount', 'total', 'amount'], [], -1);

    var rowInvoiceKey = function(row) {
      return colInv >= 0 ? invoiceKey(row[colInv], colName >= 0 ? row[colName] : '', colPhone >= 0 ? row[colPhone] : '') : '';
    };
    var foundRowIdx = -1;
    // Pass 1: exact visitId or non-placeholder invoiceNo match
    for (var r = rows.length - 1; r >= 1; r--) {
      var rVid = colVisitId >= 0 ? formatCellValue(rows[r][colVisitId]).toLowerCase() : '';
      var rInv = rowInvoiceKey(rows[r]);
      if (targetVisitId && rVid && rVid === targetVisitId) {
        foundRowIdx = r + 1;
        break;
      }
      if (isValidTargetInv && rInv && rInv === targetInvNo && !(colName >= 0 && isDifferentPatientName(rows[r][colName], targetName))) {
        foundRowIdx = r + 1;
        break;
      }
    }

    if (matchInfo.pendingOnly && foundRowIdx !== -1 && colStatus >= 0 &&
        formatCellValue(rows[foundRowIdx - 1][colStatus]).toLowerCase().trim() !== 'pending') foundRowIdx = -1;

    // Pass 2: fallback to matching patient row (prefer unbilled Pending / Appointment-Date-matched / Active rows over already Completed/Removed)
    if (foundRowIdx === -1 && !matchInfo.exactOnly) {
      var bestUnbilledIdx = -1;
      var bestActiveIdx = -1;
      var bestFallbackIdx = -1;
      var normalizedTargetDate = targetDate ? normalizeDate(targetDate) : '';
      for (var r2 = rows.length - 1; r2 >= 1; r2--) {
        var rOp = colOp >= 0 ? formatCellValue(rows[r2][colOp]).toLowerCase().replace(/[^a-z0-9]/g, '') : '';
        var rPh = colPhone >= 0 ? extractDigits(formatCellValue(rows[r2][colPhone])) : '';
        var rPh10 = rPh.length >= 10 ? rPh.slice(-10) : rPh;
        var rNm = colName >= 0 ? formatCellValue(rows[r2][colName]).toLowerCase().replace(/\s+/g, ' ').trim() : '';
        var rSt = colStatus >= 0 ? formatCellValue(rows[r2][colStatus]).toLowerCase().trim() : '';
        var rDate = colTime >= 0 ? normalizeDate(formatCellValue(rows[r2][colTime])) : '';
        var rAppt = colApptDate >= 0 ? normalizeDate(formatCellValue(rows[r2][colApptDate])) : '';
        var rRowInv = colInv >= 0 ? formatCellValue(rows[r2][colInv]).trim() : '';
        var rRowTot = colTotalRow >= 0 ? (parseFloat(rows[r2][colTotalRow]) || 0) : 0;
        // A row already billed under another invoice belongs to a different visit: never overwrite its amounts.
        var rRowInvKey = rowInvoiceKey(rows[r2]);
        if (patchFields.invoiceNo && isValidTargetInv && rRowTot > 0 && rRowInvKey && rRowInvKey !== 'sheet' && rRowInvKey !== targetInvNo) continue;
        var rowDateMatches = Boolean(normalizedTargetDate && (rDate === normalizedTargetDate || rAppt === normalizedTargetDate));
        // A row with its own, different visit id on another date is a different visit.
        var rVid2 = colVisitId >= 0 ? formatCellValue(rows[r2][colVisitId]).toLowerCase() : '';
        if (targetVisitId && rVid2 && rVid2 !== targetVisitId && !rowDateMatches) continue;
        // Today's bill must not use up a visit booked for a later day.
        if (patchFields.invoiceNo && normalizedTargetDate && !rowDateMatches && (rAppt || rDate) > normalizedTargetDate) continue;

        var opMatch = targetOp.length >= 2 && rOp.length >= 2 && targetOp === rOp;
        var phMatch = (targetPhone10.length >= 10 && rPh10.length >= 10 && targetPhone10 === rPh10) ||
          (targetPhone.length >= 4 && rPh === targetPhone);
        var nmMatch = targetName && rNm && targetName === rNm;
        var nameOnlyMatch = !targetOp && !targetPhone && nmMatch;

        if (opMatch || (phMatch && (nmMatch || !targetName || !rNm)) || nameOnlyMatch) {
          var isDoneRow = (rSt === 'completed' || rSt === 'removed');
          var isUnbilledRow = !isDoneRow && rRowTot <= 0 && (!rRowInv || rRowInv.toLowerCase().indexOf('sheet') !== -1);
          var dateMatch = Boolean(normalizedTargetDate && ((rDate && rDate === normalizedTargetDate) || (rAppt && rAppt === normalizedTargetDate)));
          if (!isDoneRow) {
            if (isUnbilledRow && dateMatch && bestUnbilledIdx === -1) {
              bestUnbilledIdx = r2 + 1;
            }
            if (dateMatch && bestActiveIdx === -1) {
              bestActiveIdx = r2 + 1;
            }
            if (isUnbilledRow && bestUnbilledIdx === -1 && !normalizedTargetDate) {
              bestUnbilledIdx = r2 + 1;
            }
            if (bestActiveIdx === -1) bestActiveIdx = r2 + 1;
          } else if (dateMatch && bestFallbackIdx === -1) {
            bestFallbackIdx = r2 + 1;
          } else if (bestFallbackIdx === -1) {
            bestFallbackIdx = r2 + 1;
          }
        }
      }
      foundRowIdx = bestUnbilledIdx !== -1 ? bestUnbilledIdx : (bestActiveIdx !== -1 ? bestActiveIdx : bestFallbackIdx);
    }

    if (foundRowIdx === -1) continue;

    var customStr = Array.isArray(patchFields.customCharges)
      ? JSON.stringify(patchFields.customCharges)
      : (patchFields.customCharges ? patchFields.customCharges.toString() : '');

    for (var c = 0; c < headersLower.length; c++) {
      var h = headersLower[c];
      if (patchFields.visitId !== undefined && (h.indexOf('visit id') !== -1 || h === 'visitid')) {
        sh.getRange(foundRowIdx, c + 1).setValue(patchFields.visitId);
      } else if (patchFields.visitStatus !== undefined && (h.indexOf('visit status') !== -1 || h === 'status')) {
        sh.getRange(foundRowIdx, c + 1).setValue(patchFields.visitStatus);
      } else if (patchFields.statusIfPending !== undefined && (h.indexOf('visit status') !== -1 || h === 'status')) {
        var curStatus = formatCellValue(rows[foundRowIdx - 1][c]).toLowerCase();
        if (!curStatus || curStatus === 'pending') sh.getRange(foundRowIdx, c + 1).setValue(patchFields.statusIfPending);
      } else if (patchFields.appointmentDate !== undefined && (h.indexOf('appointment date') !== -1 || h.indexOf('appt date') !== -1)) {
        sh.getRange(foundRowIdx, c + 1).setValue(patchFields.appointmentDate);
      } else if (patchFields.lastVisitDate !== undefined && h.indexOf('last') !== -1 && h.indexOf('visit') !== -1) {
        sh.getRange(foundRowIdx, c + 1).setValue(patchFields.lastVisitDate);
      } else if (patchFields.timestamp !== undefined && h.indexOf('time') !== -1) {
        sh.getRange(foundRowIdx, c + 1).setValue(patchFields.timestamp);
      } else if (patchFields.doctorConsulted !== undefined && h.indexOf('doctor') !== -1) {
        sh.getRange(foundRowIdx, c + 1).setValue(patchFields.doctorConsulted);
      } else if (patchFields.medicalHistory !== undefined && (h.indexOf('medical history') !== -1 || h.indexOf('systemic medical') !== -1)) {
        sh.getRange(foundRowIdx, c + 1).setValue(patchFields.medicalHistory);
      } else if (patchFields.drugAllergies !== undefined && (h.indexOf('drug allergies') !== -1 || h.indexOf('allerg') !== -1)) {
        sh.getRange(foundRowIdx, c + 1).setValue(patchFields.drugAllergies);
      } else if (patchFields.chiefComplaint !== undefined && (h.indexOf('chief') !== -1 || h.indexOf('complaint') !== -1)) {
        sh.getRange(foundRowIdx, c + 1).setValue(patchFields.chiefComplaint);
      } else if (patchFields.diseaseHistory !== undefined && h.indexOf('disease') !== -1) {
        sh.getRange(foundRowIdx, c + 1).setValue(patchFields.diseaseHistory);
      } else if (patchFields.treatmentCharge !== undefined && (h.indexOf('treatment charge') !== -1 || h.indexOf('procedure charge') !== -1)) {
        sh.getRange(foundRowIdx, c + 1).setValue((parseFloat(patchFields.treatmentCharge) || 0).toFixed(2));
      } else if (patchFields.treatmentNos !== undefined && (h.indexOf('treatment nos') !== -1 || h.indexOf('nos') !== -1)) {
        sh.getRange(foundRowIdx, c + 1).setValue((patchFields.treatmentNos || 1).toString());
      } else if (patchFields.treatmentRate !== undefined && (h.indexOf('treatment rate') !== -1 || h.indexOf('rate') !== -1)) {
        sh.getRange(foundRowIdx, c + 1).setValue((parseFloat(patchFields.treatmentRate) || 0).toFixed(2));
      } else if (patchFields.treatment !== undefined && (h.indexOf('treatment') !== -1 || h.indexOf('procedure') !== -1) && h.indexOf('charge') === -1 && h.indexOf('nos') === -1 && h.indexOf('rate') === -1) {
        sh.getRange(foundRowIdx, c + 1).setValue(patchFields.treatment);
      } else if (patchFields.consultationCharge !== undefined && h.indexOf('consult') !== -1 && h.indexOf('doctor') === -1) {
        sh.getRange(foundRowIdx, c + 1).setValue((parseFloat(patchFields.consultationCharge) || 0).toFixed(2));
      } else if (patchFields.xrayCharge !== undefined && (h.indexOf('xray') !== -1 || h.indexOf('x-ray') !== -1)) {
        sh.getRange(foundRowIdx, c + 1).setValue((parseFloat(patchFields.xrayCharge) || 0).toFixed(2));
      } else if (patchFields.pharmacyCharge !== undefined && (h.indexOf('pharm') !== -1 || h.indexOf('medicin') !== -1)) {
        sh.getRange(foundRowIdx, c + 1).setValue((parseFloat(patchFields.pharmacyCharge) || 0).toFixed(2));
      } else if (patchFields.customCharges !== undefined && (h.indexOf('custom') !== -1 || h.indexOf('extra') !== -1)) {
        sh.getRange(foundRowIdx, c + 1).setValue(customStr);
      } else if (patchFields.advancePayment !== undefined && h.indexOf('advance') !== -1) {
        sh.getRange(foundRowIdx, c + 1).setValue((parseFloat(patchFields.advancePayment) || 0).toFixed(2));
      } else if (patchFields.balanceRemaining !== undefined && h.indexOf('balance') !== -1) {
        sh.getRange(foundRowIdx, c + 1).setValue((parseFloat(patchFields.balanceRemaining) || 0).toFixed(2));
      } else if (patchFields.totalAmount !== undefined && (h.indexOf('total') !== -1 || h.indexOf('amount') !== -1)) {
        sh.getRange(foundRowIdx, c + 1).setValue((parseFloat(patchFields.totalAmount) || 0).toFixed(2));
      } else if (patchFields.paymentMode !== undefined && (h.indexOf('payment') !== -1 || h.indexOf('mode') !== -1)) {
        sh.getRange(foundRowIdx, c + 1).setValue(patchFields.paymentMode);
      } else if (patchFields.invoiceNo !== undefined && h.indexOf('invoice') !== -1 && h.indexOf('drive') === -1 && h.indexOf('url') === -1) {
        sh.getRange(foundRowIdx, c + 1).setValue(patchFields.invoiceNo);
      } else if (patchFields.driveFileUrl !== undefined && (h.indexOf('drive') !== -1 || h.indexOf('url') !== -1 || h.indexOf('file') !== -1)) {
        sh.getRange(foundRowIdx, c + 1).setValue(patchFields.driveFileUrl);
      }
    }
    updatedAny = true;
  }

  if (updatedAny) {
    try { SpreadsheetApp.flush(); } catch (flushErr) {}
  }

  return updatedAny;
}

/**
 * Doctor enters treatment details & billing for a patient visit and generates invoice
 */
function handleCompletePatientTreatment(ss, data) {
  var timestamp = data.timestamp || Utilities.formatDate(new Date(), Session.getScriptTimeZone(), "yyyy-MM-dd HH:mm:ss");
  var consultation = parseFloat(data.consultationCharge) || 0;
  var treatmentCharge = parseFloat(data.treatmentCharge) || 0;
  var xray = parseFloat(data.xrayCharge) || 0;
  var pharmacy = parseFloat(data.pharmacyCharge) || 0;

  var customCharges = [];
  if (Array.isArray(data.customCharges)) {
    customCharges = data.customCharges;
  } else if (typeof data.customCharges === 'string' && data.customCharges.trim().length > 0) {
    try {
      var parsedCustom = JSON.parse(data.customCharges.trim());
      if (Array.isArray(parsedCustom)) customCharges = parsedCustom;
    } catch (e) {}
  }
  var customSum = 0;
  for (var ci = 0; ci < customCharges.length; ci++) {
    customSum += (parseFloat(customCharges[ci].amount) || 0);
  }

  var total = parseFloat(data.totalAmount) || (consultation + treatmentCharge + xray + pharmacy + customSum);
  var advancePayment = Math.max(0, parseFloat(data.advancePayment) || 0);
  var rawBal = data.balanceRemaining !== undefined && data.balanceRemaining !== '' ? parseFloat(data.balanceRemaining) : NaN;
  var paymentMode = data.paymentMode || 'Cash';
  var isPendingMode = paymentMode.toString().toLowerCase().indexOf('pending') !== -1;
  var balanceRemaining = 0;
  if (total > 0 && advancePayment >= total) {
    balanceRemaining = 0;
  } else if (advancePayment > 0 || isPendingMode) {
    var expBal = Math.max(0, total - advancePayment);
    balanceRemaining = (!isNaN(rawBal) && rawBal > 0) ? Math.min(rawBal, expBal) : expBal;
  } else {
    balanceRemaining = (!isNaN(rawBal) && rawBal > 0) ? rawBal : 0;
  }

  var datePrefix = Utilities.formatDate(new Date(), Session.getScriptTimeZone(), "yyyyMMdd");
  var randomSuffix = Math.floor(1000 + Math.random() * 9000);
  var invoiceNo = data.invoiceNo || ('INV-' + datePrefix + '-' + randomSuffix);
  var visitId = (data.visitId || ('VIS-' + datePrefix + '-' + Math.floor(1000 + Math.random() * 9000))).toString().trim();
  var visitStatus = (data.visitStatus || 'Invoice Generated').toString().trim();

  var doc = (data.doctorConsulted || '').toString().trim();
  if (doc.toLowerCase().indexOf('consulting specialist') !== -1) doc = '';
  var treatmentNos = parseInt(data.treatmentNos || data.nos, 10) || 1;
  var treatmentRate = parseFloat(data.treatmentRate || data.rate) || (treatmentNos > 0 && treatmentCharge > 0 ? (treatmentCharge / treatmentNos) : treatmentCharge);

  var invoiceData = {
    invoiceNo: invoiceNo,
    timestamp: timestamp,
    date: data.date || (timestamp.indexOf(' ') !== -1 ? timestamp.split(' ')[0] : timestamp),
    opNumber: (data.opNumber || '').toString().trim(),
    fullName: data.fullName || data.patientName || data.name || 'Valued Patient',
    phone: (data.phone || '').toString().trim(),
    address: data.address || data.email || '',
    email: data.email || data.address || '',
    dob: data.dob || data.age || '',
    age: data.age || data.dob || '',
    gender: data.gender || '',
    doctorConsulted: doc || 'Attending Doctor',
    treatment: data.treatment || data.diseaseHistory || '',
    treatmentCharge: treatmentCharge,
    treatmentNos: treatmentNos,
    treatmentRate: treatmentRate,
    customCharges: customCharges,
    consultationCharge: consultation,
    xrayCharge: xray,
    pharmacyCharge: pharmacy,
    totalAmount: total,
    advancePayment: advancePayment,
    balanceRemaining: balanceRemaining,
    paymentMode: paymentMode
  };

  var driveResult = { fileUrl: '', downloadUrl: '', fileId: '' };
  try {
    driveResult = saveInvoiceToGoogleDrive(invoiceData);
  } catch (driveErr) {
    Logger.log("Drive error: " + driveErr.toString());
  }

  if (total > 0) {
    try {
      var invoicesSheet = getInvoicesSheet(ss);
      upsertInvoiceRowMapped(invoicesSheet, invoiceData, driveResult.fileUrl || '');
    } catch (invErr) {
      Logger.log("Invoices sheet error: " + invErr.toString());
    }
  }

  var updated = updateVisitRowInSheets(
    ss,
    {
      visitId: visitId,
      invoiceNo: invoiceNo,
      opNumber: invoiceData.opNumber,
      phone: invoiceData.phone,
      fullName: invoiceData.fullName,
      visitDate: data.appointmentDate || invoiceData.date
    },
    {
      visitId: visitId,
      visitStatus: visitStatus,
      appointmentDate: data.appointmentDate || invoiceData.date,
      doctorConsulted: invoiceData.doctorConsulted,
      medicalHistory: data.medicalHistory !== undefined ? data.medicalHistory : undefined,
      drugAllergies: data.drugAllergies !== undefined ? data.drugAllergies : undefined,
      // A bill or payment that does not carry the complaint must leave the recorded one alone.
      chiefComplaint: data.chiefComplaint || undefined,
      diseaseHistory: (data.diseaseHistory && data.diseaseHistory !== invoiceData.treatment ? data.diseaseHistory : data.chiefComplaint) || undefined,
      treatment: invoiceData.treatment,
      treatmentCharge: treatmentCharge,
      treatmentNos: treatmentNos,
      treatmentRate: treatmentRate,
      customCharges: customCharges,
      consultationCharge: consultation,
      xrayCharge: xray,
      pharmacyCharge: pharmacy,
      totalAmount: total,
      advancePayment: advancePayment,
      balanceRemaining: balanceRemaining,
      paymentMode: paymentMode,
      invoiceNo: invoiceNo,
      driveFileUrl: driveResult.fileUrl || ''
    }
  );

  if (!updated) {
    var visitsSheet = getVisitsSheet(ss);
    appendVisitRowMapped(visitsSheet, {
      ...invoiceData,
      visitId: visitId,
      visitStatus: visitStatus,
      chiefComplaint: data.chiefComplaint || '',
      diseaseHistory: data.diseaseHistory || invoiceData.treatment,
      medicalHistory: data.medicalHistory || '',
      drugAllergies: data.drugAllergies || '',
      appointmentDate: data.appointmentDate || invoiceData.date,
      lastVisitDate: data.date || timestamp,
      driveFileUrl: driveResult.fileUrl || ''
    }, [
      'Timestamp', 'OP Number', 'Full Name', 'Phone', 'Email', 'DOB', 'Gender',
      'Medical History', 'Drug Allergies', 'Chief Complaint', 'Disease History',
      'Treatment', 'Treatment Charge', 'Treatment Nos', 'Treatment Rate', 'Custom Charges',
      'Last Visit Date', 'Doctor Consulted', 'Consultation Charge', 'X-Ray Charge', 'Pharmacy Charge', 'Total Amount',
      'Advance Payment', 'Balance Remaining', 'Payment Mode', 'Invoice No',
      'Google Drive Invoice URL', 'Visit ID', 'Visit Status', 'Appointment Date'
    ]);
  }

  return createJsonResponse({
    status: 'success',
    message: 'Treatment saved and invoice generated!',
    visitId: visitId,
    visitStatus: visitStatus,
    invoice: {
      invoiceNo: invoiceNo,
      visitId: visitId,
      visitStatus: visitStatus,
      timestamp: timestamp,
      date: invoiceData.date,
      opNumber: invoiceData.opNumber,
      fullName: invoiceData.fullName,
      patientName: invoiceData.fullName,
      phone: invoiceData.phone,
      address: invoiceData.address,
      email: invoiceData.email,
      doctorConsulted: invoiceData.doctorConsulted,
      treatment: invoiceData.treatment,
      treatmentCharge: invoiceData.treatmentCharge,
      treatmentNos: invoiceData.treatmentNos,
      treatmentRate: invoiceData.treatmentRate,
      customCharges: invoiceData.customCharges,
      consultationCharge: consultation,
      xrayCharge: xray,
      pharmacyCharge: pharmacy,
      totalAmount: total,
      advancePayment: advancePayment,
      balanceRemaining: balanceRemaining,
      paymentMode: paymentMode,
      driveFileUrl: driveResult.fileUrl || '',
      driveDownloadUrl: driveResult.downloadUrl || ''
    }
  });
}

/**
 * Doctor saves Medical & Clinical Assessment details for a patient visit
 */
function handleSaveClinicalAssessment(ss, data) {
  var patch = {
    doctorConsulted: (data.doctorConsulted || '').toString().trim(),
    medicalHistory: data.medicalHistory !== undefined ? data.medicalHistory.toString().trim() : '',
    drugAllergies: data.drugAllergies !== undefined ? data.drugAllergies.toString().trim() : '',
    chiefComplaint: data.chiefComplaint !== undefined ? data.chiefComplaint.toString().trim() : ''
  };
  if (data.chiefComplaint !== undefined) {
    patch.diseaseHistory = patch.chiefComplaint;
  }
  if (data.visitStatus) {
    patch.visitStatus = data.visitStatus.toString().trim();
  }
  var updated = updateVisitRowInSheets(
    ss,
    {
      visitId: data.visitId || '',
      invoiceNo: data.invoiceNo || '',
      opNumber: data.opNumber || '',
      phone: data.phone || '',
      fullName: data.fullName || data.patientName || data.name || '',
      visitDate: data.visitDate || data.appointmentDate || data.date || ''
    },
    patch
  );
  return createJsonResponse({
    status: 'success',
    updated: updated,
    message: updated ? 'Clinical assessment saved!' : 'Updated locally'
  });
}

/**
 * Doctor marks a patient visit as Completed (or updates visitStatus)
 */
function handleUpdatePatientVisitStatus(ss, data) {
  var visitStatus = (data.visitStatus || data.status || 'Completed').toString().trim();
  var updated = updateVisitRowInSheets(
    ss,
    {
      visitId: data.visitId || '',
      invoiceNo: data.invoiceNo || '',
      opNumber: data.opNumber || '',
      phone: data.phone || '',
      fullName: data.fullName || data.patientName || data.name || '',
      visitDate: data.visitDate || data.date || '',
      // A hidden copy is being closed: never touch any other visit of this patient.
      exactOnly: data.duplicateOnly === true || data.duplicateOnly === 'true'
    },
    {
      visitStatus: visitStatus
    }
  );
  return createJsonResponse({
    status: 'success',
    updated: updated,
    visitStatus: visitStatus,
    message: updated ? ('Visit marked as ' + visitStatus) : 'Updated locally'
  });
}

/**
 * Staff or Doctor sets/updates Appointment Date for a registered or revisited visit
 */
function handleUpdatePatientAppointmentDate(ss, data) {
  var apptDate = (data.appointmentDate || data.date || '').toString().trim();
  if (!apptDate) {
    return createJsonResponse({ status: 'error', message: 'Appointment date is required.' });
  }
  var patch = {
    appointmentDate: apptDate,
    lastVisitDate: apptDate
  };
  if (data.timestamp) {
    patch.timestamp = data.timestamp;
  }
  var updated = updateVisitRowInSheets(
    ss,
    {
      visitId: data.visitId || '',
      invoiceNo: data.invoiceNo || '',
      opNumber: data.opNumber || '',
      phone: data.phone || '',
      fullName: data.fullName || data.patientName || data.name || '',
      visitDate: data.previousDate || data.visitDate || ''
    },
    patch
  );
  return createJsonResponse({
    status: 'success',
    updated: updated,
    appointmentDate: apptDate,
    message: updated ? ('Appointment date updated to ' + apptDate) : 'Updated locally'
  });
}

/**
 * Handle On-Demand Invoice Generation (e.g. from search page)
 */
function handleGenerateInvoice(ss, data) {
  var timestamp = data.timestamp || Utilities.formatDate(new Date(), Session.getScriptTimeZone(), "yyyy-MM-dd HH:mm:ss");
  var consultation = parseFloat(data.consultationCharge) || 0;
  var treatmentCharge = parseFloat(data.treatmentCharge) || 0;
  var xray = parseFloat(data.xrayCharge) || 0;
  var pharmacy = parseFloat(data.pharmacyCharge) || 0;

  var customCharges = [];
  if (Array.isArray(data.customCharges)) {
    customCharges = data.customCharges;
  } else if (typeof data.customCharges === 'string' && data.customCharges.trim().length > 0) {
    try {
      var parsedCustom = JSON.parse(data.customCharges.trim());
      if (Array.isArray(parsedCustom)) customCharges = parsedCustom;
    } catch(e) {}
  }
  var customSum = 0;
  for (var ci = 0; ci < customCharges.length; ci++) {
    customSum += (parseFloat(customCharges[ci].amount) || 0);
  }
  var total = parseFloat(data.totalAmount) || (consultation + treatmentCharge + xray + pharmacy + customSum);
  var advancePayment = Math.max(0, parseFloat(data.advancePayment) || 0);
  var rawBal = data.balanceRemaining !== undefined && data.balanceRemaining !== '' ? parseFloat(data.balanceRemaining) : NaN;
  var paymentMode = data.paymentMode || 'Cash';
  var isPendingMode = paymentMode.toString().toLowerCase().indexOf('pending') !== -1;
  var balanceRemaining = 0;
  if (total > 0 && advancePayment >= total) {
    balanceRemaining = 0;
  } else if (advancePayment > 0 || isPendingMode) {
    var expBal = Math.max(0, total - advancePayment);
    balanceRemaining = (!isNaN(rawBal) && rawBal > 0) ? Math.min(rawBal, expBal) : expBal;
  } else {
    balanceRemaining = (!isNaN(rawBal) && rawBal > 0) ? rawBal : 0;
  }

  var randomSuffix = Math.floor(1000 + Math.random() * 9000);
  var datePrefix = Utilities.formatDate(new Date(), Session.getScriptTimeZone(), "yyyyMMdd");
  var invoiceNo = data.invoiceNo || ('INV-' + datePrefix + '-' + randomSuffix);

  var doc = (data.doctorConsulted || '').toString().trim();
  if (doc.toLowerCase().indexOf('consulting specialist') !== -1) doc = '';

  var treatmentNos = parseInt(data.treatmentNos || data.nos, 10) || 1;
  var treatmentRate = parseFloat(data.treatmentRate || data.rate) || (treatmentNos > 0 && treatmentCharge > 0 ? (treatmentCharge / treatmentNos) : treatmentCharge);

  var invoiceData = {
    invoiceNo: invoiceNo,
    timestamp: timestamp,
    date: data.date || (timestamp.indexOf(' ') !== -1 ? timestamp.split(' ')[0] : timestamp),
    opNumber: (data.opNumber || '').toString().trim(),
    fullName: data.fullName || data.patientName || data.name || 'Valued Patient',
    phone: (data.phone || '').toString().trim(),
    address: data.address || data.email || '',
    email: data.email || data.address || '',
    dob: data.dob || data.age || '',
    age: data.age || data.dob || '',
    gender: data.gender || '',
    doctorConsulted: doc || 'Attending Doctor',
    treatment: data.treatment || data.diseaseHistory || '',
    treatmentCharge: treatmentCharge,
    treatmentNos: treatmentNos,
    treatmentRate: treatmentRate,
    customCharges: customCharges,
    consultationCharge: consultation,
    xrayCharge: xray,
    pharmacyCharge: pharmacy,
    totalAmount: total,
    advancePayment: advancePayment,
    balanceRemaining: balanceRemaining,
    paymentMode: paymentMode
  };

  var driveResult = saveInvoiceToGoogleDrive(invoiceData);

  var invoicesSheet = getInvoicesSheet(ss);
  upsertInvoiceRowMapped(invoicesSheet, invoiceData, driveResult.fileUrl || '');

  try {
    var visitUpdated = updateVisitRowInSheets(
      ss,
      {
        visitId: data.visitId || '',
        invoiceNo: invoiceNo,
        opNumber: invoiceData.opNumber,
        phone: invoiceData.phone,
        fullName: invoiceData.fullName,
        visitDate: invoiceData.date
      },
      {
        visitStatus: data.visitStatus ? data.visitStatus.toString().trim() : undefined,
        statusIfPending: total > 0 ? 'Invoice Generated' : undefined,
        doctorConsulted: invoiceData.doctorConsulted,
        treatment: invoiceData.treatment,
        treatmentCharge: treatmentCharge,
        treatmentNos: treatmentNos,
        treatmentRate: treatmentRate,
        customCharges: customCharges,
        consultationCharge: consultation,
        xrayCharge: xray,
        pharmacyCharge: pharmacy,
        totalAmount: total,
        advancePayment: advancePayment,
        balanceRemaining: balanceRemaining,
        paymentMode: paymentMode,
        invoiceNo: invoiceNo,
        driveFileUrl: driveResult.fileUrl || ''
      }
    );
    if (!visitUpdated && total > 0) {
      var newVisit = {};
      for (var invField in invoiceData) newVisit[invField] = invoiceData[invField];
      newVisit.visitId = (data.visitId || ('VIS-' + datePrefix + '-' + Math.floor(1000 + Math.random() * 9000))).toString().trim();
      newVisit.visitStatus = (data.visitStatus || 'Invoice Generated').toString().trim();
      newVisit.diseaseHistory = invoiceData.treatment;
      newVisit.appointmentDate = invoiceData.date;
      newVisit.lastVisitDate = invoiceData.date;
      newVisit.driveFileUrl = driveResult.fileUrl || '';
      appendVisitRowMapped(getVisitsSheet(ss), newVisit, []);
    }
  } catch (visitSyncErr) {
    Logger.log("Visit sync notice in generateInvoice: " + visitSyncErr.toString());
  }

  return createJsonResponse({
    status: 'success',
    message: 'Invoice generated and stored successfully!',
    invoice: {
      invoiceNo: invoiceNo,
      timestamp: timestamp,
      date: invoiceData.date,
      opNumber: invoiceData.opNumber,
      fullName: invoiceData.fullName,
      patientName: invoiceData.fullName,
      phone: invoiceData.phone,
      address: invoiceData.address,
      email: invoiceData.email,
      doctorConsulted: invoiceData.doctorConsulted,
      treatment: invoiceData.treatment,
      treatmentCharge: invoiceData.treatmentCharge,
      treatmentNos: invoiceData.treatmentNos,
      treatmentRate: invoiceData.treatmentRate,
      customCharges: invoiceData.customCharges,
      consultationCharge: consultation,
      xrayCharge: xray,
      pharmacyCharge: pharmacy,
      totalAmount: total,
      advancePayment: advancePayment,
      balanceRemaining: balanceRemaining,
      paymentMode: paymentMode,
      driveFileUrl: driveResult.fileUrl || '',
      driveDownloadUrl: driveResult.downloadUrl || ''
    }
  });
}

/** Turns "2:30 PM", "02:30:00 PM" or "14:30" into "14:30". Anything unreadable becomes the default 10:00 slot. */
function toTime24h(raw) {
  var text = (raw || '').toString().toUpperCase();
  var m = text.match(/(\d{1,2}):(\d{2})/) || text.match(/(\d{1,2})()\s*[AP]\.?M/);
  if (!m) return '10:00';
  var hour = parseInt(m[1], 10);
  var minute = parseInt(m[2] || '0', 10);
  if (/P\.?M/.test(text) && hour < 12) hour += 12;
  if (/A\.?M/.test(text) && hour === 12) hour = 0;
  if (hour > 23 || minute > 59) return '10:00';
  return ('0' + hour).slice(-2) + ':' + ('0' + minute).slice(-2);
}

/**
 * Handle Appointment Booking with Google Calendar sync
 */
function handleAddAppointment(ss, data) {
  var aptSheet = getAppointmentsSheet(ss);
  var createdAt = Utilities.formatDate(new Date(), Session.getScriptTimeZone(), "yyyy-MM-dd HH:mm:ss");

  var dateStr = (data.date || '').toString().trim(); // YYYY-MM-DD
  var timeRaw = (data.time || data.timeSlot || '10:00').toString().trim(); // HH:mm or HH:mm AM/PM
  if (timeRaw.indexOf('1899') !== -1 || !timeRaw) timeRaw = '10:00';

  var timeStr = toTime24h(timeRaw);
  var hour = parseInt(timeStr.slice(0, 2), 10);
  var minute = parseInt(timeStr.slice(3), 10);

  var patientName = (data.patientName || data.fullName || '').toString().trim();
  var phone = (data.phone || '').toString().trim();
  var email = (data.email || '').toString().trim();
  var doctor = (data.doctor || data.doctorConsulted || '').toString().trim();
  if (doctor.toLowerCase().indexOf('consulting specialist') !== -1) doctor = '';
  var reason = (data.reason || data.treatment || 'Consultation & Checkup').toString().trim();
  var notes = (data.notes || '').toString().trim();
  var status = data.status || 'Scheduled';
  // Registration also sends a default 10:00 slot: it may only fill gaps in a booking that already exists.
  var isAutoBooking = notes.indexOf('Scheduled via Registration') !== -1;
  var hasNewTime = Boolean(data.time || data.timeSlot) && !isAutoBooking;
  var hasNewReason = Boolean(data.reason || data.treatment) && !isAutoBooking;

  // Deduplicate existing Scheduled appointment for same patient + same date (prevents duplicates on repeat registration saves)
  var existingRows = aptSheet.getDataRange().getValues();
  var targetPhoneDigits = extractDigits(phone);
  var targetPhone10 = targetPhoneDigits.length >= 10 ? targetPhoneDigits.slice(-10) : targetPhoneDigits;
  var targetNameClean = patientName.toLowerCase().replace(/\s+/g, ' ').trim();
  for (var er = existingRows.length - 1; er >= 1; er--) {
    var erRow = existingRows[er];
    var erStatus = formatCellValue(erRow[8]).toLowerCase().trim();
    if (erStatus === 'cancelled' || erStatus === 'completed') continue;
    var erDate = normalizeDate(erRow[4]);
    var erPhoneDigits = extractDigits(formatCellValue(erRow[2]));
    var erPhone10 = erPhoneDigits.length >= 10 ? erPhoneDigits.slice(-10) : erPhoneDigits;
    var erNameClean = formatCellValue(erRow[1]).toLowerCase().replace(/\s+/g, ' ').trim();
    var samePatient = (targetPhone10 && erPhone10 && targetPhone10 === erPhone10 && (!targetNameClean || !erNameClean || targetNameClean === erNameClean)) ||
      (!targetPhone10 && targetNameClean && erNameClean === targetNameClean);
    // Another doctor on the same day is a separate booking.
    var docKey = function(d) { return formatCellValue(d).replace(/\s*\(.*?\)/g, '').trim().toLowerCase(); };
    var otherDoctor = !isAutoBooking && docKey(doctor) && docKey(erRow[6]) && docKey(doctor) !== docKey(erRow[6]);
    if (samePatient && erDate === dateStr && !otherDoctor) {
      var existingAptId = formatCellValue(erRow[0]);
      var erDoctor = formatCellValue(erRow[6]);
      var erReason = formatCellValue(erRow[7]);
      var erNotes = formatCellValue(erRow[11]);
      var erTime = formatTimeCellValue(erRow[5]);
      var finalTime = hasNewTime ? timeStr : erTime;
      var finalDoctor = (doctor && (!isAutoBooking || !erDoctor)) ? doctor : erDoctor;
      var finalReason = (hasNewReason || !erReason) ? reason : erReason;
      var finalNotes = (notes && (!isAutoBooking || !erNotes)) ? notes : erNotes;
      if (finalTime !== erTime) aptSheet.getRange(er + 1, 6).setValue("'" + finalTime);
      if (finalDoctor !== erDoctor) aptSheet.getRange(er + 1, 7).setValue(finalDoctor);
      if (finalReason !== erReason) aptSheet.getRange(er + 1, 8).setValue(finalReason);
      if (finalNotes !== erNotes) aptSheet.getRange(er + 1, 12).setValue(finalNotes);
      if (finalTime !== erTime) moveCalendarEvent(formatCellValue(erRow[9]), dateStr, finalTime);
      return createJsonResponse({
        status: 'success',
        message: 'Appointment already scheduled for this date and updated.',
        appointment: {
          appointmentId: existingAptId,
          patientName: patientName,
          phone: phone,
          email: email,
          date: dateStr,
          time: finalTime,
          doctor: finalDoctor,
          reason: finalReason,
          status: formatCellValue(erRow[8]) || status,
          notes: finalNotes
        }
      });
    }
  }

  var aptId = 'APT-' + dateStr.replace(/[^0-9]/g, '') + '-' + Math.floor(1000 + Math.random() * 9000);

  // Sync with Google Calendar
  var calEventId = '';
  var calErrorMsg = '';
  try {
    var cal = getClinicCalendar();
    if (cal && dateStr) {
      var dateParts = dateStr.split('-');
      var year = parseInt(dateParts[0], 10);
      var month = parseInt(dateParts[1], 10) - 1;
      var day = parseInt(dateParts[2], 10);

      var startTime = new Date(year, month, day, hour, minute);
      var endTime = new Date(startTime.getTime() + 30 * 60 * 1000); // 30 minutes duration

      var title = 'Dental Appointment: ' + patientName + (doctor ? ' (' + doctor + ')' : '');
      var desc = 'Patient Name: ' + patientName + '\n' +
                 'Phone: ' + phone + '\n' +
                 (doctor ? 'Doctor: ' + doctor + '\n' : '') +
                 'Reason: ' + reason + '\n' +
                 (notes ? 'Notes: ' + notes + '\n' : '') +
                 'Appointment ID: ' + aptId;

      var event = createCalendarEventSafe(cal, title, startTime, endTime, desc, email);
      calEventId = event.getId();
    }
  } catch (calErr) {
    calErrorMsg = calErr.toString();
    Logger.log("Google Calendar error: " + calErr.toString());
  }

  // Prepend apostrophe to date & time so Google Sheets NEVER scrambles them with timezone auto-detection!
  aptSheet.appendRow([
    aptId,
    patientName,
    phone ? "'" + phone : '',
    email,
    dateStr ? "'" + dateStr : '',
    timeStr ? "'" + timeStr : '',
    doctor,
    reason,
    status,
    calEventId,
    createdAt,
    notes
  ]);

  var appointmentObj = {
    appointmentId: aptId,
    patientName: patientName,
    phone: phone,
    email: email,
    date: dateStr,
    time: timeStr,
    doctor: doctor,
    reason: reason,
    status: status,
    calEventId: calEventId,
    calError: calErrorMsg,
    createdAt: createdAt,
    notes: notes
  };

  // Instant notification email delivered to manjalymdc@gmail.com
  sendAppointmentNotificationEmail(appointmentObj, false);

  var msg = 'Appointment booked successfully and ready to sync with your device Google Calendar!';

  return createJsonResponse({
    status: 'success',
    message: msg,
    appointment: appointmentObj
  });
}

/** Moves an existing clinic calendar event to a new start time (30 minute slot). */
function moveCalendarEvent(calEventId, dateStr, timeStr) {
  if (!calEventId || !dateStr) return;
  try {
    var cal = getClinicCalendar();
    var event = cal ? cal.getEventById(calEventId) : null;
    if (!event) return;
    var dp = dateStr.split('-');
    var tp = timeStr.split(':');
    var start = new Date(parseInt(dp[0], 10), parseInt(dp[1], 10) - 1, parseInt(dp[2], 10), parseInt(tp[0], 10), parseInt(tp[1], 10) || 0);
    event.setTime(start, new Date(start.getTime() + 30 * 60 * 1000));
  } catch (moveErr) {
    Logger.log("Calendar move notice: " + moveErr.toString());
  }
}

/**
 * Handle Appointment Rescheduling with Google Calendar update
 */
function handleRescheduleAppointment(ss, data) {
  var aptSheet = getAppointmentsSheet(ss);
  var aptId = (data.appointmentId || '').toString().trim();
  var newDate = (data.newDate || data.date || '').toString().trim();
  var newTime = (data.newTime || data.time || '10:00').toString().trim();
  if (newTime.indexOf('1899') !== -1 || !newTime) newTime = '10:00';
  newTime = toTime24h(newTime);
  var newDoctor = (data.doctor || '').toString().trim();
  if (newDoctor.toLowerCase().indexOf('consulting specialist') !== -1) newDoctor = '';
  var notes = (data.notes || '').toString().trim();

  if (!aptId || !newDate) {
    return createJsonResponse({ status: 'error', message: 'Missing appointment ID or new date' });
  }

  var rangeData = aptSheet.getDataRange().getValues();
  if (!rangeData || rangeData.length <= 1) {
    return createJsonResponse({ status: 'error', message: 'No appointments in sheet' });
  }

  var headers = rangeData[0];
  var colId = 1, colName = 2, colPhone = 3, colDate = 5, colTime = 6, colDoctor = 7, colStatus = 9, colCal = 10, colNotes = 12;
  for (var c = 0; c < headers.length; c++) {
    var h = (headers[c] || '').toString().toLowerCase();
    if (h.indexOf('appointment id') !== -1 || (h.indexOf('id') !== -1 && h.indexOf('cal') === -1)) colId = c + 1;
    else if (h.indexOf('patient') !== -1 || (h.indexOf('name') !== -1 && h.indexOf('doctor') === -1)) colName = c + 1;
    else if (h.indexOf('phone') !== -1 || h.indexOf('contact') !== -1 || h.indexOf('mobile') !== -1) colPhone = c + 1;
    else if (h.indexOf('date') !== -1 && h.indexOf('created') === -1) colDate = c + 1;
    else if (h.indexOf('time') !== -1) colTime = c + 1;
    else if (h.indexOf('doctor') !== -1 || h.indexOf('dentist') !== -1) colDoctor = c + 1;
    else if (h.indexOf('status') !== -1) colStatus = c + 1;
    else if (h.indexOf('cal') !== -1 || h.indexOf('event') !== -1) colCal = c + 1;
    else if (h.indexOf('note') !== -1) colNotes = c + 1;
  }

  var foundRow = -1;
  var patientName = '';
  var patientPhone = (data.phone || data.patientPhone || '').toString().trim();
  var calEventId = '';

  for (var i = 1; i < rangeData.length; i++) {
    var rowId = formatCellValue(rangeData[i][colId - 1]);
    if (rowId === aptId) {
      foundRow = i + 1;
      patientName = formatCellValue(rangeData[i][colName - 1]);
      if (!patientPhone && colPhone - 1 < rangeData[i].length) {
        patientPhone = formatCellValue(rangeData[i][colPhone - 1]);
      }
      calEventId = (colCal - 1 < rangeData[i].length) ? formatCellValue(rangeData[i][colCal - 1]) : '';
      if (data.doctor === undefined && colDoctor - 1 < rangeData[i].length) {
        newDoctor = formatCellValue(rangeData[i][colDoctor - 1]);
      }
      break;
    }
  }

  if (foundRow === -1) {
    return createJsonResponse({ status: 'error', message: 'Appointment ' + aptId + ' not found in sheet' });
  }

  // Update date, time, doctor, status, notes
  aptSheet.getRange(foundRow, colDate).setValue("'" + newDate);
  if (newTime) aptSheet.getRange(foundRow, colTime).setValue("'" + newTime);
  aptSheet.getRange(foundRow, colDoctor).setValue(newDoctor);
  aptSheet.getRange(foundRow, colStatus).setValue("Rescheduled");
  if (notes) aptSheet.getRange(foundRow, colNotes).setValue(notes);

  // Update Google Calendar Event Time safely
  try {
    var cal = getClinicCalendar();
    if (cal) {
      var dateParts = newDate.split('-');
      var timeParts = newTime.split(':');
      var hour = timeParts.length > 0 ? parseInt(timeParts[0], 10) : 10;
      var min = timeParts.length > 1 ? parseInt(timeParts[1], 10) : 0;
      var startDateTime = new Date(parseInt(dateParts[0], 10), parseInt(dateParts[1], 10) - 1, parseInt(dateParts[2], 10), hour, min);
      var endDateTime = new Date(startDateTime.getTime() + 30 * 60 * 1000);
      var eventTitle = "Dental Appointment (Rescheduled): " + patientName + (newDoctor ? " (" + newDoctor + ")" : "");
      var eventDesc = "Patient: " + patientName + "\n" +
                      (patientPhone ? "Phone: " + patientPhone + "\n" : "") +
                      (newDoctor ? "Doctor: " + newDoctor + "\n" : "") +
                      (notes ? "Notes: " + notes + "\n" : "") +
                      "Appointment ID: " + aptId;

      var event = null;
      if (calEventId) {
        try {
          event = cal.getEventById(calEventId);
        } catch (getEvErr) {}
      }

      if (event) {
        event.setTime(startDateTime, endDateTime);
        event.setTitle(eventTitle);
        event.setDescription(eventDesc);
        try {
          event.removeAllReminders();
          event.addPopupReminder(15);
          event.addPopupReminder(60);
          event.addEmailReminder(1440);
          event.addEmailReminder(120);
        } catch (remErr) {}
      } else {
        var newEvent = createCalendarEventSafe(cal, eventTitle, startDateTime, endDateTime, eventDesc, '');
        aptSheet.getRange(foundRow, colCal).setValue(newEvent.getId());
      }
    }
  } catch (calErr) {
    Logger.log("Calendar reschedule notice: " + calErr.toString());
  }

  // Send reschedule notification email safely
  try {
    sendAppointmentNotificationEmail({
      appointmentId: aptId,
      patientName: patientName,
      phone: patientPhone,
      date: newDate,
      time: newTime,
      doctor: newDoctor,
      reason: 'Rescheduled Appointment',
      notes: notes
    }, true);
  } catch (mailErr) {
    Logger.log("Reschedule email notice: " + mailErr.toString());
  }

  return createJsonResponse({
    status: 'success',
    message: 'Appointment successfully rescheduled to ' + newDate + ' at ' + newTime + '!'
  });
}

/**
 * Handle Appointment Status Update (Completed / Cancelled)
 */
function handleUpdateAppointmentStatus(ss, data) {
  var aptSheet = getAppointmentsSheet(ss);
  var aptId = (data.appointmentId || '').toString().trim();
  var newStatus = (data.status || 'Completed').toString().trim();

  if (!aptId) {
    return createJsonResponse({ status: 'error', message: 'Missing appointment ID' });
  }

  var rangeData = aptSheet.getDataRange().getValues();
  if (!rangeData || rangeData.length <= 1) {
    return createJsonResponse({ status: 'error', message: 'No appointments in sheet' });
  }

  var headers = rangeData[0];
  var colId = 1, colStatus = 9, colCal = -1;
  for (var c = 0; c < headers.length; c++) {
    var h = (headers[c] || '').toString().toLowerCase();
    if (h.indexOf('appointment id') !== -1 || (h.indexOf('id') !== -1 && h.indexOf('cal') === -1)) colId = c + 1;
    else if (h.indexOf('status') !== -1) colStatus = c + 1;
    else if (h.indexOf('cal') !== -1 || h.indexOf('event') !== -1) colCal = c + 1;
  }

  var found = false;
  for (var i = 1; i < rangeData.length; i++) {
    var rowId = formatCellValue(rangeData[i][colId - 1]);
    if (rowId === aptId) {
      aptSheet.getRange(i + 1, colStatus).setValue(newStatus);
      var calEventId = colCal > 0 ? formatCellValue(rangeData[i][colCal - 1]) : '';
      if (newStatus.toLowerCase() === 'cancelled' && calEventId) {
        // Nobody should be reminded of a cancelled appointment. Rescheduling it later creates a new event.
        try {
          var cal = getClinicCalendar();
          var event = cal ? cal.getEventById(calEventId) : null;
          if (event) event.deleteEvent();
          aptSheet.getRange(i + 1, colCal).setValue('');
        } catch (calErr) {
          Logger.log("Calendar cancel notice: " + calErr.toString());
        }
      }
      found = true;
      break;
    }
  }

  if (found) {
    return createJsonResponse({ status: 'success', message: 'Appointment status updated to ' + newStatus });
  }
  return createJsonResponse({ status: 'error', message: 'Appointment not found' });
}

/**
 * Saves HTML invoice file to "Patient Invoices" folder in Google Drive
 */
function saveInvoiceToGoogleDrive(inv) {
  try {
    var folderName = "Patient Invoices";
    var folders = DriveApp.getFoldersByName(folderName);
    var folder;
    if (folders.hasNext()) {
      folder = folders.next();
    } else {
      folder = DriveApp.createFolder(folderName);
    }

    var cleanName = (inv.fullName || "Patient").replace(/[^a-zA-Z0-9]/g, "_");
    var fileName = "Invoice_" + inv.invoiceNo + "_" + cleanName + ".html";

    var htmlContent = buildInvoiceHtml(inv);
    var file = folder.createFile(fileName, htmlContent, MimeType.HTML);

    try {
      file.setSharing(DriveApp.Access.ANYONE_WITH_LINK, DriveApp.Permission.VIEW);
    } catch (permErr) {}

    return {
      fileId: file.getId(),
      fileUrl: file.getUrl(),
      downloadUrl: "https://drive.google.com/uc?export=download&id=" + file.getId()
    };
  } catch (err) {
    Logger.log("Drive error: " + err.toString());
    return { fileId: "", fileUrl: "", downloadUrl: "" };
  }
}

/**
 * Builds printable standalone HTML invoice template
 */
function escapeHtmlText(val) {
  return (val === null || val === undefined ? '' : val).toString()
    .replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
}

function buildInvoiceHtml(rawInv) {
  var inv = {};
  for (var f in rawInv) inv[f] = typeof rawInv[f] === 'string' ? escapeHtmlText(rawInv[f]) : rawInv[f];
  inv.customCharges = (Array.isArray(rawInv.customCharges) ? rawInv.customCharges : []).map(function(c) {
    return { title: escapeHtmlText(c && c.title), amount: c && c.amount };
  });
  var rawAge = (inv.age || inv.dob || '').toString().trim();
  var ageStr = /^\d{1,3}$/.test(rawAge) ? (rawAge + ' yrs') : (rawAge || 'N/A');
  var addrStr = inv.address || inv.email || 'N/A';
  var opStr = inv.opNumber || 'N/A';
  var payModeText = inv.paymentMode || 'Cash';
  var payStatus = (parseFloat(inv.balanceRemaining) || 0) > 0
    ? ('BALANCE DUE (' + payModeText + ')')
    : (payModeText.toString().toLowerCase().indexOf('pending') !== -1 ? 'PAYMENT PENDING' : ('PAID (' + payModeText + ')'));

  return '<!DOCTYPE html>' +
    '<html><head><meta charset="UTF-8"><title>Invoice ' + inv.invoiceNo + '</title>' +
    '<style>' +
    'body { font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Arial, sans-serif; padding: 25px; color: #1e293b; background: #fff; margin: 0; }' +
    '.invoice-box { max-width: 720px; margin: auto; border: 2px solid #000; padding: 24px; border-radius: 8px; }' +
    '.hospital-header { text-align: center; border-bottom: 2px solid #000; padding-bottom: 12px; margin-bottom: 16px; }' +
    '.hospital-name { font-size: 20px; font-weight: 800; letter-spacing: 0.5px; text-transform: uppercase; margin: 0; color: #000; }' +
    '.hospital-sub { font-size: 12px; font-weight: 600; color: #222; margin-top: 4px; }' +
    '.hospital-contact { font-size: 11px; color: #444; margin-top: 3px; }' +
    '.header { display: flex; justify-content: space-between; align-items: flex-start; border-bottom: 1.5px solid #000; padding-bottom: 10px; margin-bottom: 18px; }' +
    '.title { font-size: 17px; font-weight: 700; color: #000; }' +
    '.subtitle { font-size: 12px; color: #555; margin-top: 3px; }' +
    '.inv-meta { text-align: right; }' +
    '.inv-meta h2 { margin: 0; font-size: 16px; color: #000; font-weight: bold; }' +
    '.inv-meta p { margin: 3px 0 0; font-size: 12px; color: #333; }' +
    '.patient-info { display: grid; grid-template-columns: 1fr 1fr; gap: 10px; margin-bottom: 20px; background: #fff; border: 1.5px solid #000; padding: 12px; border-radius: 4px; }' +
    '.info-item { font-size: 12px; color: #000; }' +
    '.info-label { font-weight: bold; }' +
    'table { width: 100%; border-collapse: collapse; margin-bottom: 20px; border: 1px solid #000; }' +
    'th { background: #f2f2f2; color: #000; text-align: left; padding: 8px 10px; font-size: 12px; font-weight: bold; border: 1px solid #000; }' +
    'td { padding: 8px 10px; border: 1px solid #000; font-size: 12px; color: #000; }' +
    'td.amount { text-align: right; font-weight: 600; }' +
    'th.amount { text-align: right; }' +
    '.total-row td { font-size: 14px; font-weight: 800; color: #000; border-top: 2px solid #000; border-bottom: 3px double #000; background: #fafafa; }' +
    '.signatures { display: flex; justify-content: flex-end; margin-top: 35px; margin-bottom: 15px; padding: 0 10px; }' +
    '.sign-col { text-align: center; width: 220px; font-size: 11px; font-weight: bold; text-transform: uppercase; }' +
    '.sign-line { height: 40px; border-bottom: 1.5px solid #000; margin-bottom: 4px; }' +
    '.footer { text-align: center; margin-top: 15px; font-size: 11px; color: #444; border-top: 1px solid #000; padding-top: 8px; font-style: italic; }' +
    '.no-print-bar { text-align: right; margin-bottom: 12px; }' +
    '.btn-print { background: #0d9488; color: #fff; border: none; padding: 7px 15px; border-radius: 6px; cursor: pointer; font-size: 13px; font-weight: 600; }' +
    '@media print { .no-print-bar { display: none; } body { padding: 0; } .invoice-box { border: none; } }' +
    '</style></head><body>' +
    '<div class="invoice-box">' +
    '<div class="no-print-bar"><button class="btn-print" onclick="window.print()">🖨️ Print Invoice</button></div>' +
    '<div class="hospital-header">' +
    '  <h1 class="hospital-name" style="display:none;">MANJALY MULTI SPECIALITY DENTAL CARE</h1>' +
    '  <div class="hospital-sub">Valakkavu, above MJ supermarket, Thrissur, Kerala 680751</div>' +
    '  <div class="hospital-contact">Phone: +91 6238497517 • Email: manjalymdc@gmail.com</div>' +
    '</div>' +
    '<div class="header">' +
    '  <div><div class="title">Clinical Patient Invoice</div><div class="subtitle">Official Medical Consultation & Services Receipt</div></div>' +
    '  <div class="inv-meta"><h2>' + inv.invoiceNo + '</h2><p>Date: ' + inv.timestamp + '</p><p><strong>' + payStatus + '</strong></p></div>' +
    '</div>' +
    '<div class="patient-info">' +
    '  <div class="info-item"><span class="info-label">Patient Name: </span>' + inv.fullName + '</div>' +
    '  <div class="info-item"><span class="info-label">Phone: </span>' + inv.phone + '</div>' +
    '  <div class="info-item"><span class="info-label">Age: </span>' + ageStr + '</div>' +
    '  <div class="info-item"><span class="info-label">OP Number: </span>' + opStr + '</div>' +
    '  <div class="info-item"><span class="info-label">Doctor Consulted: </span>' + (inv.doctorConsulted || 'Attending Doctor') + '</div>' +
    '  <div class="info-item"><span class="info-label">Payment Mode: </span>' + (inv.paymentMode || 'Cash') + '</div>' +
    '  <div class="info-item" style="grid-column: span 2;"><span class="info-label">Treatment / Clinical Procedure: </span>' + (inv.treatment || inv.diseaseHistory || 'General Consultation') + '</div>' +
    '  <div class="info-item" style="grid-column: span 2;"><span class="info-label">Address of Patient: </span>' + addrStr + '</div>' +
    '</div>' +
    '<table>' +
    '  <thead><tr><th>#</th><th>Description</th><th class="amount">Amount</th></tr></thead>' +
    '  <tbody>' +
    (function() {
      var rows = '';
      var idx = 1;
      var cAmt = parseFloat(inv.consultationCharge) || 0;
      var tAmt = parseFloat(inv.treatmentCharge) || 0;
      var xAmt = parseFloat(inv.xrayCharge) || 0;
      var pAmt = parseFloat(inv.pharmacyCharge) || 0;
      var customs = Array.isArray(inv.customCharges) ? inv.customCharges : [];
      var customSum = 0;
      for (var k = 0; k < customs.length; k++) {
        customSum += (parseFloat(customs[k].amount) || 0);
      }
      var tot = parseFloat(inv.totalAmount) || (cAmt + tAmt + xAmt + pAmt + customSum);

      if (tAmt === 0 && inv.treatment && inv.treatment.trim().length > 0) {
        var remainder = tot - (cAmt + xAmt + pAmt + customSum);
        if (remainder > 0) tAmt = remainder;
      }

      if (inv.treatment && (tAmt > 0 || (cAmt === 0 && xAmt === 0 && pAmt === 0 && customs.length === 0))) {
        rows += '<tr><td>' + (idx++) + '</td><td>Dental Treatment: ' + (inv.treatment || 'Clinical Procedure') + '</td><td class="amount">' + tAmt.toFixed(2) + '</td></tr>';
      }
      if (cAmt > 0) {
        rows += '<tr><td>' + (idx++) + '</td><td>Doctor Consultation Charge</td><td class="amount">' + cAmt.toFixed(2) + '</td></tr>';
      }
      if (xAmt > 0) {
        rows += '<tr><td>' + (idx++) + '</td><td>X-Ray Examination Charge</td><td class="amount">' + xAmt.toFixed(2) + '</td></tr>';
      }
      if (pAmt > 0) {
        rows += '<tr><td>' + (idx++) + '</td><td>Pharmacy / Medicines Charge</td><td class="amount">' + pAmt.toFixed(2) + '</td></tr>';
      }
      for (var k = 0; k < customs.length; k++) {
        var c = customs[k];
        rows += '<tr><td>' + (idx++) + '</td><td>Extra Charge: ' + (c.title || 'Custom Charge') + '</td><td class="amount">' + (parseFloat(c.amount) || 0).toFixed(2) + '</td></tr>';
      }
      if (!rows) {
        rows += '<tr><td>' + (idx++) + '</td><td>Dental Consultation & Services</td><td class="amount">' + tot.toFixed(2) + '</td></tr>';
      }
      rows += '<tr class="total-row"><td colspan="2" style="text-align:right;">Total Amount:</td><td class="amount">' + tot.toFixed(2) + '</td></tr>';
      var advAmt = parseFloat(inv.advancePayment) || 0;
      var balAmt = parseFloat(inv.balanceRemaining) || 0;
      rows += '<tr class="total-row"><td colspan="2" style="text-align:right;">Advance Paid Rs:</td><td class="amount">' + advAmt.toFixed(2) + '</td></tr>';
      rows += '<tr class="total-row"><td colspan="2" style="text-align:right;">Balance Remaining Rs:</td><td class="amount">' + balAmt.toFixed(2) + '</td></tr>';
      return rows;
    })() +
    '  </tbody>' +
    '</table>' +
    '<div class="signatures" style="display: flex; justify-content: space-between; margin-top: 35px; margin-bottom: 15px; padding: 0 10px;">' +
    '  <div class="sign-col" style="text-align: center; width: 200px; font-size: 11px; font-weight: bold; text-transform: uppercase;"><div class="sign-line" style="height: 20px; border-bottom: 1.5px solid #000; margin-bottom: 4px;"></div>Doctor\'s Seal & Signature</div>' +
    '  <div class="sign-col" style="text-align: center; width: 200px; font-size: 11px; font-weight: bold; text-transform: uppercase;"><div class="sign-line" style="height: 20px; border-bottom: 1.5px solid #000; margin-bottom: 4px;"></div>Authorized Hospital Seal</div>' +
    '</div>' +
    '<div class="footer"><p>* Computer generated clinical invoice. Valid for all official and claim purposes.</p></div>' +
    '</div></body></html>';
}

function formatCellValue(val) {
  if (val === null || val === undefined) return '';
  if (val instanceof Date) {
    if (val.getFullYear() <= 1900) {
      var h = ('0' + val.getHours()).slice(-2);
      var min = ('0' + val.getMinutes()).slice(-2);
      return h + ':' + min;
    }
    var y = val.getFullYear();
    var m = ('0' + (val.getMonth() + 1)).slice(-2);
    var d = ('0' + val.getDate()).slice(-2);
    return y + '-' + m + '-' + d;
  }
  var s = val.toString().trim();
  if (s.charAt(0) === "'") s = s.substring(1).trim();
  return s;
}

/** Like formatCellValue, but keeps the time of day so same-day visits and invoices stay in order. */
function formatTimestampCellValue(val) {
  if (!(val instanceof Date) || val.getFullYear() <= 1900) return formatCellValue(val);
  var two = function(n) { return ('0' + n).slice(-2); };
  var hms = two(val.getHours()) + ':' + two(val.getMinutes()) + ':' + two(val.getSeconds());
  return formatCellValue(val) + (hms === '00:00:00' ? '' : ' ' + hms);
}

function formatTimeCellValue(val) {
  if (val === null || val === undefined) return '10:00';
  if (val instanceof Date) {
    var h = ('0' + val.getHours()).slice(-2);
    var min = ('0' + val.getMinutes()).slice(-2);
    return h + ':' + min;
  }
  var str = val.toString().trim();
  if (str.charAt(0) === "'") str = str.substring(1).trim();
  if (str.indexOf('1899') !== -1 || str === '') return '10:00';
  return toTime24h(str);
}

/**
 * Universal date normalizer: handles Date objects, YYYY-MM-DD, DD-MM-YYYY, etc.
 * Avoids any timezone backward shift!
 */
function normalizeDate(val) {
  if (!val) return '';
  if (val instanceof Date) {
    var y = val.getFullYear();
    var m = ('0' + (val.getMonth() + 1)).slice(-2);
    var d = ('0' + val.getDate()).slice(-2);
    return y + '-' + m + '-' + d;
  }
  var str = val.toString().trim();
  if (str.charAt(0) === "'") str = str.substring(1).trim();
  if (/^\d{4}-\d{2}-\d{2}[T ]\d{2}:\d{2}.*(Z|[+-]\d{2}:?\d{2})$/i.test(str)) {
    var isoDt = new Date(str);
    if (!isNaN(isoDt.getTime())) {
      return Utilities.formatDate(isoDt, Session.getScriptTimeZone(), "yyyy-MM-dd");
    }
  }
  if (/^\d{4}[-/]\d{1,2}[-/]\d{1,2}/.test(str)) {
    var yp = str.match(/^(\d{4})[-/](\d{1,2})[-/](\d{1,2})/);
    if (yp) {
      var ym = parseInt(yp[2], 10), yd = parseInt(yp[3], 10);
      if (ym >= 1 && ym <= 12 && yd >= 1 && yd <= 31) {
        return yp[1] + '-' + ('0' + ym).slice(-2) + '-' + ('0' + yd).slice(-2);
      }
    }
  }
  var dmyMatch = str.match(/^(\d{1,2})[-/](\d{1,2})[-/](\d{4})/);
  if (dmyMatch) {
    var a1 = parseInt(dmyMatch[1], 10);
    var a2 = parseInt(dmyMatch[2], 10);
    var dayN = a1, monN = a2;
    if (a2 > 12 && a1 >= 1 && a1 <= 12) {
      monN = a1;
      dayN = a2;
    }
    if (monN >= 1 && monN <= 12 && dayN >= 1 && dayN <= 31) {
      return dmyMatch[3] + '-' + ('0' + monN).slice(-2) + '-' + ('0' + dayN).slice(-2);
    }
  }
  var dt = new Date(str);
  if (!isNaN(dt.getTime())) {
    var dy = dt.getFullYear();
    var dm = ('0' + (dt.getMonth() + 1)).slice(-2);
    var dd = ('0' + dt.getDate()).slice(-2);
    return dy + '-' + dm + '-' + dd;
  }
  return str;
}

function extractDigits(str) {
  return (str || '').toString().replace(/\D/g, '');
}

/**
 * Handle GET requests
 */
function doGet(e) {
  try {
    var action = e && e.parameter ? e.parameter.action : '';

    // 0. Lets the website and app check what this deployment supports. Never touches the sheet.
    if (action === 'getVersion') {
      return createJsonResponse({ status: 'success', version: BACKEND_VERSION });
    }

    var ss = getSpreadsheet();
    upgradeSheetsIfNeeded(ss);

    // 1. Add Appointment with Google Calendar sync (GET fallback)
    if (action === 'addAppointment' || action === 'bookAppointment') {
      return handleAddAppointment(ss, e.parameter);
    }

    // 2. Get Appointments (Today, Upcoming, Datewise, or History)
    if (action === 'getAppointments') {
      return handleGetAppointments(ss, e.parameter);
    }

    // 2. Search Patient Records & All Past Invoices
    if (action === 'search' || action === 'searchPatients') {
      return handleSearchPatient(ss, e.parameter);
    }

    // 3. Reschedule Appointment (GET fallback)
    if (action === 'rescheduleAppointment') {
      return handleRescheduleAppointment(ss, e.parameter);
    }

    // 4. Update Appointment Status (GET fallback)
    if (action === 'updateAppointmentStatus') {
      return handleUpdateAppointmentStatus(ss, e.parameter);
    }

    // 5. Sync Google Calendar (GET fallback)
    if (action === 'syncCalendar') {
      return handleSyncCalendar(ss);
    }

    // 6. Get Registered Patients Directory
    if (action === 'getPatients' || action === 'getAllPatients') {
      return handleGetPatients(ss);
    }

    // 7. Get Pharmacy Inventory Stock
    if (action === 'getPharmacyStock') {
      return handleGetPharmacyStock(ss);
    }

    // 8. Get Accounts & Financial Revenue
    if (action === 'getAccounts') {
      return handleGetAccounts(ss, e.parameter);
    }

    // 9. Register Patient (GET fallback)
    if (action === 'registerPatient' || action === 'addPatient') {
      return handlePatientRegistration(ss, e.parameter);
    }

    return createJsonResponse({ status: 'error', message: 'Invalid action parameter' });

  } catch (error) {
    return createJsonResponse({ status: 'error', message: error.toString() });
  }
}

/**
 * Fetch Appointments (Today, Upcoming, by Date, or All/Search)
 */
function handleGetAppointments(ss, params) {
  var aptSheet = getAppointmentsSheet(ss);
  var data = aptSheet.getDataRange().getValues();

  if (!data || data.length <= 1) {
    return createJsonResponse({ status: 'success', data: [] });
  }

  var filterType = (params.type || 'all').toString().toLowerCase();
  var filterDate = normalizeDate(params.date || '');
  var query = (params.query || '').toString().toLowerCase().trim();
  var queryDigits = extractDigits(query);

  var now = new Date();
  var todayStr = now.getFullYear() + '-' + ('0' + (now.getMonth() + 1)).slice(-2) + '-' + ('0' + now.getDate()).slice(-2);

  var results = [];
  var todayCount = 0;
  var upcomingCount = 0;

  for (var i = 1; i < data.length; i++) {
    var row = data[i];
    if (!row || row.length === 0) continue;

    var aptId = formatCellValue(row[0]);
    var patientName = formatCellValue(row[1]);
    var rawPhone = formatCellValue(row[2]);
    var phoneDigits = extractDigits(rawPhone);
    var email = formatCellValue(row[3]);
    var aptDate = normalizeDate(row[4]);
    var aptTime = formatTimeCellValue(row[5]);
    var doctor = formatCellValue(row[6]);
    if (doctor.toLowerCase().indexOf('consulting specialist') !== -1) doctor = '';
    var reason = formatCellValue(row[7]);
    var status = formatCellValue(row[8]);
    var calEventId = formatCellValue(row[9]);
    var createdAt = formatCellValue(row[10]);
    var notes = formatCellValue(row[11]);

    if (status.toLowerCase() !== 'cancelled') {
      if (aptDate === todayStr) todayCount++;
      if (aptDate >= todayStr) upcomingCount++;
    }

    var matches = false;

    if (filterType === 'today') {
      if (aptDate === todayStr) matches = true;
    } else if (filterType === 'upcoming' && status.toLowerCase() === 'cancelled') {
      matches = false;
    } else if (filterType === 'upcoming') {
      // Upcoming includes today and all future dates!
      if (aptDate >= todayStr) matches = true;
    } else if (filterType === 'date' && filterDate) {
      if (aptDate === filterDate) matches = true;
    } else if (query) {
      if (patientName.toLowerCase().indexOf(query) !== -1) matches = true;
      else if (rawPhone.toLowerCase().indexOf(query) !== -1) matches = true;
      else if (queryDigits.length >= 4 && phoneDigits && phoneDigits.indexOf(queryDigits) !== -1) matches = true;
      else if (doctor.toLowerCase().indexOf(query) !== -1) matches = true;
      else if (aptId.toLowerCase().indexOf(query) !== -1) matches = true;
    } else {
      matches = true; // All
    }

    if (matches) {
      results.push({
        appointmentId: aptId,
        patientName: patientName,
        phone: rawPhone,
        email: email,
        date: aptDate,
        time: aptTime,
        doctor: doctor,
        reason: reason,
        status: status || 'Scheduled',
        calEventId: calEventId,
        createdAt: createdAt,
        notes: notes
      });
    }
  }

  // Sort: upcoming & today by date ascending, history by date descending
  results.sort(function(a, b) {
    var dtA = (a.date + ' ' + a.time);
    var dtB = (b.date + ' ' + b.time);
    if (filterType === 'all' && !query) {
      return dtB.localeCompare(dtA);
    }
    return dtA.localeCompare(dtB);
  });

  return createJsonResponse({ 
    status: 'success', 
    data: results, 
    todayDate: todayStr,
    todayCount: todayCount,
    upcomingCount: upcomingCount 
  });
}

/**
 * Handle Patient Search with both Visit History & All Recorded Invoices
 */
function handleSearchPatient(ss, params) {
  var query = (params.query || params.q || '').toString().trim();
  var isWildcard = (!query || query === '*' || query === 'all');

  try {
    ensurePatientsOpNumbers(ss);
  } catch (opInitErr) {
    Logger.log("ensurePatientsOpNumbers search notice: " + opInitErr.toString());
  }
  var visitsSheet = getVisitsSheet(ss);
  var visitData = visitsSheet.getDataRange().getValues();

  var queryLower = query.toLowerCase();
  var queryDigits = extractDigits(query);
  var queryDigits10 = (queryDigits.length === 12 && queryDigits.indexOf('91') === 0) ? queryDigits.slice(2) : queryDigits;
  var visits = [];
  var matchedPhones = {};
  var matchedNames = {};
  var matchedOps = {};
  var queryOpClean = queryLower.replace(/[^a-z0-9]/g, '');

  if (visitData && visitData.length > 1) {
    // Dynamic header column map
    var headers = visitData[0];
    var headersLower = [];
    for (var c = 0; c < headers.length; c++) {
      headersLower.push((headers[c] || '').toString().toLowerCase().trim());
    }

    var colTimestamp = getHeaderColumnIndex(headersLower, ['time'], [], 0);
    var colName = getHeaderColumnIndex(headersLower, ['full name', 'patient name', 'name'], ['doctor', 'dentist'], 1);
    var colPhone = getHeaderColumnIndex(headersLower, ['phone', 'mobile', 'contact'], [], 2);
    var colAddress = getHeaderColumnIndex(headersLower, ['address', 'place', 'location', 'city'], [], -1);
    var colEmail = getHeaderColumnIndex(headersLower, ['email', 'mail'], [], 3);
    var colDob = getHeaderColumnIndex(headersLower, ['dob', 'birth', 'age'], [], 4);
    var colGender = getHeaderColumnIndex(headersLower, ['gender', 'sex'], [], 5);
    var colMedical = getHeaderColumnIndex(headersLower, ['medical'], [], 6);
    var colAllergies = getHeaderColumnIndex(headersLower, ['allerg', 'drug'], [], -1);
    var colChief = getHeaderColumnIndex(headersLower, ['chief', 'complaint'], [], -1);
    var colDisease = getHeaderColumnIndex(headersLower, ['disease'], [], 7);
    var colVisitId = getHeaderColumnIndex(headersLower, ['visit id', 'visitid'], [], -1);
    var colVisitStatus = getHeaderColumnIndex(headersLower, ['visit status', 'status'], [], -1);
    var colApptDate = getHeaderColumnIndex(headersLower, ['appointment date', 'appt date'], [], -1);
    var colLastVisit = getHeaderColumnIndex(headersLower, ['last visit', 'lastvisit'], [], 8);
    var colDoctor = getHeaderColumnIndex(headersLower, ['doctor', 'consulted', 'dentist'], ['charge', 'fee', 'amount'], 9);
    var colTreatment = getHeaderColumnIndex(headersLower, ['treatment name', 'treatment procedure', 'treatment'], ['charge', 'rate', 'cost', 'fee', 'amount', 'nos'], -1);
    var colTreatmentCharge = getHeaderColumnIndex(headersLower, ['treatment charge', 'procedure charge', 'treatment fee'], [], -1);
    var colTreatmentNos = getHeaderColumnIndex(headersLower, ['treatment nos', 'nos', 'qty'], [], -1);
    var colTreatmentRate = getHeaderColumnIndex(headersLower, ['treatment rate', 'rate'], [], -1);
    var colConsult = getHeaderColumnIndex(headersLower, ['consultation charge', 'consult charge', 'consultation fee', 'consult fee', 'consultation', 'consult'], ['doctor', 'dentist', 'specialist'], 10);
    var colXray = getHeaderColumnIndex(headersLower, ['xray', 'x-ray'], [], 11);
    var colPharm = getHeaderColumnIndex(headersLower, ['pharm', 'medicin'], [], 12);
    var colCustom = getHeaderColumnIndex(headersLower, ['custom charges', 'custom', 'extra'], [], -1);
    var colTotal = getHeaderColumnIndex(headersLower, ['total amount', 'total', 'amount'], [], 13);
    var colAdvance = getHeaderColumnIndex(headersLower, ['advance payment', 'advance paid', 'advance'], [], -1);
    var colBalance = getHeaderColumnIndex(headersLower, ['balance remaining', 'balance due', 'balance'], [], -1);
    var colPayment = getHeaderColumnIndex(headersLower, ['payment mode', 'payment', 'mode'], ['advance', 'balance'], 14);
    var colInvoice = getHeaderColumnIndex(headersLower, ['invoice no', 'invoice number', 'invoice'], ['drive', 'url', 'file'], 15);
    var colDrive = getHeaderColumnIndex(headersLower, ['drive', 'url', 'link', 'file'], [], 16);
    var colOp = getHeaderColumnIndex(headersLower, ['op number', 'op no', 'opnum', 'op#', 'patient id', 'op'], ['option', 'copy', 'hospital', 'operation', 'stop'], -1);
    var colIdFallback = headersLower.indexOf('id');
    if (colOp === -1) colOp = colIdFallback;

    var getRowVal = function(row, colIdx) {
      if (colIdx >= 0 && colIdx < row.length) {
        return formatCellValue(row[colIdx]);
      }
      return '';
    };

    for (var i = 1; i < visitData.length; i++) {
      var row = visitData[i];
      if (!row || row.length === 0) continue;

      var name = getRowVal(row, colName).toLowerCase();
      var rawPhone = getRowVal(row, colPhone);
      var phoneLower = rawPhone.toLowerCase();
      var phoneDigits = extractDigits(rawPhone);
      var email = getRowVal(row, colEmail).toLowerCase();
      var invNo = getRowVal(row, colInvoice).toLowerCase();
      var docName = getRowVal(row, colDoctor).toLowerCase();
      var rowOpVal = colOp !== -1 ? getRowVal(row, colOp) : '';
      if (!rowOpVal && colIdFallback !== -1 && colIdFallback !== colOp) rowOpVal = getRowVal(row, colIdFallback);
      var opVal = rowOpVal.toLowerCase().trim();
      var opClean = opVal.replace(/[^a-z0-9]/g, '');

      var matched = isWildcard;
      if (!matched) {
        if (name && name.indexOf(queryLower) !== -1) matched = true;
        else if (phoneLower && phoneLower.indexOf(queryLower) !== -1) matched = true;
        else if (queryDigits.length >= 4 && phoneDigits && (phoneDigits.indexOf(queryDigits) !== -1 || queryDigits.indexOf(phoneDigits) !== -1)) matched = true;
        else if (queryDigits10.length >= 4 && phoneDigits && (phoneDigits.indexOf(queryDigits10) !== -1 || queryDigits10.indexOf(phoneDigits) !== -1)) matched = true;
        else if (opVal && (opVal.indexOf(queryLower) !== -1 || queryLower.indexOf(opVal) !== -1 || (queryOpClean.length >= 2 && opClean.length >= 2 && (opClean.indexOf(queryOpClean) !== -1 || queryOpClean.indexOf(opClean) !== -1)))) matched = true;
        else if (invNo && (invNo.indexOf(queryLower) !== -1 || queryLower.indexOf(invNo) !== -1)) matched = true;
        else if (email && email.indexOf(queryLower) !== -1) matched = true;
        else if (docName && docName.indexOf(queryLower) !== -1) matched = true;
      }

      if (matched) {
        if (phoneDigits) matchedPhones[phoneDigits] = true;
        if (name) matchedNames[name] = true;
        if (opVal) matchedOps[opVal] = true;

        var docVal = getRowVal(row, colDoctor);
        if (docVal.toLowerCase().indexOf('consulting specialist') !== -1) docVal = '';

        var consultRaw = getRowVal(row, colConsult);
        var consult = consultRaw;
        if (consultRaw && docVal && consultRaw.toLowerCase().trim() === docVal.toLowerCase().trim()) {
          consult = '0';
        }

        var xray = getRowVal(row, colXray);
        var pharm = getRowVal(row, colPharm);
        var tot = getRowVal(row, colTotal);
        var pMode = getRowVal(row, colPayment) || 'Cash';
        var invNoVal = getRowVal(row, colInvoice);
        var dUrl = getRowVal(row, colDrive);
        var tDesc = colTreatment >= 0 ? getRowVal(row, colTreatment) : getRowVal(row, colDisease);
        var tCharge = colTreatmentCharge >= 0 ? (parseFloat(getRowVal(row, colTreatmentCharge)) || 0) : 0;
        var tNos = colTreatmentNos >= 0 ? (parseInt(getRowVal(row, colTreatmentNos), 10) || 1) : 1;
        var tRate = colTreatmentRate >= 0 ? (parseFloat(getRowVal(row, colTreatmentRate)) || 0) : (tNos > 0 && tCharge > 0 ? (tCharge / tNos) : tCharge);
        var rawCustomStr = colCustom >= 0 ? getRowVal(row, colCustom) : '';
        var parsedCustomList = [];
        if (rawCustomStr) {
          try {
            parsedCustomList = JSON.parse(rawCustomStr);
          } catch(e) {}
        }
        var customSum = 0;
        for (var cs = 0; cs < parsedCustomList.length; cs++) {
          customSum += (parseFloat(parsedCustomList[cs].amount) || 0);
        }
        var numTot = parseFloat(tot) || ((parseFloat(consult) || 0) + (parseFloat(xray) || 0) + (parseFloat(pharm) || 0) + tCharge + customSum);
        var otherKnown = (parseFloat(consult) || 0) + (parseFloat(xray) || 0) + (parseFloat(pharm) || 0) + customSum;
        if (otherKnown >= numTot) {
          tCharge = 0;
        } else {
          tCharge = numTot - otherKnown;
        }
        tRate = tNos > 0 && tCharge > 0 ? (tCharge / tNos) : tCharge;

        var rowAddrVal = (colAddress >= 0 ? getRowVal(row, colAddress) : '') || getRowVal(row, colEmail);
        var rowEmailVal = getRowVal(row, colEmail) || rowAddrVal;
        var rowVisitId = colVisitId >= 0 ? getRowVal(row, colVisitId) : '';
        var rowVisitStatus = colVisitStatus >= 0 ? getRowVal(row, colVisitStatus) : '';
        if (!rowVisitStatus) {
          rowVisitStatus = (numTot <= 0 && (!invNoVal || !tDesc)) ? 'Pending' : 'Completed';
        }

        visits.push({
          visitId: rowVisitId,
          visitStatus: rowVisitStatus,
          timestamp: colTimestamp < row.length ? formatTimestampCellValue(row[colTimestamp]) : '',
          fullName: getRowVal(row, colName),
          phone: rawPhone,
          email: rowEmailVal,
          address: rowAddrVal,
          dob: getRowVal(row, colDob),
          age: getRowVal(row, colDob),
          opNumber: rowOpVal,
          gender: getRowVal(row, colGender),
          medicalHistory: getRowVal(row, colMedical),
          drugAllergies: colAllergies >= 0 ? getRowVal(row, colAllergies) : '',
          chiefComplaint: colChief >= 0 ? getRowVal(row, colChief) : '',
          diseaseHistory: getRowVal(row, colDisease),
          treatment: tDesc || (numTot > 0 ? getRowVal(row, colDisease) : ''),
          treatmentCharge: tCharge,
          treatmentNos: tNos,
          treatmentRate: tRate,
          customCharges: parsedCustomList,
          appointmentDate: colApptDate >= 0 ? getRowVal(row, colApptDate) : '',
          lastVisitDate: getRowVal(row, colLastVisit),
          doctorConsulted: docVal,
          consultationCharge: consult,
          xrayCharge: xray,
          pharmacyCharge: pharm,
          totalAmount: tot,
          advancePayment: colAdvance >= 0 ? (parseFloat(getRowVal(row, colAdvance)) || 0) : 0,
          balanceRemaining: colBalance >= 0 ? (parseFloat(getRowVal(row, colBalance)) || 0) : 0,
          paymentMode: pMode,
          invoiceNo: invNoVal,
          driveFileUrl: dUrl
        });
      }
    }
  }

  // Also query the dedicated "Invoices" sheet to retrieve any invoices previously generated for this patient!
  var invoices = [];
  try {
    var invSheet = ss.getSheetByName("Invoices");
    if (invSheet) {
      var invData = invSheet.getDataRange().getValues();
      if (invData && invData.length > 1) {
        var invHeadersLower = [];
        for (var ic = 0; ic < invData[0].length; ic++) {
          invHeadersLower.push((invData[0][ic] || '').toString().toLowerCase().trim());
        }

        var colInvNo = getHeaderColumnIndex(invHeadersLower, ['invoice no', 'invoice number', 'invoice', 'bill'], [], 0);
        var colOp = getHeaderColumnIndex(invHeadersLower, ['op number', 'op no', 'opnum', 'op#', 'patient id', 'op'], ['option', 'copy', 'hospital', 'operation', 'stop'], -1);
        var colTime = getHeaderColumnIndex(invHeadersLower, ['time', 'date'], [], -1);
        var colName = getHeaderColumnIndex(invHeadersLower, ['patient name', 'full name', 'patient', 'name'], ['doctor'], -1);
        var colPhone = getHeaderColumnIndex(invHeadersLower, ['phone', 'mobile', 'contact'], [], -1);
        var colDoctor = getHeaderColumnIndex(invHeadersLower, ['doctor', 'consulted'], [], -1);
        var colTreatment = getHeaderColumnIndex(invHeadersLower, ['treatment name', 'treatment procedure', 'treatment'], ['charge', 'rate', 'cost', 'fee', 'amount', 'nos'], -1);
        var colTreatmentCharge = getHeaderColumnIndex(invHeadersLower, ['treatment charge', 'procedure charge', 'treatment fee'], [], -1);
        var colTreatmentNos = getHeaderColumnIndex(invHeadersLower, ['treatment nos', 'nos', 'qty'], [], -1);
        var colTreatmentRate = getHeaderColumnIndex(invHeadersLower, ['treatment rate', 'rate'], [], -1);
        var colConsult = getHeaderColumnIndex(invHeadersLower, ['consultation charge', 'consult charge', 'consultation fee', 'consultation', 'consult'], ['doctor'], -1);
        var colXray = getHeaderColumnIndex(invHeadersLower, ['xray', 'x-ray'], [], -1);
        var colPharm = getHeaderColumnIndex(invHeadersLower, ['pharm', 'medicin'], [], -1);
        var colCustom = getHeaderColumnIndex(invHeadersLower, ['custom charges', 'custom', 'extra'], [], -1);
        var colTotal = getHeaderColumnIndex(invHeadersLower, ['total amount', 'total', 'amount'], [], -1);
        var colAdvance = getHeaderColumnIndex(invHeadersLower, ['advance payment', 'advance paid', 'advance'], [], -1);
        var colBalance = getHeaderColumnIndex(invHeadersLower, ['balance remaining', 'balance due', 'balance'], [], -1);
        var colPayMode = getHeaderColumnIndex(invHeadersLower, ['payment mode', 'payment', 'mode'], [], -1);
        var colAddress = getHeaderColumnIndex(invHeadersLower, ['address', 'place', 'location'], [], -1);
        var colDrive = getHeaderColumnIndex(invHeadersLower, ['drive', 'url', 'link', 'file'], [], -1);

        for (var j = 1; j < invData.length; j++) {
          var iRow = invData[j];
          var iNoVal = colInvNo >= 0 ? formatCellValue(iRow[colInvNo]) : formatCellValue(iRow[0]);
          var iNoLower = iNoVal.toLowerCase();

          // Column fallbacks if headers weren't matched
          var rowOp = colOp >= 0 ? formatCellValue(iRow[colOp]) : '';
          var rowTime = colTime >= 0 ? formatTimestampCellValue(iRow[colTime]) : (iRow.length >= 12 ? formatCellValue(iRow[2]) : formatCellValue(iRow[1]));
          var rowName = colName >= 0 ? formatCellValue(iRow[colName]) : (iRow.length >= 12 ? formatCellValue(iRow[3]) : formatCellValue(iRow[2]));
          var rowPhone = colPhone >= 0 ? formatCellValue(iRow[colPhone]) : (iRow.length >= 12 ? formatCellValue(iRow[4]) : formatCellValue(iRow[3]));
          var rowDoc = colDoctor >= 0 ? formatCellValue(iRow[colDoctor]) : (iRow.length >= 12 ? formatCellValue(iRow[5]) : formatCellValue(iRow[4]));
          if (rowDoc.toLowerCase().indexOf('consulting specialist') !== -1) rowDoc = '';

          var rowConsult = colConsult >= 0 ? formatCellValue(iRow[colConsult]) : (iRow.length >= 12 ? formatCellValue(iRow[6]) : formatCellValue(iRow[5]));
          var rowXray = colXray >= 0 ? formatCellValue(iRow[colXray]) : (iRow.length >= 12 ? formatCellValue(iRow[7]) : formatCellValue(iRow[6]));
          var rowPharm = colPharm >= 0 ? formatCellValue(iRow[colPharm]) : (iRow.length >= 12 ? formatCellValue(iRow[8]) : formatCellValue(iRow[7]));
          var rowTotal = colTotal >= 0 ? formatCellValue(iRow[colTotal]) : (iRow.length >= 12 ? formatCellValue(iRow[9]) : formatCellValue(iRow[8]));
          var rowPayMode = colPayMode >= 0 ? formatCellValue(iRow[colPayMode]) : (iRow.length >= 12 ? formatCellValue(iRow[10]) : formatCellValue(iRow[9]));
          var rowDrive = colDrive >= 0 ? formatCellValue(iRow[colDrive]) : (iRow.length >= 12 ? formatCellValue(iRow[11]) : formatCellValue(iRow[10]));
          var rowTreatment = colTreatment >= 0 ? formatCellValue(iRow[colTreatment]) : '';
          var rowTreatmentCharge = colTreatmentCharge >= 0 ? formatCellValue(iRow[colTreatmentCharge]) : '';
          var rowTreatmentNos = colTreatmentNos >= 0 ? formatCellValue(iRow[colTreatmentNos]) : '1';
          var rowTreatmentRate = colTreatmentRate >= 0 ? formatCellValue(iRow[colTreatmentRate]) : '';
          var rowAddress = colAddress >= 0 ? formatCellValue(iRow[colAddress]) : '';
          var rawCustom = colCustom >= 0 ? formatCellValue(iRow[colCustom]) : '';
          var parsedCustom = [];
          if (rawCustom) {
            try {
              parsedCustom = JSON.parse(rawCustom);
            } catch(e) {}
          }

          var invPatName = rowName.toLowerCase();
          var invPhoneDigits = extractDigits(rowPhone);
          var invOpLower = rowOp.toLowerCase().trim();
          var invOpClean = invOpLower.replace(/[^a-z0-9]/g, '');

          var invMatch = false;
          if ((invPhoneDigits && matchedPhones[invPhoneDigits]) || (invPatName && matchedNames[invPatName]) || (invOpLower && matchedOps[invOpLower])) {
            invMatch = true;
          } else if (invPatName.indexOf(queryLower) !== -1 || (invOpLower && (invOpLower.indexOf(queryLower) !== -1 || queryLower.indexOf(invOpLower) !== -1 || (queryOpClean.length >= 2 && invOpClean.length >= 2 && (invOpClean.indexOf(queryOpClean) !== -1 || queryOpClean.indexOf(invOpClean) !== -1)))) || (queryDigits.length >= 4 && (invPhoneDigits.indexOf(queryDigits) !== -1 || queryDigits.indexOf(invPhoneDigits) !== -1)) || (queryDigits10.length >= 4 && (invPhoneDigits.indexOf(queryDigits10) !== -1 || queryDigits10.indexOf(invPhoneDigits) !== -1)) || (iNoLower && (iNoLower.indexOf(queryLower) !== -1 || queryLower.indexOf(iNoLower) !== -1))) {
            invMatch = true;
          }

          if (invMatch) {
            // Cross-reference with visits if opNumber or treatment is missing
            if (!rowOp || !rowTreatment || !rowAddress) {
              for (var vi = 0; vi < visits.length; vi++) {
                var v = visits[vi];
                var vInv = (v.invoiceNo || '').toLowerCase();
                var vPhone = extractDigits(v.phone);
                var vName = (v.fullName || '').toLowerCase().trim();
                if ((vInv && vInv === iNoLower) || (vPhone && vPhone === invPhoneDigits) || (vName && vName === invPatName)) {
                  if (!rowOp && v.opNumber) rowOp = v.opNumber;
                  if (!rowTreatment && (v.diseaseHistory || v.medicalHistory)) rowTreatment = v.diseaseHistory || v.medicalHistory;
                  if (!rowAddress && v.address) rowAddress = v.address;
                  break;
                }
              }
            }

            var numTot = parseMoneyVal(rowTotal);
            var numAdvance = colAdvance >= 0 ? Math.max(0, parseMoneyVal(formatCellValue(iRow[colAdvance]))) : 0;
            var rawBalStr = colBalance >= 0 ? formatCellValue(iRow[colBalance]).trim() : '';
            var numBalance = rawBalStr !== '' ? Math.max(0, parseMoneyVal(rawBalStr)) : 0;
            if (numAdvance > 0 && numAdvance < numTot && numBalance <= 0) {
              numBalance = Math.max(0, numTot - numAdvance);
            }
            var numConsult = parseMoneyVal(rowConsult);
            var numXray = parseMoneyVal(rowXray);
            var numPharm = parseMoneyVal(rowPharm);
            var customSum = 0;
            for (var csIdx = 0; csIdx < parsedCustom.length; csIdx++) {
              customSum += (parseFloat(parsedCustom[csIdx].amount) || 0);
            }
            var otherCharges = numConsult + numXray + numPharm + customSum;
            var numTreatmentCharge = 0;
            if (numTot > otherCharges) {
              numTreatmentCharge = numTot - otherCharges;
            }
            var numTreatmentNos = parseInt(rowTreatmentNos, 10) || 1;
            var numTreatmentRate = parseFloat(rowTreatmentRate) || (numTreatmentNos > 0 && numTreatmentCharge > 0 ? (numTreatmentCharge / numTreatmentNos) : numTreatmentCharge);

            invoices.push({
              invoiceNo: iNoVal,
              opNumber: rowOp,
              timestamp: rowTime,
              date: rowTime.indexOf(' ') !== -1 ? rowTime.split(' ')[0] : rowTime,
              patientName: rowName,
              fullName: rowName,
              phone: rowPhone,
              address: rowAddress,
              doctorConsulted: rowDoc || 'Attending Doctor',
              treatment: rowTreatment || 'Dental Treatment & Procedure',
              treatmentCharge: numTreatmentCharge,
              treatmentNos: numTreatmentNos,
              treatmentRate: numTreatmentRate,
              consultationCharge: numConsult,
              xrayCharge: numXray,
              pharmacyCharge: numPharm,
              customCharges: parsedCustom,
              totalAmount: numTot,
              advancePayment: numAdvance,
              balanceRemaining: numBalance,
              paymentMode: rowPayMode || 'Cash',
              driveFileUrl: rowDrive
            });
          }
        }
      }
    }
  } catch (invReadErr) {
    Logger.log("Invoices sheet read notice: " + invReadErr.toString());
  }

  // Unify OP number per patient identity (only fill missing opNumber, never overwrite distinct patients sharing a phone)
  for (var u = 0; u < visits.length; u++) {
    if (visits[u].opNumber) continue;
    var uName = (visits[u].fullName || '').toLowerCase().replace(/\s+/g, ' ').trim();
    var uDigits = extractDigits(visits[u].phone);
    for (var mv = 0; mv < visits.length; mv++) {
      if (!visits[mv].opNumber) continue;
      var mName = (visits[mv].fullName || '').toLowerCase().replace(/\s+/g, ' ').trim();
      var mDigits = extractDigits(visits[mv].phone);
      var sameP = (!uDigits || !mDigits || uDigits.slice(-10) === mDigits.slice(-10)) &&
        (!uName || !mName || uName === mName);
      if (sameP) {
        visits[u].opNumber = visits[mv].opNumber;
        break;
      }
    }
  }
  for (var w = 0; w < invoices.length; w++) {
    if (invoices[w].opNumber) continue;
    var wName = (invoices[w].fullName || invoices[w].patientName || '').toLowerCase().replace(/\s+/g, ' ').trim();
    var wDigits = extractDigits(invoices[w].phone);
    for (var mv2 = 0; mv2 < visits.length; mv2++) {
      if (!visits[mv2].opNumber) continue;
      var mName2 = (visits[mv2].fullName || '').toLowerCase().replace(/\s+/g, ' ').trim();
      var mDigits2 = extractDigits(visits[mv2].phone);
      var sameP2 = (!wDigits || !mDigits2 || wDigits.slice(-10) === mDigits2.slice(-10)) &&
        (!wName || !mName2 || wName === mName2);
      if (sameP2) {
        invoices[w].opNumber = visits[mv2].opNumber;
        break;
      }
    }
  }

  visits.reverse();
  invoices.reverse();

  return createJsonResponse({
    status: 'success',
    data: visits,
    invoices: invoices
  });
}

function doOptions(e) {
  return ContentService.createTextOutput("").setMimeType(ContentService.MimeType.TEXT);
}

function createJsonResponse(data) {
  return ContentService.createTextOutput(JSON.stringify(data)).setMimeType(ContentService.MimeType.JSON);
}

/**
 * Synchronize all scheduled appointments with Google Calendar
 * Adds events and sets push reminder notifications (24h, 1h, 15m)
 */
function handleSyncCalendar(ss) {
  var aptSheet = getAppointmentsSheet(ss);
  var data = aptSheet.getDataRange().getValues();
  if (!data || data.length <= 1) {
    return createJsonResponse({ status: 'success', message: 'No appointments to sync.', count: 0 });
  }

  var cal = getClinicCalendar();
  if (!cal) {
    return createJsonResponse({ 
      status: 'success', 
      message: 'Server-side sync to developer account is disabled. Appointments sync directly with each device connected Google Calendar when booked on that phone or device.',
      count: 0 
    });
  }

  var headers = data[0];
  var colId = 1, colName = 2, colPhone = 3, colDate = 5, colTime = 6, colDoctor = 7, colReason = 8, colStatus = 9, colCal = 10, colNotes = 12;
  for (var c = 0; c < headers.length; c++) {
    var h = (headers[c] || '').toString().toLowerCase();
    if (h.indexOf('appointment id') !== -1 || (h.indexOf('id') !== -1 && h.indexOf('cal') === -1)) colId = c + 1;
    else if (h.indexOf('patient') !== -1 || (h.indexOf('name') !== -1 && h.indexOf('doctor') === -1)) colName = c + 1;
    else if (h.indexOf('phone') !== -1) colPhone = c + 1;
    else if (h.indexOf('date') !== -1 && h.indexOf('created') === -1) colDate = c + 1;
    else if (h.indexOf('time') !== -1) colTime = c + 1;
    else if (h.indexOf('doctor') !== -1 || h.indexOf('dentist') !== -1) colDoctor = c + 1;
    else if (h.indexOf('reason') !== -1) colReason = c + 1;
    else if (h.indexOf('status') !== -1) colStatus = c + 1;
    else if (h.indexOf('cal') !== -1 || h.indexOf('event') !== -1) colCal = c + 1;
    else if (h.indexOf('note') !== -1) colNotes = c + 1;
  }

  var syncedCount = 0;
  for (var i = 1; i < data.length; i++) {
    var row = data[i];
    var aptId = formatCellValue(row[colId - 1]);
    var patientName = formatCellValue(row[colName - 1]);
    var phone = formatCellValue(row[colPhone - 1]);
    var dateStr = normalizeDate(row[colDate - 1]);
    var timeStr = formatTimeCellValue(row[colTime - 1]);
    var doctor = formatCellValue(row[colDoctor - 1]);
    if (doctor.toLowerCase().indexOf('consulting specialist') !== -1) doctor = '';
    var reason = formatCellValue(row[colReason - 1]);
    var status = formatCellValue(row[colStatus - 1]);
    var calEventId = (colCal - 1 < row.length) ? formatCellValue(row[colCal - 1]) : '';
    var notes = (colNotes - 1 < row.length) ? formatCellValue(row[colNotes - 1]) : '';

    if (!dateStr || status === 'Cancelled') continue;

    try {
      var dateParts = dateStr.split('-');
      var timeParts = timeStr.split(':');
      var hour = timeParts.length > 0 ? parseInt(timeParts[0], 10) : 10;
      var minute = timeParts.length > 1 ? parseInt(timeParts[1], 10) : 0;
      var startTime = new Date(parseInt(dateParts[0], 10), parseInt(dateParts[1], 10) - 1, parseInt(dateParts[2], 10), hour, minute);
      var endTime = new Date(startTime.getTime() + 30 * 60 * 1000);

      var event = null;
      if (calEventId) {
        try {
          event = cal.getEventById(calEventId);
        } catch (e) {}
      }

      var eventTitle = "Dental Appointment: " + patientName + (doctor ? " (" + doctor + ")" : "");
      var desc = "Patient Name: " + patientName + "\n" +
                 "Phone: " + phone + "\n" +
                 "Doctor: " + (doctor || "Attending Doctor") + "\n" +
                 "Treatment: " + reason + "\n" +
                 (notes ? "Notes: " + notes + "\n" : "") +
                 "Appointment ID: " + aptId;

      if (event) {
        event.setTime(startTime, endTime);
        event.setTitle(eventTitle);
        event.setDescription(desc);
        try {
          event.removeAllReminders();
          event.addPopupReminder(15);
          event.addPopupReminder(60);
          event.addEmailReminder(1440);
          event.addEmailReminder(120);
        } catch (remErr) {}
      } else {
        event = createCalendarEventSafe(cal, eventTitle, startTime, endTime, desc, '');
        aptSheet.getRange(i + 1, colCal).setValue(event.getId());
      }
      syncedCount++;
    } catch (rowCalErr) {
      Logger.log("Row cal error: " + rowCalErr.toString());
    }
  }

  return createJsonResponse({
    status: 'success',
    message: 'Google Calendar (' + CLINIC_NOTIFICATION_EMAIL + ') synchronized successfully! (' + syncedCount + ' appointments verified & active with push notifications)',
    syncedCount: syncedCount
  });
}

/**
 * Retrieve All Registered Patients Directory
 * Groups visits by unique patient phone/name, summarizes visits & invoices
 */
function handleGetPatients(ss) {
  try {
    ensurePatientsOpNumbers(ss);
  } catch (opInitErr) {
    Logger.log("ensurePatientsOpNumbers getPatients notice: " + opInitErr.toString());
  }
  var targetSheets = [];
  var pSheet = ss.getSheetByName("Patients");
  var vSheet = ss.getSheetByName("Visits");
  var pvSheet = ss.getSheetByName("Patient_Visits");
  if (pSheet) targetSheets.push(pSheet);
  if (vSheet && vSheet !== pSheet) targetSheets.push(vSheet);
  if (pvSheet && pvSheet !== pSheet && pvSheet !== vSheet) targetSheets.push(pvSheet);
  if (targetSheets.length === 0) {
    targetSheets.push(getVisitsSheet(ss));
  }

  var patientsMap = {};
  var totalVisits = 0;

  for (var sIdx = 0; sIdx < targetSheets.length; sIdx++) {
    var visitsSheet = targetSheets[sIdx];
    var visitData = visitsSheet.getDataRange().getValues();

    if (visitData && visitData.length > 1) {
      var headers = visitData[0];
      var headersLower = [];
      for (var c = 0; c < headers.length; c++) {
        headersLower.push((headers[c] || '').toString().toLowerCase().trim());
      }

      var colTimestamp = getHeaderColumnIndex(headersLower, ['time', 'date', 'visit date', 'registered'], [], 0);
      var colOp = getHeaderColumnIndex(headersLower, ['op number', 'op no', 'opnum', 'op#', 'patient id', 'op'], ['option', 'copy', 'hospital', 'operation', 'stop'], -1);
      var colIdFallback = headersLower.indexOf('id');
      if (colOp === -1) colOp = colIdFallback;
      var colName = getHeaderColumnIndex(headersLower, ['full name', 'patient name', 'name', 'patient'], ['doctor', 'dentist'], 1);
      var colPhone = getHeaderColumnIndex(headersLower, ['phone', 'mobile', 'contact', 'cell'], [], 2);
      var colAddress = getHeaderColumnIndex(headersLower, ['address', 'place', 'location', 'city'], [], -1);
      var colEmail = getHeaderColumnIndex(headersLower, ['email', 'mail', 'address', 'place', 'location', 'city'], [], 3);
      var colDob = getHeaderColumnIndex(headersLower, ['dob', 'birth', 'age', 'years'], [], 4);
      var colGender = getHeaderColumnIndex(headersLower, ['gender', 'sex'], [], 5);
      var colMedical = getHeaderColumnIndex(headersLower, ['medical', 'medical history'], [], 6);
      var colAllergies = getHeaderColumnIndex(headersLower, ['allerg', 'drug'], [], -1);
      var colChief = getHeaderColumnIndex(headersLower, ['chief', 'complaint'], [], -1);
      var colDisease = getHeaderColumnIndex(headersLower, ['disease', 'complaint', 'treatment', 'procedure'], [], 7);
      var colVisitId = getHeaderColumnIndex(headersLower, ['visit id', 'visitid'], [], -1);
      var colVisitStatus = getHeaderColumnIndex(headersLower, ['visit status', 'status'], [], -1);
      var colApptDate = getHeaderColumnIndex(headersLower, ['appointment date', 'appt date'], [], -1);
      var colLastVisit = getHeaderColumnIndex(headersLower, ['last visit', 'lastvisit', 'visit date', 'date'], [], 8);
      var colDoctor = getHeaderColumnIndex(headersLower, ['doctor', 'consulted', 'dentist'], ['charge', 'fee', 'amount'], 9);
      var colTreatment = getHeaderColumnIndex(headersLower, ['treatment name', 'treatment procedure', 'treatment'], ['charge', 'rate', 'cost', 'fee', 'amount', 'nos'], -1);
      var colTreatmentCharge = getHeaderColumnIndex(headersLower, ['treatment charge', 'procedure charge', 'treatment fee'], [], -1);
      var colTreatmentNos = getHeaderColumnIndex(headersLower, ['treatment nos', 'nos', 'qty'], [], -1);
      var colTreatmentRate = getHeaderColumnIndex(headersLower, ['treatment rate', 'rate'], [], -1);
      var colConsult = getHeaderColumnIndex(headersLower, ['consultation charge', 'consult charge', 'consultation fee', 'consult fee', 'consultation', 'consult'], ['doctor', 'dentist', 'specialist'], 10);
      var colXray = getHeaderColumnIndex(headersLower, ['xray', 'x-ray'], [], 11);
      var colPharm = getHeaderColumnIndex(headersLower, ['pharm', 'medicin'], [], 12);
      var colCustom = getHeaderColumnIndex(headersLower, ['custom charges', 'custom', 'extra'], [], -1);
      var colTotal = getHeaderColumnIndex(headersLower, ['total amount', 'total', 'amount', 'fee'], [], 13);
      var colAdvance = getHeaderColumnIndex(headersLower, ['advance payment', 'advance paid', 'advance'], [], -1);
      var colBalance = getHeaderColumnIndex(headersLower, ['balance remaining', 'balance due', 'balance'], [], -1);
      var colPayment = getHeaderColumnIndex(headersLower, ['payment mode', 'payment', 'mode'], ['advance', 'balance'], 14);
      var colInvoice = getHeaderColumnIndex(headersLower, ['invoice no', 'invoice number', 'invoice'], ['drive', 'url', 'file'], 15);
      var colDrive = getHeaderColumnIndex(headersLower, ['drive', 'url', 'link', 'file'], [], 16);

      var getRowVal = function(row, colIdx) {
        if (colIdx >= 0 && colIdx < row.length) return formatCellValue(row[colIdx]);
        return '';
      };

      for (var i = 1; i < visitData.length; i++) {
        var row = visitData[i];
        if (!row || row.length === 0) continue;

        var rawName = getRowVal(row, colName).trim();
        var rawPhone = getRowVal(row, colPhone).trim();
        var rawOp = colOp !== -1 ? getRowVal(row, colOp).trim() : '';
        if (!rawOp && colIdFallback !== -1 && colIdFallback !== colOp) {
          rawOp = getRowVal(row, colIdFallback).trim();
        }
        var rawDob = getRowVal(row, colDob).trim();
        if (!rawName && !rawPhone && !rawOp) continue;

        totalVisits++;
        var phoneDigits = extractDigits(rawPhone);
        var cleanName = rawName.toLowerCase().replace(/\s+/g, ' ').trim();

        // Identity Rule: Same phone number AND same name, OR matching OP Number is the SAME PERSON
        var existingKey = null;
        for (var k in patientsMap) {
          var p = patientsMap[k];
          var pName = (p.fullName || '').toLowerCase().replace(/\s+/g, ' ').trim();
          var pDigits = extractDigits(p.phone);

          var nameMatch = cleanName && pName && cleanName === pName;
          var phoneMatch = phoneDigits && pDigits && (phoneDigits === pDigits || (phoneDigits.length >= 10 && pDigits.length >= 10 && phoneDigits.slice(-10) === pDigits.slice(-10)));
          var opMatch = rawOp && p.opNumber && (rawOp.toLowerCase() === p.opNumber.toLowerCase());
          var opConflict = rawOp && p.opNumber && (rawOp.toLowerCase().replace(/[^a-z0-9]/g, '') !== p.opNumber.toLowerCase().replace(/[^a-z0-9]/g, ''));

          if (opMatch || (!opConflict && phoneMatch && (nameMatch || !cleanName || !pName))) {
            existingKey = k;
            break;
          }
        }

        var patientKey = existingKey || (cleanName ? (cleanName + (phoneDigits ? ('_' + phoneDigits) : '')) : (rawOp ? ('op_' + rawOp) : ('pt_' + i)));

        var doc = getRowVal(row, colDoctor);
        if (doc.toLowerCase().indexOf('consulting specialist') !== -1) doc = '';

        var consultRaw = getRowVal(row, colConsult);
        var consult = parseMoneyVal(consultRaw);
        if (consultRaw && doc && consultRaw.toLowerCase().trim() === doc.toLowerCase().trim()) {
          consult = 0;
        }
        var xray = parseMoneyVal(getRowVal(row, colXray));
        var pharm = parseMoneyVal(getRowVal(row, colPharm));
        var tDesc = colTreatment >= 0 ? getRowVal(row, colTreatment) : getRowVal(row, colDisease);
        var tCharge = colTreatmentCharge >= 0 ? parseMoneyVal(getRowVal(row, colTreatmentCharge)) : 0;
        var tNos = colTreatmentNos >= 0 ? (parseInt(getRowVal(row, colTreatmentNos), 10) || 1) : 1;
        var tRate = colTreatmentRate >= 0 ? parseMoneyVal(getRowVal(row, colTreatmentRate)) : (tNos > 0 && tCharge > 0 ? (tCharge / tNos) : tCharge);
        var rawCustomStr = colCustom >= 0 ? getRowVal(row, colCustom) : '';
        var parsedCustomList = [];
        if (rawCustomStr) {
          try {
            parsedCustomList = JSON.parse(rawCustomStr);
          } catch(e) {}
        }
        var customSum = 0;
        for (var cs = 0; cs < parsedCustomList.length; cs++) {
          customSum += parseMoneyVal(parsedCustomList[cs].amount);
        }
        var tot = parseMoneyVal(getRowVal(row, colTotal)) || (consult + xray + pharm + tCharge + customSum);
        var otherKnown = consult + xray + pharm + customSum;
        if (otherKnown >= tot) {
          tCharge = 0;
        } else {
          tCharge = tot - otherKnown;
        }
        tRate = tNos > 0 && tCharge > 0 ? (tCharge / tNos) : tCharge;

        var pVisitId = colVisitId >= 0 ? getRowVal(row, colVisitId) : '';
        var pInvNo = getRowVal(row, colInvoice);
        var pVisitStatus = colVisitStatus >= 0 ? getRowVal(row, colVisitStatus) : '';
        if (!pVisitStatus) {
          pVisitStatus = (tot <= 0 && (!pInvNo || !tDesc)) ? 'Pending' : 'Completed';
        }
        var pAllergies = colAllergies >= 0 ? getRowVal(row, colAllergies) : '';
        var pChief = colChief >= 0 ? getRowVal(row, colChief) : '';

        var vPayModeVal = getRowVal(row, colPayment) || 'Cash';
        var vAdvAmt = colAdvance >= 0 ? Math.max(0, parseMoneyVal(getRowVal(row, colAdvance))) : 0;
        var vBalRaw = colBalance >= 0 ? getRowVal(row, colBalance).trim() : '';
        var vBalAmt = vBalRaw !== '' ? Math.max(0, parseMoneyVal(vBalRaw)) : 0;
        if (tot > 0 && vAdvAmt >= tot) {
          vBalAmt = 0;
        } else if ((vAdvAmt > 0 || vPayModeVal.toLowerCase().indexOf('pending') !== -1) && vAdvAmt < tot && vBalAmt <= 0) {
          vBalAmt = Math.max(0, tot - vAdvAmt);
        }
        var visitObj = {
          visitId: pVisitId,
          visitStatus: pVisitStatus,
          timestamp: colTimestamp < row.length ? formatTimestampCellValue(row[colTimestamp]) : '',
          doctorConsulted: doc,
          medicalHistory: getRowVal(row, colMedical),
          drugAllergies: pAllergies,
          chiefComplaint: pChief,
          diseaseHistory: getRowVal(row, colDisease),
          treatment: tDesc || (tot > 0 ? getRowVal(row, colDisease) : ''),
          treatmentCharge: tCharge,
          treatmentNos: tNos,
          treatmentRate: tRate,
          customCharges: parsedCustomList,
          appointmentDate: colApptDate >= 0 ? getRowVal(row, colApptDate) : '',
          lastVisitDate: getRowVal(row, colLastVisit),
          consultationCharge: consult,
          xrayCharge: xray,
          pharmacyCharge: pharm,
          totalAmount: tot,
          advancePayment: vAdvAmt,
          balanceRemaining: vBalAmt,
          paymentMode: getRowVal(row, colPayment) || 'Cash',
          invoiceNo: pInvNo,
          opNumber: rawOp,
          driveFileUrl: getRowVal(row, colDrive)
        };

        var rawEmailVal = getRowVal(row, colEmail);
        var rawAddrVal = (colAddress >= 0 ? getRowVal(row, colAddress) : '') || rawEmailVal;
        if (!patientsMap[patientKey]) {
          patientsMap[patientKey] = {
            fullName: rawName || (rawOp ? ('Patient ' + rawOp) : 'Valued Patient'),
            phone: rawPhone,
            email: rawEmailVal || rawAddrVal,
            address: rawAddrVal,
            dob: rawDob,
            age: rawDob,
            opNumber: rawOp,
            gender: getRowVal(row, colGender) || 'Not Specified',
            doctorConsulted: doc,
            medicalHistory: getRowVal(row, colMedical),
            drugAllergies: pAllergies,
            chiefComplaint: pChief,
            diseaseHistory: getRowVal(row, colDisease),
            latestVisit: visitObj.timestamp || getRowVal(row, colLastVisit),
            firstVisit: visitObj.timestamp,
            visitsCount: 1,
            totalBilled: tot,
            visits: [visitObj],
            invoices: []
          };
        } else {
          var p = patientsMap[patientKey];
          p.visitsCount++;
          p.totalBilled += tot;
          if (!p.opNumber && rawOp) p.opNumber = rawOp;
          if (!p.fullName && rawName) p.fullName = rawName;
          if (!p.phone && rawPhone) p.phone = rawPhone;
          if (rawEmailVal && (!p.email || (visitObj.timestamp && visitObj.timestamp >= p.latestVisit))) p.email = rawEmailVal;
          if (rawAddrVal && (!p.address || (visitObj.timestamp && visitObj.timestamp >= p.latestVisit))) p.address = rawAddrVal;
          if (rawDob && (!p.dob || (visitObj.timestamp && visitObj.timestamp >= p.latestVisit))) {
            p.dob = rawDob;
            p.age = rawDob;
          }
          if (!p.gender || p.gender === 'Not Specified') {
            var g = getRowVal(row, colGender);
            if (g) p.gender = g;
          }
          var isNewerVisit = Boolean(visitObj.timestamp && visitObj.timestamp >= (p.latestVisit || ''));
          var rowMedical = getRowVal(row, colMedical);
          if (rowMedical && (!p.medicalHistory || isNewerVisit)) p.medicalHistory = rowMedical;
          if (pAllergies && (!p.drugAllergies || isNewerVisit)) p.drugAllergies = pAllergies;
          if (pChief && (!p.chiefComplaint || isNewerVisit)) p.chiefComplaint = pChief;
          if (!p.diseaseHistory && getRowVal(row, colDisease)) p.diseaseHistory = getRowVal(row, colDisease);
          if (doc && (!p.doctorConsulted || p.doctorConsulted === 'Attending Doctor')) p.doctorConsulted = doc;
          if (visitObj.timestamp && (!p.latestVisit || visitObj.timestamp > p.latestVisit)) {
            p.latestVisit = visitObj.timestamp;
          }
          
          if (p.opNumber) {
            visitObj.opNumber = p.opNumber;
          }
          p.visits.push(visitObj);
        }
      }
    }
  }

  // Ensure every patient profile and all of its visits share the canonical OP number
  for (var key in patientsMap) {
    var item = patientsMap[key];
    if (!item.opNumber && item.visits) {
      for (var v = 0; v < item.visits.length; v++) {
        if (item.visits[v].opNumber) {
          item.opNumber = item.visits[v].opNumber;
          break;
        }
      }
    }
    if (item.opNumber && item.visits) {
      for (var v2 = 0; v2 < item.visits.length; v2++) {
        if (!item.visits[v2].opNumber) {
          item.visits[v2].opNumber = item.opNumber;
        }
      }
    }
  }

  // Cross-reference Invoices sheet
  var totalInvoices = 0;
  try {
    var invSheet = ss.getSheetByName("Invoices");
    if (invSheet) {
      var invData = invSheet.getDataRange().getValues();
      if (invData && invData.length > 1) {
        var invHeadersLower = [];
        for (var ic = 0; ic < invData[0].length; ic++) {
          invHeadersLower.push((invData[0][ic] || '').toString().toLowerCase().trim());
        }

        var colInvNo = getHeaderColumnIndex(invHeadersLower, ['invoice no', 'invoice number', 'invoice', 'bill'], [], 0);
        var colOp = getHeaderColumnIndex(invHeadersLower, ['op number', 'op no', 'opnum', 'op#', 'patient id', 'op'], ['option', 'copy', 'hospital', 'operation', 'stop'], -1);
        var colTime = getHeaderColumnIndex(invHeadersLower, ['time', 'date'], [], -1);
        var colName = getHeaderColumnIndex(invHeadersLower, ['patient name', 'full name', 'patient', 'name'], ['doctor'], -1);
        var colPhone = getHeaderColumnIndex(invHeadersLower, ['phone', 'mobile', 'contact'], [], -1);
        var colDoctor = getHeaderColumnIndex(invHeadersLower, ['doctor', 'consulted'], [], -1);
        var colTreatment = getHeaderColumnIndex(invHeadersLower, ['treatment name', 'treatment procedure', 'treatment'], ['charge', 'rate', 'cost', 'fee', 'amount', 'nos'], -1);
        var colTreatmentCharge = getHeaderColumnIndex(invHeadersLower, ['treatment charge', 'procedure charge', 'treatment fee'], [], -1);
        var colTreatmentNos = getHeaderColumnIndex(invHeadersLower, ['treatment nos', 'nos', 'qty'], [], -1);
        var colTreatmentRate = getHeaderColumnIndex(invHeadersLower, ['treatment rate', 'rate'], [], -1);
        var colConsult = getHeaderColumnIndex(invHeadersLower, ['consultation charge', 'consult charge', 'consultation fee', 'consultation', 'consult'], ['doctor'], -1);
        var colXray = getHeaderColumnIndex(invHeadersLower, ['xray', 'x-ray'], [], -1);
        var colPharm = getHeaderColumnIndex(invHeadersLower, ['pharm', 'medicin'], [], -1);
        var colCustom = getHeaderColumnIndex(invHeadersLower, ['custom charges', 'custom', 'extra'], [], -1);
        var colTotal = getHeaderColumnIndex(invHeadersLower, ['total amount', 'total', 'amount'], [], -1);
        var colAdvance = getHeaderColumnIndex(invHeadersLower, ['advance payment', 'advance paid', 'advance'], [], -1);
        var colBalance = getHeaderColumnIndex(invHeadersLower, ['balance remaining', 'balance due', 'balance'], [], -1);
        var colPayMode = getHeaderColumnIndex(invHeadersLower, ['payment mode', 'payment', 'mode'], [], -1);
        var colAddress = getHeaderColumnIndex(invHeadersLower, ['address', 'place', 'location'], [], -1);
        var colDrive = getHeaderColumnIndex(invHeadersLower, ['drive', 'url', 'link', 'file'], [], -1);

        for (var j = 1; j < invData.length; j++) {
          var iRow = invData[j];
          var iNo = colInvNo >= 0 ? formatCellValue(iRow[colInvNo]) : formatCellValue(iRow[0]);
          var iOp = colOp >= 0 ? formatCellValue(iRow[colOp]) : '';
          var iTime = colTime >= 0 ? formatTimestampCellValue(iRow[colTime]) : (iRow.length >= 12 ? formatCellValue(iRow[2]) : formatCellValue(iRow[1]));
          var iName = colName >= 0 ? formatCellValue(iRow[colName]) : (iRow.length >= 12 ? formatCellValue(iRow[3]) : formatCellValue(iRow[2]));
          var iPhone = colPhone >= 0 ? formatCellValue(iRow[colPhone]) : (iRow.length >= 12 ? formatCellValue(iRow[4]) : formatCellValue(iRow[3]));
          var iDoc = colDoctor >= 0 ? formatCellValue(iRow[colDoctor]) : (iRow.length >= 12 ? formatCellValue(iRow[5]) : formatCellValue(iRow[4]));
          if (iDoc.toLowerCase().indexOf('consulting specialist') !== -1) iDoc = '';

          var iConsult = colConsult >= 0 ? formatCellValue(iRow[colConsult]) : (iRow.length >= 12 ? formatCellValue(iRow[6]) : formatCellValue(iRow[5]));
          var iXray = colXray >= 0 ? formatCellValue(iRow[colXray]) : (iRow.length >= 12 ? formatCellValue(iRow[7]) : formatCellValue(iRow[6]));
          var iPharm = colPharm >= 0 ? formatCellValue(iRow[colPharm]) : (iRow.length >= 12 ? formatCellValue(iRow[8]) : formatCellValue(iRow[7]));
          var iTot = parseMoneyVal(colTotal >= 0 ? formatCellValue(iRow[colTotal]) : (iRow.length >= 12 ? formatCellValue(iRow[9]) : formatCellValue(iRow[8])));
          var iPayMode = colPayMode >= 0 ? formatCellValue(iRow[colPayMode]) : (iRow.length >= 12 ? formatCellValue(iRow[10]) : formatCellValue(iRow[9]));
          var iAdvance = colAdvance >= 0 ? Math.max(0, parseMoneyVal(formatCellValue(iRow[colAdvance]))) : 0;
          var iBalRaw = colBalance >= 0 ? formatCellValue(iRow[colBalance]).trim() : '';
          var iBalance = iBalRaw !== '' ? Math.max(0, parseMoneyVal(iBalRaw)) : 0;
          if (iTot > 0 && iAdvance >= iTot) {
            iBalance = 0;
          } else if ((iAdvance > 0 || (iPayMode || '').toLowerCase().indexOf('pending') !== -1) && iAdvance < iTot && iBalance <= 0) {
            iBalance = Math.max(0, iTot - iAdvance);
          }
          var iDrive = colDrive >= 0 ? formatCellValue(iRow[colDrive]) : (iRow.length >= 12 ? formatCellValue(iRow[11]) : formatCellValue(iRow[10]));
          var iTreatment = colTreatment >= 0 ? formatCellValue(iRow[colTreatment]) : '';
          var iTreatmentCharge = colTreatmentCharge >= 0 ? formatCellValue(iRow[colTreatmentCharge]) : '';
          var iTreatmentNos = colTreatmentNos >= 0 ? formatCellValue(iRow[colTreatmentNos]) : '1';
          var iTreatmentRate = colTreatmentRate >= 0 ? formatCellValue(iRow[colTreatmentRate]) : '';
          var iAddress = colAddress >= 0 ? formatCellValue(iRow[colAddress]) : '';
          var rawCustom = colCustom >= 0 ? formatCellValue(iRow[colCustom]) : '';
          var parsedCustom = [];
          if (rawCustom) {
            try {
              parsedCustom = JSON.parse(rawCustom);
            } catch(e) {}
          }

          totalInvoices++;
          var iDigits = extractDigits(iPhone);
          var invCleanName = iName.toLowerCase().replace(/\s+/g, ' ').trim();
          var invKey = invCleanName ? (invCleanName + (iDigits ? ('_' + iDigits) : '')) : (iDigits ? ('phone_' + iDigits) : '');

          var cCharge = parseFloat(iConsult) || 0;
          var xCharge = parseFloat(iXray) || 0;
          var pCharge = parseFloat(iPharm) || 0;
          var customSum = 0;
          for (var cIdx = 0; cIdx < parsedCustom.length; cIdx++) {
            customSum += (parseFloat(parsedCustom[cIdx].amount) || 0);
          }
          var otherCharges = cCharge + xCharge + pCharge + customSum;
          var tCharge = 0;
          if (iTot > otherCharges) {
            tCharge = iTot - otherCharges;
          }
          var tNos = parseInt(iTreatmentNos, 10) || 1;
          var tRate = parseFloat(iTreatmentRate) || (tNos > 0 && tCharge > 0 ? (tCharge / tNos) : tCharge);

          var invObj = {
            invoiceNo: iNo,
            opNumber: iOp,
            timestamp: iTime,
            date: iTime.indexOf(' ') !== -1 ? iTime.split(' ')[0] : iTime,
            patientName: iName,
            fullName: iName,
            phone: iPhone,
            address: iAddress,
            doctorConsulted: iDoc || 'Attending Doctor',
            treatment: iTreatment || 'Dental Treatment & Procedure',
            treatmentCharge: tCharge,
            treatmentNos: tNos,
            treatmentRate: tRate,
            consultationCharge: cCharge,
            xrayCharge: xCharge,
            pharmacyCharge: pCharge,
            customCharges: parsedCustom,
            totalAmount: iTot,
            advancePayment: iAdvance,
            balanceRemaining: iBalance,
            paymentMode: iPayMode || 'Cash',
            driveFileUrl: iDrive
          };

          var iOpClean = iOp ? iOp.toLowerCase().replace(/[^a-z0-9]/g, '') : '';
          var matchedPatKey = null;
          if (invKey && patientsMap[invKey]) {
            var candOp = (patientsMap[invKey].opNumber || '').toLowerCase().replace(/[^a-z0-9]/g, '');
            if (!iOpClean || !candOp || iOpClean === candOp) {
              matchedPatKey = invKey;
            }
          }
          if (!matchedPatKey) {
            for (var pK in patientsMap) {
              var patOp = (patientsMap[pK].opNumber || '').toLowerCase().replace(/[^a-z0-9]/g, '');
              var pOpMatch = iOp && patientsMap[pK].opNumber && (iOp.toLowerCase() === patientsMap[pK].opNumber.toLowerCase() || (iOpClean.length >= 2 && patOp === iOpClean));
              var pOpConflict = Boolean(iOpClean && patOp && iOpClean !== patOp);
              var pPhoneMatch = iDigits && extractDigits(patientsMap[pK].phone) === iDigits;
              var pNameVal = (patientsMap[pK].fullName || '').toLowerCase().trim();
              var pNameMatch = invCleanName && pNameVal && pNameVal === invCleanName;
              if (pOpMatch || (!pOpConflict && ((pPhoneMatch && pNameMatch) || (!iDigits && pNameMatch)))) {
                matchedPatKey = pK;
                break;
              }
            }
          }
          if (matchedPatKey) {
            if (!patientsMap[matchedPatKey].opNumber && iOp) patientsMap[matchedPatKey].opNumber = iOp;
            if (patientsMap[matchedPatKey].opNumber) invObj.opNumber = patientsMap[matchedPatKey].opNumber;
            if (!invObj.address && patientsMap[matchedPatKey].address) invObj.address = patientsMap[matchedPatKey].address;
            if ((!invObj.treatment || invObj.treatment === 'Dental Treatment & Procedure') && (patientsMap[matchedPatKey].diseaseHistory || patientsMap[matchedPatKey].medicalHistory)) {
              invObj.treatment = patientsMap[matchedPatKey].diseaseHistory || patientsMap[matchedPatKey].medicalHistory;
            }
            patientsMap[matchedPatKey].invoices.push(invObj);
          }
        }
      }
    }
  } catch (invErr) {
    Logger.log("Invoices read error: " + invErr.toString());
  }

  // Ensure every patient profile's visits with billing (including all revisits) are in the invoices array
  for (var pKey in patientsMap) {
    var pat = patientsMap[pKey];
    if (pat.visits && pat.visits.length > 0) {
      if (!Array.isArray(pat.invoices)) pat.invoices = [];
      for (var vi = 0; vi < pat.visits.length; vi++) {
        var v = pat.visits[vi];
        var vTot = parseFloat(v.totalAmount) || 0;
        if (vTot > 0 || (v.invoiceNo && v.invoiceNo !== 'INV-SHEET')) {
          var vClean = (v.invoiceNo || '').toLowerCase().trim().replace(/^inv-/, '');
          var vValidId = Boolean(vClean && vClean !== 'sheet' && vClean !== 'inv-sheet');
          var vDateYmd = (v.timestamp || '').split(' ')[0];
          var alreadyPresent = pat.invoices.some(function(ei) {
            var eiClean = (ei.invoiceNo || '').toLowerCase().trim().replace(/^inv-/, '');
            var eiValidId = Boolean(eiClean && eiClean !== 'sheet' && eiClean !== 'inv-sheet');
            if (vValidId && eiValidId) {
              return eiClean === vClean || eiClean.indexOf(vClean) !== -1 || vClean.indexOf(eiClean) !== -1;
            }
            var eiDate = (ei.date || ei.timestamp || '').split(' ')[0];
            return vDateYmd && eiDate && vDateYmd === eiDate && Math.abs((parseFloat(ei.totalAmount) || 0) - vTot) < 1.0;
          });
          if (!alreadyPresent) {
            var vConsult = parseFloat(v.consultationCharge) || 0;
            var vXray = parseFloat(v.xrayCharge) || 0;
            var vPharm = parseFloat(v.pharmacyCharge) || 0;
            var vCustoms = Array.isArray(v.customCharges) ? v.customCharges : [];
            var vCustSum = 0;
            for (var vc = 0; vc < vCustoms.length; vc++) {
              vCustSum += (parseFloat(vCustoms[vc].amount) || 0);
            }
            var vOther = vConsult + vXray + vPharm + vCustSum;
            var vTreatCharge = 0;
            if (vTot > vOther) {
              vTreatCharge = vTot - vOther;
            }
            var vTreatNos = parseInt(v.treatmentNos || v.nos, 10) || 1;
            var vTreatRate = parseFloat(v.treatmentRate) || (vTreatNos > 0 && vTreatCharge > 0 ? (vTreatCharge / vTreatNos) : vTreatCharge);

            pat.invoices.push({
              invoiceNo: v.invoiceNo || ('INV-' + (v.timestamp ? v.timestamp.replace(/\D/g, '').slice(0, 8) : 'RECORD')),
              opNumber: v.opNumber || pat.opNumber || '',
              timestamp: v.timestamp || '',
              date: (v.timestamp || '').split(' ')[0] || '',
              patientName: pat.fullName,
              fullName: pat.fullName,
              phone: pat.phone,
              address: pat.address,
              doctorConsulted: v.doctorConsulted || pat.doctorConsulted || 'Attending Doctor',
              treatment: v.treatment || v.diseaseHistory || pat.diseaseHistory || 'Dental Treatment & Procedure',
              treatmentCharge: vTreatCharge,
              treatmentNos: vTreatNos,
              treatmentRate: vTreatRate,
              consultationCharge: vConsult,
              xrayCharge: vXray,
              pharmacyCharge: vPharm,
              customCharges: vCustoms,
              totalAmount: vTot,
              advancePayment: parseMoneyVal(v.advancePayment),
              balanceRemaining: (function() {
                var a = parseMoneyVal(v.advancePayment);
                var b = parseMoneyVal(v.balanceRemaining);
                return (a > 0 && a < vTot && b <= 0) ? Math.max(0, vTot - a) : b;
              })(),
              paymentMode: v.paymentMode || 'Cash',
              driveFileUrl: v.driveFileUrl || ''
            });
          }
        }
      }
      pat.invoices.sort(function(a, b) {
        var dA = (a.date || '').split(' ')[0];
        var dB = (b.date || '').split(' ')[0];
        if (dB !== dA) return dB.localeCompare(dA);
        return (b.invoiceNo || '').localeCompare(a.invoiceNo || '');
      });
    }
  }

  var list = [];
  for (var k in patientsMap) {
    list.push(patientsMap[k]);
  }

  // Sort by latest visit date descending
  list.sort(function(a, b) {
    return (b.latestVisit || '').localeCompare(a.latestVisit || '');
  });

  return createJsonResponse({
    status: 'success',
    data: list,
    totalPatients: list.length,
    totalVisits: totalVisits,
    totalInvoices: totalInvoices
  });
}

/**
 * =========================================================================
 * PHARMACY & INVENTORY STOCK MANAGEMENT
 * =========================================================================
 */

function getPharmacySheet(ss) {
  var sheet = ss.getSheetByName("Pharmacy_Stock");
  var headers = [
    'Item ID', 
    'Item Name', 
    'Category', 
    'Batch No', 
    'Expiry Date', 
    'Unit Price', 
    'Quantity', 
    'Min Threshold', 
    'Supplier', 
    'Last Updated'
  ];

  if (!sheet) {
    sheet = ss.insertSheet("Pharmacy_Stock");
    sheet.appendRow(headers);
    sheet.getRange(1, 1, 1, headers.length).setFontWeight('bold').setBackground('#0f766e').setFontColor('#ffffff');
    sheet.setFrozenRows(1);

    // Initial default stock items for a dental clinic
    var defaultItems = [
      ['MED-1001', 'Amoxicillin 500mg (Cap)', 'Antibiotics', 'AMX-2026-A1', '2027-06-30', 8.50, 250, 50, 'Apex Pharma', 'Initial Stock'],
      ['MED-1002', 'Aceclofenac + Paracetamol (Tab)', 'Analgesics', 'ACP-2026-B4', '2027-10-15', 6.00, 320, 60, 'Sun Health', 'Initial Stock'],
      ['MED-1003', 'Metronidazole 400mg (Tab)', 'Antibiotics', 'MTZ-2026-09', '2026-12-31', 4.50, 180, 40, 'Cipla Med', 'Initial Stock'],
      ['MED-1004', 'Lidocaine 2% + Adrenaline (Vial)', 'Anesthesia', 'LID-2025-C8', '2027-04-20', 45.00, 75, 20, 'Neon Labs', 'Initial Stock'],
      ['MED-1005', 'Chlorhexidine 0.2% Mouthwash 150ml', 'Antiseptic Oral', 'CHX-2026-D1', '2027-08-30', 110.00, 45, 15, 'ICPA Health', 'Initial Stock'],
      ['MED-1006', 'Dental Composite Resin Shade A2', 'Filling Material', 'RES-2025-X2', '2027-11-20', 850.00, 18, 5, '3M Dental', 'Initial Stock'],
      ['MED-1007', 'Eugenol Liquid 15ml', 'Sedative Dressing', 'EUG-2025-E4', '2028-02-15', 120.00, 22, 5, 'Prevest DenPro', 'Initial Stock'],
      ['MED-1008', 'Cotton Rolls Pack 500s', 'Consumables', 'COT-2026-01', '2029-01-01', 160.00, 35, 10, 'HealthCare Supplies', 'Initial Stock'],
      ['MED-1009', 'Dental Disposable Needles 30G', 'Surgical Consumables', 'NDL-2026-N9', '2028-06-30', 5.00, 400, 100, 'Unolok Med', 'Initial Stock'],
      ['MED-1010', 'Orthodontic Relief Wax Pack', 'Oral Hygiene', 'WAX-2026-W3', '2028-12-31', 40.00, 60, 15, 'Ortho Care', 'Initial Stock']
    ];

    for (var r = 0; r < defaultItems.length; r++) {
      sheet.appendRow(defaultItems[r]);
    }
  }

  return sheet;
}

function handleGetPharmacyStock(ss) {
  var sheet = getPharmacySheet(ss);
  var data = sheet.getDataRange().getValues();
  var items = [];

  var totalStockValue = 0;
  var lowStockCount = 0;
  var expiringCount = 0;

  var now = new Date();
  var ninetyDaysLater = new Date(now.getTime() + 90 * 24 * 60 * 60 * 1000);

  if (data && data.length > 1) {
    for (var i = 1; i < data.length; i++) {
      var row = data[i];
      if (!row || row.length === 0 || !row[1]) continue;

      var itemId = formatCellValue(row[0]) || ('MED-' + (1000 + i));
      var itemName = formatCellValue(row[1]);
      var category = formatCellValue(row[2]) || 'General Dental';
      var batchNo = formatCellValue(row[3]) || 'N/A';
      var expiryDate = normalizeDate(row[4]);
      var unitPrice = parseFloat(row[5]) || 0;
      var quantity = parseInt(row[6], 10) || 0;
      var minThreshold = parseInt(row[7], 10) || 10;
      var supplier = formatCellValue(row[8]) || 'General';
      var lastUpdated = formatCellValue(row[9]);

      var itemVal = unitPrice * quantity;
      totalStockValue += itemVal;

      if (quantity <= minThreshold) {
        lowStockCount++;
      }

      if (expiryDate) {
        var expObj = new Date(expiryDate);
        if (!isNaN(expObj.getTime()) && expObj <= ninetyDaysLater) {
          expiringCount++;
        }
      }

      items.push({
        rowIndex: i + 1,
        itemId: itemId,
        itemName: itemName,
        category: category,
        batchNo: batchNo,
        expiryDate: expiryDate,
        unitPrice: unitPrice,
        quantity: quantity,
        minThreshold: minThreshold,
        supplier: supplier,
        lastUpdated: lastUpdated,
        totalValue: itemVal,
        isLowStock: quantity <= minThreshold,
        isExpired: expiryDate ? (new Date(expiryDate) < now) : false
      });
    }
  }

  return createJsonResponse({
    status: 'success',
    data: items,
    totalItems: items.length,
    lowStockCount: lowStockCount,
    expiringCount: expiringCount,
    totalStockValue: totalStockValue
  });
}

function handleAddPharmacyItem(ss, data) {
  var sheet = getPharmacySheet(ss);
  var itemName = (data.itemName || '').toString().trim();
  if (!itemName) {
    return createJsonResponse({ status: 'error', message: 'Item / Medicine name is required.' });
  }

  var lastRow = sheet.getLastRow();
  var itemId = (data.itemId || ('MED-' + (1000 + lastRow))).toString().trim();
  var category = (data.category || 'General').toString().trim();
  var batchNo = (data.batchNo || 'BT-' + Utilities.formatDate(new Date(), Session.getScriptTimeZone(), 'yyyyMMdd')).toString().trim();
  var expiryDate = normalizeDate(data.expiryDate || '');
  var unitPrice = parseFloat(data.unitPrice) || 0;
  var quantity = parseInt(data.quantity, 10) || 0;
  var minThreshold = parseInt(data.minThreshold, 10) || 10;
  var supplier = (data.supplier || '').toString().trim();
  var lastUpdated = Utilities.formatDate(new Date(), Session.getScriptTimeZone(), 'yyyy-MM-dd HH:mm');

  sheet.appendRow([
    itemId,
    itemName,
    category,
    batchNo,
    expiryDate,
    unitPrice.toFixed(2),
    quantity,
    minThreshold,
    supplier,
    lastUpdated
  ]);

  return createJsonResponse({
    status: 'success',
    message: 'Medicine / stock item "' + itemName + '" added successfully!',
    item: {
      itemId: itemId,
      itemName: itemName,
      category: category,
      batchNo: batchNo,
      expiryDate: expiryDate,
      unitPrice: unitPrice,
      quantity: quantity,
      minThreshold: minThreshold,
      supplier: supplier,
      lastUpdated: lastUpdated
    }
  });
}

function handleUpdatePharmacyStock(ss, data) {
  var sheet = getPharmacySheet(ss);
  var rows = sheet.getDataRange().getValues();
  var targetId = (data.itemId || '').toString().trim();
  var targetName = (data.itemName || '').toString().toLowerCase().trim();

  var foundRowIndex = -1;
  for (var i = 1; i < rows.length; i++) {
    var rowId = formatCellValue(rows[i][0]).trim();
    var rowName = formatCellValue(rows[i][1]).toLowerCase().trim();
    if ((targetId && rowId === targetId) || (targetName && rowName === targetName)) {
      foundRowIndex = i + 1;
      break;
    }
  }

  if (foundRowIndex === -1) {
    return createJsonResponse({ status: 'error', message: 'Medicine item not found in stock.' });
  }

  var currentQty = parseInt(sheet.getRange(foundRowIndex, 7).getValue(), 10) || 0;
  var newQty = currentQty;

  if (data.hasOwnProperty('changeQty')) {
    var delta = parseInt(data.changeQty, 10) || 0;
    newQty = Math.max(0, currentQty + delta);
    sheet.getRange(foundRowIndex, 7).setValue(newQty);
  } else if (data.hasOwnProperty('quantity')) {
    newQty = Math.max(0, parseInt(data.quantity, 10) || 0);
    sheet.getRange(foundRowIndex, 7).setValue(newQty);
  }

  if (data.unitPrice !== undefined && data.unitPrice !== '') {
    sheet.getRange(foundRowIndex, 6).setValue((parseFloat(data.unitPrice) || 0).toFixed(2));
  }
  if (data.batchNo) {
    sheet.getRange(foundRowIndex, 4).setValue(data.batchNo.toString().trim());
  }
  if (data.expiryDate) {
    sheet.getRange(foundRowIndex, 5).setValue(normalizeDate(data.expiryDate));
  }
  if (data.category) {
    sheet.getRange(foundRowIndex, 3).setValue(data.category.toString().trim());
  }
  if (data.minThreshold !== undefined && data.minThreshold !== '') {
    sheet.getRange(foundRowIndex, 8).setValue(parseInt(data.minThreshold, 10) || 10);
  }

  var updatedTime = Utilities.formatDate(new Date(), Session.getScriptTimeZone(), 'yyyy-MM-dd HH:mm');
  sheet.getRange(foundRowIndex, 10).setValue(updatedTime);

  return createJsonResponse({
    status: 'success',
    message: 'Stock updated successfully. Current quantity: ' + newQty,
    newQuantity: newQty
  });
}

/**
 * =========================================================================
 * ACCOUNTS & REVENUE ANALYTICS (DAILY, WEEKLY, MONTHLY BY CATEGORY)
 * =========================================================================
 */

function handleGetAccounts(ss, params) {
  var visitsSheet = getVisitsSheet(ss);
  var visitData = visitsSheet.getDataRange().getValues();

  var now = new Date();
  var todayStr = Utilities.formatDate(now, Session.getScriptTimeZone(), "yyyy-MM-dd");

  // Determine current week range (Monday through Sunday)
  var dayOfWeek = now.getDay(); // 0 is Sun, 1 is Mon...
  var diffToMonday = (dayOfWeek === 0 ? -6 : 1) - dayOfWeek;
  var monday = new Date(now.getFullYear(), now.getMonth(), now.getDate() + diffToMonday);
  var mondayStr = Utilities.formatDate(monday, Session.getScriptTimeZone(), "yyyy-MM-dd");

  // Current month (YYYY-MM-01)
  var monthPrefix = Utilities.formatDate(now, Session.getScriptTimeZone(), "yyyy-MM");

  var daily = { total: 0, consultation: 0, xray: 0, pharmacy: 0, count: 0 };
  var weekly = { total: 0, consultation: 0, xray: 0, pharmacy: 0, count: 0 };
  var monthly = { total: 0, consultation: 0, xray: 0, pharmacy: 0, count: 0 };
  var allTime = { total: 0, consultation: 0, xray: 0, pharmacy: 0, count: 0 };

  var paymentModes = {
    Cash: 0,
    UPI: 0,
    Card: 0,
    Pending: 0,
    Other: 0
  };

  var transactions = [];

  if (visitData && visitData.length > 1) {
    var headers = visitData[0];
    var headersLower = [];
    for (var c = 0; c < headers.length; c++) {
      headersLower.push((headers[c] || '').toString().toLowerCase().trim());
    }

    var colTimestamp = getHeaderColumnIndex(headersLower, ['time'], [], 0);
    var colName = getHeaderColumnIndex(headersLower, ['full name', 'patient name', 'name'], ['doctor', 'dentist'], 1);
    var colPhone = getHeaderColumnIndex(headersLower, ['phone', 'mobile'], [], 2);
    var colDoctor = getHeaderColumnIndex(headersLower, ['doctor', 'consulted'], [], 9);
    var colConsult = getHeaderColumnIndex(headersLower, ['consultation charge', 'consult charge', 'consult fee'], ['doctor'], 10);
    var colXray = getHeaderColumnIndex(headersLower, ['xray', 'x-ray'], [], 11);
    var colPharm = getHeaderColumnIndex(headersLower, ['pharm', 'medicin'], [], 12);
    var colTotal = getHeaderColumnIndex(headersLower, ['total amount', 'total'], [], 13);
    var colPayment = getHeaderColumnIndex(headersLower, ['payment mode', 'payment', 'mode'], ['advance', 'balance'], 14);
    var colInvoice = getHeaderColumnIndex(headersLower, ['invoice no', 'invoice'], ['drive', 'url'], 15);

    var getRowVal = function(row, colIdx) {
      if (colIdx >= 0 && colIdx < row.length) return formatCellValue(row[colIdx]);
      return '';
    };

    for (var i = 1; i < visitData.length; i++) {
      var row = visitData[i];
      if (!row || row.length === 0) continue;

      var ts = colTimestamp < row.length ? formatTimestampCellValue(row[colTimestamp]) : '';
      var rowDateStr = normalizeDate(ts);
      var pName = getRowVal(row, colName) || 'Patient';
      var phone = getRowVal(row, colPhone);
      var doc = getRowVal(row, colDoctor);
      if (doc.toLowerCase().indexOf('consulting specialist') !== -1) doc = '';

      var consultRaw = getRowVal(row, colConsult);
      var consult = parseFloat(consultRaw) || 0;
      if (consultRaw && doc && consultRaw.toLowerCase().trim() === doc.toLowerCase().trim()) {
        consult = 0;
      }
      var xray = parseFloat(getRowVal(row, colXray)) || 0;
      var pharm = parseFloat(getRowVal(row, colPharm)) || 0;
      var tot = parseFloat(getRowVal(row, colTotal)) || (consult + xray + pharm);
      var pMode = (getRowVal(row, colPayment) || 'Cash').trim();
      var invNo = getRowVal(row, colInvoice) || ('INV-' + (ts ? ts.replace(/\D/g, '').slice(0, 8) : i));

      if (tot <= 0 && consult <= 0 && xray <= 0 && pharm <= 0) continue;

      // Accumulate All-Time
      allTime.total += tot;
      allTime.consultation += consult;
      allTime.xray += xray;
      allTime.pharmacy += pharm;
      allTime.count++;

      // Payment modes
      var pModeLower = pMode.toLowerCase();
      if (pModeLower.indexOf('pending') !== -1) {
        paymentModes.Pending += tot;
      } else if (/upi|online|g\s*pay|google\s*pay|phone\s*pe|paytm/.test(pModeLower)) {
        paymentModes.UPI += tot;
      } else if (pModeLower.indexOf('card') !== -1) {
        paymentModes.Card += tot;
      } else if (pModeLower.indexOf('cash') !== -1) {
        paymentModes.Cash += tot;
      } else {
        paymentModes.Other += tot;
      }

      // Daily
      if (rowDateStr === todayStr) {
        daily.total += tot;
        daily.consultation += consult;
        daily.xray += xray;
        daily.pharmacy += pharm;
        daily.count++;
      }

      // Weekly
      if (rowDateStr >= mondayStr && rowDateStr <= todayStr) {
        weekly.total += tot;
        weekly.consultation += consult;
        weekly.xray += xray;
        weekly.pharmacy += pharm;
        weekly.count++;
      }

      // Monthly
      if (rowDateStr && rowDateStr.indexOf(monthPrefix) === 0) {
        monthly.total += tot;
        monthly.consultation += consult;
        monthly.xray += xray;
        monthly.pharmacy += pharm;
        monthly.count++;
      }

      transactions.push({
        invoiceNo: invNo,
        date: ts || rowDateStr,
        dateStr: rowDateStr,
        patientName: pName,
        phone: phone,
        doctorConsulted: doc || 'Doctor',
        consultationCharge: consult,
        xrayCharge: xray,
        pharmacyCharge: pharm,
        totalAmount: tot,
        paymentMode: pMode
      });
    }
  }

  // Sort transactions reverse chronological
  transactions.sort(function(a, b) {
    return (b.date || '').localeCompare(a.date || '');
  });

  return createJsonResponse({
    status: 'success',
    daily: daily,
    weekly: weekly,
    monthly: monthly,
    allTime: allTime,
    paymentModes: paymentModes,
    transactions: transactions,
    todayDate: todayStr,
    currentMonth: monthPrefix
  });
}

/**
 * =========================================================================
 * ADMIN FORCE DELETE ALL DATA (REQUIRES ADMIN PASSWORD)
 * =========================================================================
 */
function handleForceDeleteAll(ss, data) {
  var ADMIN_PASSWORD = "118022";
  // This file is public on GitHub, so the password above is not secret. Set a private one in Apps Script under
  // Project Settings > Script Properties > DELETE_PASSWORD; once set, only that password can delete data.
  try {
    var privatePwd = PropertiesService.getScriptProperties().getProperty('DELETE_PASSWORD');
    if (privatePwd && privatePwd.trim()) ADMIN_PASSWORD = privatePwd.trim();
  } catch (propErr) {}
  var suppliedPwd = (data && (data.password || data.adminPassword || '')).toString().trim();
  if (suppliedPwd !== ADMIN_PASSWORD) {
    return createJsonResponse({
      status: 'error',
      message: 'Incorrect admin password. Force Delete All aborted.'
    });
  }

  var exactNames = {
    'patients': true,
    'patient': true,
    'visits': true,
    'visit': true,
    'patient_visits': true,
    'patient visits': true,
    'invoices': true,
    'invoice': true,
    'bills': true,
    'billing': true,
    'appointments': true,
    'appointment': true
  };
  var targetSheets = [];
  var seenSheetIds = {};
  var addSheetIfTarget = function(sh) {
    if (!sh) return;
    var sId = sh.getSheetId();
    if (seenSheetIds[sId]) return;
    seenSheetIds[sId] = true;
    targetSheets.push(sh);
  };

  var allSheets = ss.getSheets();
  for (var si = 0; si < allSheets.length; si++) {
    var sh = allSheets[si];
    var sNameLower = (sh.getName() || '').toString().toLowerCase().trim();
    if (sNameLower.indexOf('pharmacy') !== -1 || sNameLower.indexOf('stock') !== -1 || sNameLower.indexOf('inventory') !== -1) {
      continue;
    }
    if (exactNames[sNameLower] ||
        sNameLower.indexOf('invoice') !== -1 ||
        sNameLower.indexOf('patient') !== -1 ||
        sNameLower.indexOf('visit') !== -1 ||
        sNameLower.indexOf('appointment') !== -1 ||
        sNameLower.indexOf('bill') !== -1) {
      addSheetIfTarget(sh);
    }
  }
  try { addSheetIfTarget(getVisitsSheet(ss)); } catch (e1) {}
  try { addSheetIfTarget(ss.getSheetByName("Invoices")); } catch (e2) {}
  try { addSheetIfTarget(ss.getSheetByName("Appointments")); } catch (e3) {}

  var clearedSheets = [];
  var clearedRows = 0;

  for (var i = 0; i < targetSheets.length; i++) {
    var sheet = targetSheets[i];
    if (!sheet) continue;
    var lastRow = sheet.getLastRow();
    var maxRows = sheet.getMaxRows();
    var maxCols = Math.max(sheet.getLastColumn(), sheet.getMaxColumns(), 1);
    if (lastRow > 1) {
      var rowsToClear = lastRow - 1;
      clearedRows += rowsToClear;
      try {
        sheet.getRange(2, 1, maxRows - 1, maxCols).clearContent();
      } catch (clearErr) {
        try {
          sheet.getRange(2, 1, rowsToClear, Math.max(sheet.getLastColumn(), 1)).clearContent();
        } catch (clearErr2) {}
      }
      try {
        if (maxRows > lastRow) {
          sheet.deleteRows(2, rowsToClear);
        } else if (rowsToClear > 1) {
          sheet.deleteRows(3, rowsToClear - 1);
        }
      } catch (delErr) {}
    } else if (maxRows > 1) {
      try {
        sheet.getRange(2, 1, maxRows - 1, maxCols).clearContent();
      } catch (clearEmptyErr) {}
    }
    clearedSheets.push(sheet.getName());
  }

  // Also trash all saved HTML invoice files inside Google Drive "Patient Invoices" folder
  var clearedDriveFiles = 0;
  try {
    var folders = DriveApp.getFoldersByName("Patient Invoices");
    while (folders.hasNext()) {
      var folder = folders.next();
      var files = folder.getFiles();
      while (files.hasNext()) {
        var f = files.next();
        try {
          f.setTrashed(true);
          clearedDriveFiles++;
        } catch (fileErr) {}
      }
    }
  } catch (driveDelErr) {
    Logger.log("Drive invoice cleanup notice: " + driveDelErr.toString());
  }

  try {
    SpreadsheetApp.flush();
  } catch (flushErr) {}

  return createJsonResponse({
    status: 'success',
    message: 'All Patients, Visits, Invoices (all details), and Appointments deleted successfully (' + clearedRows + ' row(s), ' + clearedDriveFiles + ' invoice file(s) cleared).',
    clearedSheets: clearedSheets,
    clearedRows: clearedRows,
    clearedDriveFiles: clearedDriveFiles
  });
}

/**
 * =========================================================================
 * BULK IMPORT PATIENTS INTO GOOGLE SHEET
 * =========================================================================
 */
function handleImportPatients(ss, data) {
  try {
    ensurePatientsOpNumbers(ss);
  } catch (opErr) {
    Logger.log("importPatients ensureOp notice: " + opErr.toString());
  }

  var rawList = data && data.patients ? data.patients : [];
  if (typeof rawList === 'string') {
    try {
      rawList = JSON.parse(rawList);
    } catch (e) {
      rawList = [];
    }
  }
  if (!Array.isArray(rawList) || rawList.length === 0) {
    return createJsonResponse({ status: 'error', message: 'No patient records provided for import.' });
  }

  var visitsSheet = getVisitsSheet(ss);
  var existingData = visitsSheet.getDataRange().getValues();
  var headerValues = existingData && existingData.length > 0
    ? existingData[0]
    : visitsSheet.getRange(1, 1, 1, Math.max(visitsSheet.getLastColumn(), 1)).getValues()[0];
  var headersLower = headerValues.map(function(h) { return (h || '').toString().toLowerCase().trim(); });

  var colOp = getHeaderColumnIndex(headersLower, ['op number', 'op no', 'opnum', 'op#', 'patient id', 'op'], ['option', 'copy', 'hospital', 'operation', 'stop'], -1);
  if (colOp === -1) colOp = headersLower.indexOf('id');
  var colName = getHeaderColumnIndex(headersLower, ['full name', 'patient name', 'name', 'patient'], ['doctor', 'dentist'], 2);
  var colPhone = getHeaderColumnIndex(headersLower, ['phone', 'mobile', 'contact', 'cell'], [], 3);

  var usedOps = {};
  var usedOpKeys = {};
  var knownCustomers = [];

  var registerOp = function(nameClean, phoneDigits, opVal) {
    if (opVal) {
      usedOps[opVal.toLowerCase()] = { name: nameClean, phoneDigits: phoneDigits };
      var key = opVal.toLowerCase().replace(/[^a-z0-9]/g, '');
      if (key) usedOpKeys[key] = { name: nameClean, phoneDigits: phoneDigits };
    }
    knownCustomers.push({ name: nameClean, phoneDigits: phoneDigits, op: opVal || '' });
  };

  if (existingData && existingData.length > 1) {
    for (var r = 1; r < existingData.length; r++) {
      var rOp = colOp >= 0 ? formatCellValue(existingData[r][colOp]) : '';
      var rName = (colName >= 0 ? formatCellValue(existingData[r][colName]) : '').toLowerCase().replace(/\s+/g, ' ').trim();
      var rPhone = extractDigits(colPhone >= 0 ? formatCellValue(existingData[r][colPhone]) : '');
      if (rName || rPhone || rOp) registerOp(rName, rPhone, rOp);
    }
  }

  var pfx = Utilities.formatDate(new Date(), Session.getScriptTimeZone(), "yyMM");
  var seq = 1001;
  var nowTs = Utilities.formatDate(new Date(), Session.getScriptTimeZone(), "yyyy-MM-dd HH:mm:ss");
  var rowsToAppend = [];
  var importedPatients = [];
  var skippedCount = 0;

  for (var i = 0; i < rawList.length; i++) {
    var item = rawList[i] || {};
    var fullName = (item.fullName || item.name || item.patientName || '').toString().trim();
    var phone = (item.phone || item.mobile || '').toString().trim();
    if (!fullName && !phone) {
      skippedCount++;
      continue;
    }

    var cleanName = fullName.toLowerCase().replace(/\s+/g, ' ').trim();
    var phoneDigits = extractDigits(phone);
    var inputOp = (item.opNumber || item.op || item.opNo || '').toString().trim();

    // Check if patient already exists in sheet
    var matchedCustomer = null;
    for (var kcIdx = 0; kcIdx < knownCustomers.length; kcIdx++) {
      var kc = knownCustomers[kcIdx];
      var phoneMatch = phoneDigits && kc.phoneDigits && (
        phoneDigits === kc.phoneDigits ||
        (phoneDigits.length >= 10 && kc.phoneDigits.length >= 10 && phoneDigits.slice(-10) === kc.phoneDigits.slice(-10))
      );
      var nameMatch = cleanName && kc.name && cleanName === kc.name;
      if (phoneMatch && (nameMatch || !cleanName || !kc.name)) {
        matchedCustomer = kc;
        break;
      }
      if (!phoneDigits && !kc.phoneDigits && cleanName && kc.name && cleanName === kc.name) {
        matchedCustomer = kc;
        break;
      }
    }

    if (matchedCustomer && !item.allowDuplicate) {
      skippedCount++;
      continue;
    }

    var resolvedOp = '';
    if (matchedCustomer && matchedCustomer.op) {
      resolvedOp = matchedCustomer.op;
    } else if (inputOp) {
      var owner = usedOps[inputOp.toLowerCase()] || usedOpKeys[inputOp.toLowerCase().replace(/[^a-z0-9]/g, '')];
      var ownedByOther = owner &&
        !(phoneDigits && owner.phoneDigits && phoneDigits.slice(-10) === owner.phoneDigits.slice(-10)) &&
        !(cleanName && owner.name && cleanName === owner.name);
      if (!ownedByOther) resolvedOp = inputOp;
    }

    if (!resolvedOp) {
      while (seq < 99999) {
        var cand = 'OP-' + pfx + '-' + seq;
        seq++;
        if (!usedOps[cand.toLowerCase()] && !usedOpKeys[cand.toLowerCase().replace(/[^a-z0-9]/g, '')]) {
          resolvedOp = cand;
          break;
        }
      }
    }

    registerOp(cleanName, phoneDigits, resolvedOp);

    var ageStr = (item.age || '').toString().trim();
    var dobStr = (item.dob || '').toString().trim() || (ageStr ? (ageStr + (ageStr.toLowerCase().indexOf('yr') === -1 ? ' yrs' : '')) : '');
    var addrStr = (item.address || item.email || '').toString().trim();
    var tsStr = (item.timestamp || item.registrationDate || item.date || nowTs).toString().trim();
    var doctorStr = (item.doctorConsulted || item.doctor || 'Dr. Jeswin Jose BDS').toString().trim();
    var genderStr = (item.gender || 'Not Specified').toString().trim();
    var medStr = (item.medicalHistory || '').toString().trim();
    var disStr = (item.diseaseHistory || item.treatment || '').toString().trim();
    var allergyStr = (item.drugAllergies || item.allergies || '').toString().trim();
    var chiefStr = (item.chiefComplaint || '').toString().trim();

    var rowArr = [];
    for (var c = 0; c < headersLower.length; c++) {
      var h = headersLower[c];
      var val = '';
      if (h.indexOf('time') !== -1) val = tsStr;
      else if (h === 'id' || h === 'op' || h.indexOf('op number') !== -1 || h.indexOf('op no') !== -1 || h.indexOf('opnum') !== -1 || h.indexOf('op#') !== -1 || h.indexOf('patient id') !== -1) val = resolvedOp;
      else if (h.indexOf('full') !== -1 || (h.indexOf('name') !== -1 && h.indexOf('doctor') === -1)) val = fullName;
      else if (h.indexOf('phone') !== -1 || h.indexOf('mobile') !== -1) val = phone ? "'" + phone : '';
      else if (h.indexOf('address') !== -1) val = addrStr;
      else if (h.indexOf('email') !== -1) val = addrStr;
      else if (h.indexOf('age') !== -1) val = ageStr || dobStr;
      else if (h.indexOf('dob') !== -1 || h.indexOf('birth') !== -1) val = dobStr;
      else if (h.indexOf('gender') !== -1 || h.indexOf('sex') !== -1) val = genderStr;
      else if (h.indexOf('medical') !== -1) val = medStr;
      else if (h.indexOf('allerg') !== -1 || h.indexOf('drug') !== -1) val = allergyStr;
      else if (h.indexOf('chief') !== -1 || h.indexOf('complaint') !== -1) val = chiefStr;
      else if (h.indexOf('disease') !== -1) val = disStr;
      else if (h.indexOf('visit id') !== -1 || h === 'visitid') val = 'VIS-IMP-' + nowTs.replace(/[^0-9]/g, '') + '-' + (i + 1);
      // Old records are history, not patients waiting for the doctor today.
      else if (h.indexOf('visit status') !== -1 || h === 'status') val = 'Completed';
      else if (h.indexOf('last') !== -1 && h.indexOf('visit') !== -1) val = tsStr.split(' ')[0];
      else if (h.indexOf('doctor') !== -1) val = doctorStr;
      else if (h.indexOf('consult') !== -1 || h.indexOf('xray') !== -1 || h.indexOf('x-ray') !== -1 || h.indexOf('pharm') !== -1 || h.indexOf('total') !== -1 || h.indexOf('amount') !== -1 || h.indexOf('advance') !== -1 || h.indexOf('balance') !== -1) val = '0.00';
      else if (h.indexOf('payment') !== -1 || h.indexOf('mode') !== -1) val = 'Cash';
      rowArr.push(val);
    }
    rowsToAppend.push(rowArr);
    importedPatients.push({
      opNumber: resolvedOp,
      fullName: fullName,
      phone: phone,
      address: addrStr,
      dob: dobStr,
      gender: genderStr,
      doctorConsulted: doctorStr
    });
  }

  if (rowsToAppend.length > 0) {
    var startRow = visitsSheet.getLastRow() + 1;
    visitsSheet.getRange(startRow, 1, rowsToAppend.length, headersLower.length).setValues(rowsToAppend);
  }

  return createJsonResponse({
    status: 'success',
    message: 'Imported ' + rowsToAppend.length + ' patient(s)' + (skippedCount > 0 ? ' (' + skippedCount + ' skipped as duplicates/empty).' : '.'),
    importedCount: rowsToAppend.length,
    skippedCount: skippedCount,
    patients: importedPatients
  });
}

