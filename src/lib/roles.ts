/** Constantes de compatibilité pour les codes de rôles connus. Le catalogue runtime officiel vient de public.app_roles. */

export const ROLES = {
  PDG: 'pdg',
  DG: 'dg',
  RESPONSABLE_OPERATIONS: 'responsable_operations',
  MANAGER_COMMERCIAL_NATIONAL: 'manager_commercial_national',
  MANAGER_TECHNIQUE_NATIONAL: 'manager_technique_national',
  RESPONSABLE_TECHNIQUE_ZONE: 'responsable_technique_zone',
  RESPONSABLE_COMMERCIAL: 'responsable_commercial',
  RESPONSABLE_DISTRICT: 'responsable_district',
  COMPTABLE: 'comptable',
  RESSOURCES_HUMAINES: 'ressources_humaines',
  COMMERCIAL: 'commercial',
  SERVICE_CLIENT: 'service_client',
  ASSISTANT_ADMIN: 'assistant_administratif',
  CHEF_EQUIPE_COMMERCIAL: 'chef_equipe_commercial',
  CHEF_EQUIPE_TECHNIQUE: 'chef_equipe_technique',
  TECHNICIEN: 'technicien',
  MOBILISATEUR_FONCIER: 'mobilisateur_foncier',
  SUPERVISEUR_MOBILISATION_FONCIERE: 'superviseur_mobilisation_fonciere',
  CHEF_EQUIPE_SERVICE_CLIENT: 'chef_equipe_service_client',
  ASSOCIE_ACTIONNAIRE: 'associe_actionnaire',
  RESPONSABLE_MARKETING: 'responsable_marketing',
  RESPONSABLE_RELATION_CLIENT: 'responsable_relation_client',
  RESPONSABLE_FINANCIER: 'responsable_financier',
  RESPONSABLE_FONCIER: 'responsable_foncier',
  RESPONSABLE_INVESTISSEURS: 'responsable_investisseurs',
  RESPONSABLE_AGRONOMIE: 'responsable_agronomie',
  RESPONSABLE_PEPINIERES: 'responsable_pepinieres',
  RESPONSABLE_LOGISTIQUE: 'responsable_logistique',
  RESPONSABLE_QUALITE_DURABILITE: 'responsable_qualite_durabilite',
  RESPONSABLE_JURIDIQUE_CONFORMITE: 'responsable_juridique_conformite',
  RESPONSABLE_SI_DATA: 'responsable_si_data',
  RESPONSABLE_TRANSFORMATION_INDUSTRIELLE: 'responsable_transformation_industrielle',
  RESPONSABLE_EXPORT_NEGOCE: 'responsable_export_negoce',
  CONTROLEUR_INTERNE: 'controleur_interne',
  ASSISTANT_RH: 'assistant_rh',
  ASSISTANT_COMPTABLE: 'assistant_comptable',
  GESTIONNAIRE_STOCKS: 'gestionnaire_stocks',
  CHEF_PLANTATION: 'chef_plantation',
  CHEF_PEPINIERE: 'chef_pepiniere',
  SUPERVISEUR_RECOLTE: 'superviseur_recolte',
  CHARGE_FORMATION_PRODUCTEURS: 'charge_formation_producteurs',
} as const;

export type AppRole = typeof ROLES[keyof typeof ROLES];

export interface RoleDefinition {
  code: string;
  nom: string;
  court: string;
  description: string;
  niveau: number;
  niveauLabel: string;
  couleur: string;
}

