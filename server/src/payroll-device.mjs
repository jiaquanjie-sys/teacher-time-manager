// 计薪主设备：服务器只登记哪一台设备可以写入账本，不执行规则、不核对金额。
const failure = (message, status = 400) => Object.assign(new Error(message), {status});

export function validDeviceId(value) {
  return typeof value === 'string' && /^[a-zA-Z0-9_-]{16,100}$/.test(value);
}

export function installPayrollDevices(db) {
  db.exec(`CREATE TABLE IF NOT EXISTS payroll_devices(
    user_id TEXT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
    device_id TEXT NOT NULL,
    epoch INTEGER NOT NULL,
    granted_at INTEGER NOT NULL
  )`);
}

export function payrollDeviceRow(db, userId) {
  return db.prepare('SELECT device_id, epoch, granted_at FROM payroll_devices WHERE user_id=?').get(userId) ?? null;
}

export function isPayrollPrimary(db, userId, deviceId) {
  if (!validDeviceId(deviceId)) return false;
  const row = payrollDeviceRow(db, userId);
  return !!row && row.device_id === deviceId;
}

export function claimPayrollDevice(db, userId, deviceId, now) {
  if (!validDeviceId(deviceId)) throw failure('无法确认这台电脑');
  const current = payrollDeviceRow(db, userId);
  if (!current) {
    db.prepare('INSERT INTO payroll_devices(user_id, device_id, epoch, granted_at) VALUES(?,?,?,?)').run(userId, deviceId, 1, now);
    return {deviceId, epoch: 1, primary: true};
  }
  return {deviceId: current.device_id, epoch: current.epoch, primary: current.device_id === deviceId};
}

export function switchPayrollDevice(db, userId, deviceId, cursor, now) {
  if (!validDeviceId(deviceId)) throw failure('无法确认这台电脑');
  const state = db.prepare('SELECT cursor FROM sync_accounts WHERE user_id=?').get(userId);
  if (!state) throw failure('请先完成一次同步', 409);
  if (!Number.isSafeInteger(cursor) || cursor < state.cursor) {
    throw failure('请先同步完整课次后再切换计薪主设备', 409);
  }
  const current = payrollDeviceRow(db, userId);
  const epoch = (current?.epoch ?? 0) + 1;
  db.prepare(`INSERT INTO payroll_devices(user_id, device_id, epoch, granted_at) VALUES(?,?,?,?)
    ON CONFLICT(user_id) DO UPDATE SET device_id=excluded.device_id, epoch=excluded.epoch, granted_at=excluded.granted_at`)
    .run(userId, deviceId, epoch, now);
  return {deviceId, epoch, primary: true};
}
