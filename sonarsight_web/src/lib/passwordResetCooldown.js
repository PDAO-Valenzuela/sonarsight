/**
 * Client cooldown for password-reset emails.
 *
 * Supabase has two common 429s:
 * - Per-address: "after N seconds" (default 60s)
 * - Built-in SMTP project cap: "email rate limit exceeded" (~2/hour)
 */

export const RESET_COOLDOWN_STORAGE_KEY = 'sonarsight_reset_cooldown_until';
export const RESET_SUCCESS_COOLDOWN_MS = 60 * 1000;
export const RESET_HOURLY_LIMIT_COOLDOWN_MS = 60 * 60 * 1000;

export function readStoredResetCooldownUntil(now = Date.now()) {
  try {
    const raw = sessionStorage.getItem(RESET_COOLDOWN_STORAGE_KEY);
    const until = raw ? parseInt(raw, 10) : 0;
    if (!Number.isFinite(until) || until <= now) {
      sessionStorage.removeItem(RESET_COOLDOWN_STORAGE_KEY);
      return 0;
    }
    return until;
  } catch {
    return 0;
  }
}

export function writeStoredResetCooldownUntil(until) {
  try {
    if (!until || until <= Date.now()) {
      sessionStorage.removeItem(RESET_COOLDOWN_STORAGE_KEY);
      return;
    }
    sessionStorage.setItem(RESET_COOLDOWN_STORAGE_KEY, String(until));
  } catch {
    /* ignore */
  }
}

export function clearStoredResetCooldown() {
  try {
    sessionStorage.removeItem(RESET_COOLDOWN_STORAGE_KEY);
  } catch {
    /* ignore */
  }
}

/** True when Supabase blocked another reset email. */
export function isPasswordResetRateLimited(error) {
  if (!error) return false;
  const status = Number(error.status) || 0;
  const code = String(error.code || error.error_code || '').toLowerCase();
  const message = String(error.message || error.error_description || error.msg || '');
  if (status === 429) return true;
  if (code.includes('rate_limit') || code.includes('over_email_send_rate_limit')) {
    return true;
  }
  return /rate limit|too many requests|email rate limit|only request this after/i.test(
    message,
  );
}

/**
 * Remaining wait from Supabase's "after N seconds" message, else null.
 * @returns {number | null} milliseconds
 */
export function parseResetCooldownMsFromError(error) {
  const message = String(error?.message || error?.error_description || error?.msg || '');
  const match = message.match(/after\s+(\d+)\s+seconds?/i);
  if (!match) return null;
  const seconds = parseInt(match[1], 10);
  if (!Number.isFinite(seconds) || seconds <= 0) return null;
  // Small buffer so the next click lands after the server window.
  return (seconds + 2) * 1000;
}

export function isHourlyEmailLimitError(error) {
  const message = String(error?.message || error?.error_description || error?.msg || '');
  return /email rate limit exceeded/i.test(message);
}

/**
 * @returns {{ until: number, message: string }}
 */
export function cooldownFromResetError(error, now = Date.now()) {
  if (isHourlyEmailLimitError(error)) {
    return {
      until: now + RESET_HOURLY_LIMIT_COOLDOWN_MS,
      message:
        'Too many reset emails were sent from this project. Wait about an hour, then try again. (Built-in email allows only a few per hour.)',
    };
  }
  const parsedMs = parseResetCooldownMsFromError(error);
  const waitMs = parsedMs ?? RESET_SUCCESS_COOLDOWN_MS;
  const seconds = Math.max(1, Math.ceil(waitMs / 1000));
  return {
    until: now + waitMs,
    message: `Too many reset requests. Please wait ${seconds} seconds and try again.`,
  };
}