export const OFFICIAL_ROLES: RoleDefinition[] = [
  { code: ROLES.PDG, nom: 'PDG', court: 'PDG', description: 'Accès global à la plateforme au titre de la Direction Générale / gouvernance exécutive', niveau: 1, niveauLabel: 'Présidence', couleur: 'bg-primary/10 text-primary' },
  { code: ROLES.DG, nom: 'DG', court: 'DG', description: 'Direction générale et coordination de toutes les directions et fonctions de la société', niveau: 2, niveauLabel: 'Direction générale', couleur: 'bg-primary/10 text-primary' },
  { code: ROLES.RESPONSABLE_OPERATIONS, nom: 'Responsable des Opérations', court: 'ROps', description: 'Pilotage transversal des opérations et coordination opérationnelle', niveau: 3, niveauLabel: 'Direction fonctionnelle', couleur: 'bg-primary/10 text-primary' },
  { code: ROLES.MANAGER_COMMERCIAL_NATIONAL, nom: 'Responsable Commercial National', court: 'RCN', description: 'Pilotage de l’activité commerciale à l’échelle nationale', niveau: 3, niveauLabel: 'Direction fonctionnelle', couleur: 'bg-primary/10 text-primary' },
  { code: ROLES.MANAGER_TECHNIQUE_NATIONAL, nom: 'Responsable Technique National', court: 'RTN', description: 'Pilotage de l’activité technique à l’échelle nationale', niveau: 3, niveauLabel: 'Direction nationale', couleur: 'bg-primary/10 text-primary' },
  { code: ROLES.RESPONSABLE_TECHNIQUE_ZONE, nom: 'Responsable Technique de Zone', court: 'RTZ', description: 'Pilotage des équipes et opérations techniques à l’échelle d’une région', niveau: 5, niveauLabel: 'Responsables de zone', couleur: 'bg-accent/20 text-accent-foreground' },
  { code: ROLES.RESPONSABLE_COMMERCIAL, nom: 'Responsable Commercial de Zone', court: 'RCZ', description: "Pilotage de l’activité commerciale à l’échelle d’une zone", niveau: 5, niveauLabel: 'Responsables de zone', couleur: 'bg-accent/20 text-accent-foreground' },
  { code: ROLES.RESPONSABLE_DISTRICT, nom: 'Responsable de district', court: 'RD', description: "Responsable du périmètre de district, hiérarchiquement au-dessus des responsables de zone", niveau: 4, niveauLabel: 'Encadrement territorial', couleur: 'bg-secondary text-secondary-foreground' },
  { code: ROLES.COMPTABLE, nom: 'Comptable', court: 'Compta', description: 'Gestion financière, paiements et comptabilité', niveau: 3, niveauLabel: 'Direction fonctionnelle', couleur: 'bg-accent/20 text-accent-foreground' },
  { code: ROLES.RESSOURCES_HUMAINES, nom: 'Responsable des Ressources Humaines', court: 'RH', description: 'Gestion des dossiers du personnel, cartes, contrats et informations RH', niveau: 3, niveauLabel: 'Management', couleur: 'bg-accent/20 text-accent-foreground' },
  { code: ROLES.CHEF_EQUIPE_COMMERCIAL, nom: "Chef d’équipe commercial", court: 'CEC', description: "Encadrement d'une équipe commerciale terrain", niveau: 6, niveauLabel: 'Encadrement terrain', couleur: 'bg-secondary text-secondary-foreground' },
  { code: ROLES.CHEF_EQUIPE_TECHNIQUE, nom: "Chef d’équipe technique", court: 'CET', description: "Encadrement d'une équipe technique terrain", niveau: 6, niveauLabel: 'Encadrement terrain', couleur: 'bg-secondary text-secondary-foreground' },
  { code: ROLES.TECHNICIEN, nom: 'Technicien', court: 'Tech', description: 'Visites, rapports et interventions techniques terrain', niveau: 7, niveauLabel: 'Opérationnel', couleur: 'bg-muted text-muted-foreground' },
  { code: ROLES.MOBILISATEUR_FONCIER, nom: 'Mobilisateur foncier', court: 'MF', description: 'Prospection foncière et suivi de ses propres propriétaires et leads', niveau: 7, niveauLabel: 'Opérationnel', couleur: 'bg-muted text-muted-foreground' },
  { code: ROLES.SUPERVISEUR_MOBILISATION_FONCIERE, nom: 'Chef d’équipe mobilisation foncière', court: 'CEMF', description: 'Encadrement des mobilisateurs fonciers à l’échelle d’une région', niveau: 4, niveauLabel: 'Encadrement foncier', couleur: 'bg-accent/20 text-accent-foreground' },
  { code: ROLES.CHEF_EQUIPE_SERVICE_CLIENT, nom: "Chef d'équipe Relation Client et Support", court: 'CERC', description: "Encadrement de l'équipe Relation Client et Support", niveau: 6, niveauLabel: 'Encadrement terrain', couleur: 'bg-secondary text-secondary-foreground' },
  { code: ROLES.COMMERCIAL, nom: 'Commercial', court: 'Comm', description: 'Prospection, leads et clients', niveau: 7, niveauLabel: 'Opérationnel', couleur: 'bg-muted text-muted-foreground' },
  { code: ROLES.SERVICE_CLIENT, nom: 'Relation Client et Support', court: 'RCS', description: 'Relation client, traitement des demandes, tickets et assistance', niveau: 7, niveauLabel: 'Opérationnel', couleur: 'bg-muted text-muted-foreground' },
  { code: ROLES.ASSISTANT_ADMIN, nom: 'Assistant(e) Administratif(ve)', court: 'AA', description: 'Appui administratif et gestion documentaire', niveau: 7, niveauLabel: 'Opérationnel', couleur: 'bg-muted text-muted-foreground' },
  { code: ROLES.ASSOCIE_ACTIONNAIRE, nom: 'Associé / Actionnaire', court: 'A/A', description: 'Lecture seule des indicateurs, ventes, clients, plantations et finances autorisées', niveau: 2, niveauLabel: 'Gouvernance', couleur: 'bg-emerald-500/10 text-emerald-700' },

  { code: 'responsable_marketing', nom: 'Responsable Marketing', court: 'RM', description: 'Marque, acquisition, communication, campagnes, contenus et analyse des performances.', niveau: 3, niveauLabel: 'Direction fonctionnelle', couleur: 'bg-muted text-muted-foreground' },
  { code: ROLES.RESPONSABLE_RELATION_CLIENT, nom: 'Responsable Relation Client & Support', court: 'RRC', description: 'Pilotage de la relation client, du support, des réclamations et de la qualité de service, sans pouvoir de validation financière.', niveau: 3, niveauLabel: 'Direction fonctionnelle', couleur: 'bg-cyan-500/10 text-cyan-700' },
  { code: 'responsable_financier', nom: 'Responsable Financier', court: 'RF', description: 'Budgets, trésorerie, comptabilité de gestion et reporting financier.', niveau: 3, niveauLabel: 'Direction fonctionnelle', couleur: 'bg-muted text-muted-foreground' },
  { code: 'responsable_foncier', nom: 'Responsable Développement Foncier', court: 'RDF', description: 'Sécurisation foncière, diligence documentaire, relations propriétaires et conventions.', niveau: 3, niveauLabel: 'Direction fonctionnelle', couleur: 'bg-muted text-muted-foreground' },
  { code: 'responsable_investisseurs', nom: 'Responsable Relations Investisseurs', court: 'RRI', description: 'Onboarding, information, suivi des engagements, portefeuille et reporting investisseurs.', niveau: 3, niveauLabel: 'Direction fonctionnelle', couleur: 'bg-muted text-muted-foreground' },
  { code: 'responsable_agronomie', nom: 'Directeur Agronomie & Plantations', court: 'DAP', description: 'Référent agronomique, itinéraires techniques, budgets culturaux et performances des plantations.', niveau: 3, niveauLabel: 'Direction fonctionnelle', couleur: 'bg-muted text-muted-foreground' },
  { code: 'responsable_pepinieres', nom: 'Responsable Pépinières & Plants', court: 'RPP', description: 'Production, qualité, traçabilité, stocks et distribution des plants.', niveau: 4, niveauLabel: 'Management', couleur: 'bg-muted text-muted-foreground' },
  { code: 'responsable_logistique', nom: 'Responsable Logistique & Approvisionnements', court: 'RLA', description: 'Achats, stocks, équipements, transport, livraisons et maintenance logistique.', niveau: 3, niveauLabel: 'Direction fonctionnelle', couleur: 'bg-muted text-muted-foreground' },
  { code: 'responsable_qualite_durabilite', nom: 'Responsable Qualité, HSE & Durabilité', court: 'RQD', description: 'Qualité, santé-sécurité, environnement, conformité sociale, traçabilité et certifications.', niveau: 3, niveauLabel: 'Direction fonctionnelle', couleur: 'bg-muted text-muted-foreground' },
  { code: 'responsable_juridique_conformite', nom: 'Responsable Juridique & Conformité', court: 'RJC', description: 'Contrats, conformité OHADA, risques juridiques, protection des données et contentieux.', niveau: 3, niveauLabel: 'Direction fonctionnelle', couleur: 'bg-muted text-muted-foreground' },
  { code: 'responsable_si_data', nom: 'Responsable SI, Data & Digital', court: 'RSD', description: 'Gouvernance des systèmes, sécurité, données, intégrations et automatisations.', niveau: 3, niveauLabel: 'Direction fonctionnelle', couleur: 'bg-muted text-muted-foreground' },
  { code: 'responsable_transformation_industrielle', nom: 'Responsable Transformation & Agro-industrie', court: 'RTA', description: 'Unités de transformation, procédés, rendements, maintenance industrielle et qualité produit.', niveau: 3, niveauLabel: 'Direction fonctionnelle', couleur: 'bg-muted text-muted-foreground' },
  { code: 'responsable_export_negoce', nom: 'Responsable Export & Négoce Agricole', court: 'RENA', description: 'Commercialisation B2B, contrats d’achat, qualité, logistique export et marchés.', niveau: 3, niveauLabel: 'Direction fonctionnelle', couleur: 'bg-muted text-muted-foreground' },
  { code: 'controleur_interne', nom: 'Contrôleur Interne & Risques', court: 'CIR', description: 'Contrôles indépendants, cartographie des risques et suivi des plans d’action.', niveau: 3, niveauLabel: 'Fonction de contrôle', couleur: 'bg-muted text-muted-foreground' },
  { code: 'assistant_rh', nom: 'Assistant RH', court: 'ARH', description: 'Administration du personnel, dossiers, absences, intégration et appui paie.', niveau: 7, niveauLabel: 'Opérationnel', couleur: 'bg-muted text-muted-foreground' },
  { code: 'assistant_comptable', nom: 'Assistant Comptable', court: 'AC', description: 'Préparation des pièces et rapprochements sans approbation des paiements.', niveau: 7, niveauLabel: 'Opérationnel', couleur: 'bg-muted text-muted-foreground' },
  { code: 'gestionnaire_stocks', nom: 'Gestionnaire de Stocks', court: 'GS', description: 'Réception, inventaires, mouvements et rapprochement physique des stocks.', niveau: 7, niveauLabel: 'Opérationnel', couleur: 'bg-muted text-muted-foreground' },
  { code: 'chef_plantation', nom: 'Chef de Plantation / Exploitation', court: 'CPE', description: 'Travaux culturaux, équipes terrain, récolte, intrants et rapports de production.', niveau: 6, niveauLabel: 'Encadrement terrain', couleur: 'bg-muted text-muted-foreground' },
  { code: 'chef_pepiniere', nom: 'Chef de Pépinière', court: 'CP', description: 'Cycles de production, lots, qualité des plants et équipe pépinière.', niveau: 6, niveauLabel: 'Encadrement terrain', couleur: 'bg-muted text-muted-foreground' },
  { code: 'superviseur_recolte', nom: 'Superviseur Récolte & Collecte', court: 'SRC', description: 'Récolte, pesée, qualité, collecte et traçabilité des volumes.', niveau: 6, niveauLabel: 'Encadrement terrain', couleur: 'bg-muted text-muted-foreground' },
  { code: 'charge_formation_producteurs', nom: 'Chargé Formation & Conseil Producteurs', court: 'CFP', description: 'Formation, conseil agricole, suivi des producteurs et mesure d’adoption.', niveau: 7, niveauLabel: 'Opérationnel', couleur: 'bg-muted text-muted-foreground' },
];

