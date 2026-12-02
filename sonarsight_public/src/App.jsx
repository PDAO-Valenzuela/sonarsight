import Header from "./components/Header.jsx";
import Hero from "./components/Hero.jsx";
import DenomLoop from "./components/DenomLoop.jsx";
import FeatureCarousel from "./components/FeatureCarousel.jsx";
import Install from "./components/Install.jsx";
import Footer from "./components/Footer.jsx";
import StickyDownload from "./components/StickyDownload.jsx";

export default function App() {
  return (
    <>
      <a href="#main" className="skip-link">
        Skip to content
      </a>
      <Header />
      <main id="main" tabIndex={-1}>
        <Hero />
        <DenomLoop />
        <FeatureCarousel />
        <Install />
      </main>
      <Footer />
      <StickyDownload />
    </>
  );
}
