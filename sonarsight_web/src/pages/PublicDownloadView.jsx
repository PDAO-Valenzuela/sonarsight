import { Download01 } from '@untitledui/icons';
import { Button } from '../components/ui/base/buttons/button';
import { getApkNotes, getApkVersion, getPublicApkUrl } from '../lib/appRelease';

/**
 * Public (no login) download landing for the published APK.
 * Reachable at #/download — fallback if the separate download site is offline.
 */
export default function PublicDownloadView() {
  const publicUrl = getPublicApkUrl();
  const version = getApkVersion();
  const notes = getApkNotes();

  const handleDownload = () => {
    if (!publicUrl) return;
    window.location.assign(publicUrl);
  };

  return (
    <div className="flex min-h-screen flex-col bg-secondary font-body text-primary">
      <header className="border-b border-white/10 bg-primary-solid px-4 py-4 sm:px-6">
        <div className="mx-auto flex max-w-lg items-center gap-3">
          <img src="/logo.png" alt="SonarSight" className="h-9 w-auto object-contain" />
          <div>
            <p className="font-display text-lg font-bold tracking-tight text-white">SonarSight</p>
            <p className="text-xs text-white/60">Valenzuela PDAO</p>
          </div>
        </div>
      </header>

      <main className="mx-auto flex w-full max-w-lg flex-1 flex-col justify-center gap-6 p-4 sm:p-6">
        <div>
          <h1 className="font-display text-display-sm font-semibold text-primary">
            Download the app
          </h1>
          <p className="mt-2 text-md text-tertiary">
            Get the latest SonarSight Android APK for visually impaired users in Valenzuela.
          </p>
        </div>

        <div className="rounded-2xl border border-secondary bg-primary p-6 shadow-xs">
          <div className="flex flex-col gap-4">
            <dl className="grid gap-3 sm:grid-cols-2">
              <div>
                <dt className="text-xs font-semibold uppercase tracking-wide text-tertiary">
                  Version
                </dt>
                <dd className="mt-1 text-sm font-semibold text-primary">{version}</dd>
              </div>
              <div>
                <dt className="text-xs font-semibold uppercase tracking-wide text-tertiary">Host</dt>
                <dd className="mt-1 text-sm font-semibold text-primary">Google Drive</dd>
              </div>
            </dl>
            {notes ? <p className="text-sm text-secondary">{notes}</p> : null}
            <Button
              color="primary"
              size="lg"
              className="w-full"
              iconLeading={Download01}
              onClick={handleDownload}
              isDisabled={!publicUrl}
            >
              Open download folder
            </Button>
            <p className="text-xs text-tertiary">
              {publicUrl
                ? 'Opens the PDAO Google Drive folder. Download the latest APK, then allow installs from this browser if Android asks. Provided by Valenzuela PDAO for SonarSight.'
                : 'The download folder is not set yet. Add VITE_APK_DOWNLOAD_URL in the web environment.'}
            </p>
          </div>
        </div>
      </main>
    </div>
  );
}
