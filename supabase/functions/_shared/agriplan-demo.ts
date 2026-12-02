// ============================================================================
// COMPTE DE DÉMONSTRATION AGRIPLAN
// ----------------------------------------------------------------------------
// Numéro dédié : 05 64 55 17 17. Aucune écriture en base : le dossier est
// synthétisé à la volée à partir de l'offre AgriPlan réelle (table
// `agriplan_offre`), donc les prix et la durée restent ceux du CRM.
// ============================================================================

export const AGRIPLAN_DEMO_PHONE = "0564551717";

/** Comparaison sur les 8 derniers chiffres (formats hétérogènes). */
export function isAgriPlanDemoPhone(input: unknown): boolean {
  const d = String(input ?? "").replace(/\D/g, "");
  return d.length >= 8 && d.slice(-8) === AGRIPLAN_DEMO_PHONE.slice(-8);
}

const day = (d: Date) => d.toISOString().slice(0, 10);
const iso = (d: Date) => d.toISOString();
function addMonths(base: Date, m: number) {
  const d = new Date(base.getTime());
  d.setMonth(d.getMonth() + m);
  return d;
}

export interface AgriPlanOffre {
  id?: string;
  code?: string;
  nom?: string;
  prix_total?: number;
  montant_mise_en_place?: number;
  montant_accompagnement_periode?: number;
  nb_periodes_accompagnement?: number;
  periodicite_accompagnement?: string;
  duree_mois?: number;
  tranches?: any;
}