export const OFFICIAL_ROLE_CODES: string[] = OFFICIAL_ROLES.map((r) => r.code);

/** Normalisation de format uniquement. Le catalogue officiel des rôles vient de la base (app_roles). */
export function normalizeRole(role?: string | null): string {
  const code = role?.trim() || '';
  return code === 'responsable_zone' ? ROLES.RESPONSABLE_DISTRICT : code;
}

export function normalizeRoles(roles: string[] = []): string[] {
  return Array.from(new Set(roles.map(normalizeRole).filter(Boolean)));
}

export const ROLE_LABELS: Record<string, string> = Object.fromEntries(
  OFFICIAL_ROLES.map((r) => [r.code, r.nom]),
);

export const ROLE_SHORT_LABELS: Record<string, string> = Object.fromEntries(
  OFFICIAL_ROLES.map((r) => [r.code, r.court]),
);

export const ROLE_COLORS: Record<string, string> = Object.fromEntries(
  OFFICIAL_ROLES.map((r) => [r.code, r.couleur]),
);

export function roleLabel(role?: string | null): string {
  const code = normalizeRole(role);
  return ROLE_LABELS[code] || (code ? code.replace(/_/g, ' ') : '—');
}

/** Rôles autorisés à recevoir l'affectation d'un lead / d'un client */
export const COMMERCIAL_ASSIGNABLE_ROLES: string[] = [
  ROLES.COMMERCIAL,
  ROLES.CHEF_EQUIPE_COMMERCIAL,
  ROLES.RESPONSABLE_COMMERCIAL,
];

