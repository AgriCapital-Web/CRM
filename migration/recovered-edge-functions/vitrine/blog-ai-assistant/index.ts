import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

const VISUAL_ANGLES = [
  "plan large documentaire au lever du jour",
  "portrait éditorial rapproché en contre-jour",
  "détail macro très serré sur une texture",
  "vue aérienne drone à la verticale",
  "scène de réunion en lumière naturelle latérale",
  "ambiance nocturne urbaine avec lumières chaudes",
  "site industriel en activité, contre-plongée",
  "atelier numérique, plan moyen en lumière froide",
  "marché local animé, plan d'ensemble vivant",
  "paysage rural au coucher de soleil, lumière dorée",
  "infrastructure logistique vue en plongée",
  "studio sobre fond neutre, éclairage doux",
  "scène intérieure de bureau à travers une vitre, reflets subtils",
  "plan rapproché de mains au travail, faible profondeur de champ",
  "vue immersive niveau du sol parmi la végétation",
  "plan séquence de marche, flou de mouvement maîtrisé",
  "lumière rasante au crépuscule, longues ombres",
  "vue contre-jour avec halo et flare cinématographique",
];

type InputMode = "structured_draft" | "raw_text" | "instruction_prompt";

function makeCacheKey(prefix: string, input: string): string {
  const normalized = input.trim().toLowerCase().replace(/\s+/g, " ");
  return `${prefix}:${normalized}`;
}

serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response(null, { headers: corsHeaders });
  }

  try {
    // Require an authenticated admin/super_admin to invoke this function.
    // Prevents anonymous abuse of the LOVABLE_API_KEY quota.
    const authHeader = req.headers.get("authorization") || "";
    const token = authHeader.replace(/^Bearer\s+/i, "").trim();
    if (!token) {
      return new Response(JSON.stringify({ error: "Unauthorized" }), {
        status: 401,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      });
    }
    const supabaseAuth = createClient(
      Deno.env.get("SUPABASE_URL")!,
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!
    );
    const { data: userRes, error: userErr } = await supabaseAuth.auth.getUser(token);
    if (userErr || !userRes?.user) {
      return new Response(JSON.stringify({ error: "Unauthorized" }), {
        status: 401,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      });
    }
    const { data: roles } = await supabaseAuth
      .from("user_roles")
      .select("role")
      .eq("user_id", userRes.user.id);
    const isAdmin = roles?.some((r: { role: string }) => ["admin", "super_admin"].includes(r.role));
    if (!isAdmin) {
      return new Response(JSON.stringify({ error: "Forbidden" }), {
        status: 403,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      });
    }

    const rawBody = await req.json();
    const { content, action, generateImage, generateVideo, generateGallery } = rawBody;
    // Editorial fields are untrusted data: keep them short, single-line and free
    // of prompt delimiters before they are placed in the system prompt.
    const cleanField = (v: unknown, max = 200) => typeof v === "string" ? v.replace(/[\r\n\t`<>{}]/g, " ").replace(/\s+/g, " ").trim().slice(0, max) : "";
    const briefIn = rawBody?.editorialBrief && typeof rawBody.editorialBrief === "object" ? rawBody.editorialBrief : null;
    const editorialBrief = briefIn ? Object.fromEntries(["publication","identity","category","format","angle","targetLength","structure","style"].map((k) => [k, cleanField(briefIn[k])])) as Record<string,string> : null;
    const categories = Array.isArray(rawBody?.categories) ? rawBody.categories.slice(0, 30).map((c: any) => ({ name: cleanField(c?.name, 60) })).filter((c: any) => c.name) : null;
    const editorialContext = editorialBrief && typeof editorialBrief === "object"
      ? `
BRIEF ÉDITORIAL TRANSMIS PAR LE STUDIO:
- Publication: ${editorialBrief.publication || "Actualités — Inocent KOFFI"}
- Identité éditoriale: ${editorialBrief.identity || "Entrepreneur Agro & Digital, développeur web, praticien IA et créateur de solutions."}
- Rubrique: ${editorialBrief.category || ""}
- Format: ${editorialBrief.format || ""}
- Angle: ${editorialBrief.angle || ""}
- Longueur cible: ${editorialBrief.targetLength || "500 à 900 mots selon la matière disponible"}
- Structure: ${editorialBrief.structure || "titre, chapô, introduction, sections, développement, conclusion"}
- Style: ${editorialBrief.style || "journalistique, précis, incarné, sobre, sans remplissage"}
Respecte ce brief sans inventer de faits.
`
      : "";
    const LOVABLE_API_KEY = Deno.env.get("LOVABLE_API_KEY");
    if (!LOVABLE_API_KEY) throw new Error("LOVABLE_API_KEY non configuré");

    const cleanContent = typeof content === "string" ? content.trim() : "";
    if (!cleanContent) {
      return new Response(JSON.stringify({ error: "Contenu vide" }), {
        status: 400,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      });
    }

    const supabase = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
    const catList = categories?.map((c: any) => c.name).join(", ") || "Économie, Agriculture, Innovation, Leadership, Stratégie";

    if (action === "generate_meta" || action === "structure_article" || action === "generate_full_article") {
      const cacheKey = makeCacheKey(`blog:${action}`, cleanContent.slice(0, 300));
      const { data: cached } = await supabase
        .from("ai_cache")
        .select("response")
        .eq("cache_key", cacheKey)
        .gt("expires_at", new Date().toISOString())
        .maybeSingle();

      if (cached && action !== "generate_full_article") {
        return new Response(JSON.stringify(cached.response), {
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        });
      }
    }

    async function generateAIImage(topic: string, angleHint?: string): Promise<string | null> {
      try {
        const chosenAngle = angleHint || VISUAL_ANGLES[Math.floor(Math.random() * VISUAL_ANGLES.length)];
        const creativeSeed = crypto.randomUUID();
        const palettes = [
          "palette terre & ocre", "palette bleu nuit & cuivre", "palette vert profond & or",
          "palette sépia chaud", "palette gris acier & ambre", "palette ivoire & terre rouge",
          "palette charbon & vert mousse", "palette sable & indigo", "palette laiton & terracotta",
          "palette gris perle & vert olive", "palette nuit profonde & or rose",
        ];
        const focals = ["focale 16mm grand-angle", "focale 24mm", "focale 35mm", "focale 50mm", "focale 85mm", "focale 135mm", "focale 200mm téléobjectif"];
        const moods = ["matinal brumeux", "après-midi contrasté", "heure dorée", "heure bleue", "lumière naturelle douce", "lumière d'orage diffuse", "soleil zénithal éclatant", "lumière de pluie fine et argentée"];
        const weathers = ["ciel partiellement nuageux", "ciel dégagé limpide", "brume basse au sol", "fines gouttes de pluie", "poussière en suspension", "vent léger sur la végétation"];
        const subjectsContext = ["activité collective", "moment de concentration solitaire", "interaction entre deux personnes", "scène sans figure humaine", "présence humaine en silhouette lointaine"];
        const palette = palettes[Math.floor(Math.random() * palettes.length)];
        const focal = focals[Math.floor(Math.random() * focals.length)];
        const mood = moods[Math.floor(Math.random() * moods.length)];
        const weather = weathers[Math.floor(Math.random() * weathers.length)];
        const subjectCtx = subjectsContext[Math.floor(Math.random() * subjectsContext.length)];

        // Visual diversity: combine multiple random axes + UUID seed so two articles
        // never produce visually similar images (composition, lumière, sujets, palette).
        const compositions = [
          "composition en tiers asymétrique sujet bas-gauche",
          "composition diagonale avant-plan dense",
          "cadrage très serré bord-cadre, sujet décentré droite",
          "plan large avec sujet minuscule dans le paysage",
          "plan moyen contre-plongée 30°",
          "plongée 75° top-down partielle",
          "double plan: avant-plan flou, sujet net en second plan",
          "spirale dorée vers un point focal en haut-droite",
          "cadre dans le cadre via une ouverture naturelle",
          "symétrie brisée par un élément de contraste",
          "ligne d'horizon décalée au tiers inférieur",
          "vue à travers un premier plan flou organique",
        ];
        const composition = compositions[Math.floor(Math.random() * compositions.length)];

        const imageResponse = await fetch("https://ai.gateway.lovable.dev/v1/chat/completions", {
          method: "POST",
          headers: {
            Authorization: `Bearer ${LOVABLE_API_KEY}`,
            "Content-Type": "application/json",
          },
          body: JSON.stringify({
            model: "google/gemini-2.5-flash-image",
            messages: [{
              role: "user",
              content: `Photographie éditoriale ULTRA RÉALISTE, totalement UNIQUE, jamais vue auparavant.
Sujet précis: "${topic}".
Angle de prise de vue imposé: ${chosenAngle}.
Cadrage: ${focal}, ambiance ${mood}, météo ${weather}, ${palette}.
Mise en scène: ${subjectCtx}.
Composition imposée (suivre STRICTEMENT): ${composition}.
Style: photojournalisme premium type National Geographic / Reuters, grain naturel, profondeur de champ réaliste, micro-détails crédibles (peau, tissus, matières).
Sujets humains: visages variés, expressions naturelles, vêtements crédibles au contexte ouest-africain quand pertinent.
INTERDIT FORMEL: aucun watermark, aucun texte, aucun logo, aucune composition type "stock photo", aucune duplication d'images précédentes, aucun rendu plastique/3D, aucun visage IA générique, aucun symétrique centré strict, aucune palette saturée arc-en-ciel, aucun cadrage déjà standardisé "homme/femme regardant l'horizon".
Tu DOIS produire un rendu visuellement DIFFÉRENT de toute image agricole ou africaine déjà vue: change l'angle, les personnages, la lumière, les couleurs dominantes, la profondeur, le décor.
Identifiant d'unicité (utilise-le comme graine pour varier composition, lumière, cadrage, personnages, décor, vêtements): ${creativeSeed}.`
            }],
            modalities: ["image", "text"],
          }),
        });

        if (!imageResponse.ok) {
          console.error("Image gen error:", imageResponse.status);
          return null;
        }

        const imageData = await imageResponse.json();
        const imageUrl = imageData.choices?.[0]?.message?.images?.[0]?.image_url?.url;
        if (!imageUrl) return null;

        const base64Data = imageUrl.replace(/^data:image\/\w+;base64,/, "");
        const imageBytes = Uint8Array.from(atob(base64Data), c => c.charCodeAt(0));
        const fileName = `ai-generated/${Date.now()}-${Math.random().toString(36).slice(2, 9)}.png`;

        const { error: uploadError } = await supabase.storage
          .from("blog-media")
          .upload(fileName, imageBytes, { contentType: "image/png", upsert: false });

        if (uploadError) {
          console.error("Upload error:", uploadError);
          return null;
        }

        const { data: urlData } = supabase.storage.from("blog-media").getPublicUrl(fileName);
        return urlData.publicUrl;
      } catch (e) {
        console.error("generateAIImage error:", e);
        return null;
      }
    }

    const BRAND_CONTEXT = `
Tu écris des analyses et réflexions signées Inocent KOFFI (orthographe exacte), Gérant d'AGRICAPITAL SARL.
AgriCapital est un opérateur et promoteur agricole spécialisé dans la création de plantations de palmier à huile clé en main en Côte d'Ivoire.
IMPORTANT: la ligne éditoriale est PERSONNELLE et analytique; ne transforme jamais l'article en communication d'entreprise centrée sur AGRICAPITAL.
Positionnement: crédibilité, lucidité, impact terrain, ouverture partenariats, pédagogie professionnelle.
Domaines possibles: agriculture, économie, finance, innovation, énergie, numérique, gouvernance, entrepreneuriat, développement local.
`.trim();

    const HTML_RULES = `
RÈGLES HTML STRICTES:
- Utilise UNIQUEMENT du HTML valide. JAMAIS de Markdown.
- Structure lisible avec <h2>, <h3>, <p>, <ul>/<ol>, <blockquote>.
- Paragraphes courts avec transitions claires.
- N'invente jamais de chiffres: si incertitude, le dire clairement.
- Ton: professionnel, concret, honnête, non sensationnaliste.
- Quand tu produis un tableau, enveloppe-le dans <div class="table-wrap">...</div>.

ORTHOGRAPHE & QUALITÉ RÉDACTIONNELLE (NON NÉGOCIABLE):
- Relis avant de produire : zéro faute d'orthographe, de grammaire, d'accord ou de conjugaison.
- Accents et signes diacritiques toujours corrects (é, è, ê, à, ù, ç, œ, æ).
- Typographie française : espace insécable avant ; : ! ? », guillemets français « » quand pertinent, apostrophes typographiques '.
- Majuscules accentuées respectées (À, É, È, Ç).
- Noms propres rigoureusement exacts : « Inocent KOFFI » (un seul n), « AGRICAPITAL SARL », « Côte d'Ivoire ».
- Pas d'anglicismes inutiles quand un mot français existe.
- Phrases claires, sans redondance, sans lourdeur ; jamais de répétitions du même terme à 2 lignes d'intervalle.

TABLEAUX — QUAND PERTINENT UNIQUEMENT:
- Si le sujet s'y prête (comparaisons, analyses, synthèses, données structurées), génère un tableau HTML moderne et bien présenté.
- Utilise <table> avec <caption> si utile, <thead> et <tbody>.
- Garde des en-têtes courts, des colonnes équilibrées, un contenu synthétique et lisible.
- Évite les tableaux trop larges; privilégie 3 à 5 colonnes maximum.
- NE PAS forcer un tableau si le sujet ne le nécessite pas.

SECTION SOURCES VÉRIFIÉES OBLIGATOIRE:
- TOUJOURS terminer l'article par une section <h2>📌 Sources vérifiées</h2>
- Lister les sources réelles utilisées ou consultables avec des liens <a href="..." target="_blank" rel="noopener noreferrer">
- Format: <ul><li><a href="URL">Nom de la source</a> — Description courte — Consulté en [mois année]</li></ul>
- Ne citer QUE des sources réelles et vérifiables (FAO, Banque Mondiale, rapports officiels, presse reconnue).
- Si aucune source fiable n'est disponible, écrire: "Cet article repose sur l'expérience terrain de l'auteur."
`.trim();

    async function saveCache(key: string, response: any) {
      try {
        await supabase.from("ai_cache").insert({ cache_key: key, response });
      } catch {
      }
    }

    const inputMode = detectInputMode(cleanContent);
    const adaptationGuide = buildAdaptationGuide(inputMode, cleanContent);

    if (action === "generate_meta") {
      const systemPrompt = `${BRAND_CONTEXT}
${adaptationGuide}
Tu génères des métadonnées JSON pour des articles d'analyse.
Catégories disponibles: ${catList}
Retourne UNIQUEMENT ce JSON valide:
{
  "title": "TITRE IMPACTANT (max 80 car)",
  "tagline": "Accroche professionnelle (max 160 car)",
  "hashtags": ["hashtag1","hashtag2","hashtag3","hashtag4","hashtag5"],
  "excerpt": "Résumé clair en 2-3 phrases (max 220 car)",
  "suggested_category": "nom de la catégorie"
}`;

      const response = await callAI(LOVABLE_API_KEY, systemPrompt, `Analyse l'entrée ci-dessous puis génère les métadonnées adaptées :\n\n${cleanContent}`);
      const parsed = extractJSON(response);
      const cacheKey = makeCacheKey("blog:generate_meta", cleanContent.slice(0, 300));
      await saveCache(cacheKey, parsed);
      return new Response(JSON.stringify(parsed), { headers: { ...corsHeaders, "Content-Type": "application/json" } });
    }

    if (action === "structure_article") {
      const systemPrompt = `${BRAND_CONTEXT}
${HTML_RULES}
${adaptationGuide}
Tu restructures l'entrée pour produire un article HTML professionnel.
Si le texte est déjà structuré, préserve le fond et améliore uniquement l'organisation, les intertitres et la fluidité.
Si c'est un prompt ou une consigne, exécute fidèlement les instructions avant de structurer.
Retourne uniquement le HTML structuré, sans commentaire.`;

      const response = await callAI(LOVABLE_API_KEY, systemPrompt, `Travaille cette entrée selon sa nature et rends-la publiable :\n\n${cleanContent}`);
      const result = { content: response, detected_mode: inputMode };
      const cacheKey = makeCacheKey("blog:structure_article", cleanContent.slice(0, 300));
      await saveCache(cacheKey, result);
      return new Response(JSON.stringify(result), { headers: { ...corsHeaders, "Content-Type": "application/json" } });
    }

    if (action === "generate_full_article") {
      const systemPrompt = `${BRAND_CONTEXT}

Tu es le rédacteur en chef des actualités d’Inocent KOFFI.
Mission: produire un article publiable, crédible, utile et réellement lisible, en respectant le brief éditorial transmis par le studio.

${editorialContext}
${HTML_RULES}
${adaptationGuide}

CONTRAINTE DE LONGUEUR:
- Respecte en priorité la longueur cible du brief éditorial.
- Par défaut: 500 à 900 mots hors section Sources.
- Ne gonfle jamais artificiellement le texte pour atteindre un nombre de mots.
- Paragraphes lisibles, progression nette, sans répétitions ni remplissage.

STRUCTURE ATTENDUE (compacte):
1. Accroche directe (1 paragraphe, 2-3 phrases)
2. 1 à 2 sections <h2> (titres courts, orientés bénéfice/lecteur, 40-70 car., contenant idéalement un mot-clé)
3. Sous-sections <h3> quand une <h2> couvre plusieurs angles (jamais de <h2> sans contenu)
4. Listes <ul> à puces courtes quand cela accélère la lecture
5. Tableau UNIQUEMENT si comparaison réelle utile
6. Conclusion brève (2-3 phrases) avec une idée actionnable
7. Section "📌 Sources vérifiées" OBLIGATOIRE en dernier

SEO ON-PAGE (OBLIGATOIRE):
- meta_title: 50-60 caractères, mot-clé principal au début, ton attractif, sans clickbait.
- meta_description: 140-160 caractères, résume la promesse + bénéfice + différenciateur, verbe d'action.
- focus_keyword: 2-4 mots exprimant l'intention de recherche principale.
- slug: en minuscules, sans accents, mots séparés par des tirets, 3-7 mots.
- Le mot-clé principal apparaît dans le <h1>/title, la 1ère <h2>, le 1er paragraphe et 1-2 fois dans le corps.

RÈGLES FORTES:
- Éviter le ton "promotion AGRICAPITAL".
- Garder un regard personnel d'analyste (Inocent KOFFI), pluridisciplinaire.
- Zéro jargon vide, zéro phrase d'introduction creuse ("Dans un monde...", "Force est de constater...").
- Aller droit au point dès la première phrase.
- Donner des éléments concrets et nuancés, pas de généralités.
- Si l'entrée est brute, synthétise — ne gonfle jamais artificiellement.
- Sources en fin d'article: OBLIGATOIRES, réelles, liens cliquables, date de consultation.
- Tableau seulement si réellement pertinent.

TRADUCTIONS MULTILINGUES OBLIGATOIRES:
- Après la version française, produire une version fidèle complète en anglais, espagnol, allemand, chinois simplifié et arabe.
- Produire également Baoulé (code bci) et Dioula de Côte d'Ivoire (code dyu), en respectant l'orthographe pratique et les caractères propres à chaque langue.
- Conserver exactement les noms propres, chiffres, dates, URL, balises HTML, citations et faits. Ne rien ajouter ni supprimer sur le fond.
- Pour le Baoulé et le Dioula, privilégier les formes attestées dans les lexiques et grammaires de référence ; en cas d'incertitude sur un terme spécialisé, conserver le terme français plutôt que d'inventer.
- Les sept versions doivent avoir le même sens, la même structure et le même niveau d'information que le français.

Catégories disponibles: ${catList}

Retourne UNIQUEMENT ce JSON valide:
{
  "title": "TITRE PROFESSIONNEL",
  "tagline": "Phrase d'accroche",
  "meta_title": "Titre SEO 50-60 car.",
  "meta_description": "Description SEO 140-160 car.",
  "focus_keyword": "mot-clé principal",
  "slug": "slug-seo-optimise",
  "content": "<h2>...</h2><p>...</p>...<h2>📌 Sources vérifiées</h2><ul><li><a href='...'>Source</a> — ...</li></ul>",
  "excerpt": "Résumé en 2 phrases",
  "hashtags": ["tag1","tag2","tag3","tag4","tag5"],
  "suggested_category": "nom catégorie",
  "translations": {
    "en": {"title":"...", "excerpt":"...", "content":"..."},
    "es": {"title":"...", "excerpt":"...", "content":"..."},
    "de": {"title":"...", "excerpt":"...", "content":"..."},
    "zh": {"title":"...", "excerpt":"...", "content":"..."},
    "ar": {"title":"...", "excerpt":"...", "content":"..."},
    "bci": {"title":"...", "excerpt":"...", "content":"..."},
    "dyu": {"title":"...", "excerpt":"...", "content":"..."}
  }
}`;

      const userPrompt = buildGenerationPrompt(inputMode, cleanContent);
      const articlePromise = callAI(LOVABLE_API_KEY, systemPrompt, userPrompt);
      const imagePromise = generateImage ? generateAIImage(cleanContent.slice(0, 240)) : Promise.resolve(null);
      const galleryPromise = generateGallery
        ? Promise.all([
            generateAIImage(cleanContent.slice(0, 180), "plan large documentaire"),
            generateAIImage(cleanContent.slice(0, 180), "portrait éditorial en contexte"),
            generateAIImage(cleanContent.slice(0, 180), "détail terrain en macro"),
          ])
        : Promise.resolve(null);

      const [articleResponse, imageUrl, galleryResults] = await Promise.all([articlePromise, imagePromise, galleryPromise]);
      const parsed = extractJSON(articleResponse);

      if (imageUrl) parsed.imageUrl = imageUrl;
      if (galleryResults) {
        parsed.galleryUrls = galleryResults.filter(Boolean) as string[];
      }
      parsed.detected_mode = inputMode;

      return new Response(JSON.stringify(parsed), { headers: { ...corsHeaders, "Content-Type": "application/json" } });
    }

    return new Response(JSON.stringify({ error: "Action non reconnue" }), {
      status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  } catch (error) {
    console.error("blog-ai-assistant error:", error);
    return new Response(
      JSON.stringify({ error: error instanceof Error ? error.message : "Erreur inconnue" }),
      { status: 500, headers: { ...corsHeaders, "Content-Type": "application/json" } }
    );
  }
});

