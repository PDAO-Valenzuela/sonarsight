/**
 * App screenshot already includes a phone frame — render as-is with shadow.
 */
export default function PhoneMockup({
  src,
  alt,
  className = "w-[13.5rem] sm:w-[15.5rem]",
  float = false,
  loading = "lazy",
}) {
  return (
    <figure className={`phone-shell ${float ? "phone-float" : ""} ${className}`}>
      <img src={src} alt={alt} loading={loading} decoding="async" className="phone-shot" />
    </figure>
  );
}
