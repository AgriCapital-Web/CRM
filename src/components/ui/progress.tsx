import * as React from "react";
import * as ProgressPrimitive from "@radix-ui/react-progress";

import { cn } from "@/lib/utils";

const Progress = React.forwardRef<
  React.ElementRef<typeof ProgressPrimitive.Root>,
  React.ComponentPropsWithoutRef<typeof ProgressPrimitive.Root>
>(({ className, value, ...props }, ref) => {
  const numericValue = Number(value ?? 0);
  const safeValue = Number.isFinite(numericValue) ? Math.max(0, Math.min(100, numericValue)) : 0;
  return (
    <ProgressPrimitive.Root
      ref={ref}
      className={cn("relative h-3 w-full overflow-hidden rounded-full border border-border/60 bg-slate-200 dark:bg-slate-700", className)}
      value={safeValue}
      {...props}
    >
      <ProgressPrimitive.Indicator
        className="h-full w-full flex-1 rounded-full bg-[#00643C] transition-[transform,width] duration-500 ease-out"
        style={{ width: safeValue > 0 ? `${Math.max(2.5, safeValue)}%` : "0%", flex: "none", backgroundColor: "#00643C" }}
      />
    </ProgressPrimitive.Root>
  );
});
Progress.displayName = ProgressPrimitive.Root.displayName;

export { Progress };
