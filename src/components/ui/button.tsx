import * as React from "react";
import { Slot } from "@radix-ui/react-slot";
import { cva, type VariantProps } from "class-variance-authority";

import { cn } from "@/lib/utils";
import { ArrowLeft, CalendarPlus, Check, ClipboardPlus, Download, Eye, FilePlus, FileText, FolderPlus, Landmark, ListTodo, MapPin, MessageSquarePlus, MoreHorizontal, PackagePlus, Pencil, Plus, PlusCircle, PlusSquare, Printer, RefreshCw, Save, Search, Send, Settings, Trash2, Upload, UserPlus, Wallet, X, XCircle } from "lucide-react";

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
 if(/client|prospect|bénéficiaire|beneficiaire|contact|propriétaire|proprietaire|collaborateur|utilisateur|profil|équipe|equipe/.test(v))return UserPlus;
 if(/parcelle|foncier|terrain|plantation|terre/.test(v))return MapPin;
 if(/tâche|tache|action|indicateur/.test(v))return ListTodo;
 if(/projet/.test(v))return FolderPlus;
 if(/budget|financ|paiement|dépense|depense|décaissement|decaissement|mouvement|écriture|ecriture|trésorerie|tresorerie/.test(v))return Wallet;
 if(/agenda|événement|evenement|réunion|reunion|rendez[- ]vous|planifier|calendrier|plan\b|plan annuel/.test(v))return CalendarPlus;
 if(/mail|message|conversation|discussion/.test(v))return MessageSquarePlus;
 if(/document|fichier|contrat|pièce jointe|piece jointe/.test(v))return FilePlus;
 if(/proposer|proposition|décision|decision|validation|revue|approbation/.test(v))return ClipboardPlus;
 if(/offre|produit|tarif|catalogue/.test(v))return PackagePlus;
 if(/taux|source|banque/.test(v))return Landmark;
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
 if(/ajout|créer|creer|nouveau|nouvelle/.test(v))return FilePlus;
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
const conciseMobileButtonLabel=(label:string):string=>{
 const v=label.replace(/\s+/g," ").trim();
 const exact:Record<string,string>={
  "Modifier le mot de passe":"Mot de passe",
  "Enregistrer les modifications":"Enregistrer",
  "Enregistrer les changements":"Enregistrer",
  "Enregistrer et continuer":"Continuer",
  "Créer un nouveau client":"Nouveau client",
  "Ajouter un nouveau client":"Nouveau client",
  "Ajouter un nouveau prospect":"Nouveau prospect",
  "Télécharger le document":"Télécharger",
  "Télécharger le contrat":"Télécharger",
  "Consulter le contrat":"Voir contrat",
  "Afficher les détails":"Détails",
  "Voir les détails":"Détails",
  "Retour à la liste":"Retour",
  "Annuler et fermer":"Annuler",
  "Confirmer la suppression":"Supprimer",
  "Valider et enregistrer":"Valider",
  "Passer à l'étape suivante":"Suivant",
  "Revenir à l'étape précédente":"Précédent",
  "Envoyer une invitation":"Inviter",
  "Créer un compte utilisateur":"Créer compte",
  "Ajouter un utilisateur":"Ajouter",
  "Réinitialiser le mot de passe":"Réinitialiser",
  "Mettre à jour le profil":"Modifier profil",
  "Modifier les informations":"Modifier",
  "Afficher le mot de passe":"Afficher",
  "Masquer le mot de passe":"Masquer",
  "Rechercher un client":"Rechercher",
  "Appliquer les filtres":"Filtrer",
  "Effacer les filtres":"Effacer",
  "Se connecter":"Connexion",
  "Se déconnecter":"Déconnexion",
  "Créer un compte":"Créer compte",
  "Créer une demande":"Nouvelle demande",
  "Soumettre la demande":"Soumettre",
  "Valider la demande":"Valider",
  "Approuver la demande":"Approuver",
  "Refuser la demande":"Refuser",
  "Ajouter une pièce jointe":"Joindre fichier",
  "Téléverser un document":"Téléverser",
  "Choisir un fichier":"Choisir fichier",
  "Importer les données":"Importer",
  "Exporter les données":"Exporter",
  "Actualiser la page":"Actualiser",
  "Afficher plus":"Voir plus",
  "Voir moins":"Réduire",
  "Voir le contrat":"Voir contrat",
  "Mon contrat":"Mon contrat",
  "Modifier le profil":"Modifier",
  "Enregistrer le profil":"Enregistrer",
  "Envoyer le message":"Envoyer",
  "Créer un utilisateur":"Créer utilisateur",
  "Ajouter une dépense":"Ajouter",
  "Ajouter un paiement":"Ajouter",
  "Ajouter une parcelle":"Ajouter",
  "Générer le document":"Générer",
  "Générer le contrat":"Générer",
  "Télécharger le fichier":"Télécharger",
  "Consulter le document":"Consulter",
  "Voir le document":"Voir document",
  "Réessayer l'opération":"Réessayer",
  "Synchroniser maintenant":"Synchroniser",
 };
 if(exact[v])return exact[v];
 const compact=v
  .replace(/^(Ajouter|Créer)\s+(?:un|une|le|la|les|des)\s+(?:nouveau|nouvelle)\s+/i,"$1 ")
  .replace(/^(Ajouter|Créer|Modifier|Supprimer|Consulter|Télécharger|Téléverser|Afficher|Rechercher|Envoyer|Valider|Enregistrer|Annuler|Confirmer|Approuver|Refuser|Générer|Synchroniser)\s+(?:un|une|des|le|la|les|du|de la|de l'|de|à|au|aux)\s+/i,"$1 ")
  .replace(/\s+(dans|sur) AgriCapital 360$/i,"")
  .replace(/\b(nouveau|nouvelle|actuellement|maintenant|veuillez)\b/gi,"")
  .replace(/\s+/g," ")
  .trim();
 if(compact.length<=20)return compact;
 const verb=compact.match(/^(Ajouter|Créer|Modifier|Supprimer|Consulter|Télécharger|Téléverser|Afficher|Rechercher|Envoyer|Valider|Enregistrer|Annuler|Confirmer|Approuver|Refuser|Générer|Synchroniser)\s+(.+)$/i);
 if(verb){
  const subject=verb[2].replace(/\b(le|la|les|un|une|des|du|de|de la|de l')\b/gi,"").replace(/\s+/g," ").trim();
  const candidate=(verb[1]+" "+subject).trim();
  if(candidate.length<=20)return candidate;
  return verb[1];
 }
 return compact.length>20?compact.slice(0,19).trimEnd()+"…":compact;
};
const responsiveButtonChildren=(children:React.ReactNode,compactLabel:string,preserveIcon=false)=>(
 <span className="button-label">
  <span className={preserveIcon?"button-label-full button-label-full--icon":"button-label-full"}>{children}</span>
  <span className="button-label-compact">{compactLabel}</span>
 </span>
);
const replaceGenericPlus=(node:React.ReactNode,Icon:React.ElementType):React.ReactNode=>{
 if(Array.isArray(node))return node.map(child=>replaceGenericPlus(child,Icon));
 if(typeof node==="string"&&/^\s*[+＋]\s*$/.test(node))return React.createElement(Icon,{"aria-hidden":true,className:"h-4 w-4 shrink-0"});
 if(!React.isValidElement(node))return node;
 const iconName=typeof node.type==="function"||typeof node.type==="object"?(node.type as any).displayName||(node.type as any).name:"";
 if(node.type===Plus||node.type===PlusCircle||node.type===PlusSquare||/^Plus(?:Icon|Circle|Square|CircleIcon|SquareIcon)$/.test(iconName))return React.createElement(Icon,node.props as any);
 const childProps=node.props as {children?:React.ReactNode};
 return childProps.children
  ?React.cloneElement(node as React.ReactElement<any>,{},replaceGenericPlus(childProps.children,Icon))
  :node;
};
const Button=React.forwardRef<HTMLButtonElement,ButtonProps>(
 ({className,variant,size,asChild=false,children,...props},ref)=>{
  const Comp=asChild?Slot:"button",label=buttonText(children).replace(/\s+/g," ").trim();
  const accessibleLabel=props["aria-label"]||label||props.title||"Action";
  const Icon=buttonIconFor(label||accessibleLabel);
  const hasExplicitIcon=hasButtonIcon(children);
  const isCombobox=props.role==="combobox";
  const normalizedChildren=hasExplicitIcon?replaceGenericPlus(children,Icon):children;
  return <Comp data-responsive-button="true"
   className={cn(buttonVariants({variant,size,className}))} ref={ref}
   {...(asChild?props:{...props,type:props.type??"button"})}
   aria-label={accessibleLabel} title={props.title||accessibleLabel}>
   {asChild?responsiveButtonChildren(normalizedChildren,conciseMobileButtonLabel(label),hasExplicitIcon):isCombobox?normalizedChildren:<>
    {!hasExplicitIcon&&label&&<Icon aria-hidden="true" className="button-auto-icon h-4 w-4 shrink-0"/>}
    {responsiveButtonChildren(normalizedChildren,conciseMobileButtonLabel(label),hasExplicitIcon)}
   </>}
  </Comp>;
 },
);
Button.displayName = "Button";

export { Button, buttonVariants };
