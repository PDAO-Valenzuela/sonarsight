import { cx } from '@/utils/cx';

const tones = {
  brand: 'bg-brand-primary border-brand-200 text-brand-secondary',
  success: 'bg-success-primary border-success-200 text-success-primary',
  warning: 'bg-warning-primary border-warning-200 text-warning-primary',
  error: 'bg-error-primary border-error-200 text-error-primary',
  gray: 'bg-secondary border-secondary text-secondary',
};

/**
 * Free-tier inline alert (Untitled UI PRO alerts are paid).
 */
export function Alert({ tone = 'brand', title, children, className }) {
  return (
    <div
      className={cx('rounded-xl border px-4 py-3', tones[tone] || tones.brand, className)}
      role={tone === 'error' ? 'alert' : 'status'}
    >
      {title ? <p className="text-sm font-semibold">{title}</p> : null}
      {children ? <div className={cx('text-sm', title && 'mt-1')}>{children}</div> : null}
    </div>
  );
}
