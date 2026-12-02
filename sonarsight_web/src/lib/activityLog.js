import { describeError } from './describeError';
import { supabase } from './supabaseClient';

export { describeError };

const adminCode = (import.meta.env.VITE_PDAO_OFFICE_CODE || 'PDAO-VAL-01').trim();

const DETAIL_MAX_LENGTH = 500;
// A failing load can re-run on every window focus; one error row per cause is enough.
const ERROR_LOG_DEDUPE_MS = 5 * 60 * 1000;

let cachedPublicIp = null;
let publicIpPromise = null;
let cachedActivityLocation = null;
let activityLocationPromise = null;
const recentErrorLogs = new Map();

const resolvePublicIp = async () => {
  if (cachedPublicIp) return cachedPublicIp;
  if (publicIpPromise) return publicIpPromise;

  publicIpPromise = (async () => {
    try {
      const controller = new AbortController();
      const timer = setTimeout(() => controller.abort(), 1500);
      const response = await fetch('https://api.ipify.org?format=json', {
        signal: controller.signal,
      });
      clearTimeout(timer);
      if (!response.ok) throw new Error('ip lookup failed');
      const data = await response.json();
      cachedPublicIp = (data?.ip && String(data.ip).trim()) || '127.0.0.1';
    } catch {
      cachedPublicIp = '127.0.0.1';
    }
    return cachedPublicIp;
  })();

  try {
    return await publicIpPromise;
  } finally {
    publicIpPromise = null;
  }
};

/** Resolve a Philippines place name from the public IP (fallback: Philippines). */
const resolveActivityLocation = async (ipAddress) => {
  if (cachedActivityLocation) return cachedActivityLocation;
  if (activityLocationPromise) return activityLocationPromise;

  activityLocationPromise = (async () => {
    const ip = (ipAddress || '').trim();
    if (!ip || ip === '127.0.0.1' || ip === 'PDAO Console') {
      cachedActivityLocation = 'Philippines';
      return cachedActivityLocation;
    }
    try {
      const controller = new AbortController();
      const timer = setTimeout(() => controller.abort(), 2000);
      const response = await fetch(`https://ipwho.is/${encodeURIComponent(ip)}`, {
        signal: controller.signal,
      });
      clearTimeout(timer);
      if (!response.ok) throw new Error('geo lookup failed');
      const data = await response.json();
      if (data?.success === false) throw new Error(data?.message || 'geo failed');

      const country = String(data?.country || '').trim();
      const region = String(data?.region || data?.region_code || '').trim();
      const city = String(data?.city || '').trim();
      const isPh =
        String(data?.country_code || '').toUpperCase() === 'PH' ||
        /philippines/i.test(country);

      if (isPh) {
        const place = [city, region].filter(Boolean).join(', ');
        cachedActivityLocation = place ? `${place}, Philippines` : 'Philippines';
      } else if (country) {
        const place = [city, region, country].filter(Boolean).join(', ');
        cachedActivityLocation = place || 'Philippines';
      } else {
        cachedActivityLocation = 'Philippines';
      }
    } catch {
      cachedActivityLocation = 'Philippines';
    }
    return cachedActivityLocation;
  })();

  try {
    return await activityLocationPromise;
  } finally {
    activityLocationPromise = null;
  }
};

export const insertActivityLog = async ({
  eventType,
  adminId,
  adminName,
  status,
  action,
  detail,
  extra,
  userReportId,
  counterfeitReportId,
}) => {
  const ipAddress = await resolvePublicIp();
  const location = await resolveActivityLocation(ipAddress);
  const payload = {
    event_type: eventType,
    admin_id: adminId ?? null,
    ip_address: ipAddress,
    metadata: {
      ...(extra || {}),
      admin_name: adminName || 'Admin',
      admin_code: adminCode,
      status: status || 'ok',
      action: action || eventType,
      location,
      ...(detail ? { detail: String(detail).slice(0, DETAIL_MAX_LENGTH) } : {}),
    },
  };
  if (userReportId) payload.user_report_id = userReportId;
  if (counterfeitReportId) payload.counterfeit_report_id = counterfeitReportId;
  const { error } = await supabase.from('activity_logs').insert(payload);
  if (error) {
    console.error('Activity log insert failed:', error.message);
  }
  return { error };
};

/** Records a failed admin operation as an Error row in Activity Logs. */
export const logActivityError = ({
  adminId,
  adminName,
  action,
  error,
  extra,
  counterfeitReportId,
}) => {
  const detail = describeError(error);
  const key = `${adminId || ''}|${action}|${detail}`;
  const lastLoggedAt = recentErrorLogs.get(key) || 0;
  if (Date.now() - lastLoggedAt < ERROR_LOG_DEDUPE_MS) {
    return Promise.resolve({ error: null, skipped: true });
  }
  recentErrorLogs.set(key, Date.now());
  return insertActivityLog({
    eventType: 'admin_action',
    adminId,
    adminName,
    status: 'error',
    action,
    detail,
    extra,
    counterfeitReportId,
  }).catch((err) => ({ error: err }));
};