/** Rôles disposant d'une couverture territoriale (équipe / district / région) */
export const TERRITORIAL_ROLES: string[] = [
  ROLES.COMMERCIAL,
  ROLES.CHEF_EQUIPE_COMMERCIAL,
  ROLES.CHEF_EQUIPE_TECHNIQUE,
  ROLES.TECHNICIEN,
  ROLES.RESPONSABLE_COMMERCIAL,
  ROLES.MOBILISATEUR_FONCIER,
  ROLES.SUPERVISEUR_MOBILISATION_FONCIERE,
];

export const PERMISSIONS = {
  VIEW_DASHBOARD: "dashboard.view",
  VIEW_CLIENTS: "clients.view",
  VIEW_LEADS: "leads.view",
  VIEW_PLANTATIONS: "plantations.view",
  VIEW_PARCELLES: "parcelles.view",
  VIEW_PROPRIETAIRES: "proprietaires.view",
  VIEW_PAIEMENTS: "paiements.view",
  VIEW_COMMISSIONS: "commissions.view",
  VIEW_PORTEFEUILLES: "portefeuilles.view",
  MANAGE_PORTEFEUILLES: "portefeuilles.manage_payouts",
  VIEW_RAPPORTS_TECHNIQUES: "rapports.view_technique",
  VIEW_RAPPORTS_FINANCIERS: "rapports.view_financier",
  VIEW_CLIENT_MONEY: "clients.view_money",
  VIEW_TICKETS: "tickets.view",
  VIEW_PARAMETRES: "parametres.view",
  VIEW_EQUIPES: "parametres.manage_teams",
  MANAGE_USERS: "utilisateurs.view",
  MANAGE_ACCOUNT_REQUESTS: "parametres.manage_users",
  MANAGE_TEAMS: "parametres.manage_teams",
  MANAGE_OFFERS: "offres.view",
  MANAGE_GEO: "parametres.manage_geo",
  MANAGE_ROLES: "roles.manage_permissions",
  MANAGE_SYSTEM: "parametres.manage_system",
  VIEW_AUDIT: "parametres.view_audit",
  RESTORE_AUDIT: "parametres.restore_audit",
  VALIDATE_PAYMENTS: "paiements.validate",
  CREATE_ACQUISITION: "clients.create",
  CREATE_BENEFICIAIRE: "beneficiaires.create",
  MANAGE_REMUNERATION: "finance.manage",
  DELETE_DATA: "clients.delete",
} as const;


