import { FilterLines } from '@untitledui/icons';
import { cx } from '@/utils/cx';

/**
 * FREE approximation of Untitled UI PRO Filter bar.
 * Shared layout for Reports / Activity / Counterfeit filters.
 */
export function FilterBar({ title = 'Filters', actions, children, className }) {
  return (
    <div className={cx('rounded-2xl border border-secondary bg-primary p-4 shadow-xs sm:p-5', className)}>
      <div className="mb-4 flex flex-col justify-between gap-3 md:flex-row md:items-center">
        <div className="flex items-center gap-2">
          <FilterLines className="size-4 shrink-0 text-fg-brand-primary" aria-hidden="true" />
          <h3 className="text-sm font-semibold uppercase tracking-widest text-tertiary">{title}</h3>
        </div>
        {actions ? <div className="flex flex-wrap items-center gap-2">{actions}</div> : null}
      </div>
      <div className="grid grid-cols-1 gap-4 sm:grid-cols-2 xl:grid-cols-5">{children}</div>
    </div>
  );
}
