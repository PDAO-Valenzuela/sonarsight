import { useEffect, useRef, useState } from 'react';
import { supabase } from '../lib/supabaseClient';
import { describeError, insertActivityLog } from '../lib/activityLog';
import {
  LS_ATTEMPTS_KEY,
  LS_LOCKED_KEY,
  filterRecentAttempts,
  formatLockMessage,
  recordFailedAttempt,
} from '../lib/loginLockout';
import {
  RESET_SUCCESS_COOLDOWN_MS,
  clearStoredResetCooldown,
  cooldownFromResetError,
  isPasswordResetRateLimited,
  readStoredResetCooldownUntil,
  writeStoredResetCooldownUntil,
} from '../lib/passwordResetCooldown';
import { Alert } from '../components/ui/Alert';
import { Button } from '../components/ui/base/buttons/button';
import { Input } from '../components/ui/base/input/input';

const defaultEmail = '';
const defaultPassword = '';

function getStoredAttempts() {
  try {
    const raw = localStorage.getItem(LS_ATTEMPTS_KEY);
    const arr = raw ? JSON.parse(raw) : [];
    return filterRecentAttempts(arr);
  } catch {
    return [];
  }
}

function saveAttempts(arr) {
  try {
    localStorage.setItem(LS_ATTEMPTS_KEY, JSON.stringify(arr));
  } catch {
    /* ignore */
  }
}

function getLockedUntil() {
  try {
    const val = localStorage.getItem(LS_LOCKED_KEY);
    return val ? parseInt(val, 10) : 0;
  } catch {
    return 0;
  }
}

const AUTH_FAIL_MESSAGE = 'Incorrect email or password.';

const EMAIL_PATTERN = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

function formatResetWaitLabel(secondsLeft) {
  if (secondsLeft >= 3600) {
    const hours = Math.ceil(secondsLeft / 3600);
    return hours === 1 ? '1 hour' : `${hours} hours`;
  }
  if (secondsLeft > 60) {
    const minutes = Math.ceil(secondsLeft / 60);
    return minutes === 1 ? '1 minute' : `${minutes} minutes`;
  }
  return `${secondsLeft}s`;
}

