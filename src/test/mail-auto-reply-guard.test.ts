import { describe, expect, it } from "vitest";
import { classifyAutoReplyCandidate } from "../../api/mail-auto-reply-guard";

const parsed = (subject = "Demande de renseignements", headers: Record<string,string> = {}, text = "Bonjour, pourriez-vous me rappeler ?") => ({
  subject, text, html: false,
  from: { value: [{ address: "client@example.com", name: "Client" }] },
  headers: {
    get: (name: string) => headers[name.toLowerCase()] ?? null,
    has: (name: string) => Object.prototype.hasOwnProperty.call(headers, name.toLowerCase()),
  },
});

describe("filtrage intelligent du répondeur automatique", () => {
  it("autorise une correspondance individuelle sans signal automatique", () => {
    expect(classifyAutoReplyCandidate(parsed(), "client@example.com")).toBe("primary");
  });
  it.each(["no-reply", "noreply", "notifications", "newsletter", "marketing", "campaign", "promo", "mailer-daemon"])(
    "bloque l'adresse automatisée %s",
    (local) => expect(classifyAutoReplyCandidate(parsed(), local + "@example.com")).toBe("automated"),
  );
  it("bloque les en-têtes d'automatisation et de diffusion", () => {
    expect(classifyAutoReplyCandidate(parsed("Question", { "auto-submitted": "auto-generated" }), "client@example.com")).toBe("automated");
    expect(classifyAutoReplyCandidate(parsed("Question", { precedence: "bulk" }), "client@example.com")).toBe("automated");
    expect(classifyAutoReplyCandidate(parsed("Question", { "list-id": "campaign.example" }), "client@example.com")).toBe("automated");
    expect(classifyAutoReplyCandidate(parsed("Question", { "list-unsubscribe": "<https://example.com/unsubscribe>" }), "client@example.com")).toBe("automated");
  });
  it("bloque les domaines et noms d'expéditeur liés aux campagnes", () => {
    expect(classifyAutoReplyCandidate(parsed(), "alerts@marketing.example.com")).toBe("automated");
    const message = parsed();
    message.from.value[0].name = "AgriCapital Newsletter";
    expect(classifyAutoReplyCandidate(message, "contact@example.com")).toBe("automated");
  });
  it("exclut les campagnes et met en attente les messages ambigus", () => {
    expect(classifyAutoReplyCandidate(parsed("Offre spéciale de fin d'année", {}, "Découvrez nos nouveautés. Cliquez pour vous désabonner."), "contact@example.com")).toBe("promotions");
    expect(classifyAutoReplyCandidate(parsed("Offre spéciale", {}, "Bonjour, je vous écris personnellement."), "contact@example.com")).toBe("uncertain");
  });
  it("bloque les notifications et messages de livraison", () => {
    expect(classifyAutoReplyCandidate(parsed("Notification automatique de paiement"), "client@example.com")).toBe("automated");
    expect(classifyAutoReplyCandidate(parsed("Delivery status notification"), "client@example.com")).toBe("automated");
  });
  it("ne répond pas à un message sans expéditeur fiable", () => {
    expect(classifyAutoReplyCandidate(parsed(), "")).toBe("uncertain");
  });
});
