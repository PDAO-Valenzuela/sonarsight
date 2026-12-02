import { useState } from 'react';
import { Lock01 } from '@untitledui/icons';
import { supabase } from '../lib/supabaseClient';
import {
  PASSWORD_REQUIREMENTS_HINT,
  validatePasswordStrength,
} from '../lib/passwordPolicy';
import { Alert } from '../components/ui/Alert';
import { Button } from '../components/ui/base/buttons/button';
import { Input } from '../components/ui/base/input/input';

/**
 * Shown after an admin opens the password reset link from their email.
 * The link signs them in with a short-lived recovery session, which is
 * what allows updateUser() to set the new password here.
 */
export default function ResetPasswordView({ hasSession, onComplete, onCancel }) {
  const [password, setPassword] = useState('');
  const [confirmPassword, setConfirmPassword] = useState('');
  const [errorMessage, setErrorMessage] = useState('');
  const [isSubmitting, setIsSubmitting] = useState(false);

  const handleSubmit = async (event) => {
    event.preventDefault();
    setErrorMessage('');
    const nextPassword = password.trim();
    const strength = validatePasswordStrength(nextPassword);
    if (!strength.ok) {
      setErrorMessage(strength.message);
      return;
    }
    if (nextPassword !== confirmPassword.trim()) {
      setErrorMessage('Confirm password must match the new password.');
      return;
    }
    setIsSubmitting(true);
    const { error } = await supabase.auth.updateUser({ password: nextPassword });
    if (error) {
      setIsSubmitting(false);
      setErrorMessage(error.message || 'Unable to update your password. Please try again.');
      return;
    }
    await onComplete?.();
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
        aria-labelledby="reset-password-title"
      >
        <div className="flex flex-col items-center gap-3 text-center">
          <span className="flex size-12 items-center justify-center rounded-full bg-brand-secondary text-fg-brand-primary">
            <Lock01 className="size-6" aria-hidden="true" />
          </span>
          <h1 id="reset-password-title" className="m-0 font-display text-xl font-semibold text-primary">
            Set a new password
          </h1>
          <p className="m-0 text-sm text-tertiary">
            {hasSession
              ? PASSWORD_REQUIREMENTS_HINT
              : 'This reset link is invalid or has expired.'}
          </p>
        </div>

        {hasSession ? (
          <form onSubmit={handleSubmit} className="flex flex-col gap-4" aria-label="Set a new password">
            <Input
              label="New password"
              type="password"
              value={password}
              onChange={(value) => setPassword(value ?? '')}
              isRequired
              isDisabled={isSubmitting}
              hint={PASSWORD_REQUIREMENTS_HINT}
            />
            <Input
              label="Confirm new password"
              type="password"
              value={confirmPassword}
              onChange={(value) => setConfirmPassword(value ?? '')}
              isRequired
              isDisabled={isSubmitting}
            />
            {errorMessage ? <Alert tone="error">{errorMessage}</Alert> : null}
            <Button
              type="submit"
              color="primary"
              size="lg"
              className="w-full"
              isDisabled={isSubmitting}
              isLoading={isSubmitting}
            >
              {isSubmitting ? 'Saving…' : 'Update password'}
            </Button>
            <Button type="button" color="link-gray" size="sm" isDisabled={isSubmitting} onClick={onCancel}>
              Back to sign in
            </Button>
          </form>
        ) : (
          <div className="flex flex-col gap-3">
            <Alert tone="error">Request a new reset link.</Alert>
            <Button color="primary" size="lg" className="w-full" onClick={onCancel}>
              Back to sign in
            </Button>
          </div>
        )}
      </main>
    </div>
  );
}
