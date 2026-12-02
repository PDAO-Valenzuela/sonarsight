import { useState } from 'react';
import { Lock01 } from '@untitledui/icons';
import { Alert } from '../components/ui/Alert';
import { Button } from '../components/ui/base/buttons/button';

/**
 * Shown to a signed-in account that is not in public.admin_users, or when
 * that membership could not be verified (`verifyFailed`).
 */
export default function AccessDeniedView({ email = '', verifyFailed = false, onRetry, onSignOut }) {
  const [signingOut, setSigningOut] = useState(false);

  const handleSignOut = async () => {
    setSigningOut(true);
    try {
      await onSignOut?.();
    } finally {
      setSigningOut(false);
    }
  };

  return (
    <div className="relative flex min-h-screen items-center justify-center overflow-hidden px-4 py-10">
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
      <main
        className="relative z-10 flex w-full max-w-md flex-col gap-5 rounded-2xl border border-secondary bg-primary/95 p-8 shadow-xl backdrop-blur-sm"
        aria-labelledby="access-denied-title"
      >
        <div className="flex flex-col items-center gap-3 text-center">
          <span className="flex size-12 items-center justify-center rounded-full bg-error-secondary text-fg-error-primary">
            <Lock01 className="size-6" aria-hidden="true" />
          </span>
          <h1 id="access-denied-title" className="m-0 font-display text-xl font-semibold text-primary">
            {verifyFailed ? 'Unable to verify access' : 'Access denied'}
          </h1>
          <p className="m-0 text-sm text-tertiary">
            {verifyFailed
              ? 'Administrator access could not be confirmed. Check your connection and try again.'
              : 'This account is not authorized for the admin console.'}
          </p>
        </div>
        {email && !verifyFailed ? (
          <Alert tone="error">
            Signed in as <strong>{email}</strong>. This account is not on the admin list.
          </Alert>
        ) : null}
        <div className="flex flex-col gap-2">
          {verifyFailed ? (
            <Button color="primary" size="lg" className="w-full" onClick={onRetry}>
              Try again
            </Button>
          ) : null}
          <Button
            color={verifyFailed ? 'secondary' : 'primary'}
            size="lg"
            className="w-full"
            isDisabled={signingOut}
            isLoading={signingOut}
            onClick={handleSignOut}
          >
            Sign out
          </Button>
        </div>
      </main>
    </div>
  );
}
