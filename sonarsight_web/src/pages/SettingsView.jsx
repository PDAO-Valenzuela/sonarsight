import AppHeader from '../components/AppHeader';
import { Alert } from '../components/ui/Alert';
import { ConfirmDialog } from '../components/ui/ConfirmDialog';
import { Toast } from '../components/ui/Toast';
import { Avatar } from '../components/ui/base/avatar/avatar';
import { Button } from '../components/ui/base/buttons/button';
import { Input } from '../components/ui/base/input/input';

const accountInitials = (name) => {
  if (!name) return 'PD';
  const parts = String(name).trim().split(' ').filter(Boolean);
  if (parts.length === 1) return parts[0].slice(0, 2).toUpperCase();
  return `${parts[0][0]}${parts[parts.length - 1][0]}`.toUpperCase();
};

export default function SettingsView({
  confirmPassword,
  currentPassword,
  newPassword,
  onCancelConfirm,
  onConfirmPasswordChange,
  onCurrentPasswordChange,
  onConfirmSave,
  onDiscard,
  onNewPasswordChange,
  onRequestConfirm,
  onGoToSettings,
  onUsernameChange,
  settingsError,
  showSettingsConfirm,
  showSettingsSaved,
  settingsSavedMessage,
  username,
}) {
  return (
    <>
      <AppHeader />

      <Toast
        open={showSettingsSaved}
        tone="success"
        title="Saved"
        description={settingsSavedMessage || 'Saved.'}
      />

      <div className="mx-auto flex max-w-3xl flex-1 flex-col gap-6 p-4 sm:gap-8 sm:p-6 lg:p-10">
        <header>
          <h2 className="font-display text-display-sm font-semibold text-primary">Profile</h2>
        </header>

        <div className="flex flex-col gap-6 rounded-2xl border border-secondary bg-primary p-4 shadow-xs sm:gap-8 sm:p-6 lg:p-8">
          <div className="flex items-center gap-4">
            <span aria-hidden="true">
              <Avatar size="lg" initials={accountInitials(username)} />
            </span>
            <div>
              <h3 className="font-display text-lg font-semibold text-primary">Account</h3>
            </div>
          </div>

          <form
            className="flex flex-col gap-5"
            onSubmit={(event) => {
              event.preventDefault();
              onRequestConfirm();
            }}
          >
            <Input
              label="Username"
              id="username"
              value={username}
              onChange={onUsernameChange}
              maxLength={60}
              isRequired
            />
            <div>
              <Input
                label="Current Password"
                id="currentPassword"
                type="password"
                value={currentPassword}
                onChange={onCurrentPasswordChange}
                aria-describedby="current-password-hint"
              />
              <p id="current-password-hint" className="mt-1.5 text-xs text-tertiary">
                Required to change password.
              </p>
            </div>
            <div>
              <Input
                label="New Password"
                id="password"
                type="password"
                value={newPassword}
                onChange={onNewPasswordChange}
                aria-describedby="new-password-hint"
              />
              <p id="new-password-hint" className="mt-1.5 text-xs text-tertiary">
                At least 12 characters, with upper and lower case letters, a number, and a symbol (!@#$%…).
              </p>
            </div>
            <Input
              label="Confirm Password"
              id="confirmPassword"
              type="password"
              value={confirmPassword}
              onChange={onConfirmPasswordChange}
            />
            <div className="flex flex-wrap items-center gap-3 pt-2">
              <Button type="submit" color="primary" size="md">
                Update
              </Button>
              <Button type="button" color="secondary" size="md" onClick={onDiscard}>
                Discard Changes
              </Button>
            </div>
          </form>

          {settingsError ? <Alert tone="error">{settingsError}</Alert> : null}
        </div>
      </div>

      <ConfirmDialog
        isOpen={showSettingsConfirm}
        title="Save changes?"
        description={
          newPassword
            ? 'Your password will change on the next sign-in.'
            : 'Save these profile changes?'
        }
        cancelLabel="Cancel"
        confirmLabel="Confirm"
        onCancel={onCancelConfirm}
        onConfirm={onConfirmSave}
      />
    </>
  );
}
