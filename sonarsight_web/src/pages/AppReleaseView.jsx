import { useState } from 'react';
import { Copy01, Download01, LinkExternal01 } from '@untitledui/icons';
import AppHeader from '../components/AppHeader';
import { Toast } from '../components/ui/Toast';
import { Button } from '../components/ui/base/buttons/button';
import {
  getApkNotes,
  getApkVersion,
  getApkViewUrl,
  getPublicApkUrl,
} from '../lib/appRelease';

/**
 * Read-only release info for admins.
 * APK hosting is a Google Drive folder (file too large for Supabase Free storage).
 * Replace builds by uploading a new APK into that folder — no admin upload here.
 */
export default function AppReleaseView() {
  const [toast, setToast] = useState(null);
  const [copied, setCopied] = useState(false);

  const publicUrl = getPublicApkUrl();
  const viewUrl = getApkViewUrl();
  const version = getApkVersion();
  const notes = getApkNotes();

  const showToast = (next) => {
    setToast(next);
    window.setTimeout(() => setToast(null), 3500);
  };

  const handleCopyUrl = async () => {
    if (!publicUrl) return;
    try {
      await navigator.clipboard.writeText(publicUrl);
      setCopied(true);
      window.setTimeout(() => setCopied(false), 2000);
      showToast({
        tone: 'success',
        title: 'Link copied',
        description: 'Download folder URL copied.',
      });
    } catch {
      showToast({
        tone: 'error',
        title: 'Copy failed',
        description: 'Select and copy the URL manually.',
      });
    }
  };

  return (
    <>
      <AppHeader />

      <Toast
        open={Boolean(toast)}
        tone={toast?.tone || 'success'}
        title={toast?.title}
        description={toast?.description}
        onClose={() => setToast(null)}
      />

      <div className="mx-auto flex max-w-3xl flex-1 flex-col gap-6 p-4 sm:gap-8 sm:p-6 lg:p-10">
        <header>
          <h2 className="font-display text-display-sm font-semibold text-primary">App Release</h2>
        </header>

        <section className="flex flex-col gap-5 rounded-2xl border border-secondary bg-primary p-4 shadow-xs sm:p-6 lg:p-8">
          <div>
            <h3 className="font-display text-lg font-semibold text-primary">Current build</h3>
          </div>

          <dl className="grid gap-4 sm:grid-cols-2">
            <div>
              <dt className="text-xs font-semibold uppercase tracking-wide text-tertiary">Version</dt>
              <dd className="mt-1 text-sm font-medium text-primary">{version}</dd>
            </div>
            <div>
              <dt className="text-xs font-semibold uppercase tracking-wide text-tertiary">Host</dt>
              <dd className="mt-1 text-sm font-medium text-primary">Google Drive</dd>
            </div>
          </dl>

          {notes ? (
            <div>
              <p className="text-xs font-semibold uppercase tracking-wide text-tertiary">Notes</p>
              <p className="mt-1 text-sm text-secondary">{notes}</p>
            </div>
          ) : null}

          <div className="flex flex-col gap-2">
            <p className="text-xs font-semibold uppercase tracking-wide text-tertiary">
              Google Drive folder
            </p>
            <div className="flex flex-col gap-2 sm:flex-row sm:items-center">
              <code className="min-w-0 flex-1 truncate rounded-lg border border-secondary bg-secondary px-3 py-2 text-xs text-secondary">
                {publicUrl || 'Not set. Add VITE_APK_DOWNLOAD_URL.'}
              </code>
              <div className="flex flex-wrap gap-2">
                <Button
                  color="secondary"
                  size="md"
                  iconLeading={Copy01}
                  onClick={handleCopyUrl}
                >
                  {copied ? 'Copied' : 'Copy link'}
                </Button>
                <Button
                  color="primary"
                  size="md"
                  iconLeading={Download01}
                  href={publicUrl || undefined}
                  isDisabled={!publicUrl}
                  target="_blank"
                  rel="noopener noreferrer"
                >
                  Open folder
                  <span className="sr-only"> (opens in a new tab)</span>
                </Button>
                <Button
                  color="tertiary"
                  size="md"
                  iconLeading={LinkExternal01}
                  href={viewUrl || undefined}
                  isDisabled={!viewUrl}
                  target="_blank"
                  rel="noopener noreferrer"
                >
                  Open in Drive
                  <span className="sr-only"> (opens in a new tab)</span>
                </Button>
              </div>
            </div>
          </div>
        </section>

        <section className="rounded-2xl border border-secondary bg-primary p-4 shadow-xs sm:p-6 lg:p-8">
          <h3 className="font-display text-lg font-semibold text-primary">Replace the APK</h3>
          <ol className="mt-3 list-decimal space-y-2 pl-5 text-sm text-secondary">
            <li>Sign in to the PDAO Google account that owns the download folder.</li>
            <li>Open the folder using the link above.</li>
            <li>Upload or replace <code>app-release.apk</code>.</li>
          </ol>
        </section>
      </div>
    </>
  );
}