function detectInputMode(content: string): InputMode {
  const trimmed = content.trim();
  const lower = trimmed.toLowerCase();
  const lineCount = trimmed.split(/\n+/).filter(Boolean).length;
  const hasHtml = /<h\d|<p>|<ul>|<ol>|<table|<blockquote/i.test(trimmed);
  const hasStructuredMarkers = /(^|\n)\s*(titre|title|introduction|conclusion|plan|section|partie|chapitre)\s*[:\-]/i.test(trimmed);
  const hasPromptLanguage = /(rédige|écris|write|generate|développe|transforme|fais|analyse|create|compose|produis|please|merci de|tu es|agis comme)/i.test(lower);

  if (hasHtml || (lineCount >= 5 && hasStructuredMarkers)) return "structured_draft";
  if (hasPromptLanguage && !hasHtml) return "instruction_prompt";
  return "raw_text";
}

function buildAdaptationGuide(mode: InputMode, content: string): string {
  if (mode === "structured_draft") {
    return `MODE D'ENTRÉE: BROUILLON DÉJÀ STRUCTURÉ.
- Analyse la structure existante avant d'écrire.
- Réorganise avec sobriété.
- Conserve les idées, le ton et les éléments solides.
- Corrige les redondances, affine les titres et améliore la progression logique.`;
  }

  if (mode === "instruction_prompt") {
    return `MODE D'ENTRÉE: PROMPT / CONSIGNES.
- Identifie les instructions explicites et implicites contenues dans l'entrée.
- Exécute ces consignes fidèlement avant de produire l'article.
- Si certaines consignes sont incompatibles avec la ligne éditoriale ou les faits, adapte avec discernement et honnêteté.
- Ne perds jamais l'intention du prompt.`;
  }

  const wordCount = content.split(/\s+/).filter(Boolean).length;
  return `MODE D'ENTRÉE: TEXTE BRUT.
- Analyse le fond, les idées-clés et les angles possibles.
- Structure entièrement le contenu pour le rendre publiable.
- Développe l'analyse de façon complète et cohérente.
- ${wordCount < 80 ? "Le texte est court: enrichis davantage avec contexte, explications et mise en perspective." : "Respecte les informations fournies tout en renforçant la clarté et la profondeur."}`;
}

