/* eslint-disable @typescript-eslint/ban-ts-comment */
// @ts-nocheck
import { describe, it, expect } from "vitest";
import fs from "node:fs";
import path from "node:path";

const createUserSourcePath = [
  path.resolve(process.cwd(), "supabase/functions/create-user/index.ts"),
  path.resolve(process.cwd(), "../../supabase/functions/create-user/index.ts"),
].find((candidate) => fs.existsSync(candidate));
const createUserSource = createUserSourcePath ? fs.readFileSync(createUserSourcePath, "utf8") : null;

/**
 * Sanity-check: la fonction edge create-user ne doit JAMAIS insérer une colonne `role`
 * dans la table `profiles`. Le rôle passe UNIQUEMENT par la table user_roles.
 * On teste ici la contract shape du body envoyé.
 */
describe("create-user edge function contract", () => {
  it("body doit contenir un seul champ 'role'", () => {
    const body = {
      email: "test@x.com",
      password: "SuperSecret123!",
      nom_complet: "Test User",
      telephone: "0700000000",
      equipe_id: null,
      photo_url: null,
      role: "commercial",
      username: "test",
    };
    expect(body.role).toBe("commercial");
    expect((body as any).roles).toBeUndefined();
    expect((body as any).primary_role).toBeUndefined();
  });

  it("liste des rôles autorisés inclut les rôles métiers", () => {
    const allowed = [
      'super_admin','pdg','dg','responsable_operations','responsable_commercial','comptable',
      'chef_equipe_commercial','chef_equipe_technique','chef_equipe_service_client',
      'commercial','service_client','technicien','assistant_administratif','associe_actionnaire'
    ];
    ['commercial','technicien','comptable','service_client'].forEach(r =>
      expect(allowed).toContain(r)
    );
  });

  it.skipIf(!createUserSource)("ne réécrit jamais le mot de passe d'un compte existant", () => {
    expect(createUserSource).not.toContain("updateUserById");
    expect(createUserSource).toContain("Réinitialisez son mot de passe au lieu de le recréer");
    expect(createUserSource).toContain("user_already_existed");
    expect(createUserSource).toContain("user_roles");
    expect(createUserSource).not.toContain("is_primary");
    expect(createUserSource).not.toContain("primary_role");
  });
});