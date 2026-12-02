import { parseDate } from '@internationalized/date';
import { DatePicker } from '@/components/ui/application/date-picker/date-picker';
import { Label } from '@/components/ui/base/input/label';

function toCalendarDate(iso) {
  if (!iso) return null;
  try {
    return parseDate(iso.slice(0, 10));
  } catch {
    return null;
  }
}

function toIso(dateValue) {
  if (!dateValue) return '';
  const y = dateValue.year;
  const m = String(dateValue.month).padStart(2, '0');
  const d = String(dateValue.day).padStart(2, '0');
  return `${y}-${m}-${d}`;
}

/**
 * DatePicker wired to YYYY-MM-DD string state used by SonarSight filters.
 */
export function DateFilterField({ label, value, onChange, size = 'md' }) {
  return (
    <div className="flex flex-col gap-1.5">
      {label ? <Label>{label}</Label> : null}
      <DatePicker
        aria-label={label || 'Date'}
        size={size}
        value={toCalendarDate(value)}
        onChange={(next) => onChange?.(toIso(next))}
        onApply={() => {}}
        onCancel={() => {}}
      />
    </div>
  );
}
