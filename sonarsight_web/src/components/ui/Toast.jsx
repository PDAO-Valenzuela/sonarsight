import { CheckCircle, XClose } from '@untitledui/icons';
import { cx } from '@/utils/cx';

/**
 * Upper-right toast for success/error feedback (settings save, exports, etc.).
 * Prefer this over BadgeGroup for transient action confirmations.
 */
export function Toast({
  open,
  title,
  description,
  tone = 'success',
  onClose,
}) {
  if (!open) return null;

  const tones = {
    success: 'border-success-200 bg-primary text-success-primary',
    error: 'border-error-200 bg-primary text-error-primary',
    brand: 'border-brand-200 bg-primary text-brand-secondary',
  };

  return (
    <div
      className={cx(
        'fixed top-5 right-5 z-[80] flex w-full max-w-sm items-start gap-3 rounded-xl border p-4 shadow-lg',
        tones[tone] || tones.success,
      )}
      role="status"
      aria-live="polite"
    >
      <CheckCircle className="mt-0.5 size-5 shrink-0" aria-hidden="true" />
      <div className="min-w-0 flex-1">
        {title ? <p className="text-sm font-semibold text-primary">{title}</p> : null}
        {description ? <p className="mt-0.5 text-sm text-tertiary">{description}</p> : null}
      </div>
      {onClose ? (
        <button
          type="button"
          className="rounded-md p-1 text-fg-quaternary hover:bg-primary_hover hover:text-secondary"
          onClick={onClose}
          aria-label="Dismiss"
        >
          <XClose className="size-4" />
        </button>
      ) : null}
    </div>
  );
}
