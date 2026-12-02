import { useEffect, useState } from "react";

const ITEMS = [
  { src: "/images/money/bill-20.jpg", amount: "20", kind: "Bill" },
  { src: "/images/money/coin-1.jpg", amount: "1", kind: "Coin" },
  { src: "/images/money/bill-50.jpg", amount: "50", kind: "Bill" },
  { src: "/images/money/coin-5.jpg", amount: "5", kind: "Coin" },
  { src: "/images/money/bill-100.jpg", amount: "100", kind: "Bill" },
  { src: "/images/money/coin-10.jpg", amount: "10", kind: "Coin" },
  { src: "/images/money/coin-20.jpg", amount: "20", kind: "Coin" },
  { src: "/images/money/bill-500.jpg", amount: "500", kind: "Bill" },
  { src: "/images/money/bill-1000.jpg", amount: "1,000", kind: "Bill" },
];

const PASS_MS = 3600;

const BURST = [
  { mark: "+", x: "-52px", y: "-78px", r: "-22deg", d: "0.95s" },
  { mark: "+", x: "-8px", y: "-104px", r: "10deg", d: "1.02s" },
  { mark: "−", x: "28px", y: "-86px", r: "16deg", d: "1.08s" },
  { mark: "+", x: "58px", y: "-58px", r: "-8deg", d: "0.98s" },
  { mark: "−", x: "-74px", y: "-40px", r: "18deg", d: "1.12s" },
  { mark: "+", x: "78px", y: "-24px", r: "-16deg", d: "1.16s" },
  { mark: "−", x: "6px", y: "-64px", r: "6deg", d: "1.05s" },
  { mark: "+", x: "-28px", y: "-48px", r: "-12deg", d: "1.2s" },
  { mark: "−", x: "44px", y: "-112px", r: "24deg", d: "1.1s" },
];

function SignBurst({ saved }) {
  return (
    <span className="sign-burst" aria-hidden="true">
      {BURST.map((bit, bitIndex) => {
        const mark = saved ? bit.mark : bit.mark === "+" ? "−" : "+";
        return (
          <span
            key={bitIndex}
            className={`sign-bit ${mark === "+" ? "plus" : "minus"}`}
            style={{
              "--x": bit.x,
              "--y": bit.y,
              "--r": bit.r,
              "--d": bit.d,
            }}
          >
            {mark}
          </span>
        );
      })}
    </span>
  );
}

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

export default function DenomLoop() {
  const [index, setIndex] = useState(0);
  const reduce = useReducedMotion();
  const item = ITEMS[index];
  const saved = index % 2 === 0;

  useEffect(() => {
    const timer = setInterval(() => {
      setIndex((current) => (current + 1) % ITEMS.length);
    }, reduce ? 5000 : PASS_MS);
    return () => clearInterval(timer);
  }, [reduce]);

  return (
    <section className="overflow-hidden py-8 sm:py-14" aria-labelledby="money-heading">
      <div className="mx-auto max-w-6xl px-4 sm:px-6">
        <h2
          id="money-heading"
          className="font-display text-3xl font-extrabold tracking-tight text-navy sm:text-4xl"
        >
          Bills and coins it can name
        </h2>
        <p className="mt-3 max-w-2xl text-lg font-medium text-slate-600">
          Newer peso notes and the older series, from 20 to 1,000, plus the
          1, 5, 10, and 20 peso coins. The amount is spoken, then it can be
          saved or marked as an expense.
        </p>
      </div>

      <div className="mx-auto mt-10 flex w-full max-w-6xl flex-col items-center justify-between gap-8 px-4 lg:flex-row lg:px-16">
        <div className="scan-phone shrink-0" aria-hidden="true">
          <div className="scan-notch" />
          <div className="scan-screen">
            <img
              key={item.src}
              src={item.src}
              alt=""
              className={reduce ? "scan-photo" : "scan-photo scan-pass"}
            />
            {reduce ? null : <span className="scan-ring" />}
          </div>
        </div>

        <div
          key={`${item.src}-${saved ? "save" : "spend"}`}
          className={`w-full max-w-sm shrink-0 ${reduce ? "" : "scan-caption"}`}
        >
          <p className="text-sm font-extrabold tracking-[0.16em] text-blue uppercase">
            {item.kind}
          </p>
          <p className="mt-1 font-display text-6xl font-extrabold tracking-tight text-navy sm:text-7xl">
            ₱{item.amount}
          </p>
          <ul className="mt-7 space-y-3">
            <li className={`scan-entry ${saved ? "is-active" : ""}`}>
              {saved && !reduce ? <SignBurst saved /> : null}
              <span className="scan-mark plus" aria-hidden="true">
                +
              </span>
              <span>
                <span className="block font-extrabold text-navy">Saved</span>
                <span className="block text-sm font-medium text-slate-500">
                  Added to the amount kept on the phone
                </span>
              </span>
            </li>
            <li className={`scan-entry ${saved ? "" : "is-active"}`}>
              {saved || reduce ? null : <SignBurst saved={false} />}
              <span className="scan-mark minus" aria-hidden="true">
                −
              </span>
              <span>
                <span className="block font-extrabold text-navy">Expense</span>
                <span className="block text-sm font-medium text-slate-500">
                  Taken out of the amount on the phone
                </span>
              </span>
            </li>
          </ul>
        </div>
      </div>
    </section>
  );
}
