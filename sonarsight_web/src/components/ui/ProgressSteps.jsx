import { Check } from '@untitledui/icons';
import { cx } from '@/utils/cx';

/**
 * FREE approximation of Untitled UI PRO Progress steps.
 * Used for counterfeit case lifecycle ribbon.
 */
export function ProgressSteps({ steps = [], activeIndex = 0, className }) {
  return (
    <ol className={cx('flex w-full flex-wrap items-center justify-center gap-2', className)} aria-label="Progress">
      {steps.map((step, idx) => {
        const done = idx < activeIndex;
        const current = idx === activeIndex;
        const label = typeof step === 'string' ? step : step.label;
        return (
          <li key={label} className="flex items-center gap-2" aria-current={current ? 'step' : undefined}>
            <div
              className={cx(
                'flex items-center gap-2 rounded-full px-3 py-1.5 text-sm font-semibold ring-1 ring-inset transition',
                done && 'bg-brand-primary text-brand-secondary ring-brand-200',
                current && 'bg-brand-solid text-white ring-brand-solid',
                !done && !current && 'bg-primary text-tertiary ring-primary',
              )}
            >
              <span
                className={cx(
                  'flex size-5 items-center justify-center rounded-full text-xs',
                  done && 'bg-brand-solid text-white',
                  current && 'bg-white/20 text-white',
                  !done && !current && 'bg-secondary text-tertiary',
                )}
              >
                {done ? <Check className="size-3" aria-hidden="true" /> : idx + 1}
              </span>
              {done ? <span className="sr-only">Completed: </span> : null}
              {current ? <span className="sr-only">Current: </span> : null}
              <span>{label}</span>
            </div>
            {idx < steps.length - 1 ? (
              <div className={cx('hidden h-px w-6 sm:block', done || current ? 'bg-brand-solid' : 'bg-border-secondary')} />
            ) : null}
          </li>
        );
      })}
    </ol>
  );
}
