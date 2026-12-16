// VPN13 config api — v2 (users + passwords)
// کانفیگ‌ها: فایل «VPN13 Server Database» برگه‌ی اول، ستون‌های name, config, enabled
// کاربرها: فایل «Setting» برگه‌ی Users، ستون‌های username, password, enabled, expires, max_devices, devices, last_login, note
// تنظیمات: فایل «Setting» برگه‌ی اول (setting, value):
//   access_code            کد قدیمی (برای نسخه‌های قدیمی اپ)
//   legacy_code_enabled    TRUE/FALSE  ورود با کد قدیمی
//   public_servers         TRUE/FALSE  اگر FALSE باشد لیست سرور فقط با ورود داده می‌شود
const CONFIG_SHEET_ID = '1YGHBKJUmdfJuesHcXZXn7kC8WAM87o2zPcBZExOhPuk';
const SETTINGS_SHEET_ID = '14WNgHcItsBTKaNvTIXuPq8fUY8Ukz8Xseet8GYiQgxA';
const USERS_TAB = 'Users';
const USER_HEADERS = ['username', 'password', 'enabled', 'expires', 'max_devices', 'devices', 'last_login', 'note'];
const TOKEN_DAYS = 30;

function doGet(e) {
  try {
    const p = (e && e.parameter) || {};
    if (!isTrue(setting('public_servers', 'TRUE'))) {
      const who = checkToken(p.token || '');
      if (!who.ok) return json({ version: 1, success: false, auth: false, error: who.reason, servers: [] });
    }
    return json(serverList());
  } catch (err) {
    return json({ version: 1, success: false, error: err.message, servers: [] });
  }
}

function doPost(e) {
  try {
    const body = JSON.parse((e && e.postData && e.postData.contents) || '{}');
    if (body.action === 'login') return json(login(body));
    if (body.action === 'servers') {
      const who = checkToken(String(body.token || ''));
      if (!who.ok) return json({ version: 1, success: false, auth: false, error: who.reason, servers: [] });
      return json(serverList());
    }
    if (body.action === 'check') {
      const who = checkToken(String(body.token || ''));
      return json({ success: true, valid: who.ok, reason: who.reason || '' });
    }
    if (body.action === 'validate') {
      const code = String(body.code || '').trim();
      if (!code || !isTrue(setting('legacy_code_enabled', 'TRUE'))) return json({ success: true, valid: false });
      const saved = setting('access_code', '');
      if (!saved) throw new Error('Access code not configured');
      return json({ success: true, valid: code === saved });
    }
    throw new Error('Invalid action');
  } catch (err) {
    return json({ success: false, valid: false, error: err.message });
  }
}

// ───────── سرورها ─────────
function serverList() {
  const rows = SpreadsheetApp.openById(CONFIG_SHEET_ID).getSheets()[0].getDataRange().getValues();
  const servers = [];
  if (rows.length >= 2) {
    const h = rows[0].map(x => String(x).trim().toLowerCase());
    const ni = h.indexOf('name'), ci = h.indexOf('config'), ei = h.indexOf('enabled'), di = h.indexOf('description');
    if (ni < 0 || ci < 0 || ei < 0) throw new Error('Required columns: name, config, enabled');
    for (let i = 1; i < rows.length; i++) {
      const r = rows[i];
      const name = String(r[ni]).trim(), config = String(r[ci]).trim();
      if (name && config && isTrue(r[ei])) {
        const s = { id: i, name: name, config: config };
        if (di >= 0 && String(r[di]).trim()) s.description = String(r[di]).trim();
        servers.push(s);
      }
    }
  }
  return { version: 1, success: true, count: servers.length, updatedAt: new Date().toISOString(), servers: servers };
}

// ───────── کاربرها ─────────
function login(body) {
  const username = String(body.username || '').trim().toLowerCase();
  const password = String(body.password || '');
  const device = String(body.device || '').trim().slice(0, 64);
  if (!username || !password) return { success: true, valid: false, reason: 'empty' };
  const lock = LockService.getScriptLock(); lock.waitLock(10000);
  try {
    const sh = usersSheet(), rows = sh.getDataRange().getValues();
    for (let i = 1; i < rows.length; i++) {
      const r = rows[i];
      if (String(r[0]).trim().toLowerCase() !== username) continue;
      if (String(r[1]) !== password) return { success: true, valid: false, reason: 'wrong' };
      const st = userState(r);
      if (st) return { success: true, valid: false, reason: st };
      const max = parseInt(r[4], 10) || 0;
      let devices = String(r[5] || '').split(',').map(x => x.trim()).filter(String);
      if (device && devices.indexOf(device) < 0) {
        if (max > 0 && devices.length >= max) return { success: true, valid: false, reason: 'device_limit' };
        devices.push(device);
        sh.getRange(i + 1, 6).setValue(devices.join(','));
      }
      sh.getRange(i + 1, 7).setValue(new Date());
      const exp = Date.now() + TOKEN_DAYS * 86400000;
      return { success: true, valid: true, token: makeToken(username, exp), expiresAt: new Date(exp).toISOString() };
    }
    return { success: true, valid: false, reason: 'wrong' };
  } finally { lock.releaseLock(); }
}

