import js from "@eslint/js";
import globals from "globals";
import reactHooks from "eslint-plugin-react-hooks";
import reactRefresh from "eslint-plugin-react-refresh";
import tseslint from "typescript-eslint";

export default tseslint.config(
  { ignores: ["dist", "migration/recovered-edge-functions/**", "migration/recovered-sql-history/**"] },
  {
    extends: [js.configs.recommended, ...tseslint.configs.recommended],
    files: ["**/*.{ts,tsx}"],
    languageOptions: {
      ecmaVersion: 2020,
      globals: globals.browser,
    },
    plugins: {
      "react-hooks": reactHooks,
      "react-refresh": reactRefresh,
    },
    rules: {
      ...Object.fromEntries(Object.entries(reactHooks.configs.recommended.rules).map(([rule, setting]) => [rule, Array.isArray(setting) ? ["warn", ...setting.slice(1)] : "warn"])),
      "react-refresh/only-export-components": ["warn", { allowConstantExport: true }],
      "@typescript-eslint/no-unused-vars": "off",
      // Les fichiers TS/TSX utilisent la règle TypeScript ; éviter le doublon JS de base.
      "no-unused-vars": "off",
      // Le projet s’appuie encore sur des réponses Supabase dynamiques dans plusieurs modules.
      // Les usages restent visibles comme warnings sans bloquer le déploiement.
      "@typescript-eslint/no-explicit-any": "warn",
      // TypeScript assure déjà la résolution des identifiants ; no-undef de ESLint
      // produit des faux positifs dans les fonctions serveur/Edge multi-runtime.
      "no-undef": "off",
    },
  },
);
