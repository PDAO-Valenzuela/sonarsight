import { PaginationPageMinimalCenter } from '@/components/ui/application/pagination/pagination';

const DEFAULT_PAGE_SIZE = 10;

/**
 * Shared list pagination for Reports, Activity, and Counterfeit tables.
 */
export function ListPagination({
  page,
  totalItems,
  pageSize = DEFAULT_PAGE_SIZE,
  onPageChange,
  itemLabel = 'items',
  className,
}) {
  const totalPages = Math.max(1, Math.ceil(totalItems / pageSize));
  const safePage = Math.min(Math.max(1, page), totalPages);
  const start = totalItems === 0 ? 0 : (safePage - 1) * pageSize + 1;
  const end = Math.min(safePage * pageSize, totalItems);

  if (totalItems === 0) return null;

  return (
    <div className={className}>
      <p className="mb-3 text-sm text-tertiary">
        Showing{' '}
        <span className="font-semibold text-primary">
          {start}–{end}
        </span>{' '}
        of <span className="font-semibold text-primary">{totalItems}</span> {itemLabel}
      </p>
      {totalPages > 1 ? (
        <PaginationPageMinimalCenter
          page={safePage}
          total={totalPages}
          onPageChange={onPageChange}
          className="border-secondary"
        />
      ) : null}
    </div>
  );
}

export { DEFAULT_PAGE_SIZE as PAGE_SIZE };
