import * as React from "react";
import { cn } from "@/lib/utils";
import { useResponsivePageSize } from "@/hooks/useResponsivePageSize";
import ResponsiveTablePagination from "@/components/common/ResponsiveTablePagination";
import { Input } from "@/components/ui/input";
import { Button } from "@/components/ui/button";
import { Download, Search, X } from "lucide-react";

interface TableProps extends React.HTMLAttributes<HTMLTableElement> {
  paginate?: boolean;
  searchable?: boolean;
  exportable?: boolean;
  searchPlaceholder?: string;
  exportFileName?: string;
  toolbarTitle?: string;
  mobileCards?: boolean;
}

function flattenRows(nodes: React.ReactNode): React.ReactNode[] {
  return React.Children.toArray(nodes).flatMap((node) => {
    if (React.isValidElement(node) && node.type === React.Fragment) {
      return flattenRows((node.props as { children?: React.ReactNode }).children);
    }
    return node == null || typeof node === "boolean" ? [] : [node];
  });
}

function nodeText(node: React.ReactNode): string {
  if (node == null || typeof node === "boolean") return "";
  if (typeof node === "string" || typeof node === "number") return String(node);
  if (Array.isArray(node)) return node.map(nodeText).join(" ");
  if (React.isValidElement(node)) {
    return nodeText((node.props as { children?: React.ReactNode }).children);
  }
  return "";
}

function normalizeSearch(value: string): string {
  return value.normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLocaleLowerCase("fr");
}

