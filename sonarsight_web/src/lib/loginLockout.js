export const MAX_ATTEMPTS = 5;
export const SOFT_ATTEMPTS = 3;
export const ATTEMPT_WINDOW_MS = 10 * 60 * 1000;
export const SOFT_LOCK_MS = 30 * 1000;
export const HARD_LOCK_MS = 10 * 60 * 1000;
export const LS_ATTEMPTS_KEY = 'ss_login_attempts';
export const LS_LOCKED_KEY = 'ss_login_locked_until';

export const filterRecentAttempts = (attempts, now = Date.now()) =>
  (Array.isArray(attempts) ? attempts : []).filter(
    (ts) => Number(ts) >= now - ATTEMPT_WINDOW_MS,
  );

export const lockDurationForCount = (attemptCount) => {
  if (attemptCount >= MAX_ATTEMPTS) return HARD_LOCK_MS;
  if (attemptCount >= SOFT_ATTEMPTS) return SOFT_LOCK_MS;
  return 0;
};

export const recordFailedAttempt = (previousAttempts, now = Date.now()) => {
  const attempts = [...filterRecentAttempts(previousAttempts, now), now];
  const lockMs = lockDurationForCount(attempts.length);
  return {
    attempts,
    lockedUntil: lockMs > 0 ? now + lockMs : 0,
    lockMs,
  };
};

export const formatLockMessage = (lockedUntil, now = Date.now()) => {
  const remainingMs = Math.max(0, lockedUntil - now);
  const seconds = Math.ceil(remainingMs / 1000);
  if (seconds >= 60) {
    const minutes = Math.ceil(seconds / 60);
    return `Too many failed attempts. Try again in ${minutes} minute${minutes === 1 ? '' : 's'}.`;
  }
  return `Too many failed attempts. Try again in ${seconds}s.`;
};