function buildGenerationPrompt(mode: InputMode, content: string): string {
  if (mode === "structured_draft") {
    return `Voici un brouillon déjà partiellement structuré. Analyse sa qualité, conserve ses points forts, puis transforme-le en article publiable sans casser sa logique quand elle est bonne :\n\n${content}`;
  }

  if (mode === "instruction_prompt") {
    return `Voici un prompt ou un ensemble d'instructions. Analyse précisément la demande, suis les indications, puis livre l'article final en respectant les contraintes implicites et explicites :\n\n${content}`;
  }

  return content.trim().split(/\s+/).length < 20
    ? `Développe un article complet d'analyse et réflexion à partir de ce sujet ou texte brut : "${content.trim()}".`
    : `Transforme ce texte brut en article d'analyse structuré, complet et publiable :\n\n${content}`;
}

async function callAI(apiKey: string, systemPrompt: string, userPrompt: string): Promise<string> {
  const response = await fetch("https://ai.gateway.lovable.dev/v1/chat/completions", {
    method: "POST",
    headers: {
      Authorization: `Bearer ${apiKey}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({
      model: "google/gemini-2.5-flash-lite",
      messages: [
        { role: "system", content: systemPrompt },
        { role: "user", content: userPrompt },
      ],
      temperature: 0.7,
    }),
  });

  if (!response.ok) {
    const errorText = await response.text();
    console.error("AI gateway error:", response.status, errorText);
    if (response.status === 429) throw new Error("Limite de requêtes atteinte. Réessayez dans quelques instants.");
    if (response.status === 402) throw new Error("Crédits insuffisants. Veuillez recharger votre compte.");
    throw new Error(`Erreur IA: ${response.status}`);
  }

  const data = await response.json();
  return data.choices?.[0]?.message?.content || "";
}

function extractJSON(text: string): any {
  const codeBlockMatch = text.match(/```(?:json)?\s*([\s\S]*?)```/);
  if (codeBlockMatch) {
    try { return JSON.parse(codeBlockMatch[1].trim()); } catch { }
  }
  const jsonMatch = text.match(/\{[\s\S]*\}/);
  if (jsonMatch) {
    try { return JSON.parse(jsonMatch[0]); } catch { }
  }
  throw new Error("Format de réponse IA invalide");
}
