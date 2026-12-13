// Institution-salary redesign protocol. Login and authenticated routes call
// assertProtocol, assertPlatform, assertSessionPlatform, and assertClockSkew.

export const PROTOCOL = '2026-12-06';
export const SKEW_LIMIT_MS = 5 * 60 * 1000;

const PLATFORMS = {
  windows: 'pc',
  macos: 'pc',
  android: 'phone',
  ios: 'phone',
};

export class ProtocolError extends Error {
  constructor(status, message, code) {
    super(message);
    this.status = status;
    this.code = code;
  }
}

export function headerValue(headers, name) {
  if (!headers) return undefined;
  const wanted = name.toLowerCase();
  for (const [key, value] of Object.entries(headers)) {
    if (key.toLowerCase() === wanted) return value;
  }
  return undefined;
}

export function deviceClass(platform) {
  return PLATFORMS[platform] ?? null;
}

/** Compatible clients send the generation header. Older clients are rejected. */
export function assertProtocol(headers) {
  if (headerValue(headers, 'x-ttm-protocol') !== PROTOCOL) {
    throw new ProtocolError(426, '请更新软件后再继续', 'E_PROTOCOL');
  }
}

/**
 * Platform is stored on the session at login and checked again on every
 * write. A later request cannot change it. A custom client can still lie at
 * login; this is not hardware attestation.
 */
export function assertPlatform(headers) {
  const platform = headerValue(headers, 'x-ttm-platform');
  const kind = deviceClass(platform);
  if (!kind) throw new ProtocolError(400, '无法确认设备类别', 'E_DEVICE_CLASS');
  return { platform, deviceClass: kind };
}

export function assertSessionPlatform(session, headers) {
  const claimed = assertPlatform(headers);
  if (!session || claimed.platform !== session.platform || claimed.deviceClass !== session.deviceClass) {
    throw new ProtocolError(401, '登录已失效，请重新登录', 'E_SESSION_DEVICE');
  }
  return claimed;
}

/** New PC login drops other PC sessions. Phone sessions stay. */
export function sessionsAfterLogin(existing, incoming) {
  if (incoming.deviceClass !== 'pc') return [...existing, incoming];
  return [...existing.filter(item => item.deviceClass !== 'pc'), incoming];
}

/**
 * Reject when the absolute difference is greater than 5 minutes.
 * Equal to 5 minutes is allowed. Time zone is not an input.
 */
export function assertClockSkew(clientNow, serverNow) {
  if (!Number.isSafeInteger(clientNow) || !Number.isSafeInteger(serverNow)) {
    throw new ProtocolError(400, '无法核对设备时间', 'E_CLOCK');
  }
  if (Math.abs(clientNow - serverNow) > SKEW_LIMIT_MS) {
    throw new ProtocolError(409, '设备时间与服务器相差超过 5 分钟，请校准后再修改', 'E_CLOCK_SKEW');
  }
}

/** Authenticated writes must echo a recent X-TTM-Server-Now. */
export function assertServerSeen(seen, serverNow) {
  const value = Number(seen);
  if (!Number.isSafeInteger(value) || Math.abs(value - serverNow) > SKEW_LIMIT_MS) {
    throw new ProtocolError(409, '请先与服务器对时后再修改', 'E_CLOCK_STALE');
  }
}

/**
 * Newer field timestamp wins. Equal timestamps: a PC writer beats a phone
 * writer. Two phone writers tie: reject. Two PC writers tie: reject, because
 * only one PC session may write.
 */
export function compareField(left, right) {
  if (!left || !right) throw new ProtocolError(400, '缺少字段修改时间', 'E_FIELD_STAMP');
  if (!Number.isSafeInteger(left.updatedAt) || !Number.isSafeInteger(right.updatedAt)) {
    throw new ProtocolError(400, '缺少字段修改时间', 'E_FIELD_STAMP');
  }
  if (left.deviceClass !== 'pc' && left.deviceClass !== 'phone') {
    throw new ProtocolError(400, '无法确认设备类别', 'E_DEVICE_CLASS');
  }
  if (right.deviceClass !== 'pc' && right.deviceClass !== 'phone') {
    throw new ProtocolError(400, '无法确认设备类别', 'E_DEVICE_CLASS');
  }
  if (left.updatedAt !== right.updatedAt) return left.updatedAt > right.updatedAt ? left : right;
  if (left.deviceClass === 'pc' && right.deviceClass === 'phone') return left;
  if (right.deviceClass === 'pc' && left.deviceClass === 'phone') return right;
  throw new ProtocolError(409, '同一修改时间无法合并，请刷新后再提交', 'E_FIELD_TIE');
}

/** Start and end must be taken from the same winning writer. */
export function mergeTimeRange(left, right) {
  const start = compareField(left.start, right.start);
  const end = compareField(left.end, right.end);
  if (start.writerId !== end.writerId) {
    throw new ProtocolError(409, '开始和结束时间不能拆开合并', 'E_FIELD_GROUP');
  }
  return { start, end };
}
