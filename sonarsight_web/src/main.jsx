import React from 'react';
import { createRoot } from 'react-dom/client';
import App from './App.jsx';
import { RouteProvider } from './providers/route-provider';
import { ThemeProvider } from './providers/theme-provider';
import './styles/globals.css';
import './styles/print.css';

createRoot(document.getElementById('root')).render(
  <React.StrictMode>
    <RouteProvider>
      <ThemeProvider defaultTheme="light">
        <App />
      </ThemeProvider>
    </RouteProvider>
  </React.StrictMode>,
);
