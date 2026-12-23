export type ForecastClient = {
  id: string;
  validation_statut?: string | null;
  statut?: string | null;
  statut_global?: string | null;
  contrat_solde_at?: string | null;
  montant_total_contrat?: number | string | null;
  mensualite_montant?: number | string | null;
  duree_paiement_mois?: number | string | null;
  paiement_initial_paye_at?: string | null;
  pi_paye_at?: string | null;
  contrat_debut_at?: string | null;
  created_at?: string | null;
};

export type ForecastAcquisition = {
  id: string;
  client_id?: string | null;
  statut?: string | null;
  statut_technique?: string | null;
  created_at?: string | null;
  mensualite_montant?: number | string | null;
  duree_paiement_mois?: number | string | null;
};

type ForecastInput = {
  clients: ForecastClient[];
  acquisitions: ForecastAcquisition[];
  month: Date;
};

const CANCELLED_STATUSES = new Set(["annule", "annulee", "refuse", "refusee", "supprime", "supprimee", "cancelled", "canceled"]);

function addCalendarMonths(date: Date, months: number): Date {
  const target = new Date(date.getFullYear(), date.getMonth() + months, 1);
  const lastDay = new Date(target.getFullYear(), target.getMonth() + 1, 0).getDate();
  target.setDate(Math.min(date.getDate(), lastDay));
  target.setHours(0, 0, 0, 0);
  return target;
}

function firstDueDate(value: string | null | undefined): Date | null {
  if (!value) return null;
  const start = new Date(value);
  if (!Number.isFinite(start.getTime())) return null;
  start.setDate(start.getDate() + 30);
  start.setHours(0, 0, 0, 0);
  return start;
}

function amountForCycle(
  amount: number | string | null | undefined,
  duration: number | string | null | undefined,
  origin: string | null | undefined,
  monthStart: Date,
  monthEnd: Date,
): number {
  const monthlyAmount = Number(amount || 0);
  const cycles = Math.max(0, Math.floor(Number(duration || 0)));
  const firstDue = firstDueDate(origin);
  if (!firstDue || !Number.isFinite(monthlyAmount) || monthlyAmount <= 0 || cycles <= 0) return 0;

  for (let cycle = 0; cycle < cycles; cycle += 1) {
    const due = addCalendarMonths(firstDue, cycle);
    if (due >= monthStart && due < monthEnd) return monthlyAmount;
  }
  return 0;
}

/**
 * Reconstitutes a month from each validated client's acquisition schedule.
 * Acquisition day 1 is its created_at date; the first instalment is due at J+30,
 * then on the same calendar day in each following month (clamped to month-end).
 */
export function calculateMonthlyInstallmentForecast({ clients, acquisitions, month }: ForecastInput): number {
  if (!Number.isFinite(month.getTime())) return 0;
  const monthStart = new Date(month.getFullYear(), month.getMonth(), 1);
  const monthEnd = new Date(month.getFullYear(), month.getMonth() + 1, 1);
  const acquisitionsByClient = new Map<string, ForecastAcquisition[]>();

  for (const acquisition of acquisitions) {
    if (!acquisition.client_id) continue;
    const status = String(acquisition.statut || "").normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase();
    const technicalStatus = String(acquisition.statut_technique || "").normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase();
    if (CANCELLED_STATUSES.has(status) || CANCELLED_STATUSES.has(technicalStatus)) continue;
    const rows = acquisitionsByClient.get(acquisition.client_id) || [];
    rows.push(acquisition);
    acquisitionsByClient.set(acquisition.client_id, rows);
  }

  return clients.reduce((total, client) => {
    const clientStatus = String(client.statut || client.statut_global || "").toLowerCase();
    if (
      client.validation_statut !== "valide" ||
      !["actif", "active"].includes(clientStatus) ||
      client.contrat_solde_at
    ) return total;

    const rows = (acquisitionsByClient.get(client.id) || [])
      .filter((row) => Boolean(row.created_at))
      .sort((a, b) => new Date(a.created_at || 0).getTime() - new Date(b.created_at || 0).getTime());

    if (!rows.length) {
      const origin = client.paiement_initial_paye_at || client.pi_paye_at || client.contrat_debut_at || client.created_at;
      return total + amountForCycle(
        client.mensualite_montant,
        client.duree_paiement_mois,
        origin,
        monthStart,
        monthEnd,
      );
    }

    const hasAcquisitionAmounts = rows.some((row) => Number(row.mensualite_montant || 0) > 0);
    if (hasAcquisitionAmounts) {
      return total + rows.reduce((sum, row) => sum + amountForCycle(
        row.mensualite_montant,
        row.duree_paiement_mois || client.duree_paiement_mois,
        row.created_at,
        monthStart,
        monthEnd,
      ), 0);
    }

    // Legacy records may not contain the acquisition price snapshot. In that
    // case the client-level monthly amount represents the whole contract once.
    const latest = rows[rows.length - 1];
    return total + amountForCycle(
      client.mensualite_montant,
      latest.duree_paiement_mois || client.duree_paiement_mois,
      latest.created_at,
      monthStart,
      monthEnd,
    );
  }, 0);
}
