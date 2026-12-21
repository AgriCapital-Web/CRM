export function getPageCount(totalItems: number, pageSize: number): number {
  const size = Number.isFinite(pageSize) && pageSize > 0 ? Math.floor(pageSize) : 1;
  const total = Number.isFinite(totalItems) ? Math.max(0, Math.floor(totalItems)) : 0;
  return Math.max(1, Math.ceil(total / size));
}

export function paginateItems<T>(items: readonly T[], page: number, pageSize: number): T[] {
  const size = Number.isFinite(pageSize) && pageSize > 0 ? Math.floor(pageSize) : 1;
  const currentPage = Number.isFinite(page) ? Math.max(0, Math.floor(page)) : 0;
  return items.slice(currentPage * size, (currentPage + 1) * size);
}