/** Postes de prestataires : leur demande de compte passe par la signature d'un contrat de prestation. */
export const SERVICE_PROVIDER_CONTRACTS: Record<string, { type: string; template: string; label: string; model: string }> = {
  commercial: { type: 'prestataire_commercial', template: 'prestation_commerciale', label: 'Prestation commerciale', model: '/contrats/Prestation_Commerciale.pdf' },
  chef_equipe_commercial: { type: 'prestataire_commercial', template: 'prestation_commerciale', label: 'Prestation commerciale', model: '/contrats/Prestation_Commerciale.pdf' },
  technicien: { type: 'prestataire_technicien', template: 'prestation_technique', label: 'Prestation technique', model: '/contrats/Prestation_Technique.pdf' },
  chef_equipe_technique: { type: 'prestataire_technicien', template: 'prestation_technique', label: 'Prestation technique', model: '/contrats/Prestation_Technique.pdf' },
  mobilisateur_foncier: { type: 'prestataire_mobilisation_fonciere', template: 'prestation_mobilisation_fonciere', label: 'Prestation de mobilisation foncière', model: '/contrats/Prestation_Mobilisation_Fonciere.pdf' },
  superviseur_mobilisation_fonciere: { type: 'prestataire_mobilisation_fonciere', template: 'prestation_mobilisation_fonciere', label: 'Prestation de mobilisation foncière', model: '/contrats/Prestation_Mobilisation_Fonciere.pdf' },
};
export const isServiceProviderRole = (code?: string | null) => Boolean(code && SERVICE_PROVIDER_CONTRACTS[code]);
