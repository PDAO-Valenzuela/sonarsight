/** Shared admin password rules (settings + reset screens). */
export const MIN_PASSWORD_LENGTH = 12;

/** Common industry symbol set (OWASP-style composition). */
export const PASSWORD_SYMBOL_PATTERN = /[!@#$%^&*()_\-+=[\]{}|\\;:'",.<>/?`~]/;

export const PASSWORD_REQUIREMENTS_HINT =
  `At least ${MIN_PASSWORD_LENGTH} characters, with upper and lower case letters, a number, and a symbol (!@#$%…).`;

/**
 * @param {string} password
 * @returns {{ ok: true } | { ok: false, message: string }}
 */
export function validatePasswordStrength(password) {
  const value = String(password ?? '');
  if (value.length < MIN_PASSWORD_LENGTH) {
    return {
      ok: false,
      message: `Password must contain at least ${MIN_PASSWORD_LENGTH} characters.`,
    };
  }
  if (!/[a-z]/.test(value)) {
    return {
      ok: false,
      message: 'Password must include at least one lowercase letter.',
    };
  }
  if (!/[A-Z]/.test(value)) {
    return {
      ok: false,
      message: 'Password must include at least one uppercase letter.',
    };
  }
  if (!/[0-9]/.test(value)) {
    return {
      ok: false,
      message: 'Password must include at least one number.',
    };
  }
  if (!PASSWORD_SYMBOL_PATTERN.test(value)) {
    return {
      ok: false,
      message:
        'Password must include at least one symbol (!@#$%^&*()_-+=[]{}|;:\'",.<>/?`~).',
    };
  }
  return { ok: true };
}
