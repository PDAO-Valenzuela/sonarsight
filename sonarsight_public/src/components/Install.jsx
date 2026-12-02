const STEPS = [
  {
    n: "1",
    title: "Download the file",
    body: "Use Download at the top of this page. It opens the official copy. A helper can take this step.",
  },
  {
    n: "2",
    title: "Allow the install",
    body: "Open the file. If Android asks, permit installation from the browser or the Files app.",
  },
  {
    n: "3",
    title: "Allow the camera and microphone",
    body: "The app explains both. The camera identifies the money. The microphone is for hold-to-speak.",
  },
  {
    n: "4",
    title: "Continue without a helper",
    body: "Scanning, savings, and reports can then be done by touch, by voice, or with TalkBack.",
  },
];

export default function Install() {
  return (
    <section id="setup" className="scroll-mt-20 px-4 py-16 sm:px-6 sm:py-24">
      <div className="mx-auto max-w-6xl rounded-[2rem] bg-[#d7e5f4] px-6 py-10 sm:px-10 sm:py-14">
        <h2 className="max-w-xl font-display text-4xl font-extrabold tracking-tight text-navy sm:text-5xl">
          First-time setup
        </h2>
        <p className="mt-3 max-w-2xl text-lg font-medium text-slate-700">
          Download comes from the button above. These steps are only for the
          first time the file is opened on the phone.
        </p>
        <ol className="mt-10 grid gap-6 sm:grid-cols-2">
          {STEPS.map((step) => (
            <li key={step.n} className="rounded-2xl bg-white/75 p-5">
              <span className="text-sm font-extrabold tracking-wide text-blue">
                Step {step.n}
              </span>
              <h3 className="mt-2 text-xl font-extrabold text-navy">{step.title}</h3>
              <p className="mt-2 text-base leading-relaxed font-medium text-slate-600">
                {step.body}
              </p>
            </li>
          ))}
        </ol>
      </div>
    </section>
  );
}
