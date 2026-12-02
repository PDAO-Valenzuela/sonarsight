import { Badge } from '@/components/ui/base/badges/badges';
import { formatDenominationLabel, isCoinInstrument } from '../lib/counterfeitIncidents';

const NOTE_COLOR = {
  20: 'orange',
  50: 'error',
  100: 'purple',
  200: 'success',
  500: 'warning',
  1000: 'blue',
};

export default function DenominationBadge({ denomination, instrumentType = 'note', quantity = 1 }) {
  const amount = Number(denomination);
  const base = formatDenominationLabel(amount, instrumentType, { allowUnspecified: true });
  const label = Number(quantity) > 1 ? `${quantity}× ${base}` : base;

  if (isCoinInstrument(amount, instrumentType)) {
    return (
      <Badge type="pill-color" color="orange" size="sm">
        {label}
      </Badge>
    );
  }

  return (
    <Badge type="pill-color" color={NOTE_COLOR[amount] || 'gray'} size="sm">
      {label}
    </Badge>
  );
}

export function DenominationPills({ items = [] }) {
  if (!items.length) return <span className="text-xs text-tertiary">—</span>;
  return (
    <div className="flex flex-wrap gap-1">
      {items.map((item, idx) => (
        <DenominationBadge
          key={`${item.denomination}-${item.instrument_type}-${idx}`}
          denomination={item.denomination}
          instrumentType={item.instrument_type}
          quantity={item.quantity}
        />
      ))}
    </div>
  );
}
