/**
 * Turns a Supabase / network error into a short reason a tester can act on,
 * keeping the database error code when there is one.
 */
export function describeError(error) {
  if (!error) return '';
  const message = String(
    typeof error === 'string' ? error : error.message || error.error_description || error,
  ).trim();
  const code = typeof error === 'object' ? String(error.code || '').trim() : '';
  const status = typeof error === 'object' ? Number(error.status) || 0 : 0;

  let reason = message || 'Unknown error';
  if (/failed to fetch|networkerror|network request failed|load failed/i.test(message)) {
    reason = 'Network connection problem. Check the internet connection and try again';
  } else if (/jwt|token.*expired|session.*expired/i.test(message)) {
    reason = 'Session expired. Sign in again';
  } else if (code === '42501' || status === 403 || /permission denied|row-level security/i.test(message)) {
    reason = 'Permission denied by database security rules';
  } else if (
    code === 'PGRST204' || code === 'PGRST202' || code === '42703' || code === '42P01' || code === '42883'
    || /schema cache|does not exist/i.test(message)
  ) {
    reason = 'The database is missing a required table, column, or function';
  } else if (status === 429 || /rate limit|too many requests/i.test(message)) {
    reason = /email rate limit exceeded/i.test(message)
      ? 'Too many emails were sent. Wait about an hour, then try again'
      : /after\s+(\d+)\s+seconds?/i.test(message)
        ? message
        : 'Too many requests. Wait a minute and try again';
  }
  return code ? `${reason} (code ${code})` : reason;
}
