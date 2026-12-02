import { MessageTextSquare01 } from '@untitledui/icons';
import { cx } from '@/utils/cx';

/**
 * Shared description card for incident narratives and user feedback reports.
 */
export default function ReportDescriptionBlock({
  title = 'Description',
  text,
  emptyLabel = 'No details provided.',
  icon: Icon = MessageTextSquare01,
  className,
}) {
  const trimmed = (text || '').trim();

  return (
    <div className={cx('rounded-xl border border-secondary bg-secondary p-4', className)}>
      <p className="mb-2 inline-flex items-center gap-2 text-xs font-semibold uppercase tracking-wide text-tertiary">
        <Icon className="size-3.5" aria-hidden="true" />
        {title}
      </p>
      {trimmed ? (
        <p className="italic text-primary">{`\u201C${trimmed}\u201D`}</p>
      ) : (
        <p className="text-sm italic text-tertiary">{emptyLabel}</p>
      )}
    </div>
  );
}
