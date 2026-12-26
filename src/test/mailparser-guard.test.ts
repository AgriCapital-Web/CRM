import { describe, expect, it } from "vitest";
import { simpleParser } from "mailparser";
import { mailHtmlToText, sanitizeMailHtml } from "../../api/sanitize-mail-html";

const safeOptions = { skipHtmlToText: true, maxHtmlLengthToParse: 8 * 1024 } as const;

describe("protection du parsing des e-mails entrants", () => {
  it("convertit le HTML filtré en texte sans parser DOM", () => {
    expect(mailHtmlToText("<div>Bonjour<br>le monde &amp; ses amis</div>")).toBe("Bonjour\nle monde & ses amis");
    expect(mailHtmlToText("<script>alert(1)</script><p>Texte sûr</p>")).toBe("Texte sûr");
  });

  it("conserve les vrais liens cliquables WhatsApp, web et téléphone après assainissement", () => {
    const html = sanitizeMailHtml(
      '<a href="https://wa.me/2250759566087" target="_blank" rel="noopener noreferrer">0759566087</a>' +
      '<a href="tel:+2250759566087">Appeler</a>' +
      '<a href="https://www.agricapital.ci">Site</a>' +
      '<a href="javascript:alert(1)">Lien dangereux</a>'
    );
    expect(html).toContain('href="https://wa.me/2250759566087"');
    expect(html).toContain('href="tel:+2250759566087"');
    expect(html).toContain('href="https://www.agricapital.ci"');
    expect(html).toContain('rel="noopener noreferrer"');
    expect(html).not.toContain('javascript:');
  });

  it("conserve le HTML mais désactive la conversion HTML-to-text vulnérable", async () => {
    const nested = "<b>".repeat(1200) + "contenu" + "</b>".repeat(1200);
    const raw = [
      "From: sender@example.com",
      "To: recipient@example.com",
      "Subject: Test parser sécurisé",
      "MIME-Version: 1.0",
      "Content-Type: text/html; charset=utf-8",
      "",
      "<div>" + nested + "</div>"
    ].join("\r\n");
    const parsed = await simpleParser(raw, safeOptions);
    expect(String(parsed.html)).toContain("contenu");
    expect(parsed.text || "").toBe("");
  });
});
