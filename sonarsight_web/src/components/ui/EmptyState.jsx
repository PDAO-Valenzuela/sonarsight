import { SearchLg } from '@untitledui/icons';

/**
 * FREE approximation of Untitled UI empty / 404 section for in-app empty states.
 */
export function EmptyState({
  title = 'No records',
  description,
  icon: Icon = SearchLg,
  action,
}) {
  return (
    <div className="flex flex-col items-center justify-center rounded-2xl border border-secondary bg-primary px-6 py-14 text-center shadow-xs">
      <div className="mb-4 flex size-12 items-center justify-center rounded-full bg-secondary text-fg-quaternary">
        <Icon className="size-6" />
      </div>
      <h3 className="font-display text-lg font-semibold text-primary">{title}</h3>
      {description ? <p className="mt-1 max-w-sm text-sm text-tertiary">{description}</p> : null}
      {action ? <div className="mt-5">{action}</div> : null}
    </div>
  );
}
