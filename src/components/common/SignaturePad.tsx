import { useEffect, useRef, useState } from "react";
import { Button } from "@/components/ui/button";

type SignaturePadProps = {
  onChange: (dataUrl: string | null) => void;
  disabled?: boolean;
  initialValue?: string | null;
};

export default function SignaturePad({ onChange, disabled = false, initialValue = null }: SignaturePadProps) {
  const canvasRef = useRef<HTMLCanvasElement>(null);
  const [signed, setSigned] = useState(Boolean(initialValue));
  useEffect(() => {
    const canvas = canvasRef.current;
    if (!canvas || !initialValue) return;
    const image = new Image();
    image.onload = () => {
      const context = canvas.getContext("2d");
      if (!context) return;
      context.clearRect(0, 0, canvas.width, canvas.height);
      const ratio = Math.min(canvas.width / image.width, canvas.height / image.height);
      const width = image.width * ratio;
      const height = image.height * ratio;
      context.drawImage(image, (canvas.width - width) / 2, (canvas.height - height) / 2, width, height);
      setSigned(true);
    };
    image.src = initialValue;
  }, [initialValue]);


  const point = (event: React.PointerEvent<HTMLCanvasElement>) => {
    const canvas = canvasRef.current!;
    const rect = canvas.getBoundingClientRect();
    return {
      x: (event.clientX - rect.left) * (canvas.width / rect.width),
      y: (event.clientY - rect.top) * (canvas.height / rect.height),
    };
  };
  const start = (event: React.PointerEvent<HTMLCanvasElement>) => {
    if (disabled) return;
    const canvas = canvasRef.current!;
    canvas.setPointerCapture(event.pointerId);
    const ctx = canvas.getContext("2d");
    if (!ctx) return;
    const p = point(event);
    ctx.beginPath();
    ctx.moveTo(p.x, p.y);
    ctx.lineWidth = 3;
    ctx.lineCap = "round";
    ctx.lineJoin = "round";
    ctx.strokeStyle = "#123b26";
    setSigned(true);
  };
  const move = (event: React.PointerEvent<HTMLCanvasElement>) => {
    if (disabled || event.buttons !== 1) return;
    const ctx = canvasRef.current?.getContext("2d");
    if (!ctx) return;
    const p = point(event);
    ctx.lineTo(p.x, p.y);
    ctx.stroke();
  };
  const finish = () => {
    const canvas = canvasRef.current;
    if (!canvas) return;
    const data = canvas.toDataURL("image/png");
    onChange(signed ? data : null);
  };
  const clear = () => {
    const canvas = canvasRef.current;
    if (!canvas) return;
    canvas.getContext("2d")?.clearRect(0, 0, canvas.width, canvas.height);
    setSigned(false);
    onChange(null);
  };

  return <div className="space-y-2">
    <div className="overflow-hidden rounded-md border bg-white">
      <canvas ref={canvasRef} width={900} height={260} aria-label="Zone de signature manuscrite"
        className="block h-36 w-full touch-none cursor-crosshair"
        onPointerDown={start} onPointerMove={move} onPointerUp={finish} onPointerCancel={finish}/>
    </div>
    <div className="flex items-center justify-between gap-2">
      <p className="text-xs text-muted-foreground">{signed ? "Signature manuscrite saisie." : "Signez dans la zone avec votre doigt, votre stylet ou la souris."}</p>
      <Button type="button" size="sm" variant="outline" onClick={clear} disabled={disabled || !signed}>Effacer</Button>
    </div>
  </div>;
}
