import { PDFDocument } from "https://esm.sh/pdf-lib@1.17.1?target=deno";
import { createContractDocumentPdf } from "./document-generator.ts";

Deno.test("génère un PDF contractuel complet avec données et échéancier", async () => {
  const template = await PDFDocument.create();
  template.addPage([595.28, 841.89]);
  const templateBytes = new Uint8Array(await template.save());
  const generated = await createContractDocumentPdf(templateBytes, {
    reference: "LOCAL-DOCUMENT-TEST",
    contractType: "palm_terroir",
    subjectName: "CLIENT TEST",
    email: "client@example.invalid",
    phone: "+225 00 00 00 00",
    identityType: "CNI",
    identityNumber: "TEST-001",
    contractData: {
      client_snapshot: {
        nom_complet: "CLIENT TEST",
        type_personne: "personne_physique",
        type_piece: "CNI",
        numero_piece: "TEST-001",
        telephone: "+225 00 00 00 00",
        email: "client@example.invalid",
        domicile: "Daloa",
        id_unique: "CLI-TEST-001",
        offre_code: "PALMTERROIR",
        offre_nom: "PalmTerroir",
        formule_code: "ESSENTIELLE",
        formule_nom: "PalmTerroir Essentielle",
      },
      acquisition_snapshot: {
        offre_code: "PALMTERROIR",
        offre_nom: "PalmTerroir",
        formule_code: "ESSENTIELLE",
        formule_nom: "PalmTerroir Essentielle",
        gestion_type: "autonome",
        superficie_ha: 2,
        montant_total_par_ha: 250000,
        montant_total_contrat: 500000,
        montant_pi_par_ha: 50000,
        montant_pi_total: 100000,
        mensualite_par_ha: 10000,
        mensualite_montant: 20000,
        duree_paiement_mois: 20,
        mode_paiement: "mensuel",
        echeancier: [{ mois_debut: 1, mois_fin: 20, type: "mensualite", mensualite_par_ha: 10000, total_periode_par_ha: 200000 }],
        offre_snapshot: { offer: { description: "Offre de plantation agricole." }, formula: { configuration: {} }, contract: {} },
        created_at: "2026-12-21T12:00:00.000Z",
      },
      representatives_snapshot: [{
        type_relation: "mandataire",
        nom: "REPRESENTANT",
        prenoms: "TEST",
        type_piece: "CNI",
        numero_piece: "REP-001",
        telephone: "+225 01 00 00 00",
        email: "representant@example.invalid",
      }, {
        type_relation: "cotitulaire",
        nom: "SECOND",
        prenoms: "REPRESENTANT",
        type_piece: "CNI",
        numero_piece: "REP-002",
        telephone: "+225 02 00 00 00",
        email: "second@example.invalid",
      }],
      parcel_snapshot: {
        id_unique: "PARC-TEST-001",
        village: "Gonaté",
        surface_totale_ha: 2,
        surface_proprietaire_ha: 2,
      },
    },
  });
  const result = await PDFDocument.load(generated);
  if (generated.byteLength < 1000) throw new Error("Le PDF généré est anormalement vide.");
  if (result.getPageCount() < 2) throw new Error("Le PDF doit conserver le modèle et ajouter l'annexe contractuelle.");
});
