import { useEffect, useState } from "react";
import { IMAGES } from "../config/site.js";
import PhoneMockup from "./PhoneMockup.jsx";

const DURATION = 5500;
const EDGE_STEP = 1200;

const SLIDES = [
  {
    id: "scan",
    kicker: "Recognition",
    title: "Identify the bill or coin",
    body: "Hold the phone over the money. SonarSight speaks the denomination, and recognition runs on the device, with or without an internet connection.",
    image: IMAGES.mockupScanner,
    alt: "Scan screen with a 100 peso bill and a 50 peso bill.",
    wash: "bg-[#b7daf6]",
  },
  {
    id: "voice",
    kicker: "Speech",
    title: "Listen, or speak a command",
    body: "The amount is read aloud. Hold the bar at the bottom of the screen to talk. TalkBack is supported, and the app can run in English or Tagalog.",
    image: IMAGES.mockupHome,
    alt: "Home screen with scan, savings, report, and settings. The bottom button is hold to speak.",
    wash: "bg-[#f6d48a]",
  },
  {
    id: "savings",
    kicker: "Wallet",
    title: "A record that stays private",
    body: "Add to savings or take money out. The balance, your name, and the history remain on the phone. They are not uploaded to PDAO.",
    image: IMAGES.mockupSavings,
    alt: "Savings screen showing a balance of 1250 pesos.",
    wash: "bg-[#b7e7c8]",
  },
  {
    id: "report",
    kicker: "PDAO",
    title: "Reach the office from the phone",
    body: "Send feedback about the app, or report money that may be counterfeit. If the phone is offline, the report is kept and sent once a connection returns.",
    wash: "bg-[#d9d0f6]",
  },
];

function useReducedMotion() {
  const [reduce, setReduce] = useState(false);

  useEffect(() => {
    const media = window.matchMedia("(prefers-reduced-motion: reduce)");
    const update = () => setReduce(media.matches);
    update();
    media.addEventListener("change", update);
    return () => media.removeEventListener("change", update);
  }, []);

  return reduce;
}

export default function FeatureCarousel() {
  const [index, setIndex] = useState(0);
  const [dir, setDir] = useState(1);
  const [edge, setEdge] = useState(0);
  const reduce = useReducedMotion();
  const count = SLIDES.length;
  const slide = SLIDES[index];

  function go(delta) {
    if (!delta) return;
    setDir(delta);
    setIndex((current) => (current + delta + count) % count);
  }

  useEffect(() => {
    if (edge) return undefined;
    const timer = setInterval(() => go(1), DURATION);
    return () => clearInterval(timer);
  }, [edge, index, count]);

  useEffect(() => {
    if (!edge) return undefined;
    const timer = setInterval(() => go(edge), EDGE_STEP);
    return () => clearInterval(timer);
  }, [edge, count]);

  return (
    <section
      id="features"
      className="scroll-mt-20 py-16 sm:py-24"
      aria-roledescription="carousel"
      aria-label="SonarSight features"
    >
      <div className="mx-auto max-w-6xl px-4 sm:px-6">
        <h2 className="max-w-xl font-display text-4xl font-extrabold tracking-tight text-navy sm:text-5xl">
          What the app handles
        </h2>
        <p className="mt-3 max-w-2xl text-lg font-medium text-slate-600">
          One card at a time. It keeps moving. The bars on either side step to
          another.
        </p>
      </div>

      <div className="feature-stage">
        <article
          key={slide.id}
          className={`feature-card ${slide.wash} ${reduce ? "" : dir < 0 ? "from-left" : "from-right"}`}
          aria-roledescription="slide"
          aria-label={`${index + 1} of ${count}: ${slide.title}`}
        >
          <div
            className={`grid h-full items-center gap-8 ${slide.image ? "lg:grid-cols-[1.15fr_0.85fr]" : ""}`}
          >
            <div className="min-w-0">
              <p className="text-sm font-extrabold tracking-wide text-blue uppercase">
                {slide.kicker}
              </p>
              <h3 className="mt-3 font-display text-4xl font-extrabold tracking-tight text-navy sm:text-5xl">
                {slide.title}
              </h3>
              <p className="mt-5 max-w-xl text-lg leading-relaxed font-medium text-slate-600">
                {slide.body}
              </p>
            </div>
            {slide.image ? (
              <PhoneMockup
                src={slide.image}
                alt={slide.alt}
                className="mx-auto w-52 sm:w-64"
              />
            ) : (
              <ul className="space-y-3 text-lg font-semibold text-navy">
                <li className="rounded-2xl bg-white/80 px-5 py-4">App feedback</li>
                <li className="rounded-2xl bg-white/80 px-5 py-4">
                  A report of money that may be counterfeit
                </li>
              </ul>
            )}
          </div>
        </article>

        <button
          type="button"
          className="feature-edge feature-edge-left"
          aria-label="Previous feature"
          onMouseEnter={() => {
            setEdge(-1);
            go(-1);
          }}
          onMouseLeave={() => setEdge(0)}
          onClick={() => {
            if (edge === -1) return;
            go(-1);
          }}
        >
          <span aria-hidden="true">‹</span>
        </button>
        <button
          type="button"
          className="feature-edge feature-edge-right"
          aria-label="Next feature"
          onMouseEnter={() => {
            setEdge(1);
            go(1);
          }}
          onMouseLeave={() => setEdge(0)}
          onClick={() => {
            if (edge === 1) return;
            go(1);
          }}
        >
          <span aria-hidden="true">›</span>
        </button>
      </div>

      <div className="feature-progress" aria-hidden="true">
        <span key={slide.id} style={{ animationDuration: `${DURATION}ms` }} />
      </div>

      <div className="mx-auto mt-4 flex max-w-6xl justify-center gap-2 px-4">
        {SLIDES.map((item, slideIndex) => (
          <button
            key={item.id}
            type="button"
            aria-label={item.title}
            aria-current={slideIndex === index ? "true" : undefined}
            className={`h-2.5 rounded-full ${
              slideIndex === index ? "w-8 bg-navy" : "w-2.5 bg-navy/25"
            }`}
            onClick={() => {
              setDir(slideIndex >= index ? 1 : -1);
              setIndex(slideIndex);
            }}
          />
        ))}
      </div>
    </section>
  );
}
