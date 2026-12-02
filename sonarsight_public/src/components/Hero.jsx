import { IMAGES } from "../config/site.js";
import DownloadButton from "./DownloadButton.jsx";
import PhoneMockup from "./PhoneMockup.jsx";

export default function Hero() {
  return (
    <section id="top" className="relative overflow-hidden px-4 py-14 sm:px-6 sm:py-20">
      <div
        aria-hidden="true"
        className="pointer-events-none absolute -top-24 right-[-6rem] size-[28rem] rounded-full bg-cyan/40 blur-3xl"
      />
      <div
        aria-hidden="true"
        className="pointer-events-none absolute bottom-0 left-[-4rem] size-72 rounded-full bg-gold/30 blur-3xl"
      />
      <div className="relative mx-auto grid max-w-6xl items-center gap-12 lg:grid-cols-2">
        <div className="min-w-0">
          <p className="text-sm font-extrabold tracking-wide text-blue uppercase">
            PDAO Valenzuela
          </p>
          <h1 className="mt-3 max-w-xl font-display text-5xl leading-[0.95] font-extrabold tracking-tight text-navy sm:text-6xl">
            The peso, spoken aloud.
          </h1>
          <p className="mt-5 max-w-xl text-lg leading-relaxed font-medium text-slate-600">
            SonarSight is a free Android app for blind and low-vision users.
            Hold the phone over a bill or coin and it speaks the denomination.
            Savings stay on the device.
          </p>
          <div id="download" className="mt-8">
            <DownloadButton tone="navy" label="Download the app" />
            <p className="mt-4 text-sm font-semibold text-slate-500">
              Android 8.0 or newer · Free · No account
            </p>
          </div>
        </div>
        <div className="flex justify-center lg:justify-end">
          <PhoneMockup
            src={IMAGES.mockupHome}
            alt="Home screen with scan, savings, report, and settings. The bottom button is hold to speak."
            loading="eager"
            className="w-48 sm:w-60"
          />
        </div>
      </div>
    </section>
  );
}
