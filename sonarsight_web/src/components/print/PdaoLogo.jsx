export const VALENZUELA_SEAL_SRC = '/report/valenzuela-seal.png';

/**
 * Vector redraw of the PDAO Valenzuela wordmark so it stays sharp in print.
 * Replace with an <img> of the official artwork once a high-resolution file is available.
 */
export default function PdaoLogo({ className = '', title = 'Persons with Disability Affairs Office (PDAO) Valenzuela' }) {
  return (
    <svg
      className={className}
      viewBox="0 0 260 128"
      role="img"
      aria-label={title}
      xmlns="http://www.w3.org/2000/svg"
    >
      <g fontFamily="'Arial Black', Arial, sans-serif" fontWeight="900" fontSize="72">
        <g fill="#1b1b1b" transform="translate(-3 2.5)">
          <text x="14" y="104">P</text>
          <text x="63" y="104">D</text>
          <text x="113" y="104">A</text>
        </g>
        <g stroke="#fff" strokeWidth="2" paintOrder="stroke" strokeLinejoin="round">
          <text x="14" y="104" fill="#1E9B3B">P</text>
          <text x="63" y="104" fill="#1C6FC7">D</text>
          <text x="113" y="104" fill="#EC3324">A</text>
        </g>
      </g>
      <circle cx="198" cy="80" r="22" fill="none" stroke="#1F4E9E" strokeWidth="9" />
      <path d="M 194.2 58.3 A 22 22 0 0 1 216.9 91.4" fill="none" stroke="#8E8E8E" strokeWidth="9" />
      <circle cx="198" cy="80" r="17.4" fill="#fff" />
      <image href={VALENZUELA_SEAL_SRC} x="181.6" y="63.6" width="32.8" height="32.8" />
      <g fill="#1F4E9E" stroke="#1F4E9E" strokeLinecap="round" strokeLinejoin="round">
        <circle cx="233" cy="19" r="9.5" stroke="none" />
        <path d="M180 35 L214 27 L212 52 L237 56 L230 92" fill="none" strokeWidth="9" />
      </g>
      <text
        x="14"
        y="123"
        fontFamily="'Arial Narrow', Arial, sans-serif"
        fontWeight="700"
        fontSize="12.5"
        fill="#15172B"
        textLength="232"
        lengthAdjust="spacingAndGlyphs"
      >
        PERSONS WITH DISABILITY AFFAIRS OFFICE
      </text>
    </svg>
  );
}