/** Construit l'intégralité du dossier de démonstration AgriPlan. */
export function buildAgriPlanDemo(offre?: AgriPlanOffre | null) {
  const prixTotal = Number(offre?.prix_total ?? 350000);
  const misePlace = Number(offre?.montant_mise_en_place ?? 230000);
  const accPeriode = Number(offre?.montant_accompagnement_periode ?? 10000);
  const nbPeriodes = Number(offre?.nb_periodes_accompagnement ?? 12);
  const dureeMois = Number(offre?.duree_mois ?? 36);
  const periodicite = String(offre?.periodicite_accompagnement ?? "trimestrielle");
  const pasMois = periodicite.startsWith("mens") ? 1 : periodicite.startsWith("semes") ? 6 : 3;

  const tranchesRaw = Array.isArray(offre?.tranches) ? (offre!.tranches as any[]) : [];
  const tranches = tranchesRaw.length
    ? tranchesRaw.map((t: any, i: number) => ({
        libelle: t?.libelle ?? `Mise en place — tranche ${i + 1}`,
        montant: Number(t?.montant ?? Math.round(misePlace / tranchesRaw.length)),
      }))
    : [1, 2, 3, 4].map((i) => ({
        libelle: `Mise en place — tranche ${i}/4`,
        montant: Math.round(misePlace / 4),
      }));

  const now = new Date();
  const debut = addMonths(now, -7); // dossier ouvert il y a 7 mois
  const clientId = "demo-agriplan-client";
  const venteId = "demo-agriplan-vente";
  const plantationId = "demo-agriplan-plantation";

  const client = {
    id: clientId,
    numero_client: "AGP-DEMO-001",
    nom_complet: "Client Démonstration AgriPlan",
    telephone: AGRIPLAN_DEMO_PHONE,
    whatsapp: AGRIPLAN_DEMO_PHONE,
    localite: "Gonaté, Daloa",
    statut: "actif",
    portail_actif: true,
    created_at: iso(debut),
    is_demo: true,
  };

  // ---- Échéances : mise en place (4 tranches mensuelles) + accompagnement ----
  const echeances: any[] = [];
  tranches.forEach((t, i) => {
    const date = addMonths(debut, i);
    const passe = date <= now;
    echeances.push({
      id: `demo-ech-mep-${i + 1}`,
      client_id: clientId,
      vente_id: venteId,
      libelle: t.libelle,
      type: "mise_en_place",
      montant: t.montant,
      montant_paye: passe ? t.montant : 0,
      date_echeance: day(date),
      statut: passe ? "payee" : "en_attente",
    });
  });

  for (let i = 0; i < nbPeriodes; i++) {
    const date = addMonths(debut, 4 + i * pasMois);
    const passe = date <= now;
    echeances.push({
      id: `demo-ech-acc-${i + 1}`,
      client_id: clientId,
      vente_id: venteId,
      libelle: `Accompagnement technique — période ${i + 1}/${nbPeriodes}`,
      type: "accompagnement",
      montant: accPeriode,
      montant_paye: passe ? accPeriode : 0,
      date_echeance: day(date),
      statut: passe ? "payee" : "en_attente",
    });
  }
  echeances.sort((a, b) => a.date_echeance.localeCompare(b.date_echeance));

  const totalPaye = echeances.reduce((s, e) => s + Number(e.montant_paye || 0), 0);
  const montantTotal = prixTotal || echeances.reduce((s, e) => s + Number(e.montant || 0), 0);

  const vente = {
    id: venteId,
    client_id: clientId,
    reference: "VTE-DEMO-0001",
    offre_code: offre?.code ?? "AGRIPLAN",
    offre_nom: offre?.nom ?? "AgriPlan",
    date_vente: day(debut),
    duree_mois: dureeMois,
    montant_total: montantTotal,
    total_paye: totalPaye,
    solde: Math.max(montantTotal - totalPaye, 0),
    statut: "en_cours",
    created_at: iso(debut),
  };

  const plantation = {
    id: plantationId,
    client_id: clientId,
    vente_id: venteId,
    numero_plantation: "PLT-DEMO-001",
    culture: "Palmier à huile",
    variete: "Tenera",
    superficie_ha: 1,
    nombre_plants: 143,
    localite: "Gonaté, Daloa",
    latitude: 6.9012,
    longitude: -6.4523,
    date_plantation: day(addMonths(debut, 2)),
    statut: "en_croissance",
    taux_reussite: 96,
    created_at: iso(addMonths(debut, 2)),
  };

  const visites = [0, 1, 2, 3].map((i) => {
    const d = addMonths(now, -(i + 1));
    return {
      id: `demo-visite-${i + 1}`,
      client_id: clientId,
      plantation_id: plantationId,
      numero_visite: `VIS-DEMO-${String(4 - i).padStart(3, "0")}`,
      date_visite: day(d),
      type_visite: i % 2 === 0 ? "entretien" : "controle",
      technicien_nom: "K. Yao — Technicien AgriCapital",
      observations:
        i === 0
          ? "Croissance homogène, sarclage effectué et ronds désherbés. Aucun signe de maladie."
          : "Entretien réalisé : fertilisation NPK et contrôle sanitaire des jeunes plants.",
      recommandations: "Poursuivre l'entretien mensuel et maintenir le paillage en saison sèche.",
      etat_general: "bon",
      publie: true,
      created_at: iso(d),
    };
  });

  const documents = [
    {
      id: "demo-doc-contrat",
      client_id: clientId,
      nom: "Contrat AgriPlan (démonstration)",
      type_document: "contrat",
      url: "/demo/contrat-acquisition-demo.pdf",
      visible_client: true,
      created_at: iso(debut),
    },
    {
      id: "demo-doc-plan",
      client_id: clientId,
      nom: "Plan de localisation de la parcelle",
      type_document: "plan",
      url: "/demo/plan-localisation-demo.pdf",
      visible_client: true,
      created_at: iso(addMonths(debut, 1)),
    },
    {
      id: "demo-doc-rapport",
      client_id: clientId,
      nom: "Rapport technique trimestriel",
      type_document: "rapport",
      url: "/demo/rapport-m6.pdf",
      visible_client: true,
      created_at: iso(addMonths(now, -1)),
    },
  ];

  const messages = [
    {
      id: "demo-msg-1",
      client_id: clientId,
      plantation_id: plantationId,
      auteur_type: "technicien",
      auteur_nom: "K. Yao",
      message: "Bonjour, la visite du mois est effectuée. La plantation se porte bien.",
      created_at: iso(addMonths(now, -1)),
    },
  ];

  const evenements = [
    {
      id: "demo-evt-1",
      client_id: clientId,
      entity_type: "plantation",
      entity_id: plantationId,
      action: "plantation_creee",
      details: "Plantation installée : 143 plants Tenera sur 1 ha.",
      visible_client: true,
      created_at: iso(addMonths(debut, 2)),
    },
  ];

  return { client, ventes: [vente], echeances, plantations: [plantation], visites, documents, messages, evenements };
}
