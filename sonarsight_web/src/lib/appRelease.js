/**
 * APK builds are hosted in a Google Drive folder (Supabase Free is capped at 50 MB).
 * Override with Vercel/local env if the Drive folder ever changes.
 */
const DEFAULT_DRIVE_FOLDER_URL = '';

export function getPublicApkUrl() {
  return (import.meta.env.VITE_APK_DOWNLOAD_URL || '').trim() || DEFAULT_DRIVE_FOLDER_URL;
}

export function getApkViewUrl() {
  return (import.meta.env.VITE_APK_VIEW_URL || '').trim() || DEFAULT_DRIVE_FOLDER_URL;
}

export function getApkVersion() {
  return (import.meta.env.VITE_APK_VERSION || '').trim() || '1.0.0';
}

export function getApkNotes() {
  return (
    (import.meta.env.VITE_APK_NOTES || '').trim() ||
    'PDAO Valenzuela pilot build.'
  );
}
