import { useEffect } from 'react';
import {
  BarChartSquare02,
  ClockRewind,
  HomeLine,
  LogOut01,
  Package,
  Settings01,
  ShieldTick,
  XClose,
} from '@untitledui/icons';
import { Avatar } from '@/components/ui/base/avatar/avatar';
import { Button } from '@/components/ui/base/buttons/button';
import { Badge } from '@/components/ui/base/badges/badges';
import { useBreakpoint } from '@/hooks/use-breakpoint';
import { useShell } from '@/providers/shell-provider';
import { cx } from '@/utils/cx';

const adminInitials = (name) => {
  if (!name) return 'PD';
  const parts = String(name).trim().split(' ').filter(Boolean);
  if (parts.length === 1) return parts[0].slice(0, 2).toUpperCase();
  return `${parts[0][0]}${parts[parts.length - 1][0]}`.toUpperCase();
};

const NAV_SECTIONS = [
  [{ id: 'dashboard', label: 'Dashboard', icon: HomeLine }],
  [
    { id: 'counterfeit', label: 'Counterfeit Reports', icon: ShieldTick },
    { id: 'reports', label: 'Feedback Reports', icon: BarChartSquare02 },
  ],
  [{ id: 'activity', label: 'Activity Logs', icon: ClockRewind }],
  [
    { id: 'release', label: 'App Release', icon: Package },
    { id: 'settings', label: 'Settings', icon: Settings01 },
  ],
];

export default function AppSidebar({
  currentView,
  adminName,
  adminRole,
  unreadReports = 0,
  onNavigate,
  onOpenReports,
  onSignOut,
}) {
  const { sidebarOpen, closeSidebar } = useShell();
  const isDesktop = useBreakpoint('lg');

  useEffect(() => {
    if (isDesktop) closeSidebar();
  }, [isDesktop, closeSidebar]);

  useEffect(() => {
    if (isDesktop || !sidebarOpen) return undefined;
    const previous = document.body.style.overflow;
    document.body.style.overflow = 'hidden';
    return () => {
      document.body.style.overflow = previous;
    };
  }, [isDesktop, sidebarOpen]);

  useEffect(() => {
    if (isDesktop || !sidebarOpen) return undefined;
    const onKeyDown = (event) => {
      if (event.key === 'Escape') closeSidebar();
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [isDesktop, sidebarOpen, closeSidebar]);

  const handleNav = (item) => {
    if (item.id === 'reports') onOpenReports?.();
    else onNavigate?.(item.id);
    if (!isDesktop) closeSidebar();
  };

  return (
    <>
      <div
        className={cx(
          'fixed inset-0 z-40 bg-overlay/70 backdrop-blur-sm transition-opacity duration-200 lg:hidden',
          sidebarOpen ? 'opacity-100' : 'pointer-events-none opacity-0',
        )}
        onClick={closeSidebar}
        aria-hidden={!sidebarOpen}
      />

      <aside
        id="app-sidebar"
        className={cx(
          'fixed left-0 top-0 z-50 flex h-full w-[min(15rem,85vw)] flex-col bg-primary-solid text-white shadow-xl transition-transform duration-200 ease-out lg:w-60 lg:shadow-none',
          sidebarOpen ? 'translate-x-0' : '-translate-x-full',
          'lg:translate-x-0',
        )}
        aria-label="Main navigation"
        aria-hidden={!isDesktop && !sidebarOpen}
      >
        <div className="flex items-center gap-3 px-4 py-5">
          <img src="/logo.png" alt="SonarSight" className="h-8 w-auto object-contain" />
          <div className="min-w-0 flex-1">
            <p className="font-display text-lg font-bold tracking-tight text-white">SonarSight</p>
            <p className="text-xs text-white/60">Valenzuela PDAO</p>
          </div>
          <Button
            color="tertiary"
            size="sm"
            className="shrink-0 text-white *:data-icon:text-white hover:bg-white/10 hover:text-white hover:*:data-icon:text-white lg:hidden"
            iconLeading={XClose}
            onClick={closeSidebar}
            aria-label="Close navigation"
          />
        </div>

        <nav className="flex flex-1 flex-col overflow-y-auto px-2.5 pb-2">
          {NAV_SECTIONS.map((section, sectionIdx) => (
            <div key={section.map((item) => item.id).join('-')}>
              {sectionIdx > 0 ? (
                <div className="my-2 border-t border-white/10" role="separator" />
              ) : null}
              <div className="flex flex-col gap-0.5">
                {section.map((item) => {
                  const active = currentView === item.id;
                  const Icon = item.icon;
                  return (
                    <button
                      key={item.id}
                      type="button"
                      onClick={() => handleNav(item)}
                      aria-current={active ? 'page' : undefined}
                      className={cx(
                        'flex w-full items-center gap-2.5 rounded-md px-2.5 py-2 text-left text-sm font-semibold transition',
                        active
                          ? 'bg-[var(--color-brand-500)] text-white shadow-xs'
                          : 'text-white/70 hover:bg-white/10 hover:text-white',
                      )}
                    >
                      <Icon className="size-5 shrink-0" aria-hidden="true" />
                      <span className="flex-1">{item.label}</span>
                      {item.id === 'reports' && currentView !== 'reports' && unreadReports > 0 ? (
                        <Badge type="pill-color" color="error" size="sm">
                          <span className="sr-only">{unreadReports} unread. </span>
                          <span aria-hidden="true">{unreadReports > 99 ? '99+' : unreadReports}</span>
                        </Badge>
                      ) : null}
                    </button>
                  );
                })}
              </div>
            </div>
          ))}
        </nav>

        <div className="mt-auto space-y-3 border-t border-white/10 p-4">
          <div className="flex items-center gap-3 rounded-xl bg-white/5 p-3">
            <span aria-hidden="true">
              <Avatar size="sm" initials={adminInitials(adminName)} />
            </span>
            <div className="min-w-0">
              <p className="truncate text-sm font-semibold text-white">{adminName}</p>
              <p className="truncate text-xs text-white/50">{adminRole}</p>
            </div>
          </div>
          <Button
            color="primary-destructive"
            size="sm"
            className="w-full"
            iconLeading={LogOut01}
            onClick={onSignOut}
          >
            Sign out
          </Button>
        </div>
      </aside>
    </>
  );
}
