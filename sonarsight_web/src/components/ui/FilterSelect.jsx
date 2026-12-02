import { Select } from '@/components/ui/base/select/select';

/**
 * Compact Select for string filters (category, status, sort, barangay, etc.).
 * items: [{ id, label }]
 */
export function FilterSelect({
  label,
  value,
  onChange,
  items = [],
  placeholder = 'Select',
  size = 'md',
  className,
  isDisabled = false,
}) {
  return (
    <Select
      label={label}
      size={size}
      className={className}
      placeholder={placeholder}
      selectedKey={value || null}
      isDisabled={isDisabled}
      onSelectionChange={(key) => {
        if (key != null) onChange?.(String(key));
      }}
      items={items}
    >
      {(item) => <Select.Item id={item.id}>{item.label}</Select.Item>}
    </Select>
  );
}
