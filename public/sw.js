const CACHE_NAME = "agricapital-crm-v162";
const CACHE_PREFIX = "agricapital-crm-";
const OFFLINE_DB = "agricapital_offline";
const OFFLINE_DB_VERSION = 18;
const HTTP_QUEUE_STORE = "http_mutations";
const OFFLINE_DOCUMENTS = [
  "/contrats/Prestation_Commerciale.pdf",
  "/contrats/Prestation_Technique.pdf",
  "/contrats/Prestation_Mobilisation_Fonciere.pdf",
  "/ocr/tesseract.min.js",
  "/ocr/worker.min.js",
  "/ocr/tesseract-core-simd-lstm.wasm.js",
  "/ocr/tesseract-core-simd.js",
  "/ocr/tesseract-core-simd.wasm",
  "/ocr/tesseract-core.js",
  "/ocr/tesseract-core.wasm",
  "/ocr/tesseract-core-simd-lstm.wasm",
  "/ocr/tesseract-core-lstm.wasm.js",
  "/ocr/tesseract-core-lstm.wasm",
  "/ocr/lang/fra.traineddata.gz",
];
const SHELL_URLS = ["/", "/index.html", "/manifest-crm.json?v=20261230-v401", "/asset-manifest.json", "/icons/icon-crm-square.svg?v=20261230-v401", "/apple-touch-icon.png?v=20261230-v401"];
const FONT_HOSTS = new Set(["fonts.googleapis.com", "fonts.gstatic.com"]);