function csvCell(value: string): string {
  return '"' + value.replace(/"/g, '""') + '"';
}

function rowCells(row: React.ReactNode): string[] {
  if (!React.isValidElement(row)) return [nodeText(row).trim()];
  const children = flattenRows((row.props as { children?: React.ReactNode }).children);
  return children.map((cell) => nodeText(cell).replace(/\s+/g, " ").trim());
}

const Table = React.forwardRef<HTMLTableElement, TableProps>(
  (
    {
      className,
      children,
      paginate = true,
      searchable = true,
      exportable = false,
      searchPlaceholder = "Rechercher dans ce tableau…",
      exportFileName = "agricapital-export",
      toolbarTitle,
      mobileCards = true,
      ...props
    },
    ref,
  ) => {
    const pageSize = useResponsivePageSize();
    // Pagination responsive appliquée uniformément à tous les tableaux du CRM.
    const shouldPaginate = true;
    void paginate;
    const [page, setPage] = React.useState(1);
    const [query, setQuery] = React.useState("");
    const childArray = React.Children.toArray(children);
    const bodyIndex = childArray.findIndex(
      (child) => React.isValidElement(child) && child.type === TableBody,
    );
    const header = childArray.find(
      (child) => React.isValidElement(child) && child.type === TableHeader,
    );
    const body = bodyIndex >= 0 ? childArray[bodyIndex] : null;
    const rows = body && React.isValidElement(body)
      ? flattenRows((body.props as { children?: React.ReactNode }).children)
      : [];
    const filteredRows = React.useMemo(() => {
      const term = normalizeSearch(query.trim());
      if (!term) return rows;
      return rows.filter((row) => normalizeSearch(nodeText(row)).includes(term));
    }, [rows, query]);
    const totalRows = filteredRows.length;
    const totalPages = Math.max(1, Math.ceil(totalRows / pageSize));
    const safePage = Math.min(page, totalPages);
    const visibleRows = shouldPaginate
      ? filteredRows.slice((safePage - 1) * pageSize, safePage * pageSize)
      : filteredRows;

    React.useEffect(() => {
      setPage((current) => Math.min(current, Math.max(1, Math.ceil(totalRows / pageSize))));
    }, [totalRows, pageSize]);

    const headerLabels = header && React.isValidElement(header)
      ? (() => {
          const headerRow = flattenRows((header.props as { children?: React.ReactNode }).children)[0];
          return headerRow ? rowCells(headerRow) : [];
        })()
      : [];
    const cardsEnabled = mobileCards && headerLabels.length > 1;
    const labelRow = (row: React.ReactNode): React.ReactNode => {
      if (!cardsEnabled || !React.isValidElement(row)) return row;
      const cells = flattenRows((row.props as { children?: React.ReactNode }).children);
      if (cells.length !== headerLabels.length) return row;
      return React.cloneElement(row as React.ReactElement<any>, {
        children: cells.map((cell, index) =>
          React.isValidElement(cell) && headerLabels[index]
            ? React.cloneElement(cell as React.ReactElement<any>, { "data-label": headerLabels[index] })
            : cell,
        ),
      });
    };
    const renderedChildren = body && React.isValidElement(body)
      ? childArray.map((child, index) =>
          index === bodyIndex
            ? React.cloneElement(child as React.ReactElement, {
                children: cardsEnabled ? visibleRows.map(labelRow) : visibleRows,
              })
            : child,
        )
      : children;

    const exportCsv = () => {
      const headerRow = header && React.isValidElement(header)
        ? flattenRows((header.props as { children?: React.ReactNode }).children)[0]
        : null;
      const headings = headerRow ? rowCells(headerRow) : [];
      const data = filteredRows.map(rowCells);
      const width = Math.max(headings.length, ...data.map((row) => row.length), 0);
      const csv = [
        headings.length ? headings : Array.from({ length: width }, (_, i) => `Colonne ${i + 1}`),
        ...data,
      ].map((row) => Array.from({ length: width }, (_, i) => csvCell(row[i] || "")).join(";")).join("\r\n");
      const blob = new Blob(["\uFEFF", csv], { type: "text/csv;charset=utf-8;" });
      const url = URL.createObjectURL(blob);
      const anchor = document.createElement("a");
      anchor.href = url;
      anchor.download = `${exportFileName}.csv`;
      anchor.click();
      URL.revokeObjectURL(url);
    };

    return (
      <div className="relative w-full min-w-0">
        {(searchable || exportable) && (
          <div className="mb-3 flex min-w-0 flex-nowrap items-center gap-2">
            {toolbarTitle ? <h3 className="min-w-0 truncate text-sm font-bold text-foreground">{toolbarTitle}</h3> : searchable ? (
              <div className="relative min-w-0 w-full flex-1">
                <Search className="pointer-events-none absolute left-3 top-1/2 h-4 w-4 -translate-y-1/2 text-muted-foreground" />
                <Input
                  value={query}
                  onChange={(event) => {
                    setQuery(event.target.value);
                    setPage(1);
                  }}
                  placeholder={searchPlaceholder}
                  aria-label={searchPlaceholder}
                  className="h-9 pl-9 pr-9"
                />
                {query && (
                  <button
                    type="button"
                    onClick={() => { setQuery(""); setPage(1); }}
                    className="absolute right-2 top-1/2 -translate-y-1/2 rounded p-1 text-muted-foreground hover:text-foreground"
                    aria-label="Effacer la recherche"
                  >
                    <X className="h-4 w-4" />
                  </button>
                )}
              </div>
            ) : !toolbarTitle ? <span /> : null}
            {exportable && (
              <Button type="button" variant="outline" size="sm" className="h-9 w-9 shrink-0 p-0 sm:w-auto sm:px-3" onClick={exportCsv} disabled={filteredRows.length === 0} title="Exporter CSV" aria-label="Exporter CSV">
                <Download className="h-4 w-4 sm:mr-2" />
                <span className="hidden sm:inline">Exporter CSV</span>
              </Button>
            )}
          </div>
        )}
        <div className="relative w-full min-w-0 overflow-x-auto overscroll-x-contain max-sm:overflow-x-visible">
          <table ref={ref} data-cards={cardsEnabled ? "true" : "false"} className={cn("group/tbl w-max min-w-full caption-bottom text-sm max-sm:data-[cards=true]:block max-sm:data-[cards=true]:w-full", className)} {...props}>
            {renderedChildren}
          </table>
        </div>
        {shouldPaginate && (
          <ResponsiveTablePagination
            page={safePage}
            pageSize={pageSize}
            total={totalRows}
            onPageChange={setPage}
          />
        )}
        {searchable && query && totalRows === 0 && (
          <p className="py-6 text-center text-sm text-muted-foreground">Aucun résultat</p>
        )}
      </div>
    );
  },
);
Table.displayName = "Table";

const TableHeader = React.forwardRef<HTMLTableSectionElement, React.HTMLAttributes<HTMLTableSectionElement>>(
  ({ className, ...props }, ref) => <thead ref={ref} className={cn("[&_tr]:border-b max-sm:group-data-[cards=true]/tbl:hidden", className)} {...props} />,
);
TableHeader.displayName = "TableHeader";

const TableBody = React.forwardRef<HTMLTableSectionElement, React.HTMLAttributes<HTMLTableSectionElement>>(
  ({ className, ...props }, ref) => (
    <tbody ref={ref} className={cn("[&_tr:last-child]:border-0 max-sm:group-data-[cards=true]/tbl:block", className)} {...props} />
  ),
);
TableBody.displayName = "TableBody";

const TableFooter = React.forwardRef<HTMLTableSectionElement, React.HTMLAttributes<HTMLTableSectionElement>>(
  ({ className, ...props }, ref) => (
    <tfoot ref={ref} className={cn("border-t bg-muted/50 font-medium [&>tr]:last:border-b-0", className)} {...props} />
  ),
);
TableFooter.displayName = "TableFooter";

const TableRow = React.forwardRef<HTMLTableRowElement, React.HTMLAttributes<HTMLTableRowElement>>(
  ({ className, ...props }, ref) => (
    <tr
      ref={ref}
      className={cn("border-b transition-colors data-[state=selected]:bg-muted hover:bg-muted/50 max-sm:group-data-[cards=true]/tbl:mb-2 max-sm:group-data-[cards=true]/tbl:block max-sm:group-data-[cards=true]/tbl:rounded-lg max-sm:group-data-[cards=true]/tbl:border max-sm:group-data-[cards=true]/tbl:bg-card max-sm:group-data-[cards=true]/tbl:p-2 max-sm:group-data-[cards=true]/tbl:shadow-sm", className)}
      {...props}
    />
  ),
);
TableRow.displayName = "TableRow";

const TableHead = React.forwardRef<HTMLTableCellElement, React.ThHTMLAttributes<HTMLTableCellElement>>(
  ({ className, ...props }, ref) => (
    <th
      ref={ref}
      className={cn(
        "h-9 px-2 py-1.5 text-left align-middle font-medium text-muted-foreground [&:has([role=checkbox])]:pr-0",
        className,
      )}
      {...props}
    />
  ),
);
TableHead.displayName = "TableHead";

const TableCell = React.forwardRef<HTMLTableCellElement, React.TdHTMLAttributes<HTMLTableCellElement>>(
  ({ className, ...props }, ref) => (
    <td ref={ref} className={cn("px-2 py-1.5 align-middle [&:has([role=checkbox])]:pr-0 max-sm:group-data-[cards=true]/tbl:flex max-sm:group-data-[cards=true]/tbl:min-w-0 max-sm:group-data-[cards=true]/tbl:items-start max-sm:group-data-[cards=true]/tbl:justify-between max-sm:group-data-[cards=true]/tbl:gap-3 max-sm:group-data-[cards=true]/tbl:px-1 max-sm:group-data-[cards=true]/tbl:py-1 max-sm:group-data-[cards=true]/tbl:text-right max-sm:group-data-[cards=true]/tbl:before:shrink-0 max-sm:group-data-[cards=true]/tbl:before:max-w-[42%] max-sm:group-data-[cards=true]/tbl:before:text-left max-sm:group-data-[cards=true]/tbl:before:text-xs max-sm:group-data-[cards=true]/tbl:before:font-medium max-sm:group-data-[cards=true]/tbl:before:text-muted-foreground max-sm:group-data-[cards=true]/tbl:before:content-[attr(data-label)]", className)} {...props} />
  ),
);
TableCell.displayName = "TableCell";

const TableCaption = React.forwardRef<HTMLTableCaptionElement, React.HTMLAttributes<HTMLTableCaptionElement>>(
  ({ className, ...props }, ref) => (
    <caption ref={ref} className={cn("mt-4 text-sm text-muted-foreground", className)} {...props} />
  ),
);
TableCaption.displayName = "TableCaption";

export { Table, TableHeader, TableBody, TableFooter, TableHead, TableRow, TableCell, TableCaption };
