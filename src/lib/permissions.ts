/** Catalogue d’affichage. Les droits effectifs proviennent de role_permissions et user_permission_overrides, calculés par la base. */

import { ROLES, OFFICIAL_ROLE_CODES } from "@/lib/roles";

export interface PermissionDef {
  code: string;
  module: string;
  action: string;
  libelle: string;
}

const build = (module: string, moduleLabel: string, actions: [string, string][]): PermissionDef[] =>
  actions.map(([action, libelle]) => ({ code: `${module}.${action}`, module: moduleLabel, action, libelle }));

const CRUD: [string, string][] = [
  ["view", "Consulter"], ["create", "Créer"], ["update", "Modifier"], ["archive", "Archiver"], ["delete", "Supprimer"], ["restore", "Réactiver"],
];

export const PERMISSION_CATALOG: PermissionDef[] = [
  ...build("dashboard", "Tableau de bord", [["view", "Consulter le tableau de bord"]]),
  ...build("utilisateurs", "Utilisateurs", [...CRUD, ["reset_password", "Réinitialiser le mot de passe"], ["manage_roles", "Modifier les rôles d'un utilisateur"]]),
  ...build("ressources_humaines", "Ressources humaines", [["view", "Consulter les dossiers du personnel"], ["manage_cards", "Gérer les cartes du personnel et les contrats"], ["manage_contracts", "Gérer les types de contrat et leur durée"], ["manage_payroll", "Gérer les éléments RH liés à la paie"]]),
  ...build("roles", "Rôles", [...CRUD, ["manage_permissions", "Gérer les permissions"]]),
  ...build("offres", "Offres", [...CRUD, ["manage_prices", "Gérer les prix et le Paiement Initial"], ["manage_promotions", "Gérer les promotions"]]),
  ...build("promotions", "Promotions", [...CRUD, ["activate", "Activer / désactiver"], ["view_history", "Consulter l'historique"]]),
  ...build("leads", "Leads", [["view", "Consulter"], ["create", "Créer"], ["update", "Modifier"], ["assign", "Affecter"], ["archive", "Archiver"], ["delete", "Supprimer"]]),
  ...build("clients", "Clients", [["view", "Consulter"], ["view_money", "Consulter la monnaie client"], ["create", "Créer"], ["update", "Modifier"], ["update_private_beneficiary", "Modifier une fiche bénéficiaire particulier"], ["archive", "Archiver"], ["delete", "Supprimer"]]),
  ...build("plantations", "Plantations", [["view", "Consulter"], ["create", "Créer"], ["update", "Modifier"], ["archive", "Archiver"], ["delete", "Supprimer"]]),
  ...build("parcelles", "Parcelles", [["view", "Consulter"], ["create", "Créer"], ["update", "Modifier"], ["archive", "Archiver"], ["delete", "Supprimer"]]),
  ...build("proprietaires", "Propriétaires partenaires", [["view", "Consulter"], ["create", "Créer"], ["update", "Modifier"], ["archive", "Archiver"], ["delete", "Supprimer"], ["validate", "Valider les dossiers fonciers"]]),
  ...build("paiements", "Paiements", [["view", "Consulter"], ["create", "Créer"], ["record", "Enregistrer"], ["execute", "Effectuer"], ["update", "Modifier"], ["cancel", "Annuler"], ["validate", "Valider"]]),
  ...build("documents", "Documents", [["view", "Consulter"], ["upload", "Téléverser"], ["validate", "Valider"]]),
  ...build("rapports", "Rapports", [["view_technique", "Voir les rapports techniques"], ["view_financier", "Voir les rapports financiers"], ["export", "Exporter les données"]]),
  ...build("commissions", "Commissions", [["view", "Consulter"], ["validate", "Valider"], ["manage_payouts", "Paramétrer et effectuer les versements"]]),
  ...build("beneficiaires", "Bénéficiaires", [["view", "Consulter"], ["create", "Créer un bénéficiaire"], ["update", "Modifier"]]),
  ...build("portefeuilles", "Portefeuilles", [["view", "Consulter"], ["manage_payouts", "Gérer les versements"]]),
  ...build("messagerie", "Messagerie interne", [["view", "Consulter les conversations"], ["send", "Envoyer des messages"], ["delete", "Supprimer des messages"], ["create_meetings", "Créer des réunions"], ["manage_meetings", "Gérer toutes les réunions"], ["manage_participants", "Inviter et gérer les participants"]]),
  ...build("mail_professionnel", "Mail professionnel", [["view", "Consulter la boîte professionnelle"], ["send", "Envoyer des e-mails"], ["manage_mailboxes", "Connecter et gérer les boîtes e-mail"], ["manage_signatures", "Créer et modifier les signatures"], ["manage_folders", "Gérer les dossiers et classements"]]),
  ...build("tickets", "Support", [["view", "Consulter"], ["create", "Créer"], ["update", "Traiter"]]),
  ...build("parametres", "Paramètres", [["view", "Accéder aux paramètres"], ["manage_geo", "Gérer le référentiel géographique"], ["manage_teams", "Gérer les équipes"], ["manage_users", "Gérer les utilisateurs"], ["manage_system", "Gérer la configuration système"], ["view_audit", "Consulter les journaux d'audit"], ["restore_audit", "Restaurer une version antérieure"]]),
  ...build("finance", "Finance & Comptabilité", [["view", "Consulter"], ["manage", "Gérer"], ["expenses", "Gérer les dépenses"], ["approve_expenses", "Valider les dépenses de son périmètre"], ["payroll", "Gérer les salaires et la paie"], ["associates", "Gérer les mouvements des associés"], ["reports", "Consulter les rapports financiers"]]),

  ...build("marketing", "Marketing", [["view", "Consulter"], ["manage_campaigns", "Gérer les campagnes"], ["manage_content", "Gérer les contenus"], ["manage_brand", "Gérer la marque"], ["manage_events", "Gérer les événements"], ["view_analytics", "Consulter les analyses"], ["manage_lead_sources", "Gérer les sources de prospects"], ["export", "Exporter"]]),
  ...build("investors", "Relations investisseurs", [["view", "Consulter"], ["manage_relations", "Gérer les relations investisseurs"], ["manage_onboarding", "Gérer l'intégration investisseurs"], ["view_portfolio", "Consulter les portefeuilles"], ["manage_reports", "Gérer les rapports"], ["manage_documents", "Gérer les documents"], ["export", "Exporter"]]),
  ...build("foncier", "Développement foncier", [["view", "Consulter"], ["manage", "Gérer"], ["validate_documents", "Valider les documents fonciers"], ["manage_community_relations", "Gérer les relations communautaires"], ["manage_conventions", "Gérer les conventions"], ["view_pipeline", "Consulter le pipeline foncier"], ["export", "Exporter"]]),
  ...build("agronomie", "Agronomie & plantations", [["view", "Consulter"], ["manage", "Gérer"], ["validate_reports", "Valider les rapports"], ["manage_inputs", "Gérer les intrants"], ["manage_itineraries", "Gérer les itinéraires techniques"], ["view_performance", "Consulter les performances"], ["export", "Exporter"]]),
  ...build("nurseries", "Pépinières", [["view", "Consulter"], ["manage", "Gérer"], ["manage_stock", "Gérer les stocks"], ["validate_quality", "Valider la qualité"], ["manage_lots", "Gérer les lots"], ["manage_delivery", "Gérer les livraisons"], ["export", "Exporter"]]),
  ...build("logistique", "Logistique & approvisionnements", [["view", "Consulter"], ["manage", "Gérer"], ["manage_stock", "Gérer les stocks"], ["validate_delivery", "Valider les livraisons"], ["manage_suppliers", "Gérer les fournisseurs"], ["manage_equipment", "Gérer les équipements"], ["export", "Exporter"]]),
  ...build("quality", "Qualité, HSE & durabilité", [["view", "Consulter"], ["manage", "Gérer"], ["validate", "Valider"], ["manage_traceability", "Gérer la traçabilité"], ["manage_incidents", "Gérer les incidents"], ["manage_certifications", "Gérer les certifications"], ["export", "Exporter"]]),
  ...build("juridique", "Juridique & conformité", [["view", "Consulter"], ["manage_contracts", "Gérer les contrats"], ["validate_contracts", "Valider les contrats"], ["manage_compliance", "Gérer la conformité"], ["view_risks", "Consulter les risques"], ["manage_litigation", "Gérer les contentieux"], ["export", "Exporter"]]),
  ...build("digital", "SI, data & digital", [["view", "Consulter"], ["manage_systems", "Gérer les systèmes"], ["manage_integrations", "Gérer les intégrations"], ["manage_data", "Gérer les données"], ["manage_security", "Gérer la sécurité"], ["view_audit", "Consulter les audits"], ["export", "Exporter"]]),
  ...build("industrial", "Agro-industrie", [["view", "Consulter"], ["manage", "Gérer"], ["validate_production", "Valider la production"], ["manage_processes", "Gérer les procédés"], ["manage_maintenance", "Gérer la maintenance"], ["view_performance", "Consulter les performances"], ["export", "Exporter"]]),
  ...build("export", "Export & négoce", [["view", "Consulter"], ["manage_contracts", "Gérer les contrats"], ["manage_orders", "Gérer les commandes"], ["manage_customers", "Gérer les clients B2B"], ["manage_shipping", "Gérer les expéditions"], ["view_market_data", "Consulter les données de marché"], ["export", "Exporter"]]),
  ...build("control", "Contrôle interne & risques", [["view", "Consulter"], ["manage_audit", "Gérer les audits"], ["view_risks", "Consulter les risques"], ["manage_controls", "Gérer les contrôles"], ["review_transactions", "Examiner les transactions"], ["export", "Exporter"]]),
  ...build("finance", "Finance & Comptabilité", [["manage_budget", "Gérer les budgets"], ["manage_accounting", "Gérer la comptabilité"], ["manage_cashflow", "Gérer la trésorerie"], ["prepare_payments", "Préparer les paiements"], ["review_payments", "Contrôler les paiements"], ["view_reports", "Consulter les rapports financiers"]]),
  ...build("hr", "Ressources humaines", [["manage_staff_records", "Gérer les dossiers du personnel"], ["manage_absences", "Gérer les absences"], ["prepare_payroll", "Préparer la paie"], ["manage_onboarding", "Gérer l'intégration RH"]]),
  ...build("stock", "Stocks", [["record_receipts", "Enregistrer les réceptions"], ["record_movements", "Enregistrer les mouvements"], ["manage_inventory", "Gérer les inventaires"], ["request_replenishment", "Demander le réapprovisionnement"]]),
  ...build("plantation", "Exploitation des plantations", [["manage_operations", "Gérer les opérations"], ["manage_teams", "Gérer les équipes"], ["record_harvest", "Enregistrer les récoltes"], ["manage_inputs", "Gérer les intrants"], ["submit_reports", "Soumettre les rapports"]]),
  ...build("nursery_lead", "Encadrement pépinière", [["manage_batches", "Gérer les lots de plants"], ["manage_team", "Gérer l'équipe"], ["record_quality", "Enregistrer les contrôles qualité"]]),
  ...build("harvest", "Récolte & collecte", [["plan_harvest", "Planifier les récoltes"], ["record_weights", "Enregistrer les pesées"], ["manage_collection", "Gérer la collecte"], ["submit_traceability", "Soumettre la traçabilité"]]),
  ...build("training", "Formation producteurs", [["manage_sessions", "Gérer les sessions"], ["record_attendance", "Enregistrer les présences"], ["manage_training_content", "Gérer les contenus de formation"], ["submit_reports", "Soumettre les rapports"]]),
];

export const PERMISSION_CODES = PERMISSION_CATALOG.map((p) => p.code);
export const PERMISSIONS_BY_MODULE = PERMISSION_CATALOG.reduce<Record<string, PermissionDef[]>>((acc, p) => { (acc[p.module] ||= []).push(p); return acc; }, {});
const all = () => [...PERMISSION_CODES];
const only = (...prefixes: string[]) => PERMISSION_CODES.filter((c) => prefixes.some((p) => (p.endsWith(".") ? c.startsWith(p) : c === p)));


// Les permissions effectives sont exclusivement celles stockées dans public.role_permissions.
// Ce fichier ne contient que le catalogue UI des codes autorisés.