self.addEventListener("install", (event) => {
  event.waitUntil((async () => {
    const cache = await caches.open(CACHE_NAME);

    // Le shell HTML est OBLIGATOIRE. Un nouveau worker ne doit jamais s'activer
    // après une installation réseau partielle et supprimer le dernier cache valide.
    // On tente d'abord index.html, puis la racine (fallback SPA Vercel).
    let shellResponse = null;
    for (const shellUrl of ["/index.html", "/"]) {
      try {
        const candidate = await fetch(shellUrl, { cache: "no-store", redirect: "follow" });
        const contentType = candidate.headers.get("content-type") || "";
        if (candidate.ok && /text\/html/i.test(contentType)) {
          shellResponse = candidate;
          break;
        }
      } catch { /* Essayer l'autre URL du shell. */ }
    }
    if (!shellResponse) {
      await caches.delete(CACHE_NAME);
      throw new Error("Installation annulée : shell AgriCapital indisponible, ancien cache conservé.");
    }
    await cache.put("/index.html", shellResponse.clone());
    await cache.put("/", shellResponse.clone());

    // Les ressources secondaires sont facultatives : elles ne doivent pas empêcher
    // l'application de démarrer ni invalider le shell précédemment installé.
    await Promise.all(SHELL_URLS.filter((url) => url !== "/" && url !== "/index.html").map(async (url) => {
      try {
        const response = await fetch(url, { cache: "reload" });
        if (response.ok) await cache.put(url, response);
      } catch { /* Réessai au prochain démarrage en ligne. */ }
    }));

    // Contrats et moteur OCR locaux : disponibles immédiatement, y compris hors ligne.
    await Promise.all(OFFLINE_DOCUMENTS.map(async (url) => {
      try {
        const response = await fetch(url, { cache: "reload" });
        if (response.ok) await cache.put(url, response);
      } catch { /* La ressource sera retentée lors d'une prochaine installation en ligne. */ }
    }));

    // Cache the exact JS/CSS bundles referenced by the current HTML so the
    // first offline launch does not depend on a later lazy network request.
    try {
      const htmlResponse = await cache.match("/index.html");
      const html = htmlResponse ? await htmlResponse.text() : "";
      const urls = new Set();
      for (const match of html.matchAll(/(?:src|href)=["']([^"']+)["']/g)) {
        try {
          const asset = new URL(match[1], self.location.origin);
          if (asset.origin === self.location.origin || FONT_HOSTS.has(asset.hostname)) {
            if (asset.origin !== self.location.origin || /\.(?:js|mjs|css|woff2?|ttf|otf)(?:$|\?)/i.test(asset.pathname)) urls.add(asset.href);
          }
        } catch { /* Ignore invalid HTML references. */ }
      }
      await Promise.all(Array.from(urls).map(async (url) => {
        try {
          const response = await fetch(url, { cache: "reload" });
          if (response.ok || response.type === "opaque") await cache.put(url, response);
        } catch { /* Runtime caching will retry later. */ }
      }));
    } catch { /* Keep the minimal shell if bundle discovery fails. */ }

    // Précharger aussi tous les chunks JavaScript/CSS référencés par le manifeste
    // Vite : les écrans chargés en lazy-loading restent ouvrables après coupure.
    // On limite la concurrence et une ressource manquante ne bloque pas l'installation.
    try {
      const manifestResponse = await cache.match("/asset-manifest.json");
      if (manifestResponse) {
        const manifest = await manifestResponse.json();
        const entries = Object.values(manifest).filter((entry) => entry && typeof entry === "object");
        const assets = new Set();
        // Cache TOUS les chunks du build, pas seulement les imports du premier écran.
        // Ainsi les pages React chargées à la demande (dynamic imports) sont aussi
        // disponibles après installation, sans que l'utilisateur les ouvre une par une.
        for (const entry of entries) {
          const files = [entry.file, ...(entry.css || []), ...(entry.assets || [])];
          for (const file of files) {
            if (typeof file !== "string" || !/\.(?:js|mjs|css|woff2?|ttf|otf|png|jpe?g|svg|webp|ico|mp3)$/i.test(file.split("?")[0])) continue;
            try {
              const asset = new URL(file.startsWith("/") ? file : "/" + file, self.location.origin);
              if (asset.origin === self.location.origin) assets.add(asset.href);
            } catch { /* Ignorer les références de manifeste invalides. */ }
          }
        }
        const urls = Array.from(assets);
        // Un échec isolé ne bloque pas l'installation du PWA; il sera retenté
        // lors de la prochaine activation en ligne.
        const concurrency = 4;
        for (let offset = 0; offset < urls.length; offset += concurrency) {
          await Promise.all(urls.slice(offset, offset + concurrency).map(async (url) => {
            try {
              if (await cache.match(url)) return;
              const response = await fetch(url, { cache: "reload" });
              if (response.ok) await cache.put(url, response);
            } catch { /* Une ressource indisponible ne bloque pas les autres. */ }
          }));
        }
      }
    } catch { /* Le shell et les bundles directement référencés restent disponibles. */ }
  })());
});

self.addEventListener("activate", (event) => {
  event.waitUntil((async () => {
    const current = await caches.open(CACHE_NAME);
    const shell = await current.match("/index.html") || await current.match("/");
    // Garder les deux générations précédentes : des onglets déjà ouverts
    // peuvent encore demander un chunk Vite de leur ancien HTML après activation.
    if (shell) {
      const keys = (await caches.keys())
        .filter((key) => key.startsWith(CACHE_PREFIX))
        .sort((a, b) => Number(b.match(/v(\d+)$/)?.[1] || 0) - Number(a.match(/v(\d+)$/)?.[1] || 0));
      const keep = new Set([CACHE_NAME, ...keys.filter((key) => key !== CACHE_NAME).slice(0, 2)]);
      await Promise.all(keys.filter((key) => !keep.has(key)).map((key) => caches.delete(key)));
    }
    await self.clients.claim();
  })());
});

