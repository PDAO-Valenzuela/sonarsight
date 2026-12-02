import { Menu01, Moon01, Sun } from '@untitledui/icons';
import { Button } from '@/components/ui/base/buttons/button';
import { useShell } from '@/providers/shell-provider';
import { useTheme } from '@/providers/theme-provider';

export default function AppHeader() {
  const { isDark, setTheme } = useTheme();
  const { openSidebar, sidebarOpen } = useShell();

  return (
    <>
      <header className="fixed top-0 right-0 left-0 z-30 flex h-14 items-center justify-between gap-3 border-b border-white/10 bg-primary-solid px-4 sm:px-6 lg:pl-60 lg:pr-8">
        <div className="flex min-w-0 items-center gap-2 sm:gap-3">
          <Button
            color="tertiary"
            size="sm"
            className="shrink-0 text-white *:data-icon:text-white/80 hover:bg-white/10 hover:text-white hover:*:data-icon:text-white lg:hidden"
            iconLeading={Menu01}
            onClick={openSidebar}
            aria-label="Open navigation"
            aria-expanded={sidebarOpen}
            aria-controls="app-sidebar"
          />
          <p className="truncate text-sm font-medium text-white/75">
            PDAO Administrative Portal
          </p>
        </div>
        <Button
          color="tertiary"
          size="sm"
          className="text-white *:data-icon:text-white/80 hover:bg-white/10 hover:text-white hover:*:data-icon:text-white"
          aria-label={isDark ? 'Switch to light mode' : 'Switch to dark mode'}
          iconLeading={isDark ? Sun : Moon01}
          onClick={() => setTheme(isDark ? 'light' : 'dark')}
        />
      </header>
      <div className="h-14 shrink-0" aria-hidden="true" />
    </>
  );
}
