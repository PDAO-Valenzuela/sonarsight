import { type PropsWithChildren, useCallback } from 'react';
import { RouterProvider } from 'react-aria-components';

/**
 * Minimal React Aria router bridge. SonarSight uses in-app view state,
 * not react-router, so navigate/useHref are no-ops for URL routing.
 */
export function RouteProvider({ children }: PropsWithChildren) {
  const navigate = useCallback((href: string) => {
    if (href && href !== '#') {
      window.location.assign(href);
    }
  }, []);

  const useHref = useCallback((href: string) => href, []);

  return (
    <RouterProvider navigate={navigate} useHref={useHref}>
      {children}
    </RouterProvider>
  );
}