function compactPushPresentation(payload) {
 const data=payload?.data||{}, type=String(payload?.type||data.type||data.notification_type||"").toLowerCase();
 const titleRaw=String(payload?.title||"").toLowerCase(), bodyRaw=String(payload?.body||payload?.message||"");
 const isMail=/mail|email|courriel/.test(type+" "+titleRaw);
 const isClient=/client|portail/.test(type)||data.source==="portail_messages"||Boolean(data.client_id||data.sender_client_id);
 const isMessage=/message|conversation/.test(type+" "+titleRaw)||isClient;
 const senderValue=data.sender_name||data.from_name||data.sender||data.expediteur||data.email_from||data.author_name||data.nom_expediteur;
 let sender=senderValue?String(senderValue):"";
 if(!sender){const m=bodyRaw.match(/(?:de|from|expéditeur)\s*[:：-]\s*([^\n|,;]+)/i);if(m)sender=m[1].trim();else{const a=bodyRaw.match(/^\s*([^<\n]{2,70})\s*<[^>]+>/);if(a)sender=a[1].trim();}}
 sender=sender.replace(/<[^>]*>/g,"").replace(/[()“”"']/g,"").replace(/\s+/g," ").trim().slice(0,48);
 const n=Number(data.unread_count??data.unreadCount??data.count??data.total_count??payload.unreadCount??payload.badgeCount??payload.badge_count??1), count=Number.isFinite(n)&&n>0?Math.min(99,Math.floor(n)):1;
 if(isMail)return{title:"Nouveau mail",body:sender?count+" · "+sender:String(count)};
 if(isMessage)return{title:isClient?"Nouveau message client":"Nouveau message interne",body:sender?count+" · "+sender:String(count)};
 const labels=[[/paiement|payment/,"Nouveau paiement"],[/prospect|lead/,"Nouveau prospect"],[/tache|task/,"Nouvelle tâche"],[/evenement|event|reunion/,"Nouvel événement"],[/document|contrat/,"Nouveau document"],[/appel|call/,"Nouvel appel"],[/rappel|reminder/,"Nouveau rappel"]];
 const matched=labels.find(([pattern])=>pattern.test(type+" "+titleRaw));
 const title=matched?matched[1]:String(payload?.title||"Nouvelle notification").replace(/^AgriCapital\s*[-:|·]*\s*/i,"").slice(0,44);
 const actor=sender||String(data.actor_name||data.created_by_name||"").trim();
 return{title,body:actor?count+" · "+actor.slice(0,48):String(count)};
}
self.addEventListener("push", (event) => {
  event.waitUntil((async () => {
    let payload = {};
    try { payload = event.data ? event.data.json() : {}; }
    catch { payload = { body: event.data?.text?.() || "" }; }
    const openClients = await self.clients.matchAll({ type: "window", includeUncontrolled: true });
    const id = payload.notificationId || payload.id || payload.tag || "general";
    const isIncomingCall = Boolean(payload.data?.call_room_id) || payload.type === "internal_call_incoming" || payload.data?.type === "internal_call_incoming";
    // A foreground tab may miss its Realtime event. Keep the native call alert
    // as a fallback; ordinary notifications remain suppressed while the app is visible.
    if (isIncomingCall) {
      for (const client of openClients) {
        try { client.postMessage({ type: "INCOMING_CALL_PUSH", payload }); } catch { /* Client indisponible. */ }
      }
    }
    if (!isIncomingCall && openClients.some((client) => client.visibilityState === "visible")) return;
    const unreadCount = Number(payload.unreadCount ?? payload.badgeCount ?? payload.badge_count);
    if (Number.isFinite(unreadCount) && unreadCount > 0 && self.navigator && typeof self.navigator.setAppBadge === "function") {
      await self.navigator.setAppBadge(unreadCount).catch(() => undefined);
    }
    const presentation = compactPushPresentation(payload);
    await self.registration.showNotification(presentation.title, {
      body: presentation.body,
      icon: payload.icon || "/icons/icon-crm-square.svg?v=20261230-v401",
      badge: payload.badge || "/images/Logo%20%20AgriCapital%20-360%C2%B0.png?v=20261023-official",
      tag: isIncomingCall ? "agricapital-incoming-call-" + (payload.data?.call_room_id || id) : "agricapital-notification-" + id,
      renotify: isIncomingCall,
      requireInteraction: isIncomingCall,
      vibrate: isIncomingCall ? [500, 250, 500, 250, 700] : [120, 60, 120],
      silent: false,
      data: { ...(payload.data || {}), notificationId: payload.notificationId || payload.data?.notificationId || payload.data?.notification_id || payload.id || null, url: payload.url || payload.data?.url || payload.data?.route || "/" },
    });
  })());
});

self.addEventListener("notificationclick", (event) => {
  event.notification.close();
  const target = event.notification.data?.url || event.notification.data?.route || "/";
  event.waitUntil((async () => {
    const windows = await self.clients.matchAll({ type: "window", includeUncontrolled: true });
    let safeTarget = "/";
    try {
      const parsed = new URL(target, self.location.origin);
      if (parsed.origin === self.location.origin) safeTarget = parsed.pathname + parsed.search + parsed.hash;
    } catch { /* Stay on the AgriCapital 360 home route. */ }
    const notificationData = event.notification.data || {};
    const message = { type: "OPEN_NOTIFICATION", data: notificationData, notificationId: notificationData.notificationId || notificationData.notification_id || null, target: safeTarget };
    for (const client of windows) {
      if ("focus" in client) {
        try { client.postMessage(message); } catch { /* Client indisponible. */ }
        try { await client.navigate(safeTarget); } catch { /* The app message remains the navigation fallback. */ }
        await client.focus();
        return;
      }
    }
    if (self.clients.openWindow) {
      const opened = await self.clients.openWindow(safeTarget);
      if (opened) { try { opened.postMessage(message); } catch { /* Target URL still opens. */ } }
    }
  })());
});

self.addEventListener("message", (event) => {
  if (event.data?.type === "CLOSE_NOTIFICATION") {
    const notificationId = String(event.data.notificationId || "");
    if (notificationId) event.waitUntil((async () => {
      const shown = await self.registration.getNotifications();
      for (const notification of shown) {
        const storedId = String(notification.data?.notificationId || notification.data?.notification_id || "");
        if (storedId === notificationId || notification.tag === "agricapital-notification-" + notificationId) notification.close();
      }
    })());
  }
  if (event.data?.type === "SKIP_WAITING") self.skipWaiting();
  if (event.data?.type === "RUN_OFFLINE_SYNC") event.waitUntil(runBackgroundHttpSync());
});

// Background Sync can replay REST mutations even after all application tabs close.
// File uploads and the legacy business queue still resume in the application when it wakes.
self.addEventListener("sync", (event) => {
  if (event.tag === "agricapital-http-mutations") event.waitUntil(runBackgroundHttpSync());
});

function openOfflineDb() {
  return new Promise((resolve, reject) => {
    const request = indexedDB.open(OFFLINE_DB, OFFLINE_DB_VERSION);
    request.onupgradeneeded = (event) => {
      // If the worker runs before the first app visit, initialize the same
      // stores as the app so a future app upgrade never encounters a partial DB.
      const db = event.target.result;
      const stores = [
        "clients","acquisitions","plantations","paiements","offres","districts","regions","departements","sous_prefectures","villages","leads","prospects","lead_relances","proprietaires_terres","parcelles","rapports_visites_techniques","rapports_visites_medias","cartes_personnel","offline_files","sync_queue","auth_cache","meta","profiles","user_roles","role_permissions","departements_entreprise","app_roles","offre_formulaire_etapes","offre_formulaire_documents","offre_formulaire_contrats","conventions_foncieres","lots_hectares","documents_acquisition","documents_convention","client_cotitulaires_mandataires","portail_messages","finance_transactions","finance_expenses","finance_associates","finance_salary_profiles","finance_payroll_runs","finance_payroll_items","commissions","portefeuilles","portefeuille_versements","portefeuille_versement_lignes","interventions_techniques","tickets","tickets_techniques","beneficiaire_attributions","acquisitions_brouillon","http_cache","http_mutations"
      ];
      for (const name of stores) {
        if (db.objectStoreNames.contains(name)) continue;
        if (name === "sync_queue" || name === "http_mutations") {
          const store = db.createObjectStore(name, { keyPath: "id", autoIncrement: true });
          store.createIndex("createdAt", "createdAt");
          store.createIndex("status", "status");
          if (name === "sync_queue") store.createIndex("timestamp", "timestamp");
        } else if (name === "auth_cache" || name === "meta" || name === "http_cache") {
          db.createObjectStore(name, { keyPath: "key" });
        } else {
          const store = db.createObjectStore(name, { keyPath: "id" });
          store.createIndex("updated_at", "updated_at");
        }
      }
      const tx = event.target.transaction;
      const rewriteLegacy = (value) => JSON.parse(JSON.stringify(value)
        .replaceAll("client_souscriptions", "acquisitions")
        .replaceAll("souscription_id", "acquisition_id")
        .replaceAll("create_client_souscription", "create_client_acquisition")
        .replaceAll("subscription_current_payment_state", "acquisition_current_payment_state"));
      const legacyName = "client_souscriptions";
      if (tx && db.objectStoreNames.contains(legacyName) && db.objectStoreNames.contains("acquisitions")) {
        const oldStore = tx.objectStore(legacyName);
        const newStore = tx.objectStore("acquisitions");
        const rows = oldStore.getAll();
        rows.onsuccess = () => {
          for (const row of rows.result || []) newStore.put(rewriteLegacy(row));
          db.deleteObjectStore(legacyName);
        };
      }
      if (tx) {
        for (const storeName of ["sync_queue", "http_mutations", "http_cache"]) {
          if (!db.objectStoreNames.contains(storeName)) continue;
          const store = tx.objectStore(storeName);
          const cursorRequest = store.openCursor();
          cursorRequest.onsuccess = () => {
            const cursor = cursorRequest.result;
            if (!cursor) return;
            const oldValue = cursor.value;
            const newValue = rewriteLegacy(oldValue);
            if (JSON.stringify(oldValue) !== JSON.stringify(newValue)) {
              if (storeName === "http_cache" && newValue.key !== oldValue.key) {
                store.put(newValue);
                cursor.delete();
              } else {
                cursor.update(newValue);
              }
            }
            cursor.continue();
          };
        }
      }
    };
    request.onsuccess = () => resolve(request.result);
    request.onerror = () => reject(request.error);
  });
}

function txRequest(db, storeName, mode, action) {
  return new Promise((resolve, reject) => {
    const tx = db.transaction(storeName, mode);
    const store = tx.objectStore(storeName);
    let request;
    let result;
    try { request = action(store); }
    catch (error) { reject(error); return; }
    request.onsuccess = () => { result = request.result; };
    request.onerror = () => reject(request.error);
    tx.oncomplete = () => resolve(result);
    tx.onerror = () => reject(tx.error || new Error("IndexedDB transaction failed"));
    tx.onabort = () => reject(tx.error || new Error("IndexedDB transaction aborted"));
  });
}

async function runBackgroundHttpSync() {
  const lockManager = self.navigator && self.navigator.locks;
  if (lockManager && typeof lockManager.request === "function") {
    return lockManager.request("agricapital-http-queue-flush", { mode: "exclusive" }, () =>
      runBackgroundHttpSyncUnlocked()
    );
  }
  return runBackgroundHttpSyncUnlocked();
}

async function runBackgroundHttpSyncUnlocked() {
  let db;
  try { db = await openOfflineDb(); } catch { return; }
  let rows = [];
  try { rows = await txRequest(db, HTTP_QUEUE_STORE, "readonly", (store) => store.getAll()); }
  catch { db.close(); return; }

  const now = Date.now();
  // Récupérer les mutations abandonnées si le navigateur a arrêté le worker
  // au milieu d'un envoi. Les entrées anciennes sans syncStartedAt sont récupérées aussi.
  for (const item of rows) {
    if (item.status === "syncing" && (!item.syncStartedAt || now - item.syncStartedAt > 120_000)) {
      item.status = "pending";
      item.syncStartedAt = undefined;
      item.nextRetryAt = 0;
      try { await txRequest(db, HTTP_QUEUE_STORE, "readwrite", (store) => store.put(item)); } catch { /* reprise au prochain événement */ }
    }
  }
  const queue = rows.filter((item) =>
    (item.status === "pending" || item.status === "error") &&
    (!item.nextRetryAt || item.nextRetryAt <= now)
  ).sort((a, b) => a.createdAt - b.createdAt);

  let synced = 0;
  for (const item of queue) {
    if (!item.id) continue;
    try {
      // Claim the item before sending so a foreground tab does not replay it too.
      item.status = "syncing";
      item.syncStartedAt = Date.now();
      await txRequest(db, HTTP_QUEUE_STORE, "readwrite", (store) => store.put(item));

      const headers = new Headers(item.headers || {});
      headers.set("x-agri-offline-replay", "1");
      let url = item.url;
      if (String(item.method).toUpperCase() === "POST" && item.body) {
        try {
          const payload = JSON.parse(item.body);
          const values = Array.isArray(payload) ? payload : [payload];
          if (values.length && values.every((row) => row && typeof row === "object" && row.id)) {
            headers.set("prefer", [headers.get("prefer"), "resolution=merge-duplicates"].filter(Boolean).join(","));
            const parsedUrl = new URL(url);
            if (!parsedUrl.searchParams.has("on_conflict")) parsedUrl.searchParams.set("on_conflict", "id");
            url = parsedUrl.toString();
          }
        } catch { /* Preserve non-JSON mutations unchanged. */ }
      }

      const response = await fetch(url, { method: item.method, headers, body: item.body || undefined });
      if (response.ok) {
        await txRequest(db, HTTP_QUEUE_STORE, "readwrite", (store) => store.delete(item.id));
        synced++;
        continue;
      }
      const message = await response.clone().text().catch(() => response.statusText);
      const retries = (item.retries || 0) + 1;
      item.status = "error";
      item.retries = retries;
      item.error = message || ("HTTP " + response.status);
      item.syncStartedAt = undefined;
      item.nextRetryAt = Date.now() + Math.min(60 * 60 * 1000, 15_000 * 2 ** Math.min(retries, 8));
      await txRequest(db, HTTP_QUEUE_STORE, "readwrite", (store) => store.put(item));
      if (response.status >= 500 || response.status === 429) break;
    } catch (error) {
      const retries = (item.retries || 0) + 1;
      item.status = "error";
      item.retries = retries;
      item.error = String(error?.message || error || "Erreur réseau");
      item.syncStartedAt = undefined;
      item.nextRetryAt = Date.now() + Math.min(60 * 60 * 1000, 15_000 * 2 ** Math.min(retries, 8));
      try { await txRequest(db, HTTP_QUEUE_STORE, "readwrite", (store) => store.put(item)); } catch { /* retry on next sync */ }
      break;
    }
  }

  db.close();
  const clients = await self.clients.matchAll({ type: "window", includeUncontrolled: true });
  for (const client of clients) client.postMessage({ type: "OFFLINE_BACKGROUND_SYNC_COMPLETE", synced });
}


// Un seul gestionnaire Push est conservé afin d'éviter les notifications concurrentes.

self.addEventListener("fetch", (event) => {
  const request = event.request;
  if (request.method !== "GET") return;

  const url = new URL(request.url);
  const sameOrigin = url.origin === self.location.origin;
  const allowedFontHost = FONT_HOSTS.has(url.hostname);
  if (!sameOrigin && !allowedFontHost) return;

  if (sameOrigin && (
    url.pathname.startsWith("/api/") ||
    url.pathname.startsWith("/auth/") ||
    url.pathname.includes("/functions/")
  )) return;

  const isNavigation = request.mode === "navigate";
  const isStaticAsset = sameOrigin && (
    url.pathname.startsWith("/assets/") ||
    request.destination === "image" ||
    request.destination === "font" ||
    /\.(?:css|js|mjs|png|jpg|jpeg|gif|svg|webp|ico|woff2?|ttf|otf)$/i.test(url.pathname)
  );

  if (isNavigation) {
    event.respondWith((async () => {
      try {
        const response = await fetch(request, { cache: "no-store" });
        const contentType = response.headers.get("content-type") || "";
        // Un 5xx/404 ou une page d'erreur HTML ne remplace jamais le dernier shell.
        if (response.ok && /text\/html/i.test(contentType)) {
          const cache = await caches.open(CACHE_NAME);
          await cache.put("/index.html", response.clone());
          await cache.put("/", response.clone());
          return response;
        }
        if (response.status < 500 && response.status !== 404) return response;
      } catch { /* Le shell local prend le relais en cas de panne réseau. */ }

      const cacheNames = (await caches.keys()).filter((key) => key.startsWith(CACHE_PREFIX));
      const ordered = [CACHE_NAME, ...cacheNames.filter((key) => key !== CACHE_NAME).reverse()];
      for (const name of ordered) {
        const cache = await caches.open(name);
        const cached = await cache.match("/index.html") || await cache.match("/");
        if (cached) return cached;
      }

      // Dernier recours explicite, plutôt qu'une réponse texte qui ressemble à une panne serveur.
      return new Response(`<!doctype html><html lang="fr"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>AgriCapital 360</title><body style="font:16px system-ui;max-width:560px;margin:12vh auto;padding:24px;color:#183b2b"><h1>Connexion momentanément indisponible</h1><p>Le réseau ne permet pas de joindre AgriCapital et aucune version locale complète n'est disponible sur cet appareil.</p><p>Rétablissez votre connexion puis rechargez la page.</p><button onclick="location.reload()" style="padding:12px 18px">Réessayer</button></body></html>`, {
        status: 503,
        headers: { "Content-Type": "text/html; charset=utf-8", "Cache-Control": "no-store" },
      });
    })());
    return;
  }

  if (isStaticAsset || allowedFontHost) {
    event.respondWith((async () => {
      const cache = await caches.open(CACHE_NAME);
      const cached = await cache.match(request);
      const isScript = sameOrigin && (
        request.destination === "script" ||
        /\.(?:js|mjs)$/i.test(url.pathname)
      );

      // Les modules JavaScript sont toujours vérifiés sur le réseau en premier.
      // Un ancien chunk ne doit jamais prendre le pas sur le graphe de modules
      // publié avec le HTML courant. Le cache ne sert qu'en mode hors connexion.
      if (isScript) {
        const findPreviousChunk = async () => {
          const names = (await caches.keys())
            .filter((name) => name.startsWith(CACHE_PREFIX) && name !== CACHE_NAME)
            .sort((a, b) => Number(b.match(/v(\d+)$/)?.[1] || 0) - Number(a.match(/v(\d+)$/)?.[1] || 0));
          for (const name of names) {
            const previous = await (await caches.open(name)).match(request);
            if (previous) return previous;
          }
          return null;
        };
        try {
          const response = await fetch(request, { cache: "no-store" });
          const contentType = response.headers.get("content-type") || "";
          const isJavaScript = /(?:javascript|ecmascript)/i.test(contentType);
          if (response.ok && isJavaScript) {
            await cache.put(request, response.clone());
            return response;
          }
          if (response.status === 404) {
            const previous = await findPreviousChunk();
            if (previous) return previous;
          }
          if (cached && response.status >= 500) return cached;
          return response;
        } catch {
          if (cached) return cached;
          const previous = await findPreviousChunk();
          if (previous) return previous;
          throw new Error("Module JavaScript indisponible: " + url.pathname);
        }
      }

      if (cached && (url.pathname.startsWith("/assets/") || request.destination === "font" || allowedFontHost)) return cached;
      try {
        const response = await fetch(request);
        if (response.ok || response.type === "opaque") await cache.put(request, response.clone());
        return response;
      } catch {
        if (cached) return cached;
        if (request.destination === "image") return new Response("", { status: 504 });
        throw new Error("Ressource indisponible hors ligne: " + url.pathname);
      }
    })());
  }
});
