import { useMemo, useState } from "react";
import { Check, ChevronsUpDown } from "lucide-react";
import { Button } from "@/components/ui/button";
import { Command, CommandEmpty, CommandGroup, CommandInput, CommandItem, CommandList } from "@/components/ui/command";
import { Popover, PopoverContent, PopoverTrigger } from "@/components/ui/popover";
import { cn } from "@/lib/utils";
import { countrySearchMatches } from "@/lib/countrySearch";

interface Option { value: string; label: string; flagUrl?: string; searchTerms?: string; }

interface SearchableSelectProps {
  value?: string | null;
  onValueChange: (value: string) => void;
  options: Option[];
  placeholder?: string;
  searchPlaceholder?: string;
  emptyText?: string;
  disabled?: boolean;
  className?: string;
  triggerLabel?: string;
  triggerFlagUrl?: string;
  triggerIconOnly?: boolean;
  contentClassName?: string;
}

export default function SearchableSelect({
  value,
  onValueChange,
  options,
  placeholder = "Sélectionner",
  searchPlaceholder = "Rechercher...",
  emptyText = "Aucun résultat.",
  disabled = false,
  className,
  triggerLabel,
  triggerFlagUrl,
  triggerIconOnly = false,
  contentClassName,
}: SearchableSelectProps) {
  const [open, setOpen] = useState(false);
  const selected = useMemo(() => options.find((option) => option.value === value), [options, value]);

  return (
    <Popover open={open} onOpenChange={setOpen}>
      <PopoverTrigger asChild>
        <Button type="button" variant="outline" role="combobox" aria-expanded={open} disabled={disabled} className={cn("h-9 min-h-9 w-full justify-between font-normal", triggerIconOnly && "justify-center p-0", className)}>
          <span className={cn("flex min-w-0 items-center justify-center gap-2 truncate", triggerLabel && "phone-country-trigger-content")}>{triggerFlagUrl && <img src={triggerFlagUrl} alt="" aria-hidden="true" className="h-4 w-6 shrink-0 rounded-[2px] border object-cover" loading="lazy" />}{!triggerIconOnly && <span className="truncate">{triggerLabel ?? selected?.label ?? placeholder}</span>}</span>
          {!triggerIconOnly ? <ChevronsUpDown className="ml-2 h-4 w-4 shrink-0 opacity-50" /> : null}
        </Button>
      </PopoverTrigger>
      <PopoverContent align="start" className={cn("w-[var(--radix-popover-trigger-width)] max-h-[75vh] overflow-hidden p-0", contentClassName)}>
        <Command className="w-full min-w-0" filter={(value, search) => countrySearchMatches(value, search)}>
          <CommandInput placeholder={searchPlaceholder} />
          <CommandList className="max-h-[min(65vh,420px)] overflow-y-auto overscroll-contain touch-pan-y">
            <CommandEmpty>{emptyText}</CommandEmpty>
            <CommandGroup>
              {options.map((option) => (
                <CommandItem key={option.value} value={`${option.label} ${option.searchTerms ?? ""}`} onSelect={() => { onValueChange(option.value); setOpen(false); }}>
                  <Check className={cn("mr-2 h-4 w-4", value === option.value ? "opacity-100" : "opacity-0")} />
                  <span className="flex min-w-0 items-center gap-2 truncate">{option.flagUrl && <img src={option.flagUrl} alt="" aria-hidden="true" className="h-4 w-6 shrink-0 rounded-[2px] border object-cover" loading="lazy" />}<span className="truncate">{option.label}</span></span>
                </CommandItem>
              ))}
            </CommandGroup>
          </CommandList>
        </Command>
      </PopoverContent>
    </Popover>
  );
}
