import { UploadCloud02 } from '@untitledui/icons';
import { cx } from '@/utils/cx';

/**
 * FREE approximation of Untitled UI file upload dropzone.
 */
export function FileDropZone({
  accept = 'image/*',
  multiple = true,
  onFiles,
  label = 'Click to upload or drag and drop',
  hint = 'PNG, JPG up to several MB',
  className,
  disabled = false,
}) {
  return (
    <label
      className={cx(
        'flex cursor-pointer flex-col items-center justify-center rounded-xl border border-dashed border-brand bg-brand-primary/40 px-4 py-8 text-center transition hover:bg-brand-primary',
        disabled && 'pointer-events-none opacity-50',
        className,
      )}
      onDragOver={(e) => {
        e.preventDefault();
      }}
      onDrop={(e) => {
        e.preventDefault();
        if (disabled) return;
        onFiles?.(e.dataTransfer.files);
      }}
    >
      <UploadCloud02 className="mb-2 size-6 text-fg-brand-primary" aria-hidden="true" />
      <p className="text-sm font-semibold text-brand-secondary">{label}</p>
      {hint ? <p className="mt-1 text-xs text-tertiary">{hint}</p> : null}
      <input
        type="file"
        accept={accept}
        multiple={multiple}
        className="sr-only"
        aria-label={hint ? `${label}. ${hint}` : label}
        disabled={disabled}
        onChange={(e) => {
          onFiles?.(e.target.files);
          e.target.value = '';
        }}
      />
    </label>
  );
}
