/**
 * SonarSight public download site.
 * apkUrl = Google Drive link for the APK.
 * Replace builds in Drive via File information → Manage versions (same file ID).
 */
export const SITE = {
  appName: "SonarSight",
  version: "1.0.0",
  minAndroid: "Android 8.0+",
  // Google Drive file link (Anyone with the link → Viewer).
  // Use the /view link, not uc?export=download: the direct-download endpoint
  // returns 403 for visitors signed into multiple Google accounts.
  apkUrl:
    "https://drive.google.com/file/d/1Te5rb64rjPvY6ER3GMnFmm9WnLJVIZ5g/view?usp=drive_link",
  institution: "PDAO Valenzuela",
  year: new Date().getFullYear(),
};

export const IMAGES = {
  logo: "/images/logo.png",
  mockupHome: "/images/mockup-home.png",
  mockupScanner: "/images/mockup-scanner.png",
  mockupSavings: "/images/mockup-savings.png",
};
