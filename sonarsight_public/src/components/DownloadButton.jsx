import { Download } from "lucide-react";
import { SITE } from "../config/site.js";

const TONES = {
  gold: "bg-gold text-navy hover:bg-[#f0cb78]",
  navy: "bg-navy text-cream hover:bg-[#123056]",
  cream: "bg-cream text-navy hover:bg-white",
};

export default function DownloadButton({
  className = "",
  label = "Download the app",
  tone = "navy",
}) {
  const isPlaceholder = !SITE.apkUrl || SITE.apkUrl === "DOWNLOAD_URL";
  const href = isPlaceholder ? "#download" : SITE.apkUrl;

  return (
    <a
      href={href}
      {...(!isPlaceholder
        ? { target: "_blank", rel: "noopener noreferrer" }
        : {})}
      aria-label={`Download ${SITE.appName} for Android`}
      className={`inline-flex items-center justify-center gap-2.5 rounded-full px-6 py-3.5 text-base font-extrabold tracking-tight shadow-[0_12px_30px_rgba(7,26,56,0.18)] ${TONES[tone] || TONES.gold} ${className}`}
    >
      <Download aria-hidden="true" className="size-5 shrink-0" strokeWidth={2.4} />
      {label}
    </a>
  );
}
