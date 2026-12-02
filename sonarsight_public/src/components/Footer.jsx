import { SITE } from "../config/site.js";
import BrandLogo from "./BrandLogo.jsx";

export default function Footer() {
  return (
    <footer className="border-t border-navy/10 pb-24 md:pb-0">
      <div className="mx-auto flex max-w-6xl flex-col gap-4 px-5 py-8 text-sm font-semibold text-navy/70 sm:flex-row sm:items-center sm:justify-between">
        <div className="flex items-center gap-2.5">
          <BrandLogo className="h-8 w-8" />
          <p>
            © {SITE.year} {SITE.appName} · PDAO Valenzuela
          </p>
        </div>
        <p>{SITE.institution}</p>
      </div>
    </footer>
  );
}
