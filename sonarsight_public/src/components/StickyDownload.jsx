import DownloadButton from "./DownloadButton.jsx";

export default function StickyDownload() {
  return (
    <div className="fixed inset-x-0 bottom-0 z-40 border-t border-navy/10 bg-[#eef3f8]/95 p-3 backdrop-blur md:hidden">
      <div className="mx-auto max-w-lg pb-[env(safe-area-inset-bottom)]">
        <DownloadButton label="Download the app" className="w-full" />
      </div>
    </div>
  );
}
