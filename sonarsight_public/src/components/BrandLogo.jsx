import { IMAGES } from "../config/site.js";

/** White mark from logo.png, set on navy the way it appears in the app. */
export default function BrandLogo({ className = "h-9 w-9" }) {
  return (
    <span
      className={`inline-flex shrink-0 items-center justify-center rounded-xl bg-navy ${className}`}
    >
      <img src={IMAGES.logo} alt="" className="h-[64%] w-[64%] object-contain" />
    </span>
  );
}