export default function LoginView({ onLoginSuccess, authError = '' }) {
  const [mode, setMode] = useState('login');
  const [email, setEmail] = useState(defaultEmail);
  const [password, setPassword] = useState(defaultPassword);
  const [statusMessage, setStatusMessage] = useState('');
  const [infoMessage, setInfoMessage] = useState('');
  const [successMessage, setSuccessMessage] = useState('');
  const [isSubmitting, setIsSubmitting] = useState(false);
  const [lockedUntil, setLockedUntil] = useState(() => getLockedUntil());
  const lockTimerRef = useRef(null);
  const [resetSending, setResetSending] = useState(false);
  const [resetEmailSentTo, setResetEmailSentTo] = useState('');
  const [resetError, setResetError] = useState('');
  const [resetCooldownUntil, setResetCooldownUntil] = useState(() =>
    readStoredResetCooldownUntil(),
  );
  const [resetSecondsLeft, setResetSecondsLeft] = useState(0);

  useEffect(() => {
    try {
      if (sessionStorage.getItem('sonarsight_idle_logout') === '1') {
        sessionStorage.removeItem('sonarsight_idle_logout');
        setInfoMessage('Signed out due to inactivity.');
      }
      if (sessionStorage.getItem('sonarsight_password_reset') === '1') {
        sessionStorage.removeItem('sonarsight_password_reset');
        setSuccessMessage('Password updated. Sign in to continue.');
      }
    } catch {
      /* ignore */
    }
  }, []);

  const beginResetCooldown = (until, message = '') => {
    const nextUntil = Number(until) || 0;
    setResetCooldownUntil(nextUntil);
    writeStoredResetCooldownUntil(nextUntil);
    if (message) setResetError(message);
  };

  useEffect(() => {
    if (!resetCooldownUntil) return undefined;
    const tick = () => {
      const remaining = Math.ceil((resetCooldownUntil - Date.now()) / 1000);
      if (remaining <= 0) {
        setResetSecondsLeft(0);
        setResetCooldownUntil(0);
        clearStoredResetCooldown();
        setResetError((prev) =>
          /too many reset|wait about an hour|wait \d+ seconds/i.test(prev)
            ? ''
            : prev,
        );
        return;
      }
      setResetSecondsLeft(remaining);
    };
    tick();
    const timer = setInterval(tick, 1000);
    return () => clearInterval(timer);
  }, [resetCooldownUntil]);

  useEffect(() => {
    if (authError) setStatusMessage(authError);
  }, [authError]);

  useEffect(() => {
    const update = () => {
      const lu = getLockedUntil();
      const remaining = lu - Date.now();
      if (remaining > 0) {
        setLockedUntil(lu);
        setStatusMessage(formatLockMessage(lu));
      } else {
        setLockedUntil(0);
        setStatusMessage((prev) =>
          prev.startsWith('Too many failed attempts') ? '' : prev,
        );
        try {
          localStorage.removeItem(LS_LOCKED_KEY);
        } catch {
          /* ignore */
        }
      }
    };
    update();
    lockTimerRef.current = setInterval(update, 1000);
    return () => clearInterval(lockTimerRef.current);
  }, []);

  const isCoolingDown = lockedUntil > Date.now();

  const recordFailedAttemptOnClient = () => {
    const result = recordFailedAttempt(getStoredAttempts());
    saveAttempts(result.attempts);
    if (result.lockedUntil > 0) {
      try {
        localStorage.setItem(LS_LOCKED_KEY, String(result.lockedUntil));
      } catch {
        /* ignore */
      }
      setLockedUntil(result.lockedUntil);
      setStatusMessage(formatLockMessage(result.lockedUntil));
    }
    return result.lockedUntil;
  };

  // Saved through the anon "failed login" policy on activity_logs, which only
  // accepts event_type 'other', no admin_id, and action 'login_failed'.
  const logFailedLogin = (error, lockedUntilTs = 0) => {
    const reason = describeError(error);
    insertActivityLog({
      eventType: 'other',
      adminId: null,
      adminName: 'Sign-in attempt',
      status: 'error',
      action: 'login_failed',
      detail: lockedUntilTs > 0 ? `${reason}. ${formatLockMessage(lockedUntilTs)}` : reason,
      extra: {
        attempted_email: email.trim().toLowerCase(),
        locked: lockedUntilTs > 0,
      },
    }).catch(() => {});
  };

  const clearAttempts = () => {
    try {
      localStorage.removeItem(LS_ATTEMPTS_KEY);
      localStorage.removeItem(LS_LOCKED_KEY);
    } catch {
      /* ignore */
    }
    setLockedUntil(0);
  };

  const handleLogin = async (event) => {
    event.preventDefault();
    if (isCoolingDown) {
      setStatusMessage(formatLockMessage(lockedUntil));
      return;
    }
    setIsSubmitting(true);
    setStatusMessage('');
    const { data, error } = await supabase.auth.signInWithPassword({ email, password });
    if (error) {
      setIsSubmitting(false);
      const isWrongCredentials = error.code === 'invalid_credentials'
        || /invalid login credentials/i.test(error.message || '');
      if (!isWrongCredentials) {
        // Network or server problems are not the admin's fault, so they do not
        // count toward the lockout.
        setStatusMessage(`Sign-in failed: ${describeError(error)}`);
        logFailedLogin(error);
        return;
      }
      const lockedUntilTs = recordFailedAttemptOnClient();
      logFailedLogin(error, lockedUntilTs);
      if (getLockedUntil() <= Date.now()) {
        setStatusMessage(AUTH_FAIL_MESSAGE);
      }
      return;
    }
    // App.jsx checks admin_users for the new session and shows Access Denied
    // for non-admin accounts, so restored sessions get the same check.
    setIsSubmitting(false);
    clearAttempts();
    // Login activity is logged once in App.jsx onAuthStateChange (SIGNED_IN),
    // guarded by hasLoggedSessionRef so token refreshes do not duplicate it.
    onLoginSuccess?.(data.session);
  };

  const switchMode = (nextMode) => {
    setMode(nextMode);
    setResetError('');
    setSuccessMessage('');
  };

  // Wait for Supabase before showing "sent". Optimistic "sent" hid real 429s
  // (especially the built-in 2 emails/hour cap) until a later resend failed.
  const sendResetEmail = async (address, { stayOnSentOnSuccess = false } = {}) => {
    setResetSending(true);
    setResetError('');
    try {
      const { error } = await supabase.auth.resetPasswordForEmail(address, {
        redirectTo: `${window.location.origin}/`,
      });
      if (!error) {
        beginResetCooldown(Date.now() + RESET_SUCCESS_COOLDOWN_MS);
        setResetEmailSentTo(address);
        if (!stayOnSentOnSuccess) setMode('sent');
        return true;
      }
      if (isPasswordResetRateLimited(error)) {
        const { until, message } = cooldownFromResetError(error);
        beginResetCooldown(until, message);
        setMode('forgot');
        return false;
      }
      clearStoredResetCooldown();
      setResetCooldownUntil(0);
      setMode('forgot');
      setResetError('Unable to send the reset email. Try again later.');
      return false;
    } finally {
      setResetSending(false);
    }
  };

  const handleSendReset = async (event) => {
    event.preventDefault();
    const trimmedEmail = email.trim();
    if (resetSending || resetSecondsLeft > 0) return;
    setResetError('');
    if (!EMAIL_PATTERN.test(trimmedEmail)) {
      setResetError('Enter a valid email address.');
      return;
    }
    setResetSending(true);
    const { data: isAdminEmail, error } = await supabase.rpc('is_admin_email', {
      p_email: trimmedEmail,
    });
    if (error) {
      setResetSending(false);
      setResetError('Unable to verify this email. Try again.');
      return;
    }
    if (!isAdminEmail) {
      setResetSending(false);
      setResetError('No admin account is registered with this email address.');
      return;
    }
    await sendResetEmail(trimmedEmail);
  };

  const handleResendReset = async () => {
    if (resetSending || resetSecondsLeft > 0 || !resetEmailSentTo) return;
    await sendResetEmail(resetEmailSentTo, { stayOnSentOnSuccess: true });
  };

  return (
    <div className="relative flex min-h-screen items-center justify-center overflow-hidden px-4 py-10">
      {/* Solid fallback + image so logout never lands on a blank gray body */}
      <div
        className="pointer-events-none absolute inset-0"
        aria-hidden="true"
        style={{
          backgroundColor: '#0A3268',
          backgroundImage: "url('/login-bg.png')",
          backgroundSize: 'cover',
          backgroundPosition: 'center',
          backgroundRepeat: 'no-repeat',
        }}
      />
      <div className="pointer-events-none absolute inset-0 bg-brand-950/25" aria-hidden="true" />
      <div className="relative z-10 flex w-full max-w-md flex-col items-center gap-6">
        <div className="flex flex-col items-center gap-3 text-center">
          <img
            src="/logo.png"
            alt="SonarSight"
            className="h-12 w-auto object-contain drop-shadow-md"
          />
          <h1 className="m-0 font-display text-2xl font-bold tracking-tight text-white drop-shadow-sm">
            SonarSight
          </h1>
        </div>

        <div className="w-full rounded-2xl border border-secondary bg-primary/95 p-8 shadow-xl backdrop-blur-sm">
          {mode === 'sent' ? (
            <div className="flex flex-col gap-4" role="status" aria-live="polite">
              <div className="flex flex-col gap-1">
                <h2 className="m-0 font-display text-lg font-semibold text-primary">Check your email</h2>
                <p className="m-0 text-sm text-tertiary">
                  A reset link was sent to{' '}
                  <strong className="font-semibold text-primary">{resetEmailSentTo}</strong>.
                </p>
              </div>
              <Button
                type="button"
                color="secondary"
                size="lg"
                className="w-full"
                isDisabled={resetSending || resetSecondsLeft > 0}
                isLoading={resetSending}
                onClick={handleResendReset}
              >
                {resetSending
                  ? 'Sending…'
                  : resetSecondsLeft > 0
                    ? `Resend link in ${formatResetWaitLabel(resetSecondsLeft)}`
                    : 'Resend link'}
              </Button>
              {resetError ? <Alert tone="error">{resetError}</Alert> : null}
              <Button type="button" color="link-gray" size="sm" onClick={() => switchMode('login')}>
                Back to sign in
              </Button>
            </div>
          ) : mode === 'forgot' ? (
            <form onSubmit={handleSendReset} className="flex flex-col gap-4" aria-label="Reset admin password" noValidate>
              <div className="flex flex-col gap-1">
                <h2 className="m-0 font-display text-lg font-semibold text-primary">Reset password</h2>
                <p className="m-0 text-sm text-tertiary">
                  Enter the email for your admin account.
                </p>
              </div>
              <Input
                label="Email"
                type="email"
                value={email}
                onChange={(value) => {
                  setEmail(value ?? '');
                  if (resetError) setResetError('');
                }}
                isRequired
                isDisabled={resetSending}
              />
              <Button
                type="submit"
                color="primary"
                size="lg"
                className="w-full"
                isDisabled={resetSending || resetSecondsLeft > 0}
                isLoading={resetSending}
              >
                {resetSending
                  ? 'Sending…'
                  : resetSecondsLeft > 0
                    ? `Try again in ${formatResetWaitLabel(resetSecondsLeft)}`
                    : 'Send reset link'}
              </Button>
              {resetError ? <Alert tone="error">{resetError}</Alert> : null}
              {resetSecondsLeft > 60 ? (
                <p className="m-0 text-xs text-tertiary">
                  Built-in email allows only a few reset messages per hour. The button unlocks when it is safe to try again.
                </p>
              ) : null}
              <Button type="button" color="link-gray" size="sm" onClick={() => switchMode('login')}>
                Back to sign in
              </Button>
            </form>
          ) : (
            <form onSubmit={handleLogin} className="flex flex-col gap-4" aria-label="Admin sign in">
              <Input
                label="Email"
                type="email"
                value={email}
                onChange={setEmail}
                isRequired
                isDisabled={isSubmitting}
              />
              <Input
                label="Password"
                type="password"
                value={password}
                onChange={(value) => setPassword(value ?? '')}
                isRequired
                isDisabled={isSubmitting}
              />
              <div className="-mt-2 flex justify-end">
                <Button
                  type="button"
                  color="link-color"
                  size="sm"
                  isDisabled={isSubmitting}
                  onClick={() => switchMode('forgot')}
                >
                  Forgot password?
                </Button>
              </div>
              <Button
                type="submit"
                color="primary"
                size="lg"
                className="w-full"
                isDisabled={isSubmitting}
                isLoading={isSubmitting}
              >
                {isSubmitting ? 'Signing in…' : 'Sign in'}
              </Button>
              {successMessage ? <Alert tone="success">{successMessage}</Alert> : null}
              {infoMessage ? <Alert tone="warning">{infoMessage}</Alert> : null}
              {statusMessage ? <Alert tone="error">{statusMessage}</Alert> : null}
            </form>
          )}
        </div>
      </div>
    </div>
  );
}

