import { SITE } from "../config/site.js";
import BrandLogo from "./BrandLogo.jsx";

const LINKS = [
  { href: "#features", label: "Features" },
  { href: "#setup", label: "Setup" },
];

export default function Header() {
  return (
    <header className="sticky top-0 z-50 border-b border-navy/10 bg-[#eef3f8]/80 backdrop-blur-md">
      <nav className="mx-auto flex h-16 w-full max-w-6xl items-center justify-between gap-3 px-4">
        <a href="#top" className="flex min-w-0 items-center gap-2.5">
          <BrandLogo className="h-9 w-9" />
          <span className="min-w-0 truncate text-base font-extrabold tracking-tight text-navy sm:text-lg">
            {SITE.appName}
          </span>
        </a>
        <div className="hidden items-center gap-6 text-sm font-bold text-navy/70 md:flex">
          {LINKS.map((link) => (
            <a key={link.href} href={link.href} className="hover:text-navy">
              {link.label}
            </a>
          ))}
        </div>
        <a
          href={SITE.apkUrl}
          target="_blank"
          rel="noopener noreferrer"
          aria-label={`Download ${SITE.appName} for Android`}
          className="shrink-0 rounded-full bg-navy px-3.5 py-2 text-sm font-extrabold text-white hover:bg-[#123056] sm:px-4"
        >
          Download
        </a>
      </nav>
    </header>
  );
}