function userState(r) {
  if (!isTrue(r[2])) return 'disabled';
  const ex = r[3];
  if (ex instanceof Date && !isNaN(ex) && ex.getTime() < Date.now()) return 'expired';
  return '';
}

function checkToken(token) {
  const parts = String(token).split('.');
  if (parts.length !== 3) return { ok: false, reason: 'no_token' };
  const user = parts[0], exp = parseInt(parts[1], 10);
  if (sign(user + '.' + exp) !== parts[2]) return { ok: false, reason: 'bad_token' };
  if (!exp || exp < Date.now()) return { ok: false, reason: 'token_expired' };
  const rows = usersSheet().getDataRange().getValues();
  for (let i = 1; i < rows.length; i++) {
    if (String(rows[i][0]).trim().toLowerCase() === user) {
      const st = userState(rows[i]);
      return st ? { ok: false, reason: st } : { ok: true, user: user };
    }
  }
  return { ok: false, reason: 'no_user' };
}

function makeToken(user, exp) { return user + '.' + exp + '.' + sign(user + '.' + exp); }

function sign(v) {
  const props = PropertiesService.getScriptProperties();
  let key = props.getProperty('TOKEN_SECRET');
  if (!key) { key = Utilities.getUuid() + Utilities.getUuid(); props.setProperty('TOKEN_SECRET', key); }
  return Utilities.base64EncodeWebSafe(Utilities.computeHmacSha256Signature(v, key)).replace(/=+$/, '');
}

function usersSheet() {
  const ss = SpreadsheetApp.openById(SETTINGS_SHEET_ID);
  let sh = ss.getSheetByName(USERS_TAB);
  if (!sh) {
    sh = ss.insertSheet(USERS_TAB);
    sh.getRange(1, 1, 1, USER_HEADERS.length).setValues([USER_HEADERS]).setFontWeight('bold');
    sh.setFrozenRows(1);
  }
  return sh;
}

// ───────── تنظیمات ─────────
function setting(key, def) {
  const rows = SpreadsheetApp.openById(SETTINGS_SHEET_ID).getSheets()[0].getDataRange().getValues();
  for (let i = 1; i < rows.length; i++) if (String(rows[i][0]).trim() === key) return String(rows[i][1]).trim();
  return def;
}

function isTrue(v) { return v === true || String(v).trim().toUpperCase() === 'TRUE'; }

function json(data) {
  return ContentService.createTextOutput(JSON.stringify(data)).setMimeType(ContentService.MimeType.JSON);
}

// ───────── یک‌بار اجرا: ساخت ۵۰ کاربر و تنظیمات ─────────
// از منوی بالای ویرایشگر setupUsers را انتخاب کن و Run بزن.
function setupUsers() {
  const COUNT = 50;
  const sh = usersSheet();
  if (sh.getLastRow() > 1) throw new Error('Users tab already has users; nothing changed.');
  const abc = 'abcdefghjkmnpqrstuvwxyz23456789';
  const rows = [];
  for (let n = 1; n <= COUNT; n++) {
    let pw = '';
    const bytes = Utilities.computeDigest(Utilities.DigestAlgorithm.SHA_256, Utilities.getUuid());
    for (let k = 0; k < 8; k++) pw += abc.charAt(((bytes[k] % 256) + 256) % 256 % abc.length);
    rows.push(['user' + ('0' + n).slice(-2), pw, true, '', 1, '', '', '']);
  }
  sh.getRange(2, 1, rows.length, 2).setNumberFormat('@');
  sh.getRange(2, 1, rows.length, USER_HEADERS.length).setValues(rows);
  sh.getRange(2, 3, rows.length, 1).insertCheckboxes();
  sh.getRange(2, 4, rows.length, 1).setNumberFormat('yyyy-mm-dd');
  const st = SpreadsheetApp.openById(SETTINGS_SHEET_ID).getSheets()[0];
  const have = st.getDataRange().getValues().map(r => String(r[0]).trim());
  [['legacy_code_enabled', 'TRUE'], ['public_servers', 'TRUE']].forEach(kv => { if (have.indexOf(kv[0]) < 0) st.appendRow(kv); });
  sign('init');
}
