import { Link } from "react-router-dom";
import { usePermissions } from "@/hooks/usePermissions";

type Props = { active: "commissions" | "portefeuilles" };

export default function CompensationNavigation({ active }: Props) {
  const { can } = usePermissions();
  const items = [
    { id: "commissions" as const, label: "Commissions", href: "/commissions", visible: can("commissions.view") },
    { id: "portefeuilles" as const, label: "Portefeuilles", href: "/portefeuilles", visible: can("portefeuilles.view") },
  ];
  return (
    <nav aria-label="Navigation des rémunérations" className="flex flex-wrap gap-2 border-b pb-3">
      {items.filter((item) => item.visible).map((item) => (
        <Link
          key={item.id}
          to={item.href}
          aria-current={active === item.id ? "page" : undefined}
          className={active === item.id
            ? "rounded-lg bg-primary px-4 py-2 text-sm font-semibold text-primary-foreground"
            : "rounded-lg border px-4 py-2 text-sm font-medium text-muted-foreground transition-colors hover:bg-muted hover:text-foreground"}
        >
          {item.label}
        </Link>
      ))}
    </nav>
  );
}
