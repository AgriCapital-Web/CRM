// @vitest-environment jsdom
import { describe, expect, it } from "vitest";
import { buildThreadSegments, mailSenderColor, stripQuotePrefixes } from "@/components/workspace/MailMessageBody";

describe("couleurs des expéditeurs Mail", () => {
  it("produit une couleur stable pour une même adresse", () => {
    expect(mailSenderColor("Contact@Example.com")).toEqual(mailSenderColor("contact@example.com"));
  });
  it("produit des couleurs distinctes pour des adresses différentes usuelles", () => {
    expect(mailSenderColor("alice@example.com")).not.toEqual(mailSenderColor("bob@example.com"));
  });
  it("ne dépend pas du stockage du navigateur", () => {
    const first = mailSenderColor("support@agricapital.ci");
    const second = mailSenderColor("support@agricapital.ci");
    expect(first).toEqual(second);
    expect(first[0]).toMatch(/^hsl\(/);
    expect(first[1]).toMatch(/^hsl\(/);
  });
});

describe("structure des conversations Mail", () => {
  it("conserve chaque message séparément même lorsque le même expéditeur revient", () => {
    const html = [
      "<div>Dernière réponse de A</div>",
      "<div>On Sat, Dec 26, 2026, B &lt;b@example.com&gt; wrote:</div>",
      "<blockquote><div>Réponse de B</div>",
      "<div>On Fri, Dec 25, 2026, A &lt;a@example.com&gt; wrote:</div>",
      "<blockquote><div>Ancien message de A</div>",
      "<div>On Thu, Dec 24, 2026, C &lt;c@example.com&gt; wrote:</div>",
      "<blockquote><div>Message de C</div></blockquote>",
      "</blockquote></blockquote>",
    ].join("");
    const segments = buildThreadSegments(html, "A <a@example.com>", "26/12/2026 13:20");
    expect(segments.map(segment => segment.email)).toEqual(["c@example.com", "a@example.com", "b@example.com", "a@example.com"]);
    expect(segments).toHaveLength(4);
    expect(segments[segments.length - 1].current).toBe(true);
  });
  it("retire les préfixes de citation répétés sans supprimer le texte", () => {
    expect(stripQuotePrefixes("> premier\n>>>>> deuxième\n> > > troisième")).toBe("premier\ndeuxième\ntroisième");
  });
});
