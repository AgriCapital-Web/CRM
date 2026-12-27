import * as React from "react";
import { Slot } from "@radix-ui/react-slot";
import { cva, type VariantProps } from "class-variance-authority";

import { cn } from "@/lib/utils";
import { ArrowLeft, Check, Download, Eye, FileText, MoreHorizontal, Pencil, Plus, Printer, RefreshCw, Save, Search, Send, Settings, Trash2, Upload, X, XCircle } from "lucide-react";

const buttonVariants = cva(
  "inline-flex min-w-0 max-w-full items-center justify-center gap-2 whitespace-normal break-words rounded-md text-sm font-medium leading-tight ring-offset-background transition-all focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring focus-visible:ring-offset-2 disabled:pointer-events-none disabled:opacity-50 [&_svg]:pointer-events-none [&_svg]:size-4 [&_svg]:shrink-0",
  {
    variants: {
      variant: {
        default: "bg-primary text-primary-foreground hover:bg-primary/90 shadow-sm hover:shadow-md",
        destructive: "bg-destructive text-destructive-foreground hover:bg-destructive/90 shadow-sm",
        outline: "border-2 border-primary bg-background text-primary hover:bg-primary hover:text-primary-foreground",
        secondary: "bg-secondary text-secondary-foreground hover:bg-secondary/80 shadow-sm",
        ghost: "hover:bg-primary/10 hover:text-primary",
        link: "text-primary underline-offset-4 hover:underline",
        accent: "bg-accent text-accent-foreground hover:bg-accent/90 shadow-sm",
      },
      size: {
        default: "h-10 px-4 py-2",
        sm: "h-9 rounded-md px-3",
        lg: "h-11 rounded-md px-8",
        icon: "h-10 w-10",
      },
    },
    defaultVariants: {
      variant: "default",
      size: "default",
    },
  },
);

export interface ButtonProps
  extends React.ButtonHTMLAttributes<HTMLButtonElement>,
    VariantProps<typeof buttonVariants> {
  asChild?: boolean;
}

const buttonIconFor = (label: string) => {
 const v=label.toLocaleLowerCase("fr");
 if(/ajout|créer|creer|nouveau|nouvelle/.test(v))return Plus;
 if(/enregistr|sauvegard/.test(v))return Save;
 if(/modifier|éditer|editer|changer/.test(v))return Pencil;
 if(/supprim|effacer|retirer/.test(v))return Trash2;
 if(/actualis|rafraîchir|rafraichir|recharger/.test(v))return RefreshCw;
 if(/recherch|filtrer/.test(v))return Search;
 if(/retour|précédent|precedent/.test(v))return ArrowLeft;
 if(/annuler|fermer|quitter/.test(v))return X;
 if(/valider|confirmer|approuver|activer|terminer/.test(v))return Check;
 if(/rejeter|refuser/.test(v))return XCircle;
 if(/télécharg|telecharg|export/.test(v))return Download;
 if(/import|télévers|televers|joindre|parcourir/.test(v))return Upload;
 if(/voir|afficher|détail|detail|consulter/.test(v))return Eye;
 if(/envoyer|transmettre|publier/.test(v))return Send;
 if(/imprimer/.test(v))return Printer;
 if(/paramètre|parametre|configuration|réglage|reglage/.test(v))return Settings;
 if(/plus|options|menu/.test(v))return MoreHorizontal;
 return FileText;
};
const buttonText=(node:React.ReactNode):string=>{
 if(typeof node==="string"||typeof node==="number")return String(node);
 if(Array.isArray(node))return node.map(buttonText).join(" ");
 if(React.isValidElement(node))return buttonText((node.props as {children?:React.ReactNode}).children);
 return "";
};
const hasButtonIcon=(node:React.ReactNode):boolean=>{
 if(Array.isArray(node))return node.some(hasButtonIcon);
 if(!React.isValidElement(node))return false;
 if(node.type==="svg"||(typeof node.type!=="string"&&node.type!==React.Fragment))return true;
 return hasButtonIcon((node.props as {children?:React.ReactNode}).children);
};
const responsiveButtonChildren=(children:React.ReactNode)=>React.Children.map(children,child=>
 typeof child==="string"||typeof child==="number"?<span className="button-label">{child}</span>:child
);
const Button=React.forwardRef<HTMLButtonElement,ButtonProps>(
 ({className,variant,size,asChild=false,children,...props},ref)=>{
  const Comp=asChild?Slot:"button",label=buttonText(children).replace(/\s+/g," ").trim();
  const Icon=hasButtonIcon(children)||!label?null:buttonIconFor(label);
  const accessibleLabel=props["aria-label"]||label||props.title||"Action";
  return <Comp data-responsive-button="true"
   className={cn(buttonVariants({variant,size,className}))} ref={ref}
   {...(asChild?props:{...props,type:props.type??"button"})}
   aria-label={accessibleLabel} title={props.title||accessibleLabel}>
   {asChild?children:<>
    {Icon&&<Icon aria-hidden="true" className="button-auto-icon h-4 w-4 shrink-0"/>}
    {responsiveButtonChildren(children)}
   </>}
  </Comp>;
 },
);
Button.displayName = "Button";

export { Button, buttonVariants };
